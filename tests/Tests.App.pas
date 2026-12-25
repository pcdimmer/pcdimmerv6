unit Tests.App;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, PCD.Types, PCD.Items, PCD.FixtureType,
  PCD.Project, PCD.Kernel, PCD.Color, App.Controller;

type
  [TestFixture]
  TColorTests = class
  public
    [Test] procedure RgbCmyUndFarbrad;
    [Test] procedure HsvHinUndZurueck;
    [Test] procedure ZellenreihenfolgeOhneLuecken;
  end;

  [TestFixture]
  TControllerTests = class
  private
    C: TController;
    FTime: Double;
    procedure Add(const Key: string; Count: Integer; Universe: Integer = 0; Address: Integer = 0);
    procedure Run(Ms: Integer);
    function Dmx(Address: Integer): Integer;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure BibliothekUndSuche;
    [Test] procedure GeraeteHinzufuegenVergibtAdressen;
    [Test] procedure UniversumsgrenzeBeimHinzufuegen;
    [Test] procedure RueckgaengigUndWiederholen;
    [Test] procedure RueckgaengigLaesstSzeneLaufen;
    [Test] procedure ZusammengefassteAenderungen;
    [Test] procedure FarbeOeffnetDimmerUndShutter;
    [Test] procedure SzeneSpeichernUndAbspielen;
    [Test] procedure SzeneBearbeitenUndAktualisieren;
    [Test] procedure GeraeteAusSzeneEntfernen;
    [Test] procedure NurAusgewaehlteGeraeteSpeichern;
    [Test] procedure GesamtesBuehnenbildSpeichern;
    [Test] procedure MatrixzellenBleibenEinzeln;
    [Test] procedure BuehnenbildZeigtFarben;
    [Test] procedure SpeichernUndOeffnen;
    [Test] procedure SchrittAufnehmenUndBearbeiten;
    [Test] procedure CueAufnehmenOhneSprung;
    [Test] procedure PanelTasten;
    [Test] procedure NeueAblaeufePassenZuDenGeraeten;
    [Test] procedure FertigerEffektUndFreigabe;
    [Test] procedure KalibrierungVerrechnetPanUndTilt;
    [Test] procedure KalibrierenFaehrtDirekt;
    [Test] procedure Zufallsbedienung;
  end;

implementation

uses
  System.IOUtils, System.Math, Tests.Files;

{ TColorTests }

function Attr(const A: TArray<TAttributeValue>; const Name: string): Double;
var
  V: TAttributeValue;
begin
  for V in A do
    if V.Attribute = Name then
      Exit(V.Value);
  Result := -1;
end;

procedure TColorTests.RgbCmyUndFarbrad;
var
  T: TFixtureType;
  A: TArray<TAttributeValue>;
  S: TFixtureRange;
  Ch: TFixtureChannel;
begin
  T := LoadType('Generic_RGBWScheinwerfer');
  try
    A := ColorToAttributes(T, TRGB.Create(1, 0.5, 0.25), True);
    Assert.AreEqual(1.0, Attr(A, 'r'), 1E-6);
    Assert.AreEqual(0.5, Attr(A, 'g'), 1E-6);
    Assert.AreEqual(0.25, Attr(A, 'w'), 1E-6);
    Assert.AreEqual(-1.0, Attr(ColorToAttributes(T, TRGB.Create(1, 1, 1)), 'w'), 1E-6);
  finally
    T.Free;
  end;
  T := LoadType('Ignition_Parsifal500');
  try
    // Jede Farbe des Farbrads muss sich selbst wiederfinden
    Ch := T.FindKind(ckColorWheel1);
    for S in Ch.Ranges do
      if S.Color >= 0 then
      begin
        A := ColorToAttributes(T, TRGB.FromInt(S.Color));
        Assert.AreEqual(1, Integer(Length(A)));
        Assert.IsTrue(A[0].Value >= 0);
      end;
  finally
    T.Free;
  end;
end;

procedure TColorTests.HsvHinUndZurueck;
var
  I: Integer;
  A, B: TRGB;
  H, S, V: Single;
begin
  RandSeed := 1;
  for I := 1 to 2000 do
  begin
    A := TRGB.Create(Random, Random, Random);
    RgbToHsv(A, H, S, V);
    B := HsvToRgb(H, S, V);
    Assert.AreEqual(Double(A.R), Double(B.R), 1E-4);
    Assert.AreEqual(Double(A.G), Double(B.G), 1E-4);
    Assert.AreEqual(Double(A.B), Double(B.B), 1E-4);
  end;
end;

procedure TColorTests.ZellenreihenfolgeOhneLuecken;
var
  T: TFixtureType;
  Order, I, X, Y: Integer;
  Used: array [0 .. 3, 0 .. 2] of Boolean;
begin
  T := TFixtureType.Create;
  try
    T.CellsX := 4;
    T.CellsY := 3;
    for Order := 1 to 4 do
    begin
      T.CellOrder := Order;
      FillChar(Used, SizeOf(Used), 0);
      for I := 0 to 11 do
      begin
        CellPosition(T, I, X, Y);
        Assert.IsTrue(InRange(X, 0, 3) and InRange(Y, 0, 2) and not Used[X, Y]);
        Used[X, Y] := True;
      end;
    end;
  finally
    T.Free;
  end;
end;

{ TControllerTests }

procedure TControllerTests.Setup;
begin
  C := TController.Create;
  C.DeviceLibrary.Load([DevicesFolder], C.Messages);
  FTime := 0;
  Run(0);
end;

procedure TControllerTests.TearDown;
begin
  C.Free;
end;

procedure TControllerTests.Run(Ms: Integer);
var
  I: Integer;
begin
  // Play und SetDirect nehmen die Zeit des letzten Schritts, deshalb zwei
  C.Engine.Kernel.Tick(FTime);
  for I := 1 to Ms div 25 do
  begin
    FTime := FTime + 25;
    C.Engine.Kernel.Tick(FTime);
  end;
end;

function TControllerTests.Dmx(Address: Integer): Integer;
begin
  Result := C.Engine.Kernel.GetFrame[(Address - 1) div 512][(Address - 1) mod 512];
end;

procedure TControllerTests.Add(const Key: string; Count, Universe, Address: Integer);
var
  O: TAddFixtureOptions;
  T: TFixtureType;
begin
  O.Count := Count;
  O.Name := Key;
  O.Universe := Universe;
  O.Address := Address;
  O.CreateGroup := Count > 1;
  for T in C.DeviceLibrary.Types do
    if T.Key = Key then
    begin
      C.AddFixtures(T, O);
      Exit;
    end;
  Assert.Fail('Gerät fehlt: ' + Key);
end;

function MovingHead(C: TController): TFixture;
var
  T, Copy: TFixtureType;
  O: TAddFixtureOptions;
begin
  O := Default(TAddFixtureOptions);
  O.Count := 1;
  O.Name := 'Kopf';
  Copy := nil;
  for T in C.DeviceLibrary.Types do
    if T.Has(ckPan) and T.Has(ckTilt) and (T.FindKind(ckPan).FineOffset >= 0) then
      Copy := T;
  Assert.IsNotNull(Copy, 'Moving Head mit 16 Bit in der Bibliothek');
  C.AddFixtures(Copy, O);
  Result := C.Engine.Project.Fixtures.Last;
end;

procedure TControllerTests.KalibrierungVerrechnetPanUndTilt;
var
  Id: string;

  function Head: TFixture;
  begin
    Result := C.Engine.Project.FindFixture(Id);
  end;

  function Raw(Kind: TChannelKind): Double;
  var
    Ch: TFixtureChannel;
  begin
    Ch := Head.FixtureType.FindKind(Kind);
    Result := (Dmx(Head.Address + Ch.Offset + 1) * 256 + Dmx(Head.Address + Ch.FineOffset + 1)) / 65535;
  end;

  procedure Check(Pan, Tilt, RawPan, RawTilt: Double; const Text: string);
  begin
    C.Engine.SetAttribute(Id, 'pan', Pan);
    C.Engine.SetAttribute(Id, 'tilt', Tilt);
    Run(50);
    Assert.AreEqual(RawPan, Raw(ckPan), 1E-4, Text + ', Pan');
    Assert.AreEqual(RawTilt, Raw(ckTilt), 1E-4, Text + ', Tilt');
    Assert.AreEqual(Pan, C.Engine.GetAttribute(Id, 'pan'), 1E-5, 'Bedienung zeigt die Wunschrichtung');
  end;

var
  Cal: TCalibration;
  S: TMemoryStream;
  P: TProject;
begin
  Id := MovingHead(C).Id;
  Check(0.2, 0.7, 0.2, 0.7, 'ohne Kalibrierung');
  Cal := TCalibration.Create('Bühne');
  Cal.Pan[0] := 0.1;  Cal.Tilt[0] := 0.2;
  Cal.Pan[1] := 0.7;  Cal.Tilt[1] := 0.1;
  Cal.Pan[2] := 0.9;  Cal.Tilt[2] := 0.8;
  Cal.Pan[3] := 0.3;  Cal.Tilt[3] := 0.6;
  C.BeginEdit('Kalibrierung');
  Head.Calibrations := [TCalibration.Create('leer'), Cal];
  Head.Calibration := 1;
  C.EndEdit;
  Check(0, 0, 0.1, 0.2, 'oben links');
  Check(1, 0, 0.7, 0.1, 'oben rechts');
  Check(1, 1, 0.9, 0.8, 'unten rechts');
  Check(0, 1, 0.3, 0.6, 'unten links');
  Check(0.5, 0.5, 0.5, 0.425, 'Mitte');
  Check(0.25, 0.75, 0.75 * (0.75 * 0.3 + 0.25 * 0.9) + 0.25 * (0.75 * 0.1 + 0.25 * 0.7),
    0.75 * (0.75 * 0.6 + 0.25 * 0.8) + 0.25 * (0.75 * 0.2 + 0.25 * 0.1), 'dazwischen');
  C.BeginEdit('Umkehren');
  Head.InvertPan := True;
  C.EndEdit;
  Check(0, 0, 0.9, 0.2, 'Umkehrung wirkt nach der Kalibrierung');
  C.Undo;
  Check(0, 0, 0.1, 0.2, 'rückgängig');
  C.Undo;
  Check(0.2, 0.7, 0.2, 0.7, 'wieder ohne Kalibrierung');
  C.Redo;

  S := TMemoryStream.Create;
  P := TProject.Create;
  try
    C.Engine.Project.SaveToStream(S);
    S.Position := 0;
    P.LoadFromStream(S, C.Messages);
    Assert.AreEqual(1, P.Fixtures[0].Calibration);
    Assert.AreEqual('Bühne', P.Fixtures[0].Calibrations[1].Name);
    Assert.AreEqual(0.9, P.Fixtures[0].Calibrations[1].Pan[2], 1E-6);
    Assert.AreEqual(0.6, P.Fixtures[0].Calibrations[1].Tilt[3], 1E-6);
  finally
    P.Free;
    S.Free;
  end;
end;

procedure TControllerTests.KalibrierenFaehrtDirekt;
var
  F: TFixture;
  Pan, Dimmer: TFixtureChannel;
begin
  F := MovingHead(C);
  C.BeginEdit('Kalibrierung');
  F.Calibrations := [TCalibration.Create('A')];
  F.Calibration := 0;
  C.EndEdit;
  Pan := F.FixtureType.FindKind(ckPan);
  Dimmer := F.FixtureType.FindKind(ckDimmer);
  C.Engine.SetAttribute(F.Id, 'pan', 0);
  Run(50);
  Assert.AreEqual(64, Dmx(F.Address + Pan.Offset + 1), 'kalibriert');
  C.AimFixture(F, 0.9, 0.1, True);
  Run(50);
  Assert.AreEqual(230, Dmx(F.Address + Pan.Offset + 1), 'direkt angefahren');
  if Dimmer <> nil then
    Assert.IsTrue(Dmx(F.Address + Dimmer.Offset + 1) > 0, 'Lampe leuchtet');
  C.EndAim;
  Run(50);
  Assert.AreEqual(64, Dmx(F.Address + Pan.Offset + 1), 'steht wieder wie vorher');
  if Dimmer <> nil then
    Assert.AreEqual(0, Dmx(F.Address + Dimmer.Offset + 1), 'Lampe wieder aus');
  Assert.AreEqual(1, C.DirectCount, 'nichts bleibt eingestellt');
end;

procedure TControllerTests.BibliothekUndSuche;
begin
  Assert.AreEqual(DeviceFileCount, C.DeviceLibrary.Types.Count);
  Assert.AreEqual(0, C.Messages.Count);
  Assert.AreEqual(DeviceFileCount, Integer(Length(C.DeviceLibrary.Search(''))));
  Assert.AreEqual(1, Integer(Length(C.DeviceLibrary.Search('parsifal'))));
  Assert.IsTrue(Length(C.DeviceLibrary.Search('lightmaxx par')) >= 2);
  Assert.AreEqual(0, Integer(Length(C.DeviceLibrary.Search('gibt es nicht'))));
end;

procedure TControllerTests.GeraeteHinzufuegenVergibtAdressen;
var
  I, N: Integer;
begin
  Add('Generic_RGBScheinwerfer', 4);
  N := C.Engine.Project.Fixtures[0].FixtureType.Footprint;
  Assert.AreEqual(4, C.Engine.Project.Fixtures.Count);
  for I := 0 to 3 do
    Assert.AreEqual(I * N, C.Engine.Project.Fixtures[I].Address);
  Assert.AreEqual(1, C.Engine.Project.Groups.Count);
  Assert.AreEqual(4, Integer(Length(C.SelectedFixtures)));
  Assert.AreNotEqual('', C.CheckAddress(C.DeviceLibrary.Types[0], 1, 0, 0));
  Assert.IsTrue(C.Modified);
  // Belegte Adressen werden übersprungen
  Add('Generic_Dimmer', 1);
  Assert.AreEqual(4 * N, C.Engine.Project.Fixtures[4].Address);
end;

procedure TControllerTests.UniversumsgrenzeBeimHinzufuegen;
begin
  Add('Generic_RGBScheinwerfer', 3, 0, 507);
  Assert.AreEqual(0, C.Engine.Project.Fixtures[0].Universe);
  Assert.AreEqual(1, C.Engine.Project.Fixtures[1].Universe);
  Assert.AreEqual(0, C.Engine.Project.Fixtures[1].Address);
  C.Engine.Project.CheckPatch(C.Messages);
  Assert.AreEqual(0, C.Messages.Count);
end;

procedure TControllerTests.RueckgaengigUndWiederholen;
begin
  Add('Generic_RGBScheinwerfer', 2);
  C.MoveSelected(1, 2);
  C.DeleteSelected;
  Assert.AreEqual(0, C.Engine.Project.Fixtures.Count);
  Assert.AreEqual(0, C.Engine.Project.Groups.Count, 'leere Gruppen verschwinden');
  C.Undo;
  Assert.AreEqual(2, C.Engine.Project.Fixtures.Count);
  Assert.AreEqual(2, Integer(Length(C.Engine.Project.Groups[0].FixtureIds)));
  Assert.AreEqual(3.5, C.Engine.Project.Fixtures[0].Y, 1E-9);
  C.Undo;
  Assert.AreEqual(1.5, C.Engine.Project.Fixtures[0].Y, 1E-9);
  C.Undo;
  Assert.AreEqual(0, C.Engine.Project.Fixtures.Count);
  Assert.AreEqual('', C.UndoText);
  C.Redo;
  C.Redo;
  C.Redo;
  Assert.AreEqual(0, C.Engine.Project.Fixtures.Count);
  Assert.AreEqual('', C.RedoText);
end;

procedure TControllerTests.RueckgaengigLaesstSzeneLaufen;
var
  Id: string; // Objekte des Projekts sind nach "Rückgängig" neu erzeugt
begin
  Add('Generic_RGBScheinwerfer', 1);
  C.SetColor(TRGB.Create(1, 0, 0));
  Run(100);
  Id := C.CreateScene('Rot', 0).Id;
  C.ClearDirect;
  C.ToggleScene(Id);
  Run(1000);
  Assert.AreEqual(255, Dmx(1));
  C.MoveSelected(1, 1);
  C.Undo;
  Run(100);
  Assert.IsTrue(C.Engine.Kernel.IsPlaying(Id));
  Assert.AreEqual(255, Dmx(1));
end;

procedure TControllerTests.ZusammengefassteAenderungen;
var
  I: Integer;
begin
  Add('Generic_RGBScheinwerfer', 1);
  for I := 1 to 5 do
  begin
    C.BeginEdit('Drehen', 'rot');
    C.Engine.Project.Fixtures[0].Rotation := I;
    C.EndEdit(False);
  end;
  C.Undo;
  Assert.AreEqual(0.0, C.Engine.Project.Fixtures[0].Rotation, 1E-9);
  Assert.AreEqual(1, C.Engine.Project.Fixtures.Count);
  C.Redo;
  Assert.AreEqual(5.0, C.Engine.Project.Fixtures[0].Rotation, 1E-9);
end;

procedure TControllerTests.FarbeOeffnetDimmerUndShutter;
var
  F: TFixture;
  V: TFixtureVisual;
begin
  Add('Ignition_Parsifal500', 1);
  F := C.Engine.Project.Fixtures[0];
  Run(100);
  V := ComputeVisual(F, C.Engine.Patch, C.Engine.Kernel.GetValues, 1);
  Assert.AreEqual(0.0, Double(V.Intensity), 1E-6);
  C.SetColor(TRGB.Create(1, 0, 0));
  Run(100);
  V := ComputeVisual(F, C.Engine.Patch, C.Engine.Kernel.GetValues, 1);
  Assert.IsTrue(V.Intensity > 0.5, 'Licht muss sichtbar sein');
  Assert.IsTrue(V.HasPanTilt);
end;

procedure TControllerTests.SzeneSpeichernUndAbspielen;
var
  S: TScene;
begin
  Add('Generic_RGBScheinwerfer', 2);
  Assert.WillRaise(procedure begin C.CreateScene('Leer', 0) end, EPCDError);
  C.SetColor(TRGB.Create(0, 1, 0));
  Run(100);
  S := C.CreateScene('Grün', 1000);
  Assert.AreEqual(S.Id, C.EditingSceneId);
  Assert.AreEqual(1, Integer(Length(C.SceneColors(S))));
  Assert.AreEqual(1.0, Double(C.SceneColors(S)[0].G), 1E-6);
  C.ClearDirect;
  Run(1000);
  Assert.AreEqual(0, C.DirectCount);
  Assert.AreEqual(0, Dmx(2));
  C.ToggleScene(S.Id);
  Run(500);
  Assert.IsTrue(InRange(Dmx(2), 110, 145), 'Mitte der Überblendung: ' + Dmx(2).ToString);
  Run(600);
  Assert.AreEqual(255, Dmx(2));
  C.ToggleScene(S.Id);
  Run(2000);
  Assert.AreEqual(0, Dmx(2));
end;

procedure TControllerTests.NurAusgewaehlteGeraeteSpeichern;
var
  Id: string;
  Ids: TArray<string>;
  F: TFixture;

  function Values(const FixtureId: string): Integer;
  var
    V: TSceneValue;
  begin
    Result := 0;
    for V in C.Engine.Project.FindScene(Id).Values do
      Inc(Result, Ord(V.FixtureId = FixtureId));
  end;

begin
  Add('Generic_RGBScheinwerfer', 3);
  for F in C.Engine.Project.Fixtures do
    Ids := Ids + [F.Id];
  C.Select(Ids);
  C.SetColor(TRGB.Create(0, 1, 0));
  Run(100);
  C.Select([Ids[1]]);
  Id := C.CreateScene('A', 0, False, True).Id;
  Assert.AreEqual(0, Values(Ids[0]));
  Assert.AreEqual(3, Values(Ids[1]));
  Assert.AreEqual(0, Values(Ids[2]));
  Assert.AreEqual(255, Dmx(2), 'das Bühnenbild bleibt stehen');
  Id := C.CreateScene('B', 0, True, True).Id;
  Assert.AreEqual(0, Values(Ids[0]), 'ganzes Bühnenbild, trotzdem nur ausgewählte');
  Assert.IsTrue(Values(Ids[1]) > 0);
  // Aktualisieren nimmt Gerät 3 dazu und lässt Gerät 2 in der Szene
  C.Select([Ids[2]]);
  C.UpdateScene(Id, True);
  Assert.AreEqual(0, Values(Ids[0]));
  Assert.IsTrue(Values(Ids[1]) > 0);
  Assert.AreEqual(3, Values(Ids[2]));
  C.UpdateScene(Id);
  Assert.AreEqual(3, Values(Ids[0]), 'ohne Haken wie bisher alle');
  C.ClearDirect;
  Run(1000);
  Assert.WillRaise(procedure begin C.CreateScene('C', 0, False, True) end, EPCDError);
end;

procedure TControllerTests.GeraeteAusSzeneEntfernen;
var
  Id: string;
  Ids: TArray<string>;
  F: TFixture;

  function Values: Integer;
  begin
    Result := Length(C.Engine.Project.FindScene(Id).Values);
  end;

begin
  Add('Generic_RGBScheinwerfer', 3);
  for F in C.Engine.Project.Fixtures do
    Ids := Ids + [F.Id];
  C.Select(Ids);
  C.SetColor(TRGB.Create(0, 1, 0));
  Run(100);
  Id := C.CreateScene('A', 0).Id;
  Assert.AreEqual(9, Values);
  C.ClearDirect;
  Run(1000);
  C.ToggleScene(Id);
  Run(500);
  C.EditScene(Id);
  Run(100);
  C.Select([Ids[0], Ids[1]]);
  Assert.IsTrue(C.CanRemoveFromScene);
  C.RemoveSelectedFromScene;
  Run(1000);
  Assert.AreEqual(3, Values);
  Assert.IsFalse(C.CanRemoveFromScene);
  Assert.AreEqual(0, Dmx(2), 'auch in der laufenden Szene aus');
  Assert.AreEqual(255, Dmx(8), 'drittes Gerät bleibt');
  // Aktualisieren darf sie nicht zurückbringen
  C.UpdateScene(Id);
  Assert.AreEqual(3, Values);
  C.Undo;
  Assert.AreEqual(3, Values);
  C.Undo;
  Run(100);
  Assert.AreEqual(9, Values);
  C.UpdateScene(Id);
  Assert.AreEqual(9, Values, 'nach Rückgängig gehen die Geräte nicht verloren');
  C.Undo;
  C.Redo;
  // Auch das letzte Gerät darf heraus, danach lässt sich die Szene neu füllen
  C.Select(Ids);
  C.RemoveSelectedFromScene;
  Run(500);
  Assert.AreEqual(0, Values);
  C.Undo;
  C.UpdateScene(Id);
  Assert.AreEqual(9, Values);
  C.RemoveSelectedFromScene;
  C.Undo;
  Run(500);
  Assert.AreEqual(9, Integer(Length(C.Engine.Kernel.GetDirect)));
  C.Redo;
  Run(500);
  Assert.AreEqual(0, Values);
  Assert.AreEqual(0, Integer(Length(C.Engine.Kernel.GetDirect)));
end;

procedure TControllerTests.SzeneBearbeitenUndAktualisieren;
var
  S: TScene;
begin
  Add('Generic_RGBScheinwerfer', 1);
  C.SetColor(TRGB.Create(0, 1, 0));
  Run(100);
  S := C.CreateScene('A', 0);
  C.ClearDirect;
  C.Select([]);
  Run(1000);
  C.EditScene(S.Id);
  Run(100);
  Assert.AreEqual(255, Dmx(2));
  Assert.AreEqual(1, Integer(Length(C.SelectedFixtures)));
  C.SetAttribute('b', 1);
  C.UpdateScene(S.Id);
  C.ClearDirect;
  Run(1000);
  C.ToggleScene(S.Id);
  Run(1000);
  Assert.AreEqual(255, Dmx(2));
  Assert.AreEqual(255, Dmx(3));
end;

procedure TControllerTests.GesamtesBuehnenbildSpeichern;
var
  A, B: TScene;
  Ids: TArray<string>;
begin
  Add('Generic_RGBScheinwerfer', 3);
  C.Select([C.Engine.Project.Fixtures[0].Id, C.Engine.Project.Fixtures[1].Id]);
  C.SetColor(TRGB.Create(1, 0, 0));
  Run(100);
  A := C.CreateScene('Rot', 0);
  C.ClearDirect;
  C.ToggleScene(A.Id);
  Run(1000);
  Ids := [C.Engine.Project.Fixtures[1].Id];
  C.Select(Ids);
  C.SetColor(TRGB.Create(0, 0, 1));
  Run(100);
  B := C.CreateScene('Bild', 0, True);
  // Gerät 1 (aus Szene) und 2 (direkt), aber nicht das unbenutzte dritte
  Assert.AreEqual(2 * 4, Integer(Length(B.Values)));
end;

procedure TControllerTests.MatrixzellenBleibenEinzeln;
var
  F: TFixture;
  S: TScene;
begin
  Add('Lightmaxx_Vector_PixelBAR_18x15W_RGBWA', 1);
  F := C.Engine.Project.Fixtures[0];
  C.SetAttribute('r', 1);
  C.Engine.SetAttribute(F.Id, 'g@3', 0.5);
  Run(100);
  S := C.CreateScene('Bar', 0);
  Assert.AreEqual(2, Integer(Length(S.Values)));
  Assert.AreEqual('r', S.Values[0].Attribute);
  Assert.AreEqual('g@3', S.Values[1].Attribute);
end;

procedure TControllerTests.BuehnenbildZeigtFarben;
var
  V: TFixtureVisual;
begin
  Add('Generic_RGBScheinwerfer', 1);
  C.SetColor(TRGB.Create(1, 0.5, 0));
  C.SetAttribute('dimmer', 0.5);
  Run(100);
  V := ComputeVisual(C.Engine.Project.Fixtures[0], C.Engine.Patch, C.Engine.Kernel.GetValues, 0.5);
  Assert.AreEqual(0.25, Double(V.Cells[0].R), 0.001);
  Assert.AreEqual(0.125, Double(V.Cells[0].G), 0.001);
  Assert.AreEqual(0.0, Double(V.Cells[0].B), 0.001);
end;

procedure TControllerTests.SpeichernUndOeffnen;
var
  FileName: string;
begin
  FileName := TPath.Combine(TPath.GetTempPath, NewId + '.pcd6');
  try
    Add('Generic_RGBScheinwerfer', 2);
    C.Save(FileName);
    Assert.IsFalse(C.Modified);
    C.NewProject;
    Assert.AreEqual(0, C.Engine.Project.Fixtures.Count);
    C.Open(FileName);
    Assert.AreEqual(2, C.Engine.Project.Fixtures.Count);
    Assert.AreEqual('', C.UndoText);
    C.Recover(FileName);
    Assert.AreEqual('', C.FileName);
    Assert.IsTrue(C.Modified);
  finally
    TFile.Delete(FileName);
    if TFile.Exists(FileName + '.bak') then
      TFile.Delete(FileName + '.bak');
  end;
end;

procedure TControllerTests.SchrittAufnehmenUndBearbeiten;
var
  S: TSequence;
  Id: string;
begin
  Add('Generic_Dimmer', 1);
  S := TSequence(C.CreateItem(ikSequence));
  Id := S.Id;
  Assert.WillRaise(procedure begin C.RecordStep(Id) end, EPCDError);
  C.SetAttribute('dimmer', 1);
  Assert.AreEqual(0, C.RecordStep(Id));
  C.SetAttribute('dimmer', 0.5);
  Assert.AreEqual(1, C.RecordStep(Id));
  Assert.AreEqual(2, Integer(Length(S.Steps)));
  C.Undo;
  S := TSequence(C.Engine.Project.FindItem(Id));
  Assert.AreEqual(1, Integer(Length(S.Steps)), 'ein Schritt aufgenommen = ein Rückgängig');
  C.ClearDirect;
  Run(500);
  C.LoadStep(Id, 0);
  Run(50);
  Assert.AreEqual(255, Dmx(1));
  C.SetAttribute('dimmer', 0.2);
  C.RecordStep(Id, 0);
  C.ClearDirect;
  Run(500);
  C.ToggleItem(Id);
  Run(1000);
  Assert.AreEqual(51, Dmx(1));
end;

procedure TControllerTests.CueAufnehmenOhneSprung;
var
  L: TCueList;
  ListId: string;
  Base, S: TScene;
  I: Integer;
begin
  Add('Generic_Dimmer', 2);
  C.Select([C.Engine.Project.Fixtures[0].Id]);
  C.SetAttribute('dimmer', 0.6);
  Base := C.CreateScene('Grund', 500);
  C.ClearDirect;
  L := TCueList(C.CreateItem(ikCueList));
  ListId := L.Id;
  Run(500);
  Assert.WillRaise(procedure begin C.RecordCue(ListId) end, EPCDError);
  C.ToggleItem(Base.Id);
  C.Select([C.Engine.Project.Fixtures[1].Id]);
  C.SetAttribute('dimmer', 1);
  Run(1000);
  Assert.AreEqual(153, Dmx(1));
  Assert.AreEqual(255, Dmx(2));
  Assert.AreEqual(0, C.RecordCue(ListId));
  for I := 1 to 30 do
  begin
    Run(25);
    Assert.AreEqual(153, Dmx(1));
    Assert.AreEqual(255, Dmx(2), 'Aufnehmen verändert das Licht nicht');
  end;
  Assert.AreEqual(0, C.DirectCount);
  Assert.AreEqual(2, Integer(Length(L.Cues[0].ItemIds)));
  Assert.AreEqual(0, C.Engine.CueIndex(ListId));
  S := C.Engine.Project.Scenes.Last;
  C.DeleteItem(S.Id);
  Assert.AreEqual(1, Integer(Length(L.Cues[0].ItemIds)));
  C.Undo;
  L := TCueList(C.Engine.Project.FindItem(ListId));
  Assert.AreEqual(2, Integer(Length(L.Cues[0].ItemIds)), 'Rückgängig stellt auch Verweise wieder her');
  C.Engine.StopItem(ListId);
  Run(1500);
  Assert.AreEqual(0, Dmx(1) + Dmx(2));
end;

procedure TControllerTests.PanelTasten;
var
  A, B: TScene;
  K: TPanelButton;
  Action: TPanelAction;
  St: TPanelState;
begin
  Add('Generic_Dimmer', 2);
  C.Select([C.Engine.Project.Fixtures[0].Id]);
  C.SetAttribute('dimmer', 1);
  A := C.CreateScene('A', 0);
  C.ClearDirect;
  C.Select([C.Engine.Project.Fixtures[1].Id]);
  C.SetAttribute('dimmer', 1);
  B := C.CreateScene('B', 0);
  C.ClearDirect;
  Run(500);
  K := Default(TPanelButton);
  K.Color := -1;
  K.ItemId := A.Id;
  K.Action := paFlash;
  C.PanelPress(K);
  Run(50);
  Assert.AreEqual(255, Dmx(1));
  Assert.IsTrue(C.PanelState(K, C.Engine.Kernel.GetPlaybacks).Active);
  C.PanelRelease(K);
  Run(50);
  Assert.AreEqual(0, Dmx(1));
  // Lief die Szene schon, bleibt sie nach dem Loslassen an
  C.ToggleItem(A.Id);
  C.PanelPress(K);
  C.PanelRelease(K);
  Run(50);
  Assert.IsTrue(C.Engine.IsActive(A.Id));
  K.ItemId := B.Id;
  K.Action := paSolo;
  C.PanelPress(K);
  Run(1500);
  Assert.IsFalse(C.Engine.IsActive(A.Id));
  Assert.IsTrue(C.Engine.IsActive(B.Id));
  K.Action := paFader;
  C.PanelFader(K, 0.5);
  Run(50);
  Assert.AreEqual(128, Dmx(2));
  St := C.PanelState(K, C.Engine.Kernel.GetPlaybacks);
  Assert.AreEqual(0.5, St.Value, 1E-6);
  Assert.AreEqual('B', St.Title);
  C.PanelFader(K, 0);
  Assert.IsFalse(C.Engine.IsActive(B.Id));
  K.ItemId := 'weg';
  for Action := Low(TPanelAction) to High(TPanelAction) do
  begin
    K.Action := Action;
    C.PanelPress(K);
    C.PanelRelease(K);
    C.PanelState(K, nil);
  end;
  Assert.IsTrue(C.Engine.Kernel.Blackout);
end;

procedure TControllerTests.FertigerEffektUndFreigabe;
var
  Id, Second, Head: string;
  E: TEffect;
  S: TScene;
begin
  Add('Generic_RGBScheinwerfer', 3);
  Add('Ignition_Parsifal500', 1, 0, 100);
  Head := C.Engine.Project.Fixtures[3].Id;
  C.SelectAll;
  C.SetAttribute('dimmer', 0.5);
  C.Engine.SetAttribute(Head, 'pan', 0.3);
  Run(100);
  Id := C.CreateMood(esFire);
  Run(500);
  E := C.Engine.Project.FindItem(Id) as TEffect;
  Assert.AreEqual('Feuer', E.Name);
  Assert.AreEqual(4, Integer(Length(E.FixtureIds)));
  Assert.IsTrue(C.Engine.IsActive(Id));
  Assert.IsFalse(C.IsDirect(Head, 'dimmer'), 'der Effekt ist sofort zu sehen');
  Assert.IsTrue(C.IsDirect(Head, 'pan'), 'die Position bleibt');
  Assert.AreEqual(0, Integer(Length(C.BlockedFixtures)));
  Assert.IsTrue(C.ManualStates[3] = msManual);

  C.Select([C.Engine.Project.Fixtures[1].Id]);
  C.SetAttribute('dimmer', 1);
  Run(100);
  Assert.AreEqual(1, Integer(Length(C.BlockedFixtures)));
  Assert.AreEqual(C.Engine.Project.Fixtures[1].Id, C.BlockedFixtures[0]);
  C.ReleaseFixtures(C.BlockedFixtures);
  Run(400);
  Assert.AreEqual(0, Integer(Length(C.BlockedFixtures)));
  Assert.IsTrue(C.IsDirect(Head, 'pan'), 'nicht blockierte Geräte bleiben unberührt');

  Second := C.CreateMood(esFire);
  Assert.AreNotEqual('Feuer', C.Engine.Project.FindItem(Second).Name);
  Assert.AreEqual(1, Integer(Length(TEffect(C.Engine.Project.FindItem(Second)).FixtureIds)), 'nur die Auswahl');
  C.Undo;
  Assert.IsNull(C.Engine.Project.FindItem(Second));

  // Die Szene, die gerade bearbeitet wird, gilt nicht als aufgehalten
  C.Engine.StopAll(0);
  C.ClearDirect;
  Run(400);
  S := TScene.Create;
  S.Name := 'Licht';
  S.SetValue(C.Engine.Project.Fixtures[0].Id, 'dimmer', 1);
  Id := S.Id;
  C.AddItem(S);
  C.Engine.StartItem(Id);
  C.EditScene(Id);
  Run(100);
  Assert.IsTrue(C.DirectCount > 0);
  Assert.AreEqual(0, Integer(Length(C.BlockedFixtures)));
end;

procedure TControllerTests.NeueAblaeufePassenZuDenGeraeten;
var
  I: TShowItem;
  Id: string;
begin
  Add('Generic_RGBScheinwerfer', 3);
  C.Select([]);
  I := C.CreateItem(ikEffect);
  Assert.IsTrue(TEffect(I).Target = etColor);
  Add('Ignition_Parsifal500', 2, 0, 100);
  I := C.CreateItem(ikEffect);
  Assert.IsTrue(TEffect(I).Target = etPosition);
  Assert.AreEqual(2, Integer(Length(TEffect(I).FixtureIds)));
  C.ToggleItem(I.Id);
  Assert.IsTrue(C.Engine.IsActive(I.Id));
  Id := C.DuplicateItem(I.Id);
  Assert.AreNotEqual(I.Id, Id);
  Assert.AreEqual(I.Name + ' (Kopie)', C.Engine.Project.FindItem(Id).Name);
  C.DeleteItem(Id);
  Assert.IsNull(C.Engine.Project.FindItem(Id));
  I := C.CreateItem(ikNodes);
  C.ToggleItem(I.Id);
  Run(1000);
  Assert.IsTrue(Dmx(1) + Dmx(2) + Dmx(3) > 60, 'Lichtpunkte leuchten sofort');
end;

procedure TControllerTests.Zufallsbedienung;
var
  I: Integer;
  P: TProject;

  function AnyScene: string;
  begin
    Result := 'x';
    if P.Scenes.Count > 0 then
      Result := P.Scenes[Random(P.Scenes.Count)].Id;
  end;

begin
  RandSeed := 7;
  for I := 1 to 1500 do
  begin
    P := C.Engine.Project;
    try
      case Random(16) of
        0: if P.Fixtures.Count < 60 then
            Add(C.DeviceLibrary.Types[Random(16)].Key, 1 + Random(4), Random(2), Random(500));
        1: if P.Fixtures.Count > 0 then
            C.Select([P.Fixtures[Random(P.Fixtures.Count)].Id, P.Fixtures[Random(P.Fixtures.Count)].Id]);
        2: C.DeleteSelected;
        3: C.Undo;
        4: C.Undo;
        5: C.Redo;
        6: C.SetColor(TRGB.Create(Random, Random, Random));
        7: C.SetAttribute('dimmer', Random);
        8: C.CreateScene('S' + I.ToString, Random(500), Random(2) = 0);
        9: if P.FindScene(AnyScene) <> nil then
            C.ToggleScene(AnyScene);
        10: C.EditScene(AnyScene);
        11: C.UpdateScene(AnyScene);
        12: if Random(3) = 0 then
            C.DeleteScene(AnyScene);
        13: C.ClearDirect;
        14: C.MoveSelected(Random, -Random);
        15: C.CreateGroup('G');
      end;
    except
      on EPCDError do; // verständlich abgelehnt, z. B. Szene ohne Werte
    end;
    Run(50);
  end;
  Assert.Pass;
end;

initialization
  TDUnitX.RegisterTestFixture(TColorTests);
  TDUnitX.RegisterTestFixture(TControllerTests);

end.
