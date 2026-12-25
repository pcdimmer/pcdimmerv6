unit PCD.Output.ArtNet;

{ Art-Net-Ausgabe (Art-Net 4, ArtDmx) und Suche nach Art-Net-Geräten.

  Einstellungen im Projekt:
    host     Zieladresse: IP eines Geräts oder Broadcast (Standard 255.255.255.255)
    localIp  Netzwerkkarte, über die gesendet wird (leer = Windows entscheidet)
    port     UDP-Port (Standard 6454)

  Der Port einer Route ist die Art-Net-Portadresse von 0 bis 32767
  (Net * 256 + Subnet * 16 + Universe). }

interface

uses
  Winapi.Winsock2, System.SysUtils, PCD.Types, PCD.Project, PCD.Output;

const
  ArtNetPort = 6454;
  ArtDmxPacketSize = 18 + UniverseSize;

type
  TArtDmxPacket = array [0 .. ArtDmxPacketSize - 1] of Byte;

  TArtNetNode = record
    IP: string;
    ShortName, LongName: string;
    /// Portadressen der DMX-Ausgänge
    Outputs: TArray<Integer>;
  end;

  TArtNetDriver = class(TOutputDriver)
  private
    FHost, FLocalIP: string;
    FPort: Word;
    FSocket: TSocket;
    FTarget: TSockAddrIn;
    FSequence: array of Byte;
    FSequencePort: TArray<Integer>;
    function NextSequence(PortAddress: Integer): Byte;
  protected
    procedure Open; override;
    procedure Close; override;
    procedure Send(Port: Integer; const Data: TDmxUniverse); override;
  public
    constructor Create(Config: TOutputConfig);
  end;

function BuildArtDmx(PortAddress: Integer; Sequence: Byte; const Data: TDmxUniverse): TArtDmxPacket;
function ParseArtPollReply(const Packet: TBytes; out Node: TArtNetNode): Boolean;

/// Fragt alle Art-Net-Geräte im Netz ab und sammelt TimeoutMs lang Antworten
function DiscoverArtNet(const LocalIP: string = ''; TimeoutMs: Integer = 2500;
  const BroadcastIP: string = '255.255.255.255'): TArray<TArtNetNode>;

implementation

uses
  PCD.Lang, System.Math, System.Diagnostics;

const
  ArtHeader: array [0 .. 7] of Byte = ($41, $72, $74, $2D, $4E, $65, $74, 0); // "Art-Net"#0

procedure CheckSocket(Failed: Boolean; const Action: string);
var
  Code: Integer;
begin
  if Failed then
  begin
    Code := WSAGetLastError;
    raise EPCDError.CreateFmt('%s: %s (%d)', [Action, SysErrorMessage(Code).Trim, Code]);
  end;
end;

function ParseIP(const Text, What: string): TInAddr;
var
  Parts: TArray<string>;
  I, V: Integer;
  B: array [0 .. 3] of Byte absolute Result;
begin
  Parts := Text.Trim.Split(['.']);
  if Length(Parts) <> 4 then
    raise EPCDError.CreateFmt(Tr('%s "%s" ist keine gültige IP-Adresse'), [What, Text]);
  for I := 0 to 3 do
  begin
    V := StrToIntDef(Parts[I], -1);
    if (V < 0) or (V > 255) then
      raise EPCDError.CreateFmt(Tr('%s "%s" ist keine gültige IP-Adresse'), [What, Text]);
    B[I] := V;
  end;
end;

function OpenSocket(const LocalIP: string; LocalPort: Word; Reuse: Boolean): TSocket;
var
  Addr: TSockAddrIn;
  Yes: Integer;
begin
  Result := socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
  CheckSocket(Result = INVALID_SOCKET, Tr('Netzwerkverbindung kann nicht geöffnet werden'));
  try
    Yes := 1;
    CheckSocket(setsockopt(Result, SOL_SOCKET, SO_BROADCAST, @Yes, SizeOf(Yes)) <> 0,
      Tr('Broadcast ist nicht möglich'));
    if Reuse then
      setsockopt(Result, SOL_SOCKET, SO_REUSEADDR, @Yes, SizeOf(Yes));
    FillChar(Addr, SizeOf(Addr), 0);
    Addr.sin_family := AF_INET;
    Addr.sin_port := htons(LocalPort);
    if LocalIP.Trim <> '' then
      Addr.sin_addr := ParseIP(LocalIP, Tr('Netzwerkkarte'));
    CheckSocket(bind(Result, TSockAddr(Pointer(@Addr)^), SizeOf(Addr)) <> 0,
      Tr('Netzwerkkarte ') + LocalIP + Tr(' ist nicht verfügbar'));
  except
    closesocket(Result);
    raise;
  end;
end;

function BuildArtDmx(PortAddress: Integer; Sequence: Byte; const Data: TDmxUniverse): TArtDmxPacket;
begin
  Move(ArtHeader, Result[0], 8);
  Result[8] := $00; // OpDmx = $5000, niederwertiges Byte zuerst
  Result[9] := $50;
  Result[10] := 0; // Protokollversion 14
  Result[11] := 14;
  Result[12] := Sequence;
  Result[13] := 0; // physischer Eingang, nur informativ
  Result[14] := PortAddress and $FF;
  Result[15] := (PortAddress shr 8) and $7F;
  Result[16] := UniverseSize shr 8; // Länge, höherwertiges Byte zuerst
  Result[17] := UniverseSize and $FF;
  Move(Data, Result[18], UniverseSize);
end;

function ParseArtPollReply(const Packet: TBytes; out Node: TArtNetNode): Boolean;

  function Text(Start, MaxLen: Integer): string;
  var
    I: Integer;
  begin
    Result := '';
    for I := Start to Min(Start + MaxLen, Length(Packet)) - 1 do
    begin
      if Packet[I] = 0 then
        Break;
      if Packet[I] >= 32 then
        Result := Result + Char(Packet[I]);
    end;
  end;

var
  I, Ports: Integer;
begin
  Node := Default(TArtNetNode);
  // Bis einschließlich SwOut (Byte 190..193) wird das Paket gebraucht
  Result := (Length(Packet) >= 194) and CompareMem(@Packet[0], @ArtHeader, 8) and
    (Packet[8] = $00) and (Packet[9] = $21);
  if not Result then
    Exit;
  Node.IP := Format('%d.%d.%d.%d', [Packet[10], Packet[11], Packet[12], Packet[13]]);
  Node.ShortName := Text(26, 18);
  Node.LongName := Text(44, 64);
  Ports := Min(4, Packet[173]);
  for I := 0 to Ports - 1 do
    if Packet[174 + I] and $80 <> 0 then // kann DMX ausgeben
      Node.Outputs := Node.Outputs + [((Packet[18] and $7F) shl 8) or
        ((Packet[19] and $0F) shl 4) or (Packet[190 + I] and $0F)];
end;

function IndexOfInt(const List: TArray<Integer>; Value: Integer): Integer;
begin
  for Result := 0 to High(List) do
    if List[Result] = Value then
      Exit;
  Result := -1;
end;

function DiscoverArtNet(const LocalIP: string; TimeoutMs: Integer;
  const BroadcastIP: string): TArray<TArtNetNode>;
var
  S: TSocket;
  Poll: array [0 .. 13] of Byte;
  Target, From: TSockAddrIn;
  FromLen, Received, WaitMs, I, K: Integer;
  Buffer: TBytes;
  Node: TArtNetNode;
  Clock: TStopwatch;
  Known: Boolean;
begin
  Result := nil;
  // Antworten kommen immer auf Port 6454 an
  S := OpenSocket(LocalIP, ArtNetPort, True);
  try
    FillChar(Poll, SizeOf(Poll), 0);
    Move(ArtHeader, Poll, 8);
    Poll[9] := $20; // OpPoll = $2000
    Poll[11] := 14;
    FillChar(Target, SizeOf(Target), 0);
    Target.sin_family := AF_INET;
    Target.sin_port := htons(ArtNetPort);
    Target.sin_addr := ParseIP(BroadcastIP, Tr('Broadcast-Adresse'));
    CheckSocket(sendto(S, Poll, SizeOf(Poll), 0, PSockAddr(@Target), SizeOf(Target)) = SOCKET_ERROR,
      Tr('Suche nach Art-Net-Geräten fehlgeschlagen'));
    Clock := TStopwatch.StartNew;
    while Clock.ElapsedMilliseconds < TimeoutMs do
    begin
      WaitMs := Max(1, TimeoutMs - Clock.ElapsedMilliseconds);
      setsockopt(S, SOL_SOCKET, SO_RCVTIMEO, @WaitMs, SizeOf(WaitMs));
      SetLength(Buffer, 1500);
      FromLen := SizeOf(From);
      Received := recvfrom(S, Buffer[0], Length(Buffer), 0, TSockAddr(Pointer(@From)^), FromLen);
      if Received <= 0 then
        Continue;
      SetLength(Buffer, Received);
      if not ParseArtPollReply(Buffer, Node) then
        Continue;
      if Node.IP = '0.0.0.0' then
        Node.IP := string(AnsiString(inet_ntoa(From.sin_addr)));
      // Geräte mit mehr als vier Ports antworten mehrfach
      Known := False;
      for I := 0 to High(Result) do
        if (Result[I].IP = Node.IP) and (Result[I].ShortName = Node.ShortName) then
        begin
          Known := True;
          for K in Node.Outputs do
            if IndexOfInt(Result[I].Outputs, K) < 0 then
              Result[I].Outputs := Result[I].Outputs + [K];
        end;
      if not Known then
        Result := Result + [Node];
    end;
  finally
    closesocket(S);
  end;
end;

{ TArtNetDriver }

constructor TArtNetDriver.Create(Config: TOutputConfig);
var
  R: TOutputRoute;
begin
  for R in Config.Routes do
    if (R.Port < 0) or (R.Port > 32767) then
      raise EPCDError.CreateFmt(Tr('Art-Net-Portadresse %d liegt nicht zwischen 0 und 32767'), [R.Port]);
  inherited Create(Config.Routes);
  FSocket := INVALID_SOCKET;
  FHost := Config.Setting('host', '255.255.255.255');
  FLocalIP := Config.Setting('localIp', '');
  FPort := StrToIntDef(Config.Setting('port', ''), ArtNetPort);
end;

procedure TArtNetDriver.Open;
begin
  FillChar(FTarget, SizeOf(FTarget), 0);
  FTarget.sin_family := AF_INET;
  FTarget.sin_port := htons(FPort);
  FTarget.sin_addr := ParseIP(FHost, Tr('Zieladresse'));
  FSocket := OpenSocket(FLocalIP, 0, False);
end;

procedure TArtNetDriver.Close;
begin
  if FSocket <> INVALID_SOCKET then
  begin
    closesocket(FSocket);
    FSocket := INVALID_SOCKET;
  end;
end;

function TArtNetDriver.NextSequence(PortAddress: Integer): Byte;
var
  I: Integer;
begin
  for I := 0 to High(FSequencePort) do
    if FSequencePort[I] = PortAddress then
    begin
      // 0 würde die Reihenfolgeprüfung beim Empfänger abschalten
      if FSequence[I] = 255 then
        FSequence[I] := 1
      else
        Inc(FSequence[I]);
      Exit(FSequence[I]);
    end;
  FSequencePort := FSequencePort + [PortAddress];
  SetLength(FSequence, Length(FSequencePort));
  FSequence[High(FSequence)] := 1;
  Result := 1;
end;

procedure TArtNetDriver.Send(Port: Integer; const Data: TDmxUniverse);
var
  Packet: TArtDmxPacket;
begin
  Packet := BuildArtDmx(Port, NextSequence(Port), Data);
  CheckSocket(sendto(FSocket, Packet, SizeOf(Packet), 0, PSockAddr(@FTarget),
    SizeOf(FTarget)) = SOCKET_ERROR, Tr('Senden an ') + FHost + Tr(' fehlgeschlagen'));
end;

var
  WSAData: TWSAData;

initialization
  WSAStartup($0202, WSAData);
  TOutputManager.RegisterDriver('artnet',
    function(Config: TOutputConfig): TOutputDriver
    begin
      Result := TArtNetDriver.Create(Config);
    end);

finalization
  WSACleanup;

end.
