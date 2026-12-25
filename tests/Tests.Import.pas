unit Tests.Import;

interface

uses
  DUnitX.TestFramework, System.SysUtils, PCD.Types, PCD.Legacy, PCD.Import, PCD.Project, PCD.Items;

type
  [TestFixture]
  TImportTests = class
  private
    FOld: TLegacyProject;
    FNew: TProject;
    FMessages: TMessageList;
    procedure AddDevice(const Id: string; Address: Integer; const KindList: string);
    procedure Run;
    function Item(const Name: string): TShowItem;
    function Value(S: TScene; const Attribute: string; Fixture: Integer = 0): Double;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure ArchivLesen;
    [Test] procedure BeschaedigteDateienWerdenAbgelehnt;
    [Test] procedure AlteVersionBekommtHinweis;
    [Test] procedure SzenenUndPanel;
    [Test] procedure MatrixWirdEinGeraet;
    [Test] procedure GruppenwerteGeltenFuerMitglieder;
    [Test] procedure SequenzBehaeltAlteWerte;
    [Test] procedure SequenzImTakt;
    [Test] procedure KombinationenWerdenZusammengefasst;
    [Test] procedure BewegungWirdEffekt;
    [Test] procedure AudioshowWirdZeitleiste;
    [Test] procedure KalibrierungUndAudioszene;
    [Test] procedure MidiUndRegler;
    [Test] procedure ErgebnisLaesstSichSpeichern;
  end;

implementation

uses
  System.Classes, System.IOUtils, System.Math, System.JSON, PCD.FixtureType, PCD.Patch, PCD.Flow,
  PCD.Kernel, LegacyWriter;

const
  IdA = '{AAAAAAAA-0000-0000-0000-000000000001}';
  IdB = '{AAAAAAAA-0000-0000-0000-000000000002}';
  IdC = '{AAAAAAAA-0000-0000-0000-000000000003}';
  IdD = '{AAAAAAAA-0000-0000-0000-000000000004}';
  IdS = '{BBBBBBBB-0000-0000-0000-000000000001}';
  IdT = '{BBBBBBBB-0000-0000-0000-000000000002}';
  IdU = '{BBBBBBBB-0000-0000-0000-000000000003}';
  IdV = '{BBBBBBBB-0000-0000-0000-000000000004}';

function Look(const Id: string; const Values: array of Integer): TLegacyLook;
var
  I: Integer;
  V: TLegacyValue;
begin
  SetLength(Result.Devices, 1);
  Result.Devices[0].Id := Id;
  for I := 0 to High(Values) do
    if Values[I] >= 0 then
    begin
      V := Default(TLegacyValue);
      V.Channel := I;
      V.Value := Values[I];
      V.FadeMs := -1;
      Result.Devices[0].Values := Result.Devices[0].Values + [V];
    end;
end;

function Scene(const Id, Name: string; FadeMs: Integer; const ALook: TLegacyLook): TLegacyDeviceScene;
begin
  Result := Default(TLegacyDeviceScene);
  Result.Item.Id := Id;
  Result.Item.Name := Name;
  Result.FadeMs := FadeMs;
  Result.Look := ALook;
end;

procedure TImportTests.Setup;
begin
  FOld := TLegacyProject.Create;
  FNew := TProject.Create;
  FMessages := TMessageList.Create;
end;

procedure TImportTests.TearDown;
begin
  FMessages.Free;
  FNew.Free;
  FOld.Free;
end;

procedure TImportTests.AddDevice(const Id: string; Address: Integer; const KindList: string);
var
  D: TLegacyDevice;
  I: Integer;
  Kinds: TArray<string>;
begin
  Kinds := KindList.Split([' ']);
  D := Default(TLegacyDevice);
  D.Item.Id := Id;
  D.Item.Name := 'Lampe ' + Address.ToString;
  D.DeviceFile := 'Testlampe';
  D.Address := Address;
  SetLength(D.Channels, Length(Kinds));
  for I := 0 to High(Kinds) do
  begin
    D.Channels[I].Kind := Kinds[I];
    D.Channels[I].Name := Kinds[I];
    D.Channels[I].MaxValue := 255;
    D.Channels[I].Fade := True;
  end;
  FOld.Devices := FOld.Devices + [D];
end;

procedure TImportTests.Run;
var
  O: TImportOptions;
begin
  O := Default(TImportOptions);
  ImportLegacy(FOld, FNew, O, FMessages);
end;

function TImportTests.Item(const Name: string): TShowItem;
begin
  for Result in FNew.AllItems do
    if Result.Name = Name then
      Exit;
  Assert.Fail('Es fehlt: ' + Name);
  Result := nil;
end;

function TImportTests.Value(S: TScene; const Attribute: string; Fixture: Integer): Double;
var
  V: TSceneValue;
begin
  Result := -1;
  for V in S.Values do
    if (V.FixtureId = FNew.Fixtures[Fixture].Id) and (V.Attribute = Attribute) then
      Result := V.Value;
end;

procedure TImportTests.ArchivLesen;
var
  Name: string;
begin
  Name := System.IOUtils.TPath.GetTempFileName;
  try
    WriteLegacyFile(Name, LegacyCore);
    FOld.LoadFromFile(Name);
  finally
    TFile.Delete(Name);
  end;
  Assert.AreEqual(491, FOld.Version);
  Assert.AreEqual('Theater Übung', FOld.Title);
  Assert.AreEqual(1, Integer(Length(FOld.Devices)));
  Assert.AreEqual(10, FOld.Devices[0].Address);
  Assert.AreEqual(120, FOld.Devices[0].X[0]);
  Assert.AreEqual('b', FOld.Devices[0].Channels[2].Kind);
  Assert.AreEqual(1, Integer(Length(FOld.DeviceScenes)));
  Assert.AreEqual(500, FOld.DeviceScenes[0].Look.Devices[0].Values[2].FadeMs);
  Assert.AreEqual(2, Integer(Length(FOld.Buttons)));
end;

procedure TImportTests.BeschaedigteDateienWerdenAbgelehnt;
var
  Core, Broken: TBytes;
  I, Refused: Integer;
  P: TLegacyProject;
begin
  Core := LegacyCore;
  Assert.WillRaise(
    procedure
    begin
      FOld.LoadFromBytes(Copy(Core, 0, Length(Core) - 1));
    end, EPCDError);
  Assert.WillRaise(
    procedure
    begin
      FOld.LoadFromBytes(Core + TBytes.Create(0));
    end, EPCDError);
  // Zufällige Fehler dürfen höchstens zu einer verständlichen Meldung führen
  RandSeed := 7;
  Refused := 0;
  for I := 1 to 60 do
  begin
    Broken := Copy(Core);
    Broken[256 + Random(Length(Core) - 256)] := 200;
    Broken[Length(Core) - 1 - Random(300)] := 130; // hier stehen fast nur Anzahlen
    P := TLegacyProject.Create;
    try
      try
        P.LoadFromBytes(Broken);
      except
        on E: EPCDError do
          Inc(Refused);
      end;
    finally
      P.Free;
    end;
  end;
  Assert.IsTrue(Refused > 0);
end;

procedure TImportTests.AlteVersionBekommtHinweis;
var
  Core: TBytes;
begin
  Core := LegacyCore;
  Core[1] := Ord('4');
  Core[2] := Ord('5');
  Core[3] := Ord('0');
  try
    FOld.LoadFromBytes(Core);
    Assert.Fail('nicht abgelehnt');
  except
    on E: EPCDError do
      Assert.IsTrue(E.Message.Contains('4.9'), E.Message);
  end;
end;

procedure TImportTests.SzenenUndPanel;
var
  S: TScene;
  F: TFixture;
begin
  FOld.LoadFromBytes(LegacyCore);
  Run;
  Assert.AreEqual(2, FNew.Fixtures.Count, 'Lampe und ein Dimmer für den Kanal ohne Gerät');
  F := FNew.Fixtures[0];
  Assert.AreEqual('Bühne links', F.Name);
  Assert.AreEqual(9, F.Address);
  Assert.AreEqual('Prüfwerk', F.FixtureType.Vendor);
  Assert.AreEqual(99, FNew.Fixtures[1].Address);

  S := Item('Alles rot') as TScene;
  Assert.AreEqual(1500, S.FadeMs);
  Assert.AreEqual('Farben', S.Category);
  Assert.AreEqual(1.0, Value(S, 'r'), 0.001);
  Assert.AreEqual(0.0, Value(S, 'g'), 0.001);
  Assert.AreEqual(500, S.Values[2].FadeMs);

  S := Item('Saallicht') as TScene;
  Assert.AreEqual(1.0, Value(S, 'r'), 0.001);
  Assert.AreEqual(0.2, Value(S, 'dimmer', 1), 0.001);

  Assert.AreEqual(1, FNew.Panels.Count);
  Assert.AreEqual(1, Integer(Length(FNew.Panels[0].Buttons)), 'ohne die Skripttaste');
  Assert.AreEqual(Item('Alles rot').Id, FNew.Panels[0].Buttons[0].ItemId);
  Assert.AreEqual($FF0000, FNew.Panels[0].Buttons[0].Color);
  Assert.IsTrue(FMessages.AsText.Contains('Tasten mit Skripten: 1'), FMessages.AsText);
end;

procedure TImportTests.MatrixWirdEinGeraet;
var
  I: Integer;
  S: TScene;
const
  CellIds: array [0 .. 3] of string = (IdA, IdB, IdC, IdD);
begin
  for I := 0 to 3 do
  begin
    AddDevice(CellIds[I], 21 + I * 3, 'r g b');
    FOld.Devices[I].MatrixLevel := IfThen(I = 0, 1, 2);
    FOld.Devices[I].MatrixMain := IdA;
    FOld.Devices[I].MatrixX := 4;
    FOld.Devices[I].MatrixY := 1;
    FOld.Devices[I].MatrixOrder := 1;
  end;
  AddDevice(IdS, 1, 'dimmer');
  FOld.DeviceScenes := [Scene(IdT, 'Zelle 3', 0, Look(IdC, [255, 0, 51])), Scene(IdU, 'Alle', 0, Look(IdA, [255, -1, -1]))];
  for I := 1 to 3 do
    FOld.DeviceScenes[1].Look.Devices := FOld.DeviceScenes[1].Look.Devices + Look(CellIds[I], [255, -1, -1]).Devices;
  Run;
  Assert.AreEqual(2, FNew.Fixtures.Count);
  Assert.AreEqual(4, FNew.Fixtures[0].FixtureType.CellCount);
  S := Item('Zelle 3') as TScene;
  Assert.AreEqual(1.0, Value(S, 'r@3'), 0.001);
  Assert.AreEqual(0.2, Value(S, 'b@3'), 0.001);
  S := Item('Alle') as TScene;
  Assert.AreEqual(1, Integer(Length(S.Values)), 'gleiche Zellen zusammengefasst');
  Assert.AreEqual(1.0, Value(S, 'r'), 0.001);
end;

procedure TImportTests.GruppenwerteGeltenFuerMitglieder;
var
  G: TLegacyGroup;
  S: TScene;
begin
  AddDevice(IdA, 1, 'dimmer r');
  AddDevice(IdB, 11, 'r g b dimmer');
  G.Item.Id := IdC;
  G.Item.Name := 'Front';
  G.DeviceIds := [IdA, IdB];
  FOld.Groups := [G];
  FOld.DeviceScenes := [Scene(IdS, 'Front an', 0, Look(IdC, []))];
  SetLength(FOld.DeviceScenes[0].Look.Devices[0].Values, 1);
  FOld.DeviceScenes[0].Look.Devices[0].Values[0].Channel := 19; // Dimmer
  FOld.DeviceScenes[0].Look.Devices[0].Values[0].Value := 255;
  Run;
  S := Item('Front an') as TScene;
  Assert.AreEqual(2, Integer(Length(S.Values)));
  Assert.AreEqual(1.0, Value(S, 'dimmer', 0), 0.001);
  Assert.AreEqual(1.0, Value(S, 'dimmer', 1), 0.001);
  Assert.AreEqual(2, Integer(Length(FNew.Groups[0].FixtureIds)));
end;

function Step(FadeMs, WaitMs: Integer; const ALook: TLegacyLook): TLegacyStep;
begin
  Result := Default(TLegacyStep);
  Result.FadeMs := FadeMs;
  Result.WaitMs := WaitMs;
  Result.Timed := True;
  Result.Look := ALook;
end;

procedure TImportTests.SequenzBehaeltAlteWerte;
var
  Q: TLegacySequence;
  S: TSequence;

  function StepValue(Index: Integer; const Attribute: string): Double;
  var
    V: TSceneValue;
  begin
    Result := -1;
    for V in S.Steps[Index].Values do
      if V.Attribute = Attribute then
        Result := V.Value;
  end;

begin
  AddDevice(IdA, 1, 'dimmer r g');
  Q := Default(TLegacySequence);
  Q.Item.Id := IdS;
  Q.Item.Name := 'Wechsel';
  Q.Speed := 128;
  Q.Level := 255;
  Q.Endless := True;
  Q.Steps := [Step(500, 2000, Look(IdA, [255, -1, -1])), Step(3000, 1000, Look(IdA, [-1, 255, -1])),
    Step(0, 1000, Look(IdA, [0, -1, -1]))];
  FOld.Sequences := [Q];
  Run;
  S := Item('Wechsel') as TSequence;
  Assert.AreEqual(0, S.Loops, 'endlos');
  Assert.AreEqual(500, S.Steps[0].FadeMs);
  Assert.AreEqual(1500, S.Steps[0].HoldMs, 'die alte Zeit enthielt die Einblendung');
  Assert.AreEqual(1000, S.Steps[1].FadeMs, 'nie länger als der Schritt');
  Assert.AreEqual(1.0, StepValue(1, 'dimmer'), 0.001, 'bleibt aus Schritt 1 stehen');
  Assert.AreEqual(1.0, StepValue(2, 'r'), 0.001);
  Assert.AreEqual(1.0, StepValue(0, 'r'), 0.001, 'aus dem vorigen Durchlauf');
end;

procedure TImportTests.SequenzImTakt;
var
  Q: TLegacySequence;
  S: TSequence;
begin
  AddDevice(IdA, 1, 'dimmer');
  Q := Default(TLegacySequence);
  Q.Item.Id := IdS;
  Q.Item.Name := 'Takt';
  Q.Speed := 128;
  Q.Level := 128;
  Q.Loops := 3;
  Q.Mode := 2;
  Q.Steps := [Step(0, 0, Look(IdA, [255])), Step(0, 0, Look(IdA, [0]))];
  Q.Steps[0].Timed := False;
  Q.Steps[0].Beats := 2;
  Q.Steps[1].Timed := False;
  Q.Steps[1].Beats := 1;
  FOld.Sequences := [Q];
  Run;
  S := Item('Takt') as TSequence;
  Assert.IsTrue(S.OnBeat);
  Assert.AreEqual(2.0, S.Steps[0].Beats, 0.001);
  Assert.AreEqual(3, S.Loops);
  Assert.IsTrue(S.Mode = TSequenceMode(2));
  Assert.AreEqual(0.5, S.Steps[0].Values[0].Value, 0.01, 'Gesamthelligkeit der Sequenz');
end;

procedure TImportTests.KombinationenWerdenZusammengefasst;
var
  C, Mixed, Loop: TLegacyCombination;
  Q: TLegacySequence;
  S: TScene;
  L: TCueList;
begin
  AddDevice(IdA, 1, 'dimmer r');
  FOld.DeviceScenes := [Scene(IdS, 'Hell', 1000, Look(IdA, [255, -1])),
    Scene(IdT, 'Rot', 3000, Look(IdA, [-1, 255]))];
  Q := Default(TLegacySequence);
  Q.Item.Id := IdU;
  Q.Item.Name := 'Lauf';
  Q.Speed := 128;
  Q.Level := 255;
  Q.Steps := [Step(0, 500, Look(IdA, [255, -1]))];
  FOld.Sequences := [Q];
  C := Default(TLegacyCombination);
  C.Item.Id := IdV;
  C.Item.Name := 'Hell und rot';
  C.Ids := [IdS, IdT];
  C.Stops := [False, False];
  Mixed := C;
  Mixed.Item.Id := IdC;
  Mixed.Item.Name := 'Mit Lauf';
  Mixed.Ids := [IdV, IdU];
  Loop := C;
  Loop.Item.Id := IdD;
  Loop.Item.Name := 'Ruft sich selbst';
  Loop.Ids := [IdD, IdS];
  FOld.Combinations := [C, Mixed, Loop];
  Run;
  S := Item('Hell und rot') as TScene;
  Assert.AreEqual(2, Integer(Length(S.Values)));
  Assert.AreEqual(3000, S.FadeMs);
  Assert.AreEqual(1000, S.Values[0].FadeMs, 'jeder Teil behält seine Zeit');
  L := Item('Mit Lauf') as TCueList;
  Assert.AreEqual(3, Integer(Length(L.Cues[0].ItemIds)));
  Assert.AreEqual(1, Integer(Length((Item('Ruft sich selbst') as TScene).Values)));
end;

procedure TImportTests.BewegungWirdEffekt;
var
  M: TLegacyMoveScene;
  F: TLegacyFigure;
  E: TEffect;
  C: TLegacyMoveChannel;
begin
  AddDevice(IdA, 1, 'pan tilt dimmer');
  F.Id := IdS;
  F.X := [0, 400, 400, 0];
  F.Y := [0, 0, 400, 400];
  FOld.Figures := [F];
  M := Default(TLegacyMoveScene);
  M.Item.Id := IdT;
  M.Item.Name := 'Viereck';
  M.FigureId := IdS;
  M.LengthMs := 8000;
  SetLength(M.Devices, 1);
  M.Devices[0].Id := IdA;
  C := Default(TLegacyMoveChannel);
  C.Active := True;
  C.UseX := True;
  C.CenterX := 900;
  C.CenterY := 800;
  C.ScaleX := 5000;
  C.ScaleY := 2500;
  M.Devices[0].Channels := [C];
  C.UseX := False;
  C.UseY := True;
  M.Devices[0].Channels := M.Devices[0].Channels + [C];
  FOld.MoveScenes := [M];
  Run;
  E := Item('Viereck') as TEffect;
  Assert.IsTrue(E.Target = etPosition);
  Assert.AreEqual(4, Integer(Length(E.Points)));
  Assert.AreEqual(-1.0, E.Points[0].X, 0.001);
  Assert.AreEqual(1.0, E.Points[1].X, 0.001);
  Assert.AreEqual(0.5, E.SizePan, 0.001);
  Assert.AreEqual(0.25, E.SizeTilt, 0.001);
  Assert.AreEqual(0.75, E.CenterPan, 0.001);
  Assert.AreEqual(8000, E.CycleMs);
end;

procedure TImportTests.AudioshowWirdZeitleiste;
var
  A: TLegacyAudioShow;
  T: TTimeline;
  I: Integer;

  function Event(Position: Double; const Id: string; FadeMs: Integer; Stop: Boolean = False): TLegacyAudioEvent;
  begin
    Result := Default(TLegacyAudioEvent);
    Result.Position := Position;
    Result.UseScene := True;
    Result.SceneId := Id;
    Result.FadeMs := FadeMs;
    Result.Stop := Stop;
  end;

begin
  AddDevice(IdA, 1, 'dimmer r');
  FOld.DeviceScenes := [Scene(IdS, 'Hell', 1000, Look(IdA, [255, -1])),
    Scene(IdT, 'Dunkel', 0, Look(IdA, [0, -1])), Scene(IdU, 'Rot', 0, Look(IdA, [-1, 255]))];
  A := Default(TLegacyAudioShow);
  A.FileName := 'Lied.mp3';
  A.Folder := 'X:\gibt es nicht\';
  SetLength(A.Layers, 8);
  A.Layers[0].Events := [Event(1, IdS, 500), Event(5, IdT, 1000)];
  A.Layers[3].Events := [Event(2, IdU, 0), Event(4, IdU, 0, True)];
  FOld.AudioShows := [A];
  Run;
  T := Item('Lied') as TTimeline;
  I := High(T.Tracks);
  Assert.IsTrue(T.Tracks[I].Audio, 'Musik ganz unten');
  Assert.AreEqual('X:\gibt es nicht\Lied.mp3', T.Tracks[I].Clips[0].FileName);
  Assert.AreEqual(3, I + 1, 'zwei Lichtspuren genügen');
  // Unten liegt Hell bis zum Ende der Überblendung, darüber erst Rot, dann Dunkel
  Assert.AreEqual(1000, T.Tracks[1].Clips[0].StartMs);
  Assert.AreEqual(6000, T.Tracks[1].Clips[0].EndMs);
  Assert.AreEqual(500, T.Tracks[1].Clips[0].FadeInMs);
  Assert.AreEqual(2000, T.Tracks[0].Clips[0].StartMs);
  Assert.AreEqual(4000, T.Tracks[0].Clips[0].EndMs, 'gestoppt');
  Assert.AreEqual(5000, T.Tracks[0].Clips[1].StartMs);
  Assert.IsTrue(FMessages.AsText.Contains('Lied.mp3'), 'fehlende Musik wird gemeldet');
end;

procedure TImportTests.KalibrierungUndAudioszene;
const
  X: array [0 .. 3] of Integer = (64, 196, 196, 64);
  Y: array [0 .. 3] of Integer = (64, 64, 196, 196);
var
  I, K: Integer;
  A: TLegacyAudioScene;
  S: TAudioScene;
begin
  AddDevice('{A0000000-0000-0000-0000-000000000001}', 1, 'pan tilt dimmer');
  SetLength(FOld.Devices[0].Calibrations, 17);
  for I := 0 to 16 do
    for K := 0 to 3 do
    begin
      FOld.Devices[0].Calibrations[I].X[K] := X[K];
      FOld.Devices[0].Calibrations[I].Y[K] := Y[K];
    end;
  FOld.Devices[0].Calibrations[2].Name := 'Parkett';
  FOld.Devices[0].Calibrations[2].X[1] := 255;
  FOld.Devices[0].Calibrations[5].Y[3] := 0;
  for K := 0 to 3 do // Platz 9: ganzer Bereich, wirkungslos
  begin
    FOld.Devices[0].Calibrations[9].X[K] := 255 * Ord(K in [1, 2]);
    FOld.Devices[0].Calibrations[9].Y[K] := 255 * Ord(K >= 2);
  end;
  FOld.Devices[0].Calibration := 5;
  A := Default(TLegacyAudioScene);
  A.Item.Id := '{A0000000-0000-0000-0000-000000000002}';
  A.Item.Name := 'Gong';
  A.FileName := 'C:\fehlt\gong.wav';
  A.Volume := 50;
  A.FadeInMs := 200;
  A.FadeOutMs := 3000;
  FOld.AudioScenes := [A];
  Run;
  Assert.AreEqual(2, Integer(Length(FNew.Fixtures[0].Calibrations)), 'nur eingestellte Plätze');
  Assert.AreEqual('Parkett', FNew.Fixtures[0].Calibrations[0].Name);
  Assert.AreEqual(1.0, FNew.Fixtures[0].Calibrations[0].Pan[1], 1E-6);
  Assert.AreEqual(1, FNew.Fixtures[0].Calibration);
  Assert.AreEqual(0.0, FNew.Fixtures[0].Calibrations[1].Tilt[3], 1E-6);
  S := Item('Gong') as TAudioScene;
  Assert.AreEqual(0.5, S.Volume, 1E-6);
  Assert.AreEqual(200, S.FadeMs);
  Assert.AreEqual(3000, S.ReleaseMs);
end;

procedure TImportTests.MidiUndRegler;
var
  B: TLegacyFaderBank;
  M: TLegacyMidi;
begin
  AddDevice(IdA, 1, 'dimmer');
  FOld.DeviceScenes := [Scene(IdS, 'Hell', 1000, Look(IdA, [255]))];
  SetLength(B.Faders, 16);
  B.Name := 'Bank';
  B.Faders[2].Name := 'Front';
  B.Faders[2].UseScene := True;
  B.Faders[2].SceneId := IdS;
  FOld.FaderBanks := [B];
  M := Default(TLegacyMidi);
  M.Status := $B1;
  M.Data1 := 7;
  M.Command.Kind := '{0A46742C-922F-4B5C-B768-1DE1DBA86847}';
  M.Command.Numbers := [3];
  FOld.Midi := [M];
  M.Status := $90;
  M.Data1 := 60;
  M.Command.Kind := '{F271AA05-A6AF-4F7F-8B82-824813487DD4}';
  M.Command.Ids := [IdS];
  FOld.Midi := FOld.Midi + [M];
  M.Command.Kind := '{12345678-0000-0000-0000-000000000000}';
  FOld.Midi := FOld.Midi + [M];
  Run;
  Assert.AreEqual(1, FNew.Panels.Count);
  Assert.IsTrue(FNew.Panels[0].Buttons[0].Action = paFader);
  Assert.AreEqual(2, FNew.Panels[0].Buttons[0].Column);
  Assert.AreEqual(2, Integer(Length(FNew.Bindings)));
  Assert.AreEqual('midi:cc:2:7', FNew.Bindings[0].Source);
  Assert.IsTrue(FNew.Bindings[0].Action = paFader);
  Assert.AreEqual('midi:note:1:60', FNew.Bindings[1].Source);
  Assert.IsTrue(FNew.Bindings[1].Action = paToggle);
end;

procedure TImportTests.ErgebnisLaesstSichSpeichern;
var
  M: TMemoryStream;
  P: TProject;
  L: TMessageList;
  Patch: TPatch;
begin
  SequenzBehaeltAlteWerte;
  Patch := TPatch.Create(FNew);
  M := TMemoryStream.Create;
  P := TProject.Create;
  L := TMessageList.Create;
  try
    CreateSequencePlayer(FNew, Patch, Item('Wechsel') as TSequence).Free;
    FNew.SaveToStream(M);
    M.Position := 0;
    P.LoadFromStream(M, L);
    Assert.AreEqual(0, L.Count, L.AsText);
    Assert.AreEqual(1, P.Flows.Count);
  finally
    L.Free;
    P.Free;
    M.Free;
    Patch.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TImportTests);

end.
