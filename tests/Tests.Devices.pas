unit Tests.Devices;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, PCD.Types, PCD.Items, PCD.FixtureType,
  PCD.Project, PCD.Kernel, App.Controller;

type
  [TestFixture]
  TDeviceTests = class
  private
    C: TController;
    FTime: Double;
    FFolder: string;
    procedure Add(AType: TFixtureType; Count: Integer; Address: Integer = 0);
    procedure Run(Ms: Integer);
    function Dmx(Address: Integer): Integer;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure AlleGeraeteOhneFehlerUndVerlustfrei;
    [Test] procedure FunktionenTreffenIhrenBereich;
    [Test] procedure DimmerMeidetDenStrobebereich;
    [Test] procedure DrehrichtungenAufEigenenBereichen;
    [Test] procedure StrobeWirktAufVerschiedeneGeraete;
    [Test] procedure KombikanalMitSechzehnBit;
    [Test] procedure UmgekehrterDimmerUndFarbkanal;
    [Test] procedure ShakeMitGeschwindigkeit;
    [Test] procedure ZweiFarbraeder;
    [Test] procedure AltesProjektformat;
    [Test] procedure AlteProjekteBekommenDieDimmergrenze;
    [Test] procedure SzenenUeberstehenKanaltausch;
    [Test] procedure EigeneGeraeteSpeichernUndLoeschen;
    [Test] procedure PruefungFindetFehler;
    [Test] procedure PlaetzeBearbeitenBleibtStimmig;
    [Test] procedure RohwerteFuerDenGeraetetest;
  end;

implementation

uses
  System.IOUtils, System.Math, System.JSON, PCD.Json, PCD.Color, Tests.Files;

procedure TDeviceTests.Setup;
begin
  FFolder := TPath.Combine(TPath.GetTempPath, 'pcd6dev_' + NewId);
  C := TController.Create;
  C.LoadLibrary([DevicesFolder, FFolder]);
  FTime := 0;
  Run(0);
end;

procedure TDeviceTests.TearDown;
begin
  C.Free;
  if TDirectory.Exists(FFolder) then
    TDirectory.Delete(FFolder, True);
end;

procedure TDeviceTests.Run(Ms: Integer);
var
  I: Integer;
begin
  C.Engine.Kernel.Tick(FTime);
  for I := 1 to Ms div 25 do
  begin
    FTime := FTime + 25;
    C.Engine.Kernel.Tick(FTime);
  end;
end;

function TDeviceTests.Dmx(Address: Integer): Integer;
begin
  Result := C.Engine.Kernel.GetFrame[0][Address - 1];
end;

procedure TDeviceTests.Add(AType: TFixtureType; Count, Address: Integer);
var
  O: TAddFixtureOptions;
begin
  O.Count := Count;
  O.Name := AType.Name;
  O.Universe := 0;
  O.Address := Address;
  O.CreateGroup := False;
  C.AddFixtures(AType, O);
  C.SelectAll;
end;

/// Gerät mit einem Kanal je angegebener Art
function MakeType(const Kinds: array of TChannelKind): TFixtureType;
var
  Ch: TFixtureChannel;
  K: TChannelKind;
begin
  Result := TFixtureType.Create;
  Result.Name := 'Test';
  Result.Key := 'Test';
  for K in Kinds do
  begin
    Ch := TFixtureChannel.Create;
    Ch.Kind := K;
    Ch.Offset := Result.ChannelCount;
    Inc(Result.ChannelCount);
    Result.Channels.Add(Ch);
  end;
  Result.AssignKeys;
end;

procedure TDeviceTests.AlleGeraeteOhneFehlerUndVerlustfrei;
var
  T, Copy: TFixtureType;
  M: TMessageList;
  A, B: TJSONObject;
  Errors: string;
  P: TPCDMessage;
begin
  Assert.AreEqual(DeviceFileCount, C.DeviceLibrary.Types.Count);
  M := TMessageList.Create;
  try
    for T in C.DeviceLibrary.Types do
    begin
      T.Check(M);
      for P in M do
        if P.Severity = msError then
          Errors := Errors + sLineBreak + T.Key + ': ' + P.Text;
      M.Clear;
      Copy := T.Clone;
      A := T.ToJson;
      B := Copy.ToJson;
      try
        Assert.AreEqual(A.ToString, B.ToString, T.Key);
      finally
        A.Free;
        B.Free;
        Copy.Free;
      end;
    end;
    if Errors <> '' then
      Assert.Fail(Errors);
  finally
    M.Free;
  end;
end;

procedure TDeviceTests.FunktionenTreffenIhrenBereich;
var
  T: TFixtureType;
  Ch: TFixtureChannel;
  F, G: TFixtureFunction;
  I, N: Integer;
  V, P: Double;
begin
  N := 0;
  for T in C.DeviceLibrary.Types do
    for Ch in T.Channels do
      for F in T.ChannelFunctions(Ch) do
      begin
        Inc(N);
        if F.Style <> fsPlain then
          Assert.IsTrue(T.FindFunction(F.Id, G) and (G.Channel = Ch), F.Id);
        for I := 0 to 100 do
        begin
          V := I / 100;
          P := F.ToParam(V, 0);
          Assert.IsTrue((P >= 0) and (P <= 1));
          if F.Style in [fsPlain, fsLevel, fsStrobe] then
            Assert.AreEqual(V, F.FromParam(P), 0.011, T.Key + ' ' + F.Id);
          if F.Style = fsStrobe then
            Assert.AreEqual(I > 0, Ch.RangeAt(P) = Ch.Find(rfStrobe), T.Key + ' Strobe ' + I.ToString);
        end;
      end;
  Assert.IsTrue(N > 20);
end;

procedure TDeviceTests.DimmerMeidetDenStrobebereich;
var
  I, Last: Integer;
  S: TScene;
begin
  Add(C.DeviceLibrary.Find('Lightmaxx_LEDPar64'), 1);
  Last := -1;
  for I := 0 to 200 do
  begin
    C.SetAttribute('dimmer', I / 200);
    Run(25);
    Assert.IsTrue((Dmx(4) >= Last) and (Dmx(4) <= 189), Dmx(4).ToString);
    Last := Dmx(4);
  end;
  Assert.AreEqual(189, Last, 'volle Helligkeit');
  C.SetAttribute('strobe', 1);
  Run(25);
  Assert.AreEqual(250, Dmx(4));
  C.SetAttribute('strobe', 0.01);
  Run(25);
  Assert.IsTrue(InRange(Dmx(4), 190, 192));
  Assert.AreEqual(1.0, C.Engine.GetAttribute(C.Engine.Project.Fixtures[0].Id, 'dimmer'), 1E-6);
  S := C.CreateScene('Blitz', 1000);
  // Dunkel geht vor, sonst blitzte das Gerät auch bei Blackout
  C.SetAttribute('dimmer', 0);
  Run(25);
  Assert.AreEqual(0, Dmx(4));
  C.ClearDirect;
  Run(500);
  Assert.AreEqual(0, Dmx(4));
  C.ToggleItem(S.Id);
  Run(1500);
  Assert.IsTrue(InRange(Dmx(4), 190, 192), 'Strobe aus der Szene');
  C.Engine.Kernel.Blackout := True;
  Run(25);
  Assert.AreEqual(0, Dmx(4));
  C.Engine.Kernel.Blackout := False;
  C.SetAttribute('strobe', 0);
  Run(25);
  Assert.AreEqual(189, Dmx(4), 'Strobe aus, Dimmer bleibt');
end;

procedure TDeviceTests.DrehrichtungenAufEigenenBereichen;
var
  Id: string;

  function Turn(V: Double): Integer;
  begin
    C.SetAttribute('gobo2rot:turn', V);
    Run(25);
    Result := Dmx(C.Engine.Project.Fixtures[0].FixtureType.FindKind(ckGobo2Rot).Offset + 1);
    Assert.AreEqual(V, C.Engine.GetAttribute(Id, 'gobo2rot:turn'), 0.011);
  end;

begin
  Add(C.DeviceLibrary.Find('Ignition_Parsifal500'), 1);
  Id := C.Engine.Project.Fixtures[0].Id;
  Assert.AreEqual(192, Turn(0.5));
  Assert.AreEqual(128, Turn(0), 'links schnell');
  Assert.IsTrue(InRange(Turn(0.47), 185, 189), 'links langsam');
  Assert.IsTrue(InRange(Turn(0.53), 194, 198), 'rechts langsam');
  Assert.AreEqual(255, Turn(1), 'rechts schnell');
end;

procedure TDeviceTests.StrobeWirktAufVerschiedeneGeraete;
begin
  Add(C.DeviceLibrary.Find('Lightmaxx_LEDPar64'), 1);
  Add(C.DeviceLibrary.Find('Ignition_Parsifal500'), 1, 10);
  C.SetAttribute('dimmer', 1);
  C.SetAttribute('strobe', 1);
  Run(25);
  Assert.AreEqual(250, Dmx(4));
  Assert.AreEqual(131, Dmx(10 + 15));
  Assert.IsTrue(C.IsDirect(C.Engine.Project.Fixtures[1].Id, 'strobe'));
  C.SetAttribute('strobe', 0);
  Run(25);
  Assert.AreEqual(189, Dmx(4));
  Assert.AreEqual(0, Dmx(10 + 15), 'Shutter offen');
  C.ReleaseAttribute('strobe');
  Run(500);
  Assert.IsFalse(C.IsDirect(C.Engine.Project.Fixtures[1].Id, 'strobe'));
end;

procedure TDeviceTests.KombikanalMitSechzehnBit;
var
  T: TFixtureType;
  Ch: TFixtureChannel;
  I: Integer;
begin
  // Üblicher Kombikanal: 0-7 zu, 8-134 Dimmer, 135-239 Strobe, 240-255 offen
  T := MakeType([ckDimmer]);
  try
    Inc(T.ChannelCount);
    Ch := T.Channels[0];
    Ch.FineOffset := 1;
    Ch.Ranges := [TFixtureRange.Create(rfClosed, 0, 7), TFixtureRange.Create(rfLevel, 8, 134),
      TFixtureRange.Create(rfStrobe, 135, 239), TFixtureRange.Create(rfOpen, 240, 255)];
    Add(T, 1);
    Run(25);
    Assert.IsTrue(Dmx(1) < 8, 'dunkel = Bereich "Geschlossen"');
    for I := 1 to 100 do
    begin
      C.SetAttribute('dimmer', I / 100);
      Run(25);
      Assert.IsTrue(InRange(Dmx(1), 8, 134));
    end;
    Assert.AreEqual(134 * 256 + 255, Dmx(1) * 256 + Dmx(2), 'voll aufgelöst');
    C.SetAttribute('dimmer:select', T.Channels[0].Ranges[3].Middle);
    Run(25);
    Assert.IsTrue(Dmx(1) >= 240);
    C.SetAttribute('dimmer:select', 0);
    Run(25);
    Assert.AreEqual(134, Dmx(1));
  finally
    T.Free;
  end;
end;

procedure TDeviceTests.UmgekehrterDimmerUndFarbkanal;
var
  T: TFixtureType;
  R: TFixtureRange;
begin
  T := MakeType([ckDimmer, ckRed]);
  try
    R := TFixtureRange.Create(rfLevel, 0, 255);
    R.Reversed := True;
    T.Channels[0].Ranges := [R];
    T.Channels[1].Ranges := [TFixtureRange.Create(rfLevel, 0, 200), TFixtureRange.Create(rfProgram, 201, 255)];
    Add(T, 1);
    Run(25);
    Assert.AreEqual(255, Dmx(1), 'dunkel');
    C.SetAttribute('dimmer', 1);
    C.SetColor(TRGB.Create(1, 0, 0));
    Run(25);
    Assert.AreEqual(0, Dmx(1), 'hell');
    Assert.AreEqual(200, Dmx(2));
  finally
    T.Free;
  end;
end;

procedure TDeviceTests.ShakeMitGeschwindigkeit;
var
  T: TFixtureType;
  R: TFixtureRange;
begin
  T := MakeType([ckDimmer, ckGobo1]);
  try
    R := TFixtureRange.Create(rfShake, 100, 149, 'Stern Shake');
    R.Reversed := True;
    T.Channels[1].Ranges := [TFixtureRange.Create(rfSlot, 0, 49, 'Offen'), TFixtureRange.Create(rfSlot, 50, 99, 'Stern'),
      R, TFixtureRange.Create(rfRotateLeft, 150, 200), TFixtureRange.Create(rfRotateRight, 201, 255)];
    Add(T, 1);
    C.SetAttribute('gobo1:select', ByteToValue(75));
    C.SetAttribute('gobo1:tempo', 1);
    Run(25);
    Assert.AreEqual(75, Dmx(2), 'ohne Shake gibt es keine Geschwindigkeit');
    C.SetAttribute('gobo1:select', ByteToValue(120));
    Run(25);
    C.SetAttribute('gobo1:tempo', 1);
    Run(25);
    Assert.AreEqual(100, Dmx(2), 'umgekehrt: schnell am Anfang');
    C.SetAttribute('gobo1:turn', 1);
    Run(25);
    Assert.AreEqual(255, Dmx(2));
    C.SetAttribute('gobo1:turn', 0.5);
    Run(25);
    Assert.IsTrue(Dmx(2) < 50, 'ohne Stoppbereich zurück auf den ersten Platz');
  finally
    T.Free;
  end;
end;

procedure TDeviceTests.ZweiFarbraeder;
var
  T: TFixtureType;

  function Slot(A, B, Color: Integer): TFixtureRange;
  begin
    Result := TFixtureRange.Create(rfSlot, A, B);
    Result.Color := Color;
  end;

begin
  T := MakeType([ckDimmer, ckColorWheel1, ckColorWheel2]);
  try
    T.Channels[1].Ranges := [Slot(0, 9, $FFFFFF), Slot(10, 19, $FF0000)];
    T.Channels[2].Ranges := [Slot(0, 9, $FFFFFF), Slot(10, 19, $0000FF)];
    Add(T, 1);
    C.SetColor(TRGB.Create(0, 0, 1));
    Run(25);
    Assert.IsTrue(InRange(Dmx(2), 0, 9) and InRange(Dmx(3), 10, 19));
    C.SetColor(TRGB.Create(1, 0, 0));
    Run(25);
    Assert.IsTrue(InRange(Dmx(2), 10, 19) and InRange(Dmx(3), 0, 9));
    with ComputeVisual(C.Engine.Project.Fixtures[0], C.Engine.Patch, C.Engine.Kernel.GetValues, 1).Cells[0] do
      Assert.IsTrue((R > 0.9) and (B < 0.1));
  finally
    T.Free;
  end;
end;

procedure TDeviceTests.AltesProjektformat;
const
  Source = '{"key":"x","name":"X","channelCount":3,"channels":[' +
    '{"key":"color1","kind":"color1","channel":1,"slots":[{"name":"Rot","from":8,"to":15,"color":"#FF0000"}]},' +
    '{"key":"shutter","kind":"shutter","channel":2},{"key":"gobo1rot","kind":"gobo1rot","channel":3}],' +
    '"ranges":{"shutterOpen":255,"shutterClosed":0,"gobo1Rotation":[1,100,128,150,250]}}';
var
  T: TFixtureType;
  V: TJSONValue;
begin
  T := TFixtureType.Create;
  V := ParseJson(TEncoding.UTF8.GetBytes(Source));
  try
    T.FromJson(TJSONObject(V));
    Assert.AreEqual($FF0000, T.Channels[0].Ranges[0].Color);
    Assert.IsTrue(T.Channels[0].Ranges[0].Func = rfSlot);
    Assert.IsTrue(T.Channels[1].Ranges[0].Func = rfClosed);
    Assert.IsTrue(T.Channels[1].Ranges[1].Func = rfOpen);
    Assert.AreEqual(3, Integer(Length(T.Channels[2].Ranges)));
    Assert.IsTrue(T.Channels[2].Ranges[0].Reversed, 'links: weit vom Stopp = schnell');
  finally
    V.Free;
    T.Free;
  end;
end;

procedure TDeviceTests.AlteProjekteBekommenDieDimmergrenze;
var
  T: TFixtureType;
  FileName: string;
begin
  Add(C.DeviceLibrary.Find('Lightmaxx_LEDPar64'), 1);
  T := C.Engine.Project.Fixtures[0].FixtureType;
  T.FindKind(ckDimmer).Ranges := nil; // so sahen Projekte vorher aus
  T.WithoutRanges := True;
  C.UpgradeDevices;
  C.SetAttribute('dimmer', 1);
  Run(25);
  Assert.AreEqual(189, Dmx(4));
  // Selbst geänderte Geräte bleiben, wie sie sind
  T := C.Engine.Project.Fixtures[0].FixtureType;
  T.FindKind(ckDimmer).Ranges := nil;
  C.UpgradeDevices;
  Assert.IsTrue(C.Engine.Project.Fixtures[0].FixtureType.FindKind(ckDimmer).Ranges = nil);
  ForceDirectories(FFolder);
  FileName := TPath.Combine(FFolder, 'x.pcd6');
  C.Save(FileName);
  C.Open(FileName);
  Assert.IsTrue(C.Engine.Project.Fixtures[0].FixtureType.FindKind(ckDimmer).Ranges = nil);
end;

procedure TDeviceTests.SzenenUeberstehenKanaltausch;
var
  Id: string;
  T: TFixtureType;
  Ch: TFixtureChannel;
  S: TScene;
begin
  Add(C.DeviceLibrary.Find('Generic_RGBWScheinwerfer'), 2);
  C.SetAttribute('dimmer', 1);
  C.SetAttribute('r', 1);
  C.SetAttribute('w', 0.2);
  S := C.CreateScene('A', 0);
  Id := S.Id;
  C.ClearDirect;
  Run(500);
  C.ToggleItem(Id);
  Run(100);
  Assert.AreEqual(255, Dmx(1));
  Assert.AreEqual(51, Dmx(4));

  T := C.Engine.Project.Fixtures[0].FixtureType.Clone;
  try
    for Ch in T.Channels do
      Ch.OldKey := Ch.Key;
    T.SwapOffsets(0, 2);  // Rot und Blau vertauscht
    T.FindKind(ckWhite).Kind := ckAmber; // aus Weiß wird Amber
    T.AssignKeys;
    C.ReplaceDevice(T.Key, T);
  finally
    T.Free;
  end;
  Assert.AreEqual(1, C.Engine.Project.FixtureTypes.Count);
  C.Engine.StopAll(0);
  Run(100);
  C.ToggleItem(Id);
  Run(100);
  Assert.AreEqual(0, Dmx(1));
  Assert.AreEqual(255, Dmx(3), 'Rot liegt jetzt auf Kanal 3');
  Assert.AreEqual(51, Dmx(4), 'Wert folgt dem umbenannten Kanal');
  Assert.AreEqual(255, Dmx(7), 'zweites Gerät ebenso');
  C.Undo;
  C.Engine.StopAll(0);
  Run(100);
  C.ToggleItem(Id);
  Run(100);
  Assert.AreEqual(255, Dmx(1), 'rückgängig');
end;

procedure TDeviceTests.EigeneGeraeteSpeichernUndLoeschen;
var
  T: TFixtureType;
  Key: string;
begin
  T := C.DeviceLibrary.Find('Generic_RGBScheinwerfer').Clone;
  try
    T.Name := 'Mein: Gerät/1';
    T.Key := C.NewDeviceKey('Ich', T.Name);
    Key := T.Key;
    C.SaveDevice(T);
    Assert.IsTrue(C.IsOwnDevice(C.DeviceLibrary.Find(Key)));
    Assert.AreNotEqual(Key, C.NewDeviceKey('Ich', T.Name));
    T.Name := 'Geändert';
    C.SaveDevice(T);
    Assert.AreEqual(DeviceFileCount + 1, C.DeviceLibrary.Types.Count);
    C.LoadLibrary([DevicesFolder, FFolder]);
    Assert.AreEqual('Geändert', C.DeviceLibrary.Find(Key).Name);
    // Ein eigenes Gerät mit dem Schlüssel eines mitgelieferten verdeckt dieses
    T.Key := 'Generic_Dimmer';
    C.SaveDevice(T);
    C.LoadLibrary([DevicesFolder, FFolder]);
    Assert.AreEqual(DeviceFileCount + 1, C.DeviceLibrary.Types.Count);
    Assert.AreEqual('Geändert', C.DeviceLibrary.Find('Generic_Dimmer').Name);
  finally
    T.Free;
  end;
  C.DeleteDevice('Generic_Dimmer');
  Assert.AreNotEqual('Geändert', C.DeviceLibrary.Find('Generic_Dimmer').Name);
  C.DeleteDevice(Key);
  Assert.AreEqual(DeviceFileCount, C.DeviceLibrary.Types.Count);
  Assert.WillRaise(procedure begin C.DeleteDevice('Generic_Dimmer') end, EPCDError);
end;

procedure TDeviceTests.PruefungFindetFehler;
var
  T: TFixtureType;
  M: TMessageList;

  procedure Expect(Errors, Warnings: Integer; const Text: string);
  begin
    M.Clear;
    T.Check(M);
    Assert.AreEqual(Errors, M.CountOf(msError), Text + ': ' + M.AsText);
    Assert.AreEqual(Warnings, M.CountOf(msWarning), Text + ': ' + M.AsText);
  end;

begin
  T := MakeType([ckDimmer, ckShutter]);
  M := TMessageList.Create;
  try
    Expect(0, 0, 'ohne Bereiche');
    T.Channels[1].Ranges := [TFixtureRange.Create(rfOpen, 0, 10), TFixtureRange.Create(rfStrobe, 10, 255)];
    Expect(1, 0, 'Überschneidung');
    T.Channels[1].Ranges[1].ValueFrom := 20;
    Expect(0, 1, 'Lücke');
    T.Channels[0].Ranges := [TFixtureRange.Create(rfStrobe, 0, 255)];
    Expect(1, 1, 'Dimmer ohne Regelbereich');
    T.Channels[0].Ranges := nil;
    T.InsertOffset(1);
    Expect(0, 2, 'leerer Platz');
  finally
    M.Free;
    T.Free;
  end;
end;

procedure TDeviceTests.PlaetzeBearbeitenBleibtStimmig;
var
  T: TFixtureType;
  I, K, Occupied: Integer;
  Ch: TFixtureChannel;
  Fine: Boolean;
begin
  RandSeed := 5;
  T := C.DeviceLibrary.Find('Ignition_Parsifal500').Clone;
  try
    for I := 1 to 2000 do
    begin
      case Random(3) of
        0: if T.ChannelCount < 40 then T.InsertOffset(Random(T.ChannelCount + 1));
        1: if T.ChannelCount > 3 then T.DeleteOffset(Random(T.ChannelCount));
        2: T.SwapOffsets(Random(T.ChannelCount), Random(T.ChannelCount));
      end;
      Occupied := 0;
      for K := 0 to T.ChannelCount - 1 do
      begin
        Ch := T.ChannelAt(K, Fine);
        Inc(Occupied, Ord(Ch <> nil));
      end;
      for Ch in T.Channels do
        Dec(Occupied, 1 + Ord(Ch.FineOffset >= 0));
      Assert.AreEqual(0, Occupied, 'jeder Platz höchstens einmal belegt, nichts außerhalb');
      if T.Channels.Count = 0 then
        Break;
      T.AssignKeys;
    end;
  finally
    T.Free;
  end;
end;

procedure TDeviceTests.RohwerteFuerDenGeraetetest;
begin
  Add(C.DeviceLibrary.Find('Generic_Dimmer'), 3);
  C.SetAttribute('dimmer', 1);
  C.Engine.Kernel.SetProbe(0, 1, [7, 8]);
  Run(25);
  Assert.AreEqual(255, Dmx(1));
  Assert.AreEqual(7, Dmx(2));
  Assert.AreEqual(8, Dmx(3));
  C.Engine.Kernel.SetProbe(0, 511, [1, 2, 3]); // ragt hinaus
  Run(25);
  Assert.AreEqual(1, Dmx(512));
  C.Engine.Kernel.SetProbe(9, 0, [1]); // Universum gibt es nicht
  Run(25);
  C.Engine.Kernel.SetProbe(0, 0, nil);
  Run(25);
  Assert.AreEqual(255, Dmx(2));
  Assert.AreEqual(0, Dmx(512));
end;

initialization
  TDUnitX.RegisterTestFixture(TDeviceTests);

end.
