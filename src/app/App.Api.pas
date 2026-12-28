unit App.Api;

{ Steuerung durch andere Programme und KI-Modelle.

  TLightApi führt die Befehle aus PCD.Tools aus: im Hauptthread und über TController, damit
  Rückgängig und alle übrigen Bedienwege weiter stimmen. TApiServer stellt sie im Netzwerk
  bereit, als einfaches HTTP mit JSON (/api/v1/…) und als MCP (/mcp). }

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.SyncObjs, System.JSON, PCD.Types, PCD.Items, PCD.Project,
  PCD.FixtureType, PCD.Color, PCD.Kernel, PCD.Aim, PCD.Tools, PCD.Http, App.Controller, App.Midi;

type
  TLightApi = class
  private
    FController: TController;
    FNotes: TStringList; // Hinweise zum laufenden Befehl
    FAimed: TJSONArray; // wo die gerichteten Strahlen auftreffen
    function Project: TProject;
    procedure Fail(const Text: string);
    procedure Note(const Text: string);
    procedure NoteFor(F: TFixture; const Text: string);
    function NearestPoint(F: TFixture; const Target: TVec; out Pan, Tilt: Double): Boolean;
    function FixturesOf(Targets: TJSONArray): TArray<TFixture>;
    function FindItem(const Key: string; Kinds: TItemKinds): TShowItem;
    function StagePoint(O: TJSONObject; out X, Y: Double): Boolean;
    procedure CheckAllowed(C: TFixtureChannel; Value: Double; Rapid: Boolean);
    procedure AddFunctions(Scene: TScene; const Fixtures: TArray<TFixture>; O: TJSONObject);
    procedure AddLights(Scene: TScene; Lights: TJSONArray);
    procedure AddPixels(Scene: TScene; const Fixtures: TArray<TFixture>; O: TJSONObject);
    function AimFixture(Scene: TScene; F: TFixture; O: TJSONObject): Boolean;
    function HitJson(const Hit: THit): TJSONObject;
    function MovingFixtures(const Fixtures: TArray<TFixture>): TArray<TFixture>;
    function StageJson: TJSONObject;
    function TypeJson(T: TFixtureType): TJSONObject;
    function LookJson: TJSONObject;
    function ListJson: TJSONObject;
    function ItemJson(Item: TShowItem): TJSONObject;
    procedure SetLight(Args: TJSONObject);
    procedure Run(Args: TJSONObject);
    procedure FillScene(S: TScene; Args: TJSONObject);
    procedure FillEffect(E: TEffect; Args: TJSONObject);
    procedure FillSequence(S: TSequence; Args: TJSONObject);
    procedure FillCueList(L: TCueList; Args: TJSONObject);
    function CreateItem(Kind: TItemKind; Args: TJSONObject): TJSONObject;
    procedure ReleaseManual(Item: TShowItem);
    procedure DeleteItem(const Id: string);
    procedure Undo;
  public
    Level: TApiLevel;
    /// Strobe, schnelles Blinken und Nebel
    AllowStrobe: Boolean;
    /// Meldung für die Statuszeile, was gerade geändert wurde
    OnNote: TProc<string>;
    constructor Create(Controller: TController);
    destructor Destroy; override;
    /// Liefert JSON. EPCDError mit verständlichem Text, wenn etwas nicht geht
    function Call(const Tool: string; Args: TJSONObject): string;
  end;

  TApiServer = class
  private
    FPost: TPostProc;
    FHttp: THttpServer;
    FApi: TLightApi;
    FKey: string;
    FStop: TEvent;
    FAlive: IInterface;
    FLastContact: UInt64;
    function Handle(const R: THttpRequest): THttpResponse;
    /// Führt den Befehl im Hauptthread aus und wartet auf das Ergebnis
    function Invoke(const Tool: string; Args: TJSONObject): string;
  public
    constructor Create(Controller: TController; const Post: TPostProc);
    destructor Destroy; override;
    procedure Start(const BindIP: string; Port: Word; const Key: string);
    procedure Stop;
    function Running: Boolean;
    function Port: Word;
    /// Ein Programm hat sich in den letzten Minuten gemeldet
    function Connected(Now: UInt64): Boolean;
    property Api: TLightApi read FApi;
  end;

/// Zufälliger Schlüssel mit 128 Bit
function NewApiKey: string;
/// Hat eine KI das Element angelegt?
function IsAiItem(Item: TShowItem): Boolean;

implementation

uses
  PCD.Lang, System.Math, System.StrUtils, System.Generics.Collections, Vcl.Forms, PCD.Json, PCD.Flow, PCD.Mcp,
  PCD.Output;

const
  MaxAimed = 24; // so viele Auftreffpunkte nennt eine Antwort

const
  KindKeys: array [TApiLevel] of string = ('read', 'control', 'program');
  RapidMs = 300; // schnelleres Blinken gilt als Strobe
  ContactMs = 180000;
  BusyMs = 10000;

function NewApiKey: string;
begin
  Result := LowerCase(TGUID.NewGuid.ToString.Replace('-', '').Replace('{', '').Replace('}', ''));
end;

function IsAiItem(Item: TShowItem): Boolean;
begin
  // in jeder Sprache des Programms
  Result := MatchText(Item.Category, ['KI', 'AI', 'IA']);
end;

{ --- Angaben prüfen --- }

/// Prüft gegen das Schema aus PCD.Tools, soweit es dort benutzt wird
procedure Validate(V: TJSONValue; Schema: TJSONObject; const Path: string);

  procedure Bad(const Text: string);
  begin
    raise EPCDError.Create(IfThen(Path = '', 'Angaben', Path) + ': ' + Text);
  end;

var
  Kind: string;
  P: TJSONPair;
  Props: TJSONObject;
  E: TJSONValue;
  I: Integer;
  Found: Boolean;
  D: Double;
begin
  Kind := Schema.Str('type');
  if Kind = 'object' then
  begin
    if not(V is TJSONObject) then
      Bad('hier wird ein JSON-Objekt erwartet');
    Props := Schema.Obj('properties');
    if Props = nil then
      Exit;
    for P in TJSONObject(V) do
    begin
      if Props.GetValue(P.JsonString.Value) = nil then
        Bad(Format('"%s" gibt es hier nicht', [P.JsonString.Value]));
      Validate(P.JsonValue, Props.GetValue(P.JsonString.Value) as TJSONObject,
        Path + IfThen(Path <> '', '.') + P.JsonString.Value);
    end;
    if Schema.Arr('required') <> nil then
      for E in Schema.Arr('required') do
        if TJSONObject(V).GetValue(E.Value) = nil then
          Bad(Format('"%s" fehlt', [E.Value]));
  end
  else if Kind = 'array' then
  begin
    if not(V is TJSONArray) then
      Bad('hier wird eine Liste erwartet');
    if not InRange(TJSONArray(V).Count, Schema.Int('minItems'), Schema.Int('maxItems', 10000)) then
      Bad(Format('%d Einträge sind nicht möglich', [TJSONArray(V).Count]));
    for I := 0 to TJSONArray(V).Count - 1 do
      Validate(TJSONArray(V).Items[I], Schema.Obj('items'), Format('%s[%d]', [Path, I]));
  end
  else if (Kind = 'number') or (Kind = 'integer') then
  begin
    if not(V is TJSONNumber) then
      Bad('hier wird eine Zahl erwartet');
    D := TJSONNumber(V).AsDouble;
    if IsNan(D) or IsInfinite(D) or (D < Schema.Num('minimum', -1E9)) or (D > Schema.Num('maximum', 1E9)) then
      Bad(Format('erlaubt ist %s bis %s', [FloatToStr(Schema.Num('minimum', -1E9), TFormatSettings.Invariant),
        FloatToStr(Schema.Num('maximum', 1E9), TFormatSettings.Invariant)]));
  end
  else if Kind = 'boolean' then
  begin
    if not(V is TJSONBool) then
      Bad('hier wird true oder false erwartet');
  end
  else if Kind = 'string' then
  begin
    if not(V is TJSONString) or (V is TJSONNumber) then
      Bad('hier wird ein Text erwartet');
    if Length(V.Value) > 2000 then
      Bad('der Text ist zu lang');
    if Schema.Arr('enum') <> nil then
    begin
      Found := False;
      for E in Schema.Arr('enum') do
        Found := Found or (E.Value = V.Value);
      if not Found then
        Bad(Format('"%s" gibt es nicht. Möglich: %s', [V.Value, Schema.Arr('enum').ToJSON]));
    end;
  end;
end;

function ColorFromText(const Text, Name: string): TRGB;
var
  N: Integer;
begin
  if (Length(Text) <> 7) or (Text[1] <> '#') or not TryStrToInt('$' + Copy(Text, 2, 6), N) then
    raise EPCDError.CreateFmt('%s: Farben bitte als #RRGGBB angeben, nicht "%s"', [Name, Text]);
  Result := TRGB.FromInt(N);
end;

function ColorOf(O: TJSONObject; const Name: string): TRGB;
begin
  Result := ColorFromText(O.Str(Name), Name);
end;

function ColorText(const C: TRGB): string;
begin
  Result := '#' + IntToHex(C.ToInt and $FFFFFF, 6);
end;

function Rounded(Value: Double; Digits: Integer = 1): Double;
begin
  Result := RoundTo(Value, -Digits);
end;

function Strings(A: TJSONArray): TArray<string>;
var
  V: TJSONValue;
begin
  Result := nil;
  if A <> nil then
    for V in A do
      Result := Result + [V.Value];
end;

function ToList(const Items: TArray<string>): TJSONArray;
var
  S: string;
begin
  Result := TJSONArray.Create;
  for S in Items do
    Result.Add(S);
end;

{ --- TLightApi --- }

constructor TLightApi.Create(Controller: TController);
begin
  inherited Create;
  FController := Controller;
  FNotes := TStringList.Create;
  FAimed := TJSONArray.Create;
  Level := alProgram;
end;

destructor TLightApi.Destroy;
begin
  FNotes.Free;
  FAimed.Free;
  inherited;
end;

function TLightApi.Project: TProject;
begin
  Result := FController.Engine.Project;
end;

procedure TLightApi.Fail(const Text: string);
begin
  raise EPCDError.Create(Text);
end;

procedure TLightApi.Note(const Text: string);
begin
  if FNotes.IndexOf(Text) < 0 then
    FNotes.Add(Text);
end;

function TLightApi.FixturesOf(Targets: TJSONArray): TArray<TFixture>;
var
  Key: string;
  F: TFixture;
  G: TFixtureGroup;
  Found: Boolean;
  List: TArray<TFixture>;
  Named: Integer;

  procedure Add(F: TFixture);
  var
    X: TFixture;
  begin
    Found := True;
    for X in List do
      if X = F then
        Exit;
    List := List + [F];
  end;

begin
  List := nil;
  for Key in Strings(Targets) do
  begin
    Found := False;
    Named := 0;
    for F in Project.Fixtures do
      if (F.Id = Key) or SameText(F.Name, Key) then
      begin
        Add(F);
        Inc(Named);
      end;
    for G in Project.Groups do
      if (G.Id = Key) or SameText(G.Name, Key) then
      begin
        for F in FController.FixturesOf(G.FixtureIds) do
          Add(F);
        Inc(Named);
      end;
    if Named > 1 then
      Note(Format('"%s" heißt mehr als ein Gerät oder eine Gruppe, gemeint waren jetzt alle davon. Mit der id ist es eindeutig.', [Key]));
    if not Found then
      for F in Project.Fixtures do
        if SameText(Key, 'all') or SameText(Key, 'heads') and F.CanCalibrate or
          SameText(Key, 'heads_hanging') and F.CanCalibrate and F.Hanging or
          SameText(Key, 'heads_standing') and F.CanCalibrate and not F.Hanging or
          SameText(Key, 'pixels') and (F.FixtureType.CellCount > 1) or
          (F.Role <> frNone) and SameText(Key, FixtureRoleKeys[F.Role]) then
          Add(F);
    if not Found then
      Fail(Format('Das Ziel "%s" gibt es nicht. Ids, Namen, Gruppen und Aufgaben stehen in get_stage.', [Key]));
  end;
  Result := List;
end;

function TLightApi.FindItem(const Key: string; Kinds: TItemKinds): TShowItem;
var
  I: TShowItem;
begin
  Result := Project.FindItem(Key);
  if Result = nil then
    for I in Project.AllItems do
      if SameText(I.Name, Key) and (I.Kind in Kinds) then
        Result := I;
  if Result = nil then
    Fail(Format('Das Element "%s" gibt es nicht. Vorhandenes steht in list_items.', [Key]));
  if not(Result.Kind in Kinds) then
    Fail(Format('"%s" ist hier nicht möglich, das ist eine Art "%s".', [Result.Name, ItemKindKeys[Result.Kind]]));
end;

/// Meter von der Bühnenmitte -> 0..1 über die Bühne, bis MaxExtra darüber hinaus
function TLightApi.StagePoint(O: TJSONObject; out X, Y: Double): Boolean;
begin
  Result := O <> nil;
  if not Result then
    Exit;
  X := O.Num('x') / Project.StageWidth + 0.5;
  Y := O.Num('y') / Project.StageDepth + 0.5;
  if not InRange(X, -MaxExtra - 0.001, 1 + MaxExtra + 0.001) or not InRange(Y, -MaxExtra - 0.001, 1 + MaxExtra + 0.001) then
    Fail(Format('Der Punkt liegt zu weit außerhalb der Bühne. Möglich: x von -%0:.1f bis %0:.1f, y von -%1:.1f bis %1:.1f.',
      [Project.StageWidth * (0.5 + MaxExtra), Project.StageDepth * (0.5 + MaxExtra)], TFormatSettings.Invariant));
  X := ClampAim(X);
  Y := ClampAim(Y);
end;

/// Derselbe Hinweis für mehrere Geräte wird eine Zeile: "Spot 1, Spot 2: …"
procedure TLightApi.NoteFor(F: TFixture; const Text: string);
var
  I: Integer;
begin
  for I := 0 to FNotes.Count - 1 do
    if FNotes[I].EndsWith(': ' + Text) then
    begin
      if not (', ' + FNotes[I]).Contains(', ' + F.Name + ': ') and not (', ' + FNotes[I]).Contains(', ' + F.Name + ', ') then
        FNotes[I] := FNotes[I].Substring(0, FNotes[I].Length - Length(Text) - 2) + ', ' + F.Name + ': ' + Text;
      Exit;
    end;
  Note(F.Name + ': ' + Text);
end;

/// Sucht zwischen Target und der Bühnenmitte die erste Stelle, die das Gerät erreicht. Zuerst
/// senkrecht, damit der Strahl an einer Wand bleibt
function TLightApi.NearestPoint(F: TFixture; const Target: TVec; out Pan, Tilt: Double): Boolean;
const
  Steps = 40;
var
  I: Integer;
  Foot, Middle: TVec;
begin
  Foot := TVec.Create(Target.X, Target.Y, StagePlane(Project, F));
  Middle := TVec.Create(Project.StageWidth / 2, Project.StageDepth / 2, Foot.Z);
  for I := 1 to Steps do
    if PointAt(Project, F, Target + (Foot - Target) * (I / Steps), Pan, Tilt) then
      Exit(True);
  for I := 1 to Steps do
    if PointAt(Project, F, Foot + (Middle - Foot) * (I / Steps), Pan, Tilt) then
      Exit(True);
  Result := False;
end;

function TLightApi.HitJson(const Hit: THit): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.PutNum('x', Rounded(Hit.P.X - Project.StageWidth / 2));
  Result.PutNum('y', Rounded(Hit.P.Y - Project.StageDepth / 2));
  Result.PutNum('z', Rounded(Hit.P.Z));
  Result.PutStr('surface', SurfaceKeys[Hit.Surface]);
end;

/// Richtet ein Gerät auf den Punkt in O und merkt für die Antwort, wo der Strahl auftrifft
function TLightApi.AimFixture(Scene: TScene; F: TFixture; O: TJSONObject): Boolean;
var
  Target: TVec;
  Pan, Tilt: Double;
  B: TBeam;
  R: TJSONObject;
begin
  Target := TVec.Create(O.Num('x') + Project.StageWidth / 2, O.Num('y') + Project.StageDepth / 2, O.Num('z', StagePlane(Project, F)));
  Result := PointAt(Project, F, Target, Pan, Tilt);
  if not Result then
  begin
    // Im Raum so nah heran wie möglich, bei Unsinnigem gar nicht
    if InRange(Target.X, -0.01, Project.StageWidth + 0.01) and InRange(Target.Y, -0.01, Project.StageDepth + AudienceDepth) and
      InRange(Target.Z, -0.01, Project.StageHeight + 0.01) then
      Result := NearestPoint(F, Target, Pan, Tilt);
    if Result then
      NoteFor(F, 'erreicht einen Punkt nicht ganz und strahlt so nah heran wie möglich, siehe aimed.' + IfThen(F.CanAim, '',
        ' Zurzeit gilt ein anderer Bewegungsbereich als die Bühnenkalibrierung, der Nutzer kann ihn unter Einrichten umschalten.'))
    else
    begin
      NoteFor(F, 'erreicht diesen Punkt nicht und wurde nicht gerichtet.');
      Exit;
    end;
  end;
  Scene.SetValue(F.Id, 'pan', Pan);
  Scene.SetValue(F.Id, 'tilt', Tilt);
  if FAimed.Count >= MaxAimed then
    Exit;
  B := BeamOf(Project, F, Pan, Tilt);
  R := HitJson(HitRoom(Project, B.From, B.Dir));
  R.PutStr('name', F.Name);
  FAimed.AddElement(R);
end;

/// Nur Geräte mit Bühnenkalibrierung: Bei anderen weiß niemand, wohin sie sich bewegen
function TLightApi.MovingFixtures(const Fixtures: TArray<TFixture>): TArray<TFixture>;
var
  F: TFixture;
begin
  Result := nil;
  for F in Fixtures do
    if F.CanAim then
      Result := Result + [F]
    else if F.CanPoint then
      NoteFor(F, 'bewegt sich nicht mit, unter Einrichten ist ein anderer Bewegungsbereich als die Bühnenkalibrierung gewählt.')
    else if F.CanCalibrate then
      NoteFor(F, 'bewegt sich nicht mit, die Bühnenkalibrierung fehlt noch (Einrichten > Kalibrieren).');
  if Result = nil then
    Fail('Für eine Bewegung braucht mindestens ein Bewegtscheinwerfer eine gültige Bühnenkalibrierung. Der Nutzer stellt sie ' +
      'unter Einrichten > Kalibrieren ein.');
end;

/// Einzelne Pixel oder ein Farbverlauf über alle Pixel der genannten Geräte
procedure TLightApi.AddPixels(Scene: TScene; const Fixtures: TArray<TFixture>; O: TJSONObject);
var
  Cells, Row: TArray<TLightCell>;
  C: TLightCell;
  F: TFixture;
  Colors: TArray<TRGB>;
  Color, Shown: TRGB;
  Brightness, First, Last, V, Place: Double;
  I, N: Integer;
  A: TAttributeValue;
  Channel: TFixtureChannel;
  Text: TJSONValue;
  Order, K: TEffectOrder;
  Places: TArray<Double>;
  Own: Boolean;

  function Chosen(Cell: Integer): Boolean;
  var
    P: TJSONValue;
  begin
    if O.Arr('pixels') = nil then
      Exit(True);
    Result := False;
    for P in O.Arr('pixels') do
      Result := Result or (TJSONNumber(P).AsInt - 1 = Max(0, Cell));
  end;

begin
  Order := eoAcross;
  for K := Low(TEffectOrder) to High(TEffectOrder) do
    if SameText(O.Str('order'), EffectOrderKeys[K]) then
      Order := K;
  Colors := nil;
  if O.Arr('colors') <> nil then
    for Text in O.Arr('colors') do
      Colors := Colors + [ColorFromText(Text.Value, 'colors')]
  else if O.GetValue('color') <> nil then
    Colors := [ColorOf(O, 'color')];
  Brightness := O.Num('brightness', 100) / 100;
  if (Colors = nil) and (O.GetValue('brightness') = nil) then
    Fail('pixels braucht color, colors oder brightness.');
  Cells := nil;
  for F in Fixtures do
  begin
    Row := LightCells(Project, [F.Id], True);
    I := Length(Cells);
    for C in Row do
      if Chosen(C.Cell) then
        Cells := Cells + [C];
    if Length(Cells) = I then
      Note(Format('%s hat diese Pixel nicht, es sind %d.', [F.Name, F.FixtureType.CellCount]));
  end;
  if Cells = nil then
    Fail('Keines der genannten Geräte hat diese Pixel. Die Anzahl steht in get_stage unter types.');
  Places := CellPlaces(Cells, Order);
  First := MinValue(Places);
  Last := MaxValue(Places);
  for N := 0 to High(Cells) do
  begin
    C := Cells[N];
    F := C.Fixture;
    // Hat jeder Pixel seinen Dimmer, steht die Helligkeit dort, sonst in der Farbe
    Own := (C.Cell < 0) or (Length(FController.Engine.FindParams(F.Id, 'dimmer')) > 1);
    if Colors <> nil then
    begin
      if not CanSetColor(F.FixtureType) then
      begin
        Note(F.Name + ' kann keine Farbe.');
        Continue;
      end;
      Color := Colors[0];
      if (Length(Colors) > 1) and (Last > First) then
      begin
        Place := (Places[N] - First) / (Last - First) * High(Colors);
        I := Min(Trunc(Place), High(Colors) - 1);
        V := Place - I;
        Color := TRGB.Create(Colors[I].R + (Colors[I + 1].R - Colors[I].R) * V, Colors[I].G + (Colors[I + 1].G - Colors[I].G) * V,
          Colors[I].B + (Colors[I + 1].B - Colors[I].B) * V);
      end;
      Shown := Color;
      if not Own then
        Shown := TRGB.Create(Color.R * Brightness, Color.G * Brightness, Color.B * Brightness);
      for Channel in F.FixtureType.Channels do
        if Channel.Kind in AdditiveColorKinds then
          Scene.SetValue(F.Id, C.Key(Channel.Key), 0);
      for A in LightValues(C, Shown) do
        if not Own or (A.Attribute <> 'dimmer') then
          Scene.SetValue(F.Id, A.Attribute, A.Value);
    end
    else if not Own then
    begin
      Note(F.Name + ': Die Pixel haben keinen eigenen Dimmer. Bitte die Helligkeit zusammen mit color angeben.');
      Continue;
    end;
    if Own and (FController.Engine.FindParams(F.Id, 'dimmer') <> nil) then
      Scene.SetValue(F.Id, C.Key('dimmer'), Brightness);
  end;
end;

const
  RapidFunctions = [rfStrobe, rfRandomStrobe, rfPulse];

/// Value ist der Kanalwert, der gespeichert würde
procedure TLightApi.CheckAllowed(C: TFixtureChannel; Value: Double; Rapid: Boolean);
var
  I: Integer;
begin
  I := -1;
  if C.Ranges <> nil then
    I := C.RangeAt(Value);
  if I >= 0 then
  begin
    if C.Ranges[I].Func = rfReset then
      Fail('Reset ist für externe Programme gesperrt.');
    Rapid := Rapid or (C.Ranges[I].Func in RapidFunctions) and (C.MainRange < 0);
  end;
  if (Rapid or (C.Kind = ckFog) and (Value > 0)) and not AllowStrobe then
    Fail('Strobe und Nebel sind nicht freigegeben. Der Nutzer kann das unter Fernbedienung > KI erlauben.');
end;

procedure TLightApi.AddFunctions(Scene: TScene; const Fixtures: TArray<TFixture>; O: TJSONObject);
var
  P: TJSONPair;
  F: TFixture;
  D: TDeviceControl;
  R, Pick: TFixtureRange;
  Fn: TFixtureFunction;
  C, Channel: TFixtureChannel;
  Key, Attribute, Names: string;
  Value, Current: Double;
  Any, Known: Boolean;
  V: TSceneValue;
begin
  for P in O do
  begin
    Key := P.JsonString.Value;
    Any := False;
    for F in Fixtures do
      for D in TController.DeviceControls(F.FixtureType) do
      begin
        if not SameText(D.Attribute, Key) then
          Continue;
        Any := True;
        Attribute := D.Attribute;
        Channel := nil;
        for C in F.FixtureType.Channels do
          if SameText(C.Key, Attribute) then
            Channel := C;
        if D.Style = fsTiles then
        begin
          Known := False;
          Names := '';
          Pick := Default(TFixtureRange);
          for R in D.Tiles do
          begin
            Names := Names + IfThen(Names <> '', ', ') + R.Title;
            if SameText(R.Title, P.JsonValue.Value) or SameText(R.Name, P.JsonValue.Value) then
            begin
              Known := True;
              Pick := R;
            end;
          end;
          if not Known then
            Fail(Format('%s kennt bei %s die Auswahl "%s" nicht. Möglich: %s', [F.Name, Key, P.JsonValue.Value, Names]));
          F.FixtureType.FindFunction(Attribute, Fn);
          CheckAllowed(Fn.Channel, Pick.Middle, Pick.Func in RapidFunctions);
          if Pick.Func = rfReset then
            Fail('Reset ist für externe Programme gesperrt.');
          Scene.SetValue(F.Id, Fn.ParamKey, Pick.Middle);
          Continue;
        end;
        if not(P.JsonValue is TJSONNumber) or not InRange(TJSONNumber(P.JsonValue).AsDouble, 0, 100) then
          Fail(Format('%s: hier wird eine Zahl von 0 bis 100 erwartet', [Key]));
        Value := TJSONNumber(P.JsonValue).AsDouble / 100;
        if F.FixtureType.FindFunction(Attribute, Fn) then
        begin
          Channel := Fn.Channel;
          // Die Geschwindigkeit gilt für den Bereich, den dieselbe Szene gerade gewählt hat
          Current := Max(0, FController.Engine.GetAttribute(F.Id, Fn.ParamKey));
          for V in Scene.Values do
            if (V.FixtureId = F.Id) and SameText(V.Attribute, Fn.ParamKey) then
              Current := V.Value;
          Value := Fn.ToParam(Value, Current);
          CheckAllowed(Channel, Value, (D.Style = fsStrobe) and (TJSONNumber(P.JsonValue).AsDouble > 0));
          Scene.SetValue(F.Id, Fn.ParamKey, Value);
        end
        else
        begin
          // Ein Shutter ohne bekannte Bereiche könnte blitzen
          if Channel <> nil then
            CheckAllowed(Channel, Value, (Channel.Kind = ckShutter) and (Value > 0));
          Scene.SetValue(F.Id, Attribute, Value);
        end;
      end;
    if not Any then
      Fail(Format('Die Funktion "%s" hat keines der genannten Geräte. Was es gibt, steht in get_stage.', [Key]));
  end;
end;

procedure TLightApi.AddLights(Scene: TScene; Lights: TJSONArray);
var
  L: TJSONValue;
  O: TJSONObject;
  F: TFixture;
  T: TFixtureType;
  List: TArray<TFixture>;
  C: TRGB;
  A: TAttributeValue;
  Values: TArray<TAttributeValue>;
  HasColor, HasWhite, HasLight, HasAim, HasPixels, Gray, Aimed: Boolean;
  Brightness: Double;

  procedure All(Kinds: TChannelKinds; Value: Double);
  var
    Channel: TFixtureChannel;
  begin
    for Channel in T.Channels do
      if Channel.Kind in Kinds then
        Scene.SetValue(F.Id, Channel.Key, Value);
  end;

begin
  for L in Lights do
  begin
    O := TJSONObject(L);
    List := FixturesOf(O.Arr('targets'));
    if (O.Arr('pixels') <> nil) or (O.Arr('colors') <> nil) then
    begin
      AddPixels(Scene, List, O);
      if (O.Obj('aim') = nil) and (O.Obj('functions') = nil) then
        Continue;
      HasPixels := True;
    end
    else
      HasPixels := False;
    HasColor := O.GetValue('color') <> nil;
    HasWhite := O.GetValue('white') <> nil;
    HasLight := HasColor or HasWhite or (O.GetValue('brightness') <> nil);
    if HasPixels then
    begin
      HasColor := False;
      HasWhite := False;
      HasLight := False;
    end;
    if HasColor then
      C := ColorOf(O, 'color')
    else
      C := TRGB.Create(0, 0, 0);
    Gray := (C.R = C.G) and (C.G = C.B);
    Brightness := O.Num('brightness', IfThen(HasColor and not HasWhite and (C.ToInt = 0), 0, 100)) / 100;
    HasAim := O.Obj('aim') <> nil;
    Aimed := False;
    for F in List do
    begin
      T := F.FixtureType;
      if HasColor and CanSetColor(T) then
      begin
        // Weiß, Amber und UV aus einer Szene darunter würden die Farbe verfälschen
        All(AdditiveColorKinds - [ckRed, ckGreen, ckBlue], 0);
        for A in ColorToAttributes(T, C, Gray) do
          Scene.SetValue(F.Id, A.Attribute, A.Value);
      end
      else if HasColor and not Gray then
        Note(F.Name + ' kann keine Farbe.');
      if HasWhite then
        if T.Has(ckWhite) then
          All([ckWhite], O.Num('white') / 100)
        else
          Note(F.Name + ' hat keine eigene weiße LED.');
      if HasLight then
      begin
        if T.Has(ckDimmer) or T.NeedsVirtualDimmer then
          Scene.SetValue(F.Id, 'dimmer', Brightness)
        else if T.Has(ckWhite) then
          All([ckWhite], Brightness)
        else
          Note(F.Name + ' lässt sich nicht dimmen.');
        if Brightness > 0 then
        begin
          Values := nil;
          PutShutterOpen(Values, T);
          for A in Values do
            Scene.SetValue(F.Id, A.Attribute, A.Value);
        end;
      end;
      if HasAim then
        if F.CanPoint then
          Aimed := AimFixture(Scene, F, O.Obj('aim')) or Aimed
        else if F.CanCalibrate then
          NoteFor(F, 'wurde nicht gerichtet, die Bühnenkalibrierung fehlt noch (Einrichten > Kalibrieren).');
    end;
    if HasAim and not Aimed then
      Fail('Keines der genannten Geräte lässt sich auf diesen Punkt richten. ' + IfThen(FNotes.Count > 0,
        string.Join(' ', FNotes.ToStringArray), 'Das geht nur mit Bewegtscheinwerfern.'));
    if O.Obj('functions') <> nil then
      AddFunctions(Scene, List, O.Obj('functions'));
  end;
  if Scene.Values = nil then
    Fail('Damit würde sich nichts ändern. Bitte Helligkeit, Farbe, Richtung oder Funktionen angeben.');
end;

{ --- Lesen --- }

function TLightApi.TypeJson(T: TFixtureType): TJSONObject;
var
  D: TDeviceControl;
  R: TFixtureRange;
  List, Choices: TJSONArray;
  C: TJSONObject;
  Color: string;
begin
  Result := TJSONObject.Create;
  Result.PutStr('name', Trim(T.Vendor + ' ' + T.Name));
  Result.PutBool('dimmer', T.Has(ckDimmer) or T.NeedsVirtualDimmer);
  if T.Has(ckRed) then
    Color := 'rgb' + IfThen(T.Has(ckWhite), '+white')
  else if T.Has(ckCyan) then
    Color := 'cmy'
  else if CanSetColor(T) then
    Color := 'color wheel, nearest color is used'
  else
    Color := 'none';
  Result.PutStr('color', Color);
  Result.PutBool('moving_head', T.Has(ckPan) and T.Has(ckTilt));
  if T.CellCount > 1 then
    Result.PutInt('pixels', T.CellCount);
  List := TJSONArray.Create;
  Result.AddPair('functions', List);
  for D in TController.DeviceControls(T) do
  begin
    if D.Kind in [ckDimmer, ckRed, ckGreen, ckBlue, ckWhite, ckCyan, ckMagenta, ckYellow, ckPan, ckTilt] then
      if D.Style = fsPlain then
        Continue; // dafür gibt es eigene Angaben
    if not AllowStrobe and ((D.Style = fsStrobe) or (D.Kind = ckFog)) then
      Continue;
    C := TJSONObject.Create;
    List.AddElement(C);
    C.PutStr('id', D.Attribute);
    C.PutStr('title', D.Title);
    if D.Style = fsRotation then
      C.PutStr('hint', '0 = left fast, 50 = stop, 100 = right fast');
    if D.Style = fsTiles then
    begin
      Choices := TJSONArray.Create;
      C.AddPair('choices', Choices);
      for R in D.Tiles do
        if (R.Func <> rfReset) and (AllowStrobe or not(R.Func in RapidFunctions)) then
          Choices.Add(R.Title);
    end;
  end;
end;

function TLightApi.StageJson: TJSONObject;
var
  O, Kinds, G1: TJSONObject;
  List: TJSONArray;
  F: TFixture;
  G: TFixtureGroup;
  Missing: Boolean;
  B: TBeam;
  Cells: TArray<TLightCell>;

  function PlaceJson(const C: TLightCell): TJSONObject;
  begin
    Result := TJSONObject.Create;
    Result.PutNum('x', Rounded(C.X - Project.StageWidth / 2, 2));
    Result.PutNum('y', Rounded(C.Y - Project.StageDepth / 2, 2));
  end;

  function Words(const Dir: TVec): string;
  begin
    if Dir.Z < -0.94 then
      Exit('straight down');
    if Dir.Z > 0.94 then
      Exit('straight up');
    if Abs(Dir.X) > Abs(Dir.Y) then
      Result := IfThen(Dir.X > 0, 'to the right', 'to the left')
    else
      Result := IfThen(Dir.Y > 0, 'toward the audience', 'away from the audience');
    if Abs(Dir.Z) > 0.2 then
      Result := Result + IfThen(Dir.Z > 0, ' and up', ' and down');
  end;

  function Third(Value: Double; const A, B, C: string): string;
  begin
    if Value < 1 / 3 then
      Result := A
    else if Value > 2 / 3 then
      Result := C
    else
      Result := B;
  end;

begin
  Result := TJSONObject.Create;
  O := TJSONObject.Create;
  Result.AddPair('stage', O);
  O.PutNum('width', Project.StageWidth);
  O.PutNum('depth', Project.StageDepth);
  O.PutNum('height', Project.StageHeight);
  O.PutStr('coordinates', 'meters from the stage center; x negative = left, positive = right (seen from the audience); ' +
    'y negative = back, positive = front (audience); z = height above the stage floor');
  O.PutStr('surfaces', Format('floor z=0, ceiling z=%0:.1f, back wall y=-%1:.1f, left wall x=-%2:.1f, right wall x=%2:.1f, ' +
    'front edge of the stage y=%1:.1f', [Project.StageHeight, Project.StageDepth / 2, Project.StageWidth / 2], TFormatSettings.Invariant));
  O := TJSONObject.Create;
  Result.AddPair('allowed', O);
  O.PutStr('level', KindKeys[Level]);
  O.PutBool('strobe_and_fog', AllowStrobe);
  Kinds := TJSONObject.Create;
  Result.AddPair('types', Kinds);
  List := TJSONArray.Create;
  Result.AddPair('fixtures', List);
  Missing := False;
  for F in Project.Fixtures do
  begin
    if Kinds.GetValue(F.FixtureType.Key) = nil then
      Kinds.AddPair(F.FixtureType.Key, TypeJson(F.FixtureType));
    O := TJSONObject.Create;
    List.AddElement(O);
    O.PutStr('id', F.Id);
    O.PutStr('name', F.Name);
    O.PutStr('type', F.FixtureType.Key);
    O.PutNum('x', Rounded(F.X - Project.StageWidth / 2, 2));
    O.PutNum('y', Rounded(F.Y - Project.StageDepth / 2, 2));
    O.PutStr('place', Third(F.Y / Project.StageDepth, 'back', 'middle', 'front') + ' ' +
      Third(F.X / Project.StageWidth, 'left', 'center', 'right'));
    O.PutNum('height', F.Z);
    if F.Role <> frNone then
      O.PutStr('role', FixtureRoleKeys[F.Role])
    else
      Missing := True;
    if F.CanCalibrate then
    begin
      O.PutStr('mounted', IfThen(F.Hanging, 'hanging from the ceiling', 'standing on the floor'));
      O.PutBool('aim', F.CanPoint);
      if F.CanPoint then
      begin
        O.PutStr('calibrated_on', IfThen(F.Hanging, 'floor', 'ceiling'));
        O.PutNum('beyond_stage_percent', Rounded(F.StageArea.Extra * 100));
      end;
    end
    else
    begin
      B := BeamOf(Project, F, 0, 0);
      O.PutStr('points', Words(B.Dir) + IfThen(B.Exact, '', ' (assumed)'));
      O.AddPair('points_at', HitJson(HitRoom(Project, B.From, B.Dir)));
    end;
    if F.FixtureType.CellCount > 1 then
    begin
      Cells := LightCells(Project, [F.Id], True);
      O.AddPair('first_pixel', PlaceJson(Cells[0]));
      O.AddPair('last_pixel', PlaceJson(Cells[High(Cells)]));
    end;
  end;
  List := TJSONArray.Create;
  Result.AddPair('groups', List);
  for G in Project.Groups do
  begin
    G1 := TJSONObject.Create;
    List.AddElement(G1);
    G1.PutStr('id', G.Id);
    G1.PutStr('name', G.Name);
    G1.AddPair('fixtures', ToList(G.FixtureIds));
  end;
  Result.PutNum('tempo_bpm', Rounded(FController.Engine.Kernel.Bpm));
  if Project.Fixtures.Count = 0 then
    Result.PutStr('hint', 'Das Projekt enthält noch keine Scheinwerfer. Der Nutzer legt sie unter Einrichten an.')
  else if Missing then
    Result.PutStr('hint', 'Bei manchen Scheinwerfern fehlt die Aufgabe (role). Der Nutzer trägt Aufgabe und Höhe unter Einrichten ein.');
end;

function TLightApi.LookJson: TJSONObject;
var
  F: TFixture;
  V: TFixtureVisual;
  Values: TArray<Single>;
  Lit, Running: TJSONArray;
  Dark, Manual: TArray<string>;
  O: TJSONObject;
  Item: TShowItem;
  Id: string;
  Sum, C: TRGB;
  M, Master: Single;
  Out1: TOutputConfig;
  Status: TOutputStatus;
  B: TBeam;
  Pixels: TArray<string>;
  Same: Boolean;
begin
  Result := TJSONObject.Create;
  Master := FController.Engine.Kernel.GrandMaster;
  Result.PutNum('master', Rounded(Master * 100));
  Result.PutBool('blackout', FController.Engine.Kernel.Blackout);
  Values := FController.Engine.Kernel.GetValues;
  Lit := TJSONArray.Create;
  Result.AddPair('lit', Lit);
  for F in Project.Fixtures do
  begin
    V := ComputeVisual(F, FController.Engine.Patch, Values, 1);
    if V.Intensity < 0.005 then
    begin
      Dark := Dark + [F.Name];
      Continue;
    end;
    O := TJSONObject.Create;
    Lit.AddElement(O);
    O.PutStr('id', F.Id);
    O.PutStr('name', F.Name);
    O.PutNum('brightness', Rounded(V.Intensity * 100, 0));
    // Mittelwert aller Pixel, auf volle Helligkeit gebracht
    Sum := TRGB.Create(0, 0, 0);
    for C in V.Cells do
      Sum := TRGB.Create(Sum.R + C.R, Sum.G + C.G, Sum.B + C.B);
    M := Max(Sum.R, Max(Sum.G, Sum.B));
    if M > 0 then
      O.PutStr('color', ColorText(TRGB.Create(Sum.R / M, Sum.G / M, Sum.B / M)));
    if (Length(V.Cells) > 1) and (Length(V.Cells) <= 64) then
    begin
      Pixels := nil;
      Same := True;
      for C in V.Cells do
      begin
        Pixels := Pixels + [ColorText(C)];
        Same := Same and (Pixels[High(Pixels)] = Pixels[0]);
      end;
      if not Same then
        O.AddPair('pixels', ToList(Pixels));
    end;
    if V.HasPanTilt then
      if F.CanPoint then
      begin
        B := BeamOf(Project, F, V.Pan, V.Tilt);
        O.AddPair('points_at', HitJson(HitRoom(Project, B.From, B.Dir)));
      end
      else
        O.PutStr('points_at', 'unknown, stage calibration missing');
  end;
  Result.AddPair('dark', ToList(Dark));
  Running := TJSONArray.Create;
  Result.AddPair('running', Running);
  for Item in Project.AllItems do
    if FController.Engine.IsActive(Item.Id) then
    begin
      O := TJSONObject.Create;
      Running.AddElement(O);
      O.PutStr('id', Item.Id);
      O.PutStr('name', Item.Name);
      O.PutStr('kind', ItemKindKeys[Item.Kind]);
      if Item.Kind = ikCueList then
        O.PutInt('cue', FController.Engine.CueIndex(Item.Id) + 1);
    end;
  Manual := nil;
  for Id in FController.BlockedFixtures do
    if Project.FindFixture(Id) <> nil then
      Manual := Manual + [Project.FindFixture(Id).Name];
  if Manual <> nil then
  begin
    Result.AddPair('set_by_hand', ToList(Manual));
    Note('Die Geräte in set_by_hand sind direkt eingestellt und folgen Szenen nicht ganz. clear_light löst das.');
  end;
  if Project.Outputs.Count = 0 then
    Note('Es ist noch kein DMX-Ausgang eingerichtet, das Licht ist nur auf dem Bildschirm zu sehen.');
  for Out1 in Project.Outputs do
    if Out1.Enabled then
    begin
      Status := FController.Engine.Outputs.Status(Out1.Id);
      if Status.State = osError then
        Note(Format('Der DMX-Ausgang "%s" meldet: %s', [Out1.Name, Status.Message]));
    end;
end;

function TLightApi.ListJson: TJSONObject;
var
  Item: TShowItem;
  List: TJSONArray;
  O: TJSONObject;
begin
  Result := TJSONObject.Create;
  List := TJSONArray.Create;
  Result.AddPair('items', List);
  for Item in Project.AllItems do
  begin
    O := TJSONObject.Create;
    List.AddElement(O);
    O.PutStr('id', Item.Id);
    O.PutStr('name', Item.Name);
    O.PutStr('kind', ItemKindKeys[Item.Kind]);
    if Item.Category <> '' then
      O.PutStr('category', Item.Category);
    O.PutStr('info', FController.ItemInfo(Item));
    O.PutBool('running', FController.Engine.IsActive(Item.Id));
    O.PutBool('changeable', IsAiItem(Item));
  end;
end;

function TLightApi.ItemJson(Item: TShowItem): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.PutStr('id', Item.Id);
  Result.PutStr('kind', ItemKindKeys[Item.Kind]);
  Item.Save(Result);
end;

{ --- Bedienen --- }

procedure TLightApi.SetLight(Args: TJSONObject);
var
  S: TScene;
begin
  S := TScene.Create;
  try
    S.FadeMs := Args.Int('fade_ms', 500);
    AddLights(S, Args.Arr('lights'));
    FController.Engine.Kernel.SetDirect(FController.Engine.Patch.SceneTargets(S));
  finally
    S.Free;
  end;
end;

procedure TLightApi.Run(Args: TJSONObject);
const
  Playable = [Low(TItemKind) .. High(TItemKind)];
var
  Action: string;
  Item: TShowItem;
  Fade: Integer;
  Value: Double;

  function NeedValue(Min, Max: Double): Double;
  begin
    if Args.GetValue('value') = nil then
      Fail(Action + ' braucht value');
    Result := Args.Num('value');
    if not InRange(Result, Min, Max) then
      Fail(Format('value: erlaubt ist %g bis %g', [Min, Max], TFormatSettings.Invariant));
  end;

begin
  Action := Args.Str('action');
  Fade := Args.Int('fade_ms', -1);
  if Action = 'stop_all' then
    FController.Engine.StopAll(IfThen(Fade < 0, 1000, Fade))
  else if Action = 'blackout_on' then
    FController.Engine.Kernel.Blackout := True
  else if Action = 'blackout_off' then
    FController.Engine.Kernel.Blackout := False
  else if Action = 'master' then
    FController.Engine.Kernel.GrandMaster := NeedValue(0, 100) / 100
  else if Action = 'tempo' then
  begin
    Value := NeedValue(20, 400);
    if Project.Beat.Source <> bsInternal then
      Fail('Der Takt kommt gerade von der Musik oder wird von Hand getippt.');
    FController.Engine.Kernel.SetTempo(Value);
  end
  else
  begin
    if Args.Str('id') = '' then
      Fail(Action + ' braucht id');
    if (Action = 'go') or (Action = 'back') or (Action = 'jump') then
      Item := FindItem(Args.Str('id'), [ikCueList])
    else
      Item := FindItem(Args.Str('id'), Playable);
    if Action = 'start' then
      FController.Engine.StartItem(Item.Id, Fade)
    else if Action = 'solo' then
      FController.Engine.SoloItem(Item.Id)
    else if Action = 'stop' then
      FController.Engine.StopItem(Item.Id, Fade)
    else if Action = 'level' then
      FController.Engine.FadeItem(Item.Id, NeedValue(0, 100) / 100)
    else if Action = 'go' then
      FController.Engine.CueGo(Item.Id)
    else if Action = 'back' then
      FController.Engine.CueBack(Item.Id)
    else
      FController.Engine.CueJump(Item.Id, Round(NeedValue(1, Max(1, Length(TCueList(Item).Cues)))) - 1);
  end;
end;

{ --- Anlegen und ändern --- }

procedure TLightApi.FillScene(S: TScene; Args: TJSONObject);
begin
  S.FadeMs := Args.Int('fade_ms', 1000);
  AddLights(S, Args.Arr('lights'));
end;

procedure TLightApi.FillEffect(E: TEffect; Args: TJSONObject);
var
  Shape: TEffectShape;
  T: TEffectTarget;
  F: TFixture;
  List: TArray<TFixture>;
  V: TJSONValue;
  Cycle: Double;
  Order: TEffectOrder;
begin
  EffectShapeFromKey(Args.Str('effect'), Shape);
  if Shape in EffectShapesFor[etMood] then
    E.SetMood(Shape)
  else
  begin
    for T := Low(TEffectTarget) to High(TEffectTarget) do
      if Shape in EffectShapesFor[T] then
        E.Target := T;
    E.Shape := Shape;
  end;
  List := FixturesOf(Args.Arr('targets'));
  if E.Target = etPosition then
    List := MovingFixtures(List);
  for F in List do
    E.FixtureIds := E.FixtureIds + [F.Id];
  E.Pixels := Args.Bool('per_pixel', True);
  E.Order := eoAcross;
  for Order := Low(TEffectOrder) to High(TEffectOrder) do
    if SameText(Args.Str('order'), EffectOrderKeys[Order]) then
      E.Order := Order;
  E.Width := Args.Num('width', E.Width * 100) / 100;
  if Shape = esChase then
    E.Color2 := 0;
  if Args.GetValue('size') <> nil then
  begin
    E.SizePan := Args.Num('size') / 100;
    E.SizeTilt := E.SizePan;
  end;
  E.FixedCenter := StagePoint(Args.Obj('center'), E.CenterPan, E.CenterTilt);
  if Shape = esCustom then
  begin
    if Args.Arr('points') = nil then
      Fail('custom braucht points');
    for V in Args.Arr('points') do
      E.Points := E.Points + [TPathPoint.Create((TJSONArray(V).Items[0] as TJSONNumber).AsDouble,
        (TJSONArray(V).Items[1] as TJSONNumber).AsDouble)];
  end;
  E.Low := Args.Num('low', E.Low * 100) / 100;
  E.High := Args.Num('high', E.High * 100) / 100;
  if Args.GetValue('color1') <> nil then
    E.Color1 := ColorOf(Args, 'color1').ToInt;
  if Args.GetValue('color2') <> nil then
    E.Color2 := ColorOf(Args, 'color2').ToInt;
  if Args.GetValue('cycle_ms') <> nil then
  begin
    E.CycleMs := Args.Int('cycle_ms');
    E.OnBeat := False;
  end;
  if Args.GetValue('beats') <> nil then
  begin
    E.OnBeat := True;
    E.CycleBeats := Args.Num('beats');
  end;
  E.Spread := Args.Num('spread', E.Spread * 100) / 100;
  E.Wings := Args.Bool('mirror', E.Wings);
  E.Backwards := Args.Bool('backwards', E.Backwards);
  Cycle := E.CycleMs;
  if E.OnBeat then
    Cycle := E.CycleBeats * 60000 / Max(20, FController.Engine.Kernel.Bpm);
  if (E.Target <> etPosition) and (Cycle < RapidMs) and not AllowStrobe then
    Fail(Format('Schneller als %d ms blinkt es wie ein Strobe. Strobe ist nicht freigegeben.', [RapidMs]));
  // Meldet, wenn kein Gerät dazu passt
  CreateEffectPlayer(Project, FController.Engine.Patch, E).Free;
  if E.Target = etPosition then
    Note('Eine Bewegung macht kein Licht: Dazu gehört eine Szene, die diese Geräte einschaltet.');
end;

procedure TLightApi.FillSequence(S: TSequence; Args: TJSONObject);
var
  V: TJSONValue;
  O: TJSONObject;
  Step: TSequenceStep;
  Key: string;
  Look: TScene;
  Length_: Double;
begin
  S.OnBeat := Args.Bool('on_beat');
  S.Mode := TSequenceMode(Max(0, IndexStr(Args.Str('mode'), ['forward', 'backward', 'pingpong', 'random'])));
  S.Loops := Args.Int('loops');
  for V in Args.Arr('steps') do
  begin
    O := TJSONObject(V);
    Step := TSequenceStep.Create(O.Int('fade_ms', 500), O.Int('hold_ms', 1000));
    Step.Name := O.Str('name');
    Step.Beats := O.Num('beats', 1);
    for Key in Strings(O.Arr('scenes')) do
      Step.SceneIds := Step.SceneIds + [FindItem(Key, [ikScene]).Id];
    if O.Arr('lights') <> nil then
    begin
      Look := TScene.Create;
      try
        AddLights(Look, O.Arr('lights'));
        Step.Values := Look.Values;
      finally
        Look.Free;
      end;
    end;
    if (Step.SceneIds = nil) and (Step.Values = nil) then
      Fail('Jeder Schritt braucht scenes oder lights.');
    Length_ := Step.FadeMs + Step.HoldMs;
    if S.OnBeat then
      Length_ := Step.Beats * 60000 / Max(20, FController.Engine.Kernel.Bpm);
    if (Length_ < RapidMs / 2) and not AllowStrobe then
      Fail(Format('Schritte unter %d ms blinken wie ein Strobe. Strobe ist nicht freigegeben.', [RapidMs div 2]));
    S.Steps := S.Steps + [Step];
  end;
end;

procedure TLightApi.FillCueList(L: TCueList; Args: TJSONObject);
var
  V: TJSONValue;
  O: TJSONObject;
  C: TCue;
  Key: string;
begin
  L.Wrap := Args.Bool('wrap');
  for V in Args.Arr('cues') do
  begin
    O := TJSONObject(V);
    C := TCue.Create(O.Str('name'));
    C.Comment := O.Str('comment');
    C.FadeMs := O.Int('fade_ms', -1);
    C.FollowMs := O.Int('follow_ms', -1);
    for Key in Strings(O.Arr('items')) do
      C.ItemIds := C.ItemIds + [FindItem(Key, [ikScene .. ikNodes, ikTimeline, ikAudio]).Id];
    L.Cues := L.Cues + [C];
  end;
end;

/// Direkt Eingestelltes würde das neue Element sofort verdecken
procedure TLightApi.ReleaseManual(Item: TShowItem);
var
  Player: TKernelPlayer;
  T: TKernelTarget;
  Params: TArray<Integer>;
begin
  Params := nil;
  Player := nil;
  try
    case Item.Kind of
      ikScene:
        for T in FController.Engine.Patch.SceneTargets(TScene(Item)) do
          Params := Params + [T.Param];
      ikEffect: Player := CreateEffectPlayer(Project, FController.Engine.Patch, TEffect(Item));
      ikSequence: Player := CreateSequencePlayer(Project, FController.Engine.Patch, TSequence(Item));
    end;
    if Player <> nil then
      Params := Player.Footprint;
  finally
    Player.Free;
  end;
  // Eine Bewegung um die eingestellte Richtung braucht diese noch
  if (Item is TEffect) and (TEffect(Item).Target = etPosition) and not TEffect(Item).FixedCenter then
    Exit;
  FController.Engine.Kernel.ReleaseDirect(Params, 200);
end;

function TLightApi.CreateItem(Kind: TItemKind; Args: TJSONObject): TJSONObject;
var
  Item, Old: TShowItem;
  Id, Base: string;
  I, N: Integer;
  Started: Boolean;

  function Taken(const Name: string): Boolean;
  var
    X: TShowItem;
  begin
    Result := False;
    for X in Project.AllItems do
      Result := Result or SameText(X.Name, Name) and (X.Id <> Id);
  end;

begin
  Id := Args.Str('id');
  Old := nil;
  if Id <> '' then
  begin
    Old := Project.FindItem(Id);
    if Old = nil then
      Fail('Das Element mit dieser Id gibt es nicht. Ohne id entsteht ein neues.');
    if not IsAiItem(Old) then
      Fail(Format('"%s" hat der Nutzer angelegt und ist geschützt. Bitte ohne id ein neues Element anlegen.', [Old.Name]));
    if Old.Kind <> Kind then
      Fail(Format('"%s" ist eine andere Art von Element.', [Old.Name]));
  end;
  Item := ItemClass(Kind).Create;
  try
    if Id <> '' then
      Item.Id := Id;
    Item.Category := Tr('KI');
    Base := Trim(Args.Str('name'));
    if Base = '' then
      Fail('name darf nicht leer sein');
    Item.Name := Copy(Base, 1, 100);
    N := 1;
    while Taken(Item.Name) do
    begin
      Inc(N);
      Item.Name := Copy(Base, 1, 100) + ' ' + N.ToString;
    end;
    case Kind of
      ikScene: FillScene(TScene(Item), Args);
      ikEffect: FillEffect(TEffect(Item), Args);
      ikSequence: FillSequence(TSequence(Item), Args);
    else
      FillCueList(TCueList(Item), Args);
    end;
    if Old = nil then
      FController.BeginEdit(Tr('KI: ') + Format(Tr('%s "%s" anlegen'), [Tr(ItemKindNames[Kind]), Item.Name]))
    else
      FController.BeginEdit(Tr('KI: ') + Format(Tr('%s "%s" ändern'), [Tr(ItemKindNames[Kind]), Item.Name]));
  except
    Item.Free;
    raise;
  end;
  Id := Item.Id;
  if Old = nil then
    Project.AddItem(Item)
  else if Kind = ikScene then
  begin
    I := Project.Scenes.IndexOf(TScene(Old));
    Project.Scenes[I] := TScene(Item); // gibt die alte Fassung frei
  end
  else
  begin
    I := Project.Flows.IndexOf(Old);
    Project.Flows[I] := Item;
  end;
  FController.EndEdit(False);

  Item := Project.FindItem(Id);
  Started := Args.Bool('start', Kind <> ikCueList);
  if Started or ((Kind = ikScene) and FController.Engine.IsActive(Id)) then
  begin
    ReleaseManual(Item);
    if not FController.Engine.IsActive(Id) or (Kind = ikScene) then
      FController.Engine.StartItem(Id);
  end;
  Result := TJSONObject.Create;
  Result.PutStr('id', Id);
  Result.PutStr('name', Item.Name);
  Result.PutBool('started', Started);
end;

procedure TLightApi.DeleteItem(const Id: string);
var
  Item: TShowItem;
begin
  Item := FindItem(Id, [Low(TItemKind) .. High(TItemKind)]);
  if not IsAiItem(Item) then
    Fail(Format('"%s" hat der Nutzer angelegt und ist geschützt.', [Item.Name]));
  FController.Engine.StopItem(Item.Id);
  FController.BeginEdit(Tr('KI: ') + Format(Tr('%s "%s" löschen'), [Tr(ItemKindNames[Item.Kind]), Item.Name]));
  Project.RemoveItem(Item.Id);
  FController.EndEdit(False);
end;

procedure TLightApi.Undo;
begin
  if not FController.UndoText.StartsWith(Tr('KI: ')) then
    Fail('Die letzte Änderung stammt nicht von einer KI und bleibt deshalb.');
  FController.Undo;
end;

function TLightApi.Call(const Tool: string; Args: TJSONObject): string;
const
  LevelTexts: array [TApiLevel] of string = ('nur ansehen', 'ansehen und bedienen', 'alles');
var
  T: TToolInfo;
  Schema, O: TJSONObject;
  Before: string;
  Said: Boolean;
begin
  if not FindTool(Tool, T) then
    Fail(Format('Den Befehl "%s" gibt es nicht.', [Tool]));
  if T.Level > Level then
    Fail(Format('Das ist nicht erlaubt. Der Nutzer hat unter Fernbedienung > KI eingestellt: %s.', [LevelTexts[Level]]));
  // Ein offenes Fenster hält möglicherweise Teile des Projekts fest
  if (T.Level = alProgram) and (Application.ModalLevel > 0) then
    Fail('In PC_DIMMER ist gerade ein Fenster offen. Bitte den Nutzer, es zu schließen.');
  Schema := T.InputSchema;
  try
    Validate(Args, Schema, '');
  finally
    Schema.Free;
  end;
  FNotes.Clear;
  FAimed.Free;
  FAimed := TJSONArray.Create;
  O := nil;
  try
    Before := FController.UndoText;
    if Tool = 'get_stage' then
      O := StageJson
    else if Tool = 'get_look' then
      O := LookJson
    else if Tool = 'list_items' then
      O := ListJson
    else if Tool = 'get_item' then
      O := ItemJson(FindItem(Args.Str('id'), [Low(TItemKind) .. High(TItemKind)]))
    else if Tool = 'create_scene' then
      O := CreateItem(ikScene, Args)
    else if Tool = 'create_effect' then
      O := CreateItem(ikEffect, Args)
    else if Tool = 'create_sequence' then
      O := CreateItem(ikSequence, Args)
    else if Tool = 'create_cuelist' then
      O := CreateItem(ikCueList, Args)
    else
    begin
      if Tool = 'set_light' then
        SetLight(Args)
      else if Tool = 'clear_light' then
        FController.ClearDirect
      else if Tool = 'run' then
        Run(Args)
      else if Tool = 'delete_item' then
        DeleteItem(Args.Str('id'))
      else
        Undo;
      O := TJSONObject.Create;
      O.PutBool('ok', True);
    end;
    if FNotes.Count > 0 then
      O.AddPair('notes', ToList(FNotes.ToStringArray));
    if FAimed.Count > 0 then
      O.AddPair('aimed', FAimed.Clone as TJSONArray);
    Result := O.ToJSON;
    Said := False;
    if Assigned(OnNote) then
    begin
      if (T.Level = alProgram) and (Tool <> 'undo') then
      begin
        OnNote(FController.UndoText);
        Said := True;
      end;
      if not Said and (T.Level > alRead) then
        OnNote(Tr('KI: ') + IfThen(Tool = 'undo', Tr('Rückgängig: ') + Before.Substring(Length(Tr('KI: '))),
          Tr('Licht gesteuert')));
    end;
  finally
    O.Free;
  end;
end;

{ --- Netzwerk --- }

type
  TAlive = class(TInterfacedObject)
  public
    Server: TApiServer;
  end;

  /// Ein Auftrag an den Hauptthread; gehört beiden Seiten
  TJob = class(TInterfacedObject)
  public
    Event: TEvent;
    State: Integer; // 0 = wartet, 1 = läuft, 2 = abgesagt
    Tool, Text, Error: string;
    Args: TJSONObject;
    destructor Destroy; override;
  end;

destructor TJob.Destroy;
begin
  Args.Free;
  Event.Free;
  inherited;
end;

function ErrorResponse(Code: Integer; const Text: string): THttpResponse;
var
  O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.PutStr('error', Text);
    Result := THttpResponse.Text(Code, O.ToJSON);
  finally
    O.Free;
  end;
end;

constructor TApiServer.Create(Controller: TController; const Post: TPostProc);
var
  A: TAlive;
begin
  inherited Create;
  FPost := Post;
  FApi := TLightApi.Create(Controller);
  FStop := TEvent.Create(nil, True, False, '');
  A := TAlive.Create;
  A.Server := Self;
  FAlive := A;
end;

destructor TApiServer.Destroy;
begin
  Stop;
  if FAlive <> nil then
    (FAlive as TAlive).Server := nil;
  FStop.Free;
  FApi.Free;
  inherited;
end;

procedure TApiServer.Start(const BindIP: string; Port: Word; const Key: string);
begin
  Stop;
  FStop.ResetEvent;
  FKey := Key;
  FHttp := THttpServer.Create(BindIP, Port, Handle);
end;

procedure TApiServer.Stop;
begin
  if FHttp = nil then
    Exit;
  FStop.SetEvent; // weckt wartende Anfragen
  FreeAndNil(FHttp);
  FLastContact := 0;
end;

function TApiServer.Running: Boolean;
begin
  Result := FHttp <> nil;
end;

function TApiServer.Port: Word;
begin
  Result := 0;
  if FHttp <> nil then
    Result := FHttp.Port;
end;

function TApiServer.Connected(Now: UInt64): Boolean;
begin
  Result := Running and (FLastContact > 0) and (Now - Min(Now, FLastContact) < ContactMs);
end;

function TApiServer.Invoke(const Tool: string; Args: TJSONObject): string;
var
  Job: TJob;
  Keep, Alive: IInterface;
  Handles: array [0 .. 1] of THandle;
begin
  Job := TJob.Create;
  Keep := Job;
  Job.Event := TEvent.Create(nil, True, False, '');
  Job.Tool := Tool;
  Job.Args := Args.Clone as TJSONObject;
  Alive := FAlive;
  FPost(
    procedure
    var
      J: TJob;
      S: TApiServer;
    begin
      J := Keep as TJob;
      if TInterlocked.CompareExchange(J.State, 1, 0) <> 0 then
        Exit; // niemand wartet mehr darauf
      S := (Alive as TAlive).Server;
      try
        if (S <> nil) and S.Running then
          J.Text := S.Api.Call(J.Tool, J.Args)
        else
          J.Error := 'Der Zugang wurde ausgeschaltet.';
      except
        on E: Exception do
          J.Error := E.Message;
      end;
      J.Event.SetEvent;
    end);
  Handles[0] := Job.Event.Handle;
  Handles[1] := FStop.Handle;
  case WaitForMultipleObjects(2, @Handles, False, BusyMs) of
    WAIT_OBJECT_0: ;
    WAIT_OBJECT_0 + 1: raise EPCDError.Create('Der Zugang wurde ausgeschaltet.');
  else
    // Abgesagt wird nur, was noch nicht begonnen hat. Sonst käme ein Befehl später doch noch
    if TInterlocked.CompareExchange(Job.State, 2, 0) = 0 then
      raise EPCDError.Create('PC_DIMMER ist gerade beschäftigt, es wurde nichts geändert. Bitte noch einmal versuchen.');
    if WaitForMultipleObjects(2, @Handles, False, BusyMs) <> WAIT_OBJECT_0 then
      raise EPCDError.Create('PC_DIMMER antwortet nicht. Bitte mit get_look prüfen, ob der Befehl gewirkt hat.');
  end;
  if Job.Error <> '' then
    raise EPCDError.Create(Job.Error);
  Result := Job.Text;
end;

/// Vergleicht ohne Hinweis darauf, wie viele Zeichen gestimmt haben
function SameKey(const A, B: string): Boolean;
var
  I, Diff: Integer;
begin
  Diff := Length(A) xor Length(B);
  for I := 1 to Min(Length(A), Length(B)) do
    Diff := Diff or (Ord(A[I]) xor Ord(B[I]));
  Result := (Diff = 0) and (B <> '');
end;

function LocalOrigin(const Origin: string): Boolean;
var
  Host: string;
begin
  Host := Origin.ToLower;
  if Host.StartsWith('http://') then
    Host := Host.Substring(7);
  if Host.Contains(':') then
    Host := Host.Substring(0, Host.IndexOf(':'));
  Result := (Host = 'localhost') or (Host = '127.0.0.1');
end;

function TApiServer.Handle(const R: THttpRequest): THttpResponse;
const
  Prefix = '/api/v1/';
var
  Auth, Text: string;
  Code: Integer;
  Request: THttpRequest;
  Body: TJSONValue;
  T: TToolInfo;
  O: TJSONObject;
  List: TJSONArray;
begin
  // Keine fremde Webseite darf über den Browser dieses PCs ans Licht
  Auth := R.Header('Origin');
  if (Auth <> '') and not LocalOrigin(Auth) then
    Exit(ErrorResponse(403, 'origin not allowed'));
  Auth := R.Header('Authorization');
  if not Auth.StartsWith('Bearer ', True) or not SameKey(Auth.Substring(7).Trim, FKey) then
    Exit(ErrorResponse(401, 'Schlüssel fehlt oder ist falsch (Authorization: Bearer …)'));
  FLastContact := GetTickCount64;

  if R.Path = '/mcp' then
  begin
    if R.Method <> 'POST' then
      Exit(ErrorResponse(405, 'POST only'));
    Request := R;
    Text := McpAnswer(R.Body,
      function(const Tool: string; Args: TJSONObject): string
      begin
        Result := Invoke(Tool, Args);
      end,
      function(const Name: string): string
      begin
        Result := Request.Header(Name);
      end, Code);
    Exit(THttpResponse.Text(Code, Text));
  end;

  if (R.Method = 'GET') and ((R.Path = '/api/v1') or (R.Path = Prefix)) then
  begin
    O := TJSONObject.Create;
    try
      O.PutStr('instructions', ToolInstructions);
      List := TJSONArray.Create;
      O.AddPair('tools', List);
      for T in Tools do
      begin
        List.AddElement(TJSONObject.Create);
        with TJSONObject(List.Items[List.Count - 1]) do
        begin
          PutStr('name', T.Name);
          PutStr('description', T.Description);
          PutStr('level', KindKeys[T.Level]);
          AddPair('parameters', T.InputSchema);
        end;
      end;
      Exit(THttpResponse.Text(200, O.ToJSON));
    finally
      O.Free;
    end;
  end;
  if not R.Path.StartsWith(Prefix) or not FindTool(R.Path.Substring(Length(Prefix)), T) then
    Exit(ErrorResponse(404, 'Diesen Befehl gibt es nicht. GET /api/v1 zeigt alle.'));
  if not((R.Method = 'POST') or (R.Method = 'GET') and (T.Level = alRead)) then
    Exit(ErrorResponse(405, 'POST only'));
  Body := nil;
  try
    try
      if R.Body = nil then
        Body := TJSONObject.Create
      else
        Body := ParseJson(R.Body);
      if not(Body is TJSONObject) then
        raise EPCDError.Create('Hier wird ein JSON-Objekt erwartet.');
      Result := THttpResponse.Text(200, Invoke(T.Name, TJSONObject(Body)));
    except
      on E: EPCDError do
        Result := ErrorResponse(400, E.Message);
    end;
  finally
    Body.Free;
  end;
end;

end.
