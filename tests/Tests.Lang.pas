unit Tests.Lang;

{ Prüft die Texttabelle: jeder Text im Quelltext muss in jeder Sprache vorhanden sein
  und dieselben Platzhalter in derselben Reihenfolge haben }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TLangTests = class
  private
    function Root: string;
    function Table: string;
  public
    [TearDown]
    procedure TearDown;
    [Test]
    procedure JederTextIstUebersetzt;
    [Test]
    procedure NamenslistenSindUebersetzt;
    [Test]
    procedure PlatzhalterStimmen;
    [Test]
    procedure UebersetzenUndRand;
    [Test]
    procedure ProjektInAndererSprache;
  end;

implementation

uses
  System.SysUtils, System.IOUtils, System.Generics.Collections, System.RegularExpressions, PCD.Lang, PCD.Types,
  PCD.Items, PCD.Project, PCD.FixtureType, PCD.Curves, PCD.Flow;

function TLangTests.Root: string;
begin
  Result := ExtractFilePath(ParamStr(0)) + '..\src\';
end;

function TLangTests.Table: string;
begin
  Result := TFile.ReadAllText(Root + 'lang\Texte.txt', TEncoding.UTF8);
end;

procedure TLangTests.TearDown;
begin
  SetLanguage('de', '');
end;

/// Texte aus der ersten Spalte
function KnownTexts(const Table: string): TDictionary<string, Integer>;
var
  Line: string;
begin
  Result := TDictionary<string, Integer>.Create;
  for Line in Table.Replace(#13, '').Split([#10]) do
    if (Line <> '') and not Line.StartsWith('#') then
      Result.AddOrSetValue(Line.Split([' | '])[0].Trim, Length(Line.Split([' | '])));
end;

procedure TLangTests.JederTextIstUebersetzt;
var
  Known: TDictionary<string, Integer>;
  FileName, Source, Missing, Text: string;
  M, P: TMatch;
  Count: Integer;

  procedure Need(const Text: string);
  begin
    Inc(Count);
    if (Text.Trim <> '') and not Known.ContainsKey(Text.Trim) then
      Missing := Missing + sLineBreak + ExtractFileName(FileName) + ': ' + Text;
  end;

begin
  Known := KnownTexts(Table);
  try
    Missing := '';
    Count := 0;
    for FileName in TDirectory.GetFiles(Root + 'app', '*.pas') + TDirectory.GetFiles(Root + 'core', '*.pas') do
    begin
      Source := TFile.ReadAllText(FileName, TEncoding.UTF8);
      for M in TRegEx.Matches(Source, 'Tr\((''(?:[^''\n]|'''')*''(?:\s*\+\s*''(?:[^''\n]|'''')*'')*)\)') do
      begin
        Text := '';
        for P in TRegEx.Matches(M.Groups[1].Value, '''((?:[^''\n]|'''')*)''') do
          Text := Text + P.Groups[1].Value.Replace('''''', '''');
        Need(Text);
      end;
    end;
    Assert.IsTrue(Count > 900, 'Texte im Quelltext: ' + Count.ToString);
    FileName := Root + 'web\index.html';
    Source := TFile.ReadAllText(FileName, TEncoding.UTF8);
    for M in TRegEx.Matches(Source, 'T\("([^"]*)"\)|\{\{(.*?)\}\}') do
      if M.Value <> '{{lang}}' then
        Need(M.Groups[M.Groups.Count - 1].Value);
    Assert.AreEqual('', Missing);
  finally
    Known.Free;
  end;
end;

procedure TLangTests.NamenslistenSindUebersetzt;
var
  Known: TDictionary<string, Integer>;
  Missing: string;

  procedure Need(const Text: string);
  begin
    if not Known.ContainsKey(Text) then
      Missing := Missing + sLineBreak + Text;
  end;

var
  K: TItemKind;
  S: TEffectShape;
  C: TChannelKind;
  F: TRangeFunction;
  P: TChaserPattern;
  D: TDimmerCurve;
begin
  Known := KnownTexts(Table);
  try
    for K := Low(K) to High(K) do
      Need(ItemKindNames[K]);
    for S := Low(S) to High(S) do
    begin
      Need(EffectShapeNames[S]);
      if S >= Low(Moods) then
        Need(Moods[S].Hint);
    end;
    for C := Low(C) to High(C) do
      Need(ChannelKindNames[C]);
    for F := Low(F) to High(F) do
      Need(RangeFunctionNames[F]);
    for P := Low(P) to High(P) do
      Need(ChaserNames[P]);
    for D := Low(D) to High(D) do
      Need(CurveNames[D]);
    Assert.AreEqual('', Missing);
  finally
    Known.Free;
  end;
end;

procedure TLangTests.PlatzhalterStimmen;

  function Holders(const Text: string): string;
  var
    M: TMatch;
  begin
    Result := '';
    for M in TRegEx.Matches(Text, '%[-.\d]*[a-zA-Z%]') do
      Result := Result + M.Value;
  end;

var
  Line, Wrong: string;
  Parts: TArray<string>;
  I, Columns: Integer;
begin
  Wrong := '';
  Columns := Length(LanguagesIn(Table));
  Assert.IsTrue(Columns >= 3);
  for Line in Table.Replace(#13, '').Split([#10]) do
    if (Line <> '') and not Line.StartsWith('#') then
    begin
      Parts := Line.Split([' | ']);
      // Entweder steht nur der deutsche Text da (überall gleich) oder jede Sprache
      if (Length(Parts) <> 1) and (Length(Parts) <> Columns) then
        Wrong := Wrong + sLineBreak + 'Spalten: ' + Line;
      for I := 1 to High(Parts) do
        if (Parts[I] = '') or (Holders(Parts[I]) <> Holders(Parts[0])) or
          (Parts[0].CountChar('|') <> Parts[I].CountChar('|')) then
          Wrong := Wrong + sLineBreak + Line;
    end;
  Assert.AreEqual('', Wrong);
end;

procedure TLangTests.UebersetzenUndRand;
begin
  Assert.AreEqual('Speichern', Tr('Speichern'));
  SetLanguage('fr', Table);
  Assert.AreEqual('fr', Language);
  Assert.AreEqual('Enregistrer', Tr('Speichern'));
  Assert.AreEqual(' canaux', Tr(' Kanäle'));
  Assert.AreEqual('Gibt es nicht', Tr('Gibt es nicht'));
  Assert.AreEqual('  ', Tr('  '));
  SetLanguage('en', Table);
  Assert.AreEqual('Save', Tr('Speichern'));
  SetLanguage('xx', Table);
  Assert.AreEqual('de', Language);
  Assert.AreEqual('Speichern', Tr('Speichern'));
end;

/// Die Sprache darf nie in den Schlüsseln der Projektdatei landen
procedure TLangTests.ProjektInAndererSprache;
var
  A, B: TProject;
  M: TMessageList;
  Example, Copy: string;
begin
  Example := Root + '..\examples\Kleine Bühne.pcd6';
  Copy := System.IOUtils.TPath.Combine(System.IOUtils.TPath.GetTempPath, 'pcd-sprache.pcd6');
  M := TMessageList.Create;
  A := TProject.Create;
  B := TProject.Create;
  try
    SetLanguage('fr', Table);
    A.LoadFromFile(Example, M);
    A.SaveToFile(Copy);
    SetLanguage('de', '');
    B.LoadFromFile(Copy, M);
    Assert.AreEqual('', M.AsText);
    Assert.AreEqual(A.Fixtures.Count, B.Fixtures.Count);
    Assert.AreEqual(A.Scenes.Count, B.Scenes.Count);
    Assert.AreEqual(A.Title, B.Title);
  finally
    B.Free;
    A.Free;
    M.Free;
    TFile.Delete(Copy);
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TLangTests);

end.
