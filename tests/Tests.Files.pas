unit Tests.Files;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, PCD.Types, PCD.FixtureType, PCD.Project;

type
  [TestFixture]
  TFixtureTypeTests = class
  public
    [Test] procedure AlleMitgeliefertenGeraeteLaden;
    [Test] procedure MovingHeadWirdVollstaendigGelesen;
    [Test] procedure MatrixgeraetHatZellen;
    [Test] procedure VirtuellerDimmerNurOhneEchtenDimmer;
    [Test] procedure UngueltigesXmlWirdToleriert;
    [Test] procedure KeineGeraetedateiMeldetFehler;
    [Test] procedure JsonUmwandlungIstVerlustfrei;
  end;

  [TestFixture]
  TProjectTests = class
  private
    FFile: string;
    function Sample: TProject;
    procedure Rewrite(const Entry, NewText: string);
    function ReadEntry(const Entry: string): string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure SpeichernUndLaden;
    [Test] procedure ZweitesSpeichernErgibtGleichenInhalt;
    [Test] procedure UmlauteUndSonderzeichen;
    [Test] procedure DefekterEintragWirdUebersprungen;
    [Test] procedure DefekterAbschnittBleibtErhalten;
    [Test] procedure UnbekannteDateienBleibenErhalten;
    [Test] procedure FremdeDateiWirdAbgelehnt;
    [Test] procedure SicherungWirdAngelegt;
    [Test] procedure FalscheGroesseImDateikopfUeberschreibtNichts;
    [Test] procedure ZufaelligBeschaedigteDateienStuerzenNichtAb;
    [Test] procedure FreieAdresseWirdGefunden;
    [Test] procedure UeberschneidungWirdGemeldet;
    [Test] procedure GeraetEntfernenBereinigtVerweise;
  end;

function DeviceFileCount: Integer;
function DevicesFolder: string;
function LoadType(const Name: string): TFixtureType;

implementation

uses
  System.IOUtils, System.Zip, System.JSON, System.Generics.Collections, PCD.Curves;

function DeviceFileCount: Integer;
begin
  Result := Length(TDirectory.GetFiles(DevicesFolder, '*.pcddevc'));
end;

function DevicesFolder: string;
begin
  // tests laufen aus v6\bin
  Result := TPath.GetFullPath(TPath.Combine(ExtractFilePath(ParamStr(0)), '..\Devices'));
end;

function LoadType(const Name: string): TFixtureType;
begin
  Result := TFixtureType.CreateFromFile(TPath.Combine(DevicesFolder, Name + '.pcddevc'));
end;

{ TFixtureTypeTests }

procedure TFixtureTypeTests.AlleMitgeliefertenGeraeteLaden;
var
  FileName: string;
  T: TFixtureType;
  N: Integer;
begin
  N := 0;
  for FileName in TDirectory.GetFiles(DevicesFolder, '*.pcddevc') do
  begin
    T := TFixtureType.CreateFromFile(FileName);
    try
      Assert.IsTrue(T.Name <> '', FileName);
      Assert.IsTrue(T.Channels.Count > 0, FileName);
      Inc(N);
    finally
      T.Free;
    end;
  end;
  Assert.IsTrue(N >= 250, 'Gerätedateien nicht gefunden: ' + DevicesFolder);
end;

procedure TFixtureTypeTests.MovingHeadWirdVollstaendigGelesen;
var
  T: TFixtureType;
  C: TFixtureChannel;
begin
  T := LoadType('Ignition_Parsifal500');
  try
    Assert.AreEqual('Parsifal 500', T.Name);
    Assert.AreEqual('Christian Nöding', T.Author);
    Assert.AreEqual(18, T.ChannelCount);
    C := T.FindKind(ckPan);
    Assert.AreEqual(0, C.Offset);
    Assert.AreEqual(1, C.FineOffset);
    Assert.AreEqual(128 * 256 / 65535, C.Default, 1E-9);
    Assert.AreEqual(3, T.FindKind(ckTilt).FineOffset);
    // nur am Namen erkennbare Feinkanäle
    Assert.AreEqual(16, T.FindKind(ckDimmer).FineOffset, 'DimmerFine');
    Assert.AreEqual(13, T.FindKind(ckFocus).FineOffset, 'FocusFine');
    Assert.AreEqual(14, T.Channels.Count);
    C := T.FindKind(ckColorWheel1);
    Assert.AreEqual(8, Integer(Length(C.Ranges)));
    Assert.AreEqual('Weiß', C.Ranges[0].Name);
    Assert.AreEqual($FF0000, C.Ranges[1].Color);
    Assert.IsFalse(C.Fade);
    Assert.AreEqual(10, Integer(Length(T.FindKind(ckGobo1).Ranges)));
    C := T.FindKind(ckShutter);
    Assert.AreEqual(17, Integer(C.Ranges[C.Find(rfStrobe)].ValueFrom));
    C := T.FindKind(ckPrismRot);
    Assert.AreEqual(192, Integer(C.Ranges[C.Find(rfStop)].ValueFrom));
  finally
    T.Free;
  end;
end;

procedure TFixtureTypeTests.MatrixgeraetHatZellen;
var
  T: TFixtureType;
begin
  T := LoadType('Lightmaxx_Vector_PixelBAR_18x15W_RGBWA');
  try
    Assert.AreEqual(18, T.CellCount);
    Assert.AreEqual(90, T.Footprint);
  finally
    T.Free;
  end;
end;

procedure TFixtureTypeTests.VirtuellerDimmerNurOhneEchtenDimmer;
var
  T: TFixtureType;
begin
  T := LoadType('Generic_RGBScheinwerfer');
  try
    Assert.IsTrue(T.NeedsVirtualDimmer);
  finally
    T.Free;
  end;
  T := LoadType('Lightmaxx_VectorPAR_ARC_RGBAW');
  try
    Assert.IsFalse(T.NeedsVirtualDimmer);
  finally
    T.Free;
  end;
end;

procedure TFixtureTypeTests.UngueltigesXmlWirdToleriert;
const
  Source = '<?xml version="1.0"?><!-- <device> --><device image="a&amp;b.png"><information>' +
    '<name>Test</information><channels><function channel="0"name="Rot"type="R" fade=yes />' +
    '<function channel="2" name="?" type="unbekannt"/></channels>' +
    '<code> if a<b then x:="</device>" </code><initvalues ch0="300"/></device><rest>';
var
  T: TFixtureType;
begin
  T := TFixtureType.Create;
  try
    T.LoadFromPcddevc(TEncoding.UTF8.GetBytes(Source), 'test');
    Assert.AreEqual('a&b.png', T.Image);
    Assert.AreEqual('par 1.png', ImageName('64 x 64\par 1.png'));
    Assert.AreEqual(3, T.ChannelCount);
    Assert.IsTrue(T.Has(ckRed));
    Assert.AreEqual('generic', T.Channels[1].Key);
    Assert.AreEqual(1.0, T.Channels[0].Default, 1E-9);
  finally
    T.Free;
  end;
end;

procedure TFixtureTypeTests.KeineGeraetedateiMeldetFehler;
var
  T: TFixtureType;
  S: string;
begin
  T := TFixtureType.Create;
  try
    for S in TArray<string>.Create('', 'kein xml', '<html></html>', '<device>', '<device><channels/></device>',
      '<device><channels><function channel="99999" type="r"/></channels></device>') do
      Assert.WillRaise(
        procedure
        begin
          T.LoadFromPcddevc(TEncoding.UTF8.GetBytes(S), 'x');
        end, EPCDError, S);
  finally
    T.Free;
  end;
end;

procedure TFixtureTypeTests.JsonUmwandlungIstVerlustfrei;
var
  FileName: string;
  A, B: TFixtureType;
  JA, JB: TJSONObject;
begin
  for FileName in TDirectory.GetFiles(DevicesFolder, '*.pcddevc') do
  begin
    A := TFixtureType.CreateFromFile(FileName);
    B := TFixtureType.Create;
    JA := A.ToJson;
    JB := nil;
    try
      B.FromJson(JA);
      JB := B.ToJson;
      Assert.AreEqual(JA.ToString, JB.ToString, FileName);
    finally
      JB.Free;
      JA.Free;
      B.Free;
      A.Free;
    end;
  end;
end;

{ TProjectTests }

procedure TProjectTests.Setup;
begin
  FFile := TPath.Combine(TPath.GetTempPath, 'pcdtest_' + NewId + '.pcd6');
end;

procedure TProjectTests.TearDown;
begin
  if TFile.Exists(FFile) then
    TFile.Delete(FFile);
  if TFile.Exists(FFile + '.bak') then
    TFile.Delete(FFile + '.bak');
end;

function TProjectTests.Sample: TProject;
var
  Par, Head: TFixtureType;
  F: TFixture;
  G: TFixtureGroup;
  S: TScene;
  O: TOutputConfig;
  R: TOutputRoute;
  I, U, A: Integer;
begin
  Result := TProject.Create;
  Result.Title := 'Testshow';
  Par := Result.AddFixtureType(LoadType('Generic_RGBWScheinwerfer'));
  Head := Result.AddFixtureType(LoadType('Ignition_Parsifal500'));
  G := TFixtureGroup.Create;
  G.Name := 'PARs';
  Result.Groups.Add(G);
  S := TScene.Create;
  S.Name := 'Rot';
  S.FadeMs := 2500;
  Result.Scenes.Add(S);
  for I := 1 to 8 do
  begin
    Result.FindFreeAddress(Par.Footprint, U, A);
    F := Result.AddFixture(Par, 'PAR ' + I.ToString, U, A);
    F.X := I * 1.5;
    G.FixtureIds := G.FixtureIds + [F.Id];
    S.SetValue(F.Id, 'r', 1 / 3, -1, I * 100);
  end;
  Result.FindFreeAddress(Head.Footprint, U, A);
  F := Result.AddFixture(Head, 'Kopf', U, A);
  F.InvertPan := True;
  F.Curve := dcGamma22;
  S.SetValue(F.Id, 'pan', 0.123456, 500);
  O := TOutputConfig.Create;
  O.Name := 'Node';
  O.Driver := 'artnet';
  O.Settings.Add('host', '10.0.0.5');
  R.Universe := 0;
  R.Port := 17;
  O.Routes := [R];
  Result.Outputs.Add(O);
end;

function TProjectTests.ReadEntry(const Entry: string): string;
var
  Zip: TZipFile;
  B: TBytes;
begin
  Zip := TZipFile.Create;
  try
    Zip.Open(FFile, zmRead);
    Zip.Read(Entry, B);
    Result := TEncoding.UTF8.GetString(B);
  finally
    Zip.Free;
  end;
end;

procedure TProjectTests.Rewrite(const Entry, NewText: string);
var
  Zip: TZipFile;
  Files: TDictionary<string, TBytes>;
  I: Integer;
  B: TBytes;
  P: TPair<string, TBytes>;
begin
  Files := TDictionary<string, TBytes>.Create;
  Zip := TZipFile.Create;
  try
    Zip.Open(FFile, zmRead);
    for I := 0 to Zip.FileCount - 1 do
    begin
      Zip.Read(I, B);
      Files.Add(Zip.FileName[I], B);
    end;
    Zip.Close;
    Files.AddOrSetValue(Entry, TEncoding.UTF8.GetBytes(NewText));
    Zip.Open(FFile, zmWrite);
    for P in Files do
      Zip.Add(P.Value, P.Key);
    Zip.Close;
  finally
    Zip.Free;
    Files.Free;
  end;
end;

procedure TProjectTests.SpeichernUndLaden;
var
  A, B: TProject;
  M: TMessageList;
  F: TFixture;
begin
  A := Sample;
  B := TProject.Create;
  M := TMessageList.Create;
  try
    A.SaveToFile(FFile);
    B.LoadFromFile(FFile, M);
    Assert.AreEqual('', M.AsText);
    Assert.AreEqual('Testshow', B.Title);
    Assert.AreEqual(9, Integer(B.Fixtures.Count));
    Assert.AreEqual(2, Integer(B.FixtureTypes.Count));
    F := B.Fixtures[8];
    Assert.AreEqual('Kopf', F.Name);
    Assert.AreEqual(32, F.Address);
    Assert.IsTrue(F.InvertPan);
    Assert.AreEqual(Ord(dcGamma22), Ord(F.Curve));
    Assert.AreEqual(8, Integer(Length(B.Groups[0].FixtureIds)));
    Assert.AreEqual(9, Integer(Length(B.Scenes[0].Values)));
    Assert.AreEqual(2500, B.Scenes[0].FadeMs);
    Assert.AreEqual(0.123456, B.Scenes[0].Values[8].Value, 1E-9);
    Assert.AreEqual(500, B.Scenes[0].Values[8].FadeMs);
    Assert.AreEqual(300, B.Scenes[0].Values[2].DelayMs);
    Assert.AreEqual('10.0.0.5', B.Outputs[0].Setting('host', ''));
    Assert.AreEqual(17, B.Outputs[0].Routes[0].Port);
  finally
    M.Free;
    B.Free;
    A.Free;
  end;
end;

procedure TProjectTests.ZweitesSpeichernErgibtGleichenInhalt;
const
  Entries: array [0 .. 4] of string = ('fixture-types.json', 'fixtures.json', 'groups.json',
    'scenes.json', 'outputs.json');
var
  A, B: TProject;
  M: TMessageList;
  First: array [0 .. 4] of string;
  I: Integer;
begin
  A := Sample;
  B := TProject.Create;
  M := TMessageList.Create;
  try
    A.SaveToFile(FFile);
    for I := 0 to 4 do
      First[I] := ReadEntry(Entries[I]);
    B.LoadFromFile(FFile, M);
    B.SaveToFile(FFile);
    for I := 0 to 4 do
      Assert.AreEqual(First[I], ReadEntry(Entries[I]), Entries[I]);
  finally
    M.Free;
    B.Free;
    A.Free;
  end;
end;

procedure TProjectTests.UmlauteUndSonderzeichen;
const
  Special = 'Bühne "links" \ <&> ÄÖÜß – 照明 '#9'x';
var
  A, B: TProject;
  M: TMessageList;
begin
  A := Sample;
  B := TProject.Create;
  M := TMessageList.Create;
  try
    A.Fixtures[0].Name := Special;
    A.SaveToFile(FFile);
    B.LoadFromFile(FFile, M);
    Assert.AreEqual(Special, B.Fixtures[0].Name);
  finally
    M.Free;
    B.Free;
    A.Free;
  end;
end;

procedure TProjectTests.DefekterEintragWirdUebersprungen;
var
  A, B: TProject;
  M: TMessageList;
  Text: string;
begin
  A := Sample;
  B := TProject.Create;
  M := TMessageList.Create;
  try
    A.SaveToFile(FFile);
    Text := ReadEntry('fixtures.json');
    // Das erste Gerät bekommt eine unmögliche Adresse
    Text := Text.Replace('"address": 1,', '"address": 9999,');
    Assert.IsTrue(Pos('9999', Text) > 0, 'Testdaten');
    Rewrite('fixtures.json', Text);
    B.LoadFromFile(FFile, M);
    Assert.AreEqual(8, Integer(B.Fixtures.Count));
    Assert.AreEqual(1, M.CountOf(msError));
    Assert.IsTrue(M[0].Text.Contains('PAR 1'), M.AsText);
    Assert.AreEqual(7, Integer(Length(B.Groups[0].FixtureIds)));
    Assert.AreEqual(8, Integer(Length(B.Scenes[0].Values)));
  finally
    M.Free;
    B.Free;
    A.Free;
  end;
end;

procedure TProjectTests.DefekterAbschnittBleibtErhalten;
var
  A, B: TProject;
  M: TMessageList;
begin
  A := Sample;
  B := TProject.Create;
  M := TMessageList.Create;
  try
    A.SaveToFile(FFile);
    Rewrite('scenes.json', '[ { "id": kaputt');
    B.LoadFromFile(FFile, M);
    Assert.AreEqual(9, Integer(B.Fixtures.Count), 'Rest muss geladen sein');
    Assert.AreEqual(0, Integer(B.Scenes.Count));
    Assert.AreEqual(1, M.CountOf(msError));
    B.SaveToFile(FFile);
    Assert.AreEqual('[ { "id": kaputt', ReadEntry('damaged/scenes.json'));
  finally
    M.Free;
    B.Free;
    A.Free;
  end;
end;

procedure TProjectTests.UnbekannteDateienBleibenErhalten;
var
  A, B: TProject;
  M: TMessageList;
begin
  A := Sample;
  B := TProject.Create;
  M := TMessageList.Create;
  try
    A.SaveToFile(FFile);
    Rewrite('media/musik.txt', 'Inhalt');
    B.LoadFromFile(FFile, M);
    B.SaveToFile(FFile);
    Assert.AreEqual('Inhalt', ReadEntry('media/musik.txt'));
  finally
    M.Free;
    B.Free;
    A.Free;
  end;
end;

procedure TProjectTests.FremdeDateiWirdAbgelehnt;
var
  B: TProject;
  M: TMessageList;
begin
  B := TProject.Create;
  M := TMessageList.Create;
  try
    TFile.WriteAllText(FFile, 'das ist kein Projekt');
    Assert.WillRaise(
      procedure
      begin
        B.LoadFromFile(FFile, M);
      end, EPCDError);
  finally
    M.Free;
    B.Free;
  end;
end;

procedure TProjectTests.SicherungWirdAngelegt;
var
  A: TProject;
begin
  A := Sample;
  try
    A.SaveToFile(FFile);
    A.Title := 'Neu';
    A.SaveToFile(FFile);
    Assert.IsTrue(TFile.Exists(FFile + '.bak'));
    Assert.IsFalse(TFile.Exists(FFile + '.tmp'));
    Assert.IsTrue(ReadEntry('manifest.json').Contains('Neu'));
  finally
    A.Free;
  end;
end;

procedure TProjectTests.FalscheGroesseImDateikopfUeberschreibtNichts;
var
  A, B: TProject;
  M: TMessageList;
  Data: TBytes;
  I, Changed: Integer;
  Stream: TBytesStream;
begin
  // Jede Größenangabe in den lokalen Köpfen auf 1 MB setzen (Fehler in System.Zip)
  A := Sample;
  Stream := TBytesStream.Create;
  try
    A.SaveToStream(Stream);
    Data := Copy(Stream.Bytes, 0, Stream.Size);
  finally
    Stream.Free;
    A.Free;
  end;
  Changed := 0;
  for I := 0 to High(Data) - 30 do
    if (Data[I] = $50) and (Data[I + 1] = $4B) and (Data[I + 2] = 3) and (Data[I + 3] = 4) then
    begin
      Data[I + 24] := $10;
      Inc(Changed);
    end;
  Assert.IsTrue(Changed >= 6);
  for I := 1 to 20 do
  begin
    B := TProject.Create;
    M := TMessageList.Create;
    Stream := TBytesStream.Create(Data);
    try
      B.LoadFromStream(Stream, M);
      Assert.IsTrue(B.Fixtures.Count > 0, 'Inhaltsverzeichnis ist maßgeblich');
    finally
      Stream.Free;
      M.Free;
      B.Free;
    end;
  end;
end;

procedure TProjectTests.ZufaelligBeschaedigteDateienStuerzenNichtAb;
var
  A, B: TProject;
  M: TMessageList;
  Good, Bad: TBytes;
  Entry, Text: string;
  I, K, Loaded: Integer;
  Stream: TBytesStream;
begin
  RandSeed := 4711;
  A := Sample;
  try
    A.SaveToFile(FFile);
  finally
    A.Free;
  end;
  Good := TFile.ReadAllBytes(FFile);
  // 1. zufällige Bytes in der ZIP-Datei
  for I := 1 to 300 do
  begin
    Bad := Copy(Good);
    for K := 1 to 1 + Random(5) do
      Bad[Random(Length(Bad))] := Random(256);
    if Random(4) = 0 then
      SetLength(Bad, Random(Length(Bad)));
    B := TProject.Create;
    M := TMessageList.Create;
    Stream := TBytesStream.Create(Bad);
    try
      try
        B.LoadFromStream(Stream, M);
      except
        on EPCDError do; // verständliche Meldung ist in Ordnung
      end;
    finally
      Stream.Free;
      M.Free;
      B.Free;
    end;
  end;
  // 2. veränderte JSON-Inhalte in intakter ZIP-Datei
  Loaded := 0;
  for I := 1 to 100 do
  begin
    TFile.WriteAllBytes(FFile, Good);
    case Random(4) of
      0: Entry := 'fixtures.json';
      1: Entry := 'scenes.json';
      2: Entry := 'fixture-types.json';
    else
      Entry := 'outputs.json';
    end;
    Text := ReadEntry(Entry);
    for K := 1 to 3 do
      Text[1 + Random(Length(Text))] := '0123456789{}[]",:-e'[1 + Random(19)];
    Rewrite(Entry, Text);
    B := TProject.Create;
    M := TMessageList.Create;
    try
      B.LoadFromFile(FFile, M);
      Inc(Loaded);
    finally
      M.Free;
      B.Free;
    end;
  end;
  Assert.AreEqual(100, Loaded);
end;

procedure TProjectTests.FreieAdresseWirdGefunden;
var
  P: TProject;
  T: TFixtureType;
  U, A, I: Integer;
begin
  P := TProject.Create;
  try
    T := P.AddFixtureType(LoadType('Generic_RGBScheinwerfer'));
    P.AddFixture(T, 'a', 0, 0);
    P.AddFixture(T, 'b', 0, 5);
    P.FindFreeAddress(2, U, A);
    Assert.AreEqual(3, A);
    P.FindFreeAddress(3, U, A);
    Assert.AreEqual(8, A);
    for I := 1 to 200 do
    begin
      P.FindFreeAddress(3, U, A);
      P.AddFixture(T, 'n', U, A);
    end;
    Assert.AreEqual(1, U);
    // Kein Gerät darf eine Universumsgrenze überschreiten
    for I := 0 to P.Fixtures.Count - 1 do
      Assert.IsTrue(P.Fixtures[I].LastAddress < 512);
  finally
    P.Free;
  end;
end;

procedure TProjectTests.UeberschneidungWirdGemeldet;
var
  P: TProject;
  T: TFixtureType;
  M: TMessageList;
begin
  P := TProject.Create;
  M := TMessageList.Create;
  try
    T := P.AddFixtureType(LoadType('Generic_RGBScheinwerfer'));
    P.AddFixture(T, 'a', 0, 0);
    P.AddFixture(T, 'b', 0, 3);
    P.AddFixture(T, 'c', 1, 0);
    P.CheckPatch(M);
    Assert.AreEqual(0, Integer(M.Count));
    P.AddFixture(T, 'd', 0, 4);
    P.AddFixture(T, 'e', 0, 511);
    P.CheckPatch(M);
    Assert.AreEqual(2, Integer(M.Count), M.AsText);
  finally
    M.Free;
    P.Free;
  end;
end;

procedure TProjectTests.GeraetEntfernenBereinigtVerweise;
var
  P: TProject;
begin
  P := Sample;
  try
    P.RemoveFixture(P.Fixtures[0].Id);
    Assert.AreEqual(8, Integer(P.Fixtures.Count));
    Assert.AreEqual(7, Integer(Length(P.Groups[0].FixtureIds)));
    Assert.AreEqual(8, Integer(Length(P.Scenes[0].Values)));
  finally
    P.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TFixtureTypeTests);
  TDUnitX.RegisterTestFixture(TProjectTests);

end.
