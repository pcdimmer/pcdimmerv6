unit PCD.Flow;

{ Macht aus Sequenzen, Effekten und Knotensteuerungen eines Projekts fertige
  Abläufe für den Kernel. Beim Erzeugen werden alle Verweise auf Geräte und Szenen
  in Kanalnummern aufgelöst; im Kernel-Thread wird das Projekt nicht mehr gebraucht. }

interface

uses
  System.SysUtils, System.Generics.Collections, PCD.Types, PCD.Items, PCD.Project,
  PCD.FixtureType, PCD.Patch, PCD.Kernel, PCD.Color;

const
  PathSamples = 256;

type
  /// Ein Leuchtpunkt: ein Gerät oder eine Zelle eines Matrixgeräts
  TLightCell = record
    Fixture: TFixture;
    Cell: Integer;     // 0-basiert, -1 = das ganze Gerät
    X, Y: Double;      // Position auf der Bühne in Metern
    function Key(const Attribute: string): string;
  end;

  TPath = array [0 .. PathSamples - 1] of TPathPoint;

  { Lauflicht-Assistent }
  TChaserPattern = (cpForward, cpBackward, cpPingPong, cpInward, cpOutward, cpOddEven,
    cpBuildUp, cpRandom, cpColorChange);

  TChaserOptions = record
    FixtureIds: TArray<string>;
    Pattern: TChaserPattern;
    Colors: TArray<Integer>; // $RRGGBB
    Background: Integer;     // $RRGGBB oder -1 = aus
    Width: Integer;          // wie viele Geräte gleichzeitig leuchten
    FadeMs, HoldMs: Integer;
    Cells: Boolean;          // Matrixgeräte Zelle für Zelle
  end;

const
  ChaserNames: array [TChaserPattern] of string = ('Von links nach rechts', 'Von rechts nach links',
    'Hin und her', 'Von außen nach innen', 'Von innen nach außen', 'Abwechselnd', 'Auffüllen',
    'Zufällig', 'Farbwechsel aller Geräte');

/// Figur mit gleichmäßiger Geschwindigkeit, Werte -1..1
procedure BuildPath(Shape: TEffectShape; const Points: TArray<TPathPoint>; out Path: TPath);
/// Helligkeitsverlauf 0..1 für die Stelle Phase (0..1)
function WaveValue(Shape: TEffectShape; Phase: Double): Double;
function EffectColor(E: TEffect; Phase: Double): TRGB;
/// Farbe (volle Helligkeit) und Helligkeit 0..1 einer Stimmung. Time zählt Umläufe seit dem
/// Start. Seed unterscheidet die Geräte, Place ist ihre Stelle in der Reihe (0..1).
function MoodValue(E: TEffect; Time: Double; Seed: Integer; Place: Double; out Color: TRGB): Double;

function LightCells(Project: TProject; const FixtureIds: TArray<string>; SplitCells: Boolean): TArray<TLightCell>;
/// Lage jedes Pixels entlang der Reihenfolge, Nachbargeräte ohne Überlappung
function CellPlaces(const Cells: TArray<TLightCell>; Order: TEffectOrder): TArray<Double>;
/// Werte, damit ein Gerät leuchtet: Farbe, Dimmer auf, Shutter offen
function LightValues(const C: TLightCell; const Color: TRGB; White: Double = -1;
  Amber: Double = -1): TArray<TAttributeValue>;

/// Shutter auf, sofern die Gerätedatei den Wert kennt
procedure PutShutterOpen(var List: TArray<TAttributeValue>; T: TFixtureType);

function CreateSequencePlayer(Project: TProject; Patch: TPatch; S: TSequence): TKernelPlayer;
function CreateEffectPlayer(Project: TProject; Patch: TPatch; E: TEffect): TKernelPlayer;
function NodeTargets(Project: TProject; Patch: TPatch; N: TNodeSet; FadeMs: Integer): TArray<TKernelTarget>;
/// Dauer eines Durchlaufs in Millisekunden
function SequenceLength(S: TSequence; Bpm: Double): Double;

function BuildChaser(Project: TProject; const O: TChaserOptions): TArray<TSequenceStep>;

implementation

uses
  PCD.Lang, System.Math;

const
  TwoPi = 2 * Pi;

{ TLightCell }

function TLightCell.Key(const Attribute: string): string;
begin
  Result := Attribute;
  if Cell >= 0 then
    Result := Attribute + '@' + (Cell + 1).ToString;
end;

/// Gezeichnete Pixelbars sind oft breiter als echte und überlappen sich. Damit das Licht trotzdem
/// erst über die eine und dann über die nächste läuft, rücken ihre Pixel zusammen
function CellPlaces(const Cells: TArray<TLightCell>; Order: TEffectOrder): TArray<Double>;
var
  I, K: Integer;
  Size, Gap, D: Double;

  function CenterOf(const C: TLightCell): Double;
  begin
    if Order = eoAcross then
      Result := C.Fixture.X
    else
      Result := C.Fixture.Y;
  end;

begin
  SetLength(Result, Length(Cells));
  Size := 0;
  for I := 0 to High(Cells) do
  begin
    case Order of
      eoList: Result[I] := I;
      eoAcross: Result[I] := Cells[I].X;
      eoDepth: Result[I] := Cells[I].Y;
      eoHeight: Result[I] := Cells[I].Fixture.Z;
    end;
    if Order in [eoAcross, eoDepth] then
      Size := Max(Size, 2 * Abs(Result[I] - CenterOf(Cells[I])) + CellSizeMeters);
  end;
  if Size < 1.5 * CellSizeMeters then
    Exit;
  Gap := Size;
  for I := 1 to High(Cells) do
    if Cells[I].Fixture <> Cells[I - 1].Fixture then
      for K := 0 to High(Cells) do
      begin
        // Fast gleiche Lage heißt übereinander, nicht nebeneinander
        D := Abs(CenterOf(Cells[I]) - CenterOf(Cells[K]));
        if D > Size / 5 then
          Gap := Min(Gap, D);
      end;
  for I := 0 to High(Cells) do
    Result[I] := CenterOf(Cells[I]) + (Result[I] - CenterOf(Cells[I])) * Gap / Size;
end;

function LightCells(Project: TProject; const FixtureIds: TArray<string>; SplitCells: Boolean): TArray<TLightCell>;
var
  Id: string;
  F: TFixture;
  C: TLightCell;
  I, CX, CY: Integer;
  Si, Co, DX, DY: Double;
begin
  Result := nil;
  for Id in FixtureIds do
  begin
    F := Project.FindFixture(Id);
    if F = nil then
      Continue;
    C.Fixture := F;
    C.Cell := -1;
    C.X := F.X;
    C.Y := F.Y;
    if not SplitCells or (F.FixtureType.CellCount = 1) then
    begin
      Result := Result + [C];
      Continue;
    end;
    SinCos(DegToRad(F.Rotation), Si, Co);
    for I := 0 to F.FixtureType.CellCount - 1 do
    begin
      CellPosition(F.FixtureType, I, CX, CY);
      DX := (CX - (F.FixtureType.CellsX - 1) / 2) * CellSizeMeters;
      DY := (CY - (F.FixtureType.CellsY - 1) / 2) * CellSizeMeters;
      C.Cell := I;
      C.X := F.X + DX * Co - DY * Si;
      C.Y := F.Y + DX * Si + DY * Co;
      Result := Result + [C];
    end;
  end;
end;

procedure PutValue(var List: TArray<TAttributeValue>; const Attribute: string; Value: Double);
var
  A: TAttributeValue;
begin
  A.Attribute := Attribute;
  A.Value := Value;
  List := List + [A];
end;

procedure PutShutterOpen(var List: TArray<TAttributeValue>; T: TFixtureType);
var
  C: TFixtureChannel;
begin
  C := T.FindKind(ckShutter);
  if (C <> nil) and (C.Find(rfOpen) >= 0) and (C.Find(rfClosed) >= 0) then
    PutValue(List, C.Key, C.SelectValue(C.Find(rfOpen)));
end;

function LightValues(const C: TLightCell; const Color: TRGB; White, Amber: Double): TArray<TAttributeValue>;
var
  T: TFixtureType;
  A: TAttributeValue;
  M: Double;
  Tint: TRGB;
  HasDimmer: Boolean;
begin
  Result := nil;
  T := C.Fixture.FixtureType;
  HasDimmer := T.Has(ckDimmer) or T.NeedsVirtualDimmer;
  M := Max(Color.R, Max(Color.G, Color.B));
  if T.Has(ckWhite) then
    M := Max(M, White);
  if T.Has(ckAmber) then
    M := Max(M, Amber);
  Tint := Color;
  if C.Cell >= 0 then
  begin
    // Zellen haben meist keinen eigenen Dimmer: Helligkeit steckt in der Farbe
    if HasDimmer then
      PutValue(Result, 'dimmer', 1);
    M := 1;
  end
  else if HasDimmer then
  begin
    PutValue(Result, 'dimmer', Clamp01(M));
    if M > 0 then
      Tint := TRGB.Create(Color.R / M, Color.G / M, Color.B / M);
  end
  else
    M := 1;
  PutShutterOpen(Result, T);
  if CanSetColor(T) then
    for A in ColorToAttributes(T, Tint) do
      PutValue(Result, C.Key(A.Attribute), A.Value);
  if T.Has(ckWhite) and (White >= 0) then
    PutValue(Result, C.Key('w'), Clamp01(White / Max(M, 1E-6)));
  if T.Has(ckAmber) and (Amber >= 0) then
    PutValue(Result, C.Key('a'), Clamp01(Amber / Max(M, 1E-6)));
end;

{ --- Sequenz --- }

type
  TPlayStep = record
    Targets: TArray<TKernelTarget>;
    LengthMs, FadeMs: Double;
    Beats: Double;
  end;

  TSequencePlayer = class(TKernelPlayer)
  public
    Steps: TArray<TPlayStep>;
    Mode: TSequenceMode;
    Loops: Integer;
    Speed: Double;
    OnBeat: Boolean;
  private
    FPos: Int64;   // fortlaufend, daraus ergibt sich der Schritt
    FIndex: Integer;
    FNextAt: Double;   // Millisekunden oder Schläge
    function Period: Integer;
    procedure SelectStep;
    function StepLength: Double;
    procedure ShowStep(AtMs, MaxFade: Double);
  public
    procedure Start(Now: Double); override;
    function Step(Now: Double): Boolean; override;
    procedure TakeOver(Old: TKernelPlayer; Now: Double); override;
    function Position: Integer; override;
  end;

function TSequencePlayer.Period: Integer;
begin
  Result := Max(1, Length(Steps));
  if (Mode = smPingPong) and (Result > 2) then
    Result := 2 * Result - 2;
end;

procedure TSequencePlayer.SelectStep;
var
  N, K: Integer;
begin
  N := Length(Steps);
  K := FPos mod Period;
  case Mode of
    smForward: FIndex := K;
    smBackward: FIndex := N - 1 - K;
    smPingPong: FIndex := IfThen(K < N, K, 2 * N - 2 - K);
    smRandom:
      if N > 1 then
        // nie zweimal hintereinander derselbe Schritt
        FIndex := (FIndex + 1 + Random(N - 1)) mod N
      else
        FIndex := 0;
  end;
end;

function TSequencePlayer.StepLength: Double;
begin
  if OnBeat then
    Result := Steps[FIndex].Beats / Speed
  else
    Result := Max(MinStepMs, Steps[FIndex].LengthMs / Speed);
end;

procedure TSequencePlayer.ShowStep(AtMs, MaxFade: Double);
var
  T: TArray<TKernelTarget>;
  I: Integer;
  Scale, Fade: Double;
begin
  T := Copy(Steps[FIndex].Targets);
  Fade := Steps[FIndex].FadeMs / Speed;
  if OnBeat then
    Fade := Min(Fade, Steps[FIndex].Beats / Speed * 60000 / Bpm);
  Fade := Min(Fade, MaxFade);
  Scale := 1 / Speed;
  for I := 0 to High(T) do
  begin
    T[I].FadeMs := Round(Fade);
    T[I].DelayMs := Round(T[I].DelayMs * Scale);
  end;
  Show(T, Round(Fade), AtMs);
end;

procedure TSequencePlayer.Start(Now: Double);
begin
  FPos := 0;
  if Mode = smRandom then
    FIndex := Random(Max(1, Length(Steps)));
  SelectStep;
  ShowStep(Now, MaxDouble);
  if OnBeat then
    // Auf den nächsten Schlag ausrichten, damit alles gemeinsam wechselt
    FNextAt := Max(BeatStart, 0) + StepLength
  else
    FNextAt := Now + StepLength;
end;

function TSequencePlayer.Step(Now: Double): Boolean;
var
  Clock: Double;
  Count: Integer;
begin
  Clock := Now;
  if OnBeat then
    Clock := Beat;
  Count := 0;
  while Clock >= FNextAt do
  begin
    Inc(FPos);
    if (Loops > 0) and (FPos >= Int64(Loops) * Period) then
      Exit(False);
    SelectStep;
    Inc(Count);
    if Count = 20 then
      FNextAt := Clock; // nach langer Unterbrechung nicht alles nachholen
    if OnBeat then
      ShowStep(Now, MaxDouble)
    else
      ShowStep(FNextAt, MaxDouble); // genauer Zeitpunkt statt Raster des Kernels
    FNextAt := FNextAt + StepLength;
  end;
  Result := True;
end;

function SameTargets(const A, B: TArray<TKernelTarget>): Boolean;
begin
  Result := (Length(A) = Length(B)) and ((A = nil) or CompareMem(@A[0], @B[0], Length(A) * SizeOf(TKernelTarget)));
end;

procedure TSequencePlayer.TakeOver(Old: TKernelPlayer; Now: Double);
var
  O: TSequencePlayer;
  Clock: Double;
begin
  if not(Old is TSequencePlayer) or (TSequencePlayer(Old).OnBeat <> OnBeat) then
  begin
    Start(Now);
    Exit;
  end;
  O := TSequencePlayer(Old);
  Clock := Now;
  if OnBeat then
    Clock := Beat;
  FPos := O.FPos;
  FIndex := Min(O.FIndex, High(Steps));
  FNextAt := Clock + Min(Max(0, O.FNextAt - Clock) * O.Speed / Speed, StepLength);
  if not SameTargets(O.Steps[O.FIndex].Targets, Steps[FIndex].Targets) then
    ShowStep(Now, 150);
end;

function TSequencePlayer.Position: Integer;
begin
  Result := FIndex;
end;

procedure AddFootprint(P: TKernelPlayer; const Params: TArray<Integer>);
var
  Known: TDictionary<Integer, Boolean>;
  I: Integer;
begin
  Known := TDictionary<Integer, Boolean>.Create;
  try
    for I in Params do
      Known.AddOrSetValue(I, True);
    P.Footprint := Known.Keys.ToArray;
  finally
    Known.Free;
  end;
end;

function CreateSequencePlayer(Project: TProject; Patch: TPatch; S: TSequence): TKernelPlayer;
var
  P: TSequencePlayer;
  I: Integer;
  Id: string;
  Scene: TScene;
  Temp: TScene;
  Values: TDictionary<Integer, TKernelTarget>;
  T: TKernelTarget;
  All: TList<Integer>;
begin
  if S.Steps = nil then
    raise EPCDError.CreateFmt(Tr('Die Sequenz "%s" hat noch keine Schritte.'), [S.Name]);
  P := TSequencePlayer.Create;
  P.Mode := S.Mode;
  P.Loops := S.Loops;
  P.Speed := S.Speed;
  P.OnBeat := S.OnBeat;
  P.ReleaseMs := S.ReleaseMs;
  SetLength(P.Steps, Length(S.Steps));
  Temp := TScene.Create;
  Values := TDictionary<Integer, TKernelTarget>.Create;
  All := TList<Integer>.Create;
  try
    for I := 0 to High(S.Steps) do
    begin
      Values.Clear;
      for Id in S.Steps[I].SceneIds do
      begin
        Scene := Project.FindScene(Id);
        if Scene <> nil then
          for T in Patch.SceneTargets(Scene) do
            Values.AddOrSetValue(T.Param, T);
      end;
      Temp.Values := S.Steps[I].Values;
      for T in Patch.SceneTargets(Temp) do
        Values.AddOrSetValue(T.Param, T);
      P.Steps[I].Targets := Values.Values.ToArray;
      P.Steps[I].FadeMs := S.Steps[I].FadeMs;
      P.Steps[I].LengthMs := S.Steps[I].FadeMs + S.Steps[I].HoldMs;
      P.Steps[I].Beats := S.Steps[I].Beats;
      All.AddRange(Values.Keys.ToArray);
    end;
    AddFootprint(P, All.ToArray);
  finally
    All.Free;
    Values.Free;
    Temp.Free;
  end;
  Result := P;
end;

function SequenceLength(S: TSequence; Bpm: Double): Double;
var
  I: Integer;
  L: Double;
begin
  Result := 0;
  for I := 0 to High(S.Steps) do
  begin
    if S.OnBeat then
      L := S.Steps[I].Beats * 60000 / Bpm
    else
      L := S.Steps[I].FadeMs + S.Steps[I].HoldMs;
    Result := Result + L / S.Speed;
    // Beim Hin und Her laufen die mittleren Schritte zweimal
    if (S.Mode = smPingPong) and (I > 0) and (I < High(S.Steps)) then
      Result := Result + L / S.Speed;
  end;
end;

{ --- Effekt --- }

procedure BuildPath(Shape: TEffectShape; const Points: TArray<TPathPoint>; out Path: TPath);
var
  Dense: TArray<TPathPoint>;
  Lengths: TArray<Double>;
  Total, At, T: Double;
  I, K, N: Integer;

  function Pt(Index: Integer): TPathPoint;
  begin
    Result := Points[(Index + Length(Points)) mod Length(Points)];
  end;

  function Spline(A, B, C, D, T: Double): Double;
  begin
    Result := 0.5 * (2 * B + (C - A) * T + (2 * A - 5 * B + 4 * C - D) * T * T +
      (3 * B - A - 3 * C + D) * T * T * T);
  end;

  procedure Corners(const XY: array of Double);
  var
    I: Integer;
  begin
    for I := 0 to High(XY) div 2 do
      Dense := Dense + [TPathPoint.Create(XY[I * 2], XY[I * 2 + 1])];
    Dense := Dense + [Dense[0]];
  end;

begin
  case Shape of
    esCircle, esEight, esLineH, esLineV:
      begin
        for I := 0 to PathSamples - 1 do
        begin
          T := TwoPi * I / PathSamples;
          case Shape of
            esCircle: Path[I] := TPathPoint.Create(Cos(T), Sin(T));
            esEight: Path[I] := TPathPoint.Create(Sin(T), Sin(2 * T));
            esLineH: Path[I] := TPathPoint.Create(Sin(T), 0); // an den Enden weich abbremsen
          else
            Path[I] := TPathPoint.Create(0, Sin(T));
          end;
        end;
        Exit;
      end;
    esSquare: Corners([-1, -1, 1, -1, 1, 1, -1, 1]);
  else
    if Length(Points) < 2 then
    begin
      for I := 0 to PathSamples - 1 do
        Path[I] := TPathPoint.Create(0, 0);
      Exit;
    end;
    // Weiche geschlossene Linie durch alle Punkte
    for I := 0 to High(Points) do
      for K := 0 to 15 do
      begin
        T := K / 16;
        Dense := Dense + [TPathPoint.Create(
          EnsureRange(Spline(Pt(I - 1).X, Pt(I).X, Pt(I + 1).X, Pt(I + 2).X, T), -1, 1),
          EnsureRange(Spline(Pt(I - 1).Y, Pt(I).Y, Pt(I + 1).Y, Pt(I + 2).Y, T), -1, 1))];
      end;
    Dense := Dense + [Dense[0]];
  end;

  // Gleiche Abstände, damit die Geschwindigkeit konstant ist
  N := Length(Dense);
  SetLength(Lengths, N);
  Total := 0;
  for I := 1 to N - 1 do
  begin
    Total := Total + Hypot(Dense[I].X - Dense[I - 1].X, Dense[I].Y - Dense[I - 1].Y);
    Lengths[I] := Total;
  end;
  K := 1;
  for I := 0 to PathSamples - 1 do
  begin
    At := Total * I / PathSamples;
    while (K < N - 1) and (Lengths[K] < At) do
      Inc(K);
    T := 0;
    if Lengths[K] > Lengths[K - 1] then
      T := EnsureRange((At - Lengths[K - 1]) / (Lengths[K] - Lengths[K - 1]), 0, 1);
    Path[I] := TPathPoint.Create(Dense[K - 1].X + (Dense[K].X - Dense[K - 1].X) * T,
      Dense[K - 1].Y + (Dense[K].Y - Dense[K - 1].Y) * T);
  end;
end;

function WaveValue(Shape: TEffectShape; Phase: Double): Double;
begin
  Phase := Phase - Floor(Phase);
  case Shape of
    esWave: Result := 0.5 - 0.5 * Cos(TwoPi * Phase);
    esFadeOut: Result := 1 - Phase;
    esFadeIn: Result := Phase;
    esPulse: Result := Ord(Phase < 0.2);
  else
    Result := 1;
  end;
end;

function EffectColor(E: TEffect; Phase: Double): TRGB;
var
  A, B: TRGB;
  W: Double;
begin
  Phase := Phase - Floor(Phase);
  if E.Shape = esRainbow then
    Exit(HsvToRgb(Phase, 1, 1));
  A := TRGB.FromInt(E.Color1);
  B := TRGB.FromInt(E.Color2);
  if E.Shape = esChase then
  begin
    // Schnell hell, dann ein auslaufender Schweif
    Phase := Phase / Max(E.Width, 0.001);
    if Phase < 0.2 then
      W := 1 - Phase / 0.2
    else
      W := Min(1, (Phase - 0.2) / 0.8);
  end
  else
    W := 0.5 - 0.5 * Cos(TwoPi * Phase);
  Result := TRGB.Create(A.R + (B.R - A.R) * W, A.G + (B.G - A.G) * W, A.B + (B.B - A.B) * W);
end;

/// Zufallszahl 0..1, die für dieselben Angaben immer gleich ist: Eine Zeitleiste zeigt so an
/// jeder Stelle dasselbe Bild, egal wie sie dorthin gelangt ist
function Noise(Seed, Round: Int64): Double;
var
  H: UInt64;
begin
  H := (UInt64(Seed and $FFFFFF) * 2654435 + UInt64(Round and $FFFFFFFF)) and $FFFFFFFF;
  H := ((H xor (H shr 16)) * $45D9F3B) and $FFFFFFFF;
  H := ((H xor (H shr 16)) * $45D9F3B) and $FFFFFFFF;
  H := H xor (H shr 16);
  Result := H / 4294967295.0;
end;

/// Dasselbe mit weichen Übergängen zwischen den ganzen Zahlen
function SoftNoise(Seed: Integer; X: Double): Double;
var
  R: Int64;
  F, A: Double;
begin
  R := Floor(X);
  F := X - R;
  F := F * F * (3 - 2 * F);
  A := Noise(Seed, R);
  Result := A + (Noise(Seed, R + 1) - A) * F;
end;

function MoodValue(E: TEffect; Time: Double; Seed: Integer; Place: Double; out Color: TRGB): Double;
const
  DiscoHues: array [0 .. 1, 0 .. 2] of Double = ((0, 1 / 3, 2 / 3), (1 / 6, 1 / 2, 5 / 6));
var
  Round: Int64;
  F, V, W, At, D: Double;
  A, B: TRGB;
  I: Integer;
begin
  Round := Floor(Time);
  F := Time - Round;
  V := 1; // Helligkeit
  W := 0; // Anteil der zweiten Farbe
  case E.Shape of
    esFire:
      begin
        V := 0.55 * SoftNoise(Seed, Time * 1.4) + 0.45 * SoftNoise(Seed + 1000, Time * 7);
        V := EnsureRange((V - 0.15) / 0.7, 0, 1);
        W := V;
      end;
    esCandle:
      begin
        // Die Flamme steht fast still; in manchen Augenblicken erfasst sie ein Luftzug
        V := 1 - 0.25 * SoftNoise(Seed, Time * 1.5);
        W := EnsureRange((SoftNoise(Seed + 2000, Time * 0.5) - 0.6) / 0.25, 0, 1);
        V := V - W * 0.75 * SoftNoise(Seed + 1000, Time * 8);
        W := 0;
      end;
    esStorm:
      begin
        // Alle Geräte blitzen zusammen, aber verschieden hell. Der erste Blitz kommt sofort.
        V := 0;
        if (Round = 0) or (Noise(7001, Round) > 0.25) then
        begin
          At := 0.05;
          if Round > 0 then
            At := 0.05 + 0.6 * Noise(7002, Round);
          for I := 0 to 1 + Trunc(2.99 * Noise(7003, Round)) do
          begin
            D := F - At;
            if D >= 0 then
              V := Max(V, (0.6 + 0.4 * Noise(7010 + I, Round)) * Exp(-Max(0, D - 0.01) / 0.014));
            At := At + 0.018 + 0.05 * Noise(7020 + I, Round);
          end;
          if Seed > 0 then
            V := V * (0.35 + 0.65 * Noise(Seed, Round));
        end;
        W := Min(1, V * 3);
      end;
    esWater:
      begin
        W := 0.5 + 0.5 * Sin(TwoPi * (Time - Place + 0.4 * SoftNoise(Seed, Time * 2)));
        V := 0.5 + 0.5 * Sin(TwoPi * (Time * 1.5 - Place * 2 + 0.6 * SoftNoise(Seed + 1000, Time * 3)));
      end;
    esSunrise, esSunset:
      begin
        F := EnsureRange(Time, 0, 1);
        if E.Shape = esSunset then
          F := 1 - F;
        V := Power(F, 1.6);
        W := F * F * (3 - 2 * F);
      end;
    esTelevision:
      begin
        // Schnitte im Film: harte Wechsel in unregelmäßigen Abständen
        Round := Floor(Time * 1.6 + 0.6 * SoftNoise(Seed + 3000, Time * 1.6));
        V := 0.25 + 0.6 * Noise(Seed, Round) + 0.15 * SoftNoise(Seed + 1000, Time * 6);
        W := Noise(Seed + 2000, Round);
      end;
    esBrokenLamp:
      if (Round = 0) or (Noise(Seed, Round) > 0.35) then
      begin
        At := 0.4 * Noise(Seed + 1000, Round) * Ord(Round > 0);
        if (F >= At) and (F < At + 0.15 + 0.4 * Noise(Seed + 2000, Round)) and
          (Noise(Seed + 3000, Floor(Time * 40)) > 0.45) then
          V := 0;
      end;
    esPolice:
      begin
        // Doppelblitz, die Geräte im Wechsel
        W := Ord((Seed > 0) and not Odd(Seed));
        F := Frac(F + 0.5 * W);
        V := Ord((F < 0.12) or ((F >= 0.2) and (F < 0.32)));
      end;
    esBreathe: V := 0.5 - 0.5 * Cos(TwoPi * (Time - Place));
    esStars:
      begin
        At := Time + Noise(Seed, 0);
        Round := Floor(At);
        V := 0;
        if Noise(Seed + 1000, Round) > 0.5 then
          V := Power(Sin(Pi * Frac(At)), 4) * (0.5 + 0.5 * Noise(Seed + 2000, Round));
        W := Min(1, V * 2);
      end;
    esDisco:
      begin
        // Zwei Farbkreise im Wechsel, dadurch ändert sich die Farbe bei jedem Schlag
        Color := HsvToRgb(DiscoHues[Ord(Odd(Round)), Min(2, Trunc(3 * Noise(Seed, Round)))], 1, 1);
        V := 1 - 0.7 * F;
      end;
  end;
  if E.Shape <> esDisco then
  begin
    A := TRGB.FromInt(E.Color1);
    if Moods[E.Shape].ColorCount < 2 then
      W := 0;
    B := TRGB.FromInt(E.Color2);
    Color := TRGB.Create(A.R + (B.R - A.R) * W, A.G + (B.G - A.G) * W, A.B + (B.B - A.B) * W);
  end;
  Result := E.High * (E.Low + (1 - E.Low) * EnsureRange(V, 0, 1));
end;

type
  TEffectAxis = (axPan, axTilt, axDimmer, axRed, axGreen, axBlue, axCyan, axMagenta, axYellow, axWhite);

  TEffectParam = record
    Param: Integer;
    Axis: TEffectAxis;
    Phase: Double;
    Mirror: Boolean;
    Seed: Integer;
    Pixel: Boolean; // Helligkeit steckt in der Farbe
  end;

  TEffectPlayer = class(TKernelPlayer)
  public
    Params: TArray<TEffectParam>;
    Fixed: TArray<TKernelTarget>; // Dimmer und Shutter
    Data: TEffect; // eigene Kopie
    Path: TPath;
  private
    FPhase, FLast: Double;
    FLastBeat: Double;
    // Zuletzt berechnetes Gerät: Alle seine Kanäle folgen unmittelbar aufeinander
    FMoodSeed: Integer;
    FMoodTime, FMoodPlace, FMoodLevel: Double;
    FMoodColor: TRGB;
    function Value(const P: TEffectParam): Single;
    function MoodChannel(const P: TEffectParam): Single;
  public
    constructor Create(E: TEffect);
    destructor Destroy; override;
    procedure Start(Now: Double); override;
    function Step(Now: Double): Boolean; override;
    procedure TakeOver(Old: TKernelPlayer; Now: Double); override;
  end;

constructor TEffectPlayer.Create(E: TEffect);
begin
  inherited Create;
  FMoodSeed := -1;
  Data := TEffect.Create;
  Data.Target := E.Target;
  Data.Shape := E.Shape;
  Data.SizePan := E.SizePan;
  Data.SizeTilt := E.SizeTilt;
  Data.FixedCenter := E.FixedCenter;
  Data.CenterPan := E.CenterPan;
  Data.CenterTilt := E.CenterTilt;
  Data.Low := E.Low;
  Data.High := E.High;
  Data.Color1 := E.Color1;
  Data.Color2 := E.Color2;
  Data.Backwards := E.Backwards;
  Data.Width := E.Width;
  Data.CycleMs := E.CycleMs;
  Data.OnBeat := E.OnBeat;
  Data.CycleBeats := E.CycleBeats;
  Data.Speed := E.Speed;
  Data.FadeMs := E.FadeMs;
  ReleaseMs := E.ReleaseMs;
  Relative := (E.Target = etPosition) and not E.FixedCenter;
  BuildPath(E.Shape, E.Points, Path);
end;

destructor TEffectPlayer.Destroy;
begin
  Data.Free;
  inherited;
end;

function Sparkle(Seed: Integer; Round: Int64): Double;
var
  H: Cardinal;
begin
  // Gleichmäßig verteilte Zufallszahl aus Gerät und Runde, ohne gemeinsamen Zustand
  H := Cardinal((Int64(Seed) * 73856093) xor ((Round and $FFFFFFF) * 19349663)) and $7FFFFFFF;
  H := (H xor (H shr 13)) and $FFFF;
  H := (H * 40503 + 977) and $FFFF;
  Result := H / $FFFF;
end;

function TEffectPlayer.MoodChannel(const P: TEffectParam): Single;
begin
  if (P.Seed <> FMoodSeed) or (FPhase <> FMoodTime) or (P.Phase <> FMoodPlace) then
  begin
    FMoodSeed := P.Seed;
    FMoodTime := FPhase;
    FMoodPlace := P.Phase;
    FMoodLevel := MoodValue(Data, FPhase, P.Seed, P.Phase, FMoodColor);
  end;
  case P.Axis of
    axRed, axCyan: Result := FMoodColor.R;
    axGreen, axMagenta: Result := FMoodColor.G;
    axBlue, axYellow: Result := FMoodColor.B;
    // Die weiße LED hilft nur bei fast weißem Licht, sonst würde sie die Farbe auswaschen
    axWhite: Result := Max(0, Min(FMoodColor.R, Min(FMoodColor.G, FMoodColor.B)) * 2 - 1);
  else
    Exit(FMoodLevel);
  end;
  if P.Pixel then
    Result := Result * FMoodLevel;
  if P.Axis in [axCyan, axMagenta, axYellow] then
    Result := 1 - Result;
end;

function TEffectPlayer.Value(const P: TEffectParam): Single;
var
  Ph, S, T: Double;
  A, B: TPathPoint;
  I: Integer;
  C: TRGB;
begin
  if Data.Target = etMood then
    Exit(MoodChannel(P));
  Ph := FPhase;
  if Data.Backwards then
    Ph := -Ph;
  Ph := Ph - P.Phase;
  if (P.Axis = axDimmer) and (Data.Shape = esSparkle) then
  begin
    // Jedes Gerät blitzt zufällig auf und klingt ab, unabhängig vom Versatz
    T := FPhase + P.Seed * 0.37;
    if Sparkle(P.Seed, Floor(T)) > 0.6 then
      S := 1 - Frac(T)
    else
      S := 0;
    Exit(Data.Low + (Data.High - Data.Low) * S);
  end;
  Ph := Ph - Floor(Ph);
  case P.Axis of
    axPan, axTilt:
      begin
        S := Ph * PathSamples;
        I := Min(Trunc(S), PathSamples - 1);
        T := S - I;
        A := Path[I];
        B := Path[(I + 1) mod PathSamples];
        if P.Axis = axPan then
        begin
          S := (A.X + (B.X - A.X) * T) * Data.SizePan / 2;
          if P.Mirror then
            S := -S;
          if not Relative then
            S := S + Data.CenterPan;
        end
        else
        begin
          S := (A.Y + (B.Y - A.Y) * T) * Data.SizeTilt / 2;
          if not Relative then
            S := S + Data.CenterTilt;
        end;
        if not Relative then
          S := ClampAim(S);
        Result := S;
      end;
    axDimmer: Result := Data.Low + (Data.High - Data.Low) * WaveValue(Data.Shape, Ph);
  else
    C := EffectColor(Data, Ph);
    case P.Axis of
      axRed: Result := C.R;
      axGreen: Result := C.G;
      axBlue: Result := C.B;
      axCyan: Result := 1 - C.R;
      axMagenta: Result := 1 - C.G;
    else
      Result := 1 - C.B;
    end;
  end;
end;

procedure TEffectPlayer.Start(Now: Double);
var
  T: TArray<TKernelTarget>;
  I: Integer;
begin
  FLast := Now;
  FPhase := 0;
  FLastBeat := Beat;
  if Data.OnBeat then
    FPhase := Beat / Data.CycleBeats; // gemeinsamer Nullpunkt aller Effekte
  T := Copy(Fixed);
  for I := 0 to High(T) do
    T[I].FadeMs := Data.FadeMs;
  SetLength(T, Length(Fixed) + Length(Params));
  for I := 0 to High(Params) do
    T[Length(Fixed) + I] := TKernelTarget.Create(Params[I].Param, Value(Params[I]), Data.FadeMs);
  Show(T, Data.FadeMs, Now);
end;

function TEffectPlayer.Step(Now: Double): Boolean;
var
  I: Integer;
begin
  if Data.OnBeat then
    FPhase := FPhase + (Beat - FLastBeat) * Data.Speed / Data.CycleBeats
  else
    FPhase := FPhase + EnsureRange(Now - FLast, 0, 1000) * Data.Speed / Data.CycleMs;
  FLastBeat := Beat;
  FLast := Now;
  for I := 0 to High(Params) do
    SetLive(Params[I].Param, Value(Params[I]));
  Result := True;
end;

procedure TEffectPlayer.TakeOver(Old: TKernelPlayer; Now: Double);
var
  O: TEffectPlayer;
  Fade, I: Integer;
  Same: Boolean;
begin
  if not(Old is TEffectPlayer) then
  begin
    Start(Now);
    Exit;
  end;
  O := TEffectPlayer(Old);
  if (O.Data.Shape <> Data.Shape) and (Data.Target = etMood) then
  begin
    Start(Now); // ein Sonnenaufgang beginnt von vorn
    Exit;
  end;
  // Dieselben Kanäle: nahtlos weiter. Sonst neue Geräte weich dazunehmen.
  Same := (Length(O.Params) = Length(Params)) and SameTargets(O.Fixed, Fixed);
  for I := 0 to High(Params) do
    Same := Same and (O.Params[I].Param = Params[I].Param);
  Fade := Data.FadeMs;
  if not Same then
  begin
    Data.FadeMs := Min(Fade, 300);
    Start(Now);
    Data.FadeMs := Fade;
  end;
  FPhase := O.FPhase;
  FLast := O.FLast;
  FLastBeat := O.FLastBeat;
end;

function CreateEffectPlayer(Project: TProject; Patch: TPatch; E: TEffect): TKernelPlayer;
var
  P: TEffectPlayer;
  Cells: TArray<TLightCell>;
  I, N, K, Half, Count: Integer;
  Phase: Double;
  Mirror: Boolean;
  Open: TArray<TAttributeValue>;
  All: TArray<Integer>;
  Pixel: Boolean;
  Seed: Integer;
  Rank: TArray<Integer>; // Stelle in der Reihenfolge

  /// Liefert die Anzahl der Stellen. Was auf gleicher Höhe liegt, bekommt dieselbe Stelle
  function Arrange: Integer;
  const
    Near = 0.03;
  var
    Places, Own: TArray<Double>;
    K: Integer;
    V: Double;
  begin
    SetLength(Rank, Length(Cells));
    if E.Order = eoList then
    begin
      for K := 0 to High(Rank) do
        Rank[K] := K;
      Exit(Length(Cells));
    end;
    Own := CellPlaces(Cells, E.Order);
    Places := Copy(Own);
    TArray.Sort<Double>(Places);
    Result := 0;
    for V in Places do
      if (Result = 0) or (V - Places[Result - 1] > Near) then
      begin
        Places[Result] := V;
        Inc(Result);
      end;
    for K := 0 to High(Rank) do
    begin
      Rank[K] := Result - 1;
      while (Rank[K] > 0) and (Places[Rank[K]] > Own[K] + 1E-9) do
        Dec(Rank[K]);
    end;
  end;

  procedure Fix(const Values: TArray<TAttributeValue>);
  var
    A: TAttributeValue;
    Param: Integer;
  begin
    for A in Values do
      for Param in Patch.Find(Cells[I].Fixture.Id, A.Attribute) do
      begin
        P.Fixed := P.Fixed + [TKernelTarget.Create(Param, A.Value)];
        All := All + [Param];
      end;
  end;

  procedure Add(const Attribute: string; Axis: TEffectAxis);
  var
    EP: TEffectParam;
    Channel: Integer;
  begin
    for Channel in Patch.Find(Cells[I].Fixture.Id, Attribute) do
    begin
      EP.Param := Channel;
      EP.Axis := Axis;
      EP.Phase := Phase;
      EP.Mirror := Mirror;
      EP.Seed := Seed;
      EP.Pixel := Pixel;
      P.Params := P.Params + [EP];
      All := All + [Channel];
    end;
  end;

  /// Alle Kanäle dieser Art, manche Geräte haben zwei weiße LED-Gruppen
  procedure AddKind(Kind: TChannelKind; Axis: TEffectAxis);
  var
    C: TFixtureChannel;
  begin
    for C in Cells[I].Fixture.FixtureType.Channels do
      if C.Kind = Kind then
        Add(Cells[I].Key(C.Key), Axis);
  end;

  procedure AddMood;
  var
    T: TFixtureType;
    C: TFixtureChannel;
    HasDimmer: Boolean;
  begin
    T := Cells[I].Fixture.FixtureType;
    HasDimmer := T.Has(ckDimmer) or T.NeedsVirtualDimmer;
    Pixel := (Cells[I].Cell >= 0) or not HasDimmer;
    Open := nil;
    if Cells[I].Cell <= 0 then
      PutShutterOpen(Open, T);
    if T.Has(ckRed) or T.Has(ckCyan) then
    begin
      if not Pixel then
        Add('dimmer', axDimmer)
      else if HasDimmer and (Cells[I].Cell <= 0) then
        PutValue(Open, 'dimmer', 1);
      if T.Has(ckRed) then
      begin
        AddKind(ckRed, axRed);
        AddKind(ckGreen, axGreen);
        AddKind(ckBlue, axBlue);
        AddKind(ckWhite, axWhite);
        // Was eine Szene darunter eingeschaltet hat, würde die Farbe verfälschen
        for C in T.Channels do
          if C.Kind in AdditiveColorKinds - [ckRed, ckGreen, ckBlue, ckWhite] then
            PutValue(Open, Cells[I].Key(C.Key), 0);
      end
      else
      begin
        AddKind(ckCyan, axCyan);
        AddKind(ckMagenta, axMagenta);
        AddKind(ckYellow, axYellow);
      end;
    end
    else
    begin
      Add(Cells[I].Key('dimmer'), axDimmer);
      // Ein Farbrad bleibt auf der passendsten Farbe stehen, ständiges Drehen sähe schlecht aus
      if (Cells[I].Cell <= 0) and CanSetColor(T) and (E.Shape <> esDisco) then
        Open := Open + ColorToAttributes(T, TRGB.FromInt(IfThen(Moods[E.Shape].ColorCount > 1, E.Color2, E.Color1)));
    end;
    Fix(Open);
  end;

begin
  Cells := LightCells(Project, E.FixtureIds, E.Pixels and (E.Target <> etPosition));
  // Geräte ohne passende Eigenschaft zählen beim Versatz nicht mit
  N := 0;
  for I := 0 to High(Cells) do
    with Cells[I].Fixture.FixtureType do
    begin
      case E.Target of
        etPosition: if not Has(ckPan) and not Has(ckTilt) then Continue;
        etDimmer: if not Has(ckDimmer) and not NeedsVirtualDimmer then Continue;
        etColor: if not Has(ckRed) and not Has(ckCyan) then Continue;
        etMood:
          if not Has(ckRed) and not Has(ckCyan) and not Has(ckDimmer) and not NeedsVirtualDimmer then Continue;
      end;
      Cells[N] := Cells[I];
      Inc(N);
    end;
  SetLength(Cells, N);
  if N = 0 then
    case E.Target of
      etPosition: raise EPCDError.CreateFmt(Tr('Der Effekt "%s" braucht mindestens ein Gerät mit Pan und Tilt.'), [E.Name]);
      etDimmer: raise EPCDError.CreateFmt(Tr('Der Effekt "%s" braucht mindestens ein Gerät mit Dimmer.'), [E.Name]);
      etMood: raise EPCDError.CreateFmt(Tr('Der Effekt "%s" braucht mindestens ein Gerät mit Dimmer oder Farbmischung.'), [E.Name]);
    else
      raise EPCDError.CreateFmt(Tr('Der Effekt "%s" braucht mindestens ein Gerät mit Farbmischung.'), [E.Name]);
    end;

  P := TEffectPlayer.Create(E);
  Count := Arrange;
  // Zwischen zwei Lampen soll ein Lauflicht nicht verschwinden
  P.Data.Width := EnsureRange(E.Width, Min(1, 1.2 * E.Spread / Count), 1);
  Half := (Count + 1) div 2;
  for I := 0 to N - 1 do
  begin
    Mirror := E.Wings and (Rank[I] >= Half);
    if E.Wings then
    begin
      K := Min(Rank[I], Count - 1 - Rank[I]);
      Phase := E.Spread * K / Half;
    end
    else
      Phase := E.Spread * Rank[I] / Count;
    Pixel := False;
    Seed := I + 1;
    if (E.Target = etMood) and (E.Spread = 0) then
      Seed := 0; // alle Geräte gleich
    case E.Target of
      etMood: AddMood;
      etPosition:
        begin
          Add('pan', axPan);
          Add('tilt', axTilt);
        end;
      etDimmer: Add(Cells[I].Key('dimmer'), axDimmer);
      etColor:
        begin
          if Cells[I].Fixture.FixtureType.Has(ckRed) then
          begin
            Add(Cells[I].Key('r'), axRed);
            Add(Cells[I].Key('g'), axGreen);
            Add(Cells[I].Key('b'), axBlue);
          end
          else
          begin
            Add(Cells[I].Key('c'), axCyan);
            Add(Cells[I].Key('m'), axMagenta);
            Add(Cells[I].Key('y'), axYellow);
          end;
          if E.LightOn and (Cells[I].Cell <= 0) then
          begin
            Open := nil;
            if Cells[I].Fixture.FixtureType.Has(ckDimmer) or Cells[I].Fixture.FixtureType.NeedsVirtualDimmer then
              PutValue(Open, 'dimmer', 1);
            PutShutterOpen(Open, Cells[I].Fixture.FixtureType);
            Fix(Open);
          end;
        end;
    end;
  end;
  AddFootprint(P, All);
  Result := P;
end;

{ --- Knotensteuerung --- }

function NodeTargets(Project: TProject; Patch: TPatch; N: TNodeSet; FadeMs: Integer): TArray<TKernelTarget>;
var
  Ids: TArray<string>;
  F: TFixture;
  C: TLightCell;
  Node: TLightNode;
  R, G, B, W, A, Weight, D: Double;
  AV: TAttributeValue;
  Param: Integer;
  Rgb: TRGB;
begin
  Result := nil;
  Ids := N.FixtureIds;
  if Ids = nil then
    for F in Project.Fixtures do
      Ids := Ids + [F.Id];
  for C in LightCells(Project, Ids, True) do
  begin
    R := 0; G := 0; B := 0; W := 0; A := 0;
    for Node in N.Nodes do
    begin
      D := Hypot(C.X - Node.X, C.Y - Node.Y) / Node.Radius;
      if D >= 1 then
        Continue;
      Weight := (1 - Sqr(D)) * Node.Level; // volle Farbe in der Mitte, zum Rand hin auslaufend
      Rgb := TRGB.FromInt(Node.Color);
      R := R + Rgb.R * Weight;
      G := G + Rgb.G * Weight;
      B := B + Rgb.B * Weight;
      W := W + Node.White * Weight;
      A := A + Node.Amber * Weight;
    end;
    for AV in LightValues(C, TRGB.Create(Clamp01(R), Clamp01(G), Clamp01(B)), Clamp01(W), Clamp01(A)) do
      // Dimmer und Shutter eines Matrixgeräts gehören allen Zellen, einmal genügt
      if (C.Cell <= 0) or AV.Attribute.Contains('@') then
        for Param in Patch.Find(C.Fixture.Id, AV.Attribute) do
          Result := Result + [TKernelTarget.Create(Param, AV.Value, FadeMs)];
  end;
end;

{ --- Lauflicht-Assistent --- }

function BuildChaser(Project: TProject; const O: TChaserOptions): TArray<TSequenceStep>;
var
  Cells: TArray<TLightCell>;
  Order: TArray<TArray<Integer>>; // je Schritt die leuchtenden Punkte
  Steps: TArray<TSequenceStep>;
  N, I, K, Count, Half: Integer;
  Lit: TArray<Integer>;

  procedure AddStep(const Members: TArray<Integer>);
  begin
    Order := Order + [Members];
  end;

  function Run(First: Integer): TArray<Integer>;
  var
    W: Integer;
  begin
    Result := nil;
    for W := 0 to EnsureRange(O.Width, 1, N) - 1 do
      Result := Result + [(First + W) mod N];
  end;

  function PickColor(StepIndex, Member: Integer): Integer;
  begin
    Result := $FFFFFF;
    if O.Colors <> nil then
      if O.Pattern = cpOddEven then
        Result := O.Colors[Member mod Length(O.Colors)]
      else
        Result := O.Colors[StepIndex mod Length(O.Colors)];
  end;

  /// Letzter Schritt vor StepIndex (im Kreis), in dem der Punkt leuchtet
  function LastLit(StepIndex, Member: Integer): Integer;
  var
    Back, L: Integer;
  begin
    for Back := 0 to High(Order) do
    begin
      Result := (StepIndex - Back + Length(Order)) mod Length(Order);
      for L in Order[Result] do
        if L = Member then
          Exit;
    end;
    Result := -1;
  end;

  procedure Fill(var S: TSequenceStep; StepIndex: Integer);
  var
    Values: TScene;
    M, Lit: Integer;
    Dark, Dimmed: Boolean;
    A: TAttributeValue;
    Color: TRGB;
  begin
    Values := TScene.Create;
    try
      for M := 0 to N - 1 do
      begin
        Lit := LastLit(StepIndex, M);
        Dark := (Lit <> StepIndex) and (O.Background < 0);
        Dimmed := Dark and (Cells[M].Cell < 0) and
          (Cells[M].Fixture.FixtureType.Has(ckDimmer) or Cells[M].Fixture.FixtureType.NeedsVirtualDimmer);
        if Lit = StepIndex then
          Color := TRGB.FromInt(PickColor(StepIndex, M))
        else if not Dark then
          Color := TRGB.FromInt(O.Background)
        else if not Dimmed then
          Color := TRGB.Create(0, 0, 0)
        else if Lit >= 0 then
          // Dunkle Geräte behalten ihre Farbe, nur der Dimmer schließt. Sonst
          // würde die Farbe beim Abblenden sichtbar kippen.
          Color := TRGB.FromInt(PickColor(Lit, M))
        else
          Color := TRGB.Create(1, 1, 1);
        for A in LightValues(Cells[M], Color, 0, 0) do
          if Dimmed and (A.Attribute = 'dimmer') then
            Values.SetValue(Cells[M].Fixture.Id, A.Attribute, 0)
          else
            Values.SetValue(Cells[M].Fixture.Id, A.Attribute, A.Value);
      end;
      S.Values := Values.Values;
    finally
      Values.Free;
    end;
  end;

begin
  Cells := LightCells(Project, O.FixtureIds, O.Cells);
  N := Length(Cells);
  if N = 0 then
    raise EPCDError.Create(Tr('Wähle zuerst die Geräte für das Lauflicht aus.'));
  if (N < 2) and (O.Pattern <> cpColorChange) then
    raise EPCDError.Create(Tr('Für dieses Muster sind mindestens zwei Geräte nötig.'));
  Half := (N + 1) div 2;
  case O.Pattern of
    cpForward:
      for I := 0 to N - 1 do
        AddStep(Run(I));
    cpBackward:
      for I := N - 1 downto 0 do
        AddStep(Run(I));
    cpPingPong:
      begin
        Count := N - EnsureRange(O.Width, 1, N);
        for I := 0 to Count do
          AddStep(Run(I));
        for I := Count - 1 downto 1 do
          AddStep(Run(I));
      end;
    cpInward:
      for I := 0 to Half - 1 do
        AddStep([I, N - 1 - I]);
    cpOutward:
      for I := Half - 1 downto 0 do
        AddStep([I, N - 1 - I]);
    cpOddEven:
      for K := 0 to 1 do
      begin
        Lit := nil;
        for I := 0 to N - 1 do
          if I mod 2 = K then
            Lit := Lit + [I];
        AddStep(Lit);
      end;
    cpBuildUp:
      begin
        Lit := nil;
        for I := 0 to N - 1 do
        begin
          Lit := Lit + [I];
          AddStep(Copy(Lit));
        end;
        AddStep(nil);
      end;
    cpRandom:
      begin
        // Jedes Gerät kommt genau einmal je Durchlauf
        for I := 0 to N - 1 do
          Lit := Lit + [I];
        for I := N - 1 downto 1 do
        begin
          K := Random(I + 1);
          Count := Lit[I];
          Lit[I] := Lit[K];
          Lit[K] := Count;
        end;
        for I := 0 to N - 1 do
          AddStep(Run(Lit[I]));
      end;
    cpColorChange:
      begin
        for I := 0 to N - 1 do
          Lit := Lit + [I];
        for I := 0 to Max(1, Length(O.Colors)) - 1 do
          AddStep(Lit);
      end;
  end;
  SetLength(Steps, Length(Order));
  for I := 0 to High(Order) do
  begin
    Steps[I] := TSequenceStep.Create(O.FadeMs, O.HoldMs);
    Steps[I].Name := Tr('Schritt ') + (I + 1).ToString;
    Fill(Steps[I], I);
  end;
  Result := Steps;
end;

end.
