unit PCD.Engine;

{ Verbindet Projekt, Kernel und Ausgabe. Oberfläche, Weboberfläche und externe
  Bediengeräte steuern das Licht ausschließlich über diese Klasse.
  Methoden aus dem Hauptthread aufrufen; Kernel und Ausgabe laufen selbstständig. }

interface

uses
  System.SysUtils, System.Generics.Collections, PCD.Types, PCD.Items, PCD.Project, PCD.FixtureType, PCD.Patch,
  PCD.Kernel, PCD.Output, PCD.Clock, PCD.Media, PCD.Beat;

type
  /// Stand einer laufenden Cueliste
  TCueState = record
    Index: Integer;     // aktueller Cue
    StartedMs: Double;
    FollowAtMs: Double; // -1 = wartet auf GO
  end;

  /// Was eine Zeitsteuerung gerade tut
  TScheduleState = record
    Signature: string;
    ItemId: string;
    StopOn: Boolean;
    Running: Boolean; // hat das Element gestartet und noch nicht beendet
    Error: string;
  end;

  /// Eine gestartete Zeitleiste oder Audioszene
  TTimelineRun = class
  public
    Clock: TShowClock;
    Audio: TAudioPlayer; // nil = ohne Musik
    /// Beim Start oder Beenden verlangte Blendzeiten einer Audioszene, -1 = ihre eigenen
    FadeMs, StopMs: Integer;
    constructor Create;
    destructor Destroy; override;
  end;

  /// Meldet, was von Hand gestartet und beendet wird (Aufnahme auf der Zeitleiste)
  TItemEvent = procedure(const Id: string; Started: Boolean; FadeMs: Integer) of object;

  TPCDEngine = class
  private
    FRuns: TObjectDictionary<string, TTimelineRun>;
    FEnding: TObjectList<TTimelineRun>; // blenden gerade aus
    FAudio: TAudioLibrary;
    FTimecode: TTimecode;
    FProjectFolder, FAudioDevice: string;
    FLightLead: Integer;
    FOnItem: TItemEvent;
    FQuiet: Integer; // größer 0: Start gehört zu einem Cue oder einer Zeitleiste
    FProject: TProject;
    FPatch: TPatch;
    FKernel: TKernel;
    FOutputs: TOutputManager;
    FCues: TDictionary<string, TCueState>;
    FLevels: TDictionary<string, Double>;
    FLastTap: Double;
    FTaps: TArray<Double>;
    FListener: TBeatListener;
    FBeatDevice: string;
    FSchedules: TDictionary<string, TScheduleState>;
    FScheduleAt: TDateTime; // bis hier ist geschaltet
    FScheduleToggled, FScheduleDirty: Boolean;
    procedure SetBeatDevice(const Value: string);
    procedure UpdateSchedules;
    procedure StartSchedule(S: TSchedule);
    function GetClock: TDateTime;
    procedure SetAudioDevice(const Value: string);
    procedure SetLightLead(Value: Integer);
    procedure ConfigureRun(Run: TTimelineRun; Item: TShowItem);
    function AudioTimeline(Scene: TAudioScene; FadeMs: Integer): TTimeline;
    function CreateRunPlayer(Run: TTimelineRun; Item: TShowItem): TKernelPlayer;
    procedure StartRun(Item: TShowItem; FromMs: Double; FadeMs: Integer);
    procedure SetStopTime(const Id: string; FadeMs: Integer);
    procedure ApplyLevel(const Id: string);
    procedure EndRuns;
    procedure HandleFrame(const Frame: TDmxFrame);
    procedure StartInKernel(Item: TShowItem; FadeMs: Integer);
    function CueList(const Id: string): TCueList;
    function InCue(const ListId, ItemId: string): Boolean;
    function FindFunction(const FixtureId, Attribute: string; out F: TFixtureFunction): Boolean;
    function FunctionParams(const FixtureId, Attribute: string; out F: TFixtureFunction): TArray<Integer>;
    procedure ReleaseCue(List: TCueList; Index, FadeMs: Integer; const Keep: TArray<string>);
  public
    constructor Create;
    destructor Destroy; override;
    procedure NewProject;
    procedure LoadProject(const FileName: string; Messages: TMessageList);
    /// Übernimmt ein anderes Projekt. KeepPlaying lässt laufende Szenen weiterlaufen,
    /// Ausgaben werden nur bei geänderten Einstellungen neu gestartet.
    procedure ReplaceProject(NewProject: TProject; KeepPlaying: Boolean; Messages: TMessageList);
    /// Nach jeder Änderung an Geräten aufrufen; laufende Szenen bleiben erhalten
    procedure PatchChanged;
    /// Nach Änderungen an Sequenzen, Effekten, Knoten oder deren Szenen: Laufende
    /// Abläufe übernehmen sie sofort, ohne von vorn zu beginnen
    procedure ItemsChanged;
    procedure OutputsChanged(Messages: TMessageList);
    procedure Start;
    /// Regelmäßig aufrufen; schaltet Cuelisten automatisch weiter
    procedure Update;

    { Starten und Beenden von Szenen, Sequenzen, Effekten, Knoten und Cuelisten }
    procedure StartItem(const Id: string; FadeMs: Integer = -1);
    procedure StopItem(const Id: string; FadeMs: Integer = -1);
    procedure ToggleItem(const Id: string);
    function IsActive(const Id: string): Boolean;
    /// Startet das Element und beendet alle anderen
    procedure SoloItem(const Id: string);
    /// Beendet alles außer der direkten Bedienung
    procedure StopAll(FadeMs: Integer);
    /// Helligkeit bzw. Stärke eines Elements (Submaster). Größer 0 startet es,
    /// 0 beendet es.
    procedure FadeItem(const Id: string; Level: Double);
    function ItemLevel(const Id: string): Double;

    { Zeitleisten }
    /// Startet oder setzt fort. FromMs < 0: an der aktuellen Stelle bzw. von vorn
    procedure PlayTimeline(const Id: string; FromMs: Double = -1);
    /// Hält an; das Licht der aktuellen Stelle bleibt stehen
    procedure PauseTimeline(const Id: string);
    procedure SeekTimeline(const Id: string; PositionMs: Double);
    /// Stelle in Millisekunden, -1 = nicht gestartet
    function TimelinePosition(const Id: string): Double;
    /// Läuft gerade; bei Timecode nur, solange welcher ankommt
    function TimelineRunning(const Id: string): Boolean;
    /// Gestartet und nicht angehalten
    function TimelinePlaying(const Id: string): Boolean;
    /// Anzahl der beendeten Musikstücke, die noch ausblenden
    function EndingCount: Integer;
    /// Fehlermeldung der Musikausgabe oder leer
    function TimelineError(const Id: string): string;
    /// Musikdatei samt Wellenform; nil = Datei fehlt
    function AudioFile(const FileName: string): IAudioData;

    procedure StartScene(const SceneId: string);
    procedure StopScene(const SceneId: string);

    { Cuelisten }
    procedure CueGo(const ListId: string);
    procedure CueBack(const ListId: string);
    procedure CueJump(const ListId: string; Index: Integer);
    /// Index des laufenden Cues, -1 = Liste ist nicht aktiv
    function CueIndex(const ListId: string): Integer;
    /// Verbleibende Zeit bis zum automatischen Weiterschalten, -1 = wartet auf GO
    function CueRemainingMs(const ListId: string): Double;

    /// Im Takt antippen: bestimmt das Tempo und legt den Schlag fest
    procedure Tap;
    /// Übernimmt die Taktquelle des Projekts. Nicht unter der Sperre des Kernels aufrufen:
    /// Der Thread der Tonaufnahme meldet dort seine Schläge
    procedure BeatChanged;
    /// Nimmt die Schläge vom Toneingang auf; nil, wenn der Takt woanders herkommt
    property Listener: TBeatListener read FListener;
    /// Toneingang für den Takt, leer = Standardeingang (siehe LoopPrefix)
    property BeatDevice: string read FBeatDevice write SetBeatDevice;

    { Zeitsteuerung }
    /// Fehler beim letzten Schalten oder leer
    function ScheduleError(const Id: string): string;
    /// True, wenn seit dem letzten Aufruf eine Zeitsteuerung ein- oder ausgeschaltet wurde
    function TakeScheduleToggled: Boolean;
    /// Mindestens eine Zeitsteuerung wartet auf ihren nächsten Zeitpunkt
    function SchedulePending: Boolean;

    /// Setzt eine Eigenschaft direkt (Vorrang vor Szenen). Attribute ist ein
    /// Kanalschlüssel wie "r" oder eine Gerätefunktion wie "strobe" (TFixtureFunction)
    procedure SetAttribute(const FixtureId, Attribute: string; Value: Double;
      FadeMs: Integer = 0);
    /// Aktueller Wert einer Eigenschaft oder -1, wenn das Gerät sie nicht hat
    function GetAttribute(const FixtureId, Attribute: string): Double;

    /// Kernelkanäle eines Kanalschlüssels oder einer Gerätefunktion
    function FindParams(const FixtureId, Attribute: string): TArray<Integer>;
    /// Ersetzt einen Gerätetyp des Projekts durch eine geänderte Fassung. Szenen
    /// behalten ihre Werte, auch wenn sich Kanäle verschoben haben (OldKey).
    /// Danach PatchChanged aufrufen.
    procedure ReplaceFixtureType(const OldKey: string; NewType: TFixtureType);

    property Project: TProject read FProject;
    property Patch: TPatch read FPatch;
    property Kernel: TKernel read FKernel;
    property Outputs: TOutputManager read FOutputs;
    property Timecode: TTimecode read FTimecode;
    /// Ordner der Projektdatei, dort wird nach verschobener Musik gesucht
    property ProjectFolder: string read FProjectFolder write FProjectFolder;
    /// Kennung der Soundkarte, leer = Standardgerät von Windows
    property AudioDevice: string read FAudioDevice write SetAudioDevice;
    /// Licht so viele Millisekunden vor der Musik schalten (negativ = später)
    property LightLeadMs: Integer read FLightLead write SetLightLead;
    property OnItem: TItemEvent read FOnItem write FOnItem;
  public
    /// Ersatz für die Uhr des Rechners (Tests)
    OnClock: TFunc<TDateTime>;
    property Clock: TDateTime read GetClock;
  end;

implementation

uses
  PCD.Lang, System.Math, System.DateUtils, PCD.Flow, PCD.Timeline;

{ TTimelineRun }

constructor TTimelineRun.Create;
begin
  inherited;
  Clock := TShowClock.Create;
  FadeMs := -1;
  StopMs := -1;
end;

destructor TTimelineRun.Destroy;
begin
  Audio.Free; // benutzt die Uhr
  Clock.Free;
  inherited;
end;

constructor TPCDEngine.Create;
begin
  inherited;
  FRuns := TObjectDictionary<string, TTimelineRun>.Create([doOwnsValues]);
  FEnding := TObjectList<TTimelineRun>.Create(True);
  FAudio := TAudioLibrary.Create;
  FTimecode := TTimecode.Create;
  FCues := TDictionary<string, TCueState>.Create;
  FSchedules := TDictionary<string, TScheduleState>.Create;
  FLevels := TDictionary<string, Double>.Create;
  FKernel := TKernel.Create;
  FOutputs := TOutputManager.Create;
  FKernel.OnFrame := HandleFrame;
  NewProject;
end;

destructor TPCDEngine.Destroy;
begin
  FListener.Free; // meldet Schläge an den Kernel
  if FKernel <> nil then
    FKernel.Shutdown;
  FOutputs.Free;
  FKernel.Free;
  FRuns.Free;
  FEnding.Free;
  FAudio.Free;
  FTimecode.Free;
  FPatch.Free;
  FProject.Free;
  FLevels.Free;
  FSchedules.Free;
  FCues.Free;
  inherited;
end;

procedure TPCDEngine.HandleFrame(const Frame: TDmxFrame);
begin
  FOutputs.Submit(Frame);
end;

procedure TPCDEngine.NewProject;
begin
  FKernel.StopAll(0);
  FRuns.Clear;
  FOutputs.StopAll;
  FreeAndNil(FPatch);
  FreeAndNil(FProject);
  FCues.Clear;
  FSchedules.Clear;
  FLevels.Clear;
  FProject := TProject.Create;
  PatchChanged;
  BeatChanged;
end;

procedure TPCDEngine.LoadProject(const FileName: string; Messages: TMessageList);
var
  Loaded: TProject;
begin
  Loaded := TProject.Create;
  try
    Loaded.LoadFromFile(FileName, Messages);
  except
    Loaded.Free; // das bisherige Projekt bleibt geöffnet
    raise;
  end;
  ReplaceProject(Loaded, False, Messages);
end;

procedure TPCDEngine.ReplaceProject(NewProject: TProject; KeepPlaying: Boolean;
  Messages: TMessageList);
var
  OutputsDiffer: Boolean;
  Old: TProject;
  Item: TShowItem;
begin
  OutputsDiffer := not KeepPlaying or (FProject.OutputsAsText <> NewProject.OutputsAsText);
  if not KeepPlaying then
  begin
    FKernel.StopAll(0);
    FRuns.Clear;
    FreeAndNil(FPatch);
    FCues.Clear;
    FSchedules.Clear;
    FLevels.Clear;
    FAudio.Keep(nil);
  end
  else
    // Ein- und Ausschalten gehört nicht zu den Bearbeitungsschritten, die sich zurücknehmen lassen
    for Item in NewProject.Flows do
      if (Item is TSchedule) and (FProject.FindItem(Item.Id) is TSchedule) then
        TSchedule(Item).Enabled := TSchedule(FProject.FindItem(Item.Id)).Enabled;
  Old := FProject;
  FProject := NewProject;
  try
    PatchChanged;
  finally
    Old.Free;
  end;
  BeatChanged;
  if OutputsDiffer then
    OutputsChanged(Messages);
end;

procedure TPCDEngine.PatchChanged;
var
  NewPatch: TPatch;
begin
  NewPatch := TPatch.Create(FProject);
  // Laufende Abläufe kennen nur Kanalnummern. Bis sie neu erzeugt sind, darf der
  // Kernel keinen Schritt ausführen.
  FKernel.BeginUpdate;
  try
    try
      if FPatch = nil then
        FKernel.SetPatch(NewPatch.Params, NewPatch.UniverseCount)
      else
        FKernel.SetPatch(NewPatch.Params, NewPatch.UniverseCount, NewPatch.MapFrom(FPatch));
    except
      NewPatch.Free;
      raise;
    end;
    FPatch.Free;
    FPatch := NewPatch;
    ItemsChanged;
  finally
    FKernel.EndUpdate;
  end;
end;

procedure TPCDEngine.ItemsChanged;
var
  Info: TPlaybackInfo;
  Item: TShowItem;
  O: TPlaybackOptions;
  Id: string;
  State: TCueState;
begin
  FScheduleDirty := True;
  FKernel.BeginUpdate;
  try
    for Info in FKernel.GetPlaybacks do
    begin
      if Info.Releasing then
        Continue;
      Item := FProject.FindItem(Info.Id);
      if Item = nil then
      begin
        FKernel.Stop(Info.Id, 300); // wurde gelöscht
        Continue;
      end;
      try
        case Item.Kind of
          ikSequence: FKernel.ReplacePlayer(Item.Id, Item.Name, CreateSequencePlayer(FProject, FPatch, TSequence(Item)));
          ikEffect: FKernel.ReplacePlayer(Item.Id, Item.Name, CreateEffectPlayer(FProject, FPatch, TEffect(Item)));
          ikTimeline, ikAudio:
            if FRuns.ContainsKey(Item.Id) then
            begin
              ConfigureRun(FRuns[Item.Id], Item);
              FKernel.ReplacePlayer(Item.Id, Item.Name, CreateRunPlayer(FRuns[Item.Id], Item));
            end;
          ikNodes:
            begin
              O := TPlaybackOptions.Default;
              O.KeepOrder := True;
              FKernel.Play(Item.Id, Item.Name, NodeTargets(FProject, FPatch, TNodeSet(Item), 60), O);
            end;
        end;
      except
        on EPCDError do
          FKernel.Stop(Item.Id, 300); // ohne Schritte oder Geräte gibt es nichts zu zeigen
      end;
    end;
  finally
    FKernel.EndUpdate;
  end;
  EndRuns;
  for Id in FCues.Keys.ToArray do
    if (CueList(Id) = nil) or (CueList(Id).Cues = nil) then
      FCues.Remove(Id)
    else if FCues[Id].Index > High(CueList(Id).Cues) then
    begin
      State := FCues[Id];
      State.Index := High(CueList(Id).Cues);
      FCues[Id] := State;
    end;
end;

procedure TPCDEngine.OutputsChanged(Messages: TMessageList);
begin
  PatchChanged; // Ausgaben können zusätzliche Universen brauchen
  FOutputs.Configure(FProject, Messages);
end;

procedure TPCDEngine.Start;
begin
  FKernel.Start;
end;

{ --- Starten und Beenden --- }

procedure TPCDEngine.StartInKernel(Item: TShowItem; FadeMs: Integer);
var
  O: TPlaybackOptions;
  T: TArray<TKernelTarget>;
  I: Integer;
  OldFade: Integer;
begin
  case Item.Kind of
    ikScene, ikNodes:
      begin
        if Item.Kind = ikScene then
          T := FPatch.SceneTargets(TScene(Item))
        else
          T := NodeTargets(FProject, FPatch, TNodeSet(Item), Item.FadeMs);
        if FadeMs >= 0 then
          for I := 0 to High(T) do
            T[I].FadeMs := FadeMs;
        O := TPlaybackOptions.Default;
        O.ReleaseMs := Item.ReleaseMs;
        FKernel.Play(Item.Id, Item.Name, T, O);
      end;
    ikSequence:
      FKernel.StartPlayer(Item.Id, Item.Name, CreateSequencePlayer(FProject, FPatch, TSequence(Item)), FadeMs);
    ikEffect:
      begin
        OldFade := Item.FadeMs;
        if FadeMs >= 0 then
          Item.FadeMs := FadeMs;
        try
          FKernel.StartPlayer(Item.Id, Item.Name, CreateEffectPlayer(FProject, FPatch, TEffect(Item)), Item.FadeMs);
        finally
          Item.FadeMs := OldFade;
        end;
      end;
  end;
  FKernel.SetLevel(Item.Id, ItemLevel(Item.Id));
end;

procedure TPCDEngine.StartItem(const Id: string; FadeMs: Integer);
var
  Item: TShowItem;
begin
  Item := FProject.FindItem(Id);
  if Item = nil then
    raise EPCDError.Create(Tr('Das Element ist nicht mehr vorhanden'));
  if Item is TSchedule then
  begin
    StartSchedule(TSchedule(Item));
    Exit;
  end;
  if ItemLevel(Id) <= 0 then
    FLevels.Remove(Id); // sonst liefe es unsichtbar
  if Assigned(FOnItem) and (FQuiet = 0) then
    FOnItem(Id, True, IfThen(FadeMs < 0, Item.FadeMs, FadeMs));
  if Item.Kind = ikCueList then
  begin
    if not FCues.ContainsKey(Id) then
      CueGo(Id);
  end
  else if Item.Kind = ikTimeline then
    PlayTimeline(Id, 0)
  else if Item.Kind = ikAudio then
    StartRun(Item, 0, FadeMs)
  else
    StartInKernel(Item, FadeMs);
end;

procedure TPCDEngine.StopItem(const Id: string; FadeMs: Integer);
var
  Item: TShowItem;
  State: TCueState;
begin
  Item := FProject.FindItem(Id);
  if Item is TSchedule then
  begin
    FScheduleToggled := FScheduleToggled or TSchedule(Item).Enabled;
    TSchedule(Item).Enabled := False;
    FScheduleDirty := True;
    UpdateSchedules; // beendet, was sie gestartet hat
    Exit;
  end;
  if Assigned(FOnItem) and (FQuiet = 0) and IsActive(Id) then
    FOnItem(Id, False, 0);
  if FCues.TryGetValue(Id, State) then
  begin
    FCues.Remove(Id);
    if Item is TCueList then
      ReleaseCue(TCueList(Item), State.Index, FadeMs, nil);
    Exit;
  end;
  SetStopTime(Id, FadeMs);
  if FadeMs < 0 then
    if Item = nil then
      FadeMs := 0
    else
      FadeMs := Item.ReleaseMs;
  FKernel.Stop(Id, FadeMs);
  EndRuns;
end;

procedure TPCDEngine.ToggleItem(const Id: string);
begin
  if IsActive(Id) then
    StopItem(Id)
  else
    StartItem(Id);
end;

procedure TPCDEngine.SoloItem(const Id: string);
var
  Info: TPlaybackInfo;
  Item: TShowItem;
  Key: string;
  Sound: Boolean;
  FromCues: TArray<string>;
begin
  if FProject.FindItem(Id) is TSchedule then
  begin
    StartItem(Id); // leuchtet nicht selbst, deshalb gibt es nichts abzulösen
    Exit;
  end;
  // Ton und Licht sind getrennt: Eine Audioszene löst nur andere Audioszenen ab, alles
  // andere lässt sie laufen
  Sound := FProject.FindItem(Id) is TAudioScene;
  if not Sound then
    for Key in FCues.Keys.ToArray do
      if Key <> Id then
      begin
        if (CueList(Key) <> nil) and InRange(CueIndex(Key), 0, High(CueList(Key).Cues)) then
          FromCues := FromCues + CueList(Key).Cues[CueIndex(Key)].ItemIds;
        FCues.Remove(Key);
      end;
  FKernel.BeginUpdate;
  try
    StartItem(Id);
    for Info in FKernel.GetPlaybacks do
    begin
      if (Info.Id = Id) or Info.Releasing or InCue(Id, Info.Id) then
        Continue;
      Item := FProject.FindItem(Info.Id);
      if (Item <> nil) and ((Item.Kind = ikAudio) = Sound or HasId(FromCues, Info.Id)) then
        FKernel.StopUnder(Info.Id, Item.ReleaseMs);
    end;
  finally
    FKernel.EndUpdate;
  end;
end;

function TPCDEngine.IsActive(const Id: string): Boolean;
var
  Item: TShowItem;
  At: TDateTime;
  Start: Boolean;
begin
  Result := FCues.ContainsKey(Id) or FKernel.IsPlaying(Id);
  if Result or (FSchedules.Count = 0) then
    Exit;
  Item := FProject.FindItem(Id);
  Result := (Item is TSchedule) and TSchedule(Item).Enabled and (TSchedule(Item).ItemId <> '') and TSchedule(Item).NextEvent(Clock, At, Start);
end;

procedure TPCDEngine.StopAll(FadeMs: Integer);
var
  Id: string;
begin
  FCues.Clear;
  for Id in FRuns.Keys do
    SetStopTime(Id, FadeMs);
  FKernel.StopAll(FadeMs);
  EndRuns;
end;

procedure TPCDEngine.FadeItem(const Id: string; Level: Double);
begin
  Level := Clamp01(Level);
  if FProject.FindItem(Id) is TSchedule then
  begin
    if (Level > 0) <> IsActive(Id) then
      ToggleItem(Id);
    Exit;
  end;
  if Level <= 0 then
  begin
    StopItem(Id, 0);
    FLevels.AddOrSetValue(Id, 0);
    Exit;
  end;
  if not IsActive(Id) then
  begin
    FLevels.AddOrSetValue(Id, Level);
    StartItem(Id, 0); // der Regler bestimmt das Einblenden
  end
  else
  begin
    FLevels.AddOrSetValue(Id, Level);
    ApplyLevel(Id);
  end;
end;

function TPCDEngine.ItemLevel(const Id: string): Double;
begin
  if not FLevels.TryGetValue(Id, Result) then
    Result := 1;
end;

procedure TPCDEngine.StartScene(const SceneId: string);
begin
  StartItem(SceneId);
end;

procedure TPCDEngine.StopScene(const SceneId: string);
begin
  StopItem(SceneId);
end;

{ --- Cuelisten --- }

function TPCDEngine.CueList(const Id: string): TCueList;
var
  Item: TShowItem;
begin
  Item := FProject.FindItem(Id);
  if Item is TCueList then
    Result := TCueList(Item)
  else
    Result := nil;
end;

function TPCDEngine.InCue(const ListId, ItemId: string): Boolean;
begin
  Result := (CueList(ListId) <> nil) and (CueIndex(ListId) >= 0) and
    HasId(CueList(ListId).Cues[CueIndex(ListId)].ItemIds, ItemId);
end;

procedure TPCDEngine.ReleaseCue(List: TCueList; Index, FadeMs: Integer; const Keep: TArray<string>);
var
  Id: string;
  Item: TShowItem;
  Release: Integer;
begin
  if (Index < 0) or (Index > High(List.Cues)) then
    Exit;
  for Id in List.Cues[Index].ItemIds do
  begin
    Item := FProject.FindItem(Id);
    if (Item = nil) or HasId(Keep, Id) then
      Continue;
    Release := FadeMs;
    SetStopTime(Id, FadeMs);
    if Release < 0 then
      Release := Item.ReleaseMs;
    FKernel.StopUnder(Id, Release);
  end;
end;

procedure TPCDEngine.CueJump(const ListId: string; Index: Integer);
var
  List: TCueList;
  Old, State: TCueState;
  Id: string;
  Fade: Integer;
begin
  List := CueList(ListId);
  if List = nil then
    raise EPCDError.Create(Tr('Die Cueliste ist nicht mehr vorhanden'));
  if (Index < 0) or (Index > High(List.Cues)) then
    raise EPCDError.CreateFmt(Tr('Die Cueliste "%s" hat noch keine Cues.'), [List.Name]);
  if not FCues.TryGetValue(ListId, Old) then
    Old.Index := -1;
  Fade := List.Cues[Index].FadeMs;
  Inc(FQuiet);
  FKernel.BeginUpdate;
  try
    for Id in List.Cues[Index].ItemIds do
      // Was schon läuft, läuft einfach weiter. Eine Datei, die im vorigen Cue zu Ende
      // gespielt wurde, beginnt nicht noch einmal
      if not FKernel.IsPlaying(Id) and not((Old.Index <> Index) and InRange(Old.Index, 0, High(List.Cues)) and
        HasId(List.Cues[Old.Index].ItemIds, Id) and (FProject.FindItem(Id) is TAudioScene)) then
        try
          StartItem(Id, Fade);
        except
          on EPCDError do; // z. B. leere Sequenz: der Rest des Cues zählt
        end;
    if Old.Index <> Index then
      ReleaseCue(List, Old.Index, Fade, List.Cues[Index].ItemIds);
  finally
    FKernel.EndUpdate;
    Dec(FQuiet);
  end;
  State.Index := Index;
  State.StartedMs := FKernel.Now;
  State.FollowAtMs := -1;
  if List.Cues[Index].FollowMs >= 0 then
    State.FollowAtMs := State.StartedMs + Max(MinStepMs, List.Cues[Index].FollowMs);
  FCues.AddOrSetValue(ListId, State);
end;

procedure TPCDEngine.CueGo(const ListId: string);
var
  List: TCueList;
  Next: Integer;
begin
  List := CueList(ListId);
  if List = nil then
    raise EPCDError.Create(Tr('Die Cueliste ist nicht mehr vorhanden'));
  Next := CueIndex(ListId) + 1;
  if Next > High(List.Cues) then
    if List.Wrap or (List.Cues = nil) then
      Next := 0
    else
      Exit; // der letzte Cue bleibt stehen
  CueJump(ListId, Next);
end;

procedure TPCDEngine.CueBack(const ListId: string);
begin
  if CueIndex(ListId) > 0 then
    CueJump(ListId, CueIndex(ListId) - 1);
end;

function TPCDEngine.CueIndex(const ListId: string): Integer;
var
  State: TCueState;
begin
  Result := -1;
  if FCues.TryGetValue(ListId, State) then
    Result := State.Index;
end;

function TPCDEngine.CueRemainingMs(const ListId: string): Double;
var
  State: TCueState;
begin
  Result := -1;
  if FCues.TryGetValue(ListId, State) and (State.FollowAtMs >= 0) then
    Result := Max(0, State.FollowAtMs - FKernel.Now);
end;

procedure TPCDEngine.Update;
var
  Id: string;
  State: TCueState;
begin
  if (FRuns.Count > 0) or (FEnding.Count > 0) then
    EndRuns;
  UpdateSchedules;
  if FCues.Count = 0 then
    Exit;
  for Id in FCues.Keys.ToArray do
    if FCues.TryGetValue(Id, State) and (State.FollowAtMs >= 0) and (FKernel.Now >= State.FollowAtMs) then
    begin
      State.FollowAtMs := -1; // am Ende der Liste nicht immer wieder versuchen
      FCues[Id] := State;
      CueGo(Id);
    end;
end;

{ --- Zeitleisten --- }

function TPCDEngine.AudioFile(const FileName: string): IAudioData;
begin
  Result := FAudio.Get(ResolveAudioFile(FileName, FProjectFolder));
end;

/// Eine Audioszene läuft wie eine Zeitleiste mit einem einzigen Musikblock
function TPCDEngine.AudioTimeline(Scene: TAudioScene; FadeMs: Integer): TTimeline;
var
  D: IAudioData;
  Track: TTrack;
  Clip: TClip;
begin
  if Scene.FileName = '' then
    raise EPCDError.CreateFmt(Tr('Der Audioszene "%s" ist noch keine Datei zugeordnet.'), [Scene.Name]);
  D := AudioFile(Scene.FileName);
  if D = nil then
    raise EPCDError.CreateFmt(Tr('Die Datei der Audioszene "%s" wurde nicht gefunden: %s'), [Scene.Name, Scene.FileName]);
  D.Data.WaitDuration;
  if D.Data.State = asFailed then
    raise EPCDError.CreateFmt('%s: %s', [ExtractFileName(Scene.FileName), D.Data.Error]);
  // Die Länge ist beim ersten Abspielen nur geschätzt, der Schluss soll trotzdem ganz zu hören sein
  Clip := TClip.Create(0, EnsureRange(Round(D.Data.DurationMs) + IfThen(D.Data.State = asLoading, 1000, 50),
    MinClipMs, MaxTimelineMs));
  Clip.FileName := Scene.FileName;
  Clip.Volume := Scene.Volume;
  Clip.FadeInMs := Min(IfThen(FadeMs >= 0, FadeMs, Scene.FadeMs), Clip.LengthMs);
  Track := TTrack.Create('', True);
  Track.Clips := [Clip];
  Result := TTimeline.Create;
  Result.ReleaseMs := Scene.ReleaseMs;
  Result.Tracks := [Track];
end;

function TPCDEngine.CreateRunPlayer(Run: TTimelineRun; Item: TShowItem): TKernelPlayer;
var
  T: TTimeline;
begin
  if Item is TTimeline then
    Exit(CreateTimelinePlayer(FProject, FPatch, TTimeline(Item), Run.Clock));
  T := AudioTimeline(TAudioScene(Item), Run.FadeMs);
  try
    Result := CreateTimelinePlayer(FProject, FPatch, T, Run.Clock);
  finally
    T.Free;
  end;
end;

/// Blendzeit beim Beenden; Zeitleisten behalten für die Musik ihre eigene
procedure TPCDEngine.SetStopTime(const Id: string; FadeMs: Integer);
var
  Run: TTimelineRun;
begin
  if (FadeMs >= 0) and FRuns.TryGetValue(Id, Run) and (FProject.FindItem(Id) is TAudioScene) then
    Run.StopMs := FadeMs;
end;

/// Der Regler einer Audioszene ist ihre Lautstärke
procedure TPCDEngine.ApplyLevel(const Id: string);
var
  Run: TTimelineRun;
begin
  FKernel.SetLevel(Id, ItemLevel(Id));
  if FRuns.TryGetValue(Id, Run) and (Run.Audio <> nil) and (FProject.FindItem(Id) is TAudioScene) then
    Run.Audio.Level := ItemLevel(Id);
end;

procedure TPCDEngine.ConfigureRun(Run: TTimelineRun; Item: TShowItem);
var
  Parts: TArray<TAudioPart>;
  P: TAudioPart;
  Track: TTrack;
  C: TClip;
  T: TTimeline;
begin
  if Item is TAudioScene then
  begin
    T := AudioTimeline(TAudioScene(Item), Run.FadeMs);
    P.Pan := TAudioScene(Item).Pan;
  end
  else
  begin
    T := TTimeline(Item);
    P.Pan := 0;
  end;
  try
    for Track in T.Tracks do
      if Track.Audio and not Track.Muted then
        for C in Track.Clips do
        begin
          P.Data := AudioFile(C.FileName);
          if P.Data = nil then
            Continue;
          P.StartMs := C.StartMs;
          P.LengthMs := C.LengthMs;
          P.OffsetMs := C.OffsetMs;
          P.FadeInMs := C.FadeInMs;
          P.FadeOutMs := C.FadeOutMs;
          P.Volume := C.Volume * Track.Volume * T.Volume;
          Parts := Parts + [P];
        end;
    if (Parts <> nil) and (Run.Audio = nil) then
      Run.Audio := TAudioPlayer.Create(Run.Clock, FAudioDevice);
    if Run.Audio <> nil then
      Run.Audio.SetParts(Parts);
    Run.Clock.HasAudio := Run.Audio <> nil;
    Run.Clock.LeadMs := FLightLead;
    if T.Timecode then
      Run.Clock.Follow(FTimecode, T.TimecodeOffsetMs)
    else
      Run.Clock.Follow(nil, 0);
    if T.LoopToMs > T.LoopFromMs then
      Run.Clock.SetLoop(T.Loop, T.LoopFromMs, T.LoopToMs, FKernel.Now)
    else
      Run.Clock.SetLoop(T.Loop, 0, T.LengthMs, FKernel.Now);
  finally
    if T <> Item then
      T.Free;
  end;
end;

procedure TPCDEngine.PlayTimeline(const Id: string; FromMs: Double);
var
  Item: TShowItem;
begin
  Item := FProject.FindItem(Id);
  if not(Item is TTimeline) then
    raise EPCDError.Create(Tr('Die Zeitleiste ist nicht mehr vorhanden'));
  StartRun(Item, FromMs, -1);
end;

procedure TPCDEngine.StartRun(Item: TShowItem; FromMs: Double; FadeMs: Integer);
var
  Run: TTimelineRun;
  Player: TKernelPlayer;
  Id: string;
begin
  Id := Item.Id;
  FKernel.BeginUpdate;
  try
    if FRuns.TryGetValue(Id, Run) and FKernel.IsPlaying(Id) then
    begin
      if FromMs >= 0 then
        Run.Clock.Seek(FromMs, FKernel.Now);
      Run.Clock.Play(FKernel.Now);
    end
    else
    begin
      EndRuns; // eine gerade beendete gleiche Zeitleiste blendet ihre Musik noch aus
      Run := TTimelineRun.Create;
      Run.FadeMs := FadeMs;
      try
        ConfigureRun(Run, Item);
        Player := CreateRunPlayer(Run, Item);
      except
        Run.Free; // z. B. fehlt die Datei einer Audioszene
        raise;
      end;
      FRuns.Add(Id, Run);
      Run.Clock.Seek(Max(0, FromMs), FKernel.Now);
      Run.Clock.Play(FKernel.Now);
      FKernel.StartPlayer(Id, Item.Name, Player, 0);
      if ItemLevel(Id) <= 0 then
        FLevels.Remove(Id);
      ApplyLevel(Id);
    end;
  finally
    FKernel.EndUpdate;
  end;
  if Run.Audio <> nil then
    Run.Audio.Wake;
end;

procedure TPCDEngine.PauseTimeline(const Id: string);
var
  Run: TTimelineRun;
begin
  if not FRuns.TryGetValue(Id, Run) then
    Exit;
  Run.Clock.Pause(FKernel.Now);
  if Run.Audio <> nil then
    Run.Audio.Wake;
end;

procedure TPCDEngine.SeekTimeline(const Id: string; PositionMs: Double);
var
  Run: TTimelineRun;
begin
  if not FRuns.TryGetValue(Id, Run) then
    Exit;
  Run.Clock.Seek(PositionMs, FKernel.Now);
  if Run.Audio <> nil then
    Run.Audio.Wake;
end;

function TPCDEngine.TimelinePosition(const Id: string): Double;
var
  Run: TTimelineRun;
begin
  Result := -1;
  if FRuns.TryGetValue(Id, Run) then
    Result := Max(0, Run.Clock.Position(FKernel.Now));
end;

function TPCDEngine.TimelineRunning(const Id: string): Boolean;
var
  Run: TTimelineRun;
begin
  Result := FRuns.TryGetValue(Id, Run) and Run.Clock.Running(FKernel.Now);
end;

function TPCDEngine.TimelinePlaying(const Id: string): Boolean;
var
  Run: TTimelineRun;
begin
  Result := FRuns.TryGetValue(Id, Run) and Run.Clock.Playing;
end;

function TPCDEngine.EndingCount: Integer;
begin
  Result := FEnding.Count;
end;

function TPCDEngine.TimelineError(const Id: string): string;
var
  Run: TTimelineRun;
begin
  Result := '';
  if FRuns.TryGetValue(Id, Run) and (Run.Audio <> nil) then
    Result := Run.Audio.Error;
end;

/// Räumt Zeitleisten auf, die zu Ende sind oder beendet wurden, gleich auf welchem Weg
procedure TPCDEngine.EndRuns;
var
  Id: string;
  Run: TTimelineRun;
  Item: TShowItem;
  I: Integer;
begin
  for Id in FRuns.Keys.ToArray do
    if not FKernel.IsPlaying(Id) then
    begin
      Run := FRuns[Id];
      if (Run.Audio <> nil) and Run.Clock.Playing then
      begin
        // Die Uhr läuft zum Ausblenden der Musik noch weiter
        Item := FProject.FindItem(Id);
        I := 300;
        if Item is TAudioScene then
          I := EnsureRange(IfThen(Run.StopMs >= 0, Run.StopMs, Item.ReleaseMs), 20, 3600000)
        else if Item <> nil then
          I := EnsureRange(Item.ReleaseMs, 50, 10000);
        Run.Audio.FadeOut(I);
        FEnding.Add(FRuns.ExtractPair(Id).Value);
      end
      else
        FRuns.Remove(Id);
    end;
  for I := FEnding.Count - 1 downto 0 do
    if FEnding[I].Audio.Done then
      FEnding.Delete(I);
end;

procedure TPCDEngine.SetAudioDevice(const Value: string);
var
  P: TPair<string, TTimelineRun>;
begin
  if FAudioDevice = Value then
    Exit;
  FAudioDevice := Value;
  for P in FRuns do
    if P.Value.Audio <> nil then
    begin
      FreeAndNil(P.Value.Audio);
      P.Value.Clock.Seek(P.Value.Clock.Position(FKernel.Now), FKernel.Now);
      if FProject.FindItem(P.Key) <> nil then
        try
          ConfigureRun(P.Value, FProject.FindItem(P.Key));
          ApplyLevel(P.Key);
        except
          on EPCDError do; // Datei inzwischen verschwunden: läuft ohne Ton zu Ende
        end;
    end;
end;

procedure TPCDEngine.SetLightLead(Value: Integer);
var
  Run: TTimelineRun;
begin
  FLightLead := EnsureRange(Value, -1000, 1000);
  for Run in FRuns.Values do
    Run.Clock.LeadMs := FLightLead;
end;

{ --- Zeitsteuerung --- }

function TPCDEngine.GetClock: TDateTime;
begin
  if Assigned(OnClock) then
    Result := OnClock()
  else
    Result := Now;
end;

procedure TPCDEngine.StartSchedule(S: TSchedule);
var
  At: TDateTime;
  Start: Boolean;
begin
  if FProject.FindItem(S.ItemId) = nil then
    raise EPCDError.Create(Tr('Wähle zuerst aus, was die Zeitsteuerung schalten soll.'));
  if not S.StartOn and not S.StopOn then
    raise EPCDError.Create(Tr('Stelle zuerst eine Zeit zum Starten oder Beenden ein.'));
  if not S.NextEvent(Clock, At, Start) then
    if S.Mode = smWeekly then
      raise EPCDError.Create(Tr('Wähle mindestens einen Wochentag aus.'))
    else
      raise EPCDError.Create(Tr('Die eingestellte Zeit ist schon vorbei.'));
  if not S.Enabled then
    FScheduleToggled := True;
  S.Enabled := True;
  FScheduleDirty := True;
  UpdateSchedules;
end;

/// Schaltet, was seit dem letzten Aufruf fällig war. Eine neu eingeschaltete oder geladene
/// Zeitsteuerung holt den Start nach, wenn sie gerade laufen müsste
procedure TPCDEngine.UpdateSchedules;
var
  Time, Last, At: TDateTime;
  Item: TShowItem;
  S: TSchedule;
  State: TScheduleState;
  Id: string;
  Known, Start, Any: Boolean;

  procedure Switch(AStart: Boolean);
  begin
    State.Error := '';
    State.Running := AStart;
    Inc(FQuiet); // gilt bei einer Aufnahme nicht als Bedienung von Hand
    try
      try
        if AStart then
        begin
          if not IsActive(State.ItemId) then
            StartItem(State.ItemId);
        end
        else if IsActive(State.ItemId) then
          StopItem(State.ItemId);
      except
        on E: EPCDError do
          State.Error := E.Message; // zum Beispiel eine leere Sequenz
      end;
    finally
      Dec(FQuiet);
    end;
  end;

begin
  Any := FSchedules.Count > 0;
  if not Any then
    for Item in FProject.Flows do
      if Item is TSchedule then
      begin
        Any := True;
        Break;
      end;
  if not Any then
    Exit;
  Time := Clock;
  // Einmal je Sekunde genügt; nach dem Zurückstellen der Uhr gilt die neue Zeit
  if not FScheduleDirty and (Time >= FScheduleAt) and (SecondsBetween(Time, FScheduleAt) < 1) then
    Exit;
  FScheduleDirty := False;
  Last := FScheduleAt;
  if Last > Time then
    Last := Time;
  FScheduleAt := Time;

  for Id in FSchedules.Keys.ToArray do
  begin
    Item := FProject.FindItem(Id);
    if (Item is TSchedule) and TSchedule(Item).Enabled then
      Continue;
    State := FSchedules[Id];
    FSchedules.Remove(Id);
    // Gelöscht oder ausgeschaltet. Was einmal startet und kein Ende hat, läuft weiter
    if State.Running and State.StopOn then
      Switch(False);
  end;

  for Item in FProject.Flows.ToArray do
  begin
    if not(Item is TSchedule) or not TSchedule(Item).Enabled then
      Continue;
    S := TSchedule(Item);
    Known := FSchedules.TryGetValue(S.Id, State);
    if not Known then
      State := Default(TScheduleState);
    if not Known or (State.Signature <> S.Signature) then
    begin
      if State.Running and ((State.ItemId <> S.ItemId) or (S.StopOn and not S.Inside(Time))) then
        Switch(False);
      State.Signature := S.Signature;
      State.ItemId := S.ItemId;
      State.StopOn := S.StopOn;
      if S.Inside(Time) and not State.Running and (FProject.FindItem(S.ItemId) <> nil) then
        Switch(True);
    end
    else if S.LastEvent(Time, At, Start) and (CompareDateTime(At, Last) > 0) and
      (FProject.FindItem(S.ItemId) <> nil) then
      Switch(Start);
    FSchedules.AddOrSetValue(S.Id, State);
  end;
end;

function TPCDEngine.ScheduleError(const Id: string): string;
var
  State: TScheduleState;
begin
  Result := '';
  if FSchedules.TryGetValue(Id, State) then
    Result := State.Error;
end;

function TPCDEngine.TakeScheduleToggled: Boolean;
begin
  Result := FScheduleToggled;
  FScheduleToggled := False;
end;

function TPCDEngine.SchedulePending: Boolean;
var
  Id: string;
begin
  Result := False;
  for Id in FSchedules.Keys do
    if IsActive(Id) then
      Exit(True);
end;

{ --- Takt --- }

procedure TPCDEngine.BeatChanged;
var
  B: TBeatSettings;
begin
  B := FProject.Beat;
  FKernel.SetStepped(B.Source <> bsInternal);
  if (FListener <> nil) and ((B.Source <> bsAudio) or (FListener.DeviceId <> FBeatDevice)) then
    FreeAndNil(FListener);
  if B.Source <> bsAudio then
    Exit;
  if FListener = nil then
    FListener := TBeatListener.Create(FBeatDevice, B, FKernel.BeatHit)
  else
    FListener.Configure(B);
end;

procedure TPCDEngine.SetBeatDevice(const Value: string);
begin
  if FBeatDevice = Value then
    Exit;
  FBeatDevice := Value;
  BeatChanged;
end;

procedure TPCDEngine.Tap;
var
  Now, Sum, T: Double;
begin
  if FProject.Beat.Source <> bsInternal then
  begin
    // Jeder Druck ist ein Schlag; bei Musik als Eingang füllt das eine Lücke
    FKernel.BeatHit;
    Exit;
  end;
  Now := FKernel.Now;
  if (FLastTap > 0) and (Now - FLastTap > 2500) then
    FTaps := nil // neue Messung nach einer Pause
  else if FLastTap > 0 then
  begin
    FTaps := FTaps + [Now - FLastTap];
    if Length(FTaps) > 8 then
      Delete(FTaps, 0, 1);
    Sum := 0;
    for T in FTaps do
      Sum := Sum + T;
    if Sum > 0 then
      FKernel.SetTempo(60000 * Length(FTaps) / Sum);
  end;
  FLastTap := Now;
  FKernel.SyncBeat;
end;

{ --- Direkte Bedienung --- }

function TPCDEngine.FindFunction(const FixtureId, Attribute: string; out F: TFixtureFunction): Boolean;
var
  Fixture: TFixture;
begin
  Fixture := FProject.FindFixture(FixtureId);
  Result := (Fixture <> nil) and Fixture.FixtureType.FindFunction(Attribute, F);
end;

/// Kanäle einer Funktion wie "strobe"; "strobe@3" meint nur die dritte Zelle
function TPCDEngine.FunctionParams(const FixtureId, Attribute: string; out F: TFixtureFunction): TArray<Integer>;
var
  I: Integer;
  Cell: string;
begin
  Result := nil;
  I := Attribute.LastIndexOf('@');
  if I < 0 then
    I := Attribute.Length;
  Cell := Attribute.Substring(I);
  if FindFunction(FixtureId, Attribute.Substring(0, I), F) then
    Result := FPatch.Find(FixtureId, F.ParamKey + Cell);
end;

function TPCDEngine.FindParams(const FixtureId, Attribute: string): TArray<Integer>;
var
  F: TFixtureFunction;
begin
  Result := FPatch.Find(FixtureId, Attribute);
  if Result = nil then
    Result := FunctionParams(FixtureId, Attribute, F);
end;

procedure TPCDEngine.SetAttribute(const FixtureId, Attribute: string; Value: Double;
  FadeMs: Integer);
var
  Targets: TArray<TKernelTarget>;
  Params: TArray<Integer>;
  T: TKernelTarget;
  Current: Double;
  Param: Integer;
  F: TFixtureFunction;
begin
  Params := FPatch.Find(FixtureId, Attribute);
  if Params = nil then
  begin
    Params := FunctionParams(FixtureId, Attribute, F);
    if Params <> nil then
    begin
      Current := FKernel.GetSteadyValues[Params[0]];
      // Gerade erst Eingestelltes zeigt der Kernel erst im nächsten Schritt
      for T in FKernel.GetDirect do
        if T.Param = Params[0] then
          Current := T.Value;
      Value := F.ToParam(Value, Current);
    end;
  end;
  for Param in Params do
    Targets := Targets + [TKernelTarget.Create(Param, Value, FadeMs)];
  if Targets <> nil then
    FKernel.SetDirect(Targets);
end;

function TPCDEngine.GetAttribute(const FixtureId, Attribute: string): Double;
var
  Params: TArray<Integer>;
  F: TFixtureFunction;
begin
  Params := FPatch.Find(FixtureId, Attribute);
  // Ohne relative Bewegungen, sonst würden Bedienelemente mitzappeln
  if Params <> nil then
    Exit(FKernel.GetSteadyValues[Params[0]]);
  Result := -1;
  Params := FunctionParams(FixtureId, Attribute, F);
  if Params <> nil then
    Result := F.FromParam(FKernel.GetSteadyValues[Params[0]]);
end;

procedure TPCDEngine.ReplaceFixtureType(const OldKey: string; NewType: TFixtureType);
var
  Old: TFixtureType;
  F: TFixture;
  C: TFixtureChannel;
  Ids: TArray<string>;
  Keys: TDictionary<string, string>;
begin
  Old := FProject.FindFixtureType(OldKey);
  if Old = nil then
    raise EPCDError.Create(Tr('Das Projekt enthält diesen Gerätetyp nicht mehr.'));
  if not SameText(OldKey, NewType.Key) and (FProject.FindFixtureType(NewType.Key) <> nil) then
    raise EPCDError.Create(Tr('Das Projekt enthält schon einen Gerätetyp mit diesem Namen.'));
  Keys := TDictionary<string, string>.Create;
  try
    for C in NewType.Channels do
      if C.OldKey <> '' then
        Keys.AddOrSetValue(C.OldKey.ToLower, C.Key);
    // Der virtuelle Dimmer hat keinen Kanal
    if not Keys.ContainsKey('dimmer') then
      Keys.Add('dimmer', 'dimmer');
    for F in FProject.Fixtures do
      if F.FixtureType = Old then
      begin
        F.FixtureType := NewType;
        Ids := Ids + [F.Id];
      end;
    FProject.RenameAttributes(Ids, Keys);
    FProject.FixtureTypes.Remove(Old);
    FProject.FixtureTypes.Add(NewType);
  finally
    Keys.Free;
  end;
end;

end.
