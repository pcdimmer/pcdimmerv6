unit PCD.Project;

{ Projektmodell und Projektdatei von PC_DIMMER 6.

  Eine Projektdatei (.pcd6) ist ein ZIP-Archiv mit lesbaren JSON-Dateien:
    manifest.json       Format, Version, Titel, Autor
    fixture-types.json  verwendete Gerätetypen (das Projekt ist damit unabhängig
                        von den Gerätedateien auf dem Rechner)
    fixtures.json       Geräte mit Adresse und Bühnenposition
    groups.json         Gerätegruppen
    scenes.json         Geräteszenen
    flows.json          Sequenzen, Effekte, Knotensteuerungen und Cuelisten
    panels.json         Seiten des Kontrollpanels
    remote.json         Zuordnung von MIDI-Reglern und Pulttasten
    outputs.json        Ausgabegeräte und Universen

  Beim Laden wird jeder Eintrag einzeln geprüft. Defekte Einträge werden gemeldet
  und übersprungen. Unbekannte Dateien und beschädigte Abschnitte bleiben beim
  Speichern im Archiv erhalten. }

interface

uses
  System.SysUtils, System.Classes, System.JSON, System.Generics.Collections,
  PCD.Types, PCD.Curves, PCD.FixtureType, PCD.Items;

const
  ProjectFormatName = 'PC_DIMMER';
  ProjectFormatVersion = 1;
  ProjectFileExtension = '.pcd6';

type
  // Aus PCD.Items, damit für Projekte diese eine Unit genügt
  TProjectItem = PCD.Items.TProjectItem;
  TSceneValue = PCD.Items.TSceneValue;
  TShowItem = PCD.Items.TShowItem;
  TScene = PCD.Items.TScene;
  TRemoteBinding = PCD.Items.TRemoteBinding;

  /// Wofür ein Scheinwerfer da ist
  TFixtureRole = (frNone, frFront, frTop, frBack, frSide, frEffect);

  TFixture = class(TProjectItem)
  public
    FixtureType: TFixtureType; // gehört dem Projekt
    Universe: Integer;         // 0-basiert
    Address: Integer;          // 0-basiert
    InvertPan, InvertTilt: Boolean;
    Curve: TDimmerCurve;
    X, Y, Rotation: Double; // Bühnenposition in Metern, Y = 0 ist hinten
    Z: Double;              // Höhe über dem Bühnenboden
    Role: TFixtureRole;
    /// Eigene Bewegungsbereiche und der gerade gültige: Index, NoArea oder StageAreaIndex
    Calibrations: TArray<TCalibration>;
    Calibration: Integer;
    /// Bühnenkalibrierung, gibt es an jedem Gerät genau einmal. Ihre Ecken sind bei hängenden
    /// Geräten die des Bühnenbodens, bei stehenden die der Bühnendecke, ab hinten links
    StageArea: TCalibration;
    StageReady: Boolean; // sie wurde eingestellt
    /// Freiwillige zweite fünf Punkte auf der anderen Fläche: hängend die Bühnendecke, stehend der
    /// Bühnenboden. Sie verbessern nur das Modell in PCD.Aim und sind kein eigener Bereich
    SecondArea: TCalibration;
    SecondReady: Boolean;
    /// Fest eingestellte Richtung eines Scheinwerfers ohne Motoren, sonst nach Aufgabe
    Aimed: Boolean;
    AimTilt: Double;  // Grad: 0 = senkrecht nach unten, 90 = waagerecht, 180 = nach oben
    AimTurn: Double;  // Grad: 0 = zum Publikum, 90 = nach rechts, 180 = nach hinten
    BeamAngle: Double; // Öffnungswinkel in Grad
    PanRange, TiltRange: Double; // ganzer Drehbereich eines Bewegtscheinwerfers in Grad
    constructor Create; override;
    /// Der gerade gültige Bewegungsbereich
    function GetArea(out Area: TCalibration): Boolean;
    /// Lässt sich mit der Bühnenkalibrierung auf einen Ort richten
    function CanPoint: Boolean;
    function LastAddress: Integer;
    /// Bewegtscheinwerfer ab dieser Höhe hängen, darunter stehen sie
    function Hanging: Boolean;
    /// Kann in zwei Achsen kalibriert werden
    function CanCalibrate: Boolean;
    /// Die Bühnenkalibrierung gilt gerade: Pan und Tilt sind dann der Ort auf der Bühne
    function CanAim: Boolean;
  end;

const
  NoArea = -1;
  StageAreaIndex = -2;
  DefaultBeamAngle = 25.0;
  DefaultPanRange = 540.0;
  DefaultTiltRange = 270.0;

type
  TFixtureGroup = class(TProjectItem)
  public
    FixtureIds: TArray<string>;
  end;

  TOutputRoute = record
    Universe: Integer; // 0-basiert im Projekt
    Port: Integer;     // Port bzw. Art-Net-Portadresse am Ausgabegerät
  end;

  TOutputConfig = class(TProjectItem)
  public
    Driver: string; // z. B. "artnet"
    Enabled: Boolean;
    Settings: TDictionary<string, string>;
    Routes: TArray<TOutputRoute>;
    constructor Create; override;
    destructor Destroy; override;
    function Setting(const AName, Default: string): string;
  end;

  TProject = class
  private
    FFixtureTypes: TObjectList<TFixtureType>;
    FFixtures: TObjectList<TFixture>;
    FGroups: TObjectList<TFixtureGroup>;
    FScenes: TObjectList<TScene>;
    FFlows: TObjectList<TShowItem>;
    FPanels: TObjectList<TPanelPage>;
    FBindings: TArray<TRemoteBinding>;
    FOutputs: TObjectList<TOutputConfig>;
    FExtraFiles: TDictionary<string, TBytes>;
    procedure LoadManifest(Root: TJSONValue; Messages: TMessageList);
    procedure LoadFixtureTypes(Root: TJSONValue; Messages: TMessageList);
    procedure LoadFixtures(Root: TJSONValue; Messages: TMessageList);
    procedure LoadGroups(Root: TJSONValue; Messages: TMessageList);
    procedure LoadScenes(Root: TJSONValue; Messages: TMessageList);
    procedure LoadFlows(Root: TJSONValue; Messages: TMessageList);
    procedure LoadBindings(Root: TJSONValue; Messages: TMessageList);
    procedure LoadPanels(Root: TJSONValue; Messages: TMessageList);
    procedure LoadOutputs(Root: TJSONValue; Messages: TMessageList);
    procedure CheckReferences(Messages: TMessageList);
    function SaveManifest: TJSONValue;
    function SaveFixtureTypes: TJSONValue;
    function SaveFixtures: TJSONValue;
    function SaveGroups: TJSONValue;
    function SaveScenes: TJSONValue;
    function SaveFlows: TJSONValue;
    function SavePanels: TJSONValue;
    function SaveBindings: TJSONValue;
    function SaveOutputs: TJSONValue;
  public
    Title, Author, Comment: string;
    StageWidth, StageDepth, StageHeight: Double; // Meter
    Beat: TBeatSettings;
    constructor Create;
    destructor Destroy; override;
    procedure Clear;

    procedure SaveToStream(Stream: TStream; IncludeExtraFiles: Boolean = True);
    /// Ausgabeeinstellungen als Text, um Änderungen zu erkennen
    function OutputsAsText: string;
    /// Schreibt erst eine temporäre Datei und prüft sie. Die vorherige Fassung
    /// bleibt als .bak erhalten.
    procedure SaveToFile(const FileName: string);
    /// Löst nur dann eine Exception aus, wenn die Datei als Ganzes unlesbar ist.
    /// Das Projekt sollte dafür neu erzeugt sein.
    procedure LoadFromStream(Stream: TStream; Messages: TMessageList);
    procedure LoadFromFile(const FileName: string; Messages: TMessageList);

    /// Übernimmt den Typ in das Projekt. Gibt es den Schlüssel schon, wird der
    /// übergebene Typ freigegeben und der vorhandene geliefert.
    function AddFixtureType(AType: TFixtureType): TFixtureType;
    function FindFixtureType(const Key: string): TFixtureType;
    /// Passt gespeicherte Werte an geänderte Kanalschlüssel an (alt -> neu). Werte
    /// zu nicht mehr genannten Kanälen entfallen.
    procedure RenameAttributes(const FixtureIds: TArray<string>; Keys: TDictionary<string, string>);
    function AddFixture(AType: TFixtureType; const AName: string;
      AUniverse, AAddress: Integer): TFixture;
    /// Entfernt das Gerät samt allen Verweisen
    procedure RemoveFixture(const Id: string);
    function FindFixture(const Id: string): TFixture;
    function FindGroup(const Id: string): TFixtureGroup;
    function FindScene(const Id: string): TScene;
    /// Szene, Sequenz, Effekt, Knotensteuerung oder Cueliste
    function FindItem(const Id: string): TShowItem;
    function FindPanel(const Id: string): TPanelPage;
    /// Szenen und Abläufe
    function AllItems: TArray<TShowItem>;
    /// Ersetzt eine vorhandene Zuordnung derselben Quelle
    procedure SetBinding(const B: TRemoteBinding);
    procedure DeleteBinding(const Source: string);
    procedure DropBindings(const Match: TPredicate<TRemoteBinding>);
    procedure AddItem(Item: TShowItem);
    /// Löscht das Element samt Verweisen in Schritten, Cues und Tasten
    procedure RemoveItem(const Id: string);

    /// Sucht ab der Startposition eine freie Lücke. Geräte überschreiten nie
    /// eine Universumsgrenze.
    procedure FindFreeAddress(ChannelCount: Integer; out Universe, Address: Integer;
      StartUniverse: Integer = 0; StartAddress: Integer = 0);
    /// Meldet doppelt belegte Adressen und Geräte jenseits des Universums
    procedure CheckPatch(Messages: TMessageList);

    property FixtureTypes: TObjectList<TFixtureType> read FFixtureTypes;
    property Bindings: TArray<TRemoteBinding> read FBindings;
    property Fixtures: TObjectList<TFixture> read FFixtures;
    property Groups: TObjectList<TFixtureGroup> read FGroups;
    property Scenes: TObjectList<TScene> read FScenes;
    /// Sequenzen, Effekte, Knotensteuerungen und Cuelisten
    property Flows: TObjectList<TShowItem> read FFlows;
    property Panels: TObjectList<TPanelPage> read FPanels;
    property Outputs: TObjectList<TOutputConfig> read FOutputs;
    /// Dateien im Archiv, die diese Programmversion nicht auswertet (z. B. Medien)
    property ExtraFiles: TDictionary<string, TBytes> read FExtraFiles;
  end;

const
  FixtureRoleKeys: array [TFixtureRole] of string = ('', 'front', 'top', 'back', 'side', 'effect');
  FixtureRoleNames: array [TFixtureRole] of string = ('nicht angegeben', 'Vorderlicht', 'Deckenlicht', 'Gegenlicht',
    'Seitenlicht', 'Effektlicht');
  DefaultStageWidth = 12.0;
  DefaultStageDepth = 8.0;
  DefaultStageHeight = 5.0;
  HangingHeight = 1.0;
  MinStageSize = 2.0;
  MaxStageSize = 60.0;

function FixtureRoleFromKey(const Key: string): TFixtureRole;

implementation

uses
  PCD.Lang, Winapi.Windows, System.IOUtils, System.Math, System.Zip, System.ZLib, System.DateUtils, PCD.Json;

const
  SectionManifest = 'manifest.json';
  SectionTypes = 'fixture-types.json';
  SectionFixtures = 'fixtures.json';
  SectionGroups = 'groups.json';
  SectionScenes = 'scenes.json';
  SectionFlows = 'flows.json';
  SectionPanels = 'panels.json';
  SectionBindings = 'remote.json';
  SectionOutputs = 'outputs.json';
  DamagedFolder = 'damaged/';
  MaxUniverses = 32768; // Adressraum von Art-Net

type
  TItemProc = reference to procedure(O: TJSONObject);

/// Ruft Proc für jedes Element auf und meldet Fehler je Element
procedure ForEachItem(Root: TJSONValue; const What: string; Messages: TMessageList;
  const Proc: TItemProc);
var
  I: Integer;
  V: TJSONValue;
  ItemName: string;
begin
  if not(Root is TJSONArray) then
    raise EPCDError.Create(Tr('Eine Liste wurde erwartet'));
  for I := 0 to TJSONArray(Root).Count - 1 do
  begin
    V := TJSONArray(Root).Items[I];
    ItemName := '';
    try
      if not(V is TJSONObject) then
        raise EPCDError.Create(Tr('unerwarteter Datentyp'));
      ItemName := TJSONObject(V).Str('name');
      Proc(TJSONObject(V));
    except
      on E: Exception do
        Messages.Error(Format(Tr('%s %d "%s" übersprungen: %s'), [What, I + 1, ItemName, E.Message]));
    end;
  end;
end;

{ TFixture }

constructor TFixture.Create;
begin
  inherited;
  Calibration := NoArea;
  StageArea := TCalibration.Create('');
  StageArea.Extra := StageExtra;
  SecondArea := TCalibration.Create('');
  AimTilt := 45;
  BeamAngle := DefaultBeamAngle;
  PanRange := DefaultPanRange;
  TiltRange := DefaultTiltRange;
end;

function FixtureRoleFromKey(const Key: string): TFixtureRole;
var
  R: TFixtureRole;
begin
  for R := frFront to High(R) do
    if SameText(Key, FixtureRoleKeys[R]) then
      Exit(R);
  Result := frNone;
end;

function TFixture.CanAim: Boolean;
begin
  Result := CanPoint and (Calibration = StageAreaIndex);
end;

function TFixture.CanPoint: Boolean;
begin
  Result := CanCalibrate and StageReady;
end;

function TFixture.GetArea(out Area: TCalibration): Boolean;
begin
  Result := True;
  if CanAim then
  begin
    Area := StageArea;
    Area.Name := Tr('Bühnenkalibrierung');
  end
  else if CanCalibrate and InRange(Calibration, 0, High(Calibrations)) then
    Area := Calibrations[Calibration]
  else
  begin
    Area := TCalibration.Whole;
    Result := False;
  end;
end;

function TFixture.Hanging: Boolean;
begin
  Result := Z > HangingHeight;
end;

function TFixture.CanCalibrate: Boolean;
begin
  Result := FixtureType.Has(ckPan) and FixtureType.Has(ckTilt);
end;

function TFixture.LastAddress: Integer;
begin
  Result := Address + FixtureType.Footprint - 1;
end;

{ TOutputConfig }

constructor TOutputConfig.Create;
begin
  inherited;
  Enabled := True;
  Settings := TDictionary<string, string>.Create;
end;

destructor TOutputConfig.Destroy;
begin
  Settings.Free;
  inherited;
end;

function TOutputConfig.Setting(const AName, Default: string): string;
begin
  if not Settings.TryGetValue(AName, Result) then
    Result := Default;
end;

{ TProject }

constructor TProject.Create;
begin
  inherited;
  FFixtureTypes := TObjectList<TFixtureType>.Create(True);
  FFixtures := TObjectList<TFixture>.Create(True);
  FGroups := TObjectList<TFixtureGroup>.Create(True);
  FScenes := TObjectList<TScene>.Create(True);
  FFlows := TObjectList<TShowItem>.Create(True);
  FPanels := TObjectList<TPanelPage>.Create(True);
  FOutputs := TObjectList<TOutputConfig>.Create(True);
  FExtraFiles := TDictionary<string, TBytes>.Create;
  Title := 'Neues Projekt';
  Beat := TBeatSettings.Default;
  StageWidth := DefaultStageWidth;
  StageDepth := DefaultStageDepth;
  StageHeight := DefaultStageHeight;
end;

destructor TProject.Destroy;
begin
  FExtraFiles.Free;
  FOutputs.Free;
  FPanels.Free;
  FFlows.Free;
  FScenes.Free;
  FGroups.Free;
  FFixtures.Free;
  FFixtureTypes.Free;
  inherited;
end;

procedure TProject.Clear;
begin
  FExtraFiles.Clear;
  FOutputs.Clear;
  FBindings := nil;
  FPanels.Clear;
  FFlows.Clear;
  FScenes.Clear;
  FGroups.Clear;
  FFixtures.Clear;
  FFixtureTypes.Clear;
  Title := 'Neues Projekt';
  Author := '';
  Comment := '';
  Beat := TBeatSettings.Default;
  StageWidth := DefaultStageWidth;
  StageDepth := DefaultStageDepth;
  StageHeight := DefaultStageHeight;
end;

{ --- Suchen und Bearbeiten --- }

function TProject.FindFixtureType(const Key: string): TFixtureType;
begin
  for Result in FFixtureTypes do
    if SameText(Result.Key, Key) then
      Exit;
  Result := nil;
end;

procedure TProject.RenameAttributes(const FixtureIds: TArray<string>; Keys: TDictionary<string, string>);
var
  Ids: TDictionary<string, Boolean>;

  procedure Convert(var Values: TArray<TSceneValue>);
  var
    I, N, P: Integer;
    Base, Rest, NewKey: string;
  begin
    N := 0;
    for I := 0 to High(Values) do
    begin
      if Ids.ContainsKey(Values[I].FixtureId) then
      begin
        // Zellennummer und Zusatzwert ("r@3", "dimmer.extra") bleiben erhalten
        Base := Values[I].Attribute;
        P := Base.IndexOfAny(['@', '.']);
        Rest := '';
        if P >= 0 then
        begin
          Rest := Base.Substring(P);
          Base := Base.Substring(0, P);
        end;
        if not Keys.TryGetValue(Base.ToLower, NewKey) then
          Continue;
        Values[I].Attribute := NewKey + Rest;
      end;
      Values[N] := Values[I];
      Inc(N);
    end;
    SetLength(Values, N);
  end;

var
  Id: string;
  Item: TShowItem;
  I: Integer;
begin
  Ids := TDictionary<string, Boolean>.Create;
  try
    for Id in FixtureIds do
      Ids.AddOrSetValue(Id, True);
    for Item in AllItems do
      if Item is TScene then
        Convert(TScene(Item).Values)
      else if Item is TSequence then
        for I := 0 to High(TSequence(Item).Steps) do
          Convert(TSequence(Item).Steps[I].Values);
  finally
    Ids.Free;
  end;
end;

function TProject.AddFixtureType(AType: TFixtureType): TFixtureType;
begin
  Result := FindFixtureType(AType.Key);
  if Result = nil then
  begin
    FFixtureTypes.Add(AType);
    Result := AType;
  end
  else if Result <> AType then
    AType.Free;
end;

function TProject.AddFixture(AType: TFixtureType; const AName: string;
  AUniverse, AAddress: Integer): TFixture;
begin
  Result := TFixture.Create;
  Result.Name := AName;
  Result.FixtureType := AType;
  Result.Universe := AUniverse;
  Result.Address := AAddress;
  FFixtures.Add(Result);
end;

procedure TProject.RemoveFixture(const Id: string);
var
  F: TFixture;
  G: TFixtureGroup;
  S: TShowItem;
  I, N: Integer;
begin
  F := FindFixture(Id);
  if F = nil then
    Exit;
  for G in FGroups do
  begin
    N := 0;
    for I := 0 to High(G.FixtureIds) do
      if G.FixtureIds[I] <> Id then
      begin
        G.FixtureIds[N] := G.FixtureIds[I];
        Inc(N);
      end;
    SetLength(G.FixtureIds, N);
  end;
  for S in FScenes do
    S.RemoveFixture(Id);
  for S in FFlows do
    S.RemoveFixture(Id);
  FFixtures.Remove(F);
end;

function TProject.FindFixture(const Id: string): TFixture;
begin
  for Result in FFixtures do
    if Result.Id = Id then
      Exit;
  Result := nil;
end;

function TProject.FindGroup(const Id: string): TFixtureGroup;
begin
  for Result in FGroups do
    if Result.Id = Id then
      Exit;
  Result := nil;
end;

function TProject.FindScene(const Id: string): TScene;
begin
  for Result in FScenes do
    if Result.Id = Id then
      Exit;
  Result := nil;
end;

function TProject.AllItems: TArray<TShowItem>;
var
  S: TScene;
begin
  Result := nil;
  for S in FScenes do
    Result := Result + [S];
  Result := Result + FFlows.ToArray;
end;

function TProject.FindItem(const Id: string): TShowItem;
var
  Item: TShowItem;
begin
  Result := FindScene(Id);
  if Result = nil then
    for Item in FFlows do
      if Item.Id = Id then
        Exit(Item);
end;

function TProject.FindPanel(const Id: string): TPanelPage;
begin
  for Result in FPanels do
    if Result.Id = Id then
      Exit;
  Result := nil;
end;

procedure TProject.DropBindings(const Match: TPredicate<TRemoteBinding>);
var
  I, N: Integer;
begin
  N := 0;
  for I := 0 to High(FBindings) do
    if not Match(FBindings[I]) then
    begin
      FBindings[N] := FBindings[I];
      Inc(N);
    end;
  SetLength(FBindings, N);
end;

procedure TProject.SetBinding(const B: TRemoteBinding);
var
  I: Integer;
begin
  for I := 0 to High(FBindings) do
    if FBindings[I].Source = B.Source then
    begin
      FBindings[I] := B;
      Exit;
    end;
  FBindings := FBindings + [B];
end;

procedure TProject.DeleteBinding(const Source: string);
begin
  DropBindings(
    function(B: TRemoteBinding): Boolean
    begin
      Result := B.Source = Source;
    end);
end;

procedure TProject.AddItem(Item: TShowItem);
begin
  if Item is TScene then
    FScenes.Add(TScene(Item))
  else
    FFlows.Add(Item);
end;

procedure TProject.RemoveItem(const Id: string);
var
  Item, Other: TShowItem;
  P: TPanelPage;
  Exists: TPredicate<string>;
begin
  Item := FindItem(Id);
  if Item = nil then
    Exit;
  Exists :=
    function(OtherId: string): Boolean
    begin
      Result := OtherId <> Id;
    end;
  for Other in FFlows do
    Other.KeepItems(Exists);
  for P in FPanels do
    P.KeepItems(Exists);
  DropBindings(
    function(B: TRemoteBinding): Boolean
    begin
      Result := B.ItemId = Id;
    end);
  if Item is TScene then
    FScenes.Remove(TScene(Item))
  else
    FFlows.Remove(Item);
end;

procedure TProject.FindFreeAddress(ChannelCount: Integer; out Universe, Address: Integer;
  StartUniverse, StartAddress: Integer);
var
  Used: array [0 .. UniverseSize - 1] of Boolean;
  F: TFixture;
  I, Run: Integer;
begin
  if (ChannelCount < 1) or (ChannelCount > UniverseSize) then
    raise EPCDError.Create(Tr('Ungültige Kanalzahl'));
  Universe := StartUniverse;
  while Universe < MaxUniverses do
  begin
    FillChar(Used, SizeOf(Used), 0);
    for F in FFixtures do
      if F.Universe = Universe then
        for I := Max(0, F.Address) to Min(UniverseSize - 1, F.LastAddress) do
          Used[I] := True;
    Run := 0;
    for I := StartAddress to UniverseSize - 1 do
    begin
      if Used[I] then
        Run := 0
      else
        Inc(Run);
      if Run = ChannelCount then
      begin
        Address := I - ChannelCount + 1;
        Exit;
      end;
    end;
    Inc(Universe);
    StartAddress := 0;
  end;
  raise EPCDError.Create(Tr('Keine freie DMX-Adresse gefunden'));
end;

procedure TProject.CheckPatch(Messages: TMessageList);
var
  I, K: Integer;
  A, B: TFixture;
begin
  for I := 0 to FFixtures.Count - 1 do
  begin
    A := FFixtures[I];
    if A.LastAddress >= UniverseSize then
      Messages.Warning(Format(Tr('"%s" reicht über Adresse 512 hinaus (Universum %d, Adresse %d bis %d).'),
        [A.Name, A.Universe + 1, A.Address + 1, A.LastAddress + 1]));
    for K := I + 1 to FFixtures.Count - 1 do
    begin
      B := FFixtures[K];
      if (A.Universe = B.Universe) and (A.Address <= B.LastAddress) and
        (B.Address <= A.LastAddress) then
        Messages.Warning(Format(Tr('"%s" und "%s" überschneiden sich in Universum %d ab Adresse %d.'),
          [A.Name, B.Name, A.Universe + 1, Max(A.Address, B.Address) + 1]));
    end;
  end;
end;

{ --- Speichern --- }

function TProject.SaveManifest: TJSONValue;
var
  O, B: TJSONObject;
begin
  O := TJSONObject.Create;
  O.PutStr('format', ProjectFormatName);
  O.PutInt('formatVersion', ProjectFormatVersion);
  O.PutStr('title', Title);
  O.PutStr('author', Author);
  O.PutStr('comment', Comment);
  O.PutStr('saved', DateToISO8601(Now, False));
  B := TJSONObject.Create;
  O.AddPair('beat', B);
  Beat.Save(B);
  B := TJSONObject.Create;
  O.AddPair('stage', B);
  B.PutNum('width', StageWidth);
  B.PutNum('depth', StageDepth);
  B.PutNum('height', StageHeight);
  Result := O;
end;

function TProject.SaveFixtureTypes: TJSONValue;
var
  T: TFixtureType;
  F: TFixture;
  Used: Boolean;
begin
  Result := TJSONArray.Create;
  for T in FFixtureTypes do
  begin
    Used := False;
    for F in FFixtures do
      Used := Used or (F.FixtureType = T);
    if Used then
      TJSONArray(Result).AddElement(T.ToJson);
  end;
end;

function SaveCalibration(const C: TCalibration): TJSONObject;
var
  Pan, Tilt: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  if C.Name <> '' then
    Result.PutStr('name', C.Name);
  Pan := TJSONArray.Create;
  Result.AddPair('pan', Pan);
  Tilt := TJSONArray.Create;
  Result.AddPair('tilt', Tilt);
  for I := 0 to 3 do
  begin
    Pan.Add(RoundTo(C.Pan[I], -6));
    Tilt.Add(RoundTo(C.Tilt[I], -6));
  end;
  if (C.PanCenter <> 0) or (C.TiltCenter <> 0) then
  begin
    Result.PutNum('panCenter', RoundTo(C.PanCenter, -6));
    Result.PutNum('tiltCenter', RoundTo(C.TiltCenter, -6));
  end;
  if C.Extra > 0 then
    Result.PutNum('extra', RoundTo(C.Extra, -4));
end;

function LoadCalibration(O: TJSONObject; const Name: string): TCalibration;

  procedure Load(Source: TJSONArray; var Corners: TCornerValues);
  var
    I: Integer;
  begin
    if (Source <> nil) and (Source.Count = 4) then
      for I := 0 to 3 do
        if Source.Items[I] is TJSONNumber then
          Corners[I] := Clamp01(TJSONNumber(Source.Items[I]).AsDouble);
  end;

begin
  Result := TCalibration.Create(O.Str('name', Name));
  Load(O.Arr('pan'), Result.Pan);
  Load(O.Arr('tilt'), Result.Tilt);
  Result.PanCenter := EnsureRange(O.Num('panCenter'), -1, 1);
  Result.TiltCenter := EnsureRange(O.Num('tiltCenter'), -1, 1);
  Result.Extra := EnsureRange(O.Num('extra'), 0, MaxExtra);
end;

procedure SaveAreas(F: TFixture; O: TJSONObject);
var
  C: TCalibration;
  List: TJSONArray;
begin
  if F.StageReady then
    O.AddPair('stageCalibration', SaveCalibration(F.StageArea));
  if F.StageReady and F.SecondReady then
    O.AddPair('stageCalibration2', SaveCalibration(F.SecondArea));
  if F.CanAim then
    O.PutBool('useStageCalibration', True);
  if F.Calibrations = nil then
    Exit;
  O.PutInt('calibration', Max(F.Calibration, NoArea) + 1); // 0 = keine
  List := TJSONArray.Create;
  O.AddPair('calibrations', List);
  for C in F.Calibrations do
    List.AddElement(SaveCalibration(C));
end;

procedure LoadAreas(F: TFixture; O: TJSONObject);
var
  V: TJSONValue;
  I, Active, Moved: Integer;
  Name: string;
begin
  F.StageReady := O.Obj('stageCalibration') <> nil;
  if F.StageReady then
    F.StageArea := LoadCalibration(O.Obj('stageCalibration'), '');
  F.SecondReady := F.StageReady and (O.Obj('stageCalibration2') <> nil);
  if F.SecondReady then
    F.SecondArea := LoadCalibration(O.Obj('stageCalibration2'), '');
  Moved := -1;
  Active := NoArea;
  if O.Arr('calibrations') <> nil then
  begin
    for V in O.Arr('calibrations') do
    begin
      Name := Format(Tr('Bereich %d'), [Length(F.Calibrations) + 1]);
      // Auch ein unlesbarer Eintrag behält seinen Platz, sonst stimmte die Auswahl nicht mehr
      if V is TJSONObject then
        F.Calibrations := F.Calibrations + [LoadCalibration(TJSONObject(V), Name)]
      else
        F.Calibrations := F.Calibrations + [TCalibration.Create(Name)];
    end;
    Active := EnsureRange(O.Int('calibration'), 0, Length(F.Calibrations)) - 1;
    // Frühere Fassungen kannten nur einen Haken "auf den Bühnenboden eingemessen"
    if not F.StageReady then
      for I := 0 to High(F.Calibrations) do
        if (O.Arr('calibrations').Items[I] is TJSONObject) and TJSONObject(O.Arr('calibrations').Items[I]).Bool('floor') and
          ((Moved < 0) or (I = Active)) then
          Moved := I;
    if Moved >= 0 then
    begin
      F.StageReady := True;
      F.StageArea := F.Calibrations[Moved];
      F.StageArea.Name := '';
      Delete(F.Calibrations, Moved, 1);
      if Active = Moved then
        Active := StageAreaIndex
      else if Active > Moved then
        Dec(Active);
    end;
  end;
  F.Calibration := Active;
  if F.StageReady and O.Bool('useStageCalibration') then
    F.Calibration := StageAreaIndex;
end;

function TProject.SaveFixtures: TJSONValue;
var
  F: TFixture;
  O: TJSONObject;
begin
  Result := TJSONArray.Create;
  for F in FFixtures do
  begin
    O := TJSONObject.Create;
    TJSONArray(Result).AddElement(O);
    O.PutStr('id', F.Id);
    O.PutStr('name', F.Name);
    O.PutStr('type', F.FixtureType.Key);
    O.PutInt('universe', F.Universe + 1);
    O.PutInt('address', F.Address + 1);
    if F.InvertPan then
      O.PutBool('invertPan', True);
    if F.InvertTilt then
      O.PutBool('invertTilt', True);
    if F.Curve <> dcLinear then
      O.PutStr('curve', CurveKeys[F.Curve]);
    O.PutNum('x', F.X);
    O.PutNum('y', F.Y);
    O.PutNum('z', F.Z);
    O.PutNum('rotation', F.Rotation);
    if F.Role <> frNone then
      O.PutStr('role', FixtureRoleKeys[F.Role]);
    SaveAreas(F, O);
    if F.Aimed then
    begin
      O.PutNum('aimTilt', F.AimTilt);
      O.PutNum('aimTurn', F.AimTurn);
    end;
    if F.BeamAngle <> DefaultBeamAngle then
      O.PutNum('beamAngle', F.BeamAngle);
    if F.PanRange <> DefaultPanRange then
      O.PutNum('panRange', F.PanRange);
    if F.TiltRange <> DefaultTiltRange then
      O.PutNum('tiltRange', F.TiltRange);
  end;
end;

function TProject.SaveGroups: TJSONValue;
var
  G: TFixtureGroup;
  O: TJSONObject;
  A: TJSONArray;
  S: string;
begin
  Result := TJSONArray.Create;
  for G in FGroups do
  begin
    O := TJSONObject.Create;
    TJSONArray(Result).AddElement(O);
    O.PutStr('id', G.Id);
    O.PutStr('name', G.Name);
    A := TJSONArray.Create;
    O.AddPair('fixtures', A);
    for S in G.FixtureIds do
      A.Add(S);
  end;
end;

function TProject.SaveScenes: TJSONValue;
var
  S: TScene;
  O: TJSONObject;
begin
  Result := TJSONArray.Create;
  for S in FScenes do
  begin
    O := TJSONObject.Create;
    TJSONArray(Result).AddElement(O);
    S.Save(O);
  end;
end;

function TProject.SaveFlows: TJSONValue;
var
  Item: TShowItem;
  O: TJSONObject;
begin
  Result := TJSONArray.Create;
  for Item in FFlows do
  begin
    O := TJSONObject.Create;
    TJSONArray(Result).AddElement(O);
    O.PutStr('type', ItemKindKeys[Item.Kind]);
    Item.Save(O);
  end;
end;

function TProject.SaveBindings: TJSONValue;
var
  I: Integer;
  O: TJSONObject;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(FBindings) do
  begin
    O := TJSONObject.Create;
    TJSONArray(Result).AddElement(O);
    FBindings[I].Save(O);
  end;
end;

function TProject.SavePanels: TJSONValue;
var
  P: TPanelPage;
  O: TJSONObject;
begin
  Result := TJSONArray.Create;
  for P in FPanels do
  begin
    O := TJSONObject.Create;
    TJSONArray(Result).AddElement(O);
    P.Save(O);
  end;
end;

function TProject.SaveOutputs: TJSONValue;
var
  C: TOutputConfig;
  O, RO: TJSONObject;
  A: TJSONArray;
  P: TPair<string, string>;
  R: TOutputRoute;
begin
  Result := TJSONArray.Create;
  for C in FOutputs do
  begin
    O := TJSONObject.Create;
    TJSONArray(Result).AddElement(O);
    O.PutStr('id', C.Id);
    O.PutStr('name', C.Name);
    O.PutStr('driver', C.Driver);
    O.PutBool('enabled', C.Enabled);
    RO := TJSONObject.Create;
    O.AddPair('settings', RO);
    for P in C.Settings do
      RO.PutStr(P.Key, P.Value);
    A := TJSONArray.Create;
    O.AddPair('routes', A);
    for R in C.Routes do
    begin
      RO := TJSONObject.Create;
      A.AddElement(RO);
      RO.PutInt('universe', R.Universe + 1);
      RO.PutInt('port', R.Port);
    end;
  end;
end;

function TProject.OutputsAsText: string;
var
  V: TJSONValue;
begin
  V := SaveOutputs;
  try
    Result := V.ToString;
  finally
    V.Free;
  end;
end;

procedure TProject.SaveToStream(Stream: TStream; IncludeExtraFiles: Boolean);
var
  Zip: TZipFile;
  Extra: TPair<string, TBytes>;

  procedure Put(const Name: string; Value: TJSONValue);
  begin
    try
      Zip.Add(JsonToBytes(Value), Name);
    finally
      Value.Free;
    end;
  end;

begin
  Zip := TZipFile.Create;
  try
    Zip.Open(Stream, zmWrite);
    Put(SectionManifest, SaveManifest);
    Put(SectionTypes, SaveFixtureTypes);
    Put(SectionFixtures, SaveFixtures);
    Put(SectionGroups, SaveGroups);
    Put(SectionScenes, SaveScenes);
    Put(SectionFlows, SaveFlows);
    Put(SectionPanels, SavePanels);
    Put(SectionBindings, SaveBindings);
    Put(SectionOutputs, SaveOutputs);
    if IncludeExtraFiles then
      for Extra in FExtraFiles do
        Zip.Add(Extra.Value, Extra.Key);
    Zip.Close;
  finally
    Zip.Free;
  end;
end;

procedure TProject.SaveToFile(const FileName: string);
var
  TempName: string;
  Stream: TFileStream;
  Check: TProject;
  Messages: TMessageList;
begin
  TempName := FileName + '.tmp';
  try
    Stream := TFileStream.Create(TempName, fmCreate);
    try
      SaveToStream(Stream);
      FlushFileBuffers(Stream.Handle);
    finally
      Stream.Free;
    end;

    // Erst ersetzen, wenn sich die neue Datei vollständig lesen lässt
    Check := TProject.Create;
    Messages := TMessageList.Create;
    try
      Check.LoadFromFile(TempName, Messages);
      if (Check.Fixtures.Count <> Fixtures.Count) or (Check.Scenes.Count <> Scenes.Count) or
        (Check.Groups.Count <> Groups.Count) or (Check.Outputs.Count <> Outputs.Count) or
        (Check.Flows.Count <> Flows.Count) or (Check.Panels.Count <> Panels.Count) then
        raise EPCDError.Create(Tr('Die gespeicherte Datei ist unvollständig. Die bisherige ' +
          'Datei wurde nicht verändert.') + sLineBreak + Messages.AsText);
    finally
      Messages.Free;
      Check.Free;
    end;

    if TFile.Exists(FileName) then
    begin
      if not ReplaceFile(PChar(FileName), PChar(TempName), PChar(FileName + '.bak'), 0, nil, nil) then
        RaiseLastOSError;
    end
    else
      TFile.Move(TempName, FileName);
  except
    if TFile.Exists(TempName) then
      System.SysUtils.DeleteFile(TempName);
    raise;
  end;
end;

{ --- Laden --- }

procedure TProject.LoadManifest(Root: TJSONValue; Messages: TMessageList);
var
  O: TJSONObject;
  Version: Integer;
begin
  if not(Root is TJSONObject) then
    raise EPCDError.Create(Tr('unerwarteter Aufbau'));
  O := TJSONObject(Root);
  Version := O.Int('formatVersion');
  if Version > ProjectFormatVersion then
    Messages.Warning(Tr('Das Projekt stammt aus einer neueren Programmversion. ' +
      'Einzelne Angaben können beim Speichern verloren gehen.'));
  // Hier werden künftig ältere Formatversionen umgewandelt
  Title := O.Str('title', Title);
  Author := O.Str('author');
  Comment := O.Str('comment');
  if O.GetValue('beat') is TJSONObject then
    Beat.Load(TJSONObject(O.GetValue('beat')));
  if O.GetValue('stage') is TJSONObject then
  begin
    StageWidth := EnsureRange(O.Obj('stage').Num('width', StageWidth), MinStageSize, MaxStageSize);
    StageDepth := EnsureRange(O.Obj('stage').Num('depth', StageDepth), MinStageSize, MaxStageSize);
    StageHeight := EnsureRange(O.Obj('stage').Num('height', StageHeight), MinStageSize, MaxStageSize);
  end;
end;

procedure TProject.LoadFixtureTypes(Root: TJSONValue; Messages: TMessageList);
begin
  ForEachItem(Root, Tr('Gerätetyp'), Messages,
    procedure(O: TJSONObject)
    var
      T: TFixtureType;
    begin
      T := TFixtureType.Create;
      try
        T.FromJson(O);
        if FindFixtureType(T.Key) <> nil then
          raise EPCDError.Create(Tr('Schlüssel ist doppelt'));
        FFixtureTypes.Add(T);
      except
        T.Free;
        raise;
      end;
    end);
end;

procedure TProject.LoadFixtures(Root: TJSONValue; Messages: TMessageList);
begin
  ForEachItem(Root, Tr('Gerät'), Messages,
    procedure(O: TJSONObject)
    var
      F: TFixture;
    begin
      F := TFixture.Create;
      try
        F.Id := O.Str('id');
        if (F.Id = '') or (FindFixture(F.Id) <> nil) then
          raise EPCDError.Create(Tr('Kennung fehlt oder ist doppelt'));
        F.Name := O.Str('name');
        F.FixtureType := FindFixtureType(O.Str('type'));
        if F.FixtureType = nil then
          raise EPCDError.CreateFmt(Tr('Gerätetyp "%s" fehlt'), [O.Str('type')]);
        F.Universe := O.Int('universe') - 1;
        F.Address := O.Int('address') - 1;
        if (F.Universe < 0) or (F.Universe >= MaxUniverses) or (F.Address < 0) or
          (F.Address >= UniverseSize) then
          raise EPCDError.Create(Tr('ungültige DMX-Adresse'));
        F.InvertPan := O.Bool('invertPan');
        F.InvertTilt := O.Bool('invertTilt');
        F.Curve := CurveFromKey(O.Str('curve'));
        F.X := O.Num('x');
        F.Y := O.Num('y');
        F.Z := O.Num('z');
        F.Rotation := O.Num('rotation');
        F.Role := FixtureRoleFromKey(O.Str('role'));
        LoadAreas(F, O);
        F.Aimed := O.GetValue('aimTilt') <> nil;
        F.AimTilt := EnsureRange(O.Num('aimTilt', F.AimTilt), 0, 180);
        F.AimTurn := O.Num('aimTurn');
        F.BeamAngle := EnsureRange(O.Num('beamAngle', F.BeamAngle), 1, 120);
        F.PanRange := EnsureRange(O.Num('panRange', F.PanRange), 90, 900);
        F.TiltRange := EnsureRange(O.Num('tiltRange', F.TiltRange), 90, 360);
        FFixtures.Add(F);
      except
        F.Free;
        raise;
      end;
    end);
end;

procedure TProject.LoadGroups(Root: TJSONValue; Messages: TMessageList);
begin
  ForEachItem(Root, Tr('Gruppe'), Messages,
    procedure(O: TJSONObject)
    var
      G: TFixtureGroup;
      A: TJSONArray;
      V: TJSONValue;
    begin
      G := TFixtureGroup.Create;
      try
        G.Id := O.Str('id');
        if (G.Id = '') or (FindGroup(G.Id) <> nil) then
          raise EPCDError.Create(Tr('Kennung fehlt oder ist doppelt'));
        G.Name := O.Str('name');
        A := O.Arr('fixtures');
        if A <> nil then
          for V in A do
            if FindFixture(V.Value) <> nil then
              G.FixtureIds := G.FixtureIds + [V.Value]
            else
              Messages.Warning(Format(Tr('Gruppe "%s": unbekanntes Gerät entfernt'), [G.Name]));
        FGroups.Add(G);
      except
        G.Free;
        raise;
      end;
    end);
end;

procedure ReportMissing(Messages: TMessageList; Item: TShowItem; Count: Integer);
begin
  if Count > 0 then
    Messages.Warning(Format(Tr('%s "%s": %d Verweise auf fehlende Elemente entfernt'),
      [Tr(ItemKindNames[Item.Kind]), Item.Name, Count]));
end;

procedure TProject.LoadScenes(Root: TJSONValue; Messages: TMessageList);
begin
  ForEachItem(Root, Tr('Szene'), Messages,
    procedure(O: TJSONObject)
    var
      S: TScene;
    begin
      S := TScene.Create;
      try
        S.Load(O);
        if (S.Id = '') or (FindItem(S.Id) <> nil) then
          raise EPCDError.Create(Tr('Kennung fehlt oder ist doppelt'));
        FScenes.Add(S);
      except
        S.Free;
        raise;
      end;
    end);
end;

procedure TProject.LoadFlows(Root: TJSONValue; Messages: TMessageList);
begin
  ForEachItem(Root, Tr('Ablauf'), Messages,
    procedure(O: TJSONObject)
    var
      Item: TShowItem;
      C: TShowItemClass;
    begin
      C := ItemClassFromKey(O.Str('type'));
      if (C = nil) or (C = TScene) then
        raise EPCDError.CreateFmt(Tr('unbekannte Art "%s"'), [O.Str('type')]);
      Item := C.Create;
      try
        Item.Load(O);
        if (Item.Id = '') or (FindItem(Item.Id) <> nil) then
          raise EPCDError.Create(Tr('Kennung fehlt oder ist doppelt'));
        FFlows.Add(Item);
      except
        Item.Free;
        raise;
      end;
    end);
end;

procedure TProject.LoadBindings(Root: TJSONValue; Messages: TMessageList);
begin
  ForEachItem(Root, Tr('Fernbedienung'), Messages,
    procedure(O: TJSONObject)
    var
      B: TRemoteBinding;
    begin
      if not B.Load(O) then
        raise EPCDError.Create(Tr('unbekannte Zuordnung'));
      if (B.Attribute = '') and (B.Action in ItemActions) and (FindItem(B.ItemId) = nil) or
        (B.GroupId <> '') and (FindGroup(B.GroupId) = nil) then
        raise EPCDError.Create(Tr('das Ziel gibt es nicht mehr'));
      SetBinding(B);
    end);
end;

procedure TProject.LoadPanels(Root: TJSONValue; Messages: TMessageList);
begin
  ForEachItem(Root, Tr('Tastenseite'), Messages,
    procedure(O: TJSONObject)
    var
      P: TPanelPage;
    begin
      P := TPanelPage.Create;
      try
        P.Load(O);
        if (P.Id = '') or (FindPanel(P.Id) <> nil) then
          raise EPCDError.Create(Tr('Kennung fehlt oder ist doppelt'));
        FPanels.Add(P);
      except
        P.Free;
        raise;
      end;
    end);
end;

procedure TProject.CheckReferences(Messages: TMessageList);
var
  Known: TDictionary<string, Boolean>;
  F: TFixture;
  P: TPanelPage;
  Item: TShowItem;
  Exists: TPredicate<string>;
  N: Integer;
begin
  Known := TDictionary<string, Boolean>.Create;
  try
    for F in FFixtures do
      Known.Add(F.Id, True);
    Exists :=
      function(Id: string): Boolean
      begin
        Result := Known.ContainsKey(Id);
      end;
    for Item in FScenes do
    begin
      N := Item.KeepFixtures(Exists);
      if N > 0 then
        Messages.Warning(Format(Tr('Szene "%s": %d ungültige Werte übersprungen'), [Item.Name, N]));
    end;
    for Item in FFlows do
    begin
      N := Item.KeepFixtures(Exists);
      if N > 0 then
        Messages.Warning(Format(Tr('%s "%s": %d Einträge für unbekannte Geräte übersprungen'),
          [Tr(ItemKindNames[Item.Kind]), Item.Name, N]));
    end;
    // Sequenzen bestehen nur aus Szenen, Zeitleisten aus allem darunter, Cues aus allem außer Cuelisten
    Known.Clear;
    for Item in FScenes do
      Known.Add(Item.Id, True);
    for Item in FFlows do
      if Item.Kind = ikSequence then
        ReportMissing(Messages, Item, Item.KeepItems(Exists));
    for Item in FFlows do
      if Item.Kind in ClipKinds then
        Known.Add(Item.Id, True);
    for Item in FFlows do
      if Item.Kind = ikTimeline then
        ReportMissing(Messages, Item, Item.KeepItems(Exists));
    for Item in FFlows do
      if Item.Kind in [ikTimeline, ikAudio] then
        Known.Add(Item.Id, True);

    for Item in FFlows do
      if Item.Kind = ikCueList then
        ReportMissing(Messages, Item, Item.KeepItems(Exists));
    for Item in FFlows do
      Known.AddOrSetValue(Item.Id, True);
    for Item in FFlows do
      if Item.Kind = ikSchedule then
        ReportMissing(Messages, Item, Item.KeepItems(Exists));
    for P in FPanels do
    begin
      N := P.KeepItems(Exists);
      if N > 0 then
        Messages.Warning(Format(Tr('Tastenseite "%s": %d Tasten ohne Ziel entfernt'), [P.Name, N]));
    end;
  finally
    Known.Free;
  end;
end;

procedure TProject.LoadOutputs(Root: TJSONValue; Messages: TMessageList);
begin
  ForEachItem(Root, Tr('Ausgabe'), Messages,
    procedure(O: TJSONObject)
    var
      C: TOutputConfig;
      SO: TJSONObject;
      A: TJSONArray;
      I: Integer;
      V: TJSONValue;
      R: TOutputRoute;
    begin
      C := TOutputConfig.Create;
      try
        C.Id := O.Str('id', C.Id);
        C.Name := O.Str('name');
        C.Driver := O.Str('driver');
        if C.Driver = '' then
          raise EPCDError.Create(Tr('Treiber fehlt'));
        C.Enabled := O.Bool('enabled', True);
        SO := O.Obj('settings');
        if SO <> nil then
          for I := 0 to SO.Count - 1 do
            C.Settings.AddOrSetValue(SO.Pairs[I].JsonString.Value, SO.Pairs[I].JsonValue.Value);
        A := O.Arr('routes');
        if A <> nil then
          for V in A do
            if V is TJSONObject then
            begin
              R.Universe := TJSONObject(V).Int('universe') - 1;
              R.Port := TJSONObject(V).Int('port');
              if (R.Universe >= 0) and (R.Universe < MaxUniverses) then
                C.Routes := C.Routes + [R]
              else
                Messages.Warning(Format(Tr('Ausgabe "%s": ungültiges Universum übersprungen'), [C.Name]));
            end;
        FOutputs.Add(C);
      except
        C.Free;
        raise;
      end;
    end);
end;

type
  TSectionProc = procedure(Root: TJSONValue; Messages: TMessageList) of object;

{ TZipFile.Read(Index, Bytes) legt den Puffer nach dem Inhaltsverzeichnis an, liest
  aber die Länge aus dem lokalen Dateikopf. Bei beschädigten Dateien überschreibt
  das fremden Speicher. Hier wird begrenzt gelesen und die Prüfsumme kontrolliert. }
function ReadZipEntry(Zip: TZipFile; Index: Integer): TBytes;
const
  MaxSize = 1 shl 30;
var
  Source: TStream;
  LocalHeader, Info: TZipHeader;
  Size, Count: Int64;
begin
  Info := Zip.FileInfo[Index];
  if Info.UncompressedSize > MaxSize then
    raise EPCDError.Create(Tr('unglaubwürdige Größe'));
  Result := nil;
  Zip.Read(Index, Source, LocalHeader);
  try
    // In Stücken lesen, damit eine falsche Größe nicht unnötig Speicher belegt
    Size := 0;
    while Size < Info.UncompressedSize do
    begin
      Count := Min(Int64(Info.UncompressedSize) - Size, 1 shl 20);
      SetLength(Result, Size + Count);
      Count := Source.Read(Result[Size], Count);
      if Count <= 0 then
        raise EPCDError.Create(Tr('die Daten sind unvollständig'));
      Inc(Size, Count);
    end;
    SetLength(Result, Size);
  finally
    Source.Free;
  end;
  if (Size > 0) and (crc32(0, @Result[0], Size) <> Info.CRC32) then
    raise EPCDError.Create(Tr('die Prüfsumme stimmt nicht'));
end;

procedure TProject.LoadFromStream(Stream: TStream; Messages: TMessageList);
var
  Zip: TZipFile;
  Files: TDictionary<string, TBytes>;
  Data: TBytes;
  I: Integer;
  Unreadable: TStringList;
  EntryName: string;

  procedure Section(const Name, Title: string; const Proc: TSectionProc; Optional: Boolean = False);
  var
    Bytes: TBytes;
    Root: TJSONValue;
  begin
    if not Files.TryGetValue(Name, Bytes) then
    begin
      // Als unlesbar gemeldete Abschnitte nicht zusätzlich als fehlend melden
      if not Optional and (Unreadable.IndexOf(Name) < 0) then
        Messages.Warning(Format(Tr('Der Abschnitt "%s" fehlt in der Projektdatei.'), [Title]));
      Exit;
    end;
    Files.Remove(Name);
    try
      Root := ParseJson(Bytes);
      try
        Proc(Root, Messages);
      finally
        Root.Free;
      end;
    except
      on E: Exception do
      begin
        Messages.Error(Format(Tr('Der Abschnitt "%s" ist beschädigt: %s. Er bleibt unter ' +
          '"%s" in der Projektdatei erhalten.'), [Title, E.Message, DamagedFolder + Name]));
        FExtraFiles.AddOrSetValue(DamagedFolder + Name, Bytes);
      end;
    end;
  end;

var
  Extra: TPair<string, TBytes>;
begin
  Clear;
  Files := TDictionary<string, TBytes>.Create;
  Unreadable := TStringList.Create;
  Zip := TZipFile.Create;
  try
    try
      Zip.Open(Stream, zmRead);
    except
      on E: Exception do
        raise EPCDError.Create(Tr('Die Datei ist kein lesbares PC_DIMMER-Projekt: ') + E.Message);
    end;
    for I := 0 to Zip.FileCount - 1 do
    begin
      EntryName := Format(Tr('Datei %d'), [I + 1]);
      try
        EntryName := Zip.FileName[I]; // kann bei beschädigten Namen scheitern
        Data := ReadZipEntry(Zip, I);
        Files.AddOrSetValue(EntryName, Data);
      except
        on E: Exception do
        begin
          Unreadable.Add(EntryName);
          Messages.Error(Format(Tr('"%s" ist im Archiv beschädigt: %s'), [EntryName, E.Message]));
        end;
      end;
    end;
    if not Files.ContainsKey(SectionManifest) and (Unreadable.IndexOf(SectionManifest) < 0) then
      raise EPCDError.Create(Tr('Die Datei ist kein PC_DIMMER-6-Projekt.'));

    Section(SectionManifest, Tr('Projektangaben'), LoadManifest);
    Section(SectionTypes, Tr('Gerätetypen'), LoadFixtureTypes);
    Section(SectionFixtures, Tr('Geräte'), LoadFixtures);
    Section(SectionGroups, Tr('Gruppen'), LoadGroups);
    Section(SectionScenes, Tr('Szenen'), LoadScenes);
    Section(SectionFlows, Tr('Abläufe'), LoadFlows, True);
    Section(SectionPanels, Tr('Kontrollpanel'), LoadPanels, True);
    Section(SectionBindings, Tr('Fernbedienung'), LoadBindings, True);
    CheckReferences(Messages);
    Section(SectionOutputs, Tr('Ausgaben'), LoadOutputs);
    for Extra in Files do
      FExtraFiles.AddOrSetValue(Extra.Key, Extra.Value);
  finally
    Zip.Free;
    Unreadable.Free;
    Files.Free;
  end;
  CheckPatch(Messages);
end;

procedure TProject.LoadFromFile(const FileName: string; Messages: TMessageList);
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(FileName, fmOpenRead or fmShareDenyWrite);
  try
    LoadFromStream(Stream, Messages);
  finally
    Stream.Free;
  end;
end;

end.
