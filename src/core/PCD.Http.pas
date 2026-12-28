unit PCD.Http;

{ Kleiner HTTP-Server für die Weboberfläche. Jede Verbindung hat einen eigenen
  Thread; Verbindungen bleiben zwischen den Anfragen offen. Der Handler läuft in
  diesen Threads. }

interface

uses
  Winapi.Windows, Winapi.Winsock2, System.SysUtils, System.Classes, System.SyncObjs,
  System.Generics.Collections;

type
  THttpRequest = record
    Method, Path, Query: string;
    Body: TBytes;
    Token: string; // Kopfzeile X-Token
    Peer: string;  // IP-Adresse
    Headers: TArray<string>; // alle Kopfzeilen, "name: wert"
    function Header(const Name: string): string;
    function Param(const Name: string): string;
  end;

  THttpResponse = record
    Code: Integer;
    ContentType: string;
    Body: TBytes;
    CacheSeconds: Integer;
    class function Text(ACode: Integer; const AText: string;
      const AType: string = 'application/json; charset=utf-8'): THttpResponse; static;
  end;

  THttpHandler = reference to function(const Request: THttpRequest): THttpResponse;

  THttpServer = class
  private type
    TConnection = class(TThread)
    private
      FServer: THttpServer;
      FSocket: TSocket;
      FPeer: string;
      FBuffer: TBytes;
      function Fill: Boolean;
      function ReadRequest(out R: THttpRequest; out KeepAlive: Boolean; out Error: Integer): Boolean;
      procedure Send(const R: THttpResponse; KeepAlive: Boolean);
    protected
      procedure Execute; override;
    end;
    TListener = class(TThread)
    private
      FServer: THttpServer;
    protected
      procedure Execute; override;
    end;
  private
    FSocket: TSocket;
    FListener: TListener;
    FConnections: TList<TConnection>;
    FLock: TCriticalSection;
    FHandler: THttpHandler;
    FPort: Word;
    procedure CleanUp;
  public
    /// Löst EPCDError aus, wenn der Port belegt ist. Port 0 = freien Port wählen
    constructor Create(const BindIP: string; APort: Word; const Handler: THttpHandler);
    /// Beendet alle Verbindungen. Wartende Handler müssen vorher geweckt sein.
    destructor Destroy; override;
    property Port: Word read FPort;
  end;

/// IPv4-Adressen dieses Rechners, die im Heimnetz erreichbar sind
function LocalAddresses: TArray<string>;

implementation

uses
  PCD.Lang, System.Math, System.NetEncoding, PCD.Types;

const
  MaxHeader = 16 * 1024;
  MaxBody = 256 * 1024;
  MaxConnections = 64;
  IdleTimeoutMs = 30000;

procedure Check(Failed: Boolean; const Action: string);
var
  Code: Integer;
begin
  if Failed then
  begin
    Code := WSAGetLastError;
    raise EPCDError.CreateFmt('%s: %s', [Action, SysErrorMessage(Code).Trim]);
  end;
end;

/// Adresse des Netzwerkanschlusses, über den es ins übrige Netz geht. Der UDP-Socket
/// sendet dabei nichts.
function MainAddress: string;
var
  S: TSocket;
  Addr: TSockAddrIn;
  Len: Integer;
begin
  Result := '';
  S := socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
  if S = INVALID_SOCKET then
    Exit;
  FillChar(Addr, SizeOf(Addr), 0);
  Addr.sin_family := AF_INET;
  Addr.sin_port := htons(9);
  Addr.sin_addr.S_addr := inet_addr('192.0.2.1');
  Len := SizeOf(Addr);
  if (connect(S, TSockAddr(Pointer(@Addr)^), SizeOf(Addr)) = 0) and
    (getsockname(S, TSockAddr(Pointer(@Addr)^), Len) = 0) then
    Result := string(AnsiString(inet_ntoa(Addr.sin_addr)));
  closesocket(S);
end;

function LocalAddresses: TArray<string>;
var
  Name: array [0 .. 255] of AnsiChar;
  Host: PHostEnt;
  P: ^PInAddr;
  A, Main: string;
begin
  Result := nil;
  Main := MainAddress;
  if gethostname(Name, SizeOf(Name)) <> 0 then
    Exit;
  Host := gethostbyname(Name);
  if (Host = nil) or (Host^.h_addrtype <> AF_INET) then
    Exit;
  P := Pointer(Host^.h_addr_list);
  while P^ <> nil do
  begin
    A := string(AnsiString(inet_ntoa(P^^)));
    // 169.254: Netzwerkkarte ohne Verbindung
    if not A.StartsWith('127.') and not A.StartsWith('169.254.') then
      if A = Main then
        Result := [A] + Result // nicht zuerst virtuelle Netzwerkkarten anbieten
      else
        Result := Result + [A];
    Inc(P);
  end;
end;

{ THttpRequest }

function THttpRequest.Header(const Name: string): string;
var
  Line: string;
begin
  for Line in Headers do
    if Line.StartsWith(Name + ':', True) then
      Exit(Line.Substring(Length(Name) + 1).Trim);
  Result := '';
end;

function THttpRequest.Param(const Name: string): string;
var
  Part: string;
begin
  Result := '';
  for Part in Query.Split(['&']) do
    if Part.StartsWith(Name + '=') then
      Exit(TNetEncoding.URL.Decode(Part.Substring(Length(Name) + 1)));
end;

class function THttpResponse.Text(ACode: Integer; const AText, AType: string): THttpResponse;
begin
  Result.Code := ACode;
  Result.ContentType := AType;
  Result.Body := TEncoding.UTF8.GetBytes(AText);
  Result.CacheSeconds := 0;
end;

{ THttpServer }

constructor THttpServer.Create(const BindIP: string; APort: Word; const Handler: THttpHandler);
var
  Addr: TSockAddrIn;
  Yes, Len: Integer;
begin
  inherited Create;
  FSocket := INVALID_SOCKET;
  FLock := TCriticalSection.Create;
  FConnections := TList<TConnection>.Create;
  FHandler := Handler;
  FSocket := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  Check(FSocket = INVALID_SOCKET, Tr('Netzwerk nicht verfügbar'));
  Yes := 1;
  // Kein zweites Programm darf sich auf denselben Port setzen
  setsockopt(FSocket, SOL_SOCKET, Integer(not SO_REUSEADDR), @Yes, SizeOf(Yes));
  FillChar(Addr, SizeOf(Addr), 0);
  Addr.sin_family := AF_INET;
  Addr.sin_port := htons(APort);
  if BindIP <> '' then
    Addr.sin_addr.S_addr := inet_addr(PAnsiChar(AnsiString(BindIP)));
  Check(bind(FSocket, TSockAddr(Pointer(@Addr)^), SizeOf(Addr)) <> 0,
    Format(Tr('Port %d ist nicht frei'), [APort]));
  Check(listen(FSocket, 16) <> 0, Tr('Weboberfläche kann nicht gestartet werden'));
  Len := SizeOf(Addr);
  getsockname(FSocket, TSockAddr(Pointer(@Addr)^), Len);
  FPort := ntohs(Addr.sin_port);
  FListener := TListener.Create(True);
  FListener.FServer := Self;
  FListener.Start;
end;

destructor THttpServer.Destroy;
var
  C: TConnection;
begin
  if FSocket <> INVALID_SOCKET then
    closesocket(FSocket); // beendet accept
  FListener.Free;
  if FConnections <> nil then
  begin
    for C in FConnections do
    begin
      C.Terminate;
      FLock.Enter; // die Nummer eines geschlossenen Sockets kann schon neu vergeben sein
      if C.FSocket <> INVALID_SOCKET then
        shutdown(C.FSocket, SD_BOTH);
      FLock.Leave;
    end;
    for C in FConnections do
      C.Free; // wartet auf das Ende
  end;
  FConnections.Free;
  FLock.Free;
  inherited;
end;

procedure THttpServer.CleanUp;
var
  I: Integer;
begin
  for I := FConnections.Count - 1 downto 0 do
    if FConnections[I].Finished then
    begin
      FConnections[I].Free;
      FConnections.Delete(I);
    end;
end;

procedure THttpServer.TListener.Execute;
var
  S: TSocket;
  Addr: TSockAddrIn;
  Len, Value: Integer;
  C: TConnection;
begin
  NameThreadForDebugging('Web: Annahme');
  while not Terminated do
  begin
    Len := SizeOf(Addr);
    S := accept(FServer.FSocket, PSockAddr(@Addr), @Len);
    if S = INVALID_SOCKET then
    begin
      case WSAGetLastError of
        // Abgebrochener Aufbau oder vorübergehend keine Mittel
        WSAECONNRESET, WSAEMFILE, WSAENOBUFS: Sleep(20);
      else
        Exit;
      end;
      Continue;
    end;
    FServer.CleanUp; // nur dieser Thread ändert die Liste
    if FServer.FConnections.Count >= MaxConnections then
    begin
      closesocket(S);
      Continue;
    end;
    Value := IdleTimeoutMs;
    setsockopt(S, SOL_SOCKET, SO_RCVTIMEO, @Value, SizeOf(Value));
    setsockopt(S, SOL_SOCKET, SO_SNDTIMEO, @Value, SizeOf(Value));
    Value := 1;
    setsockopt(S, IPPROTO_TCP, TCP_NODELAY, @Value, SizeOf(Value));
    C := TConnection.Create(True);
    C.FServer := FServer;
    C.FSocket := S;
    C.FPeer := string(AnsiString(inet_ntoa(Addr.sin_addr)));
    FServer.FConnections.Add(C);
    C.Start;
  end;
end;

{ THttpServer.TConnection }

function THttpServer.TConnection.Fill: Boolean;
var
  Part: array [0 .. 4095] of Byte;
  N, Old: Integer;
begin
  N := recv(FSocket, Part, SizeOf(Part), 0);
  Result := N > 0;
  if Result then
  begin
    Old := Length(FBuffer);
    SetLength(FBuffer, Old + N);
    Move(Part, FBuffer[Old], N);
  end;
end;

function FindHeaderEnd(const B: TBytes): Integer;
var
  I: Integer;
begin
  for I := 0 to High(B) - 3 do
    if (B[I] = 13) and (B[I + 1] = 10) and (B[I + 2] = 13) and (B[I + 3] = 10) then
      Exit(I);
  Result := -1;
end;

function THttpServer.TConnection.ReadRequest(out R: THttpRequest; out KeepAlive: Boolean;
  out Error: Integer): Boolean;
var
  Head, BodyLen, I, P: Integer;
  Lines, First: TArray<string>;
  Name, Value: string;
begin
  R := Default(THttpRequest);
  Error := 0;
  KeepAlive := True;
  Result := False;
  repeat
    Head := FindHeaderEnd(FBuffer);
    if Head >= 0 then
      Break;
    if Length(FBuffer) > MaxHeader then
    begin
      Error := 431;
      Exit;
    end;
    if not Fill then
      Exit;
  until False;
  Lines := TEncoding.ANSI.GetString(FBuffer, 0, Head).Split([#13#10]);
  R.Headers := Copy(Lines, 1, Length(Lines));
  First := Lines[0].Split([' ']);
  if Length(First) <> 3 then
  begin
    Error := 400;
    Exit;
  end;
  R.Method := First[0];
  R.Path := First[1];
  R.Peer := FPeer;
  KeepAlive := First[2] <> 'HTTP/1.0';
  P := R.Path.IndexOf('?');
  if P >= 0 then
  begin
    R.Query := R.Path.Substring(P + 1);
    R.Path := R.Path.Substring(0, P);
  end;
  BodyLen := 0;
  for I := 1 to High(Lines) do
  begin
    P := Lines[I].IndexOf(':');
    if P <= 0 then
      Continue;
    Name := Lines[I].Substring(0, P).Trim.ToLower;
    Value := Lines[I].Substring(P + 1).Trim;
    if Name = 'content-length' then
      BodyLen := StrToIntDef(Value, -1)
    else if Name = 'transfer-encoding' then
      BodyLen := -1 // braucht hier niemand
    else if Name = 'x-token' then
      R.Token := Value
    else if (Name = 'connection') and SameText(Value, 'close') then
      KeepAlive := False;
  end;
  if not InRange(BodyLen, 0, MaxBody) then
  begin
    Error := 413;
    Exit;
  end;
  Inc(Head, 4);
  while Length(FBuffer) < Head + BodyLen do
    if not Fill then
      Exit;
  R.Body := Copy(FBuffer, Head, BodyLen);
  FBuffer := Copy(FBuffer, Head + BodyLen, MaxInt);
  Result := True;
end;

procedure THttpServer.TConnection.Send(const R: THttpResponse; KeepAlive: Boolean);
const
  Conn: array [Boolean] of string = ('close', 'keep-alive');
  Reason: array [Boolean] of string = ('Error', 'OK');
var
  Head: string;
  Data: TBytes;
  Sent, N: Integer;
begin
  if R.CacheSeconds > 0 then
    Head := Format('max-age=%d', [R.CacheSeconds])
  else
    Head := 'no-store';
  Head := Format('HTTP/1.1 %d %s'#13#10'Content-Type: %s'#13#10'Content-Length: %d'#13#10 +
    'Cache-Control: %s'#13#10'X-Content-Type-Options: nosniff'#13#10'X-Frame-Options: DENY'#13#10 +
    'Referrer-Policy: no-referrer'#13#10'Connection: %s'#13#10#13#10,
    [R.Code, Reason[R.Code < 400], R.ContentType,
    Length(R.Body), Head, Conn[KeepAlive]]);
  Data := TEncoding.ASCII.GetBytes(Head) + R.Body;
  Sent := 0;
  while Sent < Length(Data) do
  begin
    N := Winapi.Winsock2.send(FSocket, Data[Sent], Length(Data) - Sent, 0);
    if N <= 0 then
    begin
      Terminate;
      Exit;
    end;
    Inc(Sent, N);
  end;
end;

procedure THttpServer.TConnection.Execute;
var
  R: THttpRequest;
  A: THttpResponse;
  KeepAlive: Boolean;
  Error: Integer;
begin
  NameThreadForDebugging('Web: Verbindung');
  try
    while not Terminated do
    begin
      if not ReadRequest(R, KeepAlive, Error) then
      begin
        if Error > 0 then
          Send(THttpResponse.Text(Error, '{}'), False);
        Break;
      end;
      try
        A := FServer.FHandler(R);
      except
        on E: Exception do
          A := THttpResponse.Text(500, '{}');
      end;
      Send(A, KeepAlive);
      if not KeepAlive then
        Break;
    end;
  finally
    FServer.FLock.Enter;
    try
      shutdown(FSocket, SD_BOTH);
      closesocket(FSocket);
      FSocket := INVALID_SOCKET;
    finally
      FServer.FLock.Leave;
    end;
  end;
end;

var
  WsaData: TWSAData;

initialization
  WSAStartup($0202, WsaData);

finalization
  WSACleanup;

end.
