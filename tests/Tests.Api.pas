unit Tests.Api;

{ Steuerung durch andere Programme und KI: Befehle, HTTP, MCP und OSC }

interface

uses
  Winapi.Windows, DUnitX.TestFramework, System.SysUtils, System.Classes, System.SyncObjs, System.JSON,
  System.Generics.Collections, PCD.Types, PCD.Items, PCD.FixtureType, PCD.Project, PCD.Kernel, PCD.Color, PCD.Tools,
  App.Controller, App.Api, App.Osc;

type
  [TestFixture]
  TApiTests = class
  private
    C: TController;
    FApi: TLightApi;
    FServer: TApiServer;
    FTime: Double;
    FQueue: TList<TProc>;
    FLock: TCriticalSection;
    FCode: Integer;
    procedure Add(const Key: string; Count: Integer; const Name: string);
    procedure Run(Ms: Integer);
    procedure Post(const P: TProc);
    procedure Pump;
    function Fixture(const Name: string): TFixture;
    /// Führt einen Befehl aus; die Antwort gehört dem Aufrufer
    function Call(const Tool: string; const Args: string = '{}'): TJSONObject;
    procedure Ok(const Tool: string; const Args: string = '{}');
    /// Der Befehl muss mit diesem Text in der Meldung scheitern
    procedure Fails(const Tool, Args, Part: string);
    function NewItem(const Tool, Args: string): string;
    function Value(const Name, Attribute: string): Double;
    procedure Measure(const Name: string);
    function Http(const Method, Path, Body: string; const Headers: TArray<string>): string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure BuehneLesen;
    [Test] procedure SzeneAnlegenUndZuruecknehmen;
    [Test] procedure SzeneAendern;
    [Test] procedure EigeneElementeSindGeschuetzt;
    [Test] procedure UngueltigeAngaben;
    [Test] procedure ZielenAufDieBuehne;
    [Test] procedure StrobeNurMitFreigabe;
    [Test] procedure FunktionenUndAuswahl;
    [Test] procedure Effekte;
    [Test] procedure LauflichtUeberPixelbars;
    [Test] procedure EinzelnePixel;
    [Test] procedure SequenzUndCueliste;
    [Test] procedure Bedienen;
    [Test] procedure StufenWerdenBeachtet;
    [Test] procedure ErgebnisPruefen;
    [Test] procedure SchemataSindGueltig;
    [Test] procedure McpNeueFassung;
    [Test] procedure McpFruehereFassung;
    [Test] procedure HttpZugang;
    [Test] procedure BrueckeFuerClaudeDesktop;
    [Test] procedure OscPakete;
    [Test] procedure OscBedient;
    [Test] procedure OscUnlesbares;
    [Test] procedure FuenfterPunkt;
    [Test] procedure BuehnenangabenSpeichern;
  end;

implementation

uses
  Winapi.Winsock2, System.Math, System.IOUtils, System.IniFiles, System.StrUtils, System.Net.HttpClient,
  System.Net.URLClient, PCD.Json, PCD.Mcp, Tests.Files;

const
  Head = 'Ignition_Parsifal500';
  Par = 'Generic_RGBScheinwerfer';
  Bar16 = 'Lightmaxx_TourPixPro_16x8';
  Meta = '"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}';

procedure TApiTests.Setup;
begin
  C := TController.Create;
  C.DeviceLibrary.Load([DevicesFolder], C.Messages);
  FApi := TLightApi.Create(C);
  FQueue := TList<TProc>.Create;
  FLock := TCriticalSection.Create;
  FTime := 0;
  Run(0);
end;

procedure TApiTests.TearDown;
begin
  FreeAndNil(FServer);
  Pump;
  FApi.Free;
  FLock.Free;
  FQueue.Free;
  C.Free;
end;

procedure TApiTests.Run(Ms: Integer);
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

procedure TApiTests.Post(const P: TProc);
begin
  FLock.Enter;
  FQueue.Add(P);
  FLock.Leave;
end;

procedure TApiTests.Pump;
var
  L: TArray<TProc>;
  P: TProc;
begin
  FLock.Enter;
  L := FQueue.ToArray;
  FQueue.Clear;
  FLock.Leave;
  for P in L do
    P();
end;

procedure TApiTests.Add(const Key: string; Count: Integer; const Name: string);
var
  O: TAddFixtureOptions;
  T: TFixtureType;
begin
  O.Count := Count;
  O.Name := Name;
  O.Universe := 0;
  O.Address := 0;
  if C.Engine.Project.Fixtures.Count > 0 then
    O.Address := C.Engine.Project.Fixtures.Last.LastAddress + 1;
  O.CreateGroup := Count > 1;
  for T in C.DeviceLibrary.Types do
    if T.Key = Key then
    begin
      C.AddFixtures(T, O);
      Exit;
    end;
  Assert.Fail('Gerät fehlt: ' + Key);
end;

function TApiTests.Fixture(const Name: string): TFixture;
var
  F: TFixture;
begin
  for F in C.Engine.Project.Fixtures do
    if F.Name = Name then
      Exit(F);
  Result := nil;
  Assert.Fail('Gerät fehlt: ' + Name);
end;

function TApiTests.Call(const Tool, Args: string): TJSONObject;
var
  A: TJSONValue;
begin
  A := ParseJson(TEncoding.UTF8.GetBytes(Args));
  try
    Result := ParseJson(TEncoding.UTF8.GetBytes(FApi.Call(Tool, A as TJSONObject))) as TJSONObject;
  finally
    A.Free;
  end;
end;

procedure TApiTests.Ok(const Tool, Args: string);
begin
  Call(Tool, Args).Free;
end;

procedure TApiTests.Fails(const Tool, Args, Part: string);
begin
  try
    Ok(Tool, Args);
  except
    on E: EPCDError do
    begin
      Assert.IsTrue(E.Message.Contains(Part), 'andere Meldung: ' + E.Message);
      Exit;
    end;
  end;
  Assert.Fail('wurde nicht abgelehnt: ' + Tool + ' ' + Args);
end;

function TApiTests.NewItem(const Tool, Args: string): string;
var
  O: TJSONObject;
begin
  O := Call(Tool, Args);
  try
    Result := O.Str('id');
  finally
    O.Free;
  end;
end;

function TApiTests.Value(const Name, Attribute: string): Double;
begin
  Result := C.Engine.GetAttribute(Fixture(Name).Id, Attribute);
end;

/// Stellt eine vereinfachte Bühnenkalibrierung ein, die dem ganzen Bewegungsbereich entspricht
procedure TApiTests.Measure(const Name: string);
var
  Cal: TCalibration;
  F: TFixture;
begin
  Cal := TCalibration.Create('');
  Cal.Extra := 0.5;
  C.BeginEdit('Kalibrierung');
  F := Fixture(Name);
  F.StageArea := Cal;
  F.StageReady := True;
  F.Calibration := StageAreaIndex;
  C.EndEdit;
end;

{ --- Befehle --- }

procedure TApiTests.BuehneLesen;
var
  O, F, T: TJSONObject;
begin
  Add(Par, 2, 'PAR');
  Add(Head, 1, 'Spot');
  C.SetStageSize(8, 6);
  Fixture('Spot').X := 1;
  Fixture('Spot').Y := 0.5;
  Fixture('Spot').Z := 4;
  Fixture('Spot').Role := frBack;
  O := Call('get_stage');
  try
    Assert.AreEqual(8.0, O.Obj('stage').Num('width'), 1E-6);
    Assert.AreEqual(3, O.Arr('fixtures').Count);
    F := O.Arr('fixtures').Items[2] as TJSONObject;
    Assert.AreEqual(-3.0, F.Num('x'), 1E-6, 'von der Mitte aus');
    Assert.AreEqual(-2.5, F.Num('y'), 1E-6);
    Assert.AreEqual('back left', F.Str('place'));
    Assert.AreEqual('back', F.Str('role'));
    Assert.AreEqual('hanging from the ceiling', F.Str('mounted'));
    Assert.IsFalse(F.Bool('aim', True));
    T := O.Obj('types').Obj(F.Str('type'));
    Assert.IsTrue(T.Bool('moving_head'));
    Assert.IsTrue(T.Bool('dimmer'));
    Assert.AreEqual(1, O.Arr('groups').Count);
    Assert.IsTrue(O.Str('hint').Contains('role'), 'fehlende Aufgabe der PARs');
  finally
    O.Free;
  end;
end;

procedure TApiTests.SzeneAnlegenUndZuruecknehmen;
var
  Id: string;
  S: TScene;
begin
  Add(Par, 3, 'PAR');
  Id := NewItem('create_scene', '{"name":"Abendrot","lights":[{"targets":["all"],"color":"#FF4000","brightness":80},' +
    '{"targets":["PAR 2"],"brightness":0}],"fade_ms":200}');
  S := C.Engine.Project.FindScene(Id);
  Assert.IsNotNull(S);
  Assert.AreEqual('KI', S.Category);
  Assert.AreEqual(200, S.FadeMs);
  Run(500);
  Assert.IsTrue(C.Engine.IsActive(Id), 'läuft sofort');
  Assert.AreEqual(0.8, Value('PAR 1', 'dimmer'), 0.001);
  Assert.AreEqual(1, Value('PAR 1', 'r'), 0.001);
  Assert.AreEqual(64 / 255, Value('PAR 1', 'g'), 0.001);
  Assert.AreEqual(0, Value('PAR 2', 'dimmer'), 0.001, 'späterer Eintrag gilt');
  Assert.IsTrue(C.UndoText.StartsWith('KI: '));
  Id := NewItem('create_scene', '{"name":"Abendrot","lights":[{"targets":["PAR 1"],"color":"#0000FF"}],"start":false}');
  Assert.AreEqual('Abendrot 2', C.Engine.Project.FindItem(Id).Name, 'eindeutiger Name');
  Assert.IsFalse(C.Engine.IsActive(Id));
  Ok('undo');
  Assert.IsNull(C.Engine.Project.FindItem(Id));
  Ok('undo');
  Assert.AreEqual(0, Integer(C.Engine.Project.Scenes.Count));
  Fails('undo', '{}', 'nicht von einer KI');
  Assert.AreEqual(3, Integer(C.Engine.Project.Fixtures.Count), 'Arbeit des Nutzers bleibt');
end;

procedure TApiTests.SzeneAendern;
var
  Id, List: string;
begin
  Add(Par, 1, 'PAR');
  Id := NewItem('create_scene', '{"name":"A","lights":[{"targets":["PAR"],"color":"#FF0000"}],"fade_ms":0}');
  List := NewItem('create_cuelist', '{"name":"Stück","cues":[{"name":"1","items":["' + Id + '"]}]}');
  Run(100);
  Ok('create_scene', '{"id":"' + Id + '","name":"A","lights":[{"targets":["PAR"],"color":"#0000FF"}],"fade_ms":0}');
  Run(100);
  Assert.AreEqual(1, Integer(C.Engine.Project.Scenes.Count));
  Assert.AreEqual(0, Value('PAR', 'r'), 0.001);
  Assert.AreEqual(1, Value('PAR', 'b'), 0.001, 'laufende Szene übernimmt die Änderung');
  Assert.AreEqual(1, Integer(Length(TCueList(C.Engine.Project.FindItem(List)).Cues[0].ItemIds)), 'Verweise bleiben');
  Fails('create_effect', '{"id":"' + Id + '","name":"A","effect":"rainbow","targets":["PAR"]}', 'andere Art');
  Ok('delete_item', '{"id":"' + Id + '"}');
  Assert.AreEqual(0, Integer(C.Engine.Project.Scenes.Count));
end;

procedure TApiTests.EigeneElementeSindGeschuetzt;
var
  Id: string;
begin
  Add(Par, 1, 'PAR');
  C.SelectAll;
  C.SetColor(TRGB.Create(1, 0, 0));
  Id := C.CreateScene('Meine', 0).Id;
  Fails('create_scene', '{"id":"' + Id + '","name":"X","lights":[{"targets":["PAR"],"brightness":10}]}', 'geschützt');
  Fails('delete_item', '{"id":"' + Id + '"}', 'geschützt');
  Fails('undo', '{}', 'nicht von einer KI');
  Assert.IsNotNull(C.Engine.Project.FindScene(Id));
  Ok('run', '{"action":"start","id":"' + Id + '"}'); // starten darf sie
end;

procedure TApiTests.UngueltigeAngaben;
var
  Undo: string;
begin
  Add(Par, 1, 'PAR');
  Undo := C.UndoText;
  Fails('gibt_es_nicht', '{}', 'gibt es nicht');
  Fails('create_scene', '{"lights":[{"targets":["PAR"]}]}', '"name" fehlt');
  Fails('create_scene', '{"name":"A","lights":[]}', '0 Einträge');
  Fails('create_scene', '{"name":"A","lights":[{"targets":["Nebelwand"],"brightness":5}]}', 'Nebelwand');
  Fails('create_scene', '{"name":"A","lights":[{"targets":["PAR"],"brightness":500}]}', 'erlaubt ist');
  Fails('create_scene', '{"name":"A","lights":[{"targets":["PAR"],"brightness":"hell"}]}', 'Zahl');
  Fails('create_scene', '{"name":"A","lights":[{"targets":["PAR"],"color":"rot"}]}', '#RRGGBB');
  Fails('create_scene', '{"name":"A","lights":[{"targets":["PAR"],"helligkeit":5}]}', 'helligkeit');
  Fails('create_scene', '{"name":"A","lights":[{"targets":["PAR"]}]}', 'nichts ändern');
  Fails('create_scene', '{"name":" ","lights":[{"targets":["PAR"],"brightness":5}]}', 'leer');
  Fails('create_effect', '{"name":"A","effect":"circle","targets":["PAR"]}', 'Bühnenkalibrierung');
  Fails('create_sequence', '{"name":"A","steps":[{"name":"leer"}]}', 'scenes oder lights');
  Fails('create_cuelist', '{"name":"A","cues":[{"name":"1","items":["weg"]}]}', 'weg');
  Fails('run', '{"action":"tanzen"}', 'tanzen');
  Fails('run', '{"action":"start"}', 'braucht id');
  Fails('run', '{"action":"master"}', 'braucht value');
  Fails('run', '{"action":"master","value":200}', '100');
  Fails('get_item', '{"id":"x"}', 'gibt es nicht');
  Assert.AreEqual(Undo, C.UndoText, 'Abgelehntes hinterlässt keine Spuren');
  Assert.AreEqual(0, Integer(Length(C.Engine.Project.AllItems)));
end;

procedure TApiTests.ZielenAufDieBuehne;
var
  O: TJSONObject;
begin
  Add(Head, 2, 'Spot');
  C.SetStageSize(10, 6);
  Fails('set_light', '{"lights":[{"targets":["heads"],"brightness":50,"aim":{"x":0,"y":0}}]}', 'Spot 1, Spot 2: wurde nicht gerichtet, die Bühnenkalibrierung fehlt');
  Measure('Spot 1');
  O := Call('set_light', '{"lights":[{"targets":["heads"],"brightness":50,"aim":{"x":-2.5,"y":3}}],"fade_ms":0}');
  try
    Assert.IsTrue(O.Arr('notes').Items[0].Value.StartsWith('Spot 2: wurde nicht gerichtet'));
    Assert.AreEqual(1, O.Arr('aimed').Count);
    Assert.AreEqual('Spot 1', (O.Arr('aimed').Items[0] as TJSONObject).Str('name'));
    Assert.AreEqual(-2.5, (O.Arr('aimed').Items[0] as TJSONObject).Num('x'), 0.11, 'Auftreffpunkt');
    Assert.AreEqual(3.0, (O.Arr('aimed').Items[0] as TJSONObject).Num('y'), 0.11);
  finally
    O.Free;
  end;
  Run(100);
  Assert.AreEqual(0.25, Value('Spot 1', 'pan'), 0.001);
  Assert.AreEqual(1, Value('Spot 1', 'tilt'), 0.001);
  Assert.AreEqual(0.5, Value('Spot 1', 'dimmer'), 0.001);
  Fails('set_light', '{"lights":[{"targets":["Spot 1"],"aim":{"x":50,"y":0}}]}', 'erreicht diesen Punkt nicht');
  Fails('create_effect', '{"name":"K","effect":"circle","targets":["Spot 1"],"center":{"x":50,"y":0}}', 'außerhalb der Bühne');
  Fails('create_effect', '{"name":"K","effect":"circle","targets":["Spot 2"]}', 'Bühnenkalibrierung');
  Ok('create_effect', '{"name":"K","effect":"circle","targets":["Spot 1"],"center":{"x":0,"y":0},"size":10}');
  Ok('clear_light');
  Run(1000);
  Assert.AreEqual(0, Value('Spot 1', 'dimmer'), 0.001);
end;

procedure TApiTests.StrobeNurMitFreigabe;
const
  Strobe = '{"lights":[{"targets":["Spot"],"brightness":100,"functions":{"strobe":50}}],"fade_ms":0}';
  Fast = '{"name":"F","effect":"pulse","targets":["PAR"],"cycle_ms":120}';
  Steps = '{"name":"S","steps":[{"lights":[{"targets":["PAR"],"brightness":100}],"fade_ms":0,"hold_ms":50}]}';
var
  O: TJSONObject;
begin
  Add(Head, 1, 'Spot');
  Add(Par, 1, 'PAR');
  O := Call('get_stage');
  try
    Assert.IsFalse(O.Obj('types').Obj(Head).Arr('functions').ToJSON.Contains('"strobe"'), 'wird nicht angeboten');
  finally
    O.Free;
  end;
  Fails('set_light', Strobe, 'nicht freigegeben');
  Fails('create_effect', Fast, 'nicht freigegeben');
  Fails('create_sequence', Steps, 'nicht freigegeben');
  FApi.AllowStrobe := True;
  Ok('set_light', Strobe);
  Run(100);
  Assert.AreEqual(0.5, C.Engine.GetAttribute(Fixture('Spot').Id, 'strobe'), 0.01);
  Ok('create_effect', Fast);
  Ok('create_sequence', Steps);
end;

procedure TApiTests.FunktionenUndAuswahl;
var
  D: TDeviceControl;
  R: TFixtureRange;
  Done: Integer;
  F: TFixture;
  Args: TJSONObject;
  Text: string;
begin
  // Jede angebotene Auswahl jedes Bedienelements muss sich mit ihrem Namen einstellen lassen
  Add(Head, 1, 'Spot');
  FApi.AllowStrobe := True;
  F := Fixture('Spot');
  Done := 0;
  for D in TController.DeviceControls(F.FixtureType) do
    if D.Style = fsTiles then
      for R in D.Tiles do
        if R.Func <> rfReset then
        begin
          Args := TJSONObject.Create;
          try
            Args.PutStr(D.Attribute, R.Title);
            Text := Args.ToJSON;
          finally
            Args.Free;
          end;
          Ok('set_light', '{"lights":[{"targets":["Spot"],"functions":' + Text + '}],"fade_ms":0}');
          Inc(Done);
        end;
  Assert.IsTrue(Done > 5, Done.ToString + ' Auswahlen');
  Fails('set_light', '{"lights":[{"targets":["Spot"],"functions":{"laser":5}}]}', 'laser');
end;

procedure TApiTests.Effekte;
var
  Id: string;
  E: TEffect;
  S: TEffectShape;
  Args: string;
  I: Integer;
begin
  Add(Head, 4, 'Spot');
  Add(Par, 4, 'PAR');
  for I := 1 to 4 do
    Measure('Spot ' + I.ToString);
  for S := Low(S) to High(S) do
  begin
    Args := Format('{"name":"%0:s","effect":"%0:s","targets":["all"]', [EffectShapeKey(S)]);
    if S = esCustom then
      Args := Args + ',"points":[[-1,0],[1,0.5],[0,-1]]';
    Id := NewItem('create_effect', Args + '}');
    E := C.Engine.Project.FindItem(Id) as TEffect;
    Assert.IsTrue((E.Shape = S) and (S in EffectShapesFor[E.Target]), EffectShapeKey(S));
    Run(200);
    Assert.IsTrue(C.Engine.IsActive(Id), EffectShapeKey(S) + ' läuft');
  end;
  Id := NewItem('create_effect', '{"name":"Welle","effect":"wave","targets":["PAR"],"low":20,"high":80,"beats":8,"spread":50,' +
    '"mirror":true,"backwards":true}');
  E := C.Engine.Project.FindItem(Id) as TEffect;
  Assert.AreEqual(0.2, E.Low, 1E-6);
  Assert.AreEqual(0.8, E.High, 1E-6);
  Assert.IsTrue(E.OnBeat and E.Wings and E.Backwards);
  Assert.AreEqual(8.0, E.CycleBeats, 1E-6);
  Assert.AreEqual(0.5, E.Spread, 1E-6);
  Assert.AreEqual(4, Integer(Length(E.FixtureIds)), 'Gruppe');
  Fails('create_effect', '{"name":"X","effect":"custom","targets":["heads"]}', 'points');
end;

/// Ein Lauflicht über vier Pixelbars läuft Pixel für Pixel von links nach rechts
procedure TApiTests.LauflichtUeberPixelbars;
var
  Id: string;
  F: TFixture;
  I, K, Bar, Cell, Steps, Last, Best: Integer;
  V, Peak: Double;
  Backwards: Boolean;
begin
  Add(Bar16, 4, 'Bar');
  // Reihenfolge der Liste und Lage auf der Bühne sind absichtlich verschieden
  for I := 1 to 4 do
  begin
    F := Fixture('Bar ' + I.ToString);
    F.X := 11 - 2.5 * I; // so überlappen sie sich in der Zeichnung
    F.Y := 1;
  end;
  Backwards := False;
  for K := 0 to 1 do
  begin
    Id := NewItem('create_effect', Format('{"name":"Lauf%d","effect":"chase","targets":["pixels"],"color1":"#FF0000","cycle_ms":6400,' +
      '"backwards":%s}', [K, BoolToStr(Backwards, True).ToLower]));
    Assert.IsTrue((C.Engine.Project.FindItem(Id) as TEffect).Pixels);
    Run(1000);
    Last := -1;
    Steps := 0;
    for I := 0 to 255 do
    begin
      Run(25);
      Peak := 0;
      Best := -1;
      for Bar := 1 to 4 do
        for Cell := 1 to 16 do
        begin
          V := Value('Bar ' + Bar.ToString, Format('r@%d', [Cell])) * Value('Bar ' + Bar.ToString, Format('dimmer@%d', [Cell]));
          if V > Peak then
          begin
            Peak := V;
            Best := (4 - Bar) * 16 + Cell - 1;
          end;
        end;
      Assert.IsTrue(Peak > 0.5, 'es leuchtet immer etwas');
      if (Last >= 0) and (Best <> Last) then
      begin
        Assert.IsTrue(Abs(Best - Last) in [1, 2, 62, 63], Format('von Pixel %d auf %d', [Last, Best]));
        if Abs(Best - Last) <= 2 then
          Assert.IsTrue((Best > Last) <> Backwards, 'Richtung');
        Inc(Steps);
      end;
      Last := Best;
    end;
    Assert.IsTrue(Steps > 50, Format('%d Schritte in einem Umlauf', [Steps]));
    Backwards := True;
  end;
  // Dasselbe mit ganzen Geräten
  Ok('run', '{"action":"stop_all"}');
  Run(3000);
  Id := NewItem('create_effect', '{"name":"Grob","effect":"chase","targets":["pixels"],"per_pixel":false}');
  Run(500);
  for Bar := 1 to 4 do
    for Cell := 2 to 16 do
      Assert.AreEqual(Value('Bar ' + Bar.ToString, 'r@1'), Value('Bar ' + Bar.ToString, Format('r@%d', [Cell])), 1E-6);
end;

procedure TApiTests.EinzelnePixel;
var
  O, F: TJSONObject;
  V: TJSONValue;
  I: Integer;
begin
  Add(Bar16, 2, 'Bar');
  Fixture('Bar 1').X := 3;
  Fixture('Bar 2').X := 6;
  Ok('set_light', '{"lights":[{"targets":["Bar 1"],"pixels":[1,16],"color":"#00FF00","brightness":100}],"fade_ms":0}');
  Run(100);
  for I := 1 to 16 do
    Assert.AreEqual(IfThen(I in [1, 16], 1.0, 0.0), Value('Bar 1', Format('g@%d', [I])) *
      Value('Bar 1', Format('dimmer@%d', [I])), 0.01, I.ToString);
  O := Call('get_look');
  try
    F := nil;
    for V in O.Arr('lit') do
      if (V as TJSONObject).Str('name') = 'Bar 1' then
        F := V as TJSONObject;
    Assert.IsNotNull(F);
    Assert.AreEqual(16, F.Arr('pixels').Count);
    Assert.AreEqual('#00FF00', F.Arr('pixels').Items[15].Value);
    Assert.AreEqual('#000000', F.Arr('pixels').Items[7].Value);
  finally
    O.Free;
  end;
  // Ein Verlauf über beide Geräte: links rot, rechts blau
  Ok('set_light', '{"lights":[{"targets":["pixels"],"colors":["#FF0000","#0000FF"]}],"fade_ms":0}');
  Run(100);
  Assert.AreEqual(1.0, Value('Bar 1', 'r@1'), 0.01);
  Assert.AreEqual(0.0, Value('Bar 1', 'b@1'), 0.01);
  Assert.AreEqual(1.0, Value('Bar 2', 'b@16'), 0.01);
  Assert.IsTrue(Value('Bar 1', 'r@16') > Value('Bar 2', 'r@1'));
  Fails('set_light', '{"lights":[{"targets":["Bar 1"],"pixels":[17],"color":"#00FF00"}]}', 'hat diese Pixel');
  Fails('set_light', '{"lights":[{"targets":["Bar 1"],"pixels":[1]}]}', 'braucht color');
end;

procedure TApiTests.SequenzUndCueliste;
var
  A, B, S, L: string;
  Q: TSequence;
  O: TJSONObject;
begin
  Add(Par, 2, 'PAR');
  A := NewItem('create_scene', '{"name":"Rot","lights":[{"targets":["all"],"color":"#FF0000"}],"fade_ms":0,"start":false}');
  B := NewItem('create_scene', '{"name":"Blau","lights":[{"targets":["all"],"color":"#0000FF"}],"fade_ms":0,"start":false}');
  S := NewItem('create_sequence', '{"name":"Wechsel","mode":"pingpong","loops":2,"steps":[{"scenes":["' + A + '"],"fade_ms":0,' +
    '"hold_ms":500},{"name":"halb","lights":[{"targets":["PAR 1"],"brightness":50}]}],"start":false}');
  Q := C.Engine.Project.FindItem(S) as TSequence;
  Assert.AreEqual(2, Integer(Length(Q.Steps)));
  Assert.AreEqual(A, Q.Steps[0].SceneIds[0]);
  Assert.AreEqual(500, Q.Steps[0].HoldMs);
  Assert.IsTrue(Q.Mode = smPingPong);
  L := NewItem('create_cuelist', '{"name":"Stück","cues":[{"name":"Auftritt","items":["Rot"],"fade_ms":0},' +
    '{"name":"Nacht","comment":"Licht aus!","items":["' + B + '"],"fade_ms":0,"follow_ms":2000}]}');
  Assert.IsFalse(C.Engine.IsActive(L));
  Ok('run', '{"action":"go","id":"' + L + '"}');
  Run(100);
  Assert.AreEqual(1, Value('PAR 1', 'r'), 0.001);
  Ok('run', '{"action":"jump","id":"Stück","value":2}');
  Run(100);
  Assert.AreEqual(1, Value('PAR 1', 'b'), 0.001);
  O := Call('get_look');
  try
    Assert.IsTrue(O.Arr('running').ToJSON.Contains('"cue":2'), O.Arr('running').ToJSON);
  finally
    O.Free;
  end;
  Fails('run', '{"action":"jump","id":"Stück","value":3}', 'erlaubt ist 1 bis 2');
  Fails('run', '{"action":"go","id":"Rot"}', 'Rot');
  O := Call('get_item', '{"id":"' + L + '"}');
  try
    Assert.AreEqual('Licht aus!', (O.Arr('cues').Items[1] as TJSONObject).Str('comment'));
  finally
    O.Free;
  end;
end;

procedure TApiTests.Bedienen;
var
  Id: string;
begin
  Add(Par, 1, 'PAR');
  Id := NewItem('create_scene', '{"name":"A","lights":[{"targets":["PAR"],"brightness":100}],"fade_ms":0,"start":false}');
  Ok('run', '{"action":"master","value":40}');
  Assert.AreEqual(0.4, C.Engine.Kernel.GrandMaster, 0.001);
  Ok('run', '{"action":"blackout_on"}');
  Assert.IsTrue(C.Engine.Kernel.Blackout);
  Ok('run', '{"action":"blackout_off"}');
  Assert.IsFalse(C.Engine.Kernel.Blackout);
  Ok('run', '{"action":"tempo","value":95}');
  Assert.AreEqual(95.0, C.Engine.Kernel.Bpm, 0.01);
  Ok('run', '{"action":"start","id":"' + Id + '"}');
  Assert.IsTrue(C.Engine.IsActive(Id));
  Ok('run', '{"action":"level","id":"' + Id + '","value":50}');
  Assert.AreEqual(0.5, C.Engine.ItemLevel(Id), 0.001);
  Ok('run', '{"action":"stop_all"}');
  Run(1500);
  Assert.IsFalse(C.Engine.IsActive(Id));
end;

procedure TApiTests.StufenWerdenBeachtet;
begin
  Add(Par, 1, 'PAR');
  FApi.Level := alRead;
  Ok('get_stage');
  Ok('get_look');
  Fails('set_light', '{"lights":[{"targets":["PAR"],"brightness":5}]}', 'nur ansehen');
  FApi.Level := alControl;
  Ok('set_light', '{"lights":[{"targets":["PAR"],"brightness":5}]}');
  Fails('create_scene', '{"name":"A","lights":[{"targets":["PAR"],"brightness":5}]}', 'nicht erlaubt');
end;

procedure TApiTests.ErgebnisPruefen;
var
  O, L: TJSONObject;
begin
  Add(Par, 2, 'PAR');
  Ok('create_scene', '{"name":"A","lights":[{"targets":["PAR 1"],"color":"#00FF00","brightness":60}],"fade_ms":0}');
  Run(200);
  O := Call('get_look');
  try
    Assert.AreEqual(1, O.Arr('lit').Count);
    L := O.Arr('lit').Items[0] as TJSONObject;
    Assert.AreEqual('PAR 1', L.Str('name'));
    Assert.AreEqual('#00FF00', L.Str('color'));
    Assert.AreEqual(60.0, L.Num('brightness'), 0.1);
    Assert.AreEqual('PAR 2', O.Arr('dark').Items[0].Value);
    Assert.IsTrue(O.Arr('notes').ToJSON.Contains('DMX-Ausgang'));
  finally
    O.Free;
  end;
end;

procedure TApiTests.SchemataSindGueltig;
var
  T: TToolInfo;
  S, P: TJSONObject;
  V: TJSONValue;
begin
  Assert.AreEqual(13, Integer(Length(Tools)));
  for T in Tools do
  begin
    S := T.InputSchema;
    try
      Assert.AreEqual('object', S.Str('type'), T.Name);
      P := S.Obj('properties');
      Assert.IsNotNull(P, T.Name);
      if S.Arr('required') <> nil then
        for V in S.Arr('required') do
          Assert.IsNotNull(P.GetValue(V.Value), T.Name + ': ' + V.Value);
    finally
      S.Free;
    end;
  end;
  ParseJson(TEncoding.UTF8.GetBytes(McpManifest('6.0.0'))).Free;
end;

{ --- MCP --- }

function Ask(const Text: string; const Call: TMcpCall; out Code: Integer; const Header: TMcpHeader = nil): TJSONObject;
var
  Answer: string;
begin
  Answer := McpAnswer(TEncoding.UTF8.GetBytes(Text), Call, Header, Code);
  if Answer = '' then
    Exit(nil);
  Assert.IsFalse(Answer.Contains(#10), 'eine Zeile');
  Result := ParseJson(TEncoding.UTF8.GetBytes(Answer)) as TJSONObject;
end;

procedure TApiTests.McpNeueFassung;
var
  Direct: TMcpCall;
  Code: Integer;
  O, R: TJSONObject;

  procedure Expect(const Text: string; Http, Error: Integer; const Header: TMcpHeader = nil);
  begin
    O := Ask(Text, Direct, Code, Header);
    try
      Assert.AreEqual(Http, Code, Text);
      Assert.AreEqual(Error, O.Obj('error').Int('code'), Text);
      if Error = -32022 then
        Assert.AreEqual(McpVersion, O.Obj('error').Obj('data').Arr('supported').Items[0].Value);
    finally
      O.Free;
    end;
  end;

begin
  Add(Par, 1, 'PAR');
  Direct :=
    function(const Tool: string; Args: TJSONObject): string
    begin
      Result := FApi.Call(Tool, Args);
    end;
  O := Ask('{"jsonrpc":"2.0","id":1,"method":"server/discover","params":{' + Meta + '}}', Direct, Code);
  try
    Assert.AreEqual(1, O.Int('id'));
    R := O.Obj('result');
    Assert.AreEqual('complete', R.Str('resultType'));
    Assert.AreEqual(McpVersion, R.Arr('supportedVersions').Items[0].Value);
    Assert.IsNotNull(R.Obj('capabilities').Obj('tools'));
    Assert.IsNotNull(R.Obj('_meta').Obj('io.modelcontextprotocol/serverInfo'));
  finally
    O.Free;
  end;
  O := Ask('{"jsonrpc":"2.0","id":"a","method":"tools/list","params":{' + Meta + '}}', Direct, Code);
  try
    Assert.AreEqual('a', O.Str('id'));
    Assert.AreEqual(Integer(Length(Tools)), O.Obj('result').Arr('tools').Count);
    Assert.IsTrue(O.Obj('result').Int('ttlMs') > 0);
  finally
    O.Free;
  end;
  O := Ask('{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"get_stage","arguments":{},' + Meta + '}}', Direct, Code);
  try
    Assert.IsFalse(O.Obj('result').Bool('isError', True));
    Assert.IsTrue((O.Obj('result').Arr('content').Items[0] as TJSONObject).Str('text').Contains('PAR'));
  finally
    O.Free;
  end;
  O := Ask('{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"get_item","arguments":{"id":"x"},' + Meta + '}}', Direct, Code);
  try
    Assert.AreEqual(200, Code);
    Assert.IsTrue(O.Obj('result').Bool('isError'), 'Bedienfehler');
  finally
    O.Free;
  end;
  Expect('{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"weg",' + Meta + '}}', 400, -32602);
  Expect('{"jsonrpc":"2.0","id":5,"method":"weg/da","params":{' + Meta + '}}', 404, -32601);
  Expect('{"jsonrpc":"2.0","id":6,"method":"server/discover"}', 400, -32602);
  Expect('{"jsonrpc":"2.0","id":7,"method":"tools/list","params":{' + Meta.Replace('2026-07-28', '2030-01-01') + '}}', 400, -32022);
  Expect('{"jsonrpc":"2.0","id":8,"method":"tools/list","params":{"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28"}}}', 400, -32602);
  Expect('kein json', 400, -32700);
  Expect('[]', 400, -32600);
  Expect('{"jsonrpc":"2.0","id":9,"method":"tools/list","params":{' + Meta + '}}', 400, -32020,
    function(const Name: string): string
    begin
      Result := IfThen(Name = 'Mcp-Method', 'tools/call', McpVersion);
    end);
  Assert.IsNull(Ask('{"jsonrpc":"2.0","method":"notifications/cancelled"}', Direct, Code), 'keine Antwort');
  Assert.AreEqual(202, Code);
end;

procedure TApiTests.McpFruehereFassung;
var
  Direct: TMcpCall;
  Code: Integer;
  O: TJSONObject;
begin
  Direct :=
    function(const Tool: string; Args: TJSONObject): string
    begin
      Result := FApi.Call(Tool, Args);
    end;
  O := Ask('{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{},' +
    '"clientInfo":{"name":"claude-ai","version":"0.1.0"}}}', Direct, Code);
  try
    Assert.AreEqual('2025-11-25', O.Obj('result').Str('protocolVersion'));
    Assert.IsNotNull(O.Obj('result').Obj('serverInfo'));
    Assert.IsNull(O.Obj('result').GetValue('resultType'), 'nichts aus der neuen Fassung');
  finally
    O.Free;
  end;
  Assert.IsNull(Ask('{"jsonrpc":"2.0","method":"notifications/initialized"}', Direct, Code));
  O := Ask('{"jsonrpc":"2.0","id":1,"method":"tools/list"}', Direct, Code);
  try
    Assert.AreEqual(Integer(Length(Tools)), O.Obj('result').Arr('tools').Count);
  finally
    O.Free;
  end;
  O := Ask('{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"list_items"}}', Direct, Code);
  try
    Assert.IsFalse(O.Obj('result').Bool('isError', True));
  finally
    O.Free;
  end;
end;

{ --- HTTP --- }

function TApiTests.Http(const Method, Path, Body: string; const Headers: TArray<string>): string;
var
  T: TThread;
  Url, Text: string;
  Code: Integer;
  Ready: Boolean;
  Start: UInt64;
begin
  Url := Format('http://127.0.0.1:%d%s', [FServer.Port, Path]);
  Ready := False;
  Code := 0;
  T := TThread.CreateAnonymousThread(
    procedure
    var
      H: THTTPClient;
      R: IHTTPResponse;
      S: TStringStream;
      N: TArray<TNetHeader>;
      Line: string;
    begin
      try
        for Line in Headers do
          N := N + [TNetHeader.Create(Line.Substring(0, Line.IndexOf(':')), Line.Substring(Line.IndexOf(':') + 1).Trim)];
        H := THTTPClient.Create;
        S := TStringStream.Create(Body, TEncoding.UTF8);
        try
          if Method = 'GET' then
            R := H.Get(Url, nil, N)
          else
            R := H.Post(Url, S, nil, N);
          Code := R.StatusCode;
          Text := R.ContentAsString(TEncoding.UTF8);
        finally
          S.Free;
          H.Free;
        end;
      except
        on E: Exception do
          Text := E.Message;
      end;
      Ready := True;
    end);
  T.FreeOnTerminate := False;
  try
    T.Start;
    Start := GetTickCount64;
    while not Ready and (GetTickCount64 - Start < 15000) do
    begin
      Pump;
      Sleep(1);
    end;
    T.WaitFor;
  finally
    T.Free;
  end;
  FCode := Code;
  Result := Text;
end;

procedure TApiTests.HttpZugang;
const
  Key = 'Authorization: Bearer 0123456789abcdef0123456789abcdef';
begin
  Add(Par, 1, 'PAR');
  FServer := TApiServer.Create(C, Post);
  FServer.Start('127.0.0.1', 0, '0123456789abcdef0123456789abcdef');
  Assert.IsFalse(FServer.Connected(GetTickCount64));
  Http('GET', '/api/v1/get_stage', '', []);
  Assert.AreEqual(401, FCode);
  Http('GET', '/api/v1/get_stage', '', ['Authorization: Bearer falsch']);
  Assert.AreEqual(401, FCode);
  Assert.IsFalse(FServer.Connected(GetTickCount64), 'falscher Schlüssel zählt nicht');
  Http('GET', '/api/v1/get_stage', '', [Key, 'Origin: https://boese.example']);
  Assert.AreEqual(403, FCode, 'fremde Webseite');
  Assert.IsTrue(Http('GET', '/api/v1/get_stage', '', [Key]).Contains('"PAR"'));
  Assert.AreEqual(200, FCode);
  Assert.IsTrue(FServer.Connected(GetTickCount64));
  Assert.IsTrue(Http('GET', '/api/v1', '', [Key]).Contains('create_scene'));
  Http('GET', '/api/v1/clear_light', '', [Key]);
  Assert.AreEqual(405, FCode, 'Ändern nur mit POST');
  Assert.IsTrue(Http('POST', '/api/v1/create_scene', '{"name":"Grün","lights":[{"targets":["PAR"],"color":"#00FF00"}]}', [Key])
    .Contains('"started":true'));
  Assert.AreEqual('Grün', C.Engine.Project.Scenes[0].Name);
  Assert.IsTrue(Http('POST', '/api/v1/create_scene', '{"name":""}', [Key]).Contains('error'));
  Assert.AreEqual(400, FCode);
  Http('POST', '/api/v1/weg', '{}', [Key]);
  Assert.AreEqual(404, FCode);
  Http('GET', '/mcp', '', [Key]);
  Assert.AreEqual(405, FCode);
  Assert.IsTrue(Http('POST', '/mcp', '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_stage",' + Meta + '}}',
    [Key, 'MCP-Protocol-Version: 2026-07-28', 'Mcp-Method: tools/call', 'Mcp-Name: get_stage']).Contains('PAR'));
  Assert.AreEqual(200, FCode);
  Http('POST', '/mcp', '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"get_stage",' + Meta + '}}',
    [Key, 'MCP-Protocol-Version: 2026-07-28', 'Mcp-Method: tools/call', 'Mcp-Name: undo']);
  Assert.AreEqual(400, FCode, 'Kopfzeile passt nicht zum Inhalt');
  Http('POST', '/mcp', '{"jsonrpc":"2.0","method":"notifications/initialized"}', [Key]);
  Assert.AreEqual(202, FCode);
end;

/// Startet das echte Programm mit einer Eingabedatei und eigenem Einstellungsordner
procedure TApiTests.BrueckeFuerClaudeDesktop;
var
  Folder: string;

  function Ask(const Input: string): TArray<string>;
  var
    SA: TSecurityAttributes;
    SI: TStartupInfo;
    PI: TProcessInformation;
    HIn, HOut: THandle;
    Cmd: string;
    Start: UInt64;
  begin
    TFile.WriteAllBytes(Folder + '\in.txt', TEncoding.UTF8.GetBytes(Input));
    SA.nLength := SizeOf(SA);
    SA.lpSecurityDescriptor := nil;
    SA.bInheritHandle := True;
    HIn := CreateFile(PChar(Folder + '\in.txt'), GENERIC_READ, FILE_SHARE_READ, @SA, OPEN_EXISTING, 0, 0);
    HOut := CreateFile(PChar(Folder + '\out.txt'), GENERIC_WRITE, FILE_SHARE_READ, @SA, CREATE_ALWAYS, 0, 0);
    try
      FillChar(SI, SizeOf(SI), 0);
      SI.cb := SizeOf(SI);
      SI.dwFlags := STARTF_USESTDHANDLES;
      SI.hStdInput := HIn;
      SI.hStdOutput := HOut;
      SI.hStdError := HOut;
      Cmd := '"' + ExtractFilePath(ParamStr(0)) + 'PCDimmerMcp.exe"';
      UniqueString(Cmd);
      Assert.IsTrue(CreateProcess(nil, PChar(Cmd), nil, nil, True, CREATE_NO_WINDOW, nil, nil, SI, PI), 'Brücke startet');
      try
        Start := GetTickCount64;
        while (WaitForSingleObject(PI.hProcess, 1) = WAIT_TIMEOUT) and (GetTickCount64 - Start < 20000) do
          Pump;
        Assert.AreEqual(Cardinal(WAIT_OBJECT_0), WaitForSingleObject(PI.hProcess, 0), 'endet mit der Eingabe');
      finally
        TerminateProcess(PI.hProcess, 1);
        CloseHandle(PI.hProcess);
        CloseHandle(PI.hThread);
      end;
    finally
      CloseHandle(HIn);
      CloseHandle(HOut);
    end;
    Result := TEncoding.UTF8.GetString(TFile.ReadAllBytes(Folder + '\out.txt')).Split([#10], TStringSplitOptions.ExcludeEmpty);
  end;

const
  Init = '{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25","capabilities":{}}}'#10 +
    '{"jsonrpc":"2.0","method":"notifications/initialized"}'#10;
  Scene = '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"create_scene","arguments":{"name":"Brücke",' +
    '"lights":[{"targets":["PAR"],"brightness":70}]}}}'#10;
var
  A: TArray<string>;
  Ini: TIniFile;
begin
  Add(Par, 1, 'PAR');
  Folder := TPath.Combine(TPath.GetTempPath, 'pcd6_mcp_' + GetCurrentProcessId.ToString);
  TDirectory.CreateDirectory(Folder);
  SetEnvironmentVariable('PC_DIMMER_DATA', PChar(Folder));
  try
    A := Ask(Init + Scene);
    Assert.AreEqual(2, Integer(Length(A)));
    Assert.IsTrue(A[0].Contains('"protocolVersion":"2025-11-25"'), A[0]);
    Assert.IsTrue(A[1].Contains('"isError":true') and A[1].Contains('PC_DIMMER 6 zu starten'), A[1]);
    FServer := TApiServer.Create(C, Post);
    FServer.Start('127.0.0.1', 0, NewApiKey + 'x');
    FServer.Start('127.0.0.1', 0, 'schluessel');
    Ini := TIniFile.Create(Folder + '\settings.ini');
    try
      Ini.WriteBool('KI', 'Ein', True);
      Ini.WriteInteger('KI', 'Port', FServer.Port);
      Ini.WriteString('KI', 'Schluessel', 'schluessel');
    finally
      Ini.Free;
    end;
    A := Ask(Init + Scene);
    Assert.IsTrue(A[1].Contains('"isError":false'), A[1]);
    Assert.AreEqual('Brücke', C.Engine.Project.Scenes[0].Name);
    A := Ask('{"jsonrpc":"2.0","id":1,"method":"server/discover","params":{' + Meta + '}}'#10);
    Assert.IsTrue(A[0].Contains('supportedVersions'), 'neue Fassung');
  finally
    SetEnvironmentVariable('PC_DIMMER_DATA', nil);
    TDirectory.Delete(Folder, True);
  end;
end;

{ --- OSC --- }

function Pad(const Text: string): TBytes;
begin
  Result := TEncoding.UTF8.GetBytes(Text) + [0];
  while Length(Result) mod 4 <> 0 do
    Result := Result + [0];
end;

function Big(V: Cardinal): TBytes;
begin
  Result := [Byte(V shr 24), Byte(V shr 16), Byte(V shr 8), Byte(V)];
end;

function Osc(const Address: string; const Values: array of Single): TBytes;
var
  V: Single;
begin
  Result := Pad(Address) + Pad(',' + StringOfChar('f', Length(Values)));
  for V in Values do
    Result := Result + Big(PCardinal(@V)^);
end;

procedure TApiTests.OscPakete;
var
  L: TArray<TOscMessage>;
  A, B: TBytes;
begin
  L := ParseOsc(Osc('/pcdimmer/master', [0.5]));
  Assert.AreEqual(1, Integer(Length(L)));
  Assert.AreEqual('/pcdimmer/master', L[0].Address);
  Assert.AreEqual(0.5, L[0].Numbers[0], 1E-6);
  L := ParseOsc(Pad('/a') + Pad(',isTF') + Big(Cardinal(-7)) + Pad('hallo'));
  Assert.AreEqual(3, Integer(Length(L[0].Numbers)));
  Assert.AreEqual(-7.0, L[0].Numbers[0], 1E-6);
  Assert.AreEqual(1.0, L[0].Numbers[1], 1E-6);
  Assert.AreEqual('hallo', L[0].Texts[0]);
  Assert.AreEqual(1, Integer(Length(ParseOsc(Pad('/nur/adresse')))));
  A := Osc('/a', [1]);
  B := Osc('/b', [2, 3]);
  B := Pad('#bundle') + Big(0) + Big(1) + Big(Length(A)) + A + Big(Length(B)) + B;
  L := ParseOsc(Pad('#bundle') + Big(0) + Big(1) + Big(Length(B)) + B);
  Assert.AreEqual(2, Integer(Length(L)), 'Bündel im Bündel');
  Assert.AreEqual(3.0, L[1].Numbers[1], 1E-6);
  Assert.AreEqual('linke_buehne', OscName('Linke Bühne'));
end;

procedure TApiTests.OscBedient;
var
  S: TOscServer;
  Id: string;
  Rest: Double;

  procedure Send(const Data: TBytes);
  var
    Sock: TSocket;
    Addr: TSockAddrIn;
    Start: UInt64;
    Ready: Boolean;
  begin
    Sock := socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    FillChar(Addr, SizeOf(Addr), 0);
    Addr.sin_family := AF_INET;
    Addr.sin_port := htons(S.Port);
    Addr.sin_addr.S_addr := inet_addr('127.0.0.1');
    sendto(Sock, Data[0], Length(Data), 0, PSockAddr(@Addr), SizeOf(Addr));
    closesocket(Sock);
    Start := GetTickCount64;
    repeat
      Sleep(1);
      FLock.Enter;
      Ready := FQueue.Count > 0;
      FLock.Leave;
    until Ready or (GetTickCount64 - Start > 3000);
    Assert.IsTrue(Ready, 'angekommen');
    Pump;
    Run(1500);
  end;

begin
  Add(Par, 2, 'Linke Bühne');
  Run(50);
  Rest := Value('Linke Bühne 2', 'dimmer'); // Ruhewert des Geräts
  C.SelectAll;
  C.SetColor(TRGB.Create(1, 0, 0));
  Id := C.CreateScene('Rotes Licht', 0).Id;
  C.ClearDirect;
  S := TOscServer.Create(C, Post, 0, '127.0.0.1');
  try
    Send(Osc('/pcdimmer/item/rotes_licht/start', [1]));
    Assert.IsTrue(C.Engine.IsActive(Id));
    Send(Osc('/pcdimmer/item/rotes_licht/toggle', [0]));
    Assert.IsTrue(C.Engine.IsActive(Id), 'Loslassen schaltet nicht');
    Send(Osc('/pcdimmer/item/rotes_licht/stop', []));
    Assert.IsFalse(C.Engine.IsActive(Id));
    Send(Osc('/pcdimmer/master', [0.25]));
    Assert.AreEqual(0.25, C.Engine.Kernel.GrandMaster, 0.001);
    Send(Osc('/pcdimmer/fixture/linke_buehne_1/dimmer', [0.6]));
    Assert.AreEqual(0.6, Value('Linke Bühne 1', 'dimmer'), 0.001);
    Assert.AreEqual(Rest, Value('Linke Bühne 2', 'dimmer'), 0.001, 'nur Gerät 1');
    Send(Osc('/pcdimmer/group/all/color', [0, 0, 1]));
    Assert.AreEqual(1, Value('Linke Bühne 2', 'b'), 0.001);
    Send(Osc('/pcdimmer/clear', [1]));
    Assert.AreEqual(0, C.DirectCount, 'gelöscht');
    Send(Osc('/pcdimmer/blackout', [1]));
    Assert.IsTrue(C.Engine.Kernel.Blackout);
    Assert.AreEqual('/pcdimmer/blackout', S.LastAddress);
  finally
    S.Free;
  end;
end;

procedure TApiTests.OscUnlesbares;
var
  I, N: Integer;
  D: TBytes;
begin
  // Abgeschnittene und zufällige Pakete dürfen nur übergangen werden
  RandSeed := 4711;
  for I := 1 to 20000 do
  begin
    if Odd(I) then
      D := Pad('#bundle') + Big(0) + Big(1) + Big(28) + Osc('/pcdimmer/master', [0.5])
    else
      D := Osc('/pcdimmer/fixture/a/color', [1, 0, 1]) + Pad('rest');
    for N := 1 to Random(6) do
      D[Random(Length(D))] := Random(256);
    ParseOsc(Copy(D, 0, Random(Length(D) + 1)));
  end;
  Assert.AreEqual(0, Integer(Length(ParseOsc(nil))));
end;

{ --- Kalibrierung und Bühne --- }

procedure TApiTests.FuenfterPunkt;
var
  Cal, Old: TCalibration;
  P, T, P2, T2: Double;
  I: Integer;
  F: TFixture;
  S: TMemoryStream;
  Project: TProject;
begin
  Cal := TCalibration.Create('Bühne');
  Cal.Pan[2] := 0.9;
  Old := Cal;
  Cal.SetCenter(Cal, 0.05, -0.1);
  Old.Map(0.5, 0.5, P, T);
  Cal.Map(0.5, 0.5, P2, T2);
  Assert.AreEqual(P + 0.05, P2, 1E-9);
  Assert.AreEqual(T - 0.1, T2, 1E-9);
  for I := 0 to 10 do
  begin
    // Am ganzen Rand gilt weiter die gerade Verbindung der Ecken
    Old.Map(I / 10, 0, P, T);
    Cal.Map(I / 10, 0, P2, T2);
    Assert.AreEqual(P, P2, 1E-9);
    Assert.AreEqual(T, T2, 1E-9);
    Old.Map(1, I / 10, P, T);
    Cal.Map(1, I / 10, P2, T2);
    Assert.AreEqual(P, P2, 1E-9);
  end;
  // Die Mitte lässt sich nicht aus dem Bewegungsbereich ziehen
  Cal.SetCenter(Cal, 5, 0);
  Cal.Map(0.5, 0.5, P2, T2);
  Assert.AreEqual(1.0, P2, 1E-9);

  // Dasselbe am DMX-Ausgang und nach dem Speichern
  Add(Head, 1, 'Spot');
  Cal := TCalibration.Create('Bühne');
  Cal.SetCenter(Cal, 0.1, 0.05);
  C.BeginEdit('Kalibrierung');
  F := Fixture('Spot');
  F.Calibrations := [Cal, TCalibration.Create('ohne')];
  F.Calibration := 0;
  C.EndEdit;
  C.Engine.SetAttribute(F.Id, 'pan', 0.5);
  C.Engine.SetAttribute(F.Id, 'tilt', 0.5);
  Run(50);
  Assert.AreEqual(0.6 * 255, Double(C.Engine.Kernel.GetFrame[0][F.Address + F.FixtureType.FindKind(ckPan).Offset]), 1.1);
  Assert.AreEqual(0.55 * 255, Double(C.Engine.Kernel.GetFrame[0][F.Address + F.FixtureType.FindKind(ckTilt).Offset]), 1.1);
  S := TMemoryStream.Create;
  Project := TProject.Create;
  try
    C.Engine.Project.SaveToStream(S);
    S.Position := 0;
    Project.LoadFromStream(S, C.Messages);
    Assert.AreEqual(0.1, Project.Fixtures[0].Calibrations[0].PanCenter, 1E-6);
    Assert.AreEqual(0.05, Project.Fixtures[0].Calibrations[0].TiltCenter, 1E-6);
    Assert.IsFalse(Project.Fixtures[0].CanAim);
    Assert.AreEqual(0.0, Project.Fixtures[0].Calibrations[1].PanCenter, 0);
  finally
    Project.Free;
    S.Free;
  end;
end;

procedure TApiTests.BuehnenangabenSpeichern;
var
  S: TMemoryStream;
  P: TProject;
  X: Double;
begin
  Add(Par, 1, 'PAR');
  X := Fixture('PAR').X - C.Engine.Project.StageWidth / 2;
  C.SetStageSize(7.5, 5);
  Assert.AreEqual(X, Fixture('PAR').X - 3.75, 1E-9, 'Abstand zur Mitte bleibt');
  Fixture('PAR').Z := 3.2;
  Fixture('PAR').Role := frFront;
  Assert.IsTrue(Fixture('PAR').Hanging);
  S := TMemoryStream.Create;
  P := TProject.Create;
  try
    Assert.AreEqual(12.0, P.StageWidth, 1E-9, 'Vorgabe wie bisher');
    C.Engine.Project.SaveToStream(S);
    S.Position := 0;
    P.LoadFromStream(S, C.Messages);
    Assert.AreEqual(7.5, P.StageWidth, 1E-6);
    Assert.AreEqual(5.0, P.StageDepth, 1E-6);
    Assert.AreEqual(3.2, P.Fixtures[0].Z, 1E-6);
    Assert.IsTrue(P.Fixtures[0].Role = frFront);
  finally
    P.Free;
    S.Free;
  end;
  C.Undo;
  Assert.AreEqual(12.0, C.Engine.Project.StageWidth, 1E-9, 'rückgängig');
end;

initialization
  TDUnitX.RegisterTestFixture(TApiTests);

end.
