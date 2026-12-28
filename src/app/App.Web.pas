unit App.Web;

{ Bedienung per Handy, Tablet oder zweitem Rechner im Browser. Die Seite liegt als
  Ressource WEBPAGE im Programm (Quelle: src\web\index.html).

  Die Anfragen kommen in eigenen Threads an; alles, was die Show betrifft, läuft im
  Hauptthread (Invoke). Die Seite fragt mit /api/live nach Änderungen; die Antwort
  wartet, bis es etwas Neues gibt. }

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.SyncObjs, System.JSON, System.Generics.Collections,
  PCD.Types, PCD.Items, PCD.Project, PCD.Http, App.Controller, App.Midi;

type
  TWebServer = class
  private type
    TSession = class
      Token: string;
      LastSeen: UInt64;
      Held: TList<TPanelButton>;
      destructor Destroy; override;
    end;
    TLock = record
      Count: Integer;
      Until_: UInt64;
    end;
  private
    FController: TController;
    FPost: TPostProc;
    FHttp: THttpServer;
    FLock: TObject; // schützt Sitzungen und Livestand
    FSessions: TObjectList<TSession>;
    FFailures: TDictionary<string, TLock>;
    FPin: string;
    FPage, FIcon: TBytes;
    FStop: TEvent;
    FLive: string;
    FLiveVersion, FShowVersion: Integer;
    FLastRequest, FNextLive: UInt64;
    FAlive: IInterface;
    function Handle(const R: THttpRequest): THttpResponse;
    function Login(const R: THttpRequest): THttpResponse;
    function WaitLive(const R: THttpRequest): THttpResponse;
    function Picture(const R: THttpRequest): THttpResponse;
    /// Führt Work im Hauptthread aus und wartet auf das Ergebnis
    function Invoke(const Work: TFunc<string>): THttpResponse;
    { Hauptthread }
    function ShowJson: string;
    function LiveJson: string;
    function ValuesJson(Body: TJSONObject): string;
    function Execute(const Token: string; Body: TJSONObject): string;
    function PanelButton(Body: TJSONObject; out B: TPanelButton): Boolean;
    procedure ReleaseHeld(S: TSession);
  public
    constructor Create(Controller: TController; const Post: TPostProc);
    destructor Destroy; override;
    procedure Start(const BindIP: string; Port: Word; const Pin: string);
    procedure Stop;
    function Running: Boolean;
    function Port: Word;
    /// Geräte, die in den letzten Sekunden Kontakt hatten
    function ClientCount: Integer;
    /// Regelmäßig im Hauptthread aufrufen
    procedure Tick(Now: UInt64);
    procedure ProjectChanged;
  end;

/// Zufällige sechsstellige Zahl
function NewPin: string;

implementation

{$R 'WebPage.res'}

uses
  PCD.Lang, System.Math, System.IOUtils, System.Types, PCD.Json, PCD.Kernel, PCD.Color, PCD.FixtureType, PCD.Patch, App.Theme;

/// Ersetzt T("…") im Skript und {{…}} im HTML durch die Texte in der Sprache des Programms
function TranslatePage(const Page: string): string;

  function Between(const Source, Before, After: string; Html: Boolean): string;
  var
    B: TStringBuilder;
    P, Start, Stop: Integer;
    Text: string;
    J: TJSONString;
  begin
    B := TStringBuilder.Create;
    try
      P := 1;
      repeat
        Start := Pos(Before, Source, P);
        Stop := Pos(After, Source, Start + Length(Before));
        if (Start = 0) or (Stop = 0) then
          Break;
        B.Append(Copy(Source, P, Start - P));
        Text := Copy(Source, Start + Length(Before), Stop - Start - Length(Before));
        if Text = 'lang' then
          Text := Language
        else
          Text := Tr(Text);
        if Html then
          B.Append(Text.Replace('&', '&amp;').Replace('"', '&quot;').Replace('<', '&lt;'))
        else
        begin
          J := TJSONString.Create(Text);
          B.Append(J.ToJSON);
          J.Free;
        end;
        P := Stop + Length(After);
      until False;
      Result := B.Append(Copy(Source, P, MaxInt)).ToString;
    finally
      B.Free;
    end;
  end;

begin
  Result := Between(Between(Page, 'T("', '")', False), '{{', '}}', True);
end;

const
  MaxSessions = 50;
  MaxFailures = 5;
  LockMs = 30000;
  SilentMs = 8000; // danach gelten gehaltene Tasten als losgelassen

type
  TAlive = class(TInterfacedObject)
  public
    Server: TWebServer;
  end;

  /// Ein Auftrag an den Hauptthread; gehört beiden Seiten
  TJob = class(TInterfacedObject)
  public
    Event: TEvent;
    Text, Error: string;
    constructor Create;
    destructor Destroy; override;
  end;

constructor TJob.Create;
begin
  inherited;
  Event := TEvent.Create(nil, True, False, '');
end;

destructor TJob.Destroy;
begin
  Event.Free;
  inherited;
end;

destructor TWebServer.TSession.Destroy;
begin
  Held.Free;
  inherited;
end;

function NewPin: string;
begin
  Result := IntToStr(100000 + TGUID.NewGuid.D1 mod 900000);
end;

function ColorText(Color: Integer): string;
begin
  if Color < 0 then
    Result := ''
  else
    Result := '#' + IntToHex(Color and $FFFFFF, 6);
end;

function ErrorResponse(Code: Integer; const Text: string): THttpResponse;
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.AddPair('error', Text);
    Result := THttpResponse.Text(Code, O.ToJSON);
  finally
    O.Free;
  end;
end;

constructor TWebServer.Create(Controller: TController; const Post: TPostProc);
var
  A: TAlive;
  R: TResourceStream;
begin
  inherited Create;
  FController := Controller;
  FPost := Post;
  FLock := TObject.Create;
  FSessions := TObjectList<TSession>.Create(True);
  FFailures := TDictionary<string, TLock>.Create;
  FStop := TEvent.Create(nil, True, False, '');
  FShowVersion := 1;
  A := TAlive.Create;
  A.Server := Self;
  FAlive := A;
  R := TResourceStream.Create(HInstance, 'WEBPAGE', RT_RCDATA);
  try
    SetLength(FPage, R.Size);
    R.ReadBuffer(FPage[0], R.Size);
    FPage := TEncoding.UTF8.GetBytes(TranslatePage(TEncoding.UTF8.GetString(FPage)));
  finally
    R.Free;
  end;
  R := TResourceStream.Create(HInstance, 'WEBICON', RT_RCDATA);
  try
    SetLength(FIcon, R.Size);
    R.ReadBuffer(FIcon[0], R.Size);
  finally
    R.Free;
  end;
end;

destructor TWebServer.Destroy;
begin
  Stop;
  if FAlive <> nil then
    (FAlive as TAlive).Server := nil;
  FStop.Free;
  FFailures.Free;
  FSessions.Free;
  FLock.Free;
  inherited;
end;

procedure TWebServer.Start(const BindIP: string; Port: Word; const Pin: string);
begin
  Stop;
  FStop.ResetEvent;
  FPin := Pin;
  FHttp := THttpServer.Create(BindIP, Port, Handle);
end;

procedure TWebServer.Stop;
var
  S: TSession;
begin
  if FHttp = nil then
    Exit;
  FStop.SetEvent;
  TMonitor.Enter(FLock);
  try
    TMonitor.PulseAll(FLock);
  finally
    TMonitor.Exit(FLock);
  end;
  FreeAndNil(FHttp);
  for S in FSessions do
    ReleaseHeld(S);
  FSessions.Clear;
  FFailures.Clear;
end;

function TWebServer.Running: Boolean;
begin
  Result := FHttp <> nil;
end;

function TWebServer.Port: Word;
begin
  Result := 0;
  if FHttp <> nil then
    Result := FHttp.Port;
end;

function TWebServer.ClientCount: Integer;
var
  S: TSession;
begin
  Result := 0;
  TMonitor.Enter(FLock);
  try
    for S in FSessions do
      Inc(Result, Ord(GetTickCount64 - S.LastSeen < 10000));
  finally
    TMonitor.Exit(FLock);
  end;
end;

procedure TWebServer.ProjectChanged;
begin
  Inc(FShowVersion);
  FNextLive := 0;
end;

procedure TWebServer.ReleaseHeld(S: TSession);
var
  B: TPanelButton;
begin
  for B in S.Held do
    FController.PanelRelease(B);
  S.Held.Clear;
end;

procedure TWebServer.Tick(Now: UInt64);
var
  Text: string;
  S: TSession;
begin
  if FHttp = nil then
    Exit;
  TMonitor.Enter(FLock);
  try
    for S in FSessions do
      if (S.Held.Count > 0) and (Now > S.LastSeen) and (Now - S.LastSeen > SilentMs) then
        ReleaseHeld(S);
    if (Now < FNextLive) or (Now > FLastRequest + 10000) then
      Exit;
  finally
    TMonitor.Exit(FLock);
  end;
  FNextLive := Now + 90;
  Text := LiveJson;
  TMonitor.Enter(FLock);
  try
    if Text <> FLive then
    begin
      FLive := Text;
      Inc(FLiveVersion);
      TMonitor.PulseAll(FLock);
    end;
  finally
    TMonitor.Exit(FLock);
  end;
end;

{ --- Anfragen (Verbindungsthreads) --- }

function TWebServer.Invoke(const Work: TFunc<string>): THttpResponse;
var
  Job: TJob;
  Keep, Alive: IInterface;
  Handles: array [0 .. 1] of THandle;
begin
  Job := TJob.Create;
  Keep := Job;
  Alive := FAlive;
  FPost(
    procedure
    begin
      try
        if ((Alive as TAlive).Server <> nil) and (Alive as TAlive).Server.Running then
          (Keep as TJob).Text := Work()
        else
          (Keep as TJob).Error := Tr('beendet');
      except
        on E: Exception do
          (Keep as TJob).Error := E.Message;
      end;
      (Keep as TJob).Event.SetEvent;
    end);
  Handles[0] := Job.Event.Handle;
  Handles[1] := FStop.Handle;
  if WaitForMultipleObjects(2, @Handles, False, 3000) <> WAIT_OBJECT_0 then
    Exit(ErrorResponse(503, Tr('PC_DIMMER antwortet gerade nicht.')));
  if Job.Error <> '' then
    Result := ErrorResponse(400, Job.Error)
  else
    Result := THttpResponse.Text(200, Job.Text);
end;

function TWebServer.Login(const R: THttpRequest): THttpResponse;
var
  V: TJSONValue;
  Pin: string;
  L: TLock;
  S: TSession;
begin
  Pin := '';
  V := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(R.Body));
  try
    if V is TJSONObject then
      Pin := TJSONObject(V).Str('pin').Trim;
  finally
    V.Free;
  end;
  TMonitor.Enter(FLock);
  try
    if not FFailures.TryGetValue(R.Peer, L) then
      L := Default(TLock);
    if GetTickCount64 < L.Until_ then
      Exit(ErrorResponse(429, Tr('Zu viele falsche Versuche. Bitte eine halbe Minute warten.')));
    if Pin <> FPin then
    begin
      Inc(L.Count);
      if L.Count >= MaxFailures then
      begin
        L.Count := 0;
        L.Until_ := GetTickCount64 + LockMs;
      end;
      if FFailures.Count > 1000 then
        FFailures.Clear;
      FFailures.AddOrSetValue(R.Peer, L);
      Exit(ErrorResponse(403, Tr('Diese PIN stimmt nicht.')));
    end;
    FFailures.Remove(R.Peer);
    if FSessions.Count >= MaxSessions then
    begin
      // die am längsten stille Sitzung ohne gehaltene Tasten weicht
      S := nil;
      for var C in FSessions do
        if (C.Held.Count = 0) and ((S = nil) or (C.LastSeen < S.LastSeen)) then
          S := C;
      if S = nil then
        Exit(ErrorResponse(503, Tr('Zu viele Geräte sind angemeldet.')));
      FSessions.Remove(S);
    end;
    S := TSession.Create;
    S.Held := TList<TPanelButton>.Create;
    S.Token := (TGUID.NewGuid.ToString + TGUID.NewGuid.ToString).Replace('{', '').Replace('}', '').Replace('-', '');
    S.LastSeen := GetTickCount64;
    FSessions.Add(S);
    Result := THttpResponse.Text(200, '{"token":"' + S.Token + '"}');
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TWebServer.WaitLive(const R: THttpRequest): THttpResponse;
var
  Known: Integer;
  Start: UInt64;
begin
  Known := StrToIntDef(R.Param('v'), -1);
  Start := GetTickCount64;
  TMonitor.Enter(FLock);
  try
    while ((FLiveVersion = Known) or (FLive = '')) and (GetTickCount64 - Start < 4000) and
      (FStop.WaitFor(0) <> wrSignaled) do
      TMonitor.Wait(FLock, 1000);
    if FLive = '' then
      Exit(ErrorResponse(503, Tr('PC_DIMMER antwortet gerade nicht.')));
    Result := THttpResponse.Text(200, Format('{"v":%d,%s', [FLiveVersion, FLive.Substring(1)]));
  finally
    TMonitor.Exit(FLock);
  end;
end;

function TWebServer.Picture(const R: THttpRequest): THttpResponse;
var
  Name, Kind: string;
begin
  Name := R.Param('name');
  // Der Bildspeicher gehört dem Hauptthread
  Result := Invoke(
    function: string
    begin
      Result := GoboImageFile(Name);
    end);
  if Result.Code <> 200 then
    Exit;
  Name := TEncoding.UTF8.GetString(Result.Body);
  Kind := ExtractFileExt(Name).ToLower;
  if (Name = '') or not TFile.Exists(Name) then
    Exit(ErrorResponse(404, Tr('nicht vorhanden')));
  if Kind = '.png' then
    Kind := 'image/png'
  else if (Kind = '.jpg') or (Kind = '.jpeg') then
    Kind := 'image/jpeg'
  else if Kind = '.gif' then
    Kind := 'image/gif'
  else if Kind = '.bmp' then
    Kind := 'image/bmp'
  else
    Exit(ErrorResponse(404, Tr('nicht vorhanden')));
  Result.ContentType := Kind;
  Result.CacheSeconds := 86400;
  Result.Body := TFile.ReadAllBytes(Name);
end;

function TWebServer.Handle(const R: THttpRequest): THttpResponse;
var
  S: TSession;
  Known: Boolean;
  V: TJSONValue;
  Body: TJSONObject;
  Token: string;
begin
  if R.Method = 'GET' then
  begin
    if (R.Path = '/') or (R.Path = '/index.html') then
    begin
      Result := THttpResponse.Text(200, '', 'text/html; charset=utf-8');
      Result.Body := FPage;
      Exit;
    end;
    if R.Path = '/icon.png' then
    begin
      Result := THttpResponse.Text(200, '', 'image/png');
      Result.Body := FIcon;
      Exit;
    end;
    if R.Path = '/gobo' then
      Exit(Picture(R));
  end;
  if (R.Method = 'POST') and (R.Path = '/api/login') then
    Exit(Login(R));
  if not R.Path.StartsWith('/api/') then
    Exit(ErrorResponse(404, Tr('nicht vorhanden')));

  Known := False;
  TMonitor.Enter(FLock);
  try
    for S in FSessions do
      if S.Token = R.Token then
      begin
        Known := True;
        S.LastSeen := GetTickCount64;
        FLastRequest := S.LastSeen;
      end;
  finally
    TMonitor.Exit(FLock);
  end;
  if not Known then
    Exit(ErrorResponse(401, Tr('Bitte neu anmelden.')));

  if R.Method = 'GET' then
  begin
    if R.Path = '/api/live' then
      Exit(WaitLive(R));
    if R.Path = '/api/show' then
      Exit(Invoke(ShowJson));
  end
  else if (R.Path = '/api/do') or (R.Path = '/api/values') then
  begin
    V := TJSONObject.ParseJSONValue(TEncoding.UTF8.GetString(R.Body));
    if not(V is TJSONObject) then
    begin
      V.Free;
      Exit(ErrorResponse(400, Tr('Unverständliche Anfrage')));
    end;
    Body := TJSONObject(V);
    Token := R.Token;
    if R.Path = '/api/do' then
      Exit(Invoke(
        function: string
        begin
          try
            Result := Execute(Token, Body);
          finally
            Body.Free;
          end;
        end))
    else
      Exit(Invoke(
        function: string
        begin
          try
            Result := ValuesJson(Body);
          finally
            Body.Free;
          end;
        end));
  end;
  Result := ErrorResponse(404, Tr('nicht vorhanden'));
end;

{ --- Hauptthread --- }

function StringArray(const L: TArray<string>): TJSONArray;
var
  T: string;
begin
  Result := TJSONArray.Create;
  for T in L do
    Result.Add(T);
end;

function TWebServer.ShowJson: string;
var
  Root, O, K, TypeList: TJSONObject;
  A, L, Tiles: TJSONArray;
  P: TPanelPage;
  B: TPanelButton;
  Item: TShowItem;
  C: TCue;
  F: TFixture;
  G: TFixtureGroup;
  D: TDeviceControl;
  T: TFixtureRange;
  Area: TCalibration;
  Color: TRGB;
begin
  Root := TJSONObject.Create;
  try
    Root.AddPair('s', TJSONNumber.Create(FShowVersion));
    if FController.FileName = '' then
      Root.AddPair('title', Tr('Neues Projekt'))
    else
      Root.AddPair('title', TPath.GetFileNameWithoutExtension(FController.FileName));
    A := TJSONArray.Create;
    Root.AddPair('panels', A);
    for P in FController.Engine.Project.Panels do
    begin
      O := TJSONObject.Create;
      A.Add(O);
      O.AddPair('id', P.Id);
      O.AddPair('name', P.Name);
      O.AddPair('cols', TJSONNumber.Create(P.Columns));
      O.AddPair('rows', TJSONNumber.Create(P.Rows));
      L := TJSONArray.Create;
      O.AddPair('keys', L);
      for B in P.Buttons do
      begin
        K := TJSONObject.Create;
        L.Add(K);
        K.AddPair('c', TJSONNumber.Create(B.Column));
        K.AddPair('r', TJSONNumber.Create(B.Row));
        K.AddPair('fader', TJSONBool.Create(B.Action in FaderActions));
        K.AddPair('hold', TJSONBool.Create(B.Action = paFlash));
        K.AddPair('danger', TJSONBool.Create(B.Action = paBlackout));
        K.AddPair('color', ColorText(B.Color));
      end;
    end;
    A := TJSONArray.Create;
    Root.AddPair('items', A);
    for Item in FController.Engine.Project.AllItems do
    begin
      O := TJSONObject.Create;
      A.Add(O);
      O.AddPair('id', Item.Id);
      O.AddPair('name', Item.Name);
      O.AddPair('kind', ItemKindNames[Item.Kind]); // Schlüssel, die Seite übersetzt ihn
      O.AddPair('info', FController.ItemInfo(Item));
      if Item is TScene then
        O.AddPair('cat', TScene(Item).Category);
      L := TJSONArray.Create;
      O.AddPair('colors', L);
      for Color in FController.ItemColors(Item) do
        L.Add(ColorText(Color.ToInt));
      if Item is TCueList then
      begin
        L := TJSONArray.Create;
        O.AddPair('cues', L);
        for C in TCueList(Item).Cues do
          L.Add(C.Name);
      end;
    end;
    TypeList := TJSONObject.Create;
    Root.AddPair('types', TypeList);
    A := TJSONArray.Create;
    Root.AddPair('fixtures', A);
    for F in FController.Engine.Project.Fixtures do
    begin
      O := TJSONObject.Create;
      A.Add(O);
      O.AddPair('id', F.Id);
      O.AddPair('name', F.Name);
      O.AddPair('type', F.FixtureType.Key);
      // So weit darf es über die Ecken der Kalibrierung hinausgehen
      F.GetArea(Area);
      if Area.Extra > 0 then
        O.AddPair('extra', TJSONNumber.Create(Round(Area.Extra * 1000)));
      if TypeList.GetValue(F.FixtureType.Key) <> nil then
        Continue;
      O := TJSONObject.Create;
      TypeList.AddPair(F.FixtureType.Key, O);
      O.AddPair('color', TJSONBool.Create(CanSetColor(F.FixtureType)));
      L := TJSONArray.Create;
      O.AddPair('controls', L);
      for D in TController.DeviceControls(F.FixtureType) do
      begin
        K := TJSONObject.Create;
        L.Add(K);
        K.AddPair('a', D.Attribute);
        K.AddPair('t', D.Title);
        case D.Kind of
          ckPan: K.AddPair('k', 'pan');
          ckTilt: K.AddPair('k', 'tilt');
          ckRed, ckGreen, ckBlue, ckCyan, ckMagenta, ckYellow: K.AddPair('k', 'mix');
        end;
        case D.Style of
          fsStrobe: K.AddPair('s', 'strobe');
          fsRotation: K.AddPair('s', Tr('rot'));
          fsTiles:
            begin
              Tiles := TJSONArray.Create;
              K.AddPair('tiles', Tiles);
              for T in D.Tiles do
              begin
                O := TJSONObject.Create;
                Tiles.Add(O);
                O.AddPair('t', T.Title);
                O.AddPair('from', TJSONNumber.Create(T.ValueFrom));
                O.AddPair('to', TJSONNumber.Create(T.ValueTo));
                O.AddPair('v', TJSONNumber.Create(Round(T.Middle * 65535)));
                if T.Color >= 0 then
                  O.AddPair('c', ColorText(T.Color));
                if (T.Image <> '') and (GoboImageFile(T.Image) <> '') then
                  O.AddPair('img', T.Image);
              end;
            end;
        end;
      end;
    end;
    Root.AddPair('beat', TJSONBool.Create(FController.Engine.Project.Beat.Source = bsManual));
    A := TJSONArray.Create;
    Root.AddPair('groups', A);
    for G in FController.Engine.Project.Groups do
    begin
      O := TJSONObject.Create;
      A.Add(O);
      O.AddPair('id', G.Id);
      O.AddPair('name', G.Name);
      O.AddPair('ids', StringArray(G.FixtureIds));
    end;
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function TWebServer.LiveJson: string;
var
  Root, O: TJSONObject;
  A, L: TJSONArray;
  P: TPanelPage;
  B: TPanelButton;
  St: TPanelState;
  Item: TShowItem;
  F: TFixture;
  V: TFixtureVisual;
  C, M: TRGB;
  Playing: TArray<TPlaybackInfo>;
  Values: TArray<Single>;
  Remain: Double;
  Master: Single;
begin
  Root := TJSONObject.Create;
  try
    Playing := FController.Engine.Kernel.GetPlaybacks;
    Root.AddPair('s', TJSONNumber.Create(FShowVersion));
    Root.AddPair('master', TJSONNumber.Create(Round(FController.Engine.Kernel.GrandMaster * 1000)));
    Root.AddPair('blackout', TJSONBool.Create(FController.Engine.Kernel.Blackout));
    Root.AddPair('direct', TJSONNumber.Create(FController.DirectCount));
    O := TJSONObject.Create;
    Root.AddPair('items', O);
    for Item in FController.Engine.Project.AllItems do
      if FController.Engine.IsActive(Item.Id) then
        O.AddPair(Item.Id, TJSONNumber.Create(Round(FController.Engine.ItemLevel(Item.Id) * 1000)));
    O := TJSONObject.Create;
    Root.AddPair('cues', O);
    for Item in FController.Engine.Project.Flows do
      if (Item.Kind = ikCueList) and (FController.Engine.CueIndex(Item.Id) >= 0) then
      begin
        L := TJSONArray.Create;
        O.AddPair(Item.Id, L);
        L.Add(FController.Engine.CueIndex(Item.Id));
        Remain := FController.Engine.CueRemainingMs(Item.Id);
        L.Add(IfThen(Remain < 0, -1, Ceil(Remain / 1000)));
      end;
    A := TJSONArray.Create;
    Root.AddPair('panels', A);
    for P in FController.Engine.Project.Panels do
    begin
      L := TJSONArray.Create;
      A.Add(L);
      for B in P.Buttons do
      begin
        St := FController.PanelState(B, Playing);
        L.Add(St.Title);
        L.Add(St.Sub);
        L.Add(Ord(St.Active));
        L.Add(Round(St.Value * 1000));
      end;
    end;
    A := TJSONArray.Create;
    Root.AddPair('colors', A);
    Values := FController.Engine.Kernel.GetValues;
    Master := FController.Engine.Kernel.GrandMaster;
    if FController.Engine.Kernel.Blackout then
      Master := 0;
    for F in FController.Engine.Project.Fixtures do
    begin
      V := ComputeVisual(F, FController.Engine.Patch, Values, Master);
      M := TRGB.Create(0, 0, 0);
      for C in V.Cells do
      begin
        M.R := Max(M.R, C.R);
        M.G := Max(M.G, C.G);
        M.B := Max(M.B, C.B);
      end;
      A.Add(ColorText(M.ToInt));
    end;
    Result := Root.ToJSON;
  finally
    Root.Free;
  end;
end;

function Strings(Body: TJSONObject; const Name: string): TArray<string>;
var
  V: TJSONValue;
begin
  Result := nil;
  if Body.GetValue(Name) is TJSONArray then
    for V in TJSONArray(Body.GetValue(Name)) do
      if V is TJSONString then
        Result := Result + [V.Value];
end;

/// Aktuelle Werte der Eigenschaften (0..65535) des ersten Geräts, das sie hat
function TWebServer.ValuesJson(Body: TJSONObject): string;
var
  O: TJSONObject;
  F: TFixture;
  D: TDeviceControl;
  Direct: TJSONArray;
  Value: Double;
begin
  O := TJSONObject.Create;
  try
    Direct := TJSONArray.Create;
    for F in FController.FixturesOf(Strings(Body, 'ids')) do
      for D in TController.DeviceControls(F.FixtureType) do
      begin
        if O.GetValue(D.Attribute) <> nil then
          Continue;
        Value := FController.Engine.GetAttribute(F.Id, D.Attribute);
        if (Value < 0) and (FController.Engine.FindParams(F.Id, D.Attribute) = nil) then
          Continue;
        O.AddPair(D.Attribute, TJSONNumber.Create(Round(Value * 65535)));
        if FController.IsDirect(F.Id, D.Attribute) then
          Direct.Add(D.Attribute);
      end;
    O.AddPair('$direct', Direct);
    Result := O.ToJSON;
  finally
    O.Free;
  end;
end;

function TWebServer.PanelButton(Body: TJSONObject; out B: TPanelButton): Boolean;
var
  P: TPanelPage;
  I: Integer;
begin
  P := FController.Engine.Project.FindPanel(Body.Str('page'));
  Result := P <> nil;
  if not Result then
    Exit;
  I := P.ButtonAt(Body.Int('c'), Body.Int('r'));
  Result := I >= 0;
  if Result then
    B := P.Buttons[I];
end;

function TWebServer.Execute(const Token: string; Body: TJSONObject): string;
var
  What, Id: string;
  Value: Double;
  B: TPanelButton;
  S, Session: TSession;
  I: Integer;
  L: TArray<TFixture>;
begin
  Result := '{}';
  What := Body.Str('do');
  Id := Body.Str('id');
  Value := EnsureRange(Body.Num('v'), 0, 1);
  if IsAimKey(Body.Str('a')) then
    Value := ClampAim(Body.Num('v'));
  FNextLive := 0;

  if (What = 'press') or (What = 'release') then
  begin
    Session := nil;
    TMonitor.Enter(FLock);
    try
      for S in FSessions do
        if S.Token = Token then
          Session := S;
    finally
      TMonitor.Exit(FLock);
    end;
    if Session = nil then
      Exit;
    if What = 'press' then
    begin
      if PanelButton(Body, B) then
      begin
        FController.PanelPress(B);
        if B.Action = paFlash then
          Session.Held.Add(B);
      end;
    end
    else
      // auch wenn die Taste inzwischen anders belegt ist
      for I := Session.Held.Count - 1 downto 0 do
        if (Session.Held[I].Column = Body.Int('c')) and (Session.Held[I].Row = Body.Int('r')) then
        begin
          FController.PanelRelease(Session.Held[I]);
          Session.Held.Delete(I);
        end;
    Exit;
  end;
  if What = 'panelfader' then
  begin
    if PanelButton(Body, B) then
      FController.PanelFader(B, Value);
    Exit;
  end;
  if What = 'master' then
    FController.Engine.Kernel.GrandMaster := Value
  else if What = 'blackout' then
    FController.Engine.Kernel.Blackout := Body.Bool('on')
  else if What = 'stopall' then
    FController.Engine.StopAll(1000)
  else if What = 'tap' then
    FController.Engine.Tap
  else if What = 'clear' then
    FController.ClearDirect
  else if (What = 'attr') or (What = 'free') or (What = 'color') then
  begin
    L := FController.FixturesOf(Strings(Body, 'ids'));
    if What = 'attr' then
      FController.SetAttributeOf(L, Body.Str('a'), Value)
    else if What = 'free' then
      FController.ReleaseAttributeOf(L, Body.Str('a'))
    else
      FController.SetColorOf(L, TRGB.FromInt(StrToIntDef('$' + Body.Str('c').Replace('#', ''), 0)),
        FController.MixWhite);
  end
  else if FController.Engine.Project.FindItem(Id) = nil then
    raise EPCDError.Create(Tr('Dieses Element gibt es nicht mehr.'))
  else if What = 'toggle' then
    FController.Engine.ToggleItem(Id)
  else if What = 'fade' then
    FController.Engine.FadeItem(Id, Value)
  else if What = 'stop' then
    FController.Engine.StopItem(Id)
  else if What = 'go' then
    FController.Engine.CueGo(Id)
  else if What = 'back' then
    FController.Engine.CueBack(Id)
  else if What = 'jump' then
    FController.Engine.CueJump(Id, Body.Int('n'))
  else
    raise EPCDError.Create(Tr('Unbekannter Befehl'));
end;

end.
