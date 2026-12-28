unit Tests.Aim;

{ Bühnenkalibrierung, Bereich über die Ecken hinaus und Richtungen im Raum }

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.JSON, System.Zip, PCD.Types, PCD.FixtureType, PCD.Project,
  PCD.Aim, App.Controller;

type
  [TestFixture]
  TAimTests = class
  private
    C: TController;
    FTime: Double;
    function AddHead(X, Y, Z: Double): TFixture;
    procedure Run(Ms: Integer);
    /// Bühnenkalibrierung, wie sie ein Gerät mit diesen Drehwinkeln bekäme
    procedure Calibrate(F: TFixture; PanFactor, PanZero, TiltFactor, TiltZero: Double);
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure ModellAusFuenfPunkten;
    [Test] procedure UngenaueAngaben;
    [Test] procedure PublikumErreichen;
    [Test] procedure KalibrierenOhneKalibrierung;
    [Test] procedure GeschaetzteKalibrierung;
    [Test] procedure UeberDieEckenHinaus;
    [Test] procedure EigenerBereichBleibtHartBegrenzt;
    [Test] procedure FruehererHakenWirdUebernommen;
    [Test] procedure SpeichernUndLaden;
    [Test] procedure FesteScheinwerfer;
    [Test] procedure WaendeTreffen;
  end;

implementation

uses
  System.Math, PCD.Json, Tests.Files;

procedure TAimTests.Setup;
begin
  C := TController.Create;
  C.DeviceLibrary.Load([DevicesFolder], C.Messages);
  C.SetStageSize(8, 6, 5);
  FTime := 0;
  C.Engine.Kernel.Tick(0);
end;

procedure TAimTests.TearDown;
begin
  C.Free;
end;

procedure TAimTests.Run(Ms: Integer);
var
  I: Integer;
begin
  for I := 1 to Ms div 25 do
  begin
    FTime := FTime + 25;
    C.Engine.Kernel.Tick(FTime);
  end;
end;

function TAimTests.AddHead(X, Y, Z: Double): TFixture;
var
  O: TAddFixtureOptions;
  T: TFixtureType;
begin
  O.Count := 1;
  O.Name := 'Spot';
  O.Universe := 0;
  O.Address := 0;
  if C.Engine.Project.Fixtures.Count > 0 then
    O.Address := C.Engine.Project.Fixtures.Last.LastAddress + 1;
  O.CreateGroup := False;
  for T in C.DeviceLibrary.Types do
    if T.Key = 'Ignition_Parsifal500' then
    begin
      C.AddFixtures(T, O);
      Break;
    end;
  Result := C.Engine.Project.Fixtures.Last;
  Result.X := X;
  Result.Y := Y;
  Result.Z := Z;
end;

procedure TAimTests.Calibrate(F: TFixture; PanFactor, PanZero, TiltFactor, TiltZero: Double);
var
  M: TAimModel;
  I: Integer;
  Points: array [0 .. 4] of TVec;
  S: TArray<TVec>;
  P: TVec;
  Plane: Double;
begin
  M := Default(TAimModel);
  M.Measured := True;
  M.PanFactor := PanFactor;
  M.PanZero := PanZero;
  M.TiltFactor := TiltFactor;
  M.TiltZero := TiltZero;
  M.Up := not F.Hanging;
  Plane := StagePlane(C.Engine.Project, F);
  P := TVec.Create(0.5, 0.5, 0);
  for I := 4 downto 0 do
  begin
    if I = 4 then
      P := TVec.Create(4, 3, Plane)
    else
      P := TVec.Create(8 * Ord(I in [1, 2]), 6 * Ord(I >= 2), Plane);
    if I = 4 then
      S := M.Settings(P - PositionOf(F), 0.5, 0.5)
    else
      S := M.Settings(P - PositionOf(F), Points[(I + 1) mod 5].X, Points[(I + 1) mod 5].Y);
    Assert.IsTrue(S <> nil, 'Testaufbau: Ecke erreichbar');
    Points[I] := S[0];
  end;
  F.StageArea := TCalibration.Create('');
  F.StageArea.Extra := 0.5;
  for I := 0 to 3 do
  begin
    F.StageArea.Pan[I] := Points[I].X;
    F.StageArea.Tilt[I] := Points[I].Y;
  end;
  F.StageArea.PanCenter := Points[4].X - BetweenCorners(F.StageArea.Pan, 0.5, 0.5);
  F.StageArea.TiltCenter := Points[4].Y - BetweenCorners(F.StageArea.Tilt, 0.5, 0.5);
  F.StageReady := True;
  F.Calibration := StageAreaIndex;
end;

procedure TAimTests.ModellAusFuenfPunkten;
const
  // Lage, Drehbereiche und Nullstellungen: hängend und stehend, auch verkehrt herum drehend
  Cases: array [0 .. 5] of array [0 .. 6] of Double = (
    (4, 3, 5, 540, -270, 270, -135), (1, 0.5, 4.5, 540, -200, 270, -135), (7, 1, 5, -540, 290, 260, -130),
    (2, 1, 0, 540, -270, 270, -135), (6.5, 0.5, 0.3, -540, 250, 270, -135), (4, 5.5, 5, 630, -300, 265, -132));
var
  I, X, Y, Reached: Integer;
  F: TFixture;
  M: TAimModel;
  Target: TVec;
  Hit: THit;
  B: TBeam;
  Pan, Tilt: Double;
begin
  for I := 0 to High(Cases) do
  begin
    F := AddHead(Cases[I][0], Cases[I][1], Cases[I][2]);
    Calibrate(F, Cases[I][3], Cases[I][4], Cases[I][5], Cases[I][6]);
    M := AimModel(C.Engine.Project, F);
    Assert.IsTrue(M.Measured, Format('Fall %d: Modell gefunden', [I]));
    Reached := 0;
    for X := 0 to 4 do
      for Y := 0 to 4 do
      begin
        Target := TVec.Create(X * 2, Y * 1.5, StagePlane(C.Engine.Project, F));
        if not PointAt(C.Engine.Project, F, Target, Pan, Tilt) then
          Continue;
        Inc(Reached);
        B := BeamOf(C.Engine.Project, F, Pan, Tilt);
        Hit := HitRoom(C.Engine.Project, B.From, B.Dir);
        Assert.IsTrue((Hit.P - Target).Length < 0.35, Format('Fall %d, Ziel %.1f/%.1f, getroffen %.2f/%.2f/%.2f',
          [I, Target.X, Target.Y, Hit.P.X, Hit.P.Y, Hit.P.Z]));
      end;
    // Hängt ein Gerät genau über der Mitte, liegt ein Teil hinter dem Anschlag der Drehung
    Assert.IsTrue(Reached >= IfThen(I = 0, 10, 15), Format('Fall %d: nur %d von 25 Punkten erreicht', [I, Reached]));
  end;
  for X := 0 to 4 do
    for Y := 0 to 4 do
    begin
      F := AddHead(X * 2, Y * 1.5, 5);
      F.StageArea := EstimateStageArea(C.Engine.Project, F);
      F.StageReady := True;
      F.Calibration := StageAreaIndex;
      Reached := 0;
      for I := 0 to 24 do
        Inc(Reached, Ord(PointAt(C.Engine.Project, F, TVec.Create((I mod 5) * 2, (I div 5) * 1.5, 0), Pan, Tilt)));
      Assert.IsTrue(Reached >= 17, Format('Lage %d/%.1f: nur %d von 25 Punkten', [X * 2, Y * 1.5, Reached]));
    end;
end;

/// Wie im echten Leben: Lage auf etwa einen halben Meter genau eingetragen, Gerät hängt etwas schräg,
/// die Punkte sind auf gut 20 cm genau eingestellt. Vergleicht fünf mit zehn Punkten
procedure TAimTests.UngenaueAngaben;
var
  Sum, Far: array [0 .. 1] of Double;
  N, NFar: array [0 .. 1] of Integer;
  Failed: array [0 .. 1] of Integer;

  function Off(Size: Double): Double;
  begin
    Result := RandG(0, Size);
  end;

  procedure Check(F: TFixture; const Real: TAimModel; const At: TVec; Second: Integer);
  var
    Targets: TArray<TVec>;
    T, Dir: TVec;
    Pan, Tilt, P, Q, Miss: Double;
    Area: TCalibration;
    I: Integer;
  begin
    F.SecondReady := Second = 1;
    if not AimModel(C.Engine.Project, F).Measured then
    begin
      Inc(Failed[Second]);
      Exit;
    end;
    Targets := nil;
    for I := 0 to 8 do
      Targets := Targets + [TVec.Create(1 + (I mod 3) * 3, 0.5 + (I div 3) * 2.5, 0), TVec.Create(1 + (I mod 3) * 3, 0, (I div 3) * 1.5),
        TVec.Create(1 + (I mod 3) * 3, 7 + (I div 3) * 1.5, 1.2)];
    for I := 0 to High(Targets) do
    begin
      T := Targets[I];
      if not PointAt(C.Engine.Project, F, T, Pan, Tilt) then
        Continue;
      CurrentArea(C.Engine.Project, F, Area);
      Area.Map(Pan, Tilt, P, Q);
      Dir := Real.Direction(P, Q);
      Miss := (Dir.Cross(T - At)).Length;
      if I mod 3 = 2 then
      begin
        Far[Second] := Far[Second] + Miss;
        Inc(NFar[Second]);
      end
      else
      begin
        Sum[Second] := Sum[Second] + Miss;
        Inc(N[Second]);
      end;
    end;
  end;

  /// Stellt fünf Punkte einer Fläche so ein, wie es ein Mensch täte
  function Adjust(const Real: TAimModel; const At: TVec; Plane: Double; const First: TCalibration; Follow: Boolean;
    out Area: TCalibration): Boolean;
  const
    Order: array [0 .. 4] of Integer = (4, 0, 1, 2, 3);
  var
    I, K: Integer;
    P: array [0 .. 4] of TVec;
    S: TVec;
    Pan, Tilt: Double;
  begin
    Result := True;
    Pan := 0.5;
    Tilt := 0.5;
    for I in Order do
    begin
      if Follow then
        if I < 4 then
        begin
          Pan := First.Pan[I];
          Tilt := First.Tilt[I];
        end
        else
          First.Map(0.5, 0.5, Pan, Tilt);
      S := TVec.Create(8 * IfThen(I = 4, 0.5, Ord(I in [1, 2])) + Off(0.15), 6 * IfThen(I = 4, 0.5, Ord(I in [2, 3])) + Off(0.15), Plane);
      if Real.Settings(S - At, Pan, Tilt) = nil then
        Exit(False);
      P[I] := Real.Settings(S - At, Pan, Tilt)[0];
      Pan := P[I].X;
      Tilt := P[I].Y;
    end;
    Area := TCalibration.Create('');
    Area.Extra := MaxExtra;
    for K := 0 to 3 do
    begin
      Area.Pan[K] := P[K].X;
      Area.Tilt[K] := P[K].Y;
    end;
    Area.PanCenter := P[4].X - BetweenCorners(Area.Pan, 0.5, 0.5);
    Area.TiltCenter := P[4].Y - BetweenCorners(Area.Tilt, 0.5, 0.5);
  end;

var
  I, K, Used: Integer;
  F: TFixture;
  Real: TAimModel;
  At: TVec;
begin
  RandSeed := 11;
  F := AddHead(1, 1, 4);
  Used := 0;
  for K := 0 to 1 do
  begin
    Sum[K] := 0;
    Far[K] := 0;
    N[K] := 0;
    NFar[K] := 0;
    Failed[K] := 0;
  end;
  for I := 1 to 200 do
  begin
    At := TVec.Create(1 + Random * 6, 0.7 + Random * 4.6, IfThen(I mod 4 = 0, 0.1, 3.5));
    F.Z := EnsureRange(At.Z + Off(0.3), 0, 5);
    if At.Z < 1 then
      F.Z := Min(F.Z, 0.5);
    F.X := At.X + Off(0.5);
    F.Y := At.Y + Off(0.5);
    Real := Default(TAimModel);
    Real.PanFactor := (540 + Off(5)) * IfThen(Odd(I), 1, -1);
    Real.PanZero := -Real.PanFactor / 2 + Off(20);
    Real.TiltFactor := 270 + Off(5);
    Real.TiltZero := -135 + Off(3);
    Real.Up := At.Z < 1;
    Real.Roll := Off(0.025);
    Real.Pitch := Off(0.025);
    F.Calibration := NoArea;
    if not Adjust(Real, At, IfThen(Real.Up, 5, 0), F.StageArea, False, F.StageArea) or
      not Adjust(Real, At, IfThen(Real.Up, 0, 5), F.StageArea, True, F.SecondArea) then
      Continue;
    F.StageReady := True;
    F.Calibration := StageAreaIndex;
    Inc(Used);
    Check(F, Real, At, 0);
    Check(F, Real, At, 1);
  end;
  for K := 0 to 1 do
    System.Writeln(Format('%d Punkte: Bühne %.2f m, Publikum %.2f m daneben, ohne Modell %d von %d, Ziele %d und %d',
      [5 + 5 * K, Sum[K] / N[K], Far[K] / NFar[K], Failed[K], Used, N[K], NFar[K]]));
  Assert.IsTrue(Failed[1] * 10 < Used, 'Modell fast immer gefunden');
  Assert.IsTrue(Sum[0] / N[0] < 0.4, 'fünf Punkte genügen auf der Bühne');
  Assert.IsTrue(Sum[1] / N[1] < 0.3, 'zehn Punkte auf der Bühne');
  Assert.IsTrue(Far[1] / NFar[1] < Far[0] / NFar[0], 'zehn Punkte sind im Publikum besser');
end;

/// Mit der Fortsetzung der Bühnenfläche in wirklichen Metern
procedure TAimTests.PublikumErreichen;
var
  X, Y, I, K, Reached, Total, Whole, Heads: Integer;
  F: TFixture;
  Area: TCalibration;
  P, T, P2, T2: Double;
  B: TBeam;
  Hit: THit;
  Here: Integer;
  Miss: Double;
begin
  Whole := 0;
  Heads := 0;
  Reached := 0;
  Total := 0;
  for X := 0 to 4 do
    for Y := 0 to 4 do
    begin
      F := AddHead(X * 2, 0.2 + Y * 1.4, 4.5);
      F.StageArea := EstimateStageArea(C.Engine.Project, F);
      F.StageArea.Extra := MaxExtra;
      F.StageReady := True;
      F.Calibration := StageAreaIndex;
      CurrentArea(C.Engine.Project, F, Area);
      Inc(Heads);
      Here := 0;
      for I := 0 to 11 do
        Inc(Here, Ord(PointAt(C.Engine.Project, F, TVec.Create(1 + I mod 4 * 2, 7 + I div 4 * 1.5, 1.2), P, T)));
      Inc(Reached, Here);
      Inc(Total, 12);
      Assert.IsTrue(Here >= 9, Format('Gerät bei %d/%.1f erreicht nur %d von 12 Stellen im Publikum', [X * 2, 0.2 + Y * 1.4, Here]));
      // Kein Sprung am Rand der Bühne
      for I := 0 to 10 do
        for K := 0 to 1 do
        begin
          Area.Map(I / 10, K - 1E-6 * (1 - 2 * K), P, T);
          Area.Map(I / 10, K, P2, T2);
          Assert.AreEqual(P2, P, 1E-3);
          Assert.AreEqual(T2, T, 1E-3);
        end;
      if Area.Beyond = nil then
        Continue;
      Inc(Whole);
      // Nach unten geht es ins Publikum in Kopfhöhe, nach oben die Rückwand hinauf
      if Area.Reaches(0.875, 1.625) then
      begin
        B := BeamOf(C.Engine.Project, F, 0.875, 1.625);
        Miss := B.Dir.Cross(TVec.Create(7, 9.75, 1.2) - B.From).Length;
        Assert.IsTrue(Miss < 0.1, Format('Publikum um %.2f m verfehlt', [Miss]));
      end;
      if (F.Y > 1) and Area.Reaches(0.875, -0.5) then
      begin
        B := BeamOf(C.Engine.Project, F, 0.875, -0.5);
        Hit := HitRoom(C.Engine.Project, B.From, B.Dir);
        Assert.IsTrue(Hit.Surface = sfBack);
        Assert.AreEqual(3.0, Hit.P.Z, 0.1, 'Höhe an der Rückwand');
      end;
    end;
  System.Writeln(Format('Fortsetzung bei %d von %d Geräten, Publikum: %d von %d Stellen', [Whole, Heads, Reached, Total]));
  Assert.IsTrue(Reached > Total * 0.9, Format('nur %d von %d Stellen im Publikum', [Reached, Total]));
end;

/// Während des Kalibrierens gelten die Stellungen des Geräts, auch wenn schon eine Kalibrierung aktiv ist
procedure TAimTests.KalibrierenOhneKalibrierung;
var
  F: TFixture;
  Pan: Integer;
  B: TBeam;
  M: TAimModel;
begin
  F := AddHead(2, 1, 5);
  Calibrate(F, 540, -270, 270, -135);
  C.BeginEdit('Test');
  C.EndEdit;
  F := C.Engine.Project.Fixtures.Last;
  Pan := F.Address + F.FixtureType.FindKind(ckPan).Offset;
  C.AimFixture(F, 0.9, 0.1, True);
  Run(100);
  Assert.AreEqual(0.9 * 255, Double(C.Engine.Kernel.GetFrame[0][Pan]), 1.1, 'roh trotz aktiver Bühnenkalibrierung');
  Assert.IsTrue(C.IsRawAim(F));
  M := AimModel(C.Engine.Project, F);
  B := BeamOf(C.Engine.Project, F, 0.9, 0.1, True);
  Assert.AreEqual(1.0, B.Dir.Dot(M.Direction(0.9, 0.1)), 0.01, 'Anzeige ohne Kalibrierung');
  // Eine Änderung von anderer Seite beendet das Anfahren nicht
  C.BeginEdit('Test');
  C.EndEdit;
  Run(100);
  Assert.AreEqual(0.9 * 255, Double(C.Engine.Kernel.GetFrame[0][Pan]), 1.1, 'auch nach einer Änderung am Projekt');
  C.EndAim;
  Run(100);
  Assert.IsFalse(C.IsRawAim(C.Engine.Project.Fixtures.Last));
  Assert.AreNotEqual(Round(0.9 * 255), Integer(C.Engine.Kernel.GetFrame[0][Pan]));
end;

procedure TAimTests.GeschaetzteKalibrierung;
var
  F: TFixture;
  Pan, Tilt: Double;
  Hit: THit;
  B: TBeam;
  Z: Integer;
begin
  for Z := 0 to 1 do
  begin
    F := AddHead(2, 1, 5 * Z);
    Assert.IsFalse(F.CanPoint);
    F.StageArea := EstimateStageArea(C.Engine.Project, F);
    F.StageReady := True;
    Assert.IsTrue(PointAt(C.Engine.Project, F, TVec.Create(5, 4, StagePlane(C.Engine.Project, F)), Pan, Tilt));
    B := BeamOf(C.Engine.Project, F, Pan, Tilt);
    Hit := HitRoom(C.Engine.Project, B.From, B.Dir);
    Assert.AreEqual(5.0, Hit.P.X, 0.3);
    Assert.AreEqual(4.0, Hit.P.Y, 0.3);
    Assert.IsTrue(Hit.Surface = TSurface(1 - Z), 'hängend Boden, stehend Decke');
  end;
end;

procedure TAimTests.UeberDieEckenHinaus;
var
  A: TCalibration;
  P, T, X, Y: Double;
  F: TFixture;
begin
  A := TCalibration.Create('');
  A.Extra := 0;
  A.Map(1.5, 0.5, P, T);
  Assert.AreEqual(0.75, P, 1E-9, 'ohne Zugabe hart begrenzt');
  A.Extra := 0.2;
  A.Map(1.5, 0.5, P, T);
  Assert.AreEqual(0.85, P, 1E-9, '20 Prozent darüber');
  Assert.IsTrue(A.Reaches(1.2, 0.5));
  Assert.IsFalse(A.Reaches(1.25, 0.5));
  A.Map(-0.1, 1.1, P, T);
  Assert.IsTrue(A.Unmap(P, T, X, Y));
  Assert.AreEqual(-0.1, X, 1E-3);
  Assert.AreEqual(1.1, Y, 1E-3);
  Assert.IsFalse(TCalibration.Whole.Reaches(1.01, 0.5));

  // Am DMX-Ausgang, erst mit und dann ohne Kalibrierung
  AddHead(4, 3, 5);
  A.Extra := 0.5;
  C.BeginEdit('Kalibrierung');
  F := C.Engine.Project.Fixtures.Last;
  F.StageArea := A;
  F.StageReady := True;
  F.Calibration := StageAreaIndex;
  C.EndEdit;
  F := C.Engine.Project.Fixtures.Last;
  C.Engine.SetAttribute(F.Id, 'pan', 1.4);
  Run(100);
  Assert.AreEqual(0.95 * 255, Double(C.Engine.Kernel.GetFrame[0][F.Address + F.FixtureType.FindKind(ckPan).Offset]), 1.1);
  C.BeginEdit('Kalibrierung');
  C.Engine.Project.Fixtures.Last.Calibration := NoArea;
  C.EndEdit;
  F := C.Engine.Project.Fixtures.Last;
  C.Engine.SetAttribute(F.Id, 'pan', 1.4);
  Run(100);
  Assert.AreEqual(1.0, C.Engine.GetAttribute(F.Id, 'pan'), 1E-6);
end;

procedure TAimTests.EigenerBereichBleibtHartBegrenzt;
var
  F: TFixture;
begin
  AddHead(4, 3, 5);
  C.BeginEdit('Kalibrierung');
  F := C.Engine.Project.Fixtures.Last;
  F.Calibrations := [TCalibration.Create('Wand')];
  F.Calibration := 0;
  C.EndEdit;
  F := C.Engine.Project.Fixtures.Last;
  C.Engine.SetAttribute(F.Id, 'tilt', 1.5);
  Run(100);
  Assert.AreEqual(0.75 * 255, Double(C.Engine.Kernel.GetFrame[0][F.Address + F.FixtureType.FindKind(ckTilt).Offset]), 1.1);
end;

/// Projekte der vorigen Fassung: Haken "auf den Bühnenboden eingemessen" an einem eigenen Bereich
procedure TAimTests.FruehererHakenWirdUebernommen;
var
  F: TFixture;
  S, Changed: TMemoryStream;
  Source, Target: TZipFile;
  I: Integer;
  Data: TBytes;
  Text: string;
  P: TProject;
begin
  F := AddHead(4, 3, 5);
  F.Calibrations := [TCalibration.Create('Wand'), TCalibration.Create('Boden')];
  F.Calibrations[1].Pan[0] := 0.1;
  F.Calibration := 1;
  S := TMemoryStream.Create;
  Changed := TMemoryStream.Create;
  Source := TZipFile.Create;
  Target := TZipFile.Create;
  P := TProject.Create;
  try
    C.Engine.Project.SaveToStream(S);
    S.Position := 0;
    Source.Open(S, zmRead);
    Target.Open(Changed, zmWrite);
    for I := 0 to Source.FileCount - 1 do
    begin
      Source.Read(I, Data); // eben selbst geschrieben, also unbeschädigt
      if Source.FileName[I] = 'fixtures.json' then
      begin
        Text := TEncoding.UTF8.GetString(Data);
        Assert.IsTrue(Text.Contains('"Boden"'));
        Text := Text.Replace('"Boden"', '"Boden", "floor": true');
        Data := TEncoding.UTF8.GetBytes(Text);
      end;
      Target.Add(Data, Source.FileName[I]);
    end;
    Target.Close;
    Changed.Position := 0;
    P.LoadFromStream(Changed, C.Messages);
    F := P.Fixtures[0];
    Assert.IsTrue(F.CanAim, 'ist jetzt die aktive Bühnenkalibrierung');
    Assert.AreEqual(0.1, F.StageArea.Pan[0], 1E-6);
    Assert.AreEqual(1, Integer(Length(F.Calibrations)));
    Assert.AreEqual('Wand', F.Calibrations[0].Name);
  finally
    P.Free;
    Target.Free;
    Source.Free;
    Changed.Free;
    S.Free;
  end;
end;

procedure TAimTests.SpeichernUndLaden;
var
  F: TFixture;
  S: TMemoryStream;
  P: TProject;
begin
  F := AddHead(2, 1, 5);
  Calibrate(F, 540, -270, 270, -135);
  F.StageArea.Extra := 0.3;
  F.SecondArea := EstimateSecondArea(C.Engine.Project, F);
  F.SecondReady := True;
  Assert.IsTrue(F.SecondArea.Tilt[0] <> F.StageArea.Tilt[0]);
  F.Calibrations := [TCalibration.Create('Wand')];
  F.BeamAngle := 12;
  F.PanRange := 630;
  F.Aimed := True;
  F.AimTilt := 33;
  F.AimTurn := 180;
  S := TMemoryStream.Create;
  P := TProject.Create;
  try
    Assert.AreEqual(5.0, P.StageHeight, 1E-9, 'Vorgabe');
    C.SetStageSize(8, 6, 6.5);
    C.Engine.Project.SaveToStream(S);
    S.Position := 0;
    P.LoadFromStream(S, C.Messages);
    Assert.AreEqual(6.5, P.StageHeight, 1E-6);
    F := P.Fixtures[0];
    Assert.IsTrue(F.CanAim);
    Assert.IsTrue(F.SecondReady);
    Assert.AreEqual(C.Engine.Project.Fixtures[0].SecondArea.Tilt[0], F.SecondArea.Tilt[0], 1E-5);
    Assert.AreEqual(0.3, F.StageArea.Extra, 1E-6);
    Assert.AreEqual(1, Integer(Length(F.Calibrations)));
    Assert.AreEqual(0.0, F.Calibrations[0].Extra, 1E-6);
    Assert.AreEqual(12.0, F.BeamAngle, 1E-6);
    Assert.AreEqual(630.0, F.PanRange, 1E-6);
    Assert.IsTrue(F.Aimed);
    Assert.AreEqual(33.0, F.AimTilt, 1E-6);
    Assert.AreEqual(180.0, F.AimTurn, 1E-6);
  finally
    P.Free;
    S.Free;
  end;
end;

procedure TAimTests.FesteScheinwerfer;
var
  V: TVec;
begin
  V := DirectionOf(0, 0);
  Assert.AreEqual(-1.0, V.Z, 1E-9, 'senkrecht nach unten');
  V := DirectionOf(90, 0);
  Assert.AreEqual(1.0, V.Y, 1E-9, 'zum Publikum');
  V := DirectionOf(90, 90);
  Assert.AreEqual(1.0, V.X, 1E-9, 'nach rechts');
  V := DirectionOf(180, 0);
  Assert.AreEqual(1.0, V.Z, 1E-9, 'nach oben');
end;

procedure TAimTests.WaendeTreffen;
var
  H: THit;
begin
  H := HitRoom(C.Engine.Project, TVec.Create(4, 3, 4), DirectionOf(90, 180));
  Assert.IsTrue(H.Surface = sfBack);
  Assert.AreEqual(4.0, H.P.Z, 1E-6);
  H := HitRoom(C.Engine.Project, TVec.Create(4, 3, 4), DirectionOf(90, 90));
  Assert.IsTrue(H.Surface = sfRight);
  H := HitRoom(C.Engine.Project, TVec.Create(4, 3, 4), DirectionOf(90, 270));
  Assert.IsTrue(H.Surface = sfLeft);
  H := HitRoom(C.Engine.Project, TVec.Create(4, 1, 5), DirectionOf(80, 0));
  Assert.IsTrue(H.Surface = sfAudience);
  H := HitRoom(C.Engine.Project, TVec.Create(4, 1, 0), DirectionOf(180, 0));
  Assert.IsTrue(H.Surface = sfCeiling);
end;

initialization
  TDUnitX.RegisterTestFixture(TAimTests);

end.
