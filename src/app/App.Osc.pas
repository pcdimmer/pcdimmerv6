unit App.Osc;

{ Steuerung über Open Sound Control (OSC) im Netzwerk, zum Beispiel mit TouchOSC, QLab
  oder Ableton Live. Adressen siehe docs\Schnittstellen.md. }

interface

uses
  Winapi.Windows, Winapi.Winsock2, System.SysUtils, System.Classes, PCD.Project, App.Controller, App.Midi;

type
  TOscMessage = record
    Address: string;
    Numbers: TArray<Double>; // alle Zahlen, auch True und False als 1 und 0
    Texts: TArray<string>;
  end;

  TOscServer = class
  private type
    TReader = class(TThread)
    protected
      procedure Execute; override;
    public
      Server: TOscServer;
    end;
  private
    FController: TController;
    FPost: TPostProc;
    FSocket: TSocket;
    FReader: TReader;
    FAlive: IInterface;
    FPort: Word;
    FLastAddress: string;
    function Targets(const Kind, Key: string): TArray<TFixture>;
    procedure ItemCommand(const Key, Command: string; const M: TOscMessage; Value: Double);
    procedure LightCommand(const L: TArray<TFixture>; const Attribute: string; const M: TOscMessage; Value: Double);
  public
    /// Port 0 = freien Port wählen (Tests)
    constructor Create(Controller: TController; const Post: TPostProc; Port: Word; const BindIP: string = '');
    destructor Destroy; override;
    /// Führt eine Nachricht aus; im Hauptthread
    procedure Execute(const M: TOscMessage);
    property Port: Word read FPort;
    /// Zuletzt empfangene Adresse, für die Anzeige
    property LastAddress: string read FLastAddress;
  end;

/// Zerlegt ein Paket, auch verschachtelte Bündel. Unlesbares wird übergangen
function ParseOsc(const Data: TBytes): TArray<TOscMessage>;
/// Name in einer OSC-Adresse: "Linke Bühne" wird zu "linke_buehne"
function OscName(const Name: string): string;

implementation

uses
  PCD.Lang, System.Math, PCD.Types, PCD.Items, PCD.Color;

type
  TAlive = class(TInterfacedObject)
  public
    Server: TOscServer;
  end;

function OscName(const Name: string): string;
var
  C: Char;
begin
  Result := '';
  for C in Name.ToLower.Replace('ä', 'ae').Replace('ö', 'oe').Replace('ü', 'ue').Replace('ß', 'ss') do
    if CharInSet(C, ['a' .. 'z', '0' .. '9', '-', '_', '.', ':', '@']) then
      Result := Result + C
    else
      Result := Result + '_';
end;

{ --- Pakete lesen --- }

function ReadInt(const D: TBytes; P: Integer): Cardinal;
begin
  Result := (Cardinal(D[P]) shl 24) or (Cardinal(D[P + 1]) shl 16) or (Cardinal(D[P + 2]) shl 8) or D[P + 3];
end;

/// Text bis zum Nullbyte; danach auf vier Byte aufgefüllt
function ReadText(const D: TBytes; var P: Integer; Last: Integer; out Text: string): Boolean;
var
  Start: Integer;
begin
  Start := P;
  while (P < Last) and (D[P] <> 0) do
    Inc(P);
  Result := P < Last;
  if not Result then
    Exit;
  try
    Text := TEncoding.UTF8.GetString(D, Start, P - Start);
  except
    on EEncodingError do
      Exit(False);
  end;
  P := Start + ((P - Start) div 4 + 1) * 4;
end;

procedure ReadPart(const D: TBytes; First, Last, Depth: Integer; var List: TArray<TOscMessage>);
var
  P, Size, I: Integer;
  Text, Types: string;
  M: TOscMessage;
  Raw: Cardinal;
  Wide: UInt64;
begin
  P := First;
  if (Depth > 8) or not ReadText(D, P, Last, Text) then
    Exit;
  if Text = '#bundle' then
  begin
    Inc(P, 8); // Zeitpunkt: PC_DIMMER führt immer sofort aus
    while P + 4 <= Last do
    begin
      Raw := ReadInt(D, P);
      Inc(P, 4);
      if Raw > Cardinal(Last - P) then
        Exit;
      Size := Raw;
      ReadPart(D, P, P + Size, Depth + 1, List);
      Inc(P, Size);
    end;
    Exit;
  end;
  if not Text.StartsWith('/') then
    Exit;
  M.Address := Text;
  M.Numbers := nil;
  M.Texts := nil;
  if (P < Last) and ReadText(D, P, Last, Types) and Types.StartsWith(',') then
    for I := 2 to Length(Types) do
      case Types[I] of
        'i', 'f':
          begin
            if P + 4 > Last then
              Exit;
            Raw := ReadInt(D, P);
            Inc(P, 4);
            if Types[I] = 'i' then
              M.Numbers := M.Numbers + [Integer(Raw)]
            else if Raw and $7F800000 <> $7F800000 then // weder unendlich noch keine Zahl
              M.Numbers := M.Numbers + [PSingle(@Raw)^];
          end;
        'h', 'd':
          begin
            if P + 8 > Last then
              Exit;
            Wide := (UInt64(ReadInt(D, P)) shl 32) or ReadInt(D, P + 4);
            Inc(P, 8);
            if Types[I] = 'h' then
              M.Numbers := M.Numbers + [Int64(Wide)]
            else if Wide and $7FF0000000000000 <> $7FF0000000000000 then
              M.Numbers := M.Numbers + [PDouble(@Wide)^];
          end;
        's', 'S':
          if ReadText(D, P, Last, Text) then
            M.Texts := M.Texts + [Text]
          else
            Exit;
        'T': M.Numbers := M.Numbers + [1.0];
        'F': M.Numbers := M.Numbers + [0.0];
        'N', 'I': ;
      else
        Exit; // unbekannte Länge
      end;
  List := List + [M];
end;

function ParseOsc(const Data: TBytes): TArray<TOscMessage>;
begin
  Result := nil;
  ReadPart(Data, 0, Length(Data), 0, Result);
end;

{ --- Empfang --- }

constructor TOscServer.Create(Controller: TController; const Post: TPostProc; Port: Word; const BindIP: string);
var
  Addr: TSockAddrIn;
  Len: Integer;
  A: TAlive;
begin
  inherited Create;
  FController := Controller;
  FPost := Post;
  A := TAlive.Create;
  A.Server := Self;
  FAlive := A;
  FSocket := socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
  FillChar(Addr, SizeOf(Addr), 0);
  Addr.sin_family := AF_INET;
  Addr.sin_port := htons(Port);
  if BindIP <> '' then
    Addr.sin_addr.S_addr := inet_addr(PAnsiChar(AnsiString(BindIP)));
  if (FSocket = INVALID_SOCKET) or (bind(FSocket, TSockAddr(Pointer(@Addr)^), SizeOf(Addr)) <> 0) then
    raise EPCDError.CreateFmt(Tr('Port %d ist nicht frei'), [Port]);
  Len := SizeOf(Addr);
  getsockname(FSocket, TSockAddr(Pointer(@Addr)^), Len);
  FPort := ntohs(Addr.sin_port);
  FReader := TReader.Create(True);
  FReader.Server := Self;
  FReader.Start;
end;

destructor TOscServer.Destroy;
begin
  if FAlive <> nil then
    (FAlive as TAlive).Server := nil;
  if FReader <> nil then
    FReader.Terminate;
  if FSocket <> INVALID_SOCKET then
    closesocket(FSocket);
  FReader.Free;
  inherited;
end;

procedure TOscServer.TReader.Execute;
var
  Len, N: Integer;
  From: TSockAddrIn;
  Data: TBytes;
  Alive: IInterface;

  procedure Deliver(const List: TArray<TOscMessage>);
  begin
    if List <> nil then
      Server.FPost(
        procedure
        var
          M: TOscMessage;
        begin
          for M in List do
            if (Alive as TAlive).Server <> nil then
              (Alive as TAlive).Server.Execute(M);
        end);
  end;

begin
  NameThreadForDebugging('OSC: Empfang');
  Alive := Server.FAlive;
  while not Terminated do
  begin
    SetLength(Data, 65536);
    Len := SizeOf(From);
    N := recvfrom(Server.FSocket, Data[0], Length(Data), 0, TSockAddr(Pointer(@From)^), Len);
    if N < 0 then
    begin
      if Terminated or ((WSAGetLastError <> WSAECONNRESET) and (WSAGetLastError <> WSAEMSGSIZE)) then
        Exit;
      Continue;
    end;
    SetLength(Data, N);
    Deliver(ParseOsc(Data));
  end;
end;

{ --- Ausführen --- }

function TOscServer.Targets(const Kind, Key: string): TArray<TFixture>;
var
  F: TFixture;
  G: TFixtureGroup;
begin
  Result := nil;
  if Kind = 'fixture' then
  begin
    for F in FController.Engine.Project.Fixtures do
      if OscName(F.Name) = Key then
        Result := Result + [F];
  end
  else if Key = 'all' then
    Result := FController.Engine.Project.Fixtures.ToArray
  else
    for G in FController.Engine.Project.Groups do
      if OscName(G.Name) = Key then
        Exit(FController.FixturesOf(G.FixtureIds));
end;

procedure TOscServer.ItemCommand(const Key, Command: string; const M: TOscMessage; Value: Double);
var
  Item: TShowItem;
begin
  for Item in FController.Engine.Project.AllItems do
  begin
    if OscName(Item.Name) <> Key then
      Continue;
    if Command = 'level' then
      FController.Engine.FadeItem(Item.Id, EnsureRange(Value, 0, 1))
    else if Value <= 0 then
      Exit // Taste losgelassen
    else if Command = 'start' then
      FController.Engine.StartItem(Item.Id)
    else if Command = 'stop' then
      FController.Engine.StopItem(Item.Id)
    else if Command = 'toggle' then
      FController.Engine.ToggleItem(Item.Id)
    else if Item is TCueList then
      if Command = 'go' then
        FController.Engine.CueGo(Item.Id)
      else if Command = 'back' then
        FController.Engine.CueBack(Item.Id)
      else if (Command = 'jump') and InRange(Value, 1, Length(TCueList(Item).Cues)) then
        FController.Engine.CueJump(Item.Id, Round(Value) - 1);
    Exit;
  end;
end;

procedure TOscServer.LightCommand(const L: TArray<TFixture>; const Attribute: string; const M: TOscMessage; Value: Double);
var
  C: Integer;
begin
  if Attribute = 'color' then
  begin
    if Length(M.Numbers) >= 3 then
      FController.SetColorOf(L, TRGB.Create(EnsureRange(M.Numbers[0], 0, 1), EnsureRange(M.Numbers[1], 0, 1),
        EnsureRange(M.Numbers[2], 0, 1)), FController.MixWhite)
    else if (M.Texts <> nil) and TryStrToInt('$' + M.Texts[0].Replace('#', ''), C) then
      FController.SetColorOf(L, TRGB.FromInt(C and $FFFFFF), FController.MixWhite);
  end
  else if M.Numbers <> nil then
    FController.SetAttributeOf(L, Attribute, EnsureRange(Value, 0, 1));
end;

procedure TOscServer.Execute(const M: TOscMessage);
var
  P: TArray<string>;
  Value: Double;
  Name: string;
begin
  FLastAddress := M.Address;
  P := M.Address.ToLower.Substring(1).Split(['/']);
  if (Length(P) < 2) or (P[0] <> 'pcdimmer') then
    Exit;
  Value := 1; // ohne Angabe gilt die Taste als gedrückt
  if M.Numbers <> nil then
    Value := M.Numbers[0];
  if Length(P) = 4 then
  begin
    Name := OscName(P[2]);
    if P[1] = 'item' then
      ItemCommand(Name, P[3], M, Value)
    else if (P[1] = 'fixture') or (P[1] = 'group') then
      LightCommand(Targets(P[1], Name), P[3], M, Value);
    Exit;
  end;
  if Length(P) <> 2 then
    Exit;
  if P[1] = 'master' then
  begin
    if M.Numbers <> nil then
      FController.Engine.Kernel.GrandMaster := EnsureRange(Value, 0, 1);
  end
  else if P[1] = 'blackout' then
    FController.Engine.Kernel.Blackout := Value > 0
  else if P[1] = 'tempo' then
  begin
    if (M.Numbers <> nil) and InRange(Value, 20, 400) and (FController.Engine.Project.Beat.Source = bsInternal) then
      FController.Engine.Kernel.SetTempo(Value);
  end
  else if Value <= 0 then
    Exit
  else if P[1] = 'stopall' then
    FController.Engine.StopAll(1000)
  else if P[1] = 'clear' then
    FController.ClearDirect
  else if P[1] = 'tap' then
    FController.Engine.Tap;
end;

end.
