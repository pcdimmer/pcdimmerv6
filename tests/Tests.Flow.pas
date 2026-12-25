unit Tests.Flow;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, PCD.Types, PCD.Items, PCD.FixtureType,
  PCD.Project, PCD.Patch, PCD.Kernel, PCD.Engine, PCD.Color, PCD.Flow, PCD.DeviceLibrary;

type
  [TestFixture]
  TFlowTests = class
  private
    E: TPCDEngine;
    FLibrary: TFixtureLibrary;
    FMessages: TMessageList;
    FTime: Double;
    FClock: TDateTime;
    function Schedule(Item: TShowItem; Mode: TScheduleMode; const Start, Stop: string): TSchedule;
    /// Stellt die Uhr und lässt die Engine prüfen
    procedure SetClock(const Text: string);
    procedure Add(const Key: string; Count: Integer);
    procedure Run(Ms: Integer);
    function Dmx(Address: Integer): Integer;
    /// Erster Kanal der Eigenschaft als 8-Bit-Wert
    function Attr(Fixture: Integer; const Name: string): Integer;
    function Scene(const Name: string; const Attribute: string; Value: Double; Fade: Integer = 0): TScene;
    function Sequence(Mode: TSequenceMode; const Scenes: array of TScene; Fade, Hold: Integer): TSequence;
    function Effect(Target: TEffectTarget; Shape: TEffectShape): TEffect;
    function AllIds: TArray<string>;
    function Lit: string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure SequenzHaeltZeitplanEin;
    [Test] procedure SequenzReihenfolgen;
    [Test] procedure SequenzEndetNachDurchlaeufen;
    [Test] procedure SequenzGibtGrundlichtFrei;
    [Test] procedure SequenzNachPauseHoltNichtAllesNach;
    [Test] procedure SequenzImTakt;
    [Test] procedure TaktAntippen;
    [Test] procedure TaktVonHand;
    [Test] procedure TaktVonHandMisstTempo;
    [Test] procedure SchlaegeAusMusik;
    [Test] procedure TaktDerSoundkarteSchaltet;
    [Test] procedure SpektrumZeigtTon;
    [Test] procedure ZeitsteuerungEinmal;
    [Test] procedure ZeitsteuerungTaeglichUeberMitternacht;
    [Test] procedure ZeitsteuerungAnWochentagen;
    [Test] procedure ZeitsteuerungNachStart;
    [Test] procedure ZeitsteuerungBeimBearbeiten;
    [Test] procedure ZeitsteuerungUhrVerstellt;
    [Test] procedure ZeitsteuerungFehler;
    [Test] procedure TaktUndZeitSpeichern;
    [Test] procedure AenderungWirktOhneNeustart;
    [Test] procedure NeueSequenzLoestAlteAb;
    [Test] procedure SzeneBeendetVerdeckteSequenz;
    [Test] procedure KreisUmAktuellePosition;
    [Test] procedure KreisMitFesterMitte;
    [Test] procedure BewegungBeendenKehrtZurueck;
    [Test] procedure VersatzUndSpiegelung;
    [Test] procedure FigurHatGleichmaessigeGeschwindigkeit;
    [Test] procedure HelligkeitswelleBleibtInGrenzen;
    [Test] procedure RegenbogenSchaltetLichtEin;
    [Test] procedure StimmungenAufAllenGeraetearten;
    [Test] procedure SonnenaufgangBleibtStehen;
    [Test] procedure StimmungGleichUndGespeichert;
    [Test] procedure ManuelleWerteBlockieren;
    [Test] procedure EffektOhneGeraete;
    [Test] procedure KnotenFaerbenNachEntfernung;
    [Test] procedure CuesBlendenOhneHelligkeitsloch;
    [Test] procedure CuelisteLaeuftDurch;
    [Test] procedure CueLaesstGemeinsamesWeiterlaufen;
    [Test] procedure ReglerStartetUndBeendet;
    [Test] procedure LauflichtMuster;
    [Test] procedure LauflichtBehaeltFarbeBeimAbblenden;
    [Test] procedure LoeschenEntferntVerweise;
    [Test] procedure GeraetLoeschenWaehrendAllesLaeuft;
    [Test] procedure AllesSpeichernUndLaden;
    [Test] procedure BeschaedigteAblaeufe;
    [Test] procedure ZufallsbedienungImThread;
  end;

implementation

uses
  System.Math, System.DateUtils, System.Zip, PCD.Beat, PCD.Wasapi, Tests.Files;

procedure TFlowTests.Setup;
begin
  RandSeed := 3;
  FMessages := TMessageList.Create;
  FLibrary := TFixtureLibrary.Create;
  FLibrary.Load([DevicesFolder], FMessages);
  E := TPCDEngine.Create;
  FTime := 0;
  Run(0);
end;

procedure TFlowTests.TearDown;
begin
  E.Free;
  FLibrary.Free;
  FMessages.Free;
end;

procedure TFlowTests.Add(const Key: string; Count: Integer);
var
  T, Copy: TFixtureType;
  I, U, A: Integer;
begin
  for T in FLibrary.Types do
    if T.Key = Key then
    begin
      Copy := E.Project.FindFixtureType(Key);
      if Copy = nil then
        Copy := E.Project.AddFixtureType(FLibrary.CreateCopy(T));
      for I := 1 to Count do
      begin
        E.Project.FindFreeAddress(Copy.Footprint, U, A);
        E.Project.AddFixture(Copy, Key + I.ToString, U, A).X := E.Project.Fixtures.Count - 1;
      end;
      E.PatchChanged;
      Run(0);
      Exit;
    end;
  Assert.Fail('Gerät fehlt: ' + Key);
end;

procedure TFlowTests.Run(Ms: Integer);
var
  I: Integer;
begin
  E.Kernel.Tick(FTime);
  for I := 1 to Ms div 25 do
  begin
    FTime := FTime + 25;
    E.Kernel.Tick(FTime);
    E.Update;
  end;
end;

function TFlowTests.Dmx(Address: Integer): Integer;
begin
  Result := E.Kernel.GetFrame[(Address - 1) div 512][(Address - 1) mod 512];
end;

function TFlowTests.Attr(Fixture: Integer; const Name: string): Integer;
var
  P: TArray<Integer>;
begin
  P := E.Patch.Find(E.Project.Fixtures[Fixture].Id, Name);
  Result := Round(E.Kernel.GetValues[P[0]] * 255);
end;

function TFlowTests.AllIds: TArray<string>;
var
  F: TFixture;
begin
  Result := nil;
  for F in E.Project.Fixtures do
    Result := Result + [F.Id];
end;

function TFlowTests.Scene(const Name, Attribute: string; Value: Double; Fade: Integer): TScene;
var
  F: TFixture;
begin
  Result := TScene.Create;
  Result.Name := Name;
  Result.FadeMs := Fade;
  Result.ReleaseMs := Fade;
  for F in E.Project.Fixtures do
    Result.SetValue(F.Id, Attribute, Value);
  E.Project.AddItem(Result);
end;

function TFlowTests.Sequence(Mode: TSequenceMode; const Scenes: array of TScene; Fade, Hold: Integer): TSequence;
var
  S: TScene;
  Step: TSequenceStep;
begin
  Result := TSequence.Create;
  Result.Name := 'Test';
  Result.Mode := Mode;
  Result.ReleaseMs := 0;
  for S in Scenes do
  begin
    Step := TSequenceStep.Create(Fade, Hold);
    Step.SceneIds := [S.Id];
    Result.Steps := Result.Steps + [Step];
  end;
  E.Project.AddItem(Result);
end;

function TFlowTests.Effect(Target: TEffectTarget; Shape: TEffectShape): TEffect;
begin
  Result := TEffect.Create;
  Result.Name := 'Effekt';
  Result.Target := Target;
  Result.Shape := Shape;
  Result.FixtureIds := AllIds;
  Result.FadeMs := 0;
  Result.ReleaseMs := 0;
  E.Project.AddItem(Result);
end;

function TFlowTests.Lit: string;
var
  I: Integer;
begin
  // Welche Dimmer leuchten, z. B. "0100"
  Result := '';
  for I := 0 to E.Project.Fixtures.Count - 1 do
    Result := Result + IntToStr(Ord(Attr(I, 'dimmer') > 127));
end;

procedure TFlowTests.SequenzHaeltZeitplanEin;
var
  S: TSequence;
  I: Integer;
begin
  Add('Generic_Dimmer', 1);
  S := Sequence(smForward, [Scene('A', 'dimmer', 1), Scene('B', 'dimmer', 0.5), Scene('C', 'dimmer', 0)], 100, 230);
  Assert.AreEqual(990.0, SequenceLength(S, 120), 1E-6);
  E.StartItem(S.Id);
  Run(200);
  Assert.AreEqual(255, Dmx(1));
  // Schrittlänge 330 ms ist kein Vielfaches des Kerneltakts und darf nicht driften
  Run(100 * 990 - 200 + 50);
  Assert.IsTrue(Dmx(1) in [115 .. 135], 'Mitte der Blende von 0 auf 255: ' + Dmx(1).ToString);
  for I := 1 to 20 do
  begin
    Run(990 - 990 mod 25);
    FTime := FTime + 990 mod 25;
    E.Kernel.Tick(FTime);
    Assert.IsTrue(InRange(Dmx(1), 110, 145), Format('Durchlauf %d: %d', [I, Dmx(1)]));
  end;
end;

procedure TFlowTests.SequenzReihenfolgen;
var
  A, B, C, D: TScene;

  function Order(Mode: TSequenceMode; Count: Integer): string;
  var
    S: TSequence;
    I: Integer;
  begin
    S := Sequence(Mode, [A, B, C, D], 0, 100);
    E.StartItem(S.Id);
    Run(50);
    Result := '';
    for I := 1 to Count do
    begin
      Result := Result + Round(Dmx(1) / 51).ToString;
      Run(100);
    end;
    E.StopItem(S.Id);
    Run(50);
  end;

var
  R: string;
  I: Integer;
begin
  Add('Generic_Dimmer', 1);
  A := Scene('A', 'dimmer', 0.2);
  B := Scene('B', 'dimmer', 0.4);
  C := Scene('C', 'dimmer', 0.6);
  D := Scene('D', 'dimmer', 0.8);
  Assert.AreEqual('12341234', Order(smForward, 8));
  Assert.AreEqual('43214321', Order(smBackward, 8));
  Assert.AreEqual('1234321234', Order(smPingPong, 10));
  R := Order(smRandom, 60);
  for I := 2 to 60 do
    Assert.AreNotEqual(R[I - 1], R[I], 'nie zweimal derselbe Schritt');
  for I := 1 to 4 do
    Assert.IsTrue(R.Contains(I.ToString));
end;

procedure TFlowTests.SequenzEndetNachDurchlaeufen;
var
  S: TSequence;
begin
  Add('Generic_Dimmer', 1);
  S := Sequence(smForward, [Scene('A', 'dimmer', 1), Scene('B', 'dimmer', 0.5)], 0, 200);
  S.Loops := 2;
  E.StartItem(S.Id);
  Run(750);
  Assert.IsTrue(E.IsActive(S.Id));
  Assert.AreEqual(128, Dmx(1));
  Run(100);
  Assert.IsFalse(E.IsActive(S.Id));
  Assert.AreEqual(0, Dmx(1));
end;

procedure TFlowTests.SequenzGibtGrundlichtFrei;
var
  S: TSequence;
  Base: TScene;
begin
  Add('Generic_Dimmer', 2);
  Base := Scene('Grund', 'dimmer', 0.2);
  S := Sequence(smForward, [Scene('A', 'dimmer', 1), Scene('B', 'dimmer', 0)], 0, 100);
  E.StartItem(Base.Id);
  Run(100);
  E.StartItem(S.Id);
  Run(1000);
  Assert.IsTrue(E.IsActive(Base.Id), 'Grundlicht läuft unter der Sequenz weiter');
  E.StopItem(S.Id);
  Run(100);
  Assert.AreEqual(51, Dmx(1));
end;

procedure TFlowTests.SequenzNachPauseHoltNichtAllesNach;
var
  S: TSequence;
begin
  Add('Generic_Dimmer', 1);
  S := Sequence(smForward, [Scene('A', 'dimmer', 1), Scene('B', 'dimmer', 0.5)], 0, 25);
  E.StartItem(S.Id);
  Run(100);
  FTime := FTime + 3600 * 1000; // Rechner war im Ruhezustand
  E.Kernel.Tick(FTime);
  Run(100);
  Assert.IsTrue(E.IsActive(S.Id));
  Assert.IsTrue(E.Kernel.GetStats.MaxTickMs < 200);
end;

procedure TFlowTests.SequenzImTakt;
var
  S: TSequence;
  Changes, I, Last: Integer;
begin
  Add('Generic_Dimmer', 1);
  S := Sequence(smForward, [Scene('A', 'dimmer', 1), Scene('B', 'dimmer', 0.5)], 0, 9999);
  S.OnBeat := True;
  E.Kernel.SetTempo(120);
  E.StartItem(S.Id);
  Run(50);
  Changes := 0;
  Last := Dmx(1);
  for I := 1 to 400 do // 10 s = 20 Schläge
  begin
    Run(25);
    if Dmx(1) <> Last then
      Inc(Changes);
    Last := Dmx(1);
  end;
  Assert.IsTrue(InRange(Changes, 19, 21), Changes.ToString);
  E.Kernel.SetTempo(60);
  Changes := 0;
  for I := 1 to 400 do
  begin
    Run(25);
    if Dmx(1) <> Last then
      Inc(Changes);
    Last := Dmx(1);
  end;
  Assert.IsTrue(InRange(Changes, 9, 11), Changes.ToString);
end;

procedure TFlowTests.TaktAntippen;
var
  I: Integer;
  Before: Double;
begin
  Run(1000);
  for I := 1 to 6 do
  begin
    E.Tap;
    Run(400);
  end;
  Assert.AreEqual(150.0, E.Kernel.Bpm, 0.5);
  E.Tap;
  Assert.AreEqual(0.0, Frac(E.Kernel.Beat), 1E-9);
  Before := E.Kernel.Beat;
  Run(4000);
  Assert.AreEqual(10.0, E.Kernel.Beat - Before, 0.1);
  E.Tap; // nach der Pause beginnt eine neue Messung, das Tempo bleibt
  Assert.AreEqual(150.0, E.Kernel.Bpm, 0.5);
end;

procedure TFlowTests.AenderungWirktOhneNeustart;
var
  S: TSequence;
  I: Integer;
begin
  Add('Generic_Dimmer', 1);
  S := Sequence(smForward, [Scene('A', 'dimmer', 0.2), Scene('B', 'dimmer', 0.4), Scene('C', 'dimmer', 0.6)], 0, 1000);
  E.StartItem(S.Id);
  Run(1500);
  Assert.AreEqual(102, Dmx(1));
  S.Steps[1].SceneIds := nil;
  S.Steps[1].Values := [Default(TSceneValue)];
  S.Steps[1].Values[0].FixtureId := E.Project.Fixtures[0].Id;
  S.Steps[1].Values[0].Attribute := 'dimmer';
  S.Steps[1].Values[0].Value := 1;
  E.ItemsChanged;
  Run(200);
  Assert.AreEqual(255, Dmx(1), 'geänderter Schritt ist sofort zu sehen');
  Run(400);
  Assert.AreEqual(153, Dmx(1), 'und die Sequenz läuft an derselben Stelle weiter');
  // Viele Änderungen hintereinander (Regler ziehen) halten den Ablauf nicht an
  for I := 1 to 80 do
  begin
    S.Speed := 1 + I / 1000;
    E.ItemsChanged;
    Run(25);
  end;
  Assert.AreEqual(255, Dmx(1));
  S.Steps := nil;
  E.ItemsChanged;
  Run(500);
  Assert.IsFalse(E.IsActive(S.Id));
end;

procedure TFlowTests.NeueSequenzLoestAlteAb;
var
  A, B: TSequence;
begin
  Add('Generic_Dimmer', 1);
  A := Sequence(smForward, [Scene('A', 'dimmer', 1), Scene('B', 'dimmer', 0)], 0, 100);
  B := Sequence(smForward, [Scene('C', 'dimmer', 0.5), Scene('D', 'dimmer', 0.6)], 50, 100);
  E.StartItem(A.Id);
  Run(500);
  E.StartItem(B.Id);
  Run(500);
  Assert.IsFalse(E.IsActive(A.Id));
  Assert.IsTrue(E.IsActive(B.Id));
end;

procedure TFlowTests.SzeneBeendetVerdeckteSequenz;
var
  A: TSequence;
  Full: TScene;
begin
  Add('Generic_Dimmer', 2);
  A := Sequence(smForward, [Scene('A', 'dimmer', 1), Scene('B', 'dimmer', 0)], 0, 100);
  // Schritt A nur auf Gerät 1: Die Sequenz benutzt trotzdem beide
  E.Project.Scenes[0].Values := Copy(E.Project.Scenes[0].Values, 0, 1);
  Full := Scene('Voll', 'dimmer', 0.7);
  E.StartItem(A.Id);
  Run(500);
  Full.Values := Copy(Full.Values, 0, 1);
  E.StartItem(Full.Id);
  Run(500);
  Assert.IsTrue(E.IsActive(A.Id), 'nur ein Gerät ist überdeckt');
  Full.SetValue(E.Project.Fixtures[1].Id, 'dimmer', 0.7);
  E.StartItem(Full.Id);
  Run(500);
  Assert.IsFalse(E.IsActive(A.Id));
end;

procedure TFlowTests.KreisUmAktuellePosition;
var
  Ef: TEffect;
  I, P, T, MinP, MaxP, MinT, MaxT: Integer;
begin
  Add('Ignition_Parsifal500', 1);
  Ef := Effect(etPosition, esCircle);
  Ef.SizePan := 0.2;
  Ef.SizeTilt := 0.1;
  Ef.CycleMs := 1000;
  E.SetAttribute(E.Project.Fixtures[0].Id, 'pan', 0.6);
  E.SetAttribute(E.Project.Fixtures[0].Id, 'tilt', 0.4);
  E.StartItem(Ef.Id);
  Run(100);
  MinP := 255; MaxP := 0; MinT := 255; MaxT := 0;
  for I := 1 to 40 do
  begin
    Run(25);
    P := Attr(0, 'pan');
    T := Attr(0, 'tilt');
    MinP := Min(MinP, P); MaxP := Max(MaxP, P);
    MinT := Min(MinT, T); MaxT := Max(MaxT, T);
  end;
  Assert.AreEqual(0.5 * 255, Double(MinP), 1.5);
  Assert.AreEqual(0.7 * 255, Double(MaxP), 1.5);
  Assert.AreEqual(0.35 * 255, Double(MinT), 1.5);
  Assert.AreEqual(0.45 * 255, Double(MaxT), 1.5);
  // Bedienelemente zeigen die Mitte, nicht die Bewegung
  Assert.AreEqual(0.6, E.GetAttribute(E.Project.Fixtures[0].Id, 'pan'), 1E-5);
end;

procedure TFlowTests.KreisMitFesterMitte;
var
  Ef: TEffect;
  I, MinP, MaxP: Integer;
begin
  Add('Ignition_Parsifal500', 1);
  Ef := Effect(etPosition, esLineH);
  Ef.SizePan := 0.2;
  Ef.FixedCenter := True;
  Ef.CenterPan := 0.3;
  Ef.CenterTilt := 0.8;
  Ef.CycleMs := 1000;
  E.StartItem(Ef.Id);
  Run(100);
  MinP := 255; MaxP := 0;
  for I := 1 to 40 do
  begin
    Run(25);
    MinP := Min(MinP, Attr(0, 'pan'));
    MaxP := Max(MaxP, Attr(0, 'pan'));
  end;
  Assert.AreEqual(0.2 * 255, Double(MinP), 1.5);
  Assert.AreEqual(0.4 * 255, Double(MaxP), 1.5);
  Assert.AreEqual(204, Attr(0, 'tilt'));
  // Umschalten im Lauf darf nicht hängen bleiben
  Ef.FixedCenter := False;
  E.ItemsChanged;
  Run(100);
  Assert.IsTrue(E.IsActive(Ef.Id));
  E.StopItem(Ef.Id);
  Run(100);
  Assert.IsFalse(E.IsActive(Ef.Id));
end;

procedure TFlowTests.BewegungBeendenKehrtZurueck;
var
  Ef: TEffect;
  I, Last, Now, Jump: Integer;
begin
  Add('Ignition_Parsifal500', 1);
  Ef := Effect(etPosition, esCircle);
  Ef.SizePan := 0.4;
  Ef.CycleMs := 3000;
  Ef.FadeMs := 1000;
  Ef.ReleaseMs := 1000;
  E.StartItem(Scene('Mitte', 'pan', 0.5).Id);
  Run(100);
  Last := Attr(0, 'pan');
  E.StartItem(Ef.Id);
  Jump := 0;
  for I := 1 to 160 do
  begin
    Run(25);
    Now := Attr(0, 'pan');
    Jump := Max(Jump, Abs(Now - Last));
    Last := Now;
    if I = 80 then
      E.StopItem(Ef.Id);
  end;
  Assert.IsTrue(Jump <= 5, 'Start und Ende ohne Sprung: ' + Jump.ToString);
  Assert.AreEqual(128, Attr(0, 'pan'));
end;

procedure TFlowTests.VersatzUndSpiegelung;
var
  Ef: TEffect;
begin
  Add('Ignition_Parsifal500', 4);
  E.StartItem(Scene('Mitte', 'pan', 0.5).Id);
  Ef := Effect(etPosition, esCircle);
  Ef.SizePan := 0.4;
  Ef.CycleMs := 4000;
  Ef.Spread := 0;
  E.StartItem(Ef.Id);
  Run(525);
  Assert.AreEqual(Attr(0, 'pan'), Attr(3, 'pan'), 'ohne Versatz gleich');
  Ef.Spread := 1;
  E.ItemsChanged;
  Run(100);
  Assert.AreEqual(128 * 2, Attr(0, 'pan') + Attr(2, 'pan'), 2, 'halber Umlauf versetzt liegt gegenüber');
  Ef.Wings := True;
  E.ItemsChanged;
  Run(100);
  Assert.AreEqual(128 * 2, Attr(0, 'pan') + Attr(3, 'pan'), 2, 'außen gespiegelt');
  Assert.AreEqual(Attr(0, 'tilt'), Attr(3, 'tilt'));
  Assert.AreEqual(128 * 2, Attr(1, 'pan') + Attr(2, 'pan'), 2, 'innen gespiegelt');
end;

procedure TFlowTests.FigurHatGleichmaessigeGeschwindigkeit;
var
  P: TPath;
  I: Integer;
  D, Lo, Hi: Double;
  Shape: TEffectShape;
  Points: TArray<TPathPoint>;
begin
  Points := [TPathPoint.Create(-1, 0), TPathPoint.Create(0, 0.9), TPathPoint.Create(0.2, 0.8), TPathPoint.Create(1, -1)];
  for Shape in [esCircle, esSquare, esCustom] do
  begin
    BuildPath(Shape, Points, P);
    Lo := MaxDouble;
    Hi := 0;
    for I := 0 to PathSamples - 1 do
    begin
      Assert.IsTrue((Abs(P[I].X) <= 1.0001) and (Abs(P[I].Y) <= 1.0001));
      D := Hypot(P[(I + 1) mod PathSamples].X - P[I].X, P[(I + 1) mod PathSamples].Y - P[I].Y);
      Lo := Min(Lo, D);
      Hi := Max(Hi, D);
    end;
    Assert.IsTrue(Hi < 0.08, 'keine Sprünge');
    if Shape <> esCustom then // spitze Kurven kürzen Sehnen
      Assert.IsTrue(Lo > Hi * 0.6);
  end;
  BuildPath(esCustom, nil, P); // noch nichts gezeichnet
  Assert.AreEqual(0.0, P[17].X, 1E-9);
end;

procedure TFlowTests.HelligkeitswelleBleibtInGrenzen;
var
  Ef: TEffect;
  Shape: TEffectShape;
  I, K, Lo, Hi: Integer;
begin
  Add('Generic_Dimmer', 4);
  for Shape in EffectShapesFor[etDimmer] do
  begin
    Ef := Effect(etDimmer, Shape);
    Ef.Low := 0.2;
    Ef.High := 0.8;
    Ef.CycleMs := 500;
    E.StartItem(Ef.Id);
    Lo := 255;
    Hi := 0;
    for I := 1 to 200 do
    begin
      Run(25);
      for K := 1 to 4 do
      begin
        Lo := Min(Lo, Dmx(K));
        Hi := Max(Hi, Dmx(K));
      end;
    end;
    Assert.IsTrue(InRange(Lo, 50, 64), EffectShapeNames[Shape] + ' unten ' + Lo.ToString);
    Assert.IsTrue(InRange(Hi, 185, 205), EffectShapeNames[Shape] + ' oben ' + Hi.ToString);
    E.StopItem(Ef.Id);
    Run(50);
  end;
end;

procedure TFlowTests.StimmungenAufAllenGeraetearten;
var
  Ef: TEffect;
  Shape: TEffectShape;
  V: TFixtureVisual;
  K, I, T: Integer;
  Bright: Double;
  Lo, Hi, Peak: array [0 .. 4] of Double;
begin
  Add('Generic_Dimmer', 1);
  Add('Generic_RGBWScheinwerfer', 1);
  Add('Generic_CMYScheinwerfer', 1);
  Add('Lightmaxx_CompletePAR64_9ch', 1);
  Add('Lightmaxx_Vector_PixelBAR_18x15W_RGBWA', 1);
  Assert.AreEqual(5, E.Project.Fixtures.Count);
  for Shape in EffectShapesFor[etMood] do
  begin
    Ef := Effect(etMood, Shape);
    Ef.SetMood(Shape);
    Ef.FadeMs := 0;
    Ef.ReleaseMs := 0;
    if Shape in OneShotMoods then
      Ef.CycleMs := 5000;
    E.StartItem(Ef.Id);
    for K := 0 to 4 do
    begin
      Lo[K] := 1;
      Hi[K] := 0;
      Peak[K] := 0;
    end;
    for T := 1 to 1200 do // 30 Sekunden
    begin
      Run(25);
      for K := 0 to 4 do
      begin
        V := ComputeVisual(E.Project.Fixtures[K], E.Patch, E.Kernel.GetValues, 1);
        // Ein einzelner Pixel, denn irgendeiner der Leiste ist fast immer hell
        Bright := Max(V.Cells[0].R, Max(V.Cells[0].G, V.Cells[0].B));
        if K < 4 then
          Bright := V.Intensity;
        Lo[K] := Min(Lo[K], Bright);
        Hi[K] := Max(Hi[K], Bright);
        for I := 0 to High(V.Cells) do
          Peak[K] := Max(Peak[K], Max(V.Cells[I].R, Max(V.Cells[I].G, V.Cells[I].B)));
      end;
    end;
    for K := 0 to 4 do
    begin
      Assert.IsTrue(Peak[K] > 0.5, Format('%s, Gerät %d leuchtet: %.2f', [EffectShapeNames[Shape], K, Peak[K]]));
      Assert.IsTrue(Hi[K] - Lo[K] > 0.2, Format('%s, Gerät %d bewegt sich: %.2f bis %.2f',
        [EffectShapeNames[Shape], K, Lo[K], Hi[K]]));
      if (K = 0) and not(Shape in OneShotMoods) then
        Assert.IsTrue(Lo[K] >= Ef.Low - 0.01, EffectShapeNames[Shape] + ' wird nicht dunkler als eingestellt');
    end;
    E.StopItem(Ef.Id);
    Run(50);
  end;
end;

procedure TFlowTests.SonnenaufgangBleibtStehen;
var
  Ef: TEffect;
  Half: Integer;
begin
  Add('Generic_Dimmer', 1);
  Ef := Effect(etMood, esSunrise);
  Ef.SetMood(esSunrise);
  Ef.CycleMs := 10000;
  E.StartItem(Ef.Id);
  Run(100);
  Assert.IsTrue(Dmx(1) < 5, 'beginnt dunkel');
  Run(5000);
  Half := Dmx(1);
  Assert.IsTrue(InRange(Half, 60, 130), 'Mitte ' + Half.ToString);
  Run(6000);
  Assert.AreEqual(255, Dmx(1));
  Run(20000);
  Assert.AreEqual(255, Dmx(1), 'bleibt hell');
  Ef.SetMood(esSunset);
  Ef.CycleMs := 10000;
  E.StartItem(Ef.Id);
  Run(1000);
  Assert.IsTrue(Dmx(1) > 150, 'beginnt hell');
  Run(10000);
  Assert.AreEqual(0, Dmx(1), 'endet dunkel');
end;

procedure TFlowTests.StimmungGleichUndGespeichert;
var
  Ef: TEffect;
  P: TProject;
  M: TMemoryStream;
  I, Different: Integer;
  Shape: TEffectShape;
  S: TScene;
  A, B: TRGB;
begin
  Add('Generic_RGBWScheinwerfer', 3);
  // Weiß aus einer Szene darunter darf die Farbe nicht auswaschen
  S := Scene('Weiß', 'w', 1, 0);
  E.StartItem(S.Id);
  Ef := Effect(etMood, esFire);
  Ef.SetMood(esFire);
  Ef.FadeMs := 0;
  E.StartItem(Ef.Id);
  Different := 0;
  for I := 1 to 100 do
  begin
    Run(50);
    Inc(Different, Ord(Attr(0, 'dimmer') <> Attr(1, 'dimmer')) + Ord(Attr(0, 'g') <> Attr(1, 'g')));
    Assert.AreEqual(0, Attr(0, 'w'));
  end;
  Assert.IsTrue(Different > 50, 'jede Lampe flackert für sich');
  Ef.Spread := 0;
  E.StartItem(Ef.Id);
  for I := 1 to 100 do
  begin
    Run(50);
    Assert.AreEqual(Attr(0, 'g'), Attr(2, 'g'), 'alle gleich');
  end;
  for Shape in EffectShapesFor[etMood] do
  begin
    // Eine Zeitleiste muss an jeder Stelle dasselbe zeigen, gleich wie sie dorthin kam
    Ef.SetMood(Shape);
    Assert.AreEqual(MoodValue(Ef, 17.31, 2, 0.4, A), MoodValue(Ef, 17.31, 2, 0.4, B), 1E-9);
    Assert.AreEqual(A.G, B.G, 1E-6);
    Effect(etMood, Shape).SetMood(Shape);
  end;
  P := TProject.Create;
  M := TMemoryStream.Create;
  try
    E.Project.SaveToStream(M);
    M.Position := 0;
    P.LoadFromStream(M, FMessages);
    Assert.AreEqual(E.Project.Flows.Count, P.Flows.Count);
    for I := 0 to P.Flows.Count - 1 do
    begin
      Assert.IsTrue(TEffect(P.Flows[I]).Target = etMood);
      Assert.IsTrue(TEffect(P.Flows[I]).Shape = TEffect(E.Project.Flows[I]).Shape);
      Assert.AreEqual(TEffect(E.Project.Flows[I]).Low, TEffect(P.Flows[I]).Low, 1E-4);
    end;
  finally
    M.Free;
    P.Free;
  end;
end;

procedure TFlowTests.ManuelleWerteBlockieren;
var
  Ef: TEffect;
  Dimmer: Integer;
begin
  Add('Generic_RGBWScheinwerfer', 2);
  Dimmer := E.FindParams(E.Project.Fixtures[0].Id, 'dimmer')[0];
  Assert.IsTrue(E.Kernel.GetManual[Dimmer] = msNone);
  E.SetAttribute(E.Project.Fixtures[0].Id, 'dimmer', 0.5);
  Run(50);
  Assert.IsTrue(E.Kernel.GetManual[Dimmer] = msManual, 'nichts läuft darunter');
  Ef := Effect(etMood, esFire);
  Ef.SetMood(esFire);
  E.StartItem(Ef.Id);
  Run(50);
  Assert.IsTrue(E.Kernel.GetManual[Dimmer] = msBlocking);
  Assert.IsTrue(E.Kernel.GetManual(Ef.Id)[Dimmer] = msManual, 'ausgenommenes Element');
  Assert.IsTrue(E.Kernel.GetManual[E.FindParams(E.Project.Fixtures[1].Id, 'dimmer')[0]] = msNone);
  E.StopItem(Ef.Id);
  Run(50);
  Assert.IsTrue(E.Kernel.GetManual[Dimmer] = msManual, 'der Ablauf blendet nur noch aus');
  E.StartItem(Ef.Id);
  E.Kernel.ReleaseDirect([Dimmer], 200);
  Run(50);
  Assert.IsTrue(E.Kernel.GetManual[Dimmer] = msNone, 'freigegeben');
end;

procedure TFlowTests.RegenbogenSchaltetLichtEin;
var
  Ef: TEffect;
  V: TFixtureVisual;
  I, Hues: Integer;
  H, S, B, Old: Single;
begin
  Add('Lightmaxx_CompletePAR64_9ch', 2);
  Add('Lightmaxx_Vector_PixelBAR_18x15W_RGBWA', 1);
  Ef := Effect(etColor, esRainbow);
  Ef.CycleMs := 2000;
  E.StartItem(Ef.Id);
  Run(300);
  V := ComputeVisual(E.Project.Fixtures[0], E.Patch, E.Kernel.GetValues, 1);
  Assert.IsTrue(V.Intensity > 0.95, 'Dimmer und Shutter sind offen');
  V := ComputeVisual(E.Project.Fixtures[2], E.Patch, E.Kernel.GetValues, 1);
  Hues := 0;
  Old := -1;
  for I := 0 to High(V.Cells) do
  begin
    RgbToHsv(V.Cells[I], H, S, B);
    Assert.IsTrue(B > 0.95);
    if Abs(H - Old) > 0.01 then
      Inc(Hues);
    Old := H;
  end;
  Assert.AreEqual(18, Hues, 'jede Zelle hat ihre eigene Farbe');
end;

procedure TFlowTests.EffektOhneGeraete;
var
  Ef: TEffect;
begin
  Add('Generic_Dimmer', 1);
  Ef := Effect(etPosition, esCircle);
  Assert.WillRaise(procedure begin E.StartItem(Ef.Id) end, EPCDError);
  Assert.IsFalse(E.IsActive(Ef.Id));
end;

procedure TFlowTests.KnotenFaerbenNachEntfernung;
var
  N: TNodeSet;
  Node: TLightNode;
  V: array [0 .. 4] of TFixtureVisual;
  I: Integer;
begin
  Add('Generic_RGBScheinwerfer', 5); // x = 0 .. 4
  N := TNodeSet.Create;
  N.FadeMs := 0;
  Node := Default(TLightNode);
  Node.Radius := 2.5;
  Node.Level := 1;
  Node.Color := $FF0000;
  N.Nodes := [Node];
  Node.X := 4;
  Node.Color := $0000FF;
  N.Nodes := N.Nodes + [Node];
  E.Project.AddItem(N);
  E.StartItem(N.Id);
  Run(100);
  for I := 0 to 4 do
    V[I] := ComputeVisual(E.Project.Fixtures[I], E.Patch, E.Kernel.GetValues, 1);
  Assert.AreEqual(1.0, Double(V[0].Cells[0].R), 0.01);
  Assert.AreEqual(0.0, Double(V[0].Cells[0].B), 0.01);
  Assert.IsTrue(V[1].Cells[0].R < V[0].Cells[0].R);
  Assert.AreEqual(Double(V[2].Cells[0].R), Double(V[2].Cells[0].B), 0.01, 'in der Mitte beide Farben');
  Assert.IsTrue((V[2].Cells[0].R > 0.05) and (V[2].Cells[0].R < 0.5));
  Assert.AreEqual(1.0, Double(V[4].Cells[0].B), 0.01);
  // Knoten verschieben wirkt sofort
  N.Nodes[0].X := 1;
  E.ItemsChanged;
  Run(200);
  V[1] := ComputeVisual(E.Project.Fixtures[1], E.Patch, E.Kernel.GetValues, 1);
  Assert.AreEqual(1.0, Double(V[1].Cells[0].R), 0.01);
end;

procedure TFlowTests.CuesBlendenOhneHelligkeitsloch;
var
  L: TCueList;
  A, B: TScene;
  I, Lowest: Integer;
begin
  Add('Generic_Dimmer', 2);
  A := Scene('A', 'dimmer', 1, 1000);
  B := Scene('B', 'dimmer', 1, 1000);
  B.Values := Copy(B.Values, 0, 1); // Gerät 2 gehört nur zu A
  L := TCueList.Create;
  L.Cues := [TCue.Create('1'), TCue.Create('2')];
  L.Cues[0].ItemIds := [A.Id];
  L.Cues[1].ItemIds := [B.Id];
  E.Project.AddItem(L);
  E.StartItem(L.Id);
  Run(1500);
  Assert.AreEqual(255, Dmx(2));
  E.CueGo(L.Id);
  Lowest := 255;
  for I := 1 to 60 do
  begin
    Run(25);
    Lowest := Min(Lowest, Dmx(1));
    if I = 20 then
      Assert.IsTrue(InRange(Dmx(2), 110, 145), 'Gerät 2 blendet aus');
  end;
  Assert.AreEqual(255, Lowest, 'Weiß auf Weiß bleibt weiß');
  Assert.AreEqual(0, Dmx(2));
  Assert.IsFalse(E.IsActive(A.Id));
  Assert.IsTrue(E.IsActive(B.Id));
end;

procedure TFlowTests.CuelisteLaeuftDurch;
var
  L: TCueList;
begin
  Add('Generic_Dimmer', 1);
  L := TCueList.Create;
  L.Cues := [TCue.Create('1'), TCue.Create('2'), TCue.Create('3')];
  L.Cues[0].ItemIds := [Scene('A', 'dimmer', 0.2).Id];
  L.Cues[1].ItemIds := [Scene('B', 'dimmer', 0.4).Id];
  L.Cues[1].FollowMs := 1000;
  L.Cues[2].ItemIds := [Scene('C', 'dimmer', 0.6).Id];
  L.Cues[2].FadeMs := 500;
  E.Project.AddItem(L);
  Assert.AreEqual(-1, E.CueIndex(L.Id));
  E.CueGo(L.Id);
  Run(3000);
  Assert.AreEqual(0, E.CueIndex(L.Id));
  Assert.AreEqual(51, Dmx(1));
  E.CueGo(L.Id);
  Run(500);
  Assert.AreEqual(102, Dmx(1));
  Assert.AreEqual(500.0, E.CueRemainingMs(L.Id), 30);
  Run(800);
  Assert.AreEqual(2, E.CueIndex(L.Id), 'schaltet selbst weiter');
  Assert.IsTrue(InRange(Dmx(1), 110, 150), 'eigene Blendzeit des Cues');
  Run(1000);
  E.CueGo(L.Id);
  Assert.AreEqual(2, E.CueIndex(L.Id), 'letzter Cue bleibt stehen');
  E.CueBack(L.Id);
  Run(100);
  Assert.AreEqual(1, E.CueIndex(L.Id));
  L.Wrap := True;
  E.CueJump(L.Id, 2);
  E.CueGo(L.Id);
  Assert.AreEqual(0, E.CueIndex(L.Id));
  E.StopItem(L.Id);
  Run(1500);
  Assert.AreEqual(0, Dmx(1));
  Assert.IsFalse(E.IsActive(L.Id));
end;

procedure TFlowTests.CueLaesstGemeinsamesWeiterlaufen;
var
  L: TCueList;
  S: TSequence;
begin
  Add('Generic_Dimmer', 1);
  S := Sequence(smForward, [Scene('A', 'dimmer', 0.2), Scene('B', 'dimmer', 0.4), Scene('C', 'dimmer', 0.6)], 0, 1000);
  L := TCueList.Create;
  L.Cues := [TCue.Create('1'), TCue.Create('2')];
  L.Cues[0].ItemIds := [S.Id];
  L.Cues[1].ItemIds := [S.Id];
  E.Project.AddItem(L);
  E.CueGo(L.Id);
  Run(1500);
  Assert.AreEqual(102, Dmx(1));
  E.CueGo(L.Id);
  Run(100);
  Assert.AreEqual(102, Dmx(1), 'Sequenz beginnt nicht von vorn');
end;

procedure TFlowTests.ReglerStartetUndBeendet;
var
  S: TScene;
begin
  Add('Generic_Dimmer', 1);
  S := Scene('A', 'dimmer', 1, 2000);
  E.FadeItem(S.Id, 0.5);
  Run(50);
  Assert.AreEqual(128, Dmx(1));
  E.FadeItem(S.Id, 1);
  Run(50);
  Assert.AreEqual(255, Dmx(1));
  E.FadeItem(S.Id, 0);
  Run(50);
  Assert.IsFalse(E.IsActive(S.Id));
  Assert.AreEqual(0, Dmx(1));
  // Nach Regler auf 0 muss eine normale Taste wieder volles Licht bringen
  E.StartItem(S.Id, 0);
  Run(50);
  Assert.AreEqual(255, Dmx(1));
end;

procedure TFlowTests.LauflichtMuster;
var
  O: TChaserOptions;

  function Pattern(P: TChaserPattern): string;
  var
    S: TSequence;
    I: Integer;
  begin
    O.Pattern := P;
    S := TSequence.Create;
    S.ReleaseMs := 0;
    S.Steps := BuildChaser(E.Project, O);
    E.Project.AddItem(S);
    E.StartItem(S.Id);
    Run(50);
    Result := '';
    for I := 1 to Length(S.Steps) do
    begin
      Result := Result + Lit + ' ';
      Run(100);
    end;
    E.StopItem(S.Id);
    Run(50);
    Result := Result.TrimRight;
  end;

begin
  Add('Generic_RGBScheinwerfer', 4);
  O := Default(TChaserOptions);
  O.FixtureIds := AllIds;
  O.Colors := [$FF0000];
  O.Background := -1;
  O.Width := 1;
  O.HoldMs := 100;
  Assert.AreEqual('1000 0100 0010 0001', Pattern(cpForward));
  Assert.AreEqual('0001 0010 0100 1000', Pattern(cpBackward));
  Assert.AreEqual('1000 0100 0010 0001 0010 0100', Pattern(cpPingPong));
  Assert.AreEqual('1001 0110', Pattern(cpInward));
  Assert.AreEqual('0110 1001', Pattern(cpOutward));
  Assert.AreEqual('1010 0101', Pattern(cpOddEven));
  Assert.AreEqual('1000 1100 1110 1111 0000', Pattern(cpBuildUp));
  O.Width := 2;
  Assert.AreEqual('1100 0110 0011 1001', Pattern(cpForward));
  O.Colors := [$FF0000, $00FF00, $0000FF];
  Assert.AreEqual('1111 1111 1111', Pattern(cpColorChange));
  Assert.AreEqual(4, Integer(Length(Pattern(cpRandom).Split([' ']))));
  O.FixtureIds := [];
  Assert.WillRaise(procedure begin BuildChaser(E.Project, O) end, EPCDError);
end;

procedure TFlowTests.LauflichtBehaeltFarbeBeimAbblenden;
var
  O: TChaserOptions;
  S: TSequence;
  V: TFixtureVisual;
begin
  Add('Generic_RGBScheinwerfer', 3);
  O := Default(TChaserOptions);
  O.FixtureIds := AllIds;
  O.Colors := [$FF0000, $00FF00, $0000FF];
  O.Background := -1;
  O.FadeMs := 400;
  O.HoldMs := 200;
  S := TSequence.Create;
  S.Steps := BuildChaser(E.Project, O);
  E.Project.AddItem(S);
  E.StartItem(S.Id);
  Run(3 * 600 + 550); // zweiter Durchlauf, Gerät 1 leuchtet rot
  Run(250);           // Gerät 1 blendet ab, halb fertig
  V := ComputeVisual(E.Project.Fixtures[0], E.Patch, E.Kernel.GetValues, 1);
  Assert.IsTrue(InRange(V.Cells[0].R, 0.3, 0.7), FloatToStr(V.Cells[0].R));
  Assert.AreEqual(0.0, Double(V.Cells[0].G), 0.01);
  Assert.AreEqual(0.0, Double(V.Cells[0].B), 0.01);
end;

procedure TFlowTests.LoeschenEntferntVerweise;
var
  A, B: TScene;
  S: TSequence;
  L: TCueList;
  P: TPanelPage;
  Bt: TPanelButton;
begin
  Add('Generic_Dimmer', 1);
  A := Scene('A', 'dimmer', 1);
  B := Scene('B', 'dimmer', 0.5);
  S := Sequence(smForward, [A, B], 0, 100);
  L := TCueList.Create;
  L.Cues := [TCue.Create('1')];
  L.Cues[0].ItemIds := [A.Id, S.Id];
  E.Project.AddItem(L);
  P := TPanelPage.Create;
  E.Project.Panels.Add(P);
  Bt := Default(TPanelButton);
  Bt.ItemId := A.Id;
  Bt.Color := -1;
  P.SetButton(Bt);
  Bt.Column := 1;
  Bt.Action := paBlackout;
  P.SetButton(Bt);
  E.StartItem(A.Id);
  E.StartItem(S.Id);
  E.Project.RemoveItem(A.Id);
  E.ItemsChanged;
  Run(500);
  Assert.AreEqual(0, Integer(Length(S.Steps[0].SceneIds)));
  Assert.AreEqual(1, Integer(Length(S.Steps[1].SceneIds)));
  Assert.AreEqual(1, Integer(Length(L.Cues[0].ItemIds)));
  Assert.AreEqual(1, Integer(Length(P.Buttons)), 'Blackout-Taste bleibt');
  Assert.IsTrue(E.IsActive(S.Id));
end;

procedure TFlowTests.GeraetLoeschenWaehrendAllesLaeuft;
var
  S: TSequence;
  Ef: TEffect;
  N: TNodeSet;
begin
  Add('Ignition_Parsifal500', 3);
  S := Sequence(smPingPong, [Scene('A', 'dimmer', 1), Scene('B', 'dimmer', 0.5)], 50, 50);
  Ef := Effect(etPosition, esEight);
  N := TNodeSet.Create;
  E.Project.AddItem(N);
  E.StartItem(N.Id);
  E.StartItem(S.Id);
  E.StartItem(Ef.Id);
  Run(200);
  while E.Project.Fixtures.Count > 1 do
  begin
    E.Project.RemoveFixture(E.Project.Fixtures[0].Id);
    E.PatchChanged;
    Run(200);
    Assert.IsTrue(E.IsActive(S.Id) and E.IsActive(Ef.Id));
  end;
  Assert.IsTrue(Attr(0, 'dimmer') > 100);
  E.Project.RemoveFixture(E.Project.Fixtures[0].Id);
  E.PatchChanged;
  Run(500);
  Assert.IsFalse(E.IsActive(Ef.Id));
end;

{ --- Takt von Hand und aus Musik --- }

procedure TFlowTests.TaktVonHand;
var
  S: TSequence;
  I: Integer;
begin
  Add('Generic_Dimmer', 1);
  S := Sequence(smForward, [Scene('A', 'dimmer', 1), Scene('B', 'dimmer', 0.2)], 0, 9999);
  S.OnBeat := True;
  E.Project.Beat.Source := bsManual;
  E.BeatChanged;
  E.StartItem(S.Id);
  Run(10000);
  Assert.AreEqual(255, Dmx(1), 'ohne Schlag bleibt der erste Schritt');
  for I := 1 to 9 do
  begin
    E.Tap;
    Run(50);
    Assert.AreEqual(IfThen(Odd(I), 51, 255), Dmx(1), 'Schlag ' + I.ToString);
    Run(IfThen(I = 4, 20000, 350)); // auch eine lange Pause darf nichts verschieben
    Assert.AreEqual(IfThen(Odd(I), 51, 255), Dmx(1), 'wartet nach ' + I.ToString);
  end;
  // Zurück zum internen Takt: läuft wieder von selbst
  E.Project.Beat.Source := bsInternal;
  E.BeatChanged;
  E.Kernel.SetTempo(120);
  Run(300);
  Assert.AreEqual(255, Dmx(1));
end;

procedure TFlowTests.TaktVonHandMisstTempo;
var
  I: Integer;
begin
  E.Project.Beat.Source := bsManual;
  E.BeatChanged;
  for I := 1 to 6 do
  begin
    E.Tap;
    Run(IfThen(I = 4, 1000, 500)); // ein Schlag fehlt
  end;
  Assert.AreEqual(120.0, E.Kernel.Bpm, 0.5);
  Run(20000);
  Assert.AreEqual(120.0, E.Kernel.Bpm, 0.5, 'Tempo bleibt in der Pause');
end;

/// Nachgebildete Musik: Bassschläge, dazu ein durchgehender Basston, Stimme und Becken
function MakeMusic(Seconds: Integer; Bpm, Volume: Double): TArray<Single>;
var
  I: Integer;
  T, B: Double;
begin
  SetLength(Result, Seconds * BeatSampleRate);
  for I := 0 to High(Result) do
  begin
    T := I / BeatSampleRate;
    B := Frac(T * Bpm / 60) * 60 / Bpm; // Sekunden seit dem Schlag
    Result[I] := Volume * (0.6 * Exp(-B * 14) * Sin(2 * Pi * (55 * B + 1.2 * (1 - Exp(-B * 30)))) +
      0.08 * Sin(2 * Pi * 82 * T) + 0.15 * Sin(2 * Pi * 440 * T) +
      0.12 * (Random - 0.5) * Exp(-Frac(T * Bpm / 30) * 6));
  end;
end;

procedure TFlowTests.SchlaegeAusMusik;
var
  D: TBeatDetector;
  Music: TArray<Single>;
  Bpm, Volume, Last, Off: Double;
  I, Hits: Integer;
begin
  for Bpm in [70.0, 90.0, 120.0, 128.0, 174.0] do
    for Volume in [1.0, 0.03] do
    begin
      Music := MakeMusic(20, Bpm, Volume);
      D := TBeatDetector.Create;
      try
        Hits := 0;
        Last := -1;
        for I := 0 to High(Music) do
          if D.Feed(Music[I]) and (I > 4 * BeatSampleRate) then
          begin
            Inc(Hits);
            Off := Frac(I / BeatSampleRate * Bpm / 60) * 60 / Bpm;
            Assert.IsTrue(Off < 0.05, Format('%.0f BPM: Schlag %.0f ms zu spät', [Bpm, Off * 1000]));
            Last := I;
          end;
        Assert.IsTrue(Last > 0);
        Assert.AreEqual(16 * Bpm / 60, Hits, 1.1, Format('%.0f BPM bei Lautstärke %.2f', [Bpm, Volume]));
      finally
        D.Free;
      end;
    end;
  // Stille und ein gleichmäßiger Ton sind kein Takt
  D := TBeatDetector.Create;
  try
    Hits := 0;
    for I := 0 to 10 * BeatSampleRate do
      if D.Feed(0) then
        Inc(Hits);
    Assert.AreEqual(0, Hits, 'Stille');
    for I := 0 to 10 * BeatSampleRate do
      if D.Feed(0.5 * Sin(2 * Pi * 60 * I / BeatSampleRate)) and (I > BeatSampleRate) then
        Inc(Hits);
    Assert.AreEqual(0, Hits, 'Dauerton');
  finally
    D.Free;
  end;
end;

procedure TFlowTests.TaktDerSoundkarteSchaltet;
var
  S: TSequence;
  Music: TArray<Single>;
  I, Changes, Last: Integer;
begin
  Add('Generic_Dimmer', 1);
  S := Sequence(smForward, [Scene('A', 'dimmer', 1), Scene('B', 'dimmer', 0.2)], 0, 9999);
  S.OnBeat := True;
  E.BeatDevice := SilentDevice;
  E.Project.Beat.Source := bsAudio;
  E.BeatChanged;
  Assert.IsNotNull(E.Listener);
  Assert.IsFalse(E.Listener.HasSignal);
  E.StartItem(S.Id);
  Music := MakeMusic(12, 120, 0.5);
  Changes := 0;
  Last := -1;
  for I := 0 to 12 * 40 - 1 do
  begin
    E.Listener.Process(@Music[I * BeatSampleRate div 40], BeatSampleRate div 40, 1);
    Run(25);
    if I = 120 then
      Changes := 0;
    if Dmx(1) <> Last then
      Inc(Changes);
    Last := Dmx(1);
  end;
  Assert.IsTrue(InRange(Changes, 17, 19), Changes.ToString + ' Wechsel in 9 s');
  Assert.AreEqual(120.0, E.Kernel.Bpm, 3);
  Assert.IsTrue(E.Listener.HasSignal);
  // Ein neues Projekt hat wieder den internen Takt
  E.NewProject;
  Assert.IsNull(E.Listener);
end;

procedure TFlowTests.SpektrumZeigtTon;
var
  L: TBeatListener;
  Tone, Bars: TArray<Single>;
  I, Best: Integer;
begin
  L := TBeatListener.Create(SilentDevice, TBeatSettings.Default, nil);
  try
    SetLength(Tone, 8192);
    for I := 0 to High(Tone) do
      Tone[I] := 0.5 * Sin(2 * Pi * 1000 * I / BeatSampleRate);
    L.Process(@Tone[0], Length(Tone), 1);
    Bars := L.Spectrum(60, 20, 10000);
    Best := 0;
    for I := 0 to High(Bars) do
      if Bars[I] > Bars[Best] then
        Best := I;
    Assert.AreEqual(Ln(1000 / 20) / Ln(10000 / 20) * 60, Best, 1.0);
    Assert.AreEqual(1 - 6 / 72, Bars[Best], 0.03, 'halbe Aussteuerung = -6 dB');
    Assert.IsTrue(Bars[5] < 0.2, 'kein Bass');
  finally
    L.Free;
  end;
end;

{ --- Zeitsteuerung --- }

function Moment(const Text: string): TDateTime;
begin
  Result := ISO8601ToDate(Text.Replace(' ', 'T'), True);
end;

function TFlowTests.Schedule(Item: TShowItem; Mode: TScheduleMode; const Start, Stop: string): TSchedule;
begin
  Result := TSchedule.Create;
  Result.Name := 'Zeit';
  Result.ItemId := Item.Id;
  Result.Mode := Mode;
  Result.Enabled := True;
  Result.StartOn := Start <> '';
  Result.StopOn := Stop <> '';
  if Start <> '' then
    Result.StartAt := Moment(Start);
  if Stop <> '' then
    Result.StopAt := Moment(Stop);
  E.Project.AddItem(Result);
  E.ItemsChanged;
end;

procedure TFlowTests.SetClock(const Text: string);
begin
  FClock := Moment(Text);
  E.OnClock :=
    function: TDateTime
    begin
      Result := FClock;
    end;
  E.Update;
end;

procedure TFlowTests.ZeitsteuerungEinmal;
var
  A: TScene;
  S: TSchedule;
begin
  Add('Generic_Dimmer', 1);
  A := Scene('A', 'dimmer', 1);
  SetClock('2026-12-24 12:00:00');
  S := Schedule(A, smOnce, '2026-12-24 18:00:00', '2026-12-24 23:30:15');
  SetClock('2026-12-24 17:59:59');
  Assert.IsFalse(E.IsActive(A.Id));
  Assert.IsTrue(E.IsActive(S.Id));
  Assert.IsTrue(E.SchedulePending);
  SetClock('2026-12-24 18:00:00');
  Assert.IsTrue(E.IsActive(A.Id));
  // Von Hand beendet: bleibt aus
  E.StopItem(A.Id);
  SetClock('2026-12-24 18:00:01');
  SetClock('2026-12-24 20:00:00');
  Assert.IsFalse(E.IsActive(A.Id));
  E.StartItem(A.Id);
  SetClock('2026-12-24 23:30:14');
  Assert.IsTrue(E.IsActive(A.Id));
  SetClock('2026-12-24 23:30:16');
  Assert.IsFalse(E.IsActive(A.Id));
  Assert.IsFalse(E.IsActive(S.Id), 'vorbei');
  Assert.IsFalse(E.SchedulePending);
end;

procedure TFlowTests.ZeitsteuerungTaeglichUeberMitternacht;
var
  A: TScene;
  S: TSchedule;
  D: Integer;
begin
  Add('Generic_Dimmer', 1);
  A := Scene('A', 'dimmer', 1);
  SetClock('2026-12-30 12:00:00');
  S := Schedule(A, smDaily, '2000-01-01 22:00:00', '2000-01-01 02:00:00');
  E.Update;
  for D := 0 to 3 do
  begin
    FClock := Moment('2026-12-30 21:59:59') + D;
    E.Update;
    Assert.IsFalse(E.IsActive(A.Id), 'vorher');
    FClock := Moment('2026-12-30 22:00:01') + D;
    E.Update;
    Assert.IsTrue(E.IsActive(A.Id), 'läuft');
    FClock := Moment('2026-12-31 01:59:59') + D;
    E.Update;
    Assert.IsTrue(E.IsActive(A.Id), 'nach Mitternacht');
    FClock := Moment('2026-12-31 02:00:00') + D;
    E.Update;
    Assert.IsFalse(E.IsActive(A.Id), 'beendet');
  end;
  Assert.IsTrue(E.IsActive(S.Id));
end;

procedure TFlowTests.ZeitsteuerungAnWochentagen;
var
  A: TScene;
  S: TSchedule;
  At: TDateTime;
  Start: Boolean;
begin
  Add('Generic_Dimmer', 1);
  A := Scene('A', 'dimmer', 1);
  SetClock('2026-12-25 12:00:00'); // Freitag
  S := Schedule(A, smWeekly, '2000-01-01 20:00:00', '2000-01-01 01:00:00');
  S.Days := 1 shl 5; // Samstag
  E.ItemsChanged;
  SetClock('2026-12-25 21:00:00');
  Assert.IsFalse(E.IsActive(A.Id), 'Freitag');
  Assert.IsTrue(S.NextEvent(FClock, At, Start) and Start);
  Assert.AreEqual('2026-12-26 20:00', FormatDateTime('yyyy"-"mm"-"dd hh":"nn', At));
  SetClock('2026-12-26 20:00:00');
  Assert.IsTrue(E.IsActive(A.Id), 'Samstag');
  SetClock('2026-12-27 00:59:00');
  Assert.IsTrue(E.IsActive(A.Id), 'Nacht zum Sonntag');
  SetClock('2026-12-27 01:00:00');
  Assert.IsFalse(E.IsActive(A.Id));
  SetClock('2026-12-27 20:30:00');
  Assert.IsFalse(E.IsActive(A.Id), 'Sonntag');
  S.Days := 0;
  Assert.IsFalse(S.NextEvent(FClock, At, Start));
end;

procedure TFlowTests.ZeitsteuerungNachStart;
var
  A, B: TScene;
begin
  Add('Generic_Dimmer', 2);
  A := Scene('A', 'dimmer', 1);
  B := Scene('B', 'dimmer', 0.5);
  SetClock('2026-12-24 19:00:00');
  Schedule(A, smDaily, '2000-01-01 18:00:00', '2000-01-01 23:00:00');
  Schedule(B, smDaily, '2000-01-01 18:00:00', ''); // ohne Ende ist unklar, ob es noch laufen soll
  E.Update;
  Assert.IsTrue(E.IsActive(A.Id), 'holt den Start nach');
  Assert.IsFalse(E.IsActive(B.Id));
end;

procedure TFlowTests.ZeitsteuerungBeimBearbeiten;
var
  SId, BId: string;
  A, B: TScene;
  S: TSchedule;
  M: TMemoryStream;
  P: TProject;
begin
  Add('Generic_Dimmer', 2);
  A := Scene('A', 'dimmer', 1);
  B := Scene('B', 'dimmer', 0.5);
  SetClock('2026-12-24 19:00:00');
  S := Schedule(A, smOnce, '2026-12-24 18:00:00', '2026-12-24 23:00:00');
  E.Update;
  Assert.IsTrue(E.IsActive(A.Id));
  // Andere Szene ausgewählt
  S.ItemId := B.Id;
  E.ItemsChanged;
  E.Update;
  Assert.IsFalse(E.IsActive(A.Id));
  Assert.IsTrue(E.IsActive(B.Id));
  // Start in die Zukunft verschoben
  S.StartAt := Moment('2026-12-24 20:00:00');
  E.ItemsChanged;
  E.Update;
  Assert.IsFalse(E.IsActive(B.Id));
  SetClock('2026-12-24 20:00:00');
  Assert.IsTrue(E.IsActive(B.Id));
  // Ausschalten beendet das Licht, Rückgängig (neues Projekt) schaltet nicht wieder ein
  SId := S.Id; // ab hier ersetzt ein neues Projekt die Objekte
  BId := B.Id;
  M := TMemoryStream.Create;
  try
    E.Project.SaveToStream(M);
    E.StopItem(SId);
    Assert.IsFalse(E.IsActive(BId));
    Assert.IsTrue(E.TakeScheduleToggled);
    Assert.IsFalse(E.TakeScheduleToggled);
    M.Position := 0;
    P := TProject.Create;
    P.LoadFromStream(M, FMessages);
    E.ReplaceProject(P, True, FMessages);
  finally
    M.Free;
  end;
  E.Update;
  Assert.IsFalse(E.IsActive(SId) or E.IsActive(BId));
  E.StartItem(SId);
  Assert.IsTrue(E.IsActive(SId) and E.IsActive(BId), 'wieder eingeschaltet');
  E.StopAll(0);
  Assert.IsTrue(E.IsActive(SId), 'Alles aus lässt die Zeitsteuerung an');
  Assert.IsFalse(E.IsActive(BId));
  // Gelöscht
  E.StartItem(BId);
  E.Project.RemoveItem(SId);
  E.ItemsChanged;
  E.Update;
  Assert.IsFalse(E.IsActive(BId));
end;

procedure TFlowTests.ZeitsteuerungUhrVerstellt;
var
  A: TScene;
begin
  Add('Generic_Dimmer', 1);
  A := Scene('A', 'dimmer', 1);
  SetClock('2026-10-25 02:30:00');
  Schedule(A, smDaily, '2000-01-01 02:45:00', '2000-01-01 05:00:00');
  E.Update;
  SetClock('2026-10-25 02:45:00');
  Assert.IsTrue(E.IsActive(A.Id));
  E.StopItem(A.Id);
  SetClock('2026-10-25 02:00:00'); // Winterzeit
  Assert.IsFalse(E.IsActive(A.Id));
  SetClock('2026-10-25 02:44:00');
  Assert.IsFalse(E.IsActive(A.Id));
  SetClock('2026-10-25 02:45:00');
  Assert.IsTrue(E.IsActive(A.Id));
  // Der Rechner war über das Ende hinweg im Ruhezustand
  SetClock('2026-10-25 09:00:00');
  Assert.IsFalse(E.IsActive(A.Id));
end;

procedure TFlowTests.ZeitsteuerungFehler;
var
  A: TScene;
  S: TSchedule;

  procedure Fails(const Text: string);
  var
    Text2: string;
  begin
    try
      E.StartItem(S.Id);
      Text2 := 'kein Fehler';
    except
      on EPCDError do
        Text2 := '';
    end;
    Assert.AreEqual('', Text2, Text);
    Assert.IsFalse(E.IsActive(S.Id), Text);
  end;

begin
  Add('Generic_Dimmer', 1);
  A := Scene('A', 'dimmer', 1);
  SetClock('2026-12-24 12:00:00');
  S := Schedule(A, smOnce, '2026-12-23 18:00:00', '2026-12-23 19:00:00');
  S.Enabled := False;
  E.Update;
  Fails('vorbei');
  S.StartOn := False;
  S.StopOn := False;
  Fails('ohne Zeit');
  S.StartOn := True;
  S.Mode := smWeekly;
  S.Days := 0;
  Fails('ohne Wochentag');
  S.Mode := smDaily;
  S.ItemId := '';
  Fails('ohne Ziel');
  S.ItemId := A.Id;
  E.StartItem(S.Id);
  Assert.IsTrue(E.IsActive(S.Id));
  // Ziel gelöscht: bleibt ohne Absturz stehen
  E.Project.RemoveItem(A.Id);
  E.ItemsChanged;
  SetClock('2026-12-24 18:00:00');
  Assert.IsFalse(E.IsActive(S.Id));
end;

procedure TFlowTests.TaktUndZeitSpeichern;
var
  M: TMemoryStream;
  P: TProject;
  S, L: TSchedule;
begin
  Add('Generic_Dimmer', 1);
  S := Schedule(Scene('A', 'dimmer', 1), smWeekly, '2026-12-24 18:00:00', '2026-12-25 02:30:15');
  S.Days := 1 + 64;
  S.StartOn := False;
  E.Project.Beat.Source := bsManual;
  E.Project.Beat.LowHz := 55;
  E.Project.Beat.HighHz := 155;
  E.Project.Beat.Sensitivity := 0.75;
  // Eine Zeitsteuerung steht auch dann richtig in der Datei, wenn ihr Ziel erst nach ihr kommt
  E.Project.Flows.Move(E.Project.Flows.Count - 1, 0);
  M := TMemoryStream.Create;
  P := TProject.Create;
  try
    E.Project.SaveToStream(M);
    M.Position := 0;
    P.LoadFromStream(M, FMessages);
    Assert.AreEqual('', FMessages.AsText);
    Assert.IsTrue(P.Beat.Source = bsManual);
    Assert.AreEqual(55.0, P.Beat.LowHz, 1E-6);
    Assert.AreEqual(155.0, P.Beat.HighHz, 1E-6);
    Assert.AreEqual(0.75, P.Beat.Sensitivity, 1E-6);
    L := P.FindItem(S.Id) as TSchedule;
    Assert.IsTrue(L.Enabled and L.StopOn and not L.StartOn);
    Assert.AreEqual(S.Signature, L.Signature);
  finally
    P.Free;
    M.Free;
  end;
end;

procedure TFlowTests.AllesSpeichernUndLaden;
var
  M: TMemoryStream;
  P: TProject;
  Ef: TEffect;
  S: TSequence;
  N: TNodeSet;
  L: TCueList;
  Page: TPanelPage;
  B: TPanelButton;
  Node: TLightNode;
  Second: TMemoryStream;

  function Text(Stream: TMemoryStream; const Name: string): string;
  var
    Z: TZipFile;
    Bytes: TBytes;
  begin
    Z := TZipFile.Create;
    try
      Stream.Position := 0;
      Z.Open(Stream, zmRead);
      Z.Read(Name, Bytes);
      Result := TEncoding.UTF8.GetString(Bytes);
    finally
      Z.Free;
    end;
  end;

begin
  Add('Ignition_Parsifal500', 2);
  S := Sequence(smPingPong, [Scene('A', 'dimmer', 1), Scene('B', 'dimmer', 0.5)], 120, 340);
  S.Loops := 3;
  S.Speed := 1.25;
  S.OnBeat := True;
  S.Category := 'Tanz';
  S.Steps[1].Beats := 0.5;
  S.Steps[1].Values := Copy(E.Project.Scenes[0].Values);
  Ef := Effect(etPosition, esCustom);
  Ef.Points := [TPathPoint.Create(-0.5, 0.25), TPathPoint.Create(1, 1)];
  Ef.Wings := True;
  Ef.FixedCenter := True;
  Ef.CenterPan := 0.3;
  Ef.Color2 := $123456;
  Ef.LightOn := False;
  N := TNodeSet.Create;
  N.Name := 'Knoten äöü';
  Node := Default(TLightNode);
  Node.Name := 'links';
  Node.X := -1.5;
  Node.Radius := 2;
  Node.Color := $00FF80;
  Node.Amber := 0.5;
  Node.Level := 0.75;
  N.Nodes := [Node];
  E.Project.AddItem(N);
  L := TCueList.Create;
  L.Wrap := True;
  L.Cues := [TCue.Create('Beginn'), TCue.Create('Ende')];
  L.Cues[0].ItemIds := [S.Id, N.Id];
  L.Cues[0].FollowMs := 5000;
  L.Cues[1].Comment := 'Vorhang zu';
  L.Cues[1].FadeMs := 0;
  E.Project.AddItem(L);
  Page := TPanelPage.Create;
  Page.Name := 'Seite 1';
  Page.Columns := 7;
  B := Default(TPanelButton);
  B.Column := 6;
  B.Row := 2;
  B.Action := paFader;
  B.ItemId := L.Id;
  B.Title := 'Los';
  B.Color := $FF8000;
  Page.SetButton(B);
  E.Project.Panels.Add(Page);

  M := TMemoryStream.Create;
  Second := TMemoryStream.Create;
  P := TProject.Create;
  try
    E.Project.SaveToStream(M);
    M.Position := 0;
    P.LoadFromStream(M, FMessages);
    Assert.AreEqual('', FMessages.AsText);
    P.SaveToStream(Second);
    // Dieselbe Datei nach Laden und Speichern: nichts ging verloren
    Assert.AreEqual(Text(M, 'flows.json'), Text(Second, 'flows.json'));
    Assert.AreEqual(Text(M, 'panels.json'), Text(Second, 'panels.json'));
    Assert.AreEqual(Text(M, 'scenes.json'), Text(Second, 'scenes.json'));
    Assert.AreEqual(4, P.Flows.Count);
    Assert.AreEqual(0.5, TSequence(P.Flows[0]).Steps[1].Beats, 1E-9);
    Assert.AreEqual(-0.5, TEffect(P.Flows[1]).Points[0].X, 1E-6);
    Assert.AreEqual(-1.5, TNodeSet(P.Flows[2]).Nodes[0].X, 1E-6);
    Assert.AreEqual(5000, TCueList(P.Flows[3]).Cues[0].FollowMs);
    Assert.AreEqual(-1, TCueList(P.Flows[3]).Cues[1].FollowMs);
    Assert.AreEqual('Los', P.Panels[0].Buttons[0].Title);
  finally
    P.Free;
    Second.Free;
    M.Free;
  end;
end;

procedure TFlowTests.BeschaedigteAblaeufe;
var
  P: TProject;
  Z: TZipFile;
  M: TMemoryStream;

  procedure Put(const Name, Json: string);
  begin
    Z.Add(TEncoding.UTF8.GetBytes(Json), Name);
  end;

begin
  M := TMemoryStream.Create;
  P := TProject.Create;
  Z := TZipFile.Create;
  try
    Z.Open(M, zmWrite);
    Put('manifest.json', '{"format":"PC_DIMMER","formatVersion":1}');
    Put('fixture-types.json', '[]');
    Put('fixtures.json', '[]');
    Put('groups.json', '[]');
    Put('scenes.json', '[{"id":"s1","name":"A"}]');
    Put('outputs.json', '[]');
    Put('flows.json', '[1, {"type":"unbekannt","id":"x"}, {"type":"scene","id":"y"},' +
      '{"type":"sequence","id":"q","speed":-5,"mode":"falsch","loops":-3,"steps":[5,{"holdMs":-100,"scenes":["s1","weg"]}]},' +
      '{"type":"effect","id":"e","shape":"rainbow","target":"dimmer","cycleMs":0,"points":[[1],["a",2],[9,9]],"color1":"rot"},' +
      '{"type":"cuelist","id":"c","cues":[{"items":["c","q","weg"]}]},' +
      '{"type":"nodes","id":"q"}, {"type":"nodes","id":"n","nodes":[{"radius":0,"level":7}]}]');
    Put('panels.json', '[{"id":"p","columns":999,"buttons":[{"column":0,"row":1,"action":"toggle"},' +
      '{"column":1,"row":1,"action":"toggle","item":"weg"},{"column":2,"row":1,"action":"tap"}]}]');
    Z.Close;
    M.Position := 0;
    P.LoadFromStream(M, FMessages);
    Assert.AreEqual(4, P.Flows.Count);
    Assert.IsTrue(TSequence(P.Flows[0]).Speed > 0);
    Assert.AreEqual(0, TSequence(P.Flows[0]).Steps[0].HoldMs);
    Assert.AreEqual(1, Integer(Length(TSequence(P.Flows[0]).Steps[0].SceneIds)));
    Assert.IsTrue(TEffect(P.Flows[1]).Shape = esWave);
    Assert.IsTrue(TEffect(P.Flows[1]).CycleMs >= 100);
    Assert.AreEqual(1, Integer(Length(TEffect(P.Flows[1]).Points)));
    Assert.AreEqual(1, Integer(Length(TCueList(P.Flows[2]).Cues[0].ItemIds)), 'keine Cueliste in sich selbst');
    Assert.IsTrue(TNodeSet(P.Flows[3]).Nodes[0].Radius > 0);
    Assert.AreEqual(1, Integer(Length(P.Panels[0].Buttons)));
    Assert.AreEqual(4, FMessages.CountOf(msError));
  finally
    Z.Free;
    P.Free;
    M.Free;
  end;
end;

procedure TFlowTests.ZufallsbedienungImThread;
var
  I, K: Integer;
  Id: string;
  S: TSequence;
  Ef: TEffect;
  N: TNodeSet;
  L: TCueList;
  Node: TLightNode;
  Value: Single;
begin
  Add('Ignition_Parsifal500', 4);
  Add('Lightmaxx_Vector_PixelBAR_18x15W_RGBWA', 1);
  Add('Generic_RGBWScheinwerfer', 6);
  Scene('A', 'dimmer', 1, 30);
  Scene('B', 'r', 1, 0);
  Scene('C', 'pan', 0.3, 50);
  S := Sequence(smRandom, [E.Project.Scenes[0], E.Project.Scenes[1], E.Project.Scenes[2]], 10, 20);
  Ef := Effect(etPosition, esCircle);
  Ef.CycleMs := 100;
  Effect(etColor, esRainbow).CycleMs := 100;
  Effect(etDimmer, esSparkle).OnBeat := True;
  N := TNodeSet.Create;
  Node := Default(TLightNode);
  Node.Radius := 5;
  Node.Level := 1;
  Node.Color := $FFFFFF;
  N.Nodes := [Node];
  E.Project.AddItem(N);
  L := TCueList.Create;
  L.Wrap := True;
  for I := 1 to 5 do
  begin
    L.Cues := L.Cues + [TCue.Create(I.ToString)];
    for K := 1 to 3 do
      L.Cues[I - 1].ItemIds := L.Cues[I - 1].ItemIds + [E.Project.Flows[Random(E.Project.Flows.Count)].Id];
    L.Cues[I - 1].FollowMs := Random(60);
  end;
  E.Project.AddItem(L);
  E.Kernel.Start(1); // schneller Takt: mehr Überschneidungen zwischen den Threads
  for I := 1 to 6000 do
  begin
    if Random(4) = 0 then
      Id := E.Project.Scenes[Random(E.Project.Scenes.Count)].Id
    else
      Id := E.Project.Flows[Random(E.Project.Flows.Count)].Id;
    case Random(14) of
      0, 1, 2: E.ToggleItem(Id);
      3: E.StartItem(Id, Random(50));
      4: E.StopItem(Id, Random(50));
      5: E.FadeItem(Id, Random(3) / 2);
      6: E.CueGo(L.Id);
      7: E.Tap;
      8: E.PatchChanged;
      9: begin
          S.Speed := 0.5 + Random * 3;
          Ef.FixedCenter := Random(2) = 0;
          Ef.Spread := Random;
          E.ItemsChanged;
        end;
      10: if (I mod 40 = 0) and (E.Project.Fixtures.Count > 3) then
        begin
          // Der erste Moving Head bleibt, sonst hätte die Bewegung kein Gerät mehr
          E.Project.RemoveFixture(E.Project.Fixtures[1 + Random(E.Project.Fixtures.Count - 1)].Id);
          E.PatchChanged;
        end;
      11: E.SetAttribute(E.Project.Fixtures[0].Id, 'pan', Random);
      12: E.Kernel.ClearDirect(Random(20));
      13: if Random(10) = 0 then
          E.StopAll(10);
    end;
    E.Update;
    if I mod 100 = 0 then
      for Value in E.Kernel.GetValues do
        Assert.IsTrue((Value >= 0) and (Value <= 1));
  end;
  Assert.IsTrue(E.Kernel.GetStats.TickCount > 0);
  E.StopAll(0);
  E.Kernel.ClearDirect(0);
  Sleep(50);
  Assert.AreEqual(0, Integer(Length(E.Kernel.GetPlaybacks)));
  for K := 0 to High(E.Patch.Params) do
    Assert.AreEqual(Double(E.Patch.Params[K].Default), Double(E.Kernel.GetValues[K]), 1E-6);
end;

initialization
  TDUnitX.RegisterTestFixture(TFlowTests);

end.
