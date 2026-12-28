unit PCD.Kernel;

{ Der Dimmerkernel von PC_DIMMER 6.

  Grundidee: Jede laufende Szene, jeder Effekt und die direkte Bedienung ist ein
  eigenes "Playback". Die Playbacks liegen übereinander wie Ebenen in einer
  Bildbearbeitung. In jedem Zeitschritt wird von unten nach oben gemischt:

    Grundwert -> Playback 1 -> Playback 2 -> ... -> direkte Bedienung

  Wird ein Playback beendet, blendet es auf das zurück, was darunter liegt.
  Die Werte sind durchgehend Fließkommazahlen von 0 bis 1. Dimmer, Grandmaster
  und Dimmkurven wirken erst bei der Ausgabe.

  Der Kernel kennt weder Fenster noch Projekte noch Ausgabegeräte. Alle
  öffentlichen Methoden dürfen aus jedem Thread aufgerufen werden. }

interface

uses
  System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  PCD.Types, PCD.Curves;

const
  PriorityNormal = 100;
  PriorityProgrammer = 1000;
  PriorityOnTop = 2000; // relative Bewegungen wirken auch auf die direkte Bedienung
  ProgrammerId = 'programmer';

type
  /// Eine steuerbare Eigenschaft eines Geräts
  TParamInfo = record
    Universe: Integer;    // -1 = virtuell, wird nicht direkt ausgegeben
    Address: Integer;     // 0-basiert
    FineAddress: Integer; // -1 = 8 Bit
    Default: Single;
    MinValue, MaxValue: Single;
    Snap: Boolean;        // springt statt zu überblenden (Gobos, Farbräder)
    Invert: Boolean;
    IsIntensity: Boolean; // Grandmaster, Blackout und Dimmkurve wirken hier
    IntensityParam: Integer; // Farben ohne echten Dimmer: Index des virtuellen Dimmers
    /// Regelbereich auf dem Kanal: Ausgabewert bei 0 und bei 1
    OutLow, OutHigh: Single;
    OutZero: Single;      // Ausgabe bei genau 0, -1 = OutLow
    /// Virtueller Kanal, der bei einem Wert über 0 anstelle des Regelbereichs gilt
    ExtraParam: Integer;
    /// Kalibrierte Pan- und Tilt-Kanäle: der jeweils andere Kanal, -1 = nicht kalibriert
    AimPartner: Integer;
    AimIsTilt: Boolean;
    AimArea: TCalibration;
    /// Pan und Tilt eines Bewegtscheinwerfers; gilt über 0..1 hinaus, soweit AimExtra es zulässt
    IsAim: Boolean;
    AimExtra: Double;
    Curve: TDimmerCurve;
    class function Create: TParamInfo; static;
  end;

  TKernelTarget = record
    Param: Integer;
    Value: Single;
    FadeMs: Integer;
    DelayMs: Integer;
    constructor Create(AParam: Integer; AValue: Single; AFadeMs: Integer = 0;
      ADelayMs: Integer = 0);
  end;

  TPlaybackMode = (
    pmLatest,   // der zuletzt gestartete Wert gewinnt
    pmHighest); // bei Dimmern gewinnt der höchste Wert

  TPlaybackOptions = record
    Priority: Integer;
    Mode: TPlaybackMode;
    /// Nicht mehr enthaltene Kanäle ausblenden statt stehen lassen
    ReleaseOthers: Boolean;
    ReleaseMs: Integer;
    /// Beenden, sobald neuere Playbacks alle Werte vollständig überdecken
    AutoStop: Boolean;
    /// Ein laufendes Playback bleibt an seiner Stelle statt nach oben zu kommen
    KeepOrder: Boolean;
    class function Default: TPlaybackOptions; static;
  end;

  /// Zustand für Rückmeldungen (Kontrollpanel, Stream Deck, Weboberfläche)
  TPlaybackInfo = record
    Id: string;
    Name: string;
    Level: Single;
    Progress: Single; // 0..1 des laufenden Übergangs
    Releasing: Boolean;
    Step: Integer;    // aktueller Schritt eines Ablaufs, sonst -1
  end;

  TManualState = (
    msNone,
    msManual,    // von Hand eingestellt, darunter läuft nichts
    msBlocking); // darunter läuft etwas, das deshalb nicht zu sehen ist

  TKernelStats = record
    TickCount: Int64;
    LastTickMs, MaxTickMs: Double;
    /// Größter Abstand zwischen zwei Schritten seit dem letzten ResetStats
    MaxIntervalMs: Double;
  end;

  TMixValue = record
    Param: Integer;
    Value, Weight: Single;
  end;

  TFrameEvent = procedure(const Frame: TDmxFrame) of object;

  TKernel = class;

  /// Ein Ablauf, der im Takt des Kernels weiterläuft (Sequenz, Bewegung). Alle
  /// Methoden laufen im Kernel-Thread unter dessen Sperre und dürfen nur eigene
  /// Daten benutzen, nie das Projekt.
  TKernelPlayer = class
  private
    FKernel: TKernel;
    FPlayback: TObject;
    FHosted: Boolean; // läuft in einem TKernelLayer mit dessen Takt
    FHostBeat, FHostBpm: Double;
    function GetBeat: Double;
    function GetBpm: Double;
  protected
    /// Blendet auf neue Werte über, alle übrigen werden losgelassen
    procedure Show(const Targets: TArray<TKernelTarget>; AFadeOutMs: Integer; AtMs: Double);
    /// Ändert einen gezeigten Wert sofort, ohne die laufende Ein- oder Ausblendung zu stören
    procedure SetLive(Param: Integer; Value: Single);
    /// Ersetzt alles Gezeigte durch fertig gemischte Werte. Offsets sind Bewegungen
    /// (-1..1), die zum Ergebnis aller Ebenen addiert werden.
    procedure ShowMix(const Values, Offsets: TArray<TMixValue>);
    function ParamCount: Integer;
    /// Der Kanal springt statt zu überblenden
    function IsSnap(Param: Integer): Boolean;
    property Kernel: TKernel read FKernel;
    /// Schläge des Takts, dem dieser Ablauf folgt
    property Beat: Double read GetBeat;
    property Bpm: Double read GetBpm;
    /// Der Schlag, zu dem ein jetzt beginnender Ablauf gehört
    function BeatStart: Double;
  public
    /// Werte (-1..1) werden zum Ergebnis darunter addiert
    Relative: Boolean;
    /// Läuft weiter, auch wenn neuere Elemente alles überdecken
    KeepRunning: Boolean;
    ReleaseMs: Integer;
    /// Alle Kanäle, die der Ablauf irgendwann benutzt
    Footprint: TArray<Integer>;
    procedure Start(Now: Double); virtual; abstract;
    /// False = Ablauf ist zu Ende
    function Step(Now: Double): Boolean; virtual; abstract;
    /// Nach einer Änderung am Ablauf an derselben Stelle weitermachen
    procedure TakeOver(Old: TKernelPlayer; Now: Double); virtual;
    function Position: Integer; virtual;
  end;

  TKernel = class
  private type
    TEntry = record
      Param: Integer;
      FromValue, ToValue, Value: Single;
      FromWeight, ToWeight, Weight: Single;
      StartMs, DurationMs: Double;
      Active: Boolean; // Übergang läuft noch (oder wartet auf seine Verzögerung)
    end;

    TPlayback = class
      Id, Name: string;
      Priority: Integer;
      Order: Int64;
      Level: Single;
      Mode: TPlaybackMode;
      AutoStop, Releasing, Relative: Boolean;
      Player: TKernelPlayer; // oder nil
      Entries: TArray<TEntry>;
      Count: Integer;
      Index: TDictionary<Integer, Integer>; // Param -> Position in Entries
      constructor Create;
      destructor Destroy; override;
      function Advance(Now: Double): Boolean;
      procedure RemoveFinished;
      procedure Reindex;
      procedure SetExact(const Values: TArray<TMixValue>);
    end;

    TKernelThread = class(TThread)
    private
      FKernel: TKernel;
      FStop: TEvent;
    protected
      procedure Execute; override;
      procedure TerminatedSet; override;
    public
      constructor Create(Kernel: TKernel);
      destructor Destroy; override;
    end;
  private
    FLock: TCriticalSection;
    FThread: TKernelThread;
    FParams: TArray<TParamInfo>;
    FVirtualDimmers: TArray<Integer>;
    FAims: TArray<Integer>; // Pan- und Tilt-Kanäle von Bewegtscheinwerfern
    FValues: TArray<Single>;    // gemischte Werte vor Dimmer und Kurve
    FSteady: TArray<Single>;    // dasselbe ohne relative Bewegungen
    FIntensity: TArray<Single>; // fertiger Faktor der virtuellen Dimmer
    FCovered: TArray<Integer>;  // Merker für überdeckte Kanäle
    FHidden: TArray<Integer>;   // dasselbe, auch durch Abläufe überdeckt
    FCoverStamp: Integer;
    FFrame: TDmxFrame;
    FPlaybacks: TObjectList<TPlayback>;
    FOrder: Int64;
    FGrandMaster: Single;
    FBlackout: Boolean;
    FDirty: Boolean;
    FForced: TArray<TKernelTarget>;
    FProbe: TBytes;
    FProbeUniverse, FProbeAddress: Integer;
    FNow: Double;
    FLastTick: Double;
    FBpm, FBeat: Double;
    FStepped: Boolean;
    FLastHit: Double;
    FGaps: TArray<Double>; // Abstände der letzten Schläge
    FStats: TKernelStats;
    FIntervalMs: Integer;
    FOnFrame: TFrameEvent;
    function FindPlayback(const Id: string): TPlayback;
    procedure InsertSorted(P: TPlayback);
    procedure SetEntry(P: TPlayback; const T: TKernelTarget; Now: Double);
    procedure SetTargets(P: TPlayback; const Targets: TArray<TKernelTarget>;
      ReleaseOthers: Boolean; ReleaseMs: Integer; Now: Double);
    function PlaybackOnTop(const Id: string; Priority, FadeMs: Integer; Now: Double): TPlayback;
    procedure StepPlayers(Now: Double);
    function GetNow: Double;
    procedure Rebase(P: TPlayback; FadeMs: Integer; Now: Double);
    procedure ReleaseEntry(var E: TEntry; FadeMs: Integer; Now: Double);
    procedure ReleasePlayback(P: TPlayback; FadeMs: Integer; Now: Double);
    procedure Mix;
    procedure StopCovered;
    procedure Render;
    function ClockMs: Double;
    function GetGrandMaster: Single;
    procedure SetGrandMaster(Value: Single);
    function GetBlackout: Boolean;
    procedure SetBlackout(Value: Boolean);
    function GetRunning: Boolean;
  public
    constructor Create;
    destructor Destroy; override;

    /// Setzt die Geräteliste. OldToNew ordnet bisherigen Kanälen ihre neue Nummer
    /// zu (-1 = entfällt), laufende Playbacks bleiben so erhalten. Ohne Zuordnung
    /// werden alle Playbacks beendet.
    procedure SetPatch(const Params: TArray<TParamInfo>; UniverseCount: Integer;
      const OldToNew: TArray<Integer> = nil);

    /// Startet ein Playback oder überblendet ein laufendes auf neue Werte
    procedure Play(const Id, Name: string; const Targets: TArray<TKernelTarget>;
      const Options: TPlaybackOptions);
    /// Startet einen Ablauf (von vorn, falls er schon läuft). Er gehört danach dem Kernel.
    procedure StartPlayer(const Id, Name: string; Player: TKernelPlayer; FadeMs: Integer);
    /// Tauscht einen laufenden Ablauf gegen seine geänderte Fassung
    procedure ReplacePlayer(const Id, Name: string; Player: TKernelPlayer);
    procedure Stop(const Id: string; FadeMs: Integer);
    /// Beendet ein Playback, das gerade von einem neueren abgelöst wird
    procedure StopUnder(const Id: string; FadeMs: Integer);
    procedure StopAll(FadeMs: Integer);
    /// Intensität eines laufenden Playbacks (Submaster), 0..1
    procedure SetLevel(const Id: string; Level: Single);
    function IsPlaying(const Id: string): Boolean;
    function GetPlaybacks: TArray<TPlaybackInfo>;

    /// Direkte Bedienung, hat Vorrang vor allen Szenen
    procedure SetDirect(const Targets: TArray<TKernelTarget>);
    procedure ReleaseDirect(const Params: TArray<Integer>; FadeMs: Integer);
    procedure ClearDirect(FadeMs: Integer);
    /// Zielwerte der direkten Bedienung (ohne gerade ausblendende)
    function GetDirect: TArray<TKernelTarget>;

    /// Je Kanal: von Hand eingestellt? Und hält das gerade etwas Laufendes auf?
    /// Was ExceptId zeigt, zählt nicht als aufgehalten (die Szene, die gerade bearbeitet wird).
    function GetManual(const ExceptId: string = ''): TArray<TManualState>;

    /// Aktuelle Werte für die Anzeige (vor Grandmaster und Dimmkurve)
    function GetValues: TArray<Single>;
    /// Wie GetValues, aber ohne relative Bewegungen
    function GetSteadyValues: TArray<Single>;
    function GetFrame: TDmxFrame;

    /// Führt einen Zeitschritt aus. Wird vom Kernel-Thread aufgerufen; ohne
    /// Thread (Tests) mit eigener Zeitbasis.
    procedure Tick(NowMs: Double);

    /// Mehrere Änderungen ohne Zeitschritt dazwischen
    procedure BeginUpdate;
    procedure EndUpdate;

    /// Gibt Rohwerte ab einer DMX-Adresse aus, unabhängig von Geräten und Szenen
    /// (Test im Geräteeditor). Leere Werte beenden das.
    procedure SetProbe(Universe, Address: Integer; const Values: TBytes);
    /// Hält Kanäle auf diesen Werten fest, gleich was gerade läuft, und ohne
    /// Kalibrierung. Leer beendet das; danach gilt wieder, was darunter lief.
    procedure SetForced(const Targets: TArray<TKernelTarget>);

    /// Gemeinsamer Takt für Sequenzen und Effekte
    procedure SetTempo(Bpm: Double);
    /// Legt den nächsten Schlag auf jetzt
    procedure SyncBeat;
    /// Schaltet um: Jeder Schlag kommt von außen (BeatHit) statt aus dem Tempo
    procedure SetStepped(Value: Boolean);
    /// Ein Schlag von Hand oder von der Musik. Bis zum nächsten läuft der Takt im
    /// zuletzt gemessenen Tempo weiter, aber nie über den nächsten Schlag hinaus
    procedure BeatHit;
    /// Zählt fortlaufend Schläge, mit Nachkommastellen
    property Beat: Double read FBeat;
    property Bpm: Double read FBpm;

    procedure Start(IntervalMs: Integer = 25);
    procedure Shutdown;
    function GetStats: TKernelStats;
    procedure ResetStats;

    /// Zeitbasis in Millisekunden
    property Now: Double read GetNow;
    property Running: Boolean read GetRunning;
    property GrandMaster: Single read GetGrandMaster write SetGrandMaster;
    property Blackout: Boolean read GetBlackout write SetBlackout;
    /// Wird nach jedem Schritt im Kernel-Thread aufgerufen und muss schnell
    /// zurückkehren. Vor Start zuweisen.
    property OnFrame: TFrameEvent read FOnFrame write FOnFrame;
  end;

  /// Lässt einen Ablauf innerhalb eines anderen laufen, mit dessen Zeit und Takt.
  /// Damit kann eine Zeitleiste Sequenzen und Effekte an jeder Stelle zeigen.
  TKernelLayer = class
  private
    FHost, FPlayer: TKernelPlayer;
    FPlayback: TKernel.TPlayback;
    FAt: Double;
    FStarted, FEnded: Boolean;
    function GetCount: Integer;
    function GetEntry(Index: Integer): TMixValue;
  public
    /// Übernimmt den Ablauf
    constructor Create(Host, Player: TKernelPlayer);
    destructor Destroy; override;
    /// Stellt den Zustand zur Zeit AtMs her, wenn der Ablauf bei StartMs begonnen hat
    procedure Show(StartMs, AtMs: Double; const BeatAt: TFunc<Double, Double>; Bpm: Double);
    procedure Reset;
    property Player: TKernelPlayer read FPlayer;
    property Count: Integer read GetCount;
    property Entries[Index: Integer]: TMixValue read GetEntry; default;
  end;

implementation

uses
  PCD.Lang, Winapi.Windows, System.Math, System.Diagnostics;

const
  /// Endung der Ebene, in der die Bewegungen einer Zeitleiste liegen
  OffsetMark = '#+';
  CREATE_WAITABLE_TIMER_HIGH_RESOLUTION = 2;
  TIMER_ALL_ACCESS = $1F0003;

function CreateWaitableTimerExW(Attributes: Pointer; Name: PWideChar; Flags,
  Access: DWORD): THandle; stdcall; external kernel32;

{ TParamInfo }

class function TParamInfo.Create: TParamInfo;
begin
  Result.Universe := -1;
  Result.Address := -1;
  Result.FineAddress := -1;
  Result.Default := 0;
  Result.MinValue := 0;
  Result.MaxValue := 1;
  Result.Snap := False;
  Result.Invert := False;
  Result.IsIntensity := False;
  Result.IntensityParam := -1;
  Result.OutLow := 0;
  Result.OutHigh := 1;
  Result.OutZero := -1;
  Result.ExtraParam := -1;
  Result.AimPartner := -1;
  Result.AimIsTilt := False;
  Result.AimArea := TCalibration.Whole;
  Result.IsAim := False;
  Result.AimExtra := 0;
  Result.Curve := dcLinear;
end;

{ TKernelTarget }

constructor TKernelTarget.Create(AParam: Integer; AValue: Single; AFadeMs, ADelayMs: Integer);
begin
  Param := AParam;
  Value := AValue;
  FadeMs := AFadeMs;
  DelayMs := ADelayMs;
end;

{ TPlaybackOptions }

class function TPlaybackOptions.Default: TPlaybackOptions;
begin
  Result.Priority := PriorityNormal;
  Result.Mode := pmLatest;
  Result.ReleaseOthers := True;
  Result.ReleaseMs := 0;
  Result.AutoStop := True;
  Result.KeepOrder := False;
end;

{ TKernelPlayer }

procedure TKernelPlayer.TakeOver(Old: TKernelPlayer; Now: Double);
begin
  Start(Now);
end;

function TKernelPlayer.GetBeat: Double;
begin
  if FHosted then
    Result := FHostBeat
  else
    Result := FKernel.FBeat;
end;

function TKernelPlayer.BeatStart: Double;
begin
  // Kurz vor dem nächsten Schlag gestartet: schon zu diesem zählen. Kommt der Schlag von
  // außen, wartet der Takt oft knapp davor, dann soll genau dieser Schlag weiterschalten
  if FKernel.FStepped and (Beat = FKernel.FBeat) then
    Result := Floor(Beat)
  else
    Result := Floor(Beat + 0.25);
end;

function TKernelPlayer.GetBpm: Double;
begin
  if FHosted then
    Result := FHostBpm
  else
    Result := FKernel.FBpm;
end;

function TKernelPlayer.ParamCount: Integer;
begin
  Result := Length(FKernel.FParams);
end;

function TKernelPlayer.IsSnap(Param: Integer): Boolean;
begin
  Result := FKernel.FParams[Param].Snap;
end;

procedure TKernelPlayer.ShowMix(const Values, Offsets: TArray<TMixValue>);
var
  P, Extra: TKernel.TPlayback;
begin
  P := TKernel.TPlayback(FPlayback);
  P.SetExact(Values);
  Extra := FKernel.FindPlayback(P.Id + OffsetMark);
  if (Extra = nil) and (Offsets <> nil) then
  begin
    Extra := TKernel.TPlayback.Create;
    Extra.Id := P.Id + OffsetMark;
    Extra.Priority := PriorityOnTop;
    Extra.Relative := True;
    FKernel.InsertSorted(Extra); // landet hinter allen Abläufen, stört also StepPlayers nicht
  end;
  if Extra <> nil then
  begin
    Extra.Releasing := False;
    Extra.Level := P.Level;
    Extra.SetExact(Offsets);
  end;
  FKernel.FDirty := True;
end;

function TKernelPlayer.Position: Integer;
begin
  Result := -1;
end;

procedure TKernelPlayer.Show(const Targets: TArray<TKernelTarget>; AFadeOutMs: Integer; AtMs: Double);
begin
  FKernel.SetTargets(TKernel.TPlayback(FPlayback), Targets, True, AFadeOutMs, AtMs);
  FKernel.FDirty := True;
end;

procedure TKernelPlayer.SetLive(Param: Integer; Value: Single);
var
  I: Integer;
  P: TKernel.TPlayback;
begin
  P := TKernel.TPlayback(FPlayback);
  if not P.Index.TryGetValue(Param, I) then
    Exit;
  P.Entries[I].FromValue := Value;
  P.Entries[I].ToValue := Value;
  P.Entries[I].Value := Value;
  FKernel.FDirty := True;
end;

{ TKernel.TPlayback }

constructor TKernel.TPlayback.Create;
begin
  inherited;
  Level := 1;
  Index := TDictionary<Integer, Integer>.Create;
end;

destructor TKernel.TPlayback.Destroy;
begin
  Player.Free;
  Index.Free;
  inherited;
end;

function TKernel.TPlayback.Advance(Now: Double): Boolean;
var
  I: Integer;
  E: ^TEntry;
  P: Single;
begin
  Result := False;
  for I := 0 to Count - 1 do
  begin
    E := @Entries[I];
    if not E.Active then
      Continue;
    if Now < E.StartMs then
      Continue; // Verzögerung läuft noch
    Result := True;
    if Now >= E.StartMs + E.DurationMs then
    begin
      E.Value := E.ToValue;
      E.Weight := E.ToWeight;
      E.Active := False;
    end
    else
    begin
      P := (Now - E.StartMs) / E.DurationMs;
      E.Value := E.FromValue + (E.ToValue - E.FromValue) * P;
      E.Weight := E.FromWeight + (E.ToWeight - E.FromWeight) * P;
    end;
  end;
end;

procedure TKernel.TPlayback.RemoveFinished;
var
  I, N: Integer;
begin
  N := 0;
  for I := 0 to Count - 1 do
    if Entries[I].Active or (Entries[I].ToWeight > 0) then
    begin
      if N <> I then
        Entries[N] := Entries[I];
      Inc(N);
    end;
  if N <> Count then
  begin
    Count := N;
    Reindex;
  end;
end;

procedure TKernel.TPlayback.SetExact(const Values: TArray<TMixValue>);
var
  I: Integer;
  Same: Boolean;
  E: ^TEntry;
begin
  Same := Count = Length(Values);
  if Length(Values) > Length(Entries) then
    SetLength(Entries, Length(Values));
  for I := 0 to High(Values) do
  begin
    E := @Entries[I];
    Same := Same and (E.Param = Values[I].Param);
    E.Param := Values[I].Param;
    E.FromValue := Values[I].Value;
    E.ToValue := Values[I].Value;
    E.Value := Values[I].Value;
    E.FromWeight := Values[I].Weight;
    E.ToWeight := Values[I].Weight;
    E.Weight := Values[I].Weight;
    E.StartMs := 0;
    E.DurationMs := 0;
    E.Active := False;
  end;
  Count := Length(Values);
  if not Same then
    Reindex;
end;

procedure TKernel.TPlayback.Reindex;
var
  I: Integer;
begin
  Index.Clear;
  for I := 0 to Count - 1 do
    Index.Add(Entries[I].Param, I);
end;

{ TKernel.TKernelThread }

constructor TKernel.TKernelThread.Create(Kernel: TKernel);
begin
  FKernel := Kernel;
  FStop := TEvent.Create(nil, True, False, '');
  inherited Create(False);
end;

destructor TKernel.TKernelThread.Destroy;
begin
  inherited; // beendet den Thread und wartet
  FStop.Free;
end;

procedure TKernel.TKernelThread.TerminatedSet;
begin
  inherited;
  FStop.SetEvent;
end;

procedure TKernel.TKernelThread.Execute;
var
  Timer: THandle;
  Due: Int64;
  Handles: array [0 .. 1] of THandle;
begin
  NameThreadForDebugging('PCD Kernel');
  Priority := tpTimeCritical;
  Timer := CreateWaitableTimerExW(nil, nil, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS);
  if Timer = 0 then
    Timer := CreateWaitableTimer(nil, False, nil);
  if Timer = 0 then
    RaiseLastOSError;
  try
    Due := -1;
    if not SetWaitableTimer(Timer, Due, FKernel.FIntervalMs, nil, nil, False) then
      RaiseLastOSError;
    Handles[0] := FStop.Handle;
    Handles[1] := Timer;
    while not Terminated do
    begin
      if WaitForMultipleObjects(2, @Handles, False, INFINITE) <> WAIT_OBJECT_0 + 1 then
        Break;
      FKernel.Tick(FKernel.ClockMs);
    end;
  finally
    CloseHandle(Timer);
  end;
end;

{ TKernel }

constructor TKernel.Create;
begin
  inherited;
  FLock := TCriticalSection.Create;
  FPlaybacks := TObjectList<TPlayback>.Create(True);
  FGrandMaster := 1;
  FLastTick := -1;
  FIntervalMs := 25;
  FBpm := 120;
end;

destructor TKernel.Destroy;
begin
  Shutdown;
  FPlaybacks.Free;
  FLock.Free;
  inherited;
end;

function TKernel.ClockMs: Double;
begin
  Result := TStopwatch.GetTimeStamp * (1000 / TStopwatch.Frequency);
end;

procedure TKernel.SetPatch(const Params: TArray<TParamInfo>; UniverseCount: Integer;
  const OldToNew: TArray<Integer>);
var
  P: TPlayback;
  I, K, N, Target: Integer;
begin
  for I := 0 to High(Params) do
    if (Params[I].Universe >= UniverseCount) or
      ((Params[I].Universe >= 0) and ((Params[I].Address < 0) or
      (Params[I].Address >= UniverseSize) or (Params[I].FineAddress >= UniverseSize))) or
      (Params[I].IntensityParam > High(Params)) or (Params[I].AimPartner > High(Params)) then
      raise EPCDError.CreateFmt(Tr('Kanal %d liegt außerhalb des DMX-Bereichs'), [I]);

  FLock.Enter;
  try
    if (OldToNew = nil) and (Length(FParams) > 0) then
      FPlaybacks.Clear
    else
      for I := FPlaybacks.Count - 1 downto 0 do
      begin
        P := FPlaybacks[I];
        N := 0;
        for K := 0 to P.Count - 1 do
        begin
          Target := -1;
          if P.Entries[K].Param <= High(OldToNew) then
            Target := OldToNew[P.Entries[K].Param];
          if (Target < 0) or (Target > High(Params)) then
            Continue;
          P.Entries[N] := P.Entries[K];
          P.Entries[N].Param := Target;
          Inc(N);
        end;
        P.Count := N;
        if (N = 0) and (P.Player = nil) then
          FPlaybacks.Delete(I)
        else
          P.Reindex;
      end;

    FParams := Copy(Params);
    FValues := nil;
    FIntensity := nil;
    FCovered := nil;
    FHidden := nil;
    FSteady := nil;
    SetLength(FValues, Length(Params));
    SetLength(FIntensity, Length(Params));
    SetLength(FCovered, Length(Params));
    SetLength(FHidden, Length(Params));
    SetLength(FSteady, Length(Params));
    FVirtualDimmers := nil;
    FAims := nil;
    for I := 0 to High(Params) do
    begin
      if Params[I].IsAim then
        FAims := FAims + [I];
      FValues[I] := Params[I].Default;
      FSteady[I] := Params[I].Default;
      if (Params[I].Universe < 0) and Params[I].IsIntensity then
        FVirtualDimmers := FVirtualDimmers + [I];
    end;
    FForced := nil; // die Kanalnummern gelten nicht mehr
    FFrame := nil;
    SetLength(FFrame, UniverseCount);
    FDirty := True;
  finally
    FLock.Leave;
  end;
end;

function TKernel.FindPlayback(const Id: string): TPlayback;
begin
  for Result in FPlaybacks do
    if Result.Id = Id then
      Exit;
  Result := nil;
end;

procedure TKernel.InsertSorted(P: TPlayback);
var
  I: Integer;
begin
  Inc(FOrder);
  P.Order := FOrder;
  I := FPlaybacks.Count;
  while (I > 0) and (FPlaybacks[I - 1].Priority > P.Priority) do
    Dec(I);
  FPlaybacks.Insert(I, P);
end;

procedure TKernel.SetEntry(P: TPlayback; const T: TKernelTarget; Now: Double);
var
  I: Integer;
  E: ^TEntry;
  Value: Single;
begin
  if (T.Param < 0) or (T.Param > High(FParams)) then
    Exit;
  if P.Relative then
    Value := EnsureRange(T.Value, -1, 1)
  else if FParams[T.Param].IsAim then
    Value := ClampAim(T.Value)
  else
    Value := Clamp01(T.Value);
  if not P.Index.TryGetValue(T.Param, I) then
  begin
    I := P.Count;
    if I = Length(P.Entries) then
      SetLength(P.Entries, Max(16, I * 2));
    Inc(P.Count);
    P.Index.Add(T.Param, I);
    E := @P.Entries[I];
    E.Param := T.Param;
    E.Value := Value; // neuer Kanal: nur die Deckkraft wird eingeblendet
    E.Weight := 0;
  end
  else
    E := @P.Entries[I];
  E.FromValue := E.Value;
  E.ToValue := Value;
  E.FromWeight := E.Weight;
  E.ToWeight := 1;
  E.StartMs := Now + Max(0, T.DelayMs);
  // Eigenschaften ohne Überblendung springen sofort nach der Verzögerung
  if FParams[T.Param].Snap then
    E.DurationMs := 0
  else
    E.DurationMs := Max(0, T.FadeMs);
  E.Active := True;
end;

procedure TKernel.Rebase(P: TPlayback; FadeMs: Integer; Now: Double);
var
  I: Integer;
  E: ^TEntry;
begin
  // Lag das Playback unter anderen, wäre es nach dem Umsortieren schlagartig
  // sichtbar. Deshalb vom gerade sichtbaren Wert aus weiterblenden.
  if P.Level < 1 then
    Exit;
  for I := 0 to P.Count - 1 do
  begin
    E := @P.Entries[I];
    if FParams[E.Param].Snap or ((P.Mode = pmHighest) and FParams[E.Param].IsIntensity) then
      Continue;
    E.Value := FSteady[E.Param];
    E.Weight := 1;
    E.FromValue := E.Value;
    E.FromWeight := 1;
    E.StartMs := Now;
    E.DurationMs := FadeMs;
    E.Active := True;
  end;
end;

procedure TKernel.ReleaseEntry(var E: TEntry; FadeMs: Integer; Now: Double);
begin
  if (E.ToWeight = 0) and (E.StartMs + E.DurationMs <= Now + FadeMs) then
    Exit; // wird schon ausgeblendet, mindestens so schnell
  E.FromValue := E.Value;
  E.ToValue := E.Value;
  E.FromWeight := E.Weight;
  E.ToWeight := 0;
  E.StartMs := Now;
  if FParams[E.Param].Snap then
    E.DurationMs := 0
  else
    E.DurationMs := Max(0, FadeMs);
  E.Active := True;
end;

procedure TKernel.ReleasePlayback(P: TPlayback; FadeMs: Integer; Now: Double);
var
  I: Integer;
  Extra: TPlayback;
begin
  Extra := FindPlayback(P.Id + OffsetMark);
  if (Extra <> nil) and not Extra.Releasing then
    ReleasePlayback(Extra, FadeMs, Now);
  FreeAndNil(P.Player);
  P.Releasing := True;
  FDirty := True;
  for I := 0 to P.Count - 1 do
    ReleaseEntry(P.Entries[I], FadeMs, Now);
end;

procedure TKernel.SetTargets(P: TPlayback; const Targets: TArray<TKernelTarget>;
  ReleaseOthers: Boolean; ReleaseMs: Integer; Now: Double);
var
  T: TKernelTarget;
  I: Integer;
  Keep: TDictionary<Integer, Boolean>;
begin
  if ReleaseOthers and (P.Count > 0) then
  begin
    Keep := TDictionary<Integer, Boolean>.Create;
    try
      for T in Targets do
        Keep.AddOrSetValue(T.Param, True);
      for I := 0 to P.Count - 1 do
        if not Keep.ContainsKey(P.Entries[I].Param) then
          ReleaseEntry(P.Entries[I], ReleaseMs, Now);
    finally
      Keep.Free;
    end;
  end;
  for T in Targets do
    SetEntry(P, T, Now);
end;

function TKernel.PlaybackOnTop(const Id: string; Priority, FadeMs: Integer; Now: Double): TPlayback;
begin
  Result := FindPlayback(Id);
  if Result = nil then
  begin
    Result := TPlayback.Create;
    Result.Id := Id;
    Result.Priority := Priority;
    InsertSorted(Result);
  end
  else if (Id <> ProgrammerId) and (FPlaybacks.Last <> Result) then
  begin
    // Erneutes Starten holt das Playback nach oben
    FPlaybacks.Extract(Result);
    Result.Priority := Priority;
    InsertSorted(Result);
    if not Result.Relative then
      Rebase(Result, FadeMs, Now);
  end;
  Result.Releasing := False;
end;

procedure TKernel.Play(const Id, Name: string; const Targets: TArray<TKernelTarget>;
  const Options: TPlaybackOptions);
var
  P: TPlayback;
  T: TKernelTarget;
  FadeMs: Integer;
begin
  FadeMs := 0;
  for T in Targets do
    FadeMs := Max(FadeMs, T.FadeMs);
  FLock.Enter;
  try
    if Options.KeepOrder and (FindPlayback(Id) <> nil) then
      P := FindPlayback(Id)
    else
      P := PlaybackOnTop(Id, Options.Priority, FadeMs, GetNow);
    P.Name := Name;
    FreeAndNil(P.Player);
    P.Mode := Options.Mode;
    P.AutoStop := Options.AutoStop;
    P.Releasing := False;
    SetTargets(P, Targets, Options.ReleaseOthers, Options.ReleaseMs, GetNow);
    if P.Count = 0 then
      FPlaybacks.Remove(P);
    FDirty := True;
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.StartPlayer(const Id, Name: string; Player: TKernelPlayer; FadeMs: Integer);
var
  P: TPlayback;
  Now: Double;
  Priority: Integer;
begin
  FLock.Enter;
  try
    Now := GetNow;
    Priority := PriorityNormal;
    if Player.Relative then
      Priority := PriorityOnTop;
    P := FindPlayback(Id);
    if (P <> nil) and (P.Relative <> Player.Relative) then
      FPlaybacks.Remove(P); // relative und feste Werte passen nicht zusammen
    P := PlaybackOnTop(Id, Priority, FadeMs, Now);
    P.Name := Name;
    P.Mode := pmLatest;
    P.Relative := Player.Relative;
    P.AutoStop := not Player.Relative and not Player.KeepRunning;
    P.Player.Free;
    P.Player := Player;
    Player.FKernel := Self;
    Player.FPlayback := P;
    Player.Start(Now);
    FDirty := True;
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.ReplacePlayer(const Id, Name: string; Player: TKernelPlayer);
var
  P: TPlayback;
  Old: TKernelPlayer;
begin
  FLock.Enter;
  try
    P := FindPlayback(Id);
    if (P = nil) or (P.Player = nil) then
    begin
      Player.Free;
      Exit;
    end;
    if P.Relative <> Player.Relative then
    begin
      StartPlayer(Id, Name, Player, 0);
      Exit;
    end;
    Old := P.Player;
    P.Name := Name;
    P.Player := Player;
    Player.FKernel := Self;
    Player.FPlayback := P;
    try
      Player.TakeOver(Old, GetNow);
    finally
      Old.Free;
    end;
    FDirty := True;
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.StopUnder(const Id: string; FadeMs: Integer);
var
  P, Above, Extra: TPlayback;
  I, K, N: Integer;
  Now, EndMs: Double;
  E: ^TEntry;
begin
  FLock.Enter;
  try
    P := FindPlayback(Id);
    if P = nil then
      Exit;
    Now := GetNow;
    Extra := FindPlayback(P.Id + OffsetMark);
    if Extra <> nil then
      ReleasePlayback(Extra, FadeMs, Now);
    FreeAndNil(P.Player);
    P.Releasing := True;
    for I := 0 to P.Count - 1 do
    begin
      E := @P.Entries[I];
      EndMs := -1;
      for K := FPlaybacks.IndexOf(P) + 1 to FPlaybacks.Count - 1 do
      begin
        Above := FPlaybacks[K];
        if (Above.Id <> ProgrammerId) and not Above.Releasing and not Above.Relative and
          Above.Index.TryGetValue(E.Param, N) and (Above.Entries[N].ToWeight > 0) then
          EndMs := Max(EndMs, Above.Entries[N].StartMs + Above.Entries[N].DurationMs);
      end;
      if EndMs < 0 then
        ReleaseEntry(E^, FadeMs, Now)
      else if E.ToWeight > 0 then
      begin
        // Stehen lassen, bis das neue Element darüber voll deckt. Würden beide
        // gleichzeitig blenden, gäbe es in der Mitte ein Helligkeitsloch.
        E.FromValue := E.Value;
        E.ToValue := E.Value;
        E.FromWeight := E.Weight;
        E.ToWeight := 0;
        E.StartMs := Max(Now, EndMs);
        E.DurationMs := 0;
        E.Active := True;
      end;
    end;
    FDirty := True;
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.Stop(const Id: string; FadeMs: Integer);
var
  P: TPlayback;
  Now: Double;
begin
  FLock.Enter;
  try
    P := FindPlayback(Id);
    if P = nil then
      Exit;
    Now := GetNow;
    ReleasePlayback(P, FadeMs, Now);
    FDirty := True;
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.StopAll(FadeMs: Integer);
var
  P: TPlayback;
  Now: Double;
begin
  FLock.Enter;
  try
    Now := GetNow;
    for P in FPlaybacks do
      if P.Id <> ProgrammerId then
        ReleasePlayback(P, FadeMs, Now);
    FDirty := True;
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.SetLevel(const Id: string; Level: Single);
var
  P: TPlayback;
begin
  FLock.Enter;
  try
    P := FindPlayback(Id);
    if P <> nil then
    begin
      P.Level := Clamp01(Level);
      FDirty := True;
    end;
  finally
    FLock.Leave;
  end;
end;

function TKernel.IsPlaying(const Id: string): Boolean;
var
  P: TPlayback;
begin
  FLock.Enter;
  try
    P := FindPlayback(Id);
    Result := (P <> nil) and not P.Releasing;
  finally
    FLock.Leave;
  end;
end;

function TKernel.GetPlaybacks: TArray<TPlaybackInfo>;
var
  P: TPlayback;
  I, N: Integer;
  Info: TPlaybackInfo;
  EndMs, StartMs, Now: Double;
begin
  FLock.Enter;
  try
    SetLength(Result, FPlaybacks.Count);
    N := 0;
    Now := FNow;
    for P in FPlaybacks do
    begin
      if (P.Id = ProgrammerId) or P.Id.EndsWith(OffsetMark) then
        Continue;
      Info.Id := P.Id;
      Info.Name := P.Name;
      Info.Level := P.Level;
      Info.Releasing := P.Releasing;
      Info.Progress := 1;
      Info.Step := -1;
      if P.Player <> nil then
        Info.Step := P.Player.Position;
      EndMs := -1;
      StartMs := MaxDouble;
      for I := 0 to P.Count - 1 do
        if P.Entries[I].Active then
        begin
          EndMs := Max(EndMs, P.Entries[I].StartMs + P.Entries[I].DurationMs);
          StartMs := Min(StartMs, P.Entries[I].StartMs);
        end;
      if (EndMs > StartMs) and (EndMs > Now) then
        Info.Progress := Clamp01((Now - StartMs) / (EndMs - StartMs));
      Result[N] := Info;
      Inc(N);
    end;
    SetLength(Result, N);
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.SetDirect(const Targets: TArray<TKernelTarget>);
var
  O: TPlaybackOptions;
begin
  O := TPlaybackOptions.Default;
  O.Priority := PriorityProgrammer;
  O.ReleaseOthers := False;
  O.AutoStop := False;
  Play(ProgrammerId, Tr('Direkte Bedienung'), Targets, O);
end;

procedure TKernel.ReleaseDirect(const Params: TArray<Integer>; FadeMs: Integer);
var
  P: TPlayback;
  Param, I: Integer;
  Now: Double;
begin
  FLock.Enter;
  try
    P := FindPlayback(ProgrammerId);
    if P = nil then
      Exit;
    Now := GetNow;
    for Param in Params do
      if P.Index.TryGetValue(Param, I) then
        ReleaseEntry(P.Entries[I], FadeMs, Now);
    FDirty := True;
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.ClearDirect(FadeMs: Integer);
begin
  Stop(ProgrammerId, FadeMs);
end;

function TKernel.GetDirect: TArray<TKernelTarget>;
var
  P: TPlayback;
  I, N: Integer;
begin
  Result := nil;
  FLock.Enter;
  try
    P := FindPlayback(ProgrammerId);
    if P = nil then
      Exit;
    SetLength(Result, P.Count);
    N := 0;
    for I := 0 to P.Count - 1 do
      if P.Entries[I].ToWeight > 0 then
      begin
        Result[N] := TKernelTarget.Create(P.Entries[I].Param, P.Entries[I].ToValue);
        Inc(N);
      end;
    SetLength(Result, N);
  finally
    FLock.Leave;
  end;
end;

function TKernel.GetManual(const ExceptId: string): TArray<TManualState>;
var
  P, Direct: TPlayback;
  I: Integer;

  procedure Mark(Param: Integer);
  begin
    if (Param >= 0) and (Param <= High(Result)) and (Result[Param] = msManual) then
      Result[Param] := msBlocking;
  end;

begin
  FLock.Enter;
  try
    SetLength(Result, Length(FParams));
    for I := 0 to High(Result) do
      Result[I] := msNone;
    Direct := FindPlayback(ProgrammerId);
    if (Direct = nil) or Direct.Releasing then
      Exit;
    for I := 0 to Direct.Count - 1 do
      if Direct.Entries[I].ToWeight > 0 then
        Result[Direct.Entries[I].Param] := msManual;
    for P in FPlaybacks do
    begin
      // Relative Bewegungen wirken auch auf Eingestelltes, sie werden nicht aufgehalten
      if (P = Direct) or (P.Id = ExceptId) or P.Releasing or P.Relative or (P.Level <= 0) then
        Continue;
      for I := 0 to P.Count - 1 do
        if P.Entries[I].ToWeight > 0 then
          Mark(P.Entries[I].Param);
      if P.Player <> nil then
        for I in P.Player.Footprint do
          Mark(I);
    end;
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.Mix;
var
  P: TPlayback;
  I: Integer;
  E: ^TEntry;
  W: Single;
  AnyRelative: Boolean;

  procedure KeepSteady;
  begin
    if FValues <> nil then
      Move(FValues[0], FSteady[0], Length(FValues) * SizeOf(Single));
  end;

  /// Wie weit ein Gerät über die Ecken hinaus darf, steht in seiner Kalibrierung
  procedure LimitAims;
  var
    K: Integer;
  begin
    for K in FAims do
      FValues[K] := ClampAim(FValues[K], FParams[K].AimExtra);
  end;

begin
  AnyRelative := False;
  for I := 0 to High(FParams) do
    FValues[I] := FParams[I].Default;
  for P in FPlaybacks do
  begin
    if P.Relative and not AnyRelative then
    begin
      AnyRelative := True;
      LimitAims;
      KeepSteady; // relative Playbacks liegen immer zuoberst
    end;
    for I := 0 to P.Count - 1 do
    begin
      E := @P.Entries[I];
      W := E.Weight * P.Level;
      if W <= 0 then
        Continue;
      if P.Relative then
      begin
        FValues[E.Param] := FValues[E.Param] + E.Value * W;
        if not FParams[E.Param].IsAim then
          FValues[E.Param] := Clamp01(FValues[E.Param]);
      end
      else if FParams[E.Param].Snap then
        FValues[E.Param] := E.Value
      else if (P.Mode = pmHighest) and FParams[E.Param].IsIntensity then
        FValues[E.Param] := Max(FValues[E.Param], E.Value * W)
      else
        FValues[E.Param] := FValues[E.Param] + (E.Value - FValues[E.Param]) * W;
    end;
  end;
  LimitAims;
  if not AnyRelative then
    KeepSteady;
end;

procedure TKernel.StopCovered;

  function AllIn(const Marks: TArray<Integer>; P: TPlayback): Boolean;
  var
    K: Integer;
  begin
    if P.Player <> nil then
    begin
      // Ein Ablauf zeigt je Schritt andere Kanäle, es zählen alle
      Result := P.Player.Footprint <> nil;
      for K in P.Player.Footprint do
        if (K <= High(Marks)) and (Marks[K] <> FCoverStamp) then
          Exit(False);
    end
    else
    begin
      Result := P.Count > 0;
      for K := 0 to P.Count - 1 do
        if Marks[P.Entries[K].Param] <> FCoverStamp then
          Exit(False);
    end;
  end;

var
  I, K: Integer;
  P: TPlayback;
  E: ^TEntry;
  Covered: Boolean;
begin
  // Von oben nach unten: Was ein neueres Playback voll überdeckt, ist unsichtbar.
  // Eine Sequenz oder ein Effekt beendet dabei nur ältere Abläufe, keine Szenen:
  // Endet das Lauflicht, soll das Grundlicht wieder zu sehen sein.
  Inc(FCoverStamp);
  for I := FPlaybacks.Count - 1 downto 0 do
  begin
    P := FPlaybacks[I];
    if (P.Id = ProgrammerId) or P.Relative then
      Continue; // vorübergehend, beendet keine Szenen
    Covered := P.AutoStop;
    if Covered then
      if P.Player <> nil then
        Covered := AllIn(FHidden, P)
      else
        Covered := AllIn(FCovered, P);
    if Covered then
    begin
      FPlaybacks.Delete(I);
      Continue;
    end;
    if (P.Level < 1) or P.Releasing then
      Continue;
    for K := 0 to P.Count - 1 do
    begin
      E := @P.Entries[K];
      if (E.Weight >= 1) and (E.ToWeight >= 1) and
        ((P.Mode = pmLatest) or not FParams[E.Param].IsIntensity) then
      begin
        FHidden[E.Param] := FCoverStamp;
        if P.Player = nil then
          FCovered[E.Param] := FCoverStamp;
      end;
    end;
  end;
end;

procedure TKernel.StepPlayers(Now: Double);
var
  I: Integer;
  P: TPlayback;
  Alive: Boolean;
begin
  if FLastTick >= 0 then
    if FStepped then
      FBeat := Max(FBeat, Min(Floor(FBeat) + 0.999, FBeat + EnsureRange(Now - FLastTick, 0, 1000) * FBpm / 60000))
    else
      FBeat := FBeat + EnsureRange(Now - FLastTick, 0, 1000) * FBpm / 60000;
  for I := FPlaybacks.Count - 1 downto 0 do
  begin
    P := FPlaybacks[I];
    if P.Player = nil then
      Continue;
    try
      Alive := P.Player.Step(Now);
    except
      Alive := False; // ein fehlerhafter Ablauf darf die Ausgabe nicht anhalten
    end;
    if not Alive then
      ReleasePlayback(P, P.Player.ReleaseMs, Now);
  end;
end;

function TKernel.GetNow: Double;
begin
  if FThread <> nil then
    Result := ClockMs
  else
    Result := FNow;
end;

procedure TKernel.BeginUpdate;
begin
  FLock.Enter;
end;

procedure TKernel.EndUpdate;
begin
  FLock.Leave;
end;

procedure TKernel.SetProbe(Universe, Address: Integer; const Values: TBytes);
begin
  FLock.Enter;
  try
    FProbe := Copy(Values);
    FProbeUniverse := Universe;
    FProbeAddress := Address;
    FDirty := True;
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.SetForced(const Targets: TArray<TKernelTarget>);
begin
  FLock.Enter;
  try
    FForced := Copy(Targets);
    FDirty := True;
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.SetTempo(Bpm: Double);
begin
  FLock.Enter;
  try
    FBpm := EnsureRange(Bpm, 20, 400);
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.SyncBeat;
begin
  FLock.Enter;
  try
    // Nie rückwärts, sonst liefen Sequenzen einen Schritt doppelt lange
    FBeat := Ceil(FBeat - 0.5);
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.SetStepped(Value: Boolean);
begin
  FLock.Enter;
  try
    if FStepped <> Value then
      FGaps := nil;
    FStepped := Value;
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.BeatHit;
var
  At, Gap: Double;
  Sorted: TArray<Double>;
begin
  FLock.Enter;
  try
    At := GetNow;
    Gap := At - FLastHit;
    FLastHit := At;
    if Gap > 3000 then
      FGaps := nil // Pause: neu messen, das Tempo bleibt bis dahin
    else if Gap >= 150 then
    begin
      FGaps := FGaps + [Gap];
      if Length(FGaps) > 5 then
        Delete(FGaps, 0, 1);
      // Der mittlere Wert übergeht einzelne verpasste oder zusätzliche Schläge
      Sorted := Copy(FGaps);
      TArray.Sort<Double>(Sorted);
      FBpm := EnsureRange(60000 / Sorted[Length(Sorted) div 2], 20, 400);
    end;
    FBeat := Floor(FBeat) + 1;
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.Render;
var
  I, Raw: Integer;
  P: ^TParamInfo;
  V, Master: Single;
  U: PDmxUniverse;
  T: TKernelTarget;

  /// Pan und Tilt wirken gemeinsam auf die Lage im kalibrierten Viereck
  function Aim(const Info: TParamInfo; Value: Single): Single;
  var
    F: TKernelTarget;
    Pan, Tilt: Double;
  begin
    for F in FForced do
      if F.Param = I then
        Exit(Value);
    if Info.AimIsTilt then
    begin
      Info.AimArea.Map(FValues[Info.AimPartner], Value, Pan, Tilt);
      Result := Tilt;
    end
    else
    begin
      Info.AimArea.Map(Value, FValues[Info.AimPartner], Pan, Tilt);
      Result := Pan;
    end;
  end;

  function Scale(const Info: TParamInfo; Value: Single): Single;
  begin
    if Info.Snap then
    begin
      // Schaltkanäle werden vom Grandmaster nicht gedimmt, aber abgeschaltet
      if Master <= 0 then
        Value := 0;
    end
    else
      Value := Value * Master;
    Result := ApplyCurve(Info.Curve, Value);
  end;

begin
  Master := FGrandMaster;
  if FBlackout then
    Master := 0;
  for T in FForced do
    if InRange(T.Param, 0, High(FValues)) then
      FValues[T.Param] := Clamp01(T.Value);
  for I in FVirtualDimmers do
    FIntensity[I] := Scale(FParams[I], FValues[I]);

  for I := 0 to High(FFrame) do
    FillChar(FFrame[I], UniverseSize, 0);
  for I := 0 to High(FParams) do
  begin
    P := @FParams[I];
    if P.Universe < 0 then
      Continue;
    V := FValues[I];
    if P.AimPartner >= 0 then
      V := Aim(P^, V)
    else if P.IntensityParam >= 0 then
      V := V * FIntensity[P.IntensityParam]
    else if P.IsIntensity then
      V := Scale(P^, V);
    if V <= 0 then
      V := IfThen(P.OutZero >= 0, P.OutZero, P.OutLow)
    else if (P.ExtraParam >= 0) and (FValues[P.ExtraParam] > 0) then
      V := FValues[P.ExtraParam]
    else
      V := P.OutLow + V * (P.OutHigh - P.OutLow);
    if V < P.MinValue then
      V := P.MinValue
    else if V > P.MaxValue then
      V := P.MaxValue;
    if P.Invert then
      V := 1 - V;
    U := @FFrame[P.Universe];
    if P.FineAddress >= 0 then
    begin
      Raw := Trunc(V * 65535 + 0.5);
      U[P.Address] := Raw shr 8;
      U[P.FineAddress] := Raw and $FF;
    end
    else
      U[P.Address] := Trunc(V * 255 + 0.5);
  end;
  // Geräteeditor: Werte unmittelbar auf die Leitung, nur Blackout geht vor
  if (FProbe <> nil) and not FBlackout and InRange(FProbeUniverse, 0, High(FFrame)) then
    for I := 0 to High(FProbe) do
      if InRange(FProbeAddress + I, 0, UniverseSize - 1) then
        FFrame[FProbeUniverse][FProbeAddress + I] := FProbe[I];
end;

procedure TKernel.Tick(NowMs: Double);
var
  I: Integer;
  T0: Int64;
  Changed: Boolean;
  P: TPlayback;
begin
  FLock.Enter;
  try
    T0 := TStopwatch.GetTimeStamp;
    FNow := NowMs;
    if FLastTick >= 0 then
      FStats.MaxIntervalMs := Max(FStats.MaxIntervalMs, NowMs - FLastTick);
    StepPlayers(NowMs);
    FLastTick := NowMs;

    Changed := FDirty;
    for P in FPlaybacks do
      if P.Advance(NowMs) then
        Changed := True;
    if Changed then
    begin
      FDirty := False;
      Mix;
      Render;
      for I := FPlaybacks.Count - 1 downto 0 do
      begin
        P := FPlaybacks[I];
        P.RemoveFinished;
        if (P.Count = 0) and (P.Player = nil) then
          FPlaybacks.Delete(I);
      end;
      if FPlaybacks.Count > 1 then
        StopCovered;
    end;

    Inc(FStats.TickCount);
    FStats.LastTickMs := (TStopwatch.GetTimeStamp - T0) * 1000 / TStopwatch.Frequency;
    FStats.MaxTickMs := Max(FStats.MaxTickMs, FStats.LastTickMs);
    if Assigned(FOnFrame) then
      FOnFrame(FFrame);
  finally
    FLock.Leave;
  end;
end;

function TKernel.GetValues: TArray<Single>;
begin
  FLock.Enter;
  try
    Result := Copy(FValues);
  finally
    FLock.Leave;
  end;
end;

function TKernel.GetSteadyValues: TArray<Single>;
begin
  FLock.Enter;
  try
    Result := Copy(FSteady);
  finally
    FLock.Leave;
  end;
end;

function TKernel.GetFrame: TDmxFrame;
begin
  FLock.Enter;
  try
    Result := Copy(FFrame);
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.Start(IntervalMs: Integer);
begin
  if FThread <> nil then
    Exit;
  FIntervalMs := EnsureRange(IntervalMs, 1, 1000);
  FLastTick := -1;
  FNow := ClockMs;
  FThread := TKernelThread.Create(Self);
end;

procedure TKernel.Shutdown;
begin
  FreeAndNil(FThread);
end;

function TKernel.GetRunning: Boolean;
begin
  Result := FThread <> nil;
end;

function TKernel.GetStats: TKernelStats;
begin
  FLock.Enter;
  try
    Result := FStats;
  finally
    FLock.Leave;
  end;
end;

procedure TKernel.ResetStats;
begin
  FLock.Enter;
  try
    FStats := System.Default(TKernelStats);
    FLastTick := -1;
  finally
    FLock.Leave;
  end;
end;

function TKernel.GetGrandMaster: Single;
begin
  Result := FGrandMaster;
end;

procedure TKernel.SetGrandMaster(Value: Single);
begin
  FLock.Enter;
  try
    FGrandMaster := Clamp01(Value);
    FDirty := True;
  finally
    FLock.Leave;
  end;
end;

function TKernel.GetBlackout: Boolean;
begin
  Result := FBlackout;
end;

procedure TKernel.SetBlackout(Value: Boolean);
begin
  FLock.Enter;
  try
    FBlackout := Value;
    FDirty := True;
  finally
    FLock.Leave;
  end;
end;

{ TKernelLayer }

constructor TKernelLayer.Create(Host, Player: TKernelPlayer);
begin
  inherited Create;
  FHost := Host;
  FPlayer := Player;
  FPlayer.FHosted := True;
  FPlayback := TKernel.TPlayback.Create;
  FPlayback.Relative := Player.Relative;
  FPlayer.FPlayback := FPlayback;
end;

destructor TKernelLayer.Destroy;
begin
  FPlayback.Free;
  FPlayer.Free;
  inherited;
end;

function TKernelLayer.GetCount: Integer;
begin
  Result := FPlayback.Count;
end;

function TKernelLayer.GetEntry(Index: Integer): TMixValue;
begin
  Result.Param := FPlayback.Entries[Index].Param;
  Result.Value := FPlayback.Entries[Index].Value;
  Result.Weight := FPlayback.Entries[Index].Weight;
end;

procedure TKernelLayer.Reset;
begin
  FStarted := False;
end;

procedure TKernelLayer.Show(StartMs, AtMs: Double; const BeatAt: TFunc<Double, Double>; Bpm: Double);
const
  MaxCatchUpMs = 15 * 60000; // weiter zurück wird nicht nachgerechnet

  procedure Step(Time: Double);
  var
    I: Integer;
  begin
    FPlayer.FHostBeat := BeatAt(Time);
    if not FEnded and not FPlayer.Step(Time) then
    begin
      FEnded := True;
      for I := 0 to FPlayback.Count - 1 do
        FHost.FKernel.ReleaseEntry(FPlayback.Entries[I], FPlayer.ReleaseMs, Time);
    end;
    FPlayback.Advance(Time);
    FPlayback.RemoveFinished;
    FAt := Time;
  end;

begin
  FPlayer.FKernel := FHost.FKernel;
  FPlayer.FHostBpm := Bpm;
  if not FStarted or (AtMs < FAt) or (AtMs - FAt > 1000) then
  begin
    // Sprung: vom Anfang des Blocks an nachrechnen, damit an jeder Stelle dasselbe zu sehen ist
    FStarted := True;
    FEnded := False;
    FPlayback.Count := 0;
    FPlayback.Index.Clear;
    FAt := Max(StartMs, AtMs - MaxCatchUpMs);
    FPlayer.FHostBeat := BeatAt(FAt);
    FPlayer.Start(FAt);
    while AtMs - FAt > 2250 do
      Step(FAt + 250);
    while AtMs - FAt > 25 do
      Step(FAt + 25);
  end;
  Step(AtMs);
end;

end.
