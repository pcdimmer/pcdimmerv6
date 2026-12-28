unit App.Controller;

{ Zentrale Steuerklasse zwischen Oberfläche und Kern: Auswahl, Bearbeiten mit
  Rückgängig, Szenen, Laden und Speichern. Enthält selbst keine Fenster und ist
  dadurch automatisch testbar. }

interface

uses
  System.SysUtils, System.Classes, System.JSON, System.Generics.Collections, PCD.Types, PCD.Items,
  PCD.FixtureType, PCD.Project, PCD.Kernel, PCD.Engine, PCD.DeviceLibrary, PCD.Color, PCD.Flow, PCD.Media,
  PCD.Legacy, PCD.Import;

type
  TChangeKind = (
    ckProject,    // Geräte, Gruppen, Szenen oder Einstellungen geändert
    ckSelection,  // andere Geräte ausgewählt
    ckFile);      // Dateiname oder "geändert" gewechselt
  TChangeKindSet = set of TChangeKind;
  TChangeEvent = procedure(Changes: TChangeKindSet) of object;

  TAddFixtureOptions = record
    Count: Integer;
    Name: string;
    Universe, Address: Integer; // 0-basiert, Startadresse des ersten Geräts
    CreateGroup: Boolean;
  end;

  /// Anzeige einer Taste des Kontrollpanels
  TPanelState = record
    Title, Sub: string; // Title leer = Element fehlt
    Active: Boolean;
    Value: Double;      // Reglerstellung
    Progress: Single;
  end;

  /// Ein Bedienelement für Fernbedienungen (Web, Pult): eine Eigenschaft eines Geräts
  TDeviceControl = record
    Attribute, Title: string;
    Kind: TChannelKind;
    Style: TFunctionStyle;
    Tiles: TArray<TFixtureRange>; // Auswahl; der Wert ist jeweils Middle
  end;

  TController = class
  private type
    TUndoStep = record
      Description: string;
      Data: TBytes;
      MergeKey: string;
    end;
    /// Ein Start während der Aufnahme
    TTake = record
      ItemId: string;
      StartMs, EndMs: Double; // EndMs < 0: läuft noch
      FadeMs: Integer;
    end;
  private
    FEngine: TPCDEngine;
    FLibrary: TFixtureLibrary;
    FMessages: TMessageList;
    FSelection: TList<string>;
    FCells: TDictionary<string, TArray<Integer>>; // einzeln gewählte Pixel je Gerät
    FCellStamp: Integer;
    FUndo, FRedo: TList<TUndoStep>;
    FFileName: string;
    FModified: Boolean;
    FOnChange: TChangeEvent;
    FMixWhite: Boolean;
    FAimId: string; // wird gerade kalibriert
    FAimPan, FAimTilt: Double;
    FAimLight: Boolean;
    FEditingSceneId: string;
    FFlashing: TList<string>;
    FFolders: TArray<string>;
    FRecordId: string;
    FRecordTrack: Integer;
    FTakes: TArray<TTake>;
    FRecordAt: Double; // letzte Stelle während der Aufnahme
    procedure ItemPlayed(const Id: string; Started: Boolean; FadeMs: Integer);
    procedure CloseTakes(AtMs: Double);
    procedure WatchRecording;
    procedure SetFileName(const Value: string);
    function TimelineOf(const Id: string): TTimeline;
    function FreeName(const Base: string): string;
    function DirectValues: TArray<TSceneValue>;
    function StepValues(const Step: TSequenceStep): TArray<TSceneValue>;
    procedure ShowValues(const Values: TArray<TSceneValue>);
    procedure OpenShutter(F: TFixture; Cell: Integer = -1);
    procedure SetOne(F: TFixture; const Attribute: string; Value: Double; Cell: Integer);
    procedure SetColorOne(F: TFixture; const Color: TRGB; White: Boolean; Cell: Integer);
    function CurrentLook: TArray<TKernelTarget>;
    function Snapshot(const Description, MergeKey: string): TUndoStep;
    procedure Restore(const Step: TUndoStep; Undoing: Boolean);
    function SceneFixtures: TArray<string>;
    function OfSelected(const Values: TArray<TSceneValue>; Selected: Boolean): TArray<TSceneValue>;
    procedure Notify(Changes: TChangeKindSet);
    procedure SetModified(Value: Boolean);
    function NextRowY: Double;
    procedure CleanSelection;
  public
    constructor Create;
    destructor Destroy; override;

    { Datei }
    procedure NewProject;
    procedure Open(const AFileName: string);
    procedure Save(const AFileName: string);
    /// Öffnet eine automatische Sicherung als ungespeichertes Projekt
    procedure Recover(const AutosaveFile: string);
    /// Öffnet ein Projekt aus Version 4 als neues, noch nicht gespeichertes Projekt
    procedure Import(const OldFile: string);

    { Rückgängig: vor jeder Änderung am Projekt BeginEdit, danach EndEdit.
      Aufeinanderfolgende Änderungen mit gleichem MergeKey ergeben einen Schritt. }
    procedure BeginEdit(const Description: string; const MergeKey: string = '');
    procedure EndEdit(PatchChanged: Boolean = True);
    procedure Undo;
    procedure Redo;
    function UndoText: string;
    function RedoText: string;

    { Auswahl }
    procedure Select(const Ids: TArray<string>);
    procedure SelectAll;
    function IsSelected(const Id: string): Boolean;
    function SelectedFixtures: TArray<TFixture>;
    { Einzelne Pixel (Zellen) ausgewählter Geräte. Ohne gewählte Pixel gilt die
      direkte Bedienung dem ganzen Gerät. Select hebt die Pixelauswahl auf. }
    procedure SelectCells(const FixtureId: string; const Cells: TArray<Integer>);
    procedure ClearCells;
    /// Gewählte Pixel, 0-basiert und aufsteigend; leer = ganzes Gerät
    function CellsOf(F: TFixture): TArray<Integer>;
    function HasCells: Boolean;
    /// "r" wird zu "r@3". Eigenschaften, die sich alle Pixel teilen, bleiben unverändert.
    function CellAttribute(F: TFixture; const Attribute: string; Cell: Integer): string;
    /// Ändert sich mit jeder anderen Pixelauswahl
    property CellStamp: Integer read FCellStamp;

    { Geräte }
    /// Prüft, ob die Geräte an die Adresse passen. Leerer Text = alles frei.
    function CheckAddress(AType: TFixtureType; Count, Universe, Address: Integer): string;
    procedure AddFixtures(AType: TFixtureType; const Options: TAddFixtureOptions);
    procedure DeleteSelected;
    /// Verschiebt die ausgewählten Geräte auf der Bühne (Meter)
    procedure MoveSelected(DX, DY: Double);
    /// Größe der Bühne in Metern. Die Geräte behalten ihren Abstand zur Bühnenmitte
    /// Height = 0 lässt die Höhe, wie sie ist
    procedure SetStageSize(Width, Depth: Double; Height: Double = 0);
    /// Meldung, falls sich das Gerät Adressen mit anderen teilt, sonst leer
    function AddressConflict(F: TFixture): string;
    procedure CreateGroup(const Name: string);
    procedure DeleteGroup(const Id: string);

    { Gerätetypen (Geräteeditor) }
    /// Der letzte Ordner nimmt eigene Geräte auf
    procedure LoadLibrary(const Folders: TArray<string>);
    /// Speichert eine Kopie als eigenes Gerät; gleiche Schlüssel werden ersetzt
    procedure SaveDevice(AType: TFixtureType);
    /// Löscht ein eigenes Gerät. Ein gleichnamiges mitgeliefertes gilt dann wieder.
    procedure DeleteDevice(const Key: string);
    function IsOwnDevice(AType: TFixtureType): Boolean;
    /// Noch nicht benutzter Schlüssel und Dateiname
    function NewDeviceKey(const Vendor, Name: string): string;
    /// Anzahl der Geräte dieses Typs im Projekt
    function DeviceUseCount(const Key: string): Integer;
    /// Tauscht den Typ im Projekt gegen eine Kopie von AType. Szenen behalten ihre Werte.
    /// Projekte aus der Zeit vor den Bereichen kennen z. B. die Grenze zwischen
    /// Dimmer und Strobe nicht. Baugleiche Geräte der Bibliothek liefern sie nach.
    procedure UpgradeDevices;
    procedure ReplaceDevice(const OldKey: string; AType: TFixtureType);

    { Direkte Bedienung der ausgewählten Geräte }
    procedure SetAttribute(const Attribute: string; Value: Double);
    { Dasselbe für beliebige Geräte, unabhängig von der Auswahl am PC }
    procedure SetAttributeOf(const Fixtures: TArray<TFixture>; const Attribute: string; Value: Double);
    procedure SetColorOf(const Fixtures: TArray<TFixture>; const Color: TRGB; White: Boolean);
    procedure ReleaseAttributeOf(const Fixtures: TArray<TFixture>; const Attribute: string);
    function FixturesOf(const Ids: TArray<string>): TArray<TFixture>;
    /// Alle Bedienelemente eines Gerätetyps, die wichtigsten zuerst
    class function DeviceControls(T: TFixtureType): TArray<TDeviceControl>; static;
    /// Öffnet auf Wunsch einen geschlossenen Dimmer gleich mit
    procedure SetColor(const Color: TRGB);
    /// Gibt die Eigenschaft wieder an laufende Szenen bzw. die Grundstellung zurück
    procedure ReleaseAttribute(const Attribute: string);
    function IsDirect(const FixtureId, Attribute: string): Boolean;
    procedure ClearDirect;
    function DirectCount: Integer;
    /// Je Gerät (Reihenfolge des Projekts), ob es von Hand eingestellt ist und dadurch einer
    /// laufenden Szene oder einem Ablauf nicht folgt
    function ManualStates: TArray<TManualState>;
    function BlockedFixtures: TArray<string>;
    procedure ReleaseFixtures(const Ids: TArray<string>);
    /// Geräte für einen fertigen Effekt: die passenden der Auswahl, ohne Auswahl alle passenden
    function MoodFixtures: TArray<string>;
    /// Legt einen fertigen Effekt an und startet ihn
    function CreateMood(Shape: TEffectShape): string;

    { Szenen }
    /// WholeLook speichert alle Werte der Geräte, die gerade nicht in Grundstellung
    /// sind, sonst nur die direkt eingestellten. OnlySelected übergeht alle Geräte, die
    /// nicht ausgewählt sind; beim Aktualisieren behalten diese ihre bisherigen Werte.
    function CreateScene(const Name: string; FadeMs: Integer; WholeLook: Boolean = False;
      OnlySelected: Boolean = False): TScene;
    procedure UpdateScene(const Id: string; OnlySelected: Boolean = False);
    procedure EditScene(const Id: string);
    /// Nimmt die ausgewählten Geräte aus der Szene, die gerade bearbeitet wird, und lässt
    /// ihre direkt eingestellten Werte los. Ohne Szene geschieht nur Letzteres.
    procedure RemoveSelectedFromScene;
    /// Gibt es für RemoveSelectedFromScene etwas zu tun?
    function CanRemoveFromScene: Boolean;
    procedure DeleteScene(const Id: string);
    procedure ToggleScene(const Id: string);
    /// Bis zu fünf verschiedene Farben der Szene für die Anzeige
    function SceneColors(S: TScene): TArray<TRGB>;
    /// Szene, deren Werte gerade in der direkten Bedienung liegen (oder leer)
    property EditingSceneId: string read FEditingSceneId;

    { Abläufe: Sequenzen, Effekte, Knotensteuerungen und Cuelisten }
    procedure AddItem(Item: TShowItem);
    /// Legt eine eingeschaltete Zeitsteuerung für die nächste volle Stunde an
    function CreateSchedule(const ItemId: string): string;
    /// "Sa 26.12.2026 18:00"
    function DayTimeText(At: TDateTime): string;
    /// "täglich 18:00 – 23:00"
    function ScheduleText(S: TSchedule): string;
    /// Woher der Takt kommt; Key fasst Änderungen beim Ziehen eines Reglers zusammen
    procedure SetBeat(const B: TBeatSettings; const Key: string = '');
    /// Neues Element mit brauchbaren Vorgaben, möglichst für die ausgewählten Geräte
    function CreateItem(Kind: TItemKind): TShowItem;
    function DuplicateItem(const Id: string): string;
    procedure DeleteItem(const Id: string);
    procedure ToggleItem(const Id: string);
    function CreateChaser(const Name: string; const Options: TChaserOptions): string;
    /// Hängt je Szene einen Schritt an, mit den Zeiten des letzten Schritts
    procedure AddSteps(const SequenceId: string; const SceneIds: TArray<string>);
    /// Speichert die direkt eingestellten Werte als Schritt (Index -1 = neuer Schritt)
    function RecordStep(const SequenceId: string; Index: Integer = -1): Integer;
    /// Lädt einen Schritt zum Bearbeiten in die direkte Bedienung
    procedure LoadStep(const SequenceId: string; Index: Integer);
    /// Merkt sich alles, was gerade läuft, als Cue (Index -1 = neuer Cue)
    function RecordCue(const ListId: string; Index: Integer = -1): Integer;
    function StepColors(const Step: TSequenceStep): TArray<TRGB>;
    function ItemColors(Item: TShowItem): TArray<TRGB>;
    function ItemInfo(Item: TShowItem): string;

    { Audioszenen }
    /// Legt je Datei eine Audioszene an; liefert die Id der ersten
    function AddAudioScenes(const FileNames: TArray<string>): string;

    { Kalibrierung }
    /// Fährt das Gerät direkt an, ohne Kalibrierung und gleich was gerade läuft;
    /// Light schaltet dazu die Lampe ein
    procedure AimFixture(F: TFixture; Pan, Tilt: Double; Light: Boolean);
    /// Danach gilt wieder, was vorher lief
    procedure EndAim;
    procedure RenewAim;
    /// Steht das Gerät gerade in einer Stellung, für die keine Kalibrierung gilt?
    function IsRawAim(F: TFixture): Boolean;

    { Zeitleisten }
    /// Neuer Block mit passender Länge und den Blendzeiten des Elements
    function NewClip(const TimelineId, ItemId: string; StartMs: Integer): TClip;
    /// Track -1 = neue Lichtspur; liefert die Id des Blocks
    function AddClip(const TimelineId, ItemId: string; Track, StartMs: Integer): string;
    /// Legt Musik hinter den letzten Block der Spur oder an StartMs; Track -1 = erste
    /// freie Musikspur, bei Bedarf eine neue
    function AddMusic(const TimelineId, FileName: string; Track, StartMs: Integer): string;
    function AddTrack(const TimelineId: string; Audio: Boolean): Integer;
    /// Startet, hält an oder setzt fort
    procedure PlayPause(const TimelineId: string; FromMs: Double = -1);
    /// Zur vorigen Marke oder zum Anfang
    procedure TimelineBack(const TimelineId: string);
    /// Ermittelt Tempo und ersten Schlag aus der ersten Musik
    procedure FindBeat(const TimelineId: string);
    /// Zeichnet auf, welche Szenen und Abläufe von Hand gestartet werden
    procedure StartRecording(const TimelineId: string; Track: Integer);
    /// Übernimmt die Aufnahme als Blöcke; liefert deren Anzahl
    function StopRecording: Integer;
    property RecordingId: string read FRecordId;
    /// Regelmäßig aus dem Hauptthread aufrufen
    procedure Update;

    { Kontrollpanel; dieselben Aktionen gelten später für Stream Deck und Web }
    procedure PanelPress(const B: TPanelButton);
    procedure PanelRelease(const B: TPanelButton);
    procedure PanelFader(const B: TPanelButton; Value: Double);
    function PanelState(const B: TPanelButton; const Playing: TArray<TPlaybackInfo>): TPanelState;
    function AddPanelPage(const Name: string): string;
    procedure DeletePanelPage(const Id: string);

    { Ausgaben: Änderungen werden sofort wirksam }
    procedure EndOutputEdit;

    property Engine: TPCDEngine read FEngine;
    property DeviceLibrary: TFixtureLibrary read FLibrary;
    property Messages: TMessageList read FMessages;
    property FileName: string read FFileName;
    property Modified: Boolean read FModified;
    property MixWhite: Boolean read FMixWhite write FMixWhite;
    property OnChange: TChangeEvent read FOnChange write FOnChange;
  end;

/// Uhrzeit, Sekunden nur wenn nötig
function ClockText(At: TDateTime): string;

implementation

uses
  PCD.Lang, System.Math, System.StrUtils, System.DateUtils, System.Character, PCD.Clock;

function HasColor(const List: TArray<TRGB>; const C: TRGB): Boolean;
var
  Old: TRGB;
begin
  for Old in List do
    if Abs(Old.R - C.R) + Abs(Old.G - C.G) + Abs(Old.B - C.B) < 0.15 then
      Exit(True);
  Result := False;
end;

const
  MaxUndoSteps = 100;
  RowSpacing = 1.5;

constructor TController.Create;
begin
  inherited;
  FMessages := TMessageList.Create;
  FSelection := TList<string>.Create;
  FCells := TDictionary<string, TArray<Integer>>.Create;
  FFlashing := TList<string>.Create;
  FUndo := TList<TUndoStep>.Create;
  FRedo := TList<TUndoStep>.Create;
  FLibrary := TFixtureLibrary.Create;
  FEngine := TPCDEngine.Create;
end;

destructor TController.Destroy;
begin
  FOnChange := nil;
  FEngine.Free;
  FLibrary.Free;
  FRedo.Free;
  FUndo.Free;
  FFlashing.Free;
  FCells.Free;
  FSelection.Free;
  FMessages.Free;
  inherited;
end;

procedure TController.Notify(Changes: TChangeKindSet);
begin
  if ckProject in Changes then
    RenewAim;
  if Assigned(FOnChange) then
    FOnChange(Changes);
end;

procedure TController.SetModified(Value: Boolean);
begin
  if FModified <> Value then
  begin
    FModified := Value;
    Notify([ckFile]);
  end;
end;

{ --- Datei --- }

procedure TController.NewProject;
begin
  FRecordId := '';
  FEngine.ReplaceProject(TProject.Create, False, FMessages);
  FUndo.Clear;
  FRedo.Clear;
  FSelection.Clear;
  ClearCells;
  FEditingSceneId := '';
  SetFileName('');
  FModified := False;
  Notify([ckProject, ckSelection, ckFile]);
end;

procedure TController.Open(const AFileName: string);
begin
  FMessages.Clear;
  FRecordId := '';
  FEngine.ProjectFolder := ExtractFilePath(AFileName);
  FEngine.LoadProject(AFileName, FMessages);
  UpgradeDevices;
  FUndo.Clear;
  FRedo.Clear;
  FSelection.Clear;
  ClearCells;
  FEditingSceneId := '';
  SetFileName(AFileName);
  FModified := False;
  Notify([ckProject, ckSelection, ckFile]);
end;

procedure TController.Save(const AFileName: string);
begin
  if FEngine.Project.Title = 'Neues Projekt' then
    FEngine.Project.Title := ChangeFileExt(ExtractFileName(AFileName), '');
  FEngine.Project.SaveToFile(AFileName);
  SetFileName(AFileName);
  FModified := False;
  Notify([ckFile]);
end;

procedure TController.Recover(const AutosaveFile: string);
begin
  Open(AutosaveFile);
  SetFileName('');
  FModified := True;
  Notify([ckFile]);
end;

procedure TController.Import(const OldFile: string);
var
  Old: TLegacyProject;
  P: TProject;
  O: TImportOptions;
  Folder: string;
begin
  FMessages.Clear;
  Folder := ExtractFilePath(OldFile);
  P := nil;
  Old := TLegacyProject.Create;
  try
    Old.LoadFromFile(OldFile);
    P := TProject.Create;
    O := Default(TImportOptions);
    O.Library_ := FLibrary;
    // Musik aus dem Inneren der alten Datei liegt danach in einem Ordner daneben
    O.MediaFolder := Folder + ChangeFileExt(ExtractFileName(OldFile), '') + Tr(' - Musik');
    O.AudioLength :=
      function(FileName: string): Integer
      var
        D: IAudioData;
        Found: string;
      begin
        Result := 0;
        Found := ResolveAudioFile(FileName, Folder);
        if Found = '' then
          Exit;
        D := TAudioData.Create(Found);
        D.Data.WaitDuration;
        if D.Data.State <> asFailed then
          Result := Round(D.Data.DurationMs);
      end;
    ImportLegacy(Old, P, O, FMessages);
  except
    P.Free; // das bisherige Projekt bleibt geöffnet
    Old.Free;
    raise;
  end;
  Old.Free;
  if (P.Title = '') or (P.Title = 'Neues Projekt') then
    P.Title := ChangeFileExt(ExtractFileName(OldFile), '');
  FRecordId := '';
  FEngine.ProjectFolder := Folder;
  FEngine.ReplaceProject(P, False, FMessages);
  FUndo.Clear;
  FRedo.Clear;
  FSelection.Clear;
  ClearCells;
  FEditingSceneId := '';
  SetFileName('');
  FModified := True;
  Notify([ckProject, ckSelection, ckFile]);
end;

{ --- Rückgängig --- }

function TController.Snapshot(const Description, MergeKey: string): TUndoStep;
var
  S: TBytesStream;
begin
  S := TBytesStream.Create;
  try
    // Medien ändern sich beim Bearbeiten nicht und bleiben außen vor
    FEngine.Project.SaveToStream(S, False);
    Result.Data := Copy(S.Bytes, 0, S.Size);
  finally
    S.Free;
  end;
  Result.Description := Description;
  Result.MergeKey := MergeKey;
end;

procedure TController.BeginEdit(const Description, MergeKey: string);
begin
  if (MergeKey <> '') and (FUndo.Count > 0) and (FRedo.Count = 0) and
    (FUndo.Last.MergeKey = MergeKey) then
    Exit;
  FRedo.Clear;
  FUndo.Add(Snapshot(Description, MergeKey));
  if FUndo.Count > MaxUndoSteps then
    FUndo.Delete(0);
end;

procedure TController.EndEdit(PatchChanged: Boolean);
begin
  if PatchChanged then
    FEngine.PatchChanged
  else
    FEngine.ItemsChanged;
  FEngine.BeatChanged;
  CleanSelection;
  SetModified(True);
  Notify([ckProject]);
end;

procedure TController.Restore(const Step: TUndoStep; Undoing: Boolean);
var
  Before, After, Changed: TArray<string>;
  Id: string;
  V: TSceneValue;
  T: TKernelTarget;
  Scene: TScene;
  Editing: Boolean;
  P: TProject;
  S: TBytesStream;
  Pair: TPair<string, TBytes>;
begin
  Before := SceneFixtures;
  Editing := FEngine.Project.FindScene(FEditingSceneId) <> nil;
  P := TProject.Create;
  try
    S := TBytesStream.Create(Step.Data);
    try
      FMessages.Clear;
      P.LoadFromStream(S, FMessages);
    finally
      S.Free;
    end;
    for Pair in FEngine.Project.ExtraFiles do
      P.ExtraFiles.AddOrSetValue(Pair.Key, Pair.Value);
  except
    P.Free;
    raise;
  end;
  FEngine.ReplaceProject(P, True, FMessages);
  FMessages.Clear;
  // Kommen Geräte in die gerade bearbeitete Szene zurück, müssen auch ihre eingestellten
  // Werte zurückkommen. Sonst wären sie beim nächsten Aktualisieren wieder weg.
  After := SceneFixtures;
  Editing := Editing and (FEngine.Project.FindScene(FEditingSceneId) <> nil);
  if Editing and Undoing then
  begin
    Scene := TScene.Create;
    try
      for V in FEngine.Project.FindScene(FEditingSceneId).Values do
        if not MatchStr(V.FixtureId, Before) then
          Scene.Values := Scene.Values + [V];
      for T in FEngine.Patch.SceneTargets(Scene) do
        FEngine.Kernel.SetDirect([TKernelTarget.Create(T.Param, T.Value, 0)]);
    finally
      Scene.Free;
    end;
  end
  else if Editing then
  begin
    for Id in Before do
      if not MatchStr(Id, After) then
        Changed := Changed + [Id];
    ReleaseFixtures(Changed);
  end;
  CleanSelection;
  SetModified(True);
  Notify([ckProject, ckSelection]);
end;

procedure TController.Undo;
var
  Step: TUndoStep;
begin
  if FUndo.Count = 0 then
    Exit;
  Step := FUndo.Last;
  FUndo.Delete(FUndo.Count - 1);
  FRedo.Add(Snapshot(Step.Description, ''));
  Restore(Step, True);
end;

procedure TController.Redo;
var
  Step: TUndoStep;
begin
  if FRedo.Count = 0 then
    Exit;
  Step := FRedo.Last;
  FRedo.Delete(FRedo.Count - 1);
  FUndo.Add(Snapshot(Step.Description, ''));
  Restore(Step, False);
end;

function TController.UndoText: string;
begin
  if FUndo.Count = 0 then
    Result := ''
  else
    Result := FUndo.Last.Description;
end;

function TController.RedoText: string;
begin
  if FRedo.Count = 0 then
    Result := ''
  else
    Result := FRedo.Last.Description;
end;

{ --- Auswahl --- }

procedure TController.CleanSelection;
var
  I, Before: Integer;
begin
  Before := FSelection.Count;
  for I := FSelection.Count - 1 downto 0 do
    if FEngine.Project.FindFixture(FSelection[I]) = nil then
      FSelection.Delete(I);
  if FSelection.Count <> Before then
    Notify([ckSelection]);
end;

procedure TController.Select(const Ids: TArray<string>);
var
  Id: string;
  Same: Boolean;
begin
  ClearCells;
  Same := Length(Ids) = FSelection.Count;
  if Same then
    for Id in Ids do
      Same := Same and FSelection.Contains(Id);
  if Same then
    Exit;
  FSelection.Clear;
  for Id in Ids do
    if not FSelection.Contains(Id) then
      FSelection.Add(Id);
  CleanSelection;
  Notify([ckSelection]);
end;

procedure TController.SelectAll;
var
  Ids: TArray<string>;
  F: TFixture;
begin
  for F in FEngine.Project.Fixtures do
    Ids := Ids + [F.Id];
  Select(Ids);
end;

function TController.IsSelected(const Id: string): Boolean;
begin
  Result := FSelection.Contains(Id);
end;

function TController.SelectedFixtures: TArray<TFixture>;
var
  F: TFixture;
begin
  Result := nil;
  for F in FEngine.Project.Fixtures do
    if FSelection.Contains(F.Id) then
      Result := Result + [F];
end;

procedure TController.ClearCells;
begin
  if FCells.Count = 0 then
    Exit;
  FCells.Clear;
  Inc(FCellStamp);
end;

procedure TController.SelectCells(const FixtureId: string; const Cells: TArray<Integer>);
var
  Sorted: TArray<Integer>;
begin
  if Cells = nil then
    FCells.Remove(FixtureId)
  else
  begin
    Sorted := Copy(Cells);
    TArray.Sort<Integer>(Sorted);
    FCells.AddOrSetValue(FixtureId, Sorted);
  end;
  Inc(FCellStamp);
end;

function TController.CellsOf(F: TFixture): TArray<Integer>;
var
  N: Integer;
begin
  if not FCells.TryGetValue(F.Id, Result) then
    Exit(nil);
  // Der Gerätetyp kann inzwischen weniger Pixel haben
  N := Length(Result);
  while (N > 0) and (Result[N - 1] >= F.FixtureType.CellCount) do
    Dec(N);
  Result := Copy(Result, 0, N);
end;

function TController.HasCells: Boolean;
var
  F: TFixture;
begin
  Result := False;
  if FCells.Count > 0 then
    for F in SelectedFixtures do
      Result := Result or (CellsOf(F) <> nil);
end;

function TController.CellAttribute(F: TFixture; const Attribute: string; Cell: Integer): string;
begin
  Result := Attribute;
  if (Cell >= 0) and (Length(FEngine.FindParams(F.Id, Attribute)) > 1) then
    Result := Attribute + '@' + (Cell + 1).ToString;
end;

{ --- Geräte --- }

function TController.CheckAddress(AType: TFixtureType; Count, Universe, Address: Integer): string;
var
  F: TFixture;
  Last: Integer;
begin
  Last := Address + Count * AType.Footprint - 1;
  if (Address < 0) or (Universe < 0) then
    Exit(Tr('Universum und Adresse beginnen bei 1.'));
  if Last >= UniverseSize then
    Exit(Format(Tr('Die Geräte passen nicht in das Universum (letzte Adresse wäre %d).'), [Last + 1]));
  for F in FEngine.Project.Fixtures do
    if (F.Universe = Universe) and (F.Address <= Last) and (Address <= F.LastAddress) then
      Exit(Format(Tr('Adresse %d bis %d ist schon durch "%s" belegt.'),
        [F.Address + 1, F.LastAddress + 1, F.Name]));
  Result := '';
end;

function TController.NextRowY: Double;
var
  F: TFixture;
begin
  if FEngine.Project.Fixtures.Count = 0 then
    Exit(1.5);
  Result := -MaxDouble;
  for F in FEngine.Project.Fixtures do
    Result := Max(Result, F.Y);
  Result := Result + RowSpacing;
end;

procedure TController.AddFixtures(AType: TFixtureType; const Options: TAddFixtureOptions);
var
  T: TFixtureType;
  F: TFixture;
  G: TFixtureGroup;
  I, U, A: Integer;
  Y, Spacing: Double;
  Name: string;
  Ids: TArray<string>;
begin
  if Options.Count < 1 then
    raise EPCDError.Create(Tr('Die Anzahl muss mindestens 1 sein.'));
  BeginEdit(Format(Tr('%d × %s hinzufügen'), [Options.Count, Options.Name]));
  // Das Projekt bekommt eine eigene Kopie, die Bibliothek bleibt unberührt
  T := FEngine.Project.FindFixtureType(AType.Key);
  if T = nil then
    T := FEngine.Project.AddFixtureType(FLibrary.CreateCopy(AType));
  Y := NextRowY;
  Spacing := Max(1.2, 0.3 * T.CellsX + 0.4);
  if Options.Count > 1 then
    Spacing := Min(Spacing, Max(0.7, (FEngine.Project.StageWidth - 1) / (Options.Count - 1)));
  U := Options.Universe;
  A := Options.Address;
  for I := 1 to Options.Count do
  begin
    Name := Options.Name;
    if Options.Count > 1 then
      Name := Name + ' ' + I.ToString;
    // Ist der Platz belegt, geht es an der nächsten freien Stelle weiter
    FEngine.Project.FindFreeAddress(T.Footprint, U, A, U, A);
    F := FEngine.Project.AddFixture(T, Name, U, A);
    F.X := FEngine.Project.StageWidth / 2 + (I - 1 - (Options.Count - 1) / 2) * Spacing;
    F.Y := Y;
    Ids := Ids + [F.Id];
    A := A + T.Footprint;
    if A >= UniverseSize then
    begin
      A := 0;
      Inc(U);
    end;
  end;
  if Options.CreateGroup and (Options.Count > 1) then
  begin
    G := TFixtureGroup.Create;
    G.Name := Options.Name;
    G.FixtureIds := Ids;
    FEngine.Project.Groups.Add(G);
  end;
  EndEdit;
  Select(Ids);
end;

procedure TController.DeleteSelected;
var
  I: Integer;
  F: TFixture;
  List: TArray<TFixture>;
begin
  List := SelectedFixtures;
  if List = nil then
    Exit;
  if Length(List) = 1 then
    BeginEdit(Format(Tr('"%s" löschen'), [List[0].Name]))
  else
    BeginEdit(Format(Tr('%d Geräte löschen'), [Length(List)]));
  for F in List do
    FEngine.Project.RemoveFixture(F.Id);
  for I := FEngine.Project.Groups.Count - 1 downto 0 do
    if FEngine.Project.Groups[I].FixtureIds = nil then
      FEngine.Project.Groups.Delete(I);
  EndEdit;
end;

procedure TController.CreateGroup(const Name: string);
var
  G: TFixtureGroup;
begin
  if FSelection.Count = 0 then
    raise EPCDError.Create(Tr('Wähle zuerst die Geräte für die Gruppe aus.'));
  BeginEdit(Format(Tr('Gruppe "%s" anlegen'), [Name]));
  G := TFixtureGroup.Create;
  G.Name := Name;
  G.FixtureIds := FSelection.ToArray;
  FEngine.Project.Groups.Add(G);
  EndEdit(False);
end;

procedure TController.DeleteGroup(const Id: string);
var
  G: TFixtureGroup;
begin
  G := FEngine.Project.FindGroup(Id);
  if G = nil then
    Exit;
  BeginEdit(Format(Tr('Gruppe "%s" löschen'), [G.Name]));
  FEngine.Project.DropBindings(
    function(B: TRemoteBinding): Boolean
    begin
      Result := B.GroupId = Id;
    end);
  FEngine.Project.Groups.Remove(G);
  EndEdit(False);
end;

{ --- Gerätetypen --- }

procedure TController.LoadLibrary(const Folders: TArray<string>);
begin
  FFolders := Folders;
  FLibrary.Load(Folders, FMessages);
end;

function TController.IsOwnDevice(AType: TFixtureType): Boolean;
begin
  Result := (AType <> nil) and (FFolders <> nil) and SameText(ExtractFileExt(AType.FileName), DeviceFileExt) and
    SameText(ExcludeTrailingPathDelimiter(ExtractFilePath(AType.FileName)),
    ExcludeTrailingPathDelimiter(FFolders[High(FFolders)]));
end;

function TController.NewDeviceKey(const Vendor, Name: string): string;
var
  Base: string;
  Ch: Char;
  N: Integer;
begin
  Base := '';
  for Ch in (Vendor + '_' + Name) do
    if Ch.IsLetterOrDigit or CharInSet(Ch, ['_', '-']) then
      Base := Base + Ch;
  Base := Base.Trim(['_', '-']).Substring(0, 80);
  if Base = '' then
    Base := 'Geraet';
  Result := Base;
  N := 1;
  while (FLibrary.Find(Result) <> nil) or (FEngine.Project.FindFixtureType(Result) <> nil) do
  begin
    Inc(N);
    Result := Base + '_' + N.ToString;
  end;
end;

procedure TController.SaveDevice(AType: TFixtureType);
var
  T, Old: TFixtureType;
begin
  if FFolders = nil then
    raise EPCDError.Create(Tr('Es ist kein Ordner für eigene Geräte festgelegt.'));
  ForceDirectories(FFolders[High(FFolders)]);
  T := AType.Clone;
  try
    T.SaveToFile(IncludeTrailingPathDelimiter(FFolders[High(FFolders)]) + T.Key + DeviceFileExt);
  except
    T.Free;
    raise;
  end;
  Old := FLibrary.Find(T.Key);
  if Old <> nil then
    FLibrary.Types.Remove(Old);
  FLibrary.Types.Add(T);
  FLibrary.Sort;
end;

procedure TController.DeleteDevice(const Key: string);
var
  T: TFixtureType;
begin
  T := FLibrary.Find(Key);
  if not IsOwnDevice(T) then
    raise EPCDError.Create(Tr('Mitgelieferte Geräte lassen sich nicht löschen.'));
  if not System.SysUtils.DeleteFile(T.FileName) then
    raise EPCDError.Create(Tr('Die Gerätedatei lässt sich nicht löschen: ') + SysErrorMessage(GetLastError));
  FLibrary.Load(FFolders, FMessages);
end;

function TController.DeviceUseCount(const Key: string): Integer;
var
  F: TFixture;
begin
  Result := 0;
  for F in FEngine.Project.Fixtures do
    if SameText(F.FixtureType.Key, Key) then
      Inc(Result);
end;

procedure TController.UpgradeDevices;
var
  Old, Lib, T: TFixtureType;
  C: TFixtureChannel;
  I: Integer;
  Same, Any: Boolean;
begin
  Any := False;
  for Old in FEngine.Project.FixtureTypes.ToArray do
  begin
    Lib := FLibrary.Find(Old.Key);
    if not Old.WithoutRanges or (Lib = nil) then
      Continue;
    Same := (Lib.ChannelCount = Old.ChannelCount) and (Lib.Channels.Count = Old.Channels.Count) and
      (Lib.CellCount = Old.CellCount);
    if Same then
      for I := 0 to Lib.Channels.Count - 1 do
        Same := Same and SameText(Lib.Channels[I].Key, Old.Channels[I].Key) and
          (Lib.Channels[I].Offset = Old.Channels[I].Offset);
    if not Same then
      Continue;
    T := Lib.Clone;
    for C in T.Channels do
      C.OldKey := C.Key;
    FEngine.ReplaceFixtureType(Old.Key, T);
    Any := True;
  end;
  if Any then
    FEngine.PatchChanged;
end;

procedure TController.ReplaceDevice(const OldKey: string; AType: TFixtureType);
var
  T: TFixtureType;
  Source, Target: TFixtureChannel;
  I: Integer;
begin
  T := AType.Clone;
  try
    for I := 0 to T.Channels.Count - 1 do
    begin
      Source := AType.Channels[I];
      Target := T.Channels[I];
      Target.OldKey := Source.OldKey;
    end;
    BeginEdit(Format(Tr('Gerätetyp "%s" ändern'), [T.Name]));
    try
      FEngine.ReplaceFixtureType(OldKey, T);
    except
      FUndo.Delete(FUndo.Count - 1);
      raise;
    end;
  except
    T.Free;
    raise;
  end;
  EndEdit;
  Notify([ckSelection]); // das Bedienfeld neu aufbauen
end;

{ --- Direkte Bedienung --- }

procedure TController.SetAttribute(const Attribute: string; Value: Double);
var
  F: TFixture;
  Cell: Integer;
begin
  for F in SelectedFixtures do
    if CellsOf(F) = nil then
      SetOne(F, Attribute, Value, -1)
    else
      for Cell in CellsOf(F) do
        SetOne(F, Attribute, Value, Cell);
end;

procedure TController.SetColor(const Color: TRGB);
var
  F: TFixture;
  Cell: Integer;
begin
  for F in SelectedFixtures do
    if CellsOf(F) = nil then
      SetColorOne(F, Color, FMixWhite, -1)
    else
      for Cell in CellsOf(F) do
        SetColorOne(F, Color, FMixWhite, Cell);
end;

procedure TController.ReleaseAttribute(const Attribute: string);
var
  F: TFixture;
  Cell: Integer;
  Params: TArray<Integer>;
begin
  for F in SelectedFixtures do
    if CellsOf(F) = nil then
      Params := Params + FEngine.FindParams(F.Id, Attribute)
    else
      for Cell in CellsOf(F) do
        Params := Params + FEngine.FindParams(F.Id, CellAttribute(F, Attribute, Cell));
  FEngine.Kernel.ReleaseDirect(Params, 200);
end;

function TController.FixturesOf(const Ids: TArray<string>): TArray<TFixture>;
var
  Id: string;
  F: TFixture;
begin
  Result := nil;
  for Id in Ids do
  begin
    F := FEngine.Project.FindFixture(Id);
    if F <> nil then
      Result := Result + [F];
  end;
end;

class function TController.DeviceControls(T: TFixtureType): TArray<TDeviceControl>;
var
  Res: TArray<TDeviceControl>;

  procedure Add(const Attribute, Title: string; Kind: TChannelKind; Style: TFunctionStyle;
    const Tiles: TArray<TFixtureRange>);
  var
    D: TDeviceControl;
  begin
    for D in Res do
      if D.Attribute = Attribute then
        Exit;
    D.Attribute := Attribute;
    D.Title := Title;
    D.Kind := Kind;
    D.Style := Style;
    D.Tiles := Tiles;
    Res := Res + [D];
  end;

var
  K: TChannelKind;
  C: TFixtureChannel;
  F: TFixtureFunction;
  Tiles: TArray<TFixtureRange>;
begin
  Res := nil;
  if T.Has(ckDimmer) or T.NeedsVirtualDimmer then
    Add('dimmer', Tr('Dimmer'), ckDimmer, fsPlain, nil);
  for K in [ckRed, ckGreen, ckBlue, ckWhite, ckAmber, ckUV, ckCyan, ckMagenta, ckYellow, ckPan, ckTilt] do
    for C in T.Channels do
      if C.Kind = K then
        Add(C.Key, Tr(ChannelKindNames[K]), K, fsPlain, nil);
  for K in [ckShutter, ckColorWheel1, ckColorWheel2, ckGobo1, ckGobo1Rot, ckGobo2, ckGobo2Rot, ckDimmer, ckRed,
    ckGreen, ckBlue, ckWhite, ckAmber, ckUV, ckCyan, ckMagenta, ckYellow, ckPrism, ckPrismRot, ckZoom, ckFocus,
    ckIris, ckFrost, ckSpeed, ckFog, ckGeneric] do
    for C in T.Channels do
      if C.Kind = K then
        for F in T.ChannelFunctions(C) do
        begin
          Tiles := nil;
          if F.Style = fsTiles then
            Tiles := F.Tiles;
          Add(F.Id, F.Title, K, F.Style, Tiles);
        end;
  Result := Res;
end;

procedure TController.SetAttributeOf(const Fixtures: TArray<TFixture>; const Attribute: string; Value: Double);
var
  F: TFixture;
begin
  for F in Fixtures do
    SetOne(F, Attribute, Value, -1);
end;

procedure TController.SetOne(F: TFixture; const Attribute: string; Value: Double; Cell: Integer);
begin
  FEngine.SetAttribute(F.Id, CellAttribute(F, Attribute, Cell), Value);
  if (Attribute = 'dimmer') and (Value > 0) then
    OpenShutter(F, Cell);
end;

procedure TController.SetColorOf(const Fixtures: TArray<TFixture>; const Color: TRGB; White: Boolean);
var
  F: TFixture;
begin
  for F in Fixtures do
    SetColorOne(F, Color, White, -1);
end;

procedure TController.SetColorOne(F: TFixture; const Color: TRGB; White: Boolean; Cell: Integer);
var
  A: TAttributeValue;
  Dimmer: string;
begin
  if not CanSetColor(F.FixtureType) then
    Exit;
  for A in ColorToAttributes(F.FixtureType, Color, White) do
    FEngine.SetAttribute(F.Id, CellAttribute(F, A.Attribute, Cell), A.Value);
  // Bei geschlossenem Dimmer bliebe die gewählte Farbe unsichtbar
  if (Color.R + Color.G + Color.B > 0) then
  begin
    Dimmer := CellAttribute(F, 'dimmer', Cell);
    if FEngine.GetAttribute(F.Id, Dimmer) = 0 then
      FEngine.SetAttribute(F.Id, Dimmer, 1);
    OpenShutter(F, Cell);
  end;
end;

procedure TController.ClearDirect;
begin
  FEngine.Kernel.ClearDirect(300);
  FEditingSceneId := '';
  Notify([ckProject]);
end;

function TController.DirectCount: Integer;
begin
  Result := Length(FEngine.Kernel.GetDirect);
end;

function TController.ManualStates: TArray<TManualState>;
var
  Index: TDictionary<string, Integer>;
  States: TArray<TManualState>;
  I, K: Integer;
begin
  SetLength(Result, FEngine.Project.Fixtures.Count);
  for I := 0 to High(Result) do
    Result[I] := msNone;
  States := FEngine.Kernel.GetManual(FEditingSceneId);
  Index := TDictionary<string, Integer>.Create;
  try
    for I := 0 to High(Result) do
      Index.AddOrSetValue(FEngine.Project.Fixtures[I].Id, I);
    for I := 0 to Min(High(States), High(FEngine.Patch.Owners)) do
      if (States[I] <> msNone) and Index.TryGetValue(FEngine.Patch.Owners[I].FixtureId, K) and (States[I] > Result[K]) then
        Result[K] := States[I];
  finally
    Index.Free;
  end;
end;

function TController.BlockedFixtures: TArray<string>;
var
  States: TArray<TManualState>;
  I: Integer;
begin
  Result := nil;
  States := ManualStates;
  for I := 0 to High(States) do
    if States[I] = msBlocking then
      Result := Result + [FEngine.Project.Fixtures[I].Id];
end;

function TController.MoodFixtures: TArray<string>;
var
  F: TFixture;
  Source: TArray<TFixture>;
begin
  Result := nil;
  Source := SelectedFixtures;
  if Source = nil then
    Source := FEngine.Project.Fixtures.ToArray;
  for F in Source do
    if F.FixtureType.Has(ckDimmer) or F.FixtureType.NeedsVirtualDimmer or F.FixtureType.Has(ckRed) or
      F.FixtureType.Has(ckCyan) then
      Result := Result + [F.Id];
end;

function TController.CreateMood(Shape: TEffectShape): string;
var
  E: TEffect;
  I: TShowItem;
  Player: TKernelPlayer;
  Taken: Boolean;
begin
  E := TEffect.Create;
  try
    E.SetMood(Shape);
    E.FixtureIds := MoodFixtures;
    E.Name := Tr(EffectShapeNames[Shape]);
    Taken := False;
    for I in FEngine.Project.AllItems do
      Taken := Taken or SameText(I.Name, E.Name);
    if Taken then
      E.Name := FreeName(E.Name);
    Player := CreateEffectPlayer(FEngine.Project, FEngine.Patch, E); // meldet fehlende Geräte
  except
    E.Free;
    raise;
  end;
  try
    // Vorher von Hand Eingestelltes würde den neuen Effekt sofort verdecken. Pan, Tilt und
    // alles andere, was der Effekt nicht braucht, bleibt stehen.
    FEngine.Kernel.ReleaseDirect(Player.Footprint, 200);
  finally
    Player.Free;
  end;
  Result := E.Id;
  AddItem(E);
  FEngine.StartItem(Result);
end;

{ --- Szenen --- }

/// Nur die Werte der ausgewählten bzw. nur die der übrigen Geräte
function TController.OfSelected(const Values: TArray<TSceneValue>; Selected: Boolean): TArray<TSceneValue>;
var
  V: TSceneValue;
begin
  Result := nil;
  for V in Values do
    if IsSelected(V.FixtureId) = Selected then
      Result := Result + [V];
end;

function TController.CreateScene(const Name: string; FadeMs: Integer; WholeLook, OnlySelected: Boolean): TScene;
var
  Values: TArray<TSceneValue>;
begin
  if WholeLook then
    Values := FEngine.Patch.ToSceneValues(CurrentLook)
  else
    Values := FEngine.Patch.ToSceneValues(FEngine.Kernel.GetDirect);
  if OnlySelected then
  begin
    Values := OfSelected(Values, True);
    if Values = nil then
      raise EPCDError.Create(Tr('An den ausgewählten Geräten ist nichts eingestellt, was sich speichern ließe.'));
  end;
  if Values = nil then
    raise EPCDError.Create(Tr('Stelle zuerst mindestens eine Eigenschaft ein. ' +
      'Die Szene speichert alle geänderten Werte.'));
  BeginEdit(Format(Tr('Szene "%s" anlegen'), [Name]));
  Result := TScene.Create;
  Result.Name := Name;
  Result.FadeMs := FadeMs;
  Result.Values := Values;
  FEngine.Project.Scenes.Add(Result);
  FEditingSceneId := Result.Id;
  EndEdit(False);
end;

procedure TController.UpdateScene(const Id: string; OnlySelected: Boolean);
var
  S: TScene;
  Values: TArray<TSceneValue>;
  I, K: Integer;
begin
  S := FEngine.Project.FindScene(Id);
  if S = nil then
    Exit;
  Values := FEngine.Patch.ToSceneValues(FEngine.Kernel.GetDirect);
  if OnlySelected then
    Values := OfSelected(Values, True);
  if Values = nil then
    raise EPCDError.Create(Tr('Es gibt keine geänderten Werte, die übernommen werden könnten.'));
  // Eigene Zeiten je Wert bleiben erhalten
  for I := 0 to High(Values) do
    for K := 0 to High(S.Values) do
      if (S.Values[K].FixtureId = Values[I].FixtureId) and
        SameText(S.Values[K].Attribute, Values[I].Attribute) then
      begin
        Values[I].FadeMs := S.Values[K].FadeMs;
        Values[I].DelayMs := S.Values[K].DelayMs;
        Break;
      end;
  if OnlySelected then
    Values := OfSelected(S.Values, False) + Values;
  BeginEdit(Format(Tr('Szene "%s" ändern'), [S.Name]));
  S.Values := Values;
  EndEdit(False);
  if FEngine.Kernel.IsPlaying(Id) then
    FEngine.StartScene(Id);
end;

procedure TController.EditScene(const Id: string);
var
  S: TScene;
begin
  S := FEngine.Project.FindScene(Id);
  if S = nil then
    Exit;
  FEditingSceneId := Id;
  ShowValues(S.Values);
  Notify([ckProject]);
end;

/// Geräte der Szene, die gerade bearbeitet wird
function TController.SceneFixtures: TArray<string>;
var
  S: TScene;
  V: TSceneValue;
begin
  Result := nil;
  S := FEngine.Project.FindScene(FEditingSceneId);
  if S <> nil then
    for V in S.Values do
      if not MatchStr(V.FixtureId, Result) then
        Result := Result + [V.FixtureId];
end;

procedure TController.ReleaseFixtures(const Ids: TArray<string>);
var
  T: TKernelTarget;
  Params: TArray<Integer>;
begin
  for T in FEngine.Kernel.GetDirect do
    if InRange(T.Param, 0, High(FEngine.Patch.Owners)) and MatchStr(FEngine.Patch.Owners[T.Param].FixtureId, Ids) then
      Params := Params + [T.Param];
  FEngine.Kernel.ReleaseDirect(Params, 200);
end;

function TController.CanRemoveFromScene: Boolean;
var
  Id: string;
  T: TKernelTarget;
begin
  for Id in SceneFixtures do
    if IsSelected(Id) then
      Exit(True);
  for T in FEngine.Kernel.GetDirect do
    if InRange(T.Param, 0, High(FEngine.Patch.Owners)) and IsSelected(FEngine.Patch.Owners[T.Param].FixtureId) then
      Exit(True);
  Result := False;
end;

procedure TController.RemoveSelectedFromScene;
var
  S: TScene;
  Keep: TArray<TSceneValue>;
begin
  ReleaseFixtures(FSelection.ToArray);
  S := FEngine.Project.FindScene(FEditingSceneId);
  if S = nil then
    Exit;
  Keep := OfSelected(S.Values, False);
  if Length(Keep) = Length(S.Values) then
    Exit;
  BeginEdit(Format(Tr('Geräte aus Szene "%s" entfernen'), [S.Name]));
  S.Values := Keep;
  EndEdit(False);
  if FEngine.Kernel.IsPlaying(S.Id) then
    FEngine.StartScene(S.Id);
end;

procedure TController.DeleteScene(const Id: string);
begin
  DeleteItem(Id);
end;

procedure TController.ToggleScene(const Id: string);
begin
  FEngine.ToggleItem(Id);
end;

procedure TController.OpenShutter(F: TFixture; Cell: Integer);
var
  C: TFixtureChannel;
  I: Integer;
  Key: string;
begin
  // Viele Geräte haben in Grundstellung einen geschlossenen Shutter
  C := F.FixtureType.FindKind(ckShutter);
  if (C = nil) or (C.Find(rfOpen) < 0) then
    Exit;
  Key := CellAttribute(F, C.Key, Cell);
  I := C.RangeAt(FEngine.GetAttribute(F.Id, Key));
  if (I >= 0) and (C.Ranges[I].Func = rfClosed) then
    FEngine.SetAttribute(F.Id, Key, C.SelectValue(C.Find(rfOpen)));
end;

procedure TController.MoveSelected(DX, DY: Double);
var
  F: TFixture;
begin
  if (FSelection.Count = 0) or ((DX = 0) and (DY = 0)) then
    Exit;
  BeginEdit(Tr('Geräte verschieben'));
  for F in SelectedFixtures do
  begin
    F.X := F.X + DX;
    F.Y := F.Y + DY;
  end;
  EndEdit(False);
end;

procedure TController.SetStageSize(Width, Depth, Height: Double);
var
  F: TFixture;
  I: TShowItem;
  K: Integer;
  DX, DY: Double;
begin
  BeginEdit(Tr('Bühnengröße ändern'));
  DX := (Width - FEngine.Project.StageWidth) / 2;
  DY := (Depth - FEngine.Project.StageDepth) / 2;
  FEngine.Project.StageWidth := Width;
  FEngine.Project.StageDepth := Depth;
  if Height > 0 then
    FEngine.Project.StageHeight := Height;
  for F in FEngine.Project.Fixtures do
  begin
    F.X := F.X + DX;
    F.Y := F.Y + DY;
  end;
  // Lichtpunkte liegen im selben Maß
  for I in FEngine.Project.Flows do
    if I is TNodeSet then
      for K := 0 to High(TNodeSet(I).Nodes) do
      begin
        TNodeSet(I).Nodes[K].X := TNodeSet(I).Nodes[K].X + DX;
        TNodeSet(I).Nodes[K].Y := TNodeSet(I).Nodes[K].Y + DY;
      end;
  EndEdit(False);
end;

function TController.AddressConflict(F: TFixture): string;
var
  Other: TFixture;
begin
  if F.LastAddress >= UniverseSize then
    Exit(Tr('Das Gerät ragt über Kanal 512 hinaus.'));
  for Other in FEngine.Project.Fixtures do
    if (Other <> F) and (Other.Universe = F.Universe) and (Other.Address <= F.LastAddress) and
      (F.Address <= Other.LastAddress) then
      Exit(Format(Tr('Teilt sich Adressen mit "%s".'), [Other.Name]));
  Result := '';
end;

procedure TController.ReleaseAttributeOf(const Fixtures: TArray<TFixture>; const Attribute: string);
var
  F: TFixture;
  Params: TArray<Integer>;
begin
  for F in Fixtures do
    Params := Params + FEngine.FindParams(F.Id, Attribute);
  FEngine.Kernel.ReleaseDirect(Params, 200);
end;

function TController.IsDirect(const FixtureId, Attribute: string): Boolean;
var
  T: TKernelTarget;
  P: TArray<Integer>;
begin
  P := FEngine.FindParams(FixtureId, Attribute);
  if P <> nil then
    for T in FEngine.Kernel.GetDirect do
      if T.Param = P[0] then
        Exit(True);
  Result := False;
end;

function TController.CurrentLook: TArray<TKernelTarget>;
var
  Values: TArray<Single>;
  Params: TArray<TParamInfo>;
  Active: TDictionary<string, Boolean>;
  T: TKernelTarget;
  I: Integer;
begin
  Result := nil;
  Values := FEngine.Kernel.GetSteadyValues; // ohne laufende Kreisbewegungen
  Params := FEngine.Patch.Params;
  Active := TDictionary<string, Boolean>.Create;
  try
    for I := 0 to High(Params) do
      if Abs(Values[I] - Params[I].Default) > 0.0005 then
        Active.AddOrSetValue(FEngine.Patch.Owners[I].FixtureId, True);
    for T in FEngine.Kernel.GetDirect do
      Active.AddOrSetValue(FEngine.Patch.Owners[T.Param].FixtureId, True);
    for I := 0 to High(Params) do
      if Active.ContainsKey(FEngine.Patch.Owners[I].FixtureId) then
        Result := Result + [TKernelTarget.Create(I, Values[I])];
  finally
    Active.Free;
  end;
end;

{ --- Abläufe --- }

function TController.FreeName(const Base: string): string;
var
  N: Integer;
  Taken: Boolean;
  I: TShowItem;
begin
  N := 0;
  repeat
    Inc(N);
    Result := Base + ' ' + N.ToString;
    Taken := False;
    for I in FEngine.Project.AllItems do
      Taken := Taken or SameText(I.Name, Result);
  until not Taken;
end;

procedure TController.AddItem(Item: TShowItem);
begin
  BeginEdit(Format(Tr('%s "%s" anlegen'), [Tr(ItemKindNames[Item.Kind]), Item.Name]));
  FEngine.Project.AddItem(Item);
  EndEdit(False);
end;

function TController.CreateSchedule(const ItemId: string): string;
var
  S: TSchedule;
  Item: TShowItem;
begin
  Item := FEngine.Project.FindItem(ItemId);
  if Item = nil then
    Exit('');
  S := TSchedule.Create;
  S.Name := Item.Name;
  S.ItemId := ItemId;
  S.Enabled := True;
  Result := S.Id;
  AddItem(S);
end;

function ClockText(At: TDateTime): string;
begin
  Result := FormatDateTime(IfThen(SecondOf(At) = 0, 'hh":"nn', 'hh":"nn":"ss'), At);
end;

const
  Short: array [0 .. 6] of string = ('Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So');

function DayText(At: TDateTime): string;
begin
  Result := Tr(Short[DayOfTheWeek(At) - 1]) + ' ' + DateToStr(At) + ' ';
end;

function TController.DayTimeText(At: TDateTime): string;
begin
  Result := DayText(At) + ClockText(At);
end;

function TController.ScheduleText(S: TSchedule): string;
var
  I: Integer;
begin
  case S.Mode of
    smDaily: Result := Tr('täglich') + ' ';
    smWeekly:
      begin
        Result := '';
        for I := 0 to 6 do
          if S.Days and (1 shl I) <> 0 then
            Result := Result + IfThen(Result <> '', ', ') + Tr(Short[I]);
        Result := Result + ' ';
      end;
  else
    Result := '';
    if S.StartOn then
      Result := DayText(S.StartAt)
    else if S.StopOn then
      Result := DayText(S.StopAt);
  end;
  if S.StartOn then
    Result := Result + ClockText(S.StartAt);
  if S.StopOn then
  begin
    Result := Result + IfThen(S.StartOn, ' – ', Tr('bis') + ' ');
    if (S.Mode = smOnce) and S.StartOn and not SameDate(S.StartAt, S.StopAt) then
      Result := Result + DayText(S.StopAt);
    Result := Result + ClockText(S.StopAt);
  end;
  if not S.StartOn and not S.StopOn then
    Result := Tr('keine Zeit eingestellt');
end;

procedure TController.SetBeat(const B: TBeatSettings; const Key: string);
begin
  BeginEdit(Tr('Takt einstellen'), IfThen(Key <> '', 'beat' + Key));
  FEngine.Project.Beat := B;
  FEngine.Project.Beat.Limit;
  EndEdit(False);
end;

function TController.CreateItem(Kind: TItemKind): TShowItem;
const
  BaseNames: array [TItemKind] of string = ('Szene', 'Sequenz', 'Effekt', 'Lichtpunkte', 'Cueliste', 'Zeitleiste', 'Audioszene', 'Zeitsteuerung');
var
  F: TFixture;
  E: TEffect;
  Node: TLightNode;
  Heads, Colored: TArray<string>;
  Source: TArray<TFixture>;
begin
  Result := ItemClass(Kind).Create;
  Result.Name := FreeName(Tr(BaseNames[Kind]));
  if Kind = ikEffect then
  begin
    // Ohne Auswahl alle Geräte nehmen, die passen
    Source := SelectedFixtures;
    if Source = nil then
      Source := FEngine.Project.Fixtures.ToArray;
    for F in Source do
    begin
      if F.FixtureType.Has(ckPan) or F.FixtureType.Has(ckTilt) then
        Heads := Heads + [F.Id];
      if F.FixtureType.Has(ckRed) or F.FixtureType.Has(ckCyan) then
        Colored := Colored + [F.Id];
    end;
    E := TEffect(Result);
    if Heads <> nil then
    begin
      E.FixtureIds := Heads;
      E.Name := FreeName(Tr('Bewegung'));
    end
    else
    begin
      E.Target := etColor;
      E.Shape := esRainbow;
      E.FixtureIds := Colored;
      if Colored = nil then
      begin
        E.Target := etDimmer;
        E.Shape := esWave;
        for F in Source do
          E.FixtureIds := E.FixtureIds + [F.Id];
      end;
    end;
  end;
  if Kind = ikNodes then
  begin
    Node := Default(TLightNode);
    Node.Level := 1;
    Node.Radius := 5;
    Node.Y := 4;
    Node.Name := Tr('Punkt 1');
    Node.X := 2.5;
    Node.Color := $FF4000;
    TNodeSet(Result).Nodes := [Node];
    Node.Name := Tr('Punkt 2');
    Node.X := 9.5;
    Node.Color := $0040FF;
    TNodeSet(Result).Nodes := TNodeSet(Result).Nodes + [Node];
  end;
  if Kind = ikTimeline then
  begin
    TTimeline(Result).Tracks := [TTrack.Create(Tr('Licht 1'), False), TTrack.Create(Tr('Licht 2'), False),
      TTrack.Create(Tr('Musik'), True)];
    Result.ReleaseMs := 1000;
  end;
  AddItem(Result);
end;

function TController.DuplicateItem(const Id: string): string;
var
  Source, Copy: TShowItem;
  O: TJSONObject;
begin
  Source := FEngine.Project.FindItem(Id);
  if Source = nil then
    Exit('');
  Copy := ItemClass(Source.Kind).Create;
  Result := Copy.Id;
  O := TJSONObject.Create;
  try
    Source.Save(O);
    Copy.Load(O);
  finally
    O.Free;
  end;
  Copy.Id := Result;
  if Copy is TSchedule then
    TSchedule(Copy).Enabled := False; // sonst schalten beide dasselbe
  Copy.Name := Source.Name + Tr(' (Kopie)');
  AddItem(Copy);
end;

procedure TController.DeleteItem(const Id: string);
var
  Item: TShowItem;
begin
  Item := FEngine.Project.FindItem(Id);
  if Item = nil then
    Exit;
  FEngine.StopItem(Id);
  if FEditingSceneId = Id then
    FEditingSceneId := '';
  BeginEdit(Format(Tr('%s "%s" löschen'), [Tr(ItemKindNames[Item.Kind]), Item.Name]));
  FEngine.Project.RemoveItem(Id);
  EndEdit(False);
end;

function TController.CreateChaser(const Name: string; const Options: TChaserOptions): string;
var
  S: TSequence;
begin
  S := TSequence.Create;
  try
    S.Steps := BuildChaser(FEngine.Project, Options);
    S.Name := Name;
    S.ReleaseMs := 300;
  except
    S.Free;
    raise;
  end;
  Result := S.Id;
  AddItem(S);
end;

function TController.DirectValues: TArray<TSceneValue>;
begin
  Result := FEngine.Patch.ToSceneValues(FEngine.Kernel.GetDirect);
end;

procedure TController.AddSteps(const SequenceId: string; const SceneIds: TArray<string>);
var
  S: TSequence;
  Step: TSequenceStep;
  Id: string;
begin
  S := FEngine.Project.FindItem(SequenceId) as TSequence;
  if (S = nil) or (SceneIds = nil) then
    Exit;
  BeginEdit(Format(Tr('%s: Schritte hinzufügen'), [S.Name]));
  Step := TSequenceStep.Create(500, 1000);
  if S.Steps <> nil then
  begin
    Step.FadeMs := S.Steps[High(S.Steps)].FadeMs;
    Step.HoldMs := S.Steps[High(S.Steps)].HoldMs;
    Step.Beats := S.Steps[High(S.Steps)].Beats;
  end;
  for Id in SceneIds do
  begin
    Step.SceneIds := [Id];
    S.Steps := S.Steps + [Step];
  end;
  EndEdit(False);
end;

function TController.RecordStep(const SequenceId: string; Index: Integer): Integer;
var
  S: TSequence;
  Step: TSequenceStep;
  Values: TArray<TSceneValue>;
begin
  S := FEngine.Project.FindItem(SequenceId) as TSequence;
  Values := DirectValues;
  if Values = nil then
    raise EPCDError.Create(Tr('Stelle zuerst unter "Programmieren" ein Bild ein. Der Schritt speichert alle ' +
      'direkt eingestellten Werte.'));
  if (Index < 0) or (Index > High(S.Steps)) then
  begin
    AddSteps(SequenceId, ['']);
    Index := High(S.Steps);
    Step := S.Steps[Index];
    Step.Name := Tr('Schritt ') + (Index + 1).ToString;
  end
  else
  begin
    BeginEdit(Format(Tr('%s: Schritt ersetzen'), [S.Name]));
    Step := S.Steps[Index];
  end;
  Step.SceneIds := nil;
  Step.Values := Values;
  S.Steps[Index] := Step;
  EndEdit(False);
  Result := Index;
end;

function TController.StepValues(const Step: TSequenceStep): TArray<TSceneValue>;
var
  All: TScene;
  S: TScene;
  Id: string;
  V: TSceneValue;
begin
  All := TScene.Create;
  try
    for Id in Step.SceneIds do
    begin
      S := FEngine.Project.FindScene(Id);
      if S <> nil then
        for V in S.Values do
          All.SetValue(V.FixtureId, V.Attribute, V.Value);
    end;
    for V in Step.Values do
      All.SetValue(V.FixtureId, V.Attribute, V.Value);
    Result := All.Values;
  finally
    All.Free;
  end;
end;

procedure TController.ShowValues(const Values: TArray<TSceneValue>);
var
  T: TArray<TKernelTarget>;
  I: Integer;
  Ids: TArray<string>;
  V: TSceneValue;
  S: TScene;
begin
  FEngine.Kernel.ClearDirect(0);
  S := TScene.Create;
  try
    S.Values := Values;
    T := FEngine.Patch.SceneTargets(S);
  finally
    S.Free;
  end;
  for I := 0 to High(T) do
  begin
    T[I].FadeMs := 0;
    T[I].DelayMs := 0;
  end;
  if T <> nil then
    FEngine.Kernel.SetDirect(T);
  for V in Values do
    Ids := Ids + [V.FixtureId];
  Select(Ids);
end;

procedure TController.LoadStep(const SequenceId: string; Index: Integer);
var
  S: TSequence;
begin
  S := FEngine.Project.FindItem(SequenceId) as TSequence;
  if (S = nil) or (Index < 0) or (Index > High(S.Steps)) then
    Exit;
  FEditingSceneId := '';
  ShowValues(StepValues(S.Steps[Index]));
  Notify([ckProject]);
end;

function TController.RecordCue(const ListId: string; Index: Integer): Integer;
var
  L: TCueList;
  Info: TPlaybackInfo;
  Ids: TArray<string>;
  Values: TArray<TSceneValue>;
  Cue: TCue;
  S: TScene;
  IsNew: Boolean;
begin
  L := FEngine.Project.FindItem(ListId) as TCueList;
  for Info in FEngine.Kernel.GetPlaybacks do
    if not Info.Releasing and (FEngine.Project.FindItem(Info.Id) <> nil) then
      Ids := Ids + [Info.Id];
  Values := DirectValues;
  if (Ids = nil) and (Values = nil) then
    raise EPCDError.Create(Tr('Auf der Bühne läuft gerade nichts. Starte zuerst Szenen oder Sequenzen oder ' +
      'stelle etwas direkt ein. Der Cue merkt sich, was gerade läuft.'));
  IsNew := (Index < 0) or (Index > High(L.Cues));
  if IsNew then
    Index := Length(L.Cues);
  BeginEdit(Format(Tr('%s: Cue aufnehmen'), [L.Name]));
  S := nil;
  if Values <> nil then
  begin
    // Direkt eingestellte Werte werden zu einer eigenen Szene
    S := TScene.Create;
    S.Name := FreeName(L.Name + Tr(', Bild'));
    S.Category := L.Name;
    S.Values := Values;
    FEngine.Project.AddItem(S);
    Ids := Ids + [S.Id];
  end;
  if IsNew then
  begin
    Cue := TCue.Create(Tr('Cue ') + (Index + 1).ToString);
    L.Cues := L.Cues + [Cue];
  end;
  L.Cues[Index].ItemIds := Ids;
  EndEdit(False);
  if S <> nil then
  begin
    // Ohne sichtbare Änderung von der direkten Bedienung zur Szene wechseln
    FEngine.StartItem(S.Id, 0);
    FEngine.Kernel.ClearDirect(0);
  end;
  FEngine.CueJump(ListId, Index);
  Result := Index;
end;

function TController.StepColors(const Step: TSequenceStep): TArray<TRGB>;
var
  S: TScene;
begin
  S := TScene.Create;
  try
    S.Values := StepValues(Step);
    Result := SceneColors(S);
  finally
    S.Free;
  end;
end;

function TController.ItemColors(Item: TShowItem): TArray<TRGB>;
var
  I: Integer;
  C: TRGB;
begin
  Result := nil;
  case Item.Kind of
    ikScene: Result := SceneColors(TScene(Item));
    ikSequence:
      with TSequence(Item) do
        for I := 0 to High(Steps) do
        begin
          for C in StepColors(Steps[I]) do
            if not HasColor(Result, C) then
              Result := Result + [C];
          if Length(Result) >= 5 then
            Break;
        end;
    ikEffect:
      if TEffect(Item).Target = etColor then
        if TEffect(Item).Shape = esRainbow then
          for I := 0 to 4 do
            Result := Result + [HsvToRgb(I / 5, 1, 1)]
        else if (TEffect(Item).Shape = esChase) and (TEffect(Item).Color2 = 0) then
          Result := [TRGB.FromInt(TEffect(Item).Color1)]
        else
          Result := [TRGB.FromInt(TEffect(Item).Color1), TRGB.FromInt(TEffect(Item).Color2)]
      else if TEffect(Item).Target = etMood then
        case Moods[TEffect(Item).Shape].ColorCount of
          0:
            for I := 0 to 4 do
              Result := Result + [HsvToRgb(I / 5, 1, 1)];
          1: Result := [TRGB.FromInt(TEffect(Item).Color1)];
        else
          Result := [TRGB.FromInt(TEffect(Item).Color1), TRGB.FromInt(TEffect(Item).Color2)];
        end;
    ikNodes:
      for I := 0 to High(TNodeSet(Item).Nodes) do
        Result := Result + [TRGB.FromInt(TNodeSet(Item).Nodes[I].Color)];
  end;
  if Length(Result) > 5 then
    SetLength(Result, 5);
end;

function TController.ItemInfo(Item: TShowItem): string;
var
  Index: Integer;
  Position: Double;
begin
  case Item.Kind of
    ikScene: Result := Tr('Szene');
    ikSequence: Result := Format(Tr('Sequenz, %d Schritte'), [Length(TSequence(Item).Steps)]);
    ikEffect:
      if TEffect(Item).Target = etMood then
        Result := Tr(Moods[TEffect(Item).Shape].Hint)
      else
        Result := Tr(EffectShapeNames[TEffect(Item).Shape]);
    ikNodes: Result := Format(Tr('%d Lichtpunkte'), [Length(TNodeSet(Item).Nodes)]);
    ikCueList:
      begin
        Index := FEngine.CueIndex(Item.Id);
        if Index >= 0 then
          Result := Format(Tr('Cue %d: %s'), [Index + 1, TCueList(Item).Cues[Index].Name])
        else
          Result := Format(Tr('Cueliste, %d Cues'), [Length(TCueList(Item).Cues)]);
      end;
    ikTimeline:
      begin
        Position := FEngine.TimelinePosition(Item.Id);
        if Position < 0 then
          Result := Tr('Zeitleiste, ') + TimeText(TTimeline(Item).LengthMs, 0)
        else if TTimeline(Item).Timecode and not FEngine.TimelineRunning(Item.Id) then
          Result := Tr('wartet auf Timecode')
        else
          Result := TimeText(Position, 0) + ' / ' + TimeText(TTimeline(Item).LengthMs, 0) +
            IfThen(not FEngine.TimelinePlaying(Item.Id), Tr(' (Pause)'));
      end;
    ikAudio:
      if TAudioScene(Item).FileName = '' then
        Result := Tr('Audioszene, noch ohne Datei')
      else
        Result := ExtractFileName(TAudioScene(Item).FileName);
    ikSchedule: Result := ScheduleText(TSchedule(Item));
  end;
end;

function TController.AddAudioScenes(const FileNames: TArray<string>): string;
var
  A: TAudioScene;
  D: IAudioData;
  Name: string;
begin
  Result := '';
  for Name in FileNames do
  begin
    D := FEngine.AudioFile(Name);
    if D = nil then
      raise EPCDError.Create(Tr('Die Datei wurde nicht gefunden: ') + Name);
    D.Data.WaitDuration;
    if D.Data.State = asFailed then
      raise EPCDError.Create(ExtractFileName(Name) + ': ' + D.Data.Error);
  end;
  if FileNames = nil then
    Exit;
  BeginEdit(IfThen(Length(FileNames) = 1, Tr('Audioszene anlegen'), Tr('Audioszenen anlegen')));
  try
    for Name in FileNames do
    begin
      A := TAudioScene.Create;
      A.Name := ChangeFileExt(ExtractFileName(Name), '');
      A.FileName := Name;
      FEngine.Project.AddItem(A);
      if Result = '' then
        Result := A.Id;
    end;
  finally
    EndEdit(False);
  end;
end;

{ --- Kalibrierung --- }

procedure TController.AimFixture(F: TFixture; Pan, Tilt: Double; Light: Boolean);
var
  Targets: TArray<TKernelTarget>;

  procedure Put(const Attribute: string; Value: Double);
  var
    Param: Integer;
  begin
    for Param in FEngine.Patch.Find(F.Id, Attribute) do
      Targets := Targets + [TKernelTarget.Create(Param, Value)];
  end;

var
  C: TFixtureChannel;
  V: TAttributeValue;
begin
  FAimId := F.Id;
  FAimPan := Pan;
  FAimTilt := Tilt;
  FAimLight := Light;
  if Light then
  begin
    if CanSetColor(F.FixtureType) then
      for V in ColorToAttributes(F.FixtureType, TRGB.Create(1, 1, 1), True) do
        Put(V.Attribute, V.Value);
    Put('dimmer', 1);
    Put('dimmer' + ExtraSuffix, 0); // Blitzbereich auf dem Dimmerkanal
    for C in F.FixtureType.Channels do
      if (C.Kind = ckShutter) and (C.Find(rfOpen) >= 0) then
        Put(C.Key, C.SelectValue(C.Find(rfOpen)));
  end;
  Put('pan', Pan);
  Put('tilt', Tilt);
  FEngine.Kernel.SetForced(Targets);
end;

procedure TController.EndAim;
begin
  FAimId := '';
  FEngine.Kernel.SetForced(nil);
end;

function TController.IsRawAim(F: TFixture): Boolean;
begin
  Result := (FAimId <> '') and (F.Id = FAimId);
end;

/// Ein Neuaufbau, etwa durch einen Befehl von außen, verwirft die angefahrene Stellung im Kernel
procedure TController.RenewAim;
var
  F: TFixture;
begin
  if FAimId = '' then
    Exit;
  F := FEngine.Project.FindFixture(FAimId);
  if F <> nil then
    AimFixture(F, FAimPan, FAimTilt, FAimLight);
end;

procedure TController.ToggleItem(const Id: string);
begin
  FEngine.ToggleItem(Id);
end;

{ --- Zeitleisten --- }

procedure TController.SetFileName(const Value: string);
begin
  FFileName := Value;
  if Value <> '' then
    FEngine.ProjectFolder := ExtractFilePath(Value);
end;

function TController.TimelineOf(const Id: string): TTimeline;
var
  Item: TShowItem;
begin
  Item := FEngine.Project.FindItem(Id);
  if not(Item is TTimeline) then
    raise EPCDError.Create(Tr('Die Zeitleiste ist nicht mehr vorhanden.'));
  Result := TTimeline(Item);
end;

function TController.NewClip(const TimelineId, ItemId: string; StartMs: Integer): TClip;
var
  Item: TShowItem;
  Bpm: Double;
  Len: Double;
begin
  Item := FEngine.Project.FindItem(ItemId);
  if (Item = nil) or not(Item.Kind in ClipKinds) then
    raise EPCDError.Create(Tr('Auf eine Lichtspur passen Szenen, Sequenzen, Effekte und Lichtpunkte.'));
  Bpm := TimelineOf(TimelineId).Bpm;
  Len := 5000;
  if Item is TSequence then
    Len := EnsureRange(SequenceLength(TSequence(Item), IfThen(Bpm > 0, Bpm, FEngine.Kernel.Bpm)), 2000, 60000)
  else if Item is TEffect then
    Len := 8000;
  if Bpm > 0 then // ganze Takte
    Len := Max(1, Round(Len * Bpm / 60000 / TimelineOf(TimelineId).BeatsPerBar)) *
      TimelineOf(TimelineId).BeatsPerBar * 60000 / Bpm;
  Result := TClip.Create(EnsureRange(StartMs, 0, MaxTimelineMs - Round(Len)), Round(Len));
  Result.ItemId := ItemId;
  // Sequenzen blenden in ihren Schritten, die anderen bringen eine Blendzeit mit
  if Item.Kind <> ikSequence then
    Result.FadeInMs := Min(Item.FadeMs, Result.LengthMs div 2);
  Result.FadeOutMs := Min(Item.ReleaseMs, Result.LengthMs div 2);
end;

function TController.AddTrack(const TimelineId: string; Audio: Boolean): Integer;
var
  T: TTimeline;
  Track: TTrack;
  N: Integer;
begin
  T := TimelineOf(TimelineId);
  N := 1;
  for Track in T.Tracks do
    Inc(N, Ord(Track.Audio = Audio));
  Track := TTrack.Create(IfThen(Audio, Tr('Musik'), Tr('Licht')) + ' ' + N.ToString, Audio);
  BeginEdit(Format(Tr('%s: Spur hinzufügen'), [T.Name]));
  Result := Length(T.Tracks);
  if not Audio then
  begin
    // Licht über der Musik einsortieren
    Result := 0;
    for N := 0 to High(T.Tracks) do
      if not T.Tracks[N].Audio then
        Result := N + 1;
  end;
  Insert(Track, T.Tracks, Result);
  EndEdit(False);
end;

function TController.AddClip(const TimelineId, ItemId: string; Track, StartMs: Integer): string;
var
  C: TClip;
begin
  C := NewClip(TimelineId, ItemId, StartMs);
  BeginEdit(Format(Tr('%s: %s einfügen'), [TimelineOf(TimelineId).Name, FEngine.Project.FindItem(ItemId).Name]));
  try
    with TimelineOf(TimelineId) do
    begin
      if not InRange(Track, 0, High(Tracks)) or Tracks[Track].Audio then
      begin
        Track := 0;
        Insert(TTrack.Create(Tr('Licht'), False), Tracks, 0);
      end;
      AddClip(Track, C);
    end;
  finally
    EndEdit(False);
  end;
  Result := C.Id;
end;

function TController.AddMusic(const TimelineId, FileName: string; Track, StartMs: Integer): string;
var
  D: IAudioData;
  C: TClip;
  T: TTimeline;
  I: Integer;
begin
  D := FEngine.AudioFile(FileName);
  if D = nil then
    raise EPCDError.Create(Tr('Die Datei wurde nicht gefunden: ') + FileName);
  D.Data.WaitDuration;
  if D.Data.State = asFailed then
    raise EPCDError.Create(ExtractFileName(FileName) + ': ' + D.Data.Error);
  C := TClip.Create(Max(0, StartMs), Round(D.Data.DurationMs));
  C.FileName := FileName;
  T := TimelineOf(TimelineId);
  if not InRange(Track, 0, High(T.Tracks)) or not T.Tracks[Track].Audio then
  begin
    Track := -1;
    for I := High(T.Tracks) downto 0 do
      if T.Tracks[I].Audio and ((T.Tracks[I].Clips = nil) or
        (T.Tracks[I].Clips[High(T.Tracks[I].Clips)].EndMs <= C.StartMs)) then
        Track := I;
  end;
  BeginEdit(Format(Tr('%s: Musik einfügen'), [T.Name]));
  try
    if Track < 0 then
    begin
      T.Tracks := T.Tracks + [TTrack.Create(Tr('Musik'), True)];
      Track := High(T.Tracks);
    end;
    T.AddClip(Track, C);
  finally
    EndEdit(False);
  end;
  Result := C.Id;
end;

procedure TController.PlayPause(const TimelineId: string; FromMs: Double);
begin
  if FEngine.TimelinePlaying(TimelineId) then
    FEngine.PauseTimeline(TimelineId)
  else
    FEngine.PlayTimeline(TimelineId, FromMs);
end;

procedure TController.TimelineBack(const TimelineId: string);
var
  M: TMarker;
  Position, Target: Double;
begin
  Position := FEngine.TimelinePosition(TimelineId);
  Target := 0;
  for M in TimelineOf(TimelineId).Markers do
    if M.TimeMs < Position - 1000 then // zweimal kurz nacheinander springt weiter zurück
      Target := M.TimeMs;
  FEngine.SeekTimeline(TimelineId, Target);
end;

procedure TController.FindBeat(const TimelineId: string);
var
  T: TTimeline;
  Track: TTrack;
  C, First: TClip;
  D: IAudioData;
  Bpm, Offset, Bar: Double;
begin
  T := TimelineOf(TimelineId);
  First := Default(TClip);
  for Track in T.Tracks do
    if Track.Audio then
      for C in Track.Clips do
        if (First.FileName = '') or (C.StartMs < First.StartMs) then
          First := C;
  if First.FileName = '' then
    raise EPCDError.Create(Tr('Füge zuerst ein Musikstück ein.'));
  D := FEngine.AudioFile(First.FileName);
  if (D = nil) or not D.Data.WaitReady(60000) then
    raise EPCDError.Create(Tr('Die Musikdatei lässt sich nicht lesen.'));
  if not DetectBeat(D.Data, Bpm, Offset) then
    raise EPCDError.Create(Tr('In dieser Musik ist kein gleichmäßiger Takt zu finden. Du kannst das Tempo von Hand eintragen.'));
  Bar := 60000 / Bpm * T.BeatsPerBar;
  Offset := Offset + First.StartMs - First.OffsetMs;
  while Offset < 0 do
    Offset := Offset + Bar;
  BeginEdit(Format(Tr('%s: Takt erkennen'), [T.Name]));
  T.Bpm := Bpm;
  T.BeatOffsetMs := Round(Offset);
  EndEdit(False);
end;

procedure TController.Update;
begin
  FEngine.Update;
  if FEngine.TakeScheduleToggled then
    SetModified(True);
  if FRecordId <> '' then
    WatchRecording;
end;

procedure TController.StartRecording(const TimelineId: string; Track: Integer);
begin
  StopRecording;
  FRecordTrack := Track;
  FTakes := nil;
  FRecordAt := Max(0, FEngine.TimelinePosition(TimelineOf(TimelineId).Id));
  FRecordId := TimelineId;
  FEngine.OnItem := ItemPlayed;
end;

procedure TController.CloseTakes(AtMs: Double);
var
  I: Integer;
begin
  for I := 0 to High(FTakes) do
    if FTakes[I].EndMs < 0 then
      FTakes[I].EndMs := AtMs;
end;

procedure TController.ItemPlayed(const Id: string; Started: Boolean; FadeMs: Integer);
var
  T: TTake;
  I: Integer;
  Item: TShowItem;
  Position: Double;
begin
  Position := FEngine.TimelinePosition(FRecordId);
  Item := FEngine.Project.FindItem(Id);
  if (Position < 0) or not FEngine.TimelineRunning(FRecordId) or (Item = nil) or not(Item.Kind in ClipKinds) then
    Exit;
  for I := 0 to High(FTakes) do
    if (FTakes[I].ItemId = Id) and (FTakes[I].EndMs < 0) then
      FTakes[I].EndMs := Position;
  if not Started then
    Exit;
  T.ItemId := Id;
  T.StartMs := Position;
  T.EndMs := -1;
  T.FadeMs := FadeMs;
  FTakes := FTakes + [T];
end;

procedure TController.WatchRecording;
var
  Position: Double;
  I, K: Integer;
begin
  Position := FEngine.TimelinePosition(FRecordId);
  if Position < 0 then
  begin
    StopRecording; // zu Ende oder beendet
    Exit;
  end;
  if Position < FRecordAt - 100 then
    CloseTakes(FRecordAt); // zurückgesprungen
  FRecordAt := Position;
  for I := 0 to High(FTakes) do
    if (FTakes[I].EndMs < 0) and not FEngine.IsActive(FTakes[I].ItemId) then
    begin
      // Von einer neueren Szene vollständig abgelöst: bis zu deren Beginn aufzeichnen
      FTakes[I].EndMs := Position;
      for K := I + 1 to High(FTakes) do
        FTakes[I].EndMs := Min(FTakes[I].EndMs, Max(FTakes[I].StartMs, FTakes[K].StartMs));
    end;
end;

function TController.StopRecording: Integer;
var
  T: TTimeline;
  Id: string;
  Take: TTake;
  C: TClip;
  Track, I: Integer;
  Ends: TArray<Double>; // Ende der letzten Aufnahme je Spur
begin
  Result := 0;
  Id := FRecordId;
  FRecordId := '';
  FEngine.OnItem := nil;
  if (Id = '') or not(FEngine.Project.FindItem(Id) is TTimeline) then
    Exit;
  for I := 0 to High(FTakes) do
    if FTakes[I].EndMs < 0 then
    begin
      FTakes[I].EndMs := Max(FRecordAt, FTakes[I].StartMs);
      // Ab jetzt zeigt die Zeitleiste dieses Bild
      FEngine.StopItem(FTakes[I].ItemId);
    end;
  if FTakes = nil then
    Exit;
  BeginEdit(Format(Tr('%s: Aufnahme'), [TimelineOf(Id).Name]));
  T := TimelineOf(Id);
  if not InRange(FRecordTrack, 0, High(T.Tracks)) or T.Tracks[FRecordTrack].Audio then
  begin
    FRecordTrack := 0;
    if (T.Tracks = nil) or T.Tracks[0].Audio then
      Insert(TTrack.Create(Tr('Aufnahme'), False), T.Tracks, 0);
  end;
  SetLength(Ends, Length(T.Tracks));
  for Take in FTakes do
  begin
    if FEngine.Project.FindItem(Take.ItemId) = nil then
      Continue;
    // Was gleichzeitig läuft, braucht eine eigene Spur: das Neuere darüber
    Track := FRecordTrack;
    while (Track >= 0) and (T.Tracks[Track].Audio or (Ends[Track] > Take.StartMs + 1)) do
      Dec(Track);
    if Track < 0 then
    begin
      Track := 0;
      Insert(TTrack.Create(Tr('Aufnahme'), False), T.Tracks, 0);
      Insert(0, Ends, 0);
      Inc(FRecordTrack);
    end;
    Ends[Track] := Max(Take.EndMs, Take.StartMs + MinClipMs);
    C := TClip.Create(Round(Take.StartMs), Round(Take.EndMs - Take.StartMs));
    C.ItemId := Take.ItemId;
    C.FadeInMs := Take.FadeMs;
    C.LimitFades;
    T.AddClip(Track, C, True);
    Inc(Result);
  end;
  FTakes := nil;
  EndEdit(False);
end;

{ --- Kontrollpanel --- }

procedure TController.PanelPress(const B: TPanelButton);
begin
  if (B.Action in ItemActions) and (FEngine.Project.FindItem(B.ItemId) = nil) then
    Exit;
  case B.Action of
    paToggle: FEngine.ToggleItem(B.ItemId);
    paFlash:
      if not FEngine.IsActive(B.ItemId) then
      begin
        FEngine.StartItem(B.ItemId, 0);
        if not FFlashing.Contains(B.ItemId) then
          FFlashing.Add(B.ItemId);
      end;
    paSolo:
      if FEngine.IsActive(B.ItemId) then
        FEngine.StopItem(B.ItemId)
      else
        FEngine.SoloItem(B.ItemId);
    paGo:
      if FEngine.Project.FindItem(B.ItemId) is TTimeline then
        PlayPause(B.ItemId)
      else
        FEngine.CueGo(B.ItemId);
    paBack:
      if FEngine.Project.FindItem(B.ItemId) is TTimeline then
        TimelineBack(B.ItemId)
      else
        FEngine.CueBack(B.ItemId);

    paBlackout: FEngine.Kernel.Blackout := not FEngine.Kernel.Blackout;
    paStopAll: FEngine.StopAll(1000);
    paTap: FEngine.Tap;
  end;
end;

procedure TController.PanelRelease(const B: TPanelButton);
begin
  if (B.Action = paFlash) and FFlashing.Contains(B.ItemId) then
  begin
    FFlashing.Remove(B.ItemId);
    FEngine.StopItem(B.ItemId, 0);
  end;
end;

procedure TController.PanelFader(const B: TPanelButton; Value: Double);
begin
  if B.Action = paMaster then
    FEngine.Kernel.GrandMaster := Value
  else if (B.Action = paFader) and (FEngine.Project.FindItem(B.ItemId) <> nil) then
    FEngine.FadeItem(B.ItemId, Value);
end;

function TController.PanelState(const B: TPanelButton; const Playing: TArray<TPlaybackInfo>): TPanelState;
var
  Item: TShowItem;
  Info: TPlaybackInfo;
  Index: Integer;
begin
  Result := Default(TPanelState);
  Result.Title := B.Title;
  Result.Progress := 1;
  Item := nil;
  if B.Action in ItemActions then
  begin
    Item := FEngine.Project.FindItem(B.ItemId);
    if Item = nil then
      Exit;
    Result.Active := FEngine.IsActive(Item.Id);
    for Info in Playing do
      if (Info.Id = Item.Id) and not Info.Releasing then
        Result.Progress := Info.Progress;
    if Result.Title = '' then
      Result.Title := Item.Name;
  end;
  case B.Action of
    paToggle: Result.Sub := ItemInfo(Item);
    paFlash: Result.Sub := Tr('solange gedrückt');
    paSolo: Result.Sub := Tr('beendet alles andere');
    paFader:
      begin
        if Result.Active then
          Result.Value := FEngine.ItemLevel(Item.Id);
        Result.Sub := Format('%d %%', [Round(Result.Value * 100)]);
      end;
    paGo, paBack:
      begin
        Result.Sub := Result.Title;
        if B.Action = paGo then
          Result.Title := Tr('GO')
        else
          Result.Title := Tr('Zurück');
        if B.Title <> '' then
          Result.Title := B.Title;
        Index := FEngine.CueIndex(Item.Id);
        if (Item is TCueList) and (Index >= 0) then
          Result.Sub := Format(Tr('Cue %d: %s'), [Index + 1, TCueList(Item).Cues[Index].Name])
        else if Item is TTimeline then
        begin
          if (B.Action = paGo) and (B.Title = '') then
            Result.Title := IfThen(FEngine.TimelinePlaying(Item.Id), Tr('Pause'), Tr('Start'));
          if Result.Active then
            Result.Sub := ItemInfo(Item);
        end;

      end;
    paBlackout:
      begin
        Result.Active := FEngine.Kernel.Blackout;
        if Result.Title = '' then
          Result.Title := Tr('Blackout');
      end;
    paStopAll:
      if Result.Title = '' then
        Result.Title := Tr('Alles beenden');
    paTap:
      begin
        Result.Active := Frac(FEngine.Kernel.Beat) < 0.2; // blinkt im Takt
        if Result.Title = '' then
          Result.Title := Tr('Takt');
        Result.Sub := Format(Tr('%.0f BPM'), [FEngine.Kernel.Bpm]);
        case FEngine.Project.Beat.Source of
          bsAudio: Result.Sub := Result.Sub + ' · ' + Tr('Soundkarte');
          bsManual: Result.Sub := Tr('von Hand');
        end;
      end;
    paMaster:
      begin
        Result.Value := FEngine.Kernel.GrandMaster;
        Result.Active := True;
        if Result.Title = '' then
          Result.Title := Tr('Gesamt');
        Result.Sub := Format('%d %%', [Round(Result.Value * 100)]);
      end;
  end;
end;

function TController.AddPanelPage(const Name: string): string;
var
  P: TPanelPage;
begin
  BeginEdit(Format(Tr('Seite "%s" anlegen'), [Name]));
  P := TPanelPage.Create;
  P.Name := Name;
  FEngine.Project.Panels.Add(P);
  EndEdit(False);
  Result := P.Id;
end;

procedure TController.DeletePanelPage(const Id: string);
var
  P: TPanelPage;
begin
  P := FEngine.Project.FindPanel(Id);
  if P = nil then
    Exit;
  BeginEdit(Format(Tr('Seite "%s" löschen'), [P.Name]));
  FEngine.Project.Panels.Remove(P);
  EndEdit(False);
end;

procedure TController.EndOutputEdit;
begin
  FMessages.Clear;
  FEngine.OutputsChanged(FMessages);
  SetModified(True);
  Notify([ckProject]);
end;

function TController.SceneColors(S: TScene): TArray<TRGB>;
var
  Values: TDictionary<string, Double>;
  V: TSceneValue;
  F: TFixture;
  C: TRGB;
  Slot: TFixtureRange;
  Wheel: TFixtureChannel;
  D: Double;

  function Get(const Key: string; Default: Double): Double;
  begin
    if not Values.TryGetValue(F.Id + '|' + Key, Result) and
      not Values.TryGetValue(F.Id + '|' + Key + '@1', Result) then
      Result := Default;
  end;

begin
  Result := nil;
  Values := TDictionary<string, Double>.Create;
  try
    for V in S.Values do
      Values.AddOrSetValue(V.FixtureId + '|' + V.Attribute, V.Value);
    for F in FEngine.Project.Fixtures do
    begin
      if Length(Result) >= 5 then
        Break;
      Wheel := F.FixtureType.FindKind(ckColorWheel1);
      if F.FixtureType.Has(ckRed) then
      begin
        D := Get('w', 0);
        C := TRGB.Create(Min(1, Get('r', 0) + D), Min(1, Get('g', 0) + D), Min(1, Get('b', 0) + D));
      end
      else if F.FixtureType.Has(ckCyan) then
        C := TRGB.Create(1 - Get('c', 0), 1 - Get('m', 0), 1 - Get('y', 0))
      else
      begin
        C := TRGB.Create(1, 1, 1);
        if Wheel <> nil then
        begin
          D := Get(Wheel.Key, 0) * 255;
          for Slot in Wheel.Ranges do
            if (Slot.Color >= 0) and (D >= Slot.ValueFrom - 0.5) and (D < Slot.ValueTo + 0.5) then
            begin
              C := TRGB.FromInt(Slot.Color);
              Break;
            end;
        end;
      end;
      D := Get('dimmer', Ord(F.FixtureType.NeedsVirtualDimmer));
      if (D <= 0.02) or (Max(C.R, Max(C.G, C.B)) <= 0.02) then
        Continue;
      if not HasColor(Result, C) then
        Result := Result + [C];
    end;
  finally
    Values.Free;
  end;
end;

end.
