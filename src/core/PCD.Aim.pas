unit PCD.Aim;

{ Wohin ein Scheinwerfer im Raum strahlt. Grundlage für die 3D-Ansicht und für andere
  Programme, die einen Scheinwerfer auf eine Stelle der Bühne richten.

  Der Raum: x nach rechts und y nach vorne zum Publikum, beide ab der Ecke hinten links,
  z nach oben ab dem Bühnenboden, alles in Metern. }

interface

uses
  PCD.Types, PCD.Project;

type
  TVec = record
    X, Y, Z: Double;
    class function Create(AX, AY, AZ: Double): TVec; static;
    class operator Add(const A, B: TVec): TVec;
    class operator Subtract(const A, B: TVec): TVec;
    class operator Multiply(const A: TVec; K: Double): TVec;
    function Length: Double;
    function Normal: TVec;
    function Dot(const B: TVec): Double;
    function Cross(const B: TVec): TVec;
  end;

  TSurface = (sfFloor, sfCeiling, sfBack, sfLeft, sfRight, sfAudience);

  THit = record
    P: TVec;
    Surface: TSurface;
  end;

  /// Zusammenhang zwischen der Stellung eines Bewegtscheinwerfers (0..1) und seiner Richtung
  TAimModel = record
    Measured: Boolean; // aus der Bühnenkalibrierung bestimmt, sonst angenommen
    PanFactor, PanZero, TiltFactor, TiltZero: Double; // Grad
    Up: Boolean;
    /// So weit weicht das Gerät von der eingetragenen Lage ab (Meter) und so schräg hängt es (Bogenmaß)
    Shift: TVec;
    Roll, Pitch: Double;
    /// Pan und Tilt dürfen hier über 0..1 hinausgehen
    function Nearest(const Dir: TVec; NearPan, NearTilt: Double): TVec;
    function Direction(Pan, Tilt: Double): TVec;
    /// Alle Stellungen mit dieser Richtung. Near bevorzugt der Reihe nach die nächste
    function Settings(const Dir: TVec; NearPan, NearTilt: Double): TArray<TVec>;
  end;

  TBeam = record
    From, Dir: TVec;
    Angle: Double;  // Öffnungswinkel in Grad
    Exact: Boolean; // gemessen; sonst nach Aufgabe oder üblichen Drehwinkeln geschätzt
  end;

const
  SurfaceKeys: array [TSurface] of string = ('floor', 'ceiling', 'back wall', 'left wall', 'right wall', 'audience');
  /// So viele Meter vor der Bühne gehören zum Raum
  AudienceDepth = 6.0;

function PositionOf(F: TFixture): TVec;
function AimModel(Project: TProject; F: TFixture): TAimModel;
/// Wie TFixture.GetArea, bei der Bühnenkalibrierung zusätzlich mit der Umgebung der Bühne.
/// Wo es auf die Stellung ankommt, immer diese Funktion benutzen
function CurrentArea(Project: TProject; F: TFixture; out Area: TCalibration): Boolean;
/// Die andere Fläche: Bühnendecke für hängende, Bühnenboden für stehende Geräte
function SecondPlane(Project: TProject; F: TFixture): Double;
/// Liegt das Gerät fast in dieser Fläche, ist deren Mitte nicht zu treffen: nur vier Punkte
function SecondHasCenter(Project: TProject; F: TFixture): Boolean;
/// Vorschlag für die zweiten fünf Punkte, berechnet aus den ersten
function EstimateSecondArea(Project: TProject; F: TFixture): TCalibration;
/// Bühnenboden oder Bühnendecke: Darauf liegen die Ecken der Bühnenkalibrierung
function StagePlane(Project: TProject; F: TFixture): Double;
/// Ungefähre Bühnenkalibrierung aus Lage und Höhe, als Ausgangspunkt zum Einstellen
function EstimateStageArea(Project: TProject; F: TFixture): TCalibration;
/// Strahl eines Geräts; Pan und Tilt wie bedient, bei Geräten ohne Motoren ohne Bedeutung.
/// Raw: Es sind Stellungen des Geräts ohne Kalibrierung, so wie sie beim Kalibrieren gelten
function BeamOf(Project: TProject; F: TFixture; Pan, Tilt: Double; Raw: Boolean = False): TBeam;
/// Eingestellte oder nach der Aufgabe angenommene Richtung in Grad
procedure FixedAngles(Project: TProject; F: TFixture; out Tilt, Turn: Double);
function DirectionOf(Tilt, Turn: Double): TVec;
function HitRoom(Project: TProject; const From, Dir: TVec): THit;
/// Sucht Pan und Tilt, damit der Strahl durch Target geht. Verlangt CanPoint
function PointAt(Project: TProject; F: TFixture; const Target: TVec; out Pan, Tilt: Double): Boolean;

implementation

uses
  System.SysUtils, System.Math, System.Generics.Collections;

type
  /// Alles, wovon ein ausgewertetes Modell abhängt
  TModelKey = array [0 .. 31] of Double;

  TKnownModel = record
    Key: TModelKey;
    Model: TAimModel;
    Beyond: TArray<TAimPair>;
  end;

var
  // Die Ansichten fragen bei jedem Bild; benutzt nur der Hauptthread
  Known: TDictionary<string, TKnownModel>;

{ TVec }

class function TVec.Create(AX, AY, AZ: Double): TVec;
begin
  Result.X := AX;
  Result.Y := AY;
  Result.Z := AZ;
end;

class operator TVec.Add(const A, B: TVec): TVec;
begin
  Result := TVec.Create(A.X + B.X, A.Y + B.Y, A.Z + B.Z);
end;

class operator TVec.Subtract(const A, B: TVec): TVec;
begin
  Result := TVec.Create(A.X - B.X, A.Y - B.Y, A.Z - B.Z);
end;

class operator TVec.Multiply(const A: TVec; K: Double): TVec;
begin
  Result := TVec.Create(A.X * K, A.Y * K, A.Z * K);
end;

function TVec.Dot(const B: TVec): Double;
begin
  Result := X * B.X + Y * B.Y + Z * B.Z;
end;

function TVec.Cross(const B: TVec): TVec;
begin
  Result := TVec.Create(Y * B.Z - Z * B.Y, Z * B.X - X * B.Z, X * B.Y - Y * B.X);
end;

function TVec.Length: Double;
begin
  Result := Sqrt(Dot(Self));
end;

function TVec.Normal: TVec;
var
  L: Double;
begin
  L := Length;
  if L < 1E-9 then
    Exit(TVec.Create(0, 0, -1));
  Result := Self * (1 / L);
end;

{ TAimModel }

/// Aufhängung schräg: erst um die Achse zum Publikum, dann um die Querachse
function Lean3(const V: TVec; Roll, Pitch: Double): TVec;
var
  SR, CR, SP, CP, Z: Double;
begin
  SinCos(Roll, SR, CR);
  SinCos(Pitch, SP, CP);
  Z := V.Z * CR - V.X * SR;
  Result := TVec.Create(V.X * CR + V.Z * SR, V.Y * CP - Z * SP, V.Y * SP + Z * CP);
end;

function Unlean3(const V: TVec; Roll, Pitch: Double): TVec;
var
  SR, CR, SP, CP, Z: Double;
begin
  SinCos(Roll, SR, CR);
  SinCos(Pitch, SP, CP);
  Z := V.Z * CP - V.Y * SP;
  Result := TVec.Create(V.X * CR - Z * SR, V.Y * CP + V.Z * SP, V.X * SR + Z * CR);
end;

function TAimModel.Direction(Pan, Tilt: Double): TVec;
var
  SA, CA, ST, CT: Double;
begin
  SinCos(DegToRad(Pan * PanFactor + PanZero), SA, CA);
  SinCos(DegToRad(Tilt * TiltFactor + TiltZero), ST, CT);
  Result := Lean3(TVec.Create(ST * SA, ST * CA, IfThen(Up, CT, -CT)), Roll, Pitch);
end;

/// Neigung gegen die Senkrechte und Himmelsrichtung, beides in Grad
procedure Angles(const Dir: TVec; Up: Boolean; out Tilt, Turn: Double);
begin
  Tilt := RadToDeg(ArcTan2(Hypot(Dir.X, Dir.Y), IfThen(Up, Dir.Z, -Dir.Z)));
  Turn := RadToDeg(ArcTan2(Dir.X, Dir.Y));
end;

function TAimModel.Settings(const Dir: TVec; NearPan, NearTilt: Double): TArray<TVec>;
var
  Lean, Turn: Double;
  List: TArray<TVec>;

  procedure Add(P, T: Double);
  var
    V: TVec;
    I: Integer;
  begin
    if not InRange(P, -0.002, 1.002) or not InRange(T, -0.002, 1.002) then
      Exit;
    V := TVec.Create(Clamp01(P), Clamp01(T), Hypot((P - NearPan) * PanFactor, (T - NearTilt) * TiltFactor));
    I := 0;
    while (I < System.Length(List)) and (List[I].Z <= V.Z) do
      Inc(I);
    Insert(V, List, I);
  end;

var
  Flip, K: Integer;
  T: Double;
begin
  List := nil;
  Angles(Unlean3(Dir, Roll, Pitch), Up, Lean, Turn);
  for Flip := 0 to 1 do
  begin
    T := (IfThen(Flip = 0, Lean, -Lean) - TiltZero) / TiltFactor;
    for K := -4 to 4 do
      Add((Turn + 180 * Flip + 360 * K - PanZero) / PanFactor, T);
    if Lean < 0.5 then // genau senkrecht ist Pan gleichgültig
      Add(NearPan, T);
  end;
  Result := List;
end;

function TAimModel.Nearest(const Dir: TVec; NearPan, NearTilt: Double): TVec;
var
  Lean, Turn, P, T, D: Double;
  Flip: Integer;
begin
  Angles(Unlean3(Dir, Roll, Pitch), Up, Lean, Turn);
  Result := TVec.Create(NearPan, NearTilt, MaxDouble);
  for Flip := 0 to 1 do
  begin
    P := Turn + 180 * Flip - PanZero;
    P := (P + 360 * Round((NearPan * PanFactor - P) / 360)) / PanFactor;
    T := (IfThen(Flip = 0, Lean, -Lean) - TiltZero) / TiltFactor;
    D := Hypot((P - NearPan) * PanFactor, (T - NearTilt) * TiltFactor);
    if D < Result.Z then
      Result := TVec.Create(P, T, D);
  end;
end;

{ --- Bühnenkalibrierung auswerten --- }

function PositionOf(F: TFixture): TVec;
begin
  Result := TVec.Create(F.X, F.Y, F.Z);
end;

function StagePlane(Project: TProject; F: TFixture): Double;
begin
  if F.Hanging then
    Result := 0
  else
    Result := Max(Project.StageHeight, F.Z + 1);
end;

function SecondPlane(Project: TProject; F: TFixture): Double;
begin
  if F.Hanging then
    Result := Project.StageHeight
  else
    Result := 0;
end;

function SecondHasCenter(Project: TProject; F: TFixture): Boolean;
begin
  Result := Abs(SecondPlane(Project, F) - F.Z) >= 1;
end;

/// Punkt 0..3 = Ecken, 4 = Mitte, 5..9 dasselbe auf der zweiten Fläche
function CornerPoint(Project: TProject; F: TFixture; Index: Integer): TVec;
begin
  Result := TVec.Create(Project.StageWidth / 2, Project.StageDepth / 2, StagePlane(Project, F));
  if Index >= 5 then
    Result.Z := SecondPlane(Project, F);
  Index := Index mod 5;
  if Index < 4 then
  begin
    Result.X := Project.StageWidth * Ord(Index in [1, 2]);
    Result.Y := Project.StageDepth * Ord(Index >= 2);
  end;
end;

/// Stellung des Geräts am Punkt Index, gezählt wie bei CornerPoint
procedure CornerSetting(F: TFixture; Index: Integer; out Pan, Tilt: Double);
var
  Area: TCalibration;
begin
  if Index < 5 then
    Area := F.StageArea
  else
    Area := F.SecondArea;
  Index := Index mod 5;
  if Index < 4 then
  begin
    Pan := Area.Pan[Index];
    Tilt := Area.Tilt[Index];
  end
  else
    Area.Map(0.5, 0.5, Pan, Tilt);
end;

function AssumedModel(F: TFixture): TAimModel;
begin
  Result := Default(TAimModel);
  // Mittelstellung = senkrecht; Tilt nach unten auf der Fläche kippt zum Publikum
  Result.Measured := False;
  Result.PanFactor := F.PanRange;
  Result.PanZero := -F.PanRange / 2 - F.Rotation;
  Result.TiltFactor := F.TiltRange;
  Result.TiltZero := -F.TiltRange / 2;
  Result.Up := not F.Hanging;
end;

/// Gerade durch die Punkte, gewichtet
procedure FitLine(const X, Y, W: array of Double; out A, B: Double);
var
  I: Integer;
  S, SX, SY, SXX, SXY, D: Double;
begin
  S := 0; SX := 0; SY := 0; SXX := 0; SXY := 0;
  for I := 0 to High(X) do
  begin
    S := S + W[I];
    SX := SX + W[I] * X[I];
    SY := SY + W[I] * Y[I];
    SXX := SXX + W[I] * X[I] * X[I];
    SXY := SXY + W[I] * X[I] * Y[I];
  end;
  D := S * SXX - SX * SX;
  A := 0;
  if Abs(D) > 1E-12 then
    A := (S * SXY - SX * SY) / D;
  B := 0;
  if S > 1E-12 then
    B := (SY - A * SX) / S;
end;

/// Verbessert ein ungefähr passendes Modell (Gauß-Newton-Verfahren). Außer den Drehwinkeln darf es
/// auch Lage und Schräghang des Geräts etwas ändern, denn die sind selten genau eingetragen.
/// Cost bewertet das Ergebnis, Worst ist der größte Fehler an einem der Punkte in Grad
procedure Refine(Project: TProject; F: TFixture; var M: TAimModel; out Cost, Worst: Double);
const
  Unknowns = 9;
  // So weit weichen Drehbereich (Grad), Lage (Meter) und Schräghang (Bogenmaß) üblicherweise ab
  UsualRange = 60;
  UsualShift = 0.7;
  UsualLean = 0.03;
  /// So genau trifft man beim Einstellen einen Punkt (Meter)
  Careful = 0.25;
type
  TValues = array [0 .. Unknowns - 1] of Double;
  TResiduals = array [0 .. 9 * 3 + 2 + 7] of Double;
var
  Count: Integer;
  Pan, Tilt: array [0 .. 9] of Double;
  Used: array [0 .. 9] of Boolean;

  function ModelOf(const V: TValues): TAimModel;
  begin
    Result := M;
    Result.PanFactor := V[0];
    Result.PanZero := V[1];
    Result.TiltFactor := V[2];
    Result.TiltZero := V[3];
    Result.Shift := TVec.Create(V[4], V[5], V[6]);
    Result.Roll := V[7];
    Result.Pitch := V[8];
  end;

  procedure Residuals(const V: TValues; out R: TResiduals; out Cost, Worst: Double);
  var
    X: TAimModel;
    I: Integer;
    W, D: TVec;
    Scale: Double;
  begin
    R := Default(TResiduals);
    X := ModelOf(V);
    Worst := 0;
    for I := 0 to Count - 1 do
      if Used[I] then
      begin
        W := CornerPoint(Project, F, I) - PositionOf(F) - X.Shift;
        Scale := Max(1, W.Length) / Careful;
        D := W.Normal - X.Direction(Pan[I], Tilt[I]);
        // Nah am Gerät machen schon wenige Zentimeter viele Grad aus
        Worst := Max(Worst, Min(RadToDeg(D.Length), D.Length * Scale * Careful * 8));
        R[I * 3] := D.X * Scale;
        R[I * 3 + 1] := D.Y * Scale;
        R[I * 3 + 2] := D.Z * Scale;
      end;
    I := 30;
    R[I] := (Abs(V[0]) - F.PanRange) / UsualRange;
    R[I + 1] := (V[2] - F.TiltRange) / UsualRange;
    R[I + 2] := V[4] / UsualShift;
    R[I + 3] := V[5] / UsualShift;
    R[I + 4] := V[6] / UsualShift;
    R[I + 5] := V[7] / UsualLean;
    R[I + 6] := V[8] / UsualLean;
    Cost := 0;
    for I := 0 to High(R) do
      Cost := Cost + Sqr(R[I]);
  end;

const
  Delta: TValues = (0.01, 0.01, 0.01, 0.01, 0.001, 0.001, 0.001, 0.0001, 0.0001);
var
  V, Try_, Step: TValues;
  R, R2: TResiduals;
  J: array [0 .. Unknowns - 1] of TResiduals;
  A: array [0 .. Unknowns - 1, 0 .. Unknowns] of Double;
  Round_, I, K, N, P: Integer;
  S, NewCost, NewWorst, Damping: Double;
begin
  Count := IfThen(F.SecondReady, 10, 5);
  for I := 0 to Count - 1 do
  begin
    CornerSetting(F, I, Pan[I], Tilt[I]);
    Used[I] := (I < 9) or SecondHasCenter(Project, F);
  end;
  V[0] := M.PanFactor;
  V[1] := M.PanZero;
  V[2] := M.TiltFactor;
  V[3] := M.TiltZero;
  for I := 4 to 8 do
    V[I] := 0;
  Residuals(V, R, Cost, Worst);
  Damping := 1E-4;
  for Round_ := 1 to 30 do
  begin
    for K := 0 to Unknowns - 1 do
    begin
      Try_ := V;
      Try_[K] := Try_[K] + Delta[K];
      Residuals(Try_, R2, NewCost, NewWorst);
      for I := 0 to High(R) do
        J[K][I] := (R2[I] - R[I]) / Delta[K];
    end;
    for K := 0 to Unknowns - 1 do
    begin
      for N := 0 to Unknowns - 1 do
      begin
        S := 0;
        for I := 0 to High(R) do
          S := S + J[K][I] * J[N][I];
        A[K, N] := S;
      end;
      A[K, K] := A[K, K] * (1 + Damping) + 1E-9;
      S := 0;
      for I := 0 to High(R) do
        S := S - J[K][I] * R[I];
      A[K, Unknowns] := S;
    end;
    // Gleichungssystem auflösen; die Matrix ist positiv, Zeilentausch ist nicht nötig
    for K := 0 to Unknowns - 1 do
      for N := K + 1 to Unknowns - 1 do
      begin
        S := A[N, K] / A[K, K];
        for P := K to Unknowns do
          A[N, P] := A[N, P] - S * A[K, P];
      end;
    for K := Unknowns - 1 downto 0 do
    begin
      S := A[K, Unknowns];
      for N := K + 1 to Unknowns - 1 do
        S := S - A[K, N] * Step[N];
      Step[K] := S / A[K, K];
    end;
    for K := 0 to Unknowns - 1 do
      Try_[K] := V[K] + Step[K];
    Residuals(Try_, R2, NewCost, NewWorst);
    if NewCost < Cost then
    begin
      S := Cost - NewCost;
      V := Try_;
      R := R2;
      Cost := NewCost;
      Worst := NewWorst;
      Damping := Max(1E-7, Damping / 10);
      if S < 1E-7 then
        Break;
    end
    else
    begin
      Damping := Damping * 10;
      if Damping > 1E3 then
        Break;
    end;
  end;
  M := ModelOf(V);
end;

/// Aus den Punkten ergeben sich Drehbereich und Nullstellung beider Achsen. Welche von
/// mehreren gleichwertigen Stellungen jeweils gewählt wurde, muss dabei probiert werden
function FitModel(Project: TProject; F: TFixture; out M: TAimModel): Boolean;
const
  Points = 4;
  RoughError = 25; // Grad, vor dem Verbessern
  MaxError = 5;    // Grad, danach
  Candidates = 6;
var
  List: array [0 .. Candidates] of TAimModel; // die besten Ansätze, der beste zuerst
  Costs: array [0 .. Candidates] of Double;
  LastFlip: array [0 .. Candidates] of Integer;
  Found, At, FlipAt: Integer;
  X: TAimModel;
  I, Flip, Step, Sign, Heavy: Integer;
  Pan, Tilt, Lean, Turn, L, T, W, One: array [0 .. Points] of Double;
  A, B, C, D, Guess, Base, Error, Worst, Cost, Best: Double;
begin
  Result := False;
  M := AssumedModel(F);
  for I := 0 to Points do
  begin
    CornerSetting(F, I, Pan[I], Tilt[I]);
    Angles(CornerPoint(Project, F, I) - PositionOf(F), M.Up, Lean[I], Turn[I]);
    // Nahe der Senkrechten sagt Pan kaum etwas aus
    W[I] := Sqr(Sin(DegToRad(Lean[I])));
    One[I] := 1;
  end;
  Heavy := 0;
  for I := 1 to Points do
    if W[I] > W[Heavy] then
      Heavy := I;
  Found := 0;
  X := M;
  for Flip := 0 to 31 do
  begin
    for I := 0 to Points do
      L[I] := IfThen(Odd(Flip shr I), -Lean[I], Lean[I]);
    FitLine(Tilt, L, One, C, D);
    if not InRange(C, 70, 450) then
      Continue;
    for Sign := 0 to 1 do
      for Step := 18 to 80 do
      begin
        Guess := Step * 10 * (1 - 2 * Sign);
        Base := Turn[Heavy] + 180 * ((Flip shr Heavy) and 1) - Guess * Pan[Heavy];
        for I := 0 to Points do
        begin
          T[I] := Turn[I] + 180 * ((Flip shr I) and 1);
          T[I] := T[I] + 360 * Round((Guess * Pan[I] + Base - T[I]) / 360);
        end;
        FitLine(Pan, T, W, A, B);
        if not InRange(Abs(A), 150, 850) then
          Continue;
        Worst := 0;
        Cost := 0;
        for I := 0 to Points do
        begin
          Error := Sqr(C * Tilt[I] + D - L[I]) + Sqr(A * Pan[I] + B - T[I]) * W[I];
          Worst := Max(Worst, Error);
          Cost := Cost + Error;
        end;
        // Bei gleich guten Lösungen die mit üblichem Drehbereich
        Cost := Cost + 0.002 * (Abs(Abs(A) - F.PanRange) + Abs(C - F.TiltRange));
        if Worst > Sqr(RoughError) then
          Continue;
        X.PanFactor := A;
        X.PanZero := B;
        X.TiltFactor := C;
        X.TiltZero := D;
        // Je Auswahl der Stellungen und Drehsinn genügt der beste Ansatz
        FlipAt := Flip * 2 + Ord(A < 0);
        At := 0;
        while (At < Found) and (LastFlip[At] <> FlipAt) do
          Inc(At);
        if At < Found then
        begin
          if Costs[At] <= Cost then
            Continue;
        end
        else if Found < Candidates then
          Inc(Found)
        else
        begin
          At := Candidates - 1;
          if Costs[At] <= Cost then
            Continue;
        end;
        while (At > 0) and (Costs[At - 1] > Cost) do
        begin
          List[At] := List[At - 1];
          Costs[At] := Costs[At - 1];
          LastFlip[At] := LastFlip[At - 1];
          Dec(At);
        end;
        List[At] := X;
        Costs[At] := Cost;
        LastFlip[At] := FlipAt;
      end;
  end;
  Best := MaxDouble;
  for I := 0 to Found - 1 do
  begin
    X := List[I];
    Refine(Project, F, X, Cost, Worst);
    if (Worst <= MaxError) and (Cost < Best) then
    begin
      Best := Cost;
      M := X;
      Result := True;
    end;
  end;
  M.Measured := Result;
end;

/// Stellungen für die Umgebung der Bühne, als wäre der Raum aufgeklappt: Hinter dem hinteren und den
/// seitlichen Rändern geht es die Wände hinauf (bei stehenden Geräten von der Decke herab), vor dem
/// vorderen Rand ins Publikum in Kopfhöhe. An den Rändern schließt alles genau an das Viereck an.
/// Einmal ganz um das Gerät herum gibt es immer eine Naht, an der es umspringen muss. Sie liegt in der
/// Mitte der Seite, deren Ecken verschiedene von mehreren gleichwertigen Stellungen benutzen.
/// Leer, wenn es nicht geht, etwa bei einem Gerät weit vor der Bühne
function BeyondStage(Project: TProject; F: TFixture; const M: TAimModel): TArray<TAimPair>;
const
  Ring = (BeyondSize - 1 - BeyondSteps) div 2;
  Last = Ring + BeyondSteps;
  FadeOut = 0.35; // so weit hinter dem Rand gilt nur noch das Modell
  MaxGap = 25;    // Grad: so gut muss das Modell an den Ecken passen
  HeadHeight = 1.2;
  FromWall = 1.0; // näher am Gerät würde die Rechnung mit der Wand ungenau
  CX: array [0 .. 4] of Integer = (Ring, Last, Last, Ring, Ring);
  CY: array [0 .. 4] of Integer = (Ring, Ring, Last, Last, Ring);
var
  From: TVec;
  Plane: Double;

  /// Abstand vom Rand der Bühne in Gitterfeldern
  function Outside(V: Integer): Integer;
  begin
    Result := Max(0, Max(Ring - V, V - Last));
  end;

  function Inward(V: Integer): Integer;
  begin
    Result := V + Ord(V < Ring) - Ord(V > Last);
  end;

  function Target(X, Y: Integer): TVec;
  var
    Up, Front, Room: Double;
  begin
    Result.X := (EnsureRange(X, Ring, Last) - Ring) / BeyondSteps * Project.StageWidth;
    Result.Y := (EnsureRange(Y, Ring, Last) - Ring) / BeyondSteps * Project.StageDepth;
    Result.Z := Plane;
    Front := Max(0, Y - Last) / BeyondSteps * Project.StageDepth;
    Result.Y := Result.Y + Front;
    Result.Z := Result.Z + EnsureRange(HeadHeight - Plane, -Front, Front);
    // Weg an der Wand entlang. Hängt das Gerät dicht davor, weicht die gedachte Wand etwas zurück
    Up := Outside(X) / BeyondSteps * Project.StageWidth + Max(0, Ring - Y) / BeyondSteps * Project.StageDepth;
    Result.Z := Result.Z + IfThen(M.Up, -Up, Up);
    if X < Ring then
      Room := From.X
    else
      Room := Project.StageWidth - From.X;
    if Outside(X) > 0 then
      Result.X := Result.X + EnsureRange(FromWall - Room, 0, Up / 2) * Sign(X - Ring);
    if Y < Ring then
      Result.Y := Result.Y - EnsureRange(FromWall - From.Y, 0, Up / 2);
    Result := Result - From;
  end;

var
  Aims: TArray<TVec>; // nur das Modell
  Grid: TArray<TAimPair>;
  Edge: TCalibration;

  /// Von einer Ecke am Rand entlang bis zur Mitte der Seite
  procedure Walk(Corner, Other: Integer);
  var
    I, X, Y: Integer;
    P: TVec;
  begin
    P := Aims[CY[Corner] * BeyondSize + CX[Corner]];
    for I := 1 to BeyondSteps div 2 do
    begin
      X := CX[Corner] + (CX[Other] - CX[Corner]) * I div BeyondSteps;
      Y := CY[Corner] + (CY[Other] - CY[Corner]) * I div BeyondSteps;
      P := M.Nearest(Target(X, Y), P.X, P.Y);
      Aims[Y * BeyondSize + X] := P;
    end;
  end;

var
  X, Y, D, N, EX, EY: Integer;
  P, T, K: Double;
  Before, Border: TVec;
begin
  Result := nil;
  Edge := F.StageArea;
  Edge.Beyond := nil;
  Plane := StagePlane(Project, F);
  From := PositionOf(F) + M.Shift;
  if not InRange(From.X, -FromWall, Project.StageWidth + FromWall) or
    not InRange(From.Y, -FromWall, Project.StageDepth + FromWall) then
    Exit;
  SetLength(Grid, BeyondSize * BeyondSize);
  SetLength(Aims, BeyondSize * BeyondSize);
  for N := 0 to 3 do
  begin
    Before := M.Nearest(Target(CX[N], CY[N]), Edge.Pan[N], Edge.Tilt[N]);
    Aims[CY[N] * BeyondSize + CX[N]] := Before;
    if Before.Z > MaxGap then
      Exit;
  end;
  for N := 0 to 3 do
  begin
    Walk(N, (N + 1) mod 4);
    Walk((N + 1) mod 4, N);
  end;
  for D := 0 to Ring do
    for Y := Ring - D to Last + D do
      for X := Ring - D to Last + D do
      begin
        if Max(Outside(X), Outside(Y)) <> D then
          Continue;
        N := Y * BeyondSize + X;
        EX := EnsureRange(X, Ring, Last);
        EY := EnsureRange(Y, Ring, Last);
        Edge.Follow((EX - Ring) / BeyondSteps, (EY - Ring) / BeyondSteps, P, T);
        if D > 0 then
        begin
          Before := Aims[Inward(Y) * BeyondSize + Inward(X)];
          Aims[N] := M.Nearest(Target(X, Y), Before.X, Before.Y);
          Border := Aims[EY * BeyondSize + EX];
          K := Max(0, 1 - Hypot(X - EX, Y - EY) / BeyondSteps / FadeOut);
          P := Aims[N].X + (P - Border.X) * K;
          T := Aims[N].Y + (T - Border.Y) * K;
        end;
        Grid[N].Pan := P;
        Grid[N].Tilt := T;
      end;
  Result := Grid;
end;

/// Modell und Umgebung der Bühne; gerechnet wird nur, wenn sich etwas geändert hat
function KnownOf(Project: TProject; F: TFixture): TKnownModel;
var
  Key: TModelKey;
  I: Integer;
begin
  for I := 0 to 3 do
  begin
    Key[I] := F.StageArea.Pan[I];
    Key[4 + I] := F.StageArea.Tilt[I];
  end;
  Key[8] := F.StageArea.PanCenter;
  Key[9] := F.StageArea.TiltCenter;
  Key[10] := F.X;
  Key[11] := F.Y;
  Key[12] := F.Z;
  Key[13] := Project.StageWidth;
  Key[14] := Project.StageDepth;
  Key[15] := Project.StageHeight;
  Key[16] := F.PanRange;
  Key[17] := F.TiltRange;
  Key[18] := F.Rotation;
  for I := 19 to 31 do
    Key[I] := 0;
  if F.SecondReady then
  begin
    Key[19] := 1;
    for I := 0 to 3 do
    begin
      Key[20 + I] := F.SecondArea.Pan[I];
      Key[24 + I] := F.SecondArea.Tilt[I];
    end;
    Key[28] := F.SecondArea.PanCenter;
    Key[29] := F.SecondArea.TiltCenter;
  end;
  if Known.TryGetValue(F.Id, Result) and CompareMem(@Result.Key, @Key, SizeOf(Key)) then
    Exit;
  Result.Key := Key;
  Result.Beyond := nil;
  if FitModel(Project, F, Result.Model) then
    Result.Beyond := BeyondStage(Project, F, Result.Model)
  else
    Result.Model := AssumedModel(F);
  Known.AddOrSetValue(F.Id, Result);
end;

function AimModel(Project: TProject; F: TFixture): TAimModel;
begin
  if F.CanPoint then
    Result := KnownOf(Project, F).Model
  else
    Result := AssumedModel(F);
end;

function CurrentArea(Project: TProject; F: TFixture; out Area: TCalibration): Boolean;
begin
  Result := F.GetArea(Area);
  if F.CanAim then
    Area.Beyond := KnownOf(Project, F).Beyond;
end;

function EstimateSecondArea(Project: TProject; F: TFixture): TCalibration;
var
  M: TAimModel;
  I: Integer;
  P, T: Double;
  S: TVec;
begin
  Result := TCalibration.Create('');
  M := AimModel(Project, F);
  for I := 0 to 4 do
  begin
    CornerSetting(F, I, P, T);
    S := M.Nearest(CornerPoint(Project, F, 5 + I) - PositionOf(F) - M.Shift, P, T);
    if I < 4 then
    begin
      Result.Pan[I] := Clamp01(S.X);
      Result.Tilt[I] := Clamp01(S.Y);
    end
    else
    begin
      Result.PanCenter := Clamp01(S.X) - BetweenCorners(Result.Pan, 0.5, 0.5);
      Result.TiltCenter := Clamp01(S.Y) - BetweenCorners(Result.Tilt, 0.5, 0.5);
    end;
  end;
end;

function EstimateStageArea(Project: TProject; F: TFixture): TCalibration;
const
  Grid = 4;
var
  M: TAimModel;
  Choice: array [0 .. 4] of TArray<TVec>;
  Wanted: array [0 .. Grid, 0 .. Grid] of TVec;
  Area: TCalibration;
  I, K, N, Count, X, Y: Integer;
  P, T, Cost, Best: Double;
  Missing: Boolean;
begin
  Result := F.StageArea;
  M := AssumedModel(F);
  Count := 1;
  Missing := False;
  for I := 0 to 4 do
  begin
    Choice[I] := M.Settings(CornerPoint(Project, F, I) - PositionOf(F), 0.5, 0.5);
    if Length(Choice[I]) > 4 then
      SetLength(Choice[I], 4);
    Missing := Missing or (Choice[I] = nil);
    Count := Count * Length(Choice[I]);
  end;
  if Missing then
    Exit;
  for X := 0 to Grid do
    for Y := 0 to Grid do
      Wanted[X, Y] := (TVec.Create(X / Grid * Project.StageWidth, Y / Grid * Project.StageDepth, StagePlane(Project, F)) -
        PositionOf(F)).Normal;
  // Jede Richtung geht mit mehreren Stellungen. Gesucht ist die Auswahl, bei der auch die Stellen
  // zwischen den fünf Punkten am besten stimmen
  Area := Result;
  Best := MaxDouble;
  for N := 0 to Count - 1 do
  begin
    K := N;
    for I := 0 to 3 do
    begin
      Area.Pan[I] := Choice[I][K mod Length(Choice[I])].X;
      Area.Tilt[I] := Choice[I][K mod Length(Choice[I])].Y;
      K := K div Length(Choice[I]);
    end;
    Area.PanCenter := Choice[4][K].X - BetweenCorners(Area.Pan, 0.5, 0.5);
    Area.TiltCenter := Choice[4][K].Y - BetweenCorners(Area.Tilt, 0.5, 0.5);
    // Kleiner Zuschlag, damit unter gleich guten die Stellung nahe der Mitte gewinnt
    Cost := 0;
    for I := 0 to 3 do
      Cost := Cost + 0.02 * (Sqr(Area.Pan[I] - 0.5) + Sqr(Area.Tilt[I] - 0.5));
    for X := 0 to Grid do
      for Y := 0 to Grid do
        if Cost < Best then
        begin
          Area.Map(X / Grid, Y / Grid, P, T);
          Cost := Cost + 1 - M.Direction(P, T).Dot(Wanted[X, Y]);
        end;
    if Cost < Best then
    begin
      Best := Cost;
      Result := Area;
    end;
  end;
end;

{ --- Richtungen --- }

function DirectionOf(Tilt, Turn: Double): TVec;
var
  SA, CA, ST, CT: Double;
begin
  SinCos(DegToRad(Turn), SA, CA);
  SinCos(DegToRad(Tilt), ST, CT);
  Result := TVec.Create(ST * SA, ST * CA, -CT);
end;

procedure FixedAngles(Project: TProject; F: TFixture; out Tilt, Turn: Double);

  procedure Toward(X, Y, Z: Double);
  begin
    Angles(TVec.Create(X, Y, Z) - PositionOf(F), False, Tilt, Turn);
  end;

begin
  Tilt := F.AimTilt;
  Turn := F.AimTurn;
  if F.Aimed then
    Exit;
  Tilt := IfThen(F.Hanging, 0, 180);
  Turn := 0;
  case F.Role of
    frFront: Toward(F.X, Project.StageDepth * 0.45, 1);
    frSide: Toward(Project.StageWidth / 2, F.Y, 1);
    frBack: Tilt := IfThen(F.Hanging, 45, 135);
  end;
end;

/// Ohne brauchbares Modell gilt der Ort, den Pan und Tilt auf Boden oder Decke bedeuten
function PlaneDirection(Project: TProject; F: TFixture; Pan, Tilt: Double): TVec;
begin
  Result := (TVec.Create(Pan * Project.StageWidth, Tilt * Project.StageDepth, StagePlane(Project, F)) - PositionOf(F)).Normal;
end;

function BeamOf(Project: TProject; F: TFixture; Pan, Tilt: Double; Raw: Boolean): TBeam;
var
  Area: TCalibration;
  M: TAimModel;
  P, T, X, Y: Double;
begin
  Result.From := PositionOf(F);
  Result.Angle := F.BeamAngle;
  Result.Exact := False;
  if not F.CanCalibrate then
  begin
    FixedAngles(Project, F, P, T);
    Result.Dir := DirectionOf(P, T);
    Result.Exact := F.Aimed;
    Exit;
  end;
  if Raw then
    Area := TCalibration.Whole
  else
    CurrentArea(Project, F, Area);
  Area.Map(Pan, Tilt, P, T);
  M := AimModel(Project, F);
  Result.Exact := F.CanPoint;
  if M.Measured then
  begin
    // Der Fleck liegt dort, wo ihn das Gerät an seiner wirklichen Stelle hinwirft; gezeichnet wird
    // der Strahl ab der eingetragenen Lage
    Result.Dir := M.Direction(P, T);
    X := (HitRoom(Project, Result.From + M.Shift, Result.Dir).P - Result.From).Length;
    if X > 0.5 then
      Result.Dir := (HitRoom(Project, Result.From + M.Shift, Result.Dir).P - Result.From).Normal;
  end
  else if not F.CanPoint then
    Result.Dir := M.Direction(P, T)
  else if F.CanAim and not Raw then
    Result.Dir := PlaneDirection(Project, F, Pan, Tilt)
  else if F.StageArea.Unmap(P, T, X, Y) then
    Result.Dir := PlaneDirection(Project, F, X, Y)
  else
  begin
    Result.Dir := M.Direction(P, T);
    Result.Exact := False;
  end;
end;

function HitRoom(Project: TProject; const From, Dir: TVec): THit;
var
  Best: Double;

  /// Start und Richtung quer zur Fläche; nur wer davor steht, kann sie treffen
  procedure Plane(Start, Speed, Wall: Double; Inner: Integer; Surface: TSurface);
  var
    K: Double;
  begin
    if ((Start - Wall) * Inner < -1E-6) or (Speed * Inner > -1E-9) then
      Exit;
    K := (Wall - Start) / Speed;
    if K < Best then
    begin
      Best := K;
      Result.Surface := Surface;
    end;
  end;

begin
  Best := 60;
  Result.Surface := sfAudience;
  Plane(From.Z, Dir.Z, 0, 1, sfFloor);
  Plane(From.Z, Dir.Z, Project.StageHeight, -1, sfCeiling);
  Plane(From.Y, Dir.Y, 0, 1, sfBack);
  Plane(From.X, Dir.X, 0, 1, sfLeft);
  Plane(From.X, Dir.X, Project.StageWidth, -1, sfRight);
  Plane(From.Y, Dir.Y, Project.StageDepth + AudienceDepth, -1, sfAudience);
  Result.P := From + Dir * Best;
  if Result.P.Y > Project.StageDepth + 0.01 then
    Result.Surface := sfAudience;
end;

function PointAt(Project: TProject; F: TFixture; const Target: TVec; out Pan, Tilt: Double): Boolean;
var
  Area: TCalibration;
  M: TAimModel;
  Dir, S: TVec;
  P, T, K, Plane: Double;
begin
  Result := False;
  Pan := 0.5;
  Tilt := 0.5;
  if not F.CanPoint then
    Exit;
  CurrentArea(Project, F, Area);
  Dir := Target - PositionOf(F);
  M := AimModel(Project, F);
  if M.Measured then
  begin
    Dir := Dir - M.Shift;
    Area.Map(0.5, 0.5, P, T);
    for S in M.Settings(Dir, P, T) do
      if Area.Unmap(S.X, S.Y, Pan, Tilt) then
        Exit(True);
    Exit;
  end;
  // Ohne Modell: Wo trifft die Linie den Bühnenboden beziehungsweise die Decke?
  Plane := StagePlane(Project, F) - F.Z;
  if Abs(Dir.Z) < 1E-6 then
    Exit;
  K := Plane / Dir.Z;
  if K <= 0 then
    Exit;
  Pan := (F.X + Dir.X * K) / Project.StageWidth;
  Tilt := (F.Y + Dir.Y * K) / Project.StageDepth;
  if F.CanAim then
    Exit(Area.Reaches(Pan, Tilt));
  if not F.StageArea.Reaches(Pan, Tilt) then
    Exit;
  F.StageArea.Map(Pan, Tilt, P, T);
  Result := Area.Unmap(P, T, Pan, Tilt);
end;

initialization
  Known := TDictionary<string, TKnownModel>.Create;

finalization
  Known.Free;

end.
