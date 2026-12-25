unit App.Xctl;

{ Netzwerkverbindung zum Behringer X-Touch (Protokoll "Xctl", UDP-Port 10111).
  Am Pult wird dieser Rechner als Gegenstelle eingetragen; es meldet sich dann alle
  zwei Sekunden selbst. }

interface

uses
  Winapi.Windows, Winapi.Winsock2, System.SysUtils, System.Classes, System.Generics.Collections,
  App.Controller, App.Midi, App.Surface;

const
  XctlPort = 10111;

type
  TXctlDevice = class
  public
    IP: string;
    Surface: TControlSurface;
    LastSeen: UInt64;
    Online: Boolean;
    Address: TSockAddrIn;
    destructor Destroy; override;
  end;

  TXctlServer = class
  private type
    TReader = class(TThread)
    protected
      procedure Execute; override;
    public
      Server: TXctlServer;
    end;
  private
    FController: TController;
    FPost: TPostProc;
    FSocket: TSocket;
    FReader: TReader;
    FDevices: TObjectList<TXctlDevice>;
    FNextIdle: UInt64;
    FAlive: IInterface;
    FOnUnused: TSurfaceNote;
    procedure Packet(const From: TSockAddrIn; const Data: TBytes);
    procedure SendTo(const Address: TSockAddrIn; const Data: TBytes);
    function AddDevice(const From: TSockAddrIn; const IP: string): TXctlDevice;
  public
    constructor Create(Controller: TController; const Post: TPostProc; OnUnused: TSurfaceNote;
      const BindIP: string = '');
    destructor Destroy; override;
    procedure Tick(Now: UInt64);
    procedure Changed;
    property Devices: TObjectList<TXctlDevice> read FDevices;
  end;

implementation

uses
  PCD.Lang, PCD.Types;

type
  TAlive = class(TInterfacedObject)
  public
    Server: TXctlServer;
  end;

const
  Probe: array [0 .. 7] of Byte = ($F0, $00, $20, $32, $58, $54, $00, $F7);
  ProbeAnswer: array [0 .. 7] of Byte = ($F0, $00, $20, $32, $58, $54, $01, $F7);
  Idle: array [0 .. 6] of Byte = ($F0, $00, $00, $66, $14, $00, $F7);

function BytesOf(const A: array of Byte): TBytes;
begin
  SetLength(Result, Length(A));
  Move(A[0], Result[0], Length(A));
end;

destructor TXctlDevice.Destroy;
begin
  Surface.Free;
  inherited;
end;

constructor TXctlServer.Create(Controller: TController; const Post: TPostProc; OnUnused: TSurfaceNote;
  const BindIP: string);
var
  Addr: TSockAddrIn;
  A: TAlive;
begin
  inherited Create;
  FSocket := INVALID_SOCKET;
  FController := Controller;
  FPost := Post;
  FOnUnused := OnUnused;
  FDevices := TObjectList<TXctlDevice>.Create(True);
  A := TAlive.Create;
  A.Server := Self;
  FAlive := A;
  FSocket := socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
  FillChar(Addr, SizeOf(Addr), 0);
  Addr.sin_family := AF_INET;
  Addr.sin_port := htons(XctlPort);
  if BindIP <> '' then
    Addr.sin_addr.S_addr := inet_addr(PAnsiChar(AnsiString(BindIP)));
  if (FSocket = INVALID_SOCKET) or (bind(FSocket, TSockAddr(Pointer(@Addr)^), SizeOf(Addr)) <> 0) then
    raise EPCDError.CreateFmt(Tr('Der Netzwerkanschluss %d ist belegt. Läuft noch ein anderes Programm ' +
      'für das X-Touch, zum Beispiel das alte PC_DIMMER?'), [XctlPort]);
  FReader := TReader.Create(True);
  FReader.Server := Self;
  FReader.Start;
end;

destructor TXctlServer.Destroy;
begin
  if FAlive <> nil then
    (FAlive as TAlive).Server := nil;
  if FReader <> nil then
    FReader.Terminate;
  if FSocket <> INVALID_SOCKET then
    closesocket(FSocket);
  FReader.Free;
  FDevices.Free;
  inherited;
end;

procedure TXctlServer.TReader.Execute;
var
  From: TSockAddrIn;
  Len, N: Integer;
  Data: TBytes;
  Alive: IInterface;

  procedure Deliver(const Address: TSockAddrIn; const Bytes: TBytes);
  begin
    Server.FPost(
      procedure
      var
        S: TXctlServer;
      begin
        S := (Alive as TAlive).Server;
        if S <> nil then
          S.Packet(Address, Bytes);
      end);
  end;

begin
  NameThreadForDebugging('X-Touch: Empfang');
  Alive := Server.FAlive;
  while not Terminated do
  begin
    SetLength(Data, 2048);
    Len := SizeOf(From);
    N := recvfrom(Server.FSocket, Data[0], Length(Data), 0, TSockAddr(Pointer(@From)^), Len);
    if N < 0 then
    begin
      // Abgeschaltetes Pult: Windows meldet das beim nächsten Empfang
      if not Terminated and (WSAGetLastError = WSAECONNRESET) then
        Continue;
      if Terminated or (WSAGetLastError <> WSAEMSGSIZE) then
        Exit;
      Continue;
    end;
    SetLength(Data, N);
    if N > 0 then
      Deliver(From, Data);
  end;
end;

procedure TXctlServer.SendTo(const Address: TSockAddrIn; const Data: TBytes);
begin
  if (FSocket <> INVALID_SOCKET) and (Data <> nil) then
    Winapi.Winsock2.sendto(FSocket, Data[0], Length(Data), 0, PSockAddr(@Address), SizeOf(Address));
end;

function TXctlServer.AddDevice(const From: TSockAddrIn; const IP: string): TXctlDevice;
var
  D: TXctlDevice;
begin
  D := TXctlDevice.Create;
  D.IP := IP;
  D.Address := From;
  D.Address.sin_port := htons(XctlPort);
  D.Surface := TControlSurface.Create(FController, True,
    procedure(const Data: TBytes)
    begin
      SendTo(D.Address, Data);
    end);
  D.Surface.OnUnused := FOnUnused;
  FDevices.Add(D);
  Result := D;
end;

procedure TXctlServer.Packet(const From: TSockAddrIn; const Data: TBytes);
var
  D, Found: TXctlDevice;
  IP: string;
begin
  IP := string(AnsiString(inet_ntoa(From.sin_addr)));
  Found := nil;
  for D in FDevices do
    if D.IP = IP then
      Found := D;
  if Found = nil then
  begin
    // Nur ein Pult, das sich vorstellt, wird aufgenommen
    if (Length(Data) < 5) or (Data[0] <> $F0) or (FDevices.Count >= 8) then
      Exit;
    Found := AddDevice(From, IP);
  end;
  Found.LastSeen := GetTickCount64;
  if not Found.Online then
  begin
    Found.Online := True;
    Found.Surface.Refresh;
    FNextIdle := 0; // gleich melden, nicht erst in zwei Sekunden
  end;
  if Data[0] <> $F0 then
    Found.Surface.Receive(Data)
  else if (Length(Data) = Length(Probe)) and CompareMem(@Data[0], @Probe[0], Length(Probe)) then
    SendTo(Found.Address, BytesOf(ProbeAnswer));
end;

procedure TXctlServer.Tick(Now: UInt64);
var
  D: TXctlDevice;
begin
  for D in FDevices do
    if D.Online then
    begin
      if Now - D.LastSeen > 10000 then
      begin
        D.Online := False;
        D.Surface.ReleaseAll;
        Continue;
      end;
      D.Surface.Tick(Now);
      if Now >= FNextIdle then
        SendTo(D.Address, BytesOf(Idle));
    end;
  if Now >= FNextIdle then
    FNextIdle := Now + 2000;
end;

procedure TXctlServer.Changed;
var
  D: TXctlDevice;
begin
  for D in FDevices do
    D.Surface.Changed;
end;

end.
