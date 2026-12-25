unit Tests.Timeline;

interface

uses
  DUnitX.TestFramework, System.SysUtils, System.Classes, System.Generics.Collections, PCD.Types, PCD.Items,
  PCD.FixtureType, PCD.Project, PCD.Patch, PCD.Kernel, PCD.Engine, PCD.Flow, PCD.DeviceLibrary, PCD.Clock,
  PCD.Media, PCD.Wasapi, App.Controller;

type
  [TestFixture]
  TTimelineTests = class
  private
    E: TPCDEngine;
    FLibrary: TFixtureLibrary;
    FMessages: TMessageList;
    FTime: Double;
    procedure Add(const Key: string; Count: Integer);
    procedure Run(Ms: Integer);
    function Attr(Fixture: Integer; const Name: string): Integer;
    function Scene(const Values: array of string): TScene;
    function NewTimeline(LightTracks: Integer): TTimeline;
    function Clip(T: TTimeline; Track: Integer; Item: TShowItem; Start, Length, FadeIn, FadeOut: Integer): string;
    function Layout(T: TTimeline; Track: Integer): string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure BloeckeEinUndAusblenden;
    [Test] procedure OhneLueckeKeinHelligkeitsloch;
    [Test] procedure ObereSpurHatVorrang;
    [Test] procedure SpringenZeigtDasselbeWieDurchlaufen;
    [Test] procedure BewegungLiegtUeberAllem;
    [Test] procedure SequenzImTaktDerZeitleiste;
    [Test] procedure PauseHaeltDasLicht;
    [Test] procedure EndeBlendetAus;
    [Test] procedure WiederholungSpringtZurueck;
    [Test] procedure StummeSpurFehlt;
    [Test] procedure BearbeitenWaehrendDesLaufens;
    [Test] procedure SzeneDarueberBeendetNicht;
    [Test] procedure ZeitleisteImCue;
    [Test] procedure FolgtTimecode;
    [Test] procedure VerschiebenBlendetUeber;
    [Test] procedure VerschiebenAufAndereSpur;
    [Test] procedure VerdeckteBloeckeEntfallen;
    [Test] procedure TeilenUndKopieren;
    [Test] procedure MusikTeilenBehaeltStelle;
    [Test] procedure SpeichernUndLaden;
    [Test] procedure FehlendeElementeEntfernt;
    [Test] procedure ZufaelligeAenderungenImThread;
  end;

  [TestFixture]
  TRecordTests = class
  private
    C: TController;
    FTime: Double;
    procedure Run(Ms: Integer);
    function Scene(const Name: string; Fixture: Integer; Level: Double): string;
    function Layout(const Id: string; Track: Integer): string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure AufnahmeWirdZuBloecken;
    [Test] procedure GleichzeitigesAufEigenerSpur;
    [Test] procedure CueUndZeitleisteWerdenNichtAufgenommen;
    [Test] procedure BlockMitPassendenZeiten;
    [Test] procedure TastenAmKontrollpanel;
  end;

  /// Audioszenen: starten, Pegel, Blenden, Ende und Zusammenspiel mit dem Licht
  [TestFixture]
  TAudioSceneTests = class
  private
    C: TController;
    FFolder, FFile: string;
    function Add(const Name: string; Seconds: Double): TAudioScene;
    function Light: string;
    /// Echte Zeit, denn der Ton stellt die Uhr
    procedure Wait(Ms: Integer);
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure SpeichernUndLaden;
    [Test] procedure LaeuftNebenDemLichtUndEndetVonSelbst;
    [Test] procedure BeendenBlendetAus;
    [Test] procedure SoloTrenntTonUndLicht;
    [Test] procedure InCuelisten;
    [Test] procedure FehlendeDateiWirdGemeldet;
  end;

  [TestFixture]
  TClockTests = class
  public
    [Test] procedure ZeitenAlsText;
    [Test] procedure TimecodeAlsText;
    [Test] procedure ViertelbilderErgebenZeit;
    [Test] procedure TimecodeMitAusgelassenenBildern;
    [Test] procedure TimecodeSpringt;
    [Test] procedure VollerCodeImStand;
    [Test] procedure UhrFolgtSoundkarte;
    [Test] procedure UhrWartetAufMusik;
    [Test] procedure UhrWiederholt;
  end;

  [TestFixture]
  TMediaTests = class
  private
    FFolder: string;
    /// Schreibt eine WAV-Datei; Signal liefert -1..1 zur Zeit in Sekunden
    function Wave(const Name: string; Seconds: Double; Rate, Channels: Integer; const Signal: TFunc<Double, Double>): string;
  public
    [Setup] procedure Setup;
    [TearDown] procedure TearDown;
    [Test] procedure WavLesen;
    [Test] procedure UmrechnenAufAbtastrate;
    [Test] procedure Mp3Lesen;
    [Test] procedure KaputteDatei;
    [Test] procedure WellenformZeigtLautstaerke;
    [Test] procedure MischenMitBlenden;
    [Test] procedure Panorama;
    [Test] procedure PegelFolgtOhneKnacken;
    [Test] procedure SpringenStimmtAufDieMillisekunde;
    [Test] procedure MusikStelltDieUhr;
    [Test] procedure WiederholungOhneLuecke;
    [Test] procedure MusikFolgtTimecode;
    [Test] procedure TaktErkennen;
    [Test] procedure StilleHatKeinenTakt;
    [Test] procedure VerschobeneDateiFinden;
    [Test] procedure ZeitleisteMitMusik;
  end;

implementation

uses
  Winapi.Windows, System.Math, System.IOUtils, System.SyncObjs, System.Diagnostics, Tests.Files;

function NowMs: Double;
begin
  Result := TStopwatch.GetTimeStamp * (1000 / TStopwatch.Frequency);
end;

{ TTimelineTests }

procedure TTimelineTests.Setup;
begin
  RandSeed := 5;
  FMessages := TMessageList.Create;
  FLibrary := TFixtureLibrary.Create;
  FLibrary.Load([DevicesFolder], FMessages);
  E := TPCDEngine.Create;
  E.AudioDevice := SilentDevice;
  FTime := 0;
  Run(0);
end;

procedure TTimelineTests.TearDown;
begin
  E.Free;
  FLibrary.Free;
  FMessages.Free;
end;

procedure TTimelineTests.Add(const Key: string; Count: Integer);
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
        E.Project.AddFixture(Copy, Key + I.ToString, U, A);
      end;
      E.PatchChanged;
      Run(0);
      Exit;
    end;
  Assert.Fail('Gerät fehlt: ' + Key);
end;

procedure TTimelineTests.Run(Ms: Integer);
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

function TTimelineTests.Attr(Fixture: Integer; const Name: string): Integer;
begin
  Result := Round(E.Kernel.GetValues[E.Patch.Find(E.Project.Fixtures[Fixture].Id, Name)[0]] * 100);
end;

/// Werte als "Gerät.Eigenschaft=Prozent"
function TTimelineTests.Scene(const Values: array of string): TScene;
var
  V: string;
  P: TArray<string>;
begin
  Result := TScene.Create;
  Result.Name := 'S' + E.Project.Scenes.Count.ToString;
  for V in Values do
  begin
    P := V.Split(['.', '=']);
    Result.SetValue(E.Project.Fixtures[P[0].ToInteger].Id, P[1], P[2].ToInteger / 100);
  end;
  E.Project.AddItem(Result);
end;

function TTimelineTests.NewTimeline(LightTracks: Integer): TTimeline;
var
  I: Integer;
begin
  Result := TTimeline.Create;
  Result.Name := 'Zeitleiste';
  for I := 1 to LightTracks do
    Result.Tracks := Result.Tracks + [TTrack.Create('Licht ' + I.ToString, False)];
  E.Project.AddItem(Result);
end;

function TTimelineTests.Clip(T: TTimeline; Track: Integer; Item: TShowItem; Start, Length, FadeIn, FadeOut: Integer): string;
var
  C: TClip;
begin
  C := TClip.Create(Start, Length);
  if Item <> nil then
    C.ItemId := Item.Id
  else
    C.FileName := 'x.mp3';
  C.FadeInMs := FadeIn;
  C.FadeOutMs := FadeOut;
  T.Tracks[Track].Clips := T.Tracks[Track].Clips + [C];
  Result := C.Id;
end;

/// Kurzform: Beginn-Ende(Einblenden/Ausblenden)
function TTimelineTests.Layout(T: TTimeline; Track: Integer): string;
var
  C: TClip;
begin
  Result := '';
  for C in T.Tracks[Track].Clips do
    Result := Result + Format(' %d-%d(%d/%d)', [C.StartMs, C.EndMs, C.FadeInMs, C.FadeOutMs]);
  Result := Trim(Result);
end;

procedure TTimelineTests.BloeckeEinUndAusblenden;
var
  T: TTimeline;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  T := NewTimeline(1);
  Clip(T, 0, Scene(['0.g=100']), 1000, 4000, 1000, 2000);
  E.PlayTimeline(T.Id);
  Run(500);
  Assert.AreEqual(0, Attr(0, 'g'), 'davor');
  Run(1000);
  Assert.AreEqual(50, Attr(0, 'g'), 'halb eingeblendet');
  Run(1000);
  Assert.AreEqual(100, Attr(0, 'g'));
  Run(1500);
  Assert.AreEqual(50, Attr(0, 'g'), 'halb ausgeblendet');
end;

procedure TTimelineTests.OhneLueckeKeinHelligkeitsloch;
var
  T: TTimeline;
  I: Integer;
begin
  Add('Generic_RGBWScheinwerfer', 2);
  T := NewTimeline(1);
  // Gerät 1 leuchtet in beiden Blöcken, Gerät 2 nur im ersten
  Clip(T, 0, Scene(['0.g=100', '0.r=100', '1.g=100']), 0, 2000, 0, 1000);
  Clip(T, 0, Scene(['0.g=100', '0.r=0', '0.b=100']), 2000, 3000, 1000, 0);
  E.PlayTimeline(T.Id);
  for I := 1 to 160 do
  begin
    Run(25);
    Assert.AreEqual(100, Attr(0, 'g'), 'bei ' + (I * 25).ToString);
    case I of
      60: Assert.AreEqual(50, Attr(1, 'g'), 'zweites Gerät blendet im eigenen Block aus');
      80: Assert.AreEqual(100, Attr(0, 'r'));
      100:
        begin
          Assert.AreEqual(50, Attr(0, 'r'), 'Farbe halb gewechselt');
          Assert.AreEqual(50, Attr(0, 'b'));
          Assert.AreEqual(0, Attr(1, 'g'));
        end;
      120: Assert.AreEqual(0, Attr(0, 'r'));
    end;
  end;
end;

procedure TTimelineTests.ObereSpurHatVorrang;
var
  T: TTimeline;
begin
  Add('Generic_RGBWScheinwerfer', 2);
  T := NewTimeline(2);
  Clip(T, 1, Scene(['0.g=20', '1.g=30']), 0, 10000, 0, 0);
  Clip(T, 0, Scene(['0.g=100']), 1000, 2000, 1000, 1000);
  E.PlayTimeline(T.Id);
  Run(500);
  Assert.AreEqual(20, Attr(0, 'g'));
  Run(1000);
  Assert.AreEqual(60, Attr(0, 'g'), 'mitten zwischen unten und oben');
  Assert.AreEqual(30, Attr(1, 'g'), 'nur unten benutzt');
  Run(2000);
  Assert.AreEqual(20, Attr(0, 'g'), 'unten kommt wieder zum Vorschein');
end;

procedure TTimelineTests.SpringenZeigtDasselbeWieDurchlaufen;
var
  T: TTimeline;
  S: TSequence;
  Effect: TEffect;
  Seen: TArray<string>;
  I, K: Integer;

  function Look: string;
  begin
    Result := Format('%d %d %d', [Attr(0, 'g'), Attr(1, 'g'), Attr(0, 'r')]);
  end;

begin
  Add('Generic_RGBWScheinwerfer', 2);
  S := TSequence.Create;
  S.Name := 'Wechsel';
  S.Steps := [TSequenceStep.Create(300, 200), TSequenceStep.Create(300, 450), TSequenceStep.Create(0, 250)];
  S.Steps[0].SceneIds := [Scene(['0.g=100', '1.g=0']).Id];
  S.Steps[1].SceneIds := [Scene(['0.g=0', '1.g=100']).Id];
  S.Steps[2].SceneIds := [Scene(['0.g=50', '1.g=50']).Id];
  E.Project.AddItem(S);
  Effect := TEffect.Create;
  Effect.Name := 'Farbe';
  Effect.Target := etColor;
  Effect.Shape := esRainbow;
  Effect.LightOn := False;
  Effect.FadeMs := 0;
  Effect.CycleMs := 3700;
  Effect.FixtureIds := [E.Project.Fixtures[0].Id];
  E.Project.AddItem(Effect);
  T := NewTimeline(2);
  Clip(T, 0, S, 500, 20000, 500, 500);
  Clip(T, 1, Effect, 0, 20000, 0, 0);
  E.PlayTimeline(T.Id);
  for I := 1 to 40 do
  begin
    Run(400);
    Seen := Seen + [Look];
  end;
  E.PauseTimeline(T.Id);
  for I := 1 to 60 do
  begin
    K := Random(40);
    E.SeekTimeline(T.Id, (K + 1) * 400);
    Run(25);
    Assert.AreEqual(Seen[K], Look, 'Stelle ' + ((K + 1) * 400).ToString);
  end;
end;

procedure TTimelineTests.BewegungLiegtUeberAllem;
var
  T: TTimeline;
  Effect: TEffect;
  I, Low, High: Integer;
begin
  Add('Ignition_Parsifal500', 1);
  Effect := TEffect.Create;
  Effect.Name := 'Kreis';
  Effect.FixtureIds := [E.Project.Fixtures[0].Id];
  Effect.SizePan := 0.2;
  Effect.FadeMs := 0;
  Effect.CycleMs := 1000;
  E.Project.AddItem(Effect);
  T := NewTimeline(2);
  Clip(T, 1, Effect, 0, 5000, 0, 0); // unterste Spur, wirkt trotzdem auf die Position darüber
  Clip(T, 0, Scene(['0.pan=70']), 0, 5000, 0, 0);
  T.ReleaseMs := 500;
  E.PlayTimeline(T.Id);
  Low := 100;
  High := 0;
  for I := 1 to 60 do
  begin
    Run(25);
    Low := Min(Low, Attr(0, 'pan'));
    High := Max(High, Attr(0, 'pan'));
  end;
  Assert.AreEqual(60, Low, 1);
  Assert.AreEqual(80, High, 1);
  Assert.AreEqual<Integer>(1, Length(E.Kernel.GetPlaybacks), 'die Bewegungsebene ist nicht sichtbar');
  E.StopItem(T.Id);
  Run(1000);
  Assert.AreEqual<Integer>(0, Length(E.Kernel.GetPlaybacks));
  Low := Attr(0, 'pan');
  Run(300);
  Assert.AreEqual(Low, Attr(0, 'pan'), 'Bewegung ist mit beendet');
end;

procedure TTimelineTests.SequenzImTaktDerZeitleiste;
var
  T: TTimeline;
  S: TSequence;
  A, B: Integer;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  S := TSequence.Create;
  S.Name := 'Takt';
  S.OnBeat := True;
  S.Steps := [TSequenceStep.Create(0, 0), TSequenceStep.Create(0, 0)];
  S.Steps[0].SceneIds := [Scene(['0.g=100']).Id];
  S.Steps[1].SceneIds := [Scene(['0.g=0']).Id];
  E.Project.AddItem(S);
  T := NewTimeline(1);
  T.Bpm := 60;
  T.BeatOffsetMs := 300;
  Clip(T, 0, S, 300, 20000, 0, 0);
  E.Kernel.SetTempo(171); // darf keinen Einfluss haben
  E.PlayTimeline(T.Id);
  E.PauseTimeline(T.Id);
  E.SeekTimeline(T.Id, 1200);
  Run(25);
  A := Attr(0, 'g');
  E.SeekTimeline(T.Id, 1400);
  Run(25);
  B := Attr(0, 'g');
  Assert.AreEqual(100, A, 'erster Schlag');
  Assert.AreEqual(0, B, 'zweiter Schlag ab 1,3 s');
  E.SeekTimeline(T.Id, 8250);
  Run(25);
  Assert.AreEqual(0, Attr(0, 'g'), 'achter Schlag');
  E.SeekTimeline(T.Id, 8350);
  Run(25);
  Assert.AreEqual(100, Attr(0, 'g'), 'neunter Schlag');
end;

procedure TTimelineTests.PauseHaeltDasLicht;
var
  T: TTimeline;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  T := NewTimeline(1);
  Clip(T, 0, Scene(['0.g=100']), 0, 4000, 2000, 0);
  E.PlayTimeline(T.Id);
  Run(1000);
  E.PauseTimeline(T.Id);
  Run(5000);
  Assert.AreEqual(50, Attr(0, 'g'));
  Assert.IsTrue(E.IsActive(T.Id));
  Assert.IsFalse(E.TimelinePlaying(T.Id));
  Assert.AreEqual(1000.0, E.TimelinePosition(T.Id), 1);
  E.PlayTimeline(T.Id);
  Run(500);
  Assert.AreEqual(75, Attr(0, 'g'), 'geht an derselben Stelle weiter');
end;

procedure TTimelineTests.EndeBlendetAus;
var
  T: TTimeline;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  T := NewTimeline(1);
  T.ReleaseMs := 1000;
  Clip(T, 0, Scene(['0.g=100']), 0, 2000, 0, 0);
  E.StartItem(T.Id);
  Run(1900);
  Assert.IsTrue(E.IsActive(T.Id));
  Run(100);
  Assert.IsFalse(E.IsActive(T.Id));
  Assert.AreEqual(-1.0, E.TimelinePosition(T.Id));
  Run(500);
  Assert.AreEqual(50, Attr(0, 'g'), 2);
  Run(600);
  Assert.AreEqual(0, Attr(0, 'g'));
  E.StartItem(T.Id);
  Run(25);
  Assert.AreEqual(100, Attr(0, 'g'), 'lässt sich neu starten');
end;

procedure TTimelineTests.WiederholungSpringtZurueck;
var
  T: TTimeline;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  T := NewTimeline(1);
  Clip(T, 0, Scene(['0.g=100']), 1000, 1000, 0, 0);
  Clip(T, 0, Scene(['0.g=40']), 2000, 3000, 0, 0);
  T.Loop := True;
  T.LoopFromMs := 1000;
  T.LoopToMs := 3000;
  E.PlayTimeline(T.Id);
  Run(1500);
  Assert.AreEqual(100, Attr(0, 'g'));
  Run(1000);
  Assert.AreEqual(40, Attr(0, 'g'));
  Run(1000);
  Assert.AreEqual(100, Attr(0, 'g'), 'nach dem Rücksprung');
  Assert.AreEqual(1500.0, E.TimelinePosition(T.Id), 1);
  T.Loop := False;
  E.ItemsChanged;
  Run(3600);
  Assert.IsFalse(E.IsActive(T.Id), 'ohne Wiederholung läuft sie bis zum Ende');
end;

procedure TTimelineTests.StummeSpurFehlt;
var
  T: TTimeline;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  T := NewTimeline(2);
  Clip(T, 0, Scene(['0.g=100']), 0, 4000, 0, 0);
  Clip(T, 1, Scene(['0.g=10']), 0, 4000, 0, 0);
  T.Tracks[0].Muted := True;
  E.PlayTimeline(T.Id);
  Run(100);
  Assert.AreEqual(10, Attr(0, 'g'));
end;

procedure TTimelineTests.BearbeitenWaehrendDesLaufens;
var
  T: TTimeline;
  C: TClip;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  T := NewTimeline(1);
  Clip(T, 0, Scene(['0.g=100']), 0, 10000, 4000, 0);
  E.PlayTimeline(T.Id);
  Run(2000);
  Assert.AreEqual(50, Attr(0, 'g'));
  C := T.Tracks[0].Clips[0];
  C.FadeInMs := 2500;
  T.SetClip(C);
  E.ItemsChanged;
  Run(0);
  Assert.AreEqual(80, Attr(0, 'g'), 'neue Blendzeit gilt sofort');
  Assert.AreEqual(2000.0, E.TimelinePosition(T.Id), 1);
  E.Project.RemoveItem(T.Id);
  E.ItemsChanged;
  Run(500);
  Assert.AreEqual(0, Attr(0, 'g'), 'gelöscht');
end;

procedure TTimelineTests.SzeneDarueberBeendetNicht;
var
  T: TTimeline;
  S: TScene;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  T := NewTimeline(1);
  Clip(T, 0, Scene(['0.g=100']), 0, 10000, 0, 0);
  S := Scene(['0.g=20']);
  E.PlayTimeline(T.Id);
  Run(500);
  E.StartItem(S.Id, 0);
  Run(2000);
  Assert.AreEqual(20, Attr(0, 'g'), 'die neuere Szene ist zu sehen');
  Assert.IsTrue(E.IsActive(T.Id), 'die Zeitleiste läuft darunter weiter');
  E.StopItem(S.Id, 0);
  Run(50);
  Assert.AreEqual(100, Attr(0, 'g'));
  Assert.AreEqual(2550.0, E.TimelinePosition(T.Id), 30);
  E.StopAll(0);
  Run(50);
  Assert.AreEqual(-1.0, E.TimelinePosition(T.Id));
end;

procedure TTimelineTests.ZeitleisteImCue;
var
  T: TTimeline;
  L: TCueList;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  T := NewTimeline(1);
  Clip(T, 0, Scene(['0.g=100']), 0, 10000, 0, 0);
  L := TCueList.Create;
  L.Name := 'Show';
  L.Cues := [TCue.Create('Lied'), TCue.Create('dunkel')];
  L.Cues[0].ItemIds := [T.Id];
  L.Cues[1].FadeMs := 0;
  E.Project.AddItem(L);
  E.CueGo(L.Id);
  Run(100);
  Assert.AreEqual(100, Attr(0, 'g'));
  Assert.IsTrue(E.TimelinePlaying(T.Id));
  E.CueGo(L.Id);
  Run(100);
  Assert.AreEqual(0, Attr(0, 'g'));
  Assert.AreEqual(-1.0, E.TimelinePosition(T.Id));
end;

/// Sendet Viertelbilder für 25 Bilder/s ab Code FromMs
procedure SendTimecode(T: TTimecode; H, M, S, F: Integer; Format: TTimecodeFormat; AtMs: Double; Count: Integer);
var
  I, Piece, V: Integer;
  Rate: Double;
begin
  Rate := FrameRates[Format];
  V := 0;
  for I := 0 to Count - 1 do
  begin
    Piece := I and 7;
    case Piece of
      0: V := F and $F;
      1: V := F shr 4;
      2: V := S and $F;
      3: V := S shr 4;
      4: V := M and $F;
      5: V := M shr 4;
      6: V := H and $F;
      7: V := H shr 4 or Ord(Format) shl 1;
    end;
    T.QuarterFrame(Piece shl 4 or V, AtMs + I * 250 / Rate);
    if Piece = 7 then
    begin
      Inc(F, 2);
      if F >= Round(Rate) then
      begin
        Dec(F, Round(Rate));
        Inc(S);
        if S = 60 then
        begin
          S := 0;
          Inc(M);
          if (Format = tf30Drop) and (M mod 10 <> 0) then
            Inc(F, 2);
        end;
      end;
    end;
  end;
end;

procedure TTimelineTests.FolgtTimecode;
var
  T: TTimeline;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  T := NewTimeline(1);
  T.Timecode := True;
  T.TimecodeOffsetMs := 3600000; // beginnt bei einer Stunde
  Clip(T, 0, Scene(['0.g=100']), 1000, 2000, 0, 0);
  Clip(T, 0, Scene(['0.g=30']), 3000, 2000, 0, 0);
  E.PlayTimeline(T.Id);
  Run(500);
  Assert.AreEqual(0, Attr(0, 'g'));
  Assert.IsFalse(E.TimelineRunning(T.Id), 'wartet auf Timecode');
  SendTimecode(E.Timecode, 1, 0, 1, 0, tf25, FTime, 50); // eine halbe Sekunde
  FTime := FTime + 500;
  Run(25);
  Assert.IsTrue(E.TimelineRunning(T.Id));
  Assert.AreEqual(100, Attr(0, 'g'));
  Assert.AreEqual(1525.0, E.TimelinePosition(T.Id), 30);
  Run(3000);
  Assert.IsFalse(E.TimelineRunning(T.Id), 'Timecode hält an');
  Assert.AreEqual(100, Attr(0, 'g'), 'Licht bleibt stehen');
  Assert.IsTrue(E.IsActive(T.Id));
  SendTimecode(E.Timecode, 1, 0, 3, 10, tf25, FTime, 24);
  FTime := FTime + 240;
  Run(25);
  Assert.AreEqual(30, Attr(0, 'g'), 'an die neue Stelle gesprungen');
end;

procedure TTimelineTests.VerschiebenBlendetUeber;
var
  T: TTimeline;
  S: TScene;
  C: TClip;
  A, B: string;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  S := Scene(['0.g=100']);
  T := NewTimeline(1);
  A := Clip(T, 0, S, 0, 2000, 0, 0);
  B := Clip(T, 0, S, 3000, 2000, 500, 500);
  T.MoveClips([B], -1400, 0);
  Assert.AreEqual('0-2000(0/0) 1600-3600(400/500)', Layout(T, 0), 'Überlappung wird zur Einblendung');
  T.MoveClips([B], -10000, 0);
  Assert.AreEqual('0-2000(400/500)', Layout(T, 0), 'nicht vor den Anfang, deckungsgleich ersetzt');
  T.MoveClips([B], 1000, 3);
  Assert.AreEqual('1000-3000(400/500)', Layout(T, 0), 'nur eine Spur: bleibt dort');
  Assert.IsFalse(T.GetClip(A, C), 'der verdeckte Block ist weg');
end;

procedure TTimelineTests.VerschiebenAufAndereSpur;
var
  T: TTimeline;
  S: TScene;
  A, B: string;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  S := Scene(['0.g=100']);
  T := NewTimeline(1);
  T.Tracks := T.Tracks + [TTrack.Create('Musik', True), TTrack.Create('Licht 2', False), TTrack.Create('Licht 3', False)];
  A := Clip(T, 0, S, 0, 1000, 0, 0);
  B := Clip(T, 2, S, 500, 1000, 0, 0);
  T.MoveClips([A, B], 100, 1);
  Assert.AreEqual('', Layout(T, 0));
  Assert.AreEqual('', Layout(T, 1), 'Lichtblöcke überspringen die Musikspur');
  Assert.AreEqual('100-1100(0/0)', Layout(T, 2));
  Assert.AreEqual('600-1600(0/0)', Layout(T, 3));
  T.MoveClips([A, B], 0, 5);
  Assert.AreEqual('600-1600(0/0)', Layout(T, 3), 'weiter geht es nicht');
end;

procedure TTimelineTests.VerdeckteBloeckeEntfallen;
var
  T: TTimeline;
  S: TScene;
  New: TClip;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  S := Scene(['0.g=100']);
  T := NewTimeline(1);
  Clip(T, 0, S, 0, 10000, 500, 500);
  New := TClip.Create(4000, 2000);
  New.ItemId := S.Id;
  T.AddClip(0, New);
  Assert.AreEqual('0-4000(500/500) 4000-6000(0/0) 6000-10000(500/500)', Layout(T, 0), 'mitten hinein teilt');
  New := TClip.Create(3000, 4000);
  New.ItemId := S.Id;
  T.AddClip(0, New, True);
  Assert.AreEqual('0-3000(500/500) 3000-7000(0/0) 7000-10000(500/500)', Layout(T, 0), 'Aufnahme überschreibt');
end;

procedure TTimelineTests.TeilenUndKopieren;
var
  T: TTimeline;
  A: string;
  R: TArray<string>;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  T := NewTimeline(1);
  A := Clip(T, 0, Scene(['0.g=100']), 0, 4000, 500, 700);
  R := T.SplitClips([A], 1500);
  Assert.AreEqual('0-1500(500/0) 1500-4000(0/700)', Layout(T, 0));
  Assert.AreEqual<Integer>(1, Length(R));
  Assert.AreEqual<Integer>(0, Length(T.SplitClips([A], 1490)), 'zu kurze Reste entstehen nicht');
  R := T.DuplicateClips([A, R[0]], 4000);
  Assert.AreEqual('0-1500(500/0) 1500-4000(0/700) 4000-5500(500/0) 5500-8000(0/700)', Layout(T, 0));
  T.DeleteClips(R);
  Assert.AreEqual(4000, T.LengthMs);
end;

procedure TTimelineTests.MusikTeilenBehaeltStelle;
var
  T: TTimeline;
  A: string;
  C: TClip;
begin
  T := NewTimeline(0);
  T.Tracks := [TTrack.Create('Musik', True)];
  A := Clip(T, 0, nil, 1000, 10000, 0, 0);
  T.Tracks[0].Clips[0].OffsetMs := 200;
  Assert.IsTrue(T.GetClip(T.SplitClips([A], 5000)[0], C));
  Assert.AreEqual(4200, C.OffsetMs);
  // Überlappende Musik wird auf beiden Seiten geblendet
  T.MoveClips([C.Id], -1000, 0);
  Assert.AreEqual('1000-5000(0/1000) 4000-10000(1000/0)', Layout(T, 0));
end;

procedure TTimelineTests.SpeichernUndLaden;
var
  T, L: TTimeline;
  M: TMemoryStream;
  P: TProject;
  C: TClip;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  T := NewTimeline(1);
  T.Name := 'Lied Ä';
  T.Bpm := 128.5;
  T.BeatOffsetMs := 77;
  T.Loop := True;
  T.LoopFromMs := 100;
  T.LoopToMs := 900;
  T.Timecode := True;
  T.TimecodeOffsetMs := 3600000;
  T.Volume := 0.8;
  T.Tracks := T.Tracks + [TTrack.Create('Musik', True)];
  T.Tracks[1].Volume := 0.5;
  T.Tracks[1].Muted := True;
  T.Tracks[1].Height := 111;
  Clip(T, 0, Scene(['0.g=100']), 1000, 2000, 300, 400);
  Clip(T, 1, nil, 0, 9000, 0, 0);
  T.Tracks[1].Clips[0].FileName := 'C:\Musik\Ä "1".mp3';
  T.Tracks[1].Clips[0].OffsetMs := 55;
  T.SetMarker(5000, 'Refrain');
  T.SetMarker(1000, 'Strophe');
  M := TMemoryStream.Create;
  P := TProject.Create;
  try
    E.Project.SaveToStream(M);
    M.Position := 0;
    P.LoadFromStream(M, FMessages);
    Assert.AreEqual<Integer>(0, FMessages.Count, FMessages.AsText);
    L := P.FindItem(T.Id) as TTimeline;
    Assert.AreEqual('Lied Ä', L.Name);
    Assert.AreEqual(128.5, L.Bpm, 1E-6);
    Assert.AreEqual(77, L.BeatOffsetMs);
    Assert.IsTrue(L.Loop and L.Timecode);
    Assert.AreEqual(3600000, L.TimecodeOffsetMs);
    Assert.AreEqual(900, L.LoopToMs);
    Assert.AreEqual(0.8, L.Volume, 1E-6);
    Assert.AreEqual('1000-3000(300/400)', Layout(L, 0));
    Assert.IsTrue(L.Tracks[1].Audio and L.Tracks[1].Muted);
    Assert.AreEqual(111, L.Tracks[1].Height);
    C := L.Tracks[1].Clips[0];
    Assert.AreEqual('C:\Musik\Ä "1".mp3', C.FileName);
    Assert.AreEqual(55, C.OffsetMs);
    Assert.AreEqual<Integer>(2, Length(L.Markers));
    Assert.AreEqual('Strophe', L.Markers[0].Name);
  finally
    P.Free;
    M.Free;
  end;
end;

procedure TTimelineTests.FehlendeElementeEntfernt;
var
  T: TTimeline;
  S: TScene;
  Other: TTimeline;
  M: TMemoryStream;
  P: TProject;
begin
  Add('Generic_RGBWScheinwerfer', 1);
  S := Scene(['0.g=100']);
  T := NewTimeline(1);
  Clip(T, 0, S, 0, 1000, 0, 0);
  Clip(T, 0, S, 1000, 1000, 0, 0);
  Other := NewTimeline(0);
  Clip(T, 0, Other, 2000, 1000, 0, 0); // Zeitleiste in Zeitleiste ist nicht erlaubt
  M := TMemoryStream.Create;
  P := TProject.Create;
  try
    E.Project.SaveToStream(M);
    M.Position := 0;
    P.LoadFromStream(M, FMessages);
    Assert.AreEqual('0-1000(0/0) 1000-2000(0/0)', Layout(P.FindItem(T.Id) as TTimeline, 0));
    Assert.AreEqual<Integer>(1, FMessages.Count);
  finally
    P.Free;
    M.Free;
  end;
  E.PlayTimeline(T.Id);
  Run(200);
  E.Project.RemoveItem(S.Id);
  E.ItemsChanged;
  Run(200);
  Assert.AreEqual(0, Attr(0, 'g'));
end;

procedure TTimelineTests.ZufaelligeAenderungenImThread;
var
  T: TTimeline;
  Items: TArray<TShowItem>;
  I, K: Integer;
  Effect: TEffect;
  C: TClip;
  Ids: TArray<string>;
begin
  Add('Generic_RGBWScheinwerfer', 6);
  Add('Ignition_Parsifal500', 2);
  Items := [Scene(['0.g=100', '1.r=50']), Scene(['2.g=100', '6.pan=20']), Scene(['0.g=100'])];
  Effect := TEffect.Create;
  Effect.Name := 'Kreis';
  Effect.FixtureIds := [E.Project.Fixtures[6].Id, E.Project.Fixtures[7].Id];
  E.Project.AddItem(Effect);
  Items := Items + [TShowItem(Effect)];
  T := NewTimeline(3);
  E.Kernel.Start(1);
  for I := 1 to 400 do
  begin
    Ids := nil;
    for K := 0 to High(T.Tracks) do
      for C in T.Tracks[K].Clips do
        if Random(3) = 0 then
          Ids := Ids + [C.Id];
    case Random(9) of
      0, 1, 2:
        begin
          C := TClip.Create(Random(5000), 100 + Random(1500));
          C.ItemId := Items[Random(Length(Items))].Id;
          C.FadeInMs := Random(500);
          C.LimitFades;
          T.AddClip(Random(3), C, Random(2) = 0);
        end;
      3: T.MoveClips(Ids, Random(2000) - 1000, Random(3) - 1);
      4: T.SplitClips(Ids, Random(5000));
      5: T.DeleteClips(Ids);
      6: E.SeekTimeline(T.Id, Random(6000));
      7: E.PauseTimeline(T.Id);
      8: E.StopItem(T.Id, Random(50));
    end;
    E.ItemsChanged;
    if Random(2) = 0 then
      E.PlayTimeline(T.Id);
    E.Update;
    if I mod 10 = 0 then
      Sleep(2);
    for K := 0 to High(T.Tracks) do
      for C in T.Tracks[K].Clips do
        Assert.IsTrue((C.StartMs >= 0) and (C.LengthMs >= MinClipMs) and (C.FadeInMs + C.FadeOutMs <= C.LengthMs));
  end;
  Assert.IsTrue(E.Kernel.GetStats.TickCount > 20);
end;

{ TRecordTests }

procedure TRecordTests.Setup;
var
  O: TAddFixtureOptions;
  M: TMessageList;
begin
  C := TController.Create;
  M := TMessageList.Create;
  try
    C.LoadLibrary([DevicesFolder]);
  finally
    M.Free;
  end;
  O := Default(TAddFixtureOptions);
  O.Count := 2;
  O.Name := 'PAR';
  C.AddFixtures(C.DeviceLibrary.Find('Generic_RGBWScheinwerfer'), O);
  C.Select([]);
  FTime := 0;
  Run(0);
end;

{ TAudioSceneTests }

procedure TAudioSceneTests.Setup;
var
  O: TAddFixtureOptions;
begin
  C := TController.Create;
  C.LoadLibrary([DevicesFolder]);
  O := Default(TAddFixtureOptions);
  O.Count := 1;
  O.Name := 'PAR';
  C.AddFixtures(C.DeviceLibrary.Find('Generic_RGBWScheinwerfer'), O);
  C.Engine.AudioDevice := SilentDevice;
  FFolder := TPath.Combine(TPath.GetTempPath, 'PCD6-Audio-' + TPath.GetGUIDFileName);
  ForceDirectories(FFolder);
  C.Engine.Start;
end;

procedure TAudioSceneTests.TearDown;
begin
  C.Free;
  TDirectory.Delete(FFolder, True);
end;

function TAudioSceneTests.Add(const Name: string; Seconds: Double): TAudioScene;
var
  Data: TBytes;
  N: Integer;

  procedure Put(At, Value, Size: Integer);
  begin
    Move(Value, Data[At], Size);
  end;

begin
  // Stille genügt: WAV mit 48 kHz, stereo, 16 Bit
  N := Round(Seconds * 48000) * 4;
  SetLength(Data, 44 + N);
  Put(0, $46464952, 4);
  Put(4, 36 + N, 4);
  Put(8, $45564157, 4);
  Put(12, $20746D66, 4);
  Put(16, 16, 4);
  Put(20, 1, 2);
  Put(22, 2, 2);
  Put(24, 48000, 4);
  Put(28, 192000, 4);
  Put(32, 4, 2);
  Put(34, 16, 2);
  Put(36, $61746164, 4);
  Put(40, N, 4);
  FFile := TPath.Combine(FFolder, Name + '.wav');
  TFile.WriteAllBytes(FFile, Data);
  Result := C.Engine.Project.FindItem(C.AddAudioScenes([FFile])) as TAudioScene;
end;

function TAudioSceneTests.Light: string;
var
  S: TScene;
begin
  S := TScene.Create;
  S.Name := 'Licht';
  S.FadeMs := 0;
  S.SetValue(C.Engine.Project.Fixtures[0].Id, 'dimmer', 1);
  C.AddItem(S);
  Result := S.Id;
end;

procedure TAudioSceneTests.Wait(Ms: Integer);
var
  Until_: UInt64;
begin
  Until_ := GetTickCount64 + UInt64(Ms);
  while GetTickCount64 < Until_ do
  begin
    C.Update;
    Sleep(5);
  end;
end;

procedure TAudioSceneTests.SpeichernUndLaden;
var
  A, B: TAudioScene;
  S: TMemoryStream;
  P: TProject;
  L: TCueList;
begin
  A := Add('Gong', 0.2);
  Assert.AreEqual('Gong', A.Name);
  A.Volume := 0.3;
  A.Pan := -0.4;
  A.FadeMs := 250;
  A.ReleaseMs := 4000;
  L := C.CreateItem(ikCueList) as TCueList;
  L.Cues := [TCue.Create('1')];
  L.Cues[0].ItemIds := [A.Id];
  S := TMemoryStream.Create;
  P := TProject.Create;
  try
    C.Engine.Project.SaveToStream(S);
    S.Position := 0;
    P.LoadFromStream(S, C.Messages);
    B := P.FindItem(A.Id) as TAudioScene;
    Assert.AreEqual(FFile, B.FileName);
    Assert.AreEqual(0.3, B.Volume, 1E-6);
    Assert.AreEqual(-0.4, B.Pan, 1E-6);
    Assert.AreEqual(250, B.FadeMs);
    Assert.AreEqual(4000, B.ReleaseMs);
    Assert.AreEqual(1, Integer(Length((P.FindItem(L.Id) as TCueList).Cues[0].ItemIds)), 'bleibt im Cue');
    Assert.AreEqual(0, C.Messages.Count);
  finally
    P.Free;
    S.Free;
  end;
end;

procedure TAudioSceneTests.LaeuftNebenDemLichtUndEndetVonSelbst;
var
  A, L: string;
begin
  L := Light;
  A := Add('Kurz', 0.6).Id;
  C.Engine.StartItem(L);
  C.Engine.StartItem(A);
  Wait(250);
  Assert.IsTrue(C.Engine.IsActive(A), 'läuft');
  Assert.IsTrue(C.Engine.TimelinePosition(A) > 50, 'die Uhr läuft mit');
  Assert.IsTrue(C.Engine.IsActive(L), 'Licht bleibt an');
  Assert.AreEqual(1.0, C.Engine.GetAttribute(C.Engine.Project.Fixtures[0].Id, 'dimmer'), 1E-6);
  // Ändern während des Abspielens darf nichts unterbrechen
  C.BeginEdit('Pegel');
  (C.Engine.Project.FindItem(A) as TAudioScene).Volume := 0.5;
  C.EndEdit(False);
  Assert.IsTrue(C.Engine.IsActive(A));
  Wait(1600);
  Assert.IsFalse(C.Engine.IsActive(A), 'zu Ende');
  Assert.IsTrue(C.Engine.IsActive(L));
end;

procedure TAudioSceneTests.BeendenBlendetAus;
var
  A: TAudioScene;
begin
  A := Add('Lang', 5);
  A.ReleaseMs := 500;
  C.Engine.StartItem(A.Id);
  Wait(200);
  C.Engine.StopItem(A.Id);
  Assert.IsFalse(C.Engine.IsActive(A.Id));
  Wait(200);
  Assert.AreEqual(1, C.Engine.EndingCount, 'blendet noch aus');
  Wait(700);
  Assert.AreEqual(0, C.Engine.EndingCount, 'verklungen');
  A.ReleaseMs := 60000;
  C.Engine.StartItem(A.Id);
  Wait(150);
  C.Engine.StopAll(100);
  Wait(400);
  Assert.AreEqual(0, C.Engine.EndingCount, 'Alles beenden wartet nicht auf lange Blenden');
end;

procedure TAudioSceneTests.SoloTrenntTonUndLicht;
var
  A, B, L: string;
begin
  A := Add('A', 5).Id;
  B := Add('B', 5).Id;
  L := Light;
  C.Engine.StartItem(A);
  C.Engine.SoloItem(L);
  Wait(100);
  Assert.IsTrue(C.Engine.IsActive(A), 'Licht unterbricht keinen Ton');
  C.Engine.SoloItem(B);
  Wait(100);
  Assert.IsTrue(C.Engine.IsActive(L), 'Ton beendet kein Licht');
  Assert.IsFalse(C.Engine.IsActive(A), 'neuer Ton löst den alten ab');
  Assert.IsTrue(C.Engine.IsActive(B));
end;

procedure TAudioSceneTests.InCuelisten;
var
  A, L: string;
  Q: TCueList;
begin
  A := Add('A', 0.3).Id;
  L := Light;
  Q := C.CreateItem(ikCueList) as TCueList;
  Q.Cues := [TCue.Create('1'), TCue.Create('2'), TCue.Create('3')];
  Q.Cues[0].ItemIds := [A, L];
  Q.Cues[1].ItemIds := [A, L];
  Q.Cues[2].ItemIds := [L];
  C.Engine.CueGo(Q.Id);
  Wait(100);
  Assert.IsTrue(C.Engine.IsActive(A));
  Wait(1400);
  Assert.IsFalse(C.Engine.IsActive(A));
  C.Engine.CueGo(Q.Id);
  Assert.IsFalse(C.Engine.IsActive(A), 'beginnt nicht noch einmal');
  C.Engine.CueJump(Q.Id, 0);
  C.Engine.CueJump(Q.Id, 2);
  Wait(100);
  Assert.IsFalse(C.Engine.IsActive(A), 'endet mit dem Cue');
  Assert.IsTrue(C.Engine.IsActive(L));
end;

procedure TAudioSceneTests.FehlendeDateiWirdGemeldet;
var
  A: TAudioScene;
begin
  A := Add('A', 0.3);
  A.FileName := TPath.Combine(FFolder, 'gibtesnicht.wav');
  Assert.WillRaise(
    procedure
    begin
      C.Engine.StartItem(A.Id);
    end, EPCDError);
  Assert.IsFalse(C.Engine.IsActive(A.Id));
  A.FileName := '';
  Assert.WillRaise(
    procedure
    begin
      C.Engine.StartItem(A.Id);
    end, EPCDError);
end;

procedure TRecordTests.TearDown;
begin
  C.Free;
end;

procedure TRecordTests.Run(Ms: Integer);
var
  I: Integer;
begin
  C.Engine.Kernel.Tick(FTime);
  for I := 1 to Ms div 25 do
  begin
    FTime := FTime + 25;
    C.Engine.Kernel.Tick(FTime);
    C.Update;
  end;
end;

function TRecordTests.Scene(const Name: string; Fixture: Integer; Level: Double): string;
var
  S: TScene;
begin
  S := TScene.Create;
  S.Name := Name;
  S.FadeMs := 200;
  S.SetValue(C.Engine.Project.Fixtures[Fixture].Id, 'dimmer', Level);
  C.AddItem(S);
  Result := S.Id;
end;

function TRecordTests.Layout(const Id: string; Track: Integer): string;
var
  Clip: TClip;
begin
  Result := '';
  for Clip in (C.Engine.Project.FindItem(Id) as TTimeline).Tracks[Track].Clips do
    Result := Result + Format(' %s:%d-%d(%d)', [C.Engine.Project.FindItem(Clip.ItemId).Name, Clip.StartMs,
      Clip.EndMs, Clip.FadeInMs]);
  Result := Trim(Result);
end;

procedure TRecordTests.AufnahmeWirdZuBloecken;
var
  T, A, B: string;
begin
  A := Scene('A', 0, 1);
  B := Scene('B', 0, 0.5);
  T := C.CreateItem(ikTimeline).Id;
  C.AddClip(T, A, 1, 9000);
  C.StartRecording(T, 0);
  C.Engine.PlayTimeline(T, 0);
  Run(1000);
  C.Engine.StartItem(A);
  Run(2000);
  C.Engine.StartItem(B); // löst A vollständig ab
  Run(1500);
  C.Engine.StopItem(B);
  Run(500);
  C.Engine.StartItem(A, 0);
  Run(500);
  Assert.AreEqual(3, C.StopRecording);
  Assert.AreEqual('A:1000-3000(200) B:3000-4500(200) A:5000-5500(0)', Layout(T, 0));
  Assert.IsFalse(C.Engine.IsActive(A), 'ab jetzt zeigt die Zeitleiste das Bild');
  C.Undo;
  Assert.AreEqual('', Layout(T, 0), 'ein Schritt zurück');
  Assert.IsTrue(C.Engine.IsActive(T));
end;

procedure TRecordTests.GleichzeitigesAufEigenerSpur;
var
  T, A, B: string;
begin
  A := Scene('A', 0, 1);
  B := Scene('B', 1, 1);
  T := C.CreateItem(ikTimeline).Id;
  C.AddClip(T, A, 1, 9000);
  C.StartRecording(T, 0);
  C.Engine.PlayTimeline(T, 0);
  Run(500);
  C.Engine.StartItem(A);
  Run(500);
  C.Engine.StartItem(B); // anderes Gerät: läuft zusätzlich
  Run(500);
  C.Engine.StopItem(A);
  C.Engine.StopItem(B);
  Run(100);
  C.Engine.StopItem(T); // beendet auch die Aufnahme
  Run(25);
  Assert.AreEqual('', C.RecordingId);
  Assert.AreEqual('B:1000-1500(200)', Layout(T, 0), 'neue Spur darüber');
  Assert.AreEqual('A:500-1500(200)', Layout(T, 1));
end;

procedure TRecordTests.CueUndZeitleisteWerdenNichtAufgenommen;
var
  T, A: string;
  L: TCueList;
begin
  A := Scene('A', 0, 1);
  L := C.CreateItem(ikCueList) as TCueList;
  L.Cues := [TCue.Create('1')];
  L.Cues[0].ItemIds := [A];
  T := C.CreateItem(ikTimeline).Id;
  C.AddClip(T, A, 1, 9000);
  C.StartRecording(T, 0);
  C.Engine.StartItem(T);
  Run(500);
  C.Engine.StartItem(L.Id);
  Run(500);
  C.Engine.StopItem(L.Id);
  Assert.AreEqual(0, C.StopRecording);
end;

procedure TRecordTests.BlockMitPassendenZeiten;
var
  T, A, Id: string;
  Clip: TClip;
begin
  A := Scene('A', 0, 1);
  T := C.CreateItem(ikTimeline).Id;
  (C.Engine.Project.FindItem(T) as TTimeline).Bpm := 120;
  Id := C.AddClip(T, A, 2, 1000); // Musikspur: legt eine Lichtspur an
  Assert.AreEqual<Integer>(4, Length((C.Engine.Project.FindItem(T) as TTimeline).Tracks));
  Assert.IsTrue((C.Engine.Project.FindItem(T) as TTimeline).GetClip(Id, Clip));
  Assert.AreEqual(0, Clip.LengthMs mod 2000, 'ganze Takte');
  Assert.AreEqual(200, Clip.FadeInMs);
  Assert.WillRaise(
    procedure
    begin
      C.AddClip(T, T, 0, 0);
    end, EPCDError);
  C.AddTrack(T, False);
  Assert.IsFalse((C.Engine.Project.FindItem(T) as TTimeline).Tracks[3].Audio);
  Assert.IsTrue((C.Engine.Project.FindItem(T) as TTimeline).Tracks[4].Audio, 'Musik bleibt unten');
end;

procedure TRecordTests.TastenAmKontrollpanel;
var
  T: string;
  B: TPanelButton;
begin
  T := C.CreateItem(ikTimeline).Id;
  C.AddClip(T, Scene('A', 0, 1), 0, 0);
  (C.Engine.Project.FindItem(T) as TTimeline).SetMarker(1500, 'Refrain');
  B := Default(TPanelButton);
  B.ItemId := T;
  B.Action := paGo;
  C.PanelPress(B);
  Run(3000);
  Assert.AreEqual('Pause', C.PanelState(B, nil).Title);
  Assert.AreEqual('0:03 / 0:05', C.PanelState(B, nil).Sub);
  C.PanelPress(B);
  Run(1000);
  Assert.AreEqual(3000.0, C.Engine.TimelinePosition(T), 1, 'angehalten');
  Assert.AreEqual('Start', C.PanelState(B, nil).Title);
  B.Action := paBack;
  C.PanelPress(B);
  Assert.AreEqual(1500.0, C.Engine.TimelinePosition(T), 1, 'vorige Marke');
  C.PanelPress(B);
  Assert.AreEqual(0.0, C.Engine.TimelinePosition(T), 1, 'Anfang');
end;

{ TClockTests }

procedure TClockTests.ZeitenAlsText;
var
  Ms: Integer;
begin
  Assert.AreEqual('0:00,000', TimeText(0));
  Assert.AreEqual('1:23,456', TimeText(83456));
  Assert.AreEqual('1:02:03,5', TimeText(3723540, 1));
  Assert.AreEqual('2:00', TimeText(120999, 0));
  Assert.IsTrue(ParseTime('83,4', Ms));
  Assert.AreEqual(83400, Ms);
  Assert.IsTrue(ParseTime('1:23.456', Ms));
  Assert.AreEqual(83456, Ms);
  Assert.IsTrue(ParseTime('1:02:03', Ms));
  Assert.AreEqual(3723000, Ms);
  Assert.IsFalse(ParseTime('1:75', Ms));
  Assert.IsFalse(ParseTime('', Ms));
  Assert.IsFalse(ParseTime('-1', Ms));
  Assert.IsFalse(ParseTime('1,5:10', Ms));
  Assert.IsFalse(ParseTime('abc', Ms));
end;

procedure TClockTests.TimecodeAlsText;
begin
  Assert.AreEqual('01:00:00:05', TimecodeText(3600200, tf25));
  // Bild 1800 heißt bei ausgelassenen Nummern 00:01:00:02
  Assert.AreEqual('00:00:59:29', TimecodeText(1799 * 1001 / 30, tf30Drop));
  Assert.AreEqual('00:01:00:02', TimecodeText(1800 * 1001 / 30, tf30Drop));
  Assert.AreEqual('00:10:00:00', TimecodeText(17982 * 1001 / 30, tf30Drop));
end;

procedure TClockTests.ViertelbilderErgebenZeit;
var
  T: TTimecode;
  F: TTimecodeFormat;
begin
  for F := tf24 to tf30 do
  begin
    if F = tf30Drop then
      Continue;
    T := TTimecode.Create;
    try
      Assert.IsFalse(T.Running(1000));
      SendTimecode(T, 1, 2, 3, 4, F, 1000, 7);
      Assert.IsFalse(T.Seen, 'erst acht Stücke ergeben einen Code');
      SendTimecode(T, 1, 2, 3, 4, F, 1000, 40);
      // Zeit vergeht gleichmäßig weiter: nach 100 ms genau 100 ms später
      Assert.AreEqual(3723000 + 4000 / FrameRates[F] + 400, T.Position(1400), 1);
      Assert.IsTrue(T.Format = F);
      Assert.IsTrue(T.Running(1400));
      Assert.IsFalse(T.Running(1700));
    finally
      T.Free;
    end;
  end;
end;

procedure TClockTests.TimecodeMitAusgelassenenBildern;
var
  T: TTimecode;
begin
  T := TTimecode.Create;
  try
    // Über den Minutenwechsel 00:00:59 -> 00:01:00;02 hinweg
    SendTimecode(T, 0, 0, 59, 0, tf30Drop, 0, 240);
    Assert.AreEqual(1770 * 1001 / 30 + 2000, T.Position(2000), 2);
  finally
    T.Free;
  end;
end;

procedure TClockTests.TimecodeSpringt;
var
  T: TTimecode;
begin
  T := TTimecode.Create;
  try
    SendTimecode(T, 0, 0, 10, 0, tf25, 0, 80);
    SendTimecode(T, 0, 5, 0, 0, tf25, 800, 16);
    Assert.AreEqual(300150.0, T.Position(950), 5, 'sofort an der neuen Stelle');
    T.QuarterFrame($30, 960); // Lücke
    T.QuarterFrame($20, 970); // rückwärts
    Assert.AreEqual(300170.0, T.Position(970), 5, 'läuft kurz von selbst weiter');
  finally
    T.Free;
  end;
end;

procedure TClockTests.VollerCodeImStand;
var
  T: TTimecode;
begin
  T := TTimecode.Create;
  try
    Assert.IsTrue(T.SysEx([$F0, $7F, $7F, 1, 1, $20 or 1, 2, 3, 5, $F7], 50));
    Assert.AreEqual(3723200.0, T.Position(60), 0.1);
    Assert.IsFalse(T.Running(60));
    Assert.IsFalse(T.SysEx([$F0, $43, $7F, 1, 1, $20, 0, 0, 0, $F7], 50));
    Assert.IsFalse(T.SysEx([$F0], 50));
  finally
    T.Free;
  end;
end;

procedure TClockTests.UhrFolgtSoundkarte;
var
  C: TShowClock;
  I: Integer;
  Last, P: Double;
begin
  C := TShowClock.Create;
  try
    C.HasAudio := True;
    C.Seek(1000, 0);
    C.Play(0);
    // Die Soundkarte läuft ein halbes Promille zu schnell und die Messung zittert
    Last := 0;
    for I := 1 to 2000 do
    begin
      C.AudioAt(C.State(I * 10).Generation, 1000 + I * 10 * 1.0005 + Random * 2 - 1, I * 10);
      P := C.Position(I * 10);
      Assert.IsTrue(P >= Last, 'läuft nie rückwärts');
      Last := P;
    end;
    Assert.AreEqual(1000 + 20000 * 1.0005, Last, 1.5);
    C.AudioAt(-5, 0, 20000); // Nachzügler von vor einem Sprung
    Assert.AreEqual(Last, C.Position(20000), 0.01);
  finally
    C.Free;
  end;
end;

procedure TClockTests.UhrWartetAufMusik;
var
  C: TShowClock;
begin
  C := TShowClock.Create;
  try
    C.HasAudio := True;
    C.Seek(500, 0);
    C.Play(0);
    Assert.AreEqual(500.0, C.Position(400), 0.01, 'steht, bis der erste Ton kommt');
    C.AudioMissing(C.State(400).Generation, 400);
    Assert.AreEqual(600.0, C.Position(500), 0.01, 'ohne Soundkarte geht es allein weiter');
    C.Pause(500);
    Assert.AreEqual(600.0, C.Position(9000), 0.01);
    C.Play(9000);
    Assert.AreEqual(600.0, C.Position(9500), 0.01);
    Assert.AreEqual(600.0, C.Position(19001), 0.01, 'hängende Soundkarte hält die Show nicht ewig auf');
    Assert.AreEqual(700.0, C.Position(19101), 0.01);
  finally
    C.Free;
  end;
end;

procedure TClockTests.UhrWiederholt;
var
  C: TShowClock;
begin
  C := TShowClock.Create;
  try
    C.SetLoop(True, 1000, 3000, 0);
    C.Play(0);
    Assert.AreEqual(2900.0, C.Position(2900), 0.01);
    Assert.AreEqual(1100.0, C.Position(3100), 0.01);
    Assert.AreEqual(1100.0, C.Position(7100), 0.01);
    C.SetLoop(False, 0, 0, 7100);
    Assert.AreEqual(4100.0, C.Position(10100), 0.01, 'läuft nach dem Ausschalten geradeaus weiter');
    C.SetLoop(True, 1000, 3000, 10100);
    Assert.AreEqual(5100.0, C.Position(11100), 0.01, 'hinter der Wiederholung wird nicht zurückgesprungen');
  finally
    C.Free;
  end;
end;

{ TMediaTests }

procedure TMediaTests.Setup;
begin
  FFolder := TPath.Combine(TPath.GetTempPath, 'pcdmedia' + NewId);
  TDirectory.CreateDirectory(FFolder);
end;

procedure TMediaTests.TearDown;
begin
  TDirectory.Delete(FFolder, True);
end;

function TMediaTests.Wave(const Name: string; Seconds: Double; Rate, Channels: Integer;
  const Signal: TFunc<Double, Double>): string;
var
  M: TMemoryStream;
  N, I, K: Integer;
  V: SmallInt;

  procedure Tag(const S: AnsiString);
  begin
    M.WriteBuffer(S[1], Length(S));
  end;

  procedure Int(Value: Integer; Size: Integer = 4);
  begin
    M.WriteBuffer(Value, Size);
  end;

begin
  Result := TPath.Combine(FFolder, Name);
  N := Round(Seconds * Rate);
  M := TMemoryStream.Create;
  try
    Tag('RIFF');
    Int(36 + N * Channels * 2);
    Tag('WAVEfmt ');
    Int(16);
    Int(1, 2);
    Int(Channels, 2);
    Int(Rate);
    Int(Rate * Channels * 2);
    Int(Channels * 2, 2);
    Int(16, 2);
    Tag('data');
    Int(N * Channels * 2);
    for I := 0 to N - 1 do
    begin
      V := Round(EnsureRange(Signal(I / Rate), -1, 1) * 32767);
      for K := 1 to Channels do
        M.WriteBuffer(V, 2);
    end;
    M.SaveToFile(Result);
  finally
    M.Free;
  end;
end;

function Tone(Hz: Double; Level: Double = 0.5): TFunc<Double, Double>;
begin
  Result :=
    function(T: Double): Double
    begin
      Result := Sin(2 * Pi * Hz * T) * Level;
    end;
end;

/// Zeit als Signal: jede Millisekunde hat einen eigenen Wert (bis 30 s)
function Ramp: TFunc<Double, Double>;
begin
  Result :=
    function(T: Double): Double
    begin
      Result := Floor(T * 1000 + 1E-6) / 32767;
    end;
end;

procedure TMediaTests.WavLesen;
var
  D: IAudioData;
  I: Integer;
begin
  D := TAudioData.Create(Wave('a.wav', 45, 48000, 2, Ramp()));
  Assert.IsTrue(D.Data.WaitReady(20000), D.Data.Error);
  Assert.AreEqual(45000.0, D.Data.DurationMs, 1);
  for I in [0, 5, 20479, 20480, 20481, 29999] do // auch über die Blockgrenze hinweg
    Assert.AreEqual<Integer>(I, D.Data.Sample(Int64(I) * 48 + 20).L);
  Assert.AreEqual<Integer>(0, D.Data.Sample(-1).L);
  Assert.AreEqual<Integer>(0, D.Data.Sample(D.Data.Frames).R);
end;

procedure TMediaTests.UmrechnenAufAbtastrate;
var
  D: IAudioData;
  I, Crossings: Integer;
begin
  D := TAudioData.Create(Wave('b.wav', 3, 44100, 1, Tone(1000)));
  Assert.IsTrue(D.Data.WaitReady(20000), D.Data.Error);
  Assert.AreEqual(3000.0, D.Data.DurationMs, 30);
  Crossings := 0;
  for I := 48000 to 95999 do
    Inc(Crossings, Ord((D.Data.Sample(I).L < 0) and (D.Data.Sample(I + 1).R >= 0)));
  Assert.AreEqual(1000, Crossings, 2, 'Tonhöhe stimmt nach dem Umrechnen');
end;

procedure TMediaTests.Mp3Lesen;
var
  D: IAudioData;
  Name: string;
  I, First: Integer;
begin
  Name := TPath.Combine(ExtractFilePath(ParamStr(0)), '..\tests\data\klick.mp3');
  Assert.IsTrue(FileExists(Name), 'Testdatei fehlt');
  D := TAudioData.Create(Name);
  Assert.IsTrue(D.Data.WaitReady(20000), D.Data.Error);
  // Stille mit einem Tonstoß bei einer Sekunde
  First := -1;
  for I := 0 to D.Data.Frames - 1 do
    if Abs(D.Data.Sample(I).L) > 3000 then
    begin
      First := I;
      Break;
    end;
  Assert.AreEqual(1000.0, First / 48, 60);
end;

procedure TMediaTests.KaputteDatei;
var
  D: IAudioData;
  L: TAudioLibrary;
begin
  TFile.WriteAllText(TPath.Combine(FFolder, 'kaputt.mp3'), 'kein Ton');
  D := TAudioData.Create(TPath.Combine(FFolder, 'kaputt.mp3'));
  Assert.IsFalse(D.Data.WaitReady(20000));
  Assert.IsTrue(D.Data.State = asFailed);
  Assert.AreNotEqual('', D.Data.Error);
  L := TAudioLibrary.Create;
  try
    Assert.IsNull(L.Get(TPath.Combine(FFolder, 'fehlt.mp3')));
  finally
    L.Free;
  end;
end;

procedure TMediaTests.WellenformZeigtLautstaerke;
var
  D: IAudioData;
begin
  D := TAudioData.Create(Wave('c.wav', 2, 48000, 2,
    function(T: Double): Double
    begin
      Result := IfThen(T < 1, 0, Sin(T * 2 * Pi * 500) * 0.5);
    end));
  Assert.IsTrue(D.Data.WaitReady(20000), D.Data.Error);
  Assert.AreEqual(200, D.Data.PeakCount);
  Assert.AreEqual<Integer>(0, D.Data.Peak(50).High);
  Assert.AreEqual(64, Integer(D.Data.Peak(150).High), 2);
  Assert.AreEqual(-64, Integer(D.Data.Peak(150).Low), 2);
  Assert.AreEqual(45, Integer(D.Data.Peak(150).Loud), 2);
end;

type
  /// Fängt auf, was ein stiller Player ausgibt
  TCapture = class
  public
    Clock: TShowClock;
    Player: TAudioPlayer;
    Lock: TCriticalSection;
    Samples: TList<Single>;
    RightValue: Double; // zuletzt gemischter rechter Wert
    constructor Create(const Parts: TArray<TAudioPart>);
    destructor Destroy; override;
    procedure WaitFor(Count: Integer);
    /// Wert in Einheiten der Datei
    function Value(Index: Integer): Double;
  end;

constructor TCapture.Create(const Parts: TArray<TAudioPart>);
begin
  inherited Create;
  Clock := TShowClock.Create;
  Clock.HasAudio := True;
  Lock := TCriticalSection.Create;
  Samples := TList<Single>.Create;
  Player := TAudioPlayer.Create(Clock, SilentDevice);
  Player.OnMixed :=
    procedure(P: PStereoFloat; Count: Integer)
    var
      I: Integer;
    begin
      Lock.Enter;
      try
        for I := 1 to Count do
        begin
          Samples.Add(P.L);
          RightValue := P.R * 32768;
          Inc(P);
        end;
      finally
        Lock.Leave;
      end;
    end;
  Player.SetParts(Parts);
end;

destructor TCapture.Destroy;
begin
  Player.Free;
  Clock.Free;
  Samples.Free;
  Lock.Free;
  inherited;
end;

procedure TCapture.WaitFor(Count: Integer);
var
  T, N: Integer;
begin
  for T := 1 to 1000 do
  begin
    Lock.Enter;
    N := Samples.Count;
    Lock.Leave;
    if N >= Count then
      Exit;
    Sleep(5);
  end;
  Assert.Fail('Der Player gibt nichts aus');
end;

function TCapture.Value(Index: Integer): Double;
begin
  Lock.Enter;
  try
    Result := Samples[Index] * 32768;
  finally
    Lock.Leave;
  end;
end;

function Part(const D: IAudioData; Start, Len: Double): TAudioPart;
begin
  Result := Default(TAudioPart);
  Result.Data := D;
  Result.StartMs := Start;
  Result.LengthMs := Len;
  Result.Volume := 1;
end;

procedure TMediaTests.MischenMitBlenden;
var
  D: IAudioData;
  C: TCapture;
  A, B: TAudioPart;
begin
  D := TAudioData.Create(Wave('d.wav', 1, 48000, 2,
    function(T: Double): Double
    begin
      Result := 0.25;
    end));
  A := Part(D, 100, 400);
  A.FadeInMs := 100;
  A.FadeOutMs := 100;
  B := Part(D, 300, 100);
  B.Volume := 0.5;
  C := TCapture.Create([A, B]);
  try
    C.Clock.Play(NowMs);
    C.WaitFor(30000);
    Assert.AreEqual(0.0, C.Value(50 * 48), 1);
    Assert.AreEqual(8192 * Sin(Pi / 4), C.Value(150 * 48), 20, 'halb eingeblendet');
    Assert.AreEqual(8192.0, C.Value(250 * 48), 2);
    Assert.AreEqual(12288.0, C.Value(350 * 48), 3, 'beide zusammen');
    Assert.AreEqual(8192 * Sin(Pi / 4), C.Value(450 * 48), 20, 'halb ausgeblendet');
    Assert.AreEqual(0.0, C.Value(501 * 48), 1);
  finally
    C.Free;
  end;
end;

procedure TMediaTests.Panorama;
var
  D: IAudioData;
  C: TCapture;
  Pan, Left, Right: Double;
  P: TAudioPart;
begin
  D := TAudioData.Create(Wave('p.wav', 1, 48000, 2,
    function(T: Double): Double
    begin
      Result := 0.25;
    end));
  for Pan in TArray<Double>.Create(-1, -0.5, 0, 0.25, 1) do
  begin
    P := Part(D, 0, 1000);
    P.Pan := Pan;
    Left := 8192 * Min(1, 1 - Pan);
    Right := 8192 * Min(1, 1 + Pan);
    C := TCapture.Create([P]);
    try
      C.Clock.Play(NowMs);
      C.WaitFor(5000);
      Assert.AreEqual(Left, C.Value(3000), 2, Format('links bei %.2f', [Pan]));
      Assert.AreEqual(Right, C.RightValue, 2, Format('rechts bei %.2f', [Pan]));
    finally
      C.Free;
    end;
  end;
end;

procedure TMediaTests.PegelFolgtOhneKnacken;
var
  D: IAudioData;
  C: TCapture;
  I, N: Integer;
  Jump: Double;
begin
  D := TAudioData.Create(Wave('q.wav', 2, 48000, 2,
    function(T: Double): Double
    begin
      Result := 0.5;
    end));
  C := TCapture.Create([Part(D, 0, 2000)]);
  try
    C.Clock.Play(NowMs);
    C.WaitFor(4000);
    Assert.AreEqual(16384.0, C.Value(3000), 2);
    C.Player.Level := 0.25;
    C.Lock.Enter;
    N := C.Samples.Count;
    C.Lock.Leave;
    C.WaitFor(N + 12000);
    Assert.AreEqual(4096.0, C.Value(N + 11000), 2, 'neuer Pegel');
    Jump := 0;
    for I := 1 to N + 11000 do
      Jump := Max(Jump, Abs(C.Value(I) - C.Value(I - 1)));
    Assert.IsTrue(Jump < 40, Format('größter Sprung %.1f', [Jump]));
  finally
    C.Free;
  end;
end;

procedure TMediaTests.SpringenStimmtAufDieMillisekunde;
var
  D: IAudioData;
  C: TCapture;
  P: TAudioPart;
  N: Integer;
begin
  D := TAudioData.Create(Wave('e.wav', 25, 48000, 2, Ramp()));
  P := Part(D, 1000, 20000);
  P.OffsetMs := 500;
  C := TCapture.Create([P]);
  try
    C.Clock.Seek(12345, NowMs);
    C.Clock.Play(NowMs);
    C.WaitFor(5000);
    Assert.AreEqual(11845.0, C.Value(10), 0.6);
    Assert.AreEqual(11895.0, C.Value(50 * 48 + 10), 0.6);
    C.Clock.Seek(2000, NowMs);
    C.Player.Wake;
    Sleep(60);
    C.Lock.Enter;
    N := C.Samples.Count;
    while (N > 1) and (Abs(C.Samples[N - 1] * 32768 - C.Samples[N - 2] * 32768) < 5) do
      Dec(N);
    C.Lock.Leave;
    Assert.AreEqual(1500.0, C.Value(N - 1), 0.6, 'erster Wert nach dem Sprung');
  finally
    C.Free;
  end;
end;

procedure TMediaTests.MusikStelltDieUhr;
var
  C: TCapture;
  D: IAudioData;
  Start: Double;
begin
  D := TAudioData.Create(Wave('f.wav', 5, 48000, 2, Ramp()));
  C := TCapture.Create([Part(D, 0, 5000)]);
  try
    Start := NowMs;
    C.Clock.Play(Start);
    Sleep(500);
    Assert.AreEqual(NowMs - Start, C.Clock.Position(NowMs), 60, 'Uhr läuft mit der Ausgabe');
    Assert.IsTrue(C.Clock.Position(NowMs) > 300);
    C.Player.FadeOut(50);
    Sleep(200);
    Assert.IsTrue(C.Player.Done, 'nach dem Ausblenden fertig');
  finally
    C.Free;
  end;
end;

procedure TMediaTests.WiederholungOhneLuecke;
var
  D: IAudioData;
  C: TCapture;
begin
  D := TAudioData.Create(Wave('g.wav', 3, 48000, 2, Ramp()));
  C := TCapture.Create([Part(D, 0, 3000)]);
  try
    C.Clock.SetLoop(True, 1000, 1200, 0);
    C.Clock.Seek(1000, NowMs);
    C.Clock.Play(NowMs);
    C.WaitFor(500 * 48);
    Assert.AreEqual(1199.0, C.Value(200 * 48 - 1), 0.6, 'letzter Wert vor dem Rücksprung');
    Assert.AreEqual(1000.0, C.Value(200 * 48), 0.6, 'unmittelbar danach der Anfang');
    Assert.AreEqual(1050.0, C.Value(450 * 48), 0.6, 'nach dem zweiten Rücksprung');
  finally
    C.Free;
  end;
end;

procedure TMediaTests.MusikFolgtTimecode;
var
  D: IAudioData;
  C: TCapture;
  T: TTimecode;
  Start, Now, Next: Double;
  I, Piece, V, F, S: Integer;
begin
  D := TAudioData.Create(Wave('h.wav', 10, 48000, 2, Ramp()));
  T := TTimecode.Create;
  C := TCapture.Create([Part(D, 0, 10000)]);
  try
    C.Clock.Follow(T, 0);
    C.Clock.Play(NowMs);
    Sleep(50);
    Assert.AreEqual<Integer>(0, C.Samples.Count, 'ohne Timecode kein Ton');
    // Eine Sekunde Timecode in Echtzeit, beginnend bei zwei Sekunden
    Start := NowMs;
    I := 0;
    F := 0;
    S := 2;
    while I < 100 do
    begin
      Now := NowMs;
      Next := Start + I * 10;
      if Now < Next then
      begin
        Sleep(1);
        Continue;
      end;
      Piece := I and 7;
      case Piece of
        0: V := F and $F;
        1: V := F shr 4;
        2: V := S;
        7: V := 2;
      else
        V := 0;
      end;
      T.QuarterFrame(Piece shl 4 or V, Next);
      Inc(I);
      if Piece = 7 then
      begin
        Inc(F, 2);
        if F >= 25 then
        begin
          Dec(F, 25);
          Inc(S);
        end;
      end;
    end;
    Assert.AreEqual(3000.0, T.Position(Start + 1000), 5);
    C.Lock.Enter;
    try
      Assert.IsTrue(C.Samples.Count > 10000, 'Musik läuft');
      Assert.IsTrue((C.Samples[0] * 32768 > 2050) and (C.Samples[0] * 32768 < 2300), 'an der Stelle des Timecodes');
    finally
      C.Lock.Leave;
    end;
    Sleep(300);
    I := C.Samples.Count;
    Sleep(50);
    Assert.AreEqual<Integer>(I, C.Samples.Count, 'Timecode steht, Musik auch');
  finally
    C.Free;
    T.Free;
  end;
end;

procedure TMediaTests.TaktErkennen;
var
  D: IAudioData;
  Tempo, Bpm, Offset: Double;

  function Music(Tempo, First: Double): TFunc<Double, Double>;
  begin
    // Bassschlag auf jedem Schlag, leises Zischen auf den Achteln, Dauerton darunter
    Result :=
      function(T: Double): Double
      var
        P, H: Double;
      begin
        Result := 0.05 * Sin(2 * Pi * 330 * T);
        if T < First then
          Exit;
        P := (T - First) * Tempo / 60;
        H := Frac(P) * 60 / Tempo;
        Result := Result + 0.6 * Exp(-H * 18) * Sin(2 * Pi * 60 * H);
        H := Frac(P * 2) * 30 / Tempo;
        Result := Result + 0.1 * Exp(-H * 60) * (Random - 0.5);
      end;
  end;

begin
  for Tempo in [92.0, 120.0, 127.5, 174.0] do
  begin
    D := TAudioData.Create(Wave(Format('t%.0f.wav', [Tempo]), 30, 24000, 1, Music(Tempo, 0.35)));
    Assert.IsTrue(D.Data.WaitReady(20000), D.Data.Error);
    Assert.IsTrue(DetectBeat(D.Data, Bpm, Offset));
    if (Tempo > 150) and (Bpm < 100) then
      Bpm := Bpm * 2; // halbes Tempo ist bei schnellen Stücken ebenso richtig
    Assert.AreEqual(Tempo, Bpm, 0.15);
    Offset := Offset - 350;
    Offset := Offset - Round(Offset * Tempo / 60000) * 60000 / Tempo;
    Assert.AreEqual(0.0, Offset, 25, 'erster Schlag bei ' + Tempo.ToString);
  end;
end;

procedure TMediaTests.StilleHatKeinenTakt;
var
  D: IAudioData;
  Bpm, Offset: Double;
begin
  D := TAudioData.Create(Wave('s.wav', 6, 24000, 1,
    function(T: Double): Double
    begin
      Result := 0;
    end));
  Assert.IsTrue(D.Data.WaitReady(20000));
  Assert.IsFalse(DetectBeat(D.Data, Bpm, Offset));
end;

procedure TMediaTests.VerschobeneDateiFinden;
begin
  TDirectory.CreateDirectory(TPath.Combine(FFolder, 'Musik'));
  TFile.WriteAllText(TPath.Combine(FFolder, 'Musik\lied.mp3'), 'x');
  Assert.AreEqual(TPath.Combine(FFolder, 'Musik\lied.mp3'), ResolveAudioFile('D:\Alt\Show\Musik\lied.mp3', FFolder));
  Assert.AreEqual('', ResolveAudioFile('D:\Alt\Show\Musik\anderes.mp3', FFolder));
  Assert.AreEqual('', ResolveAudioFile('D:\Alt\lied.mp3', ''));
  Assert.IsTrue(IsAudioFile('A.MP3'));
  Assert.IsFalse(IsAudioFile('a.pcd6'));
end;

procedure TMediaTests.ZeitleisteMitMusik;
var
  E: TPCDEngine;
  T: TTimeline;
  C: TClip;
  Start: Double;
begin
  E := TPCDEngine.Create;
  try
    E.AudioDevice := SilentDevice;
    T := TTimeline.Create;
    T.Name := 'Lied';
    T.Tracks := [TTrack.Create('Musik', True)];
    C := TClip.Create(0, 600);
    C.FileName := Wave('z.wav', 1, 48000, 2, Tone(200));
    T.AddClip(0, C);
    T.ReleaseMs := 100;
    E.Project.AddItem(T);
    E.Start;
    E.StartItem(T.Id);
    Start := NowMs;
    while E.IsActive(T.Id) and (NowMs - Start < 5000) do
    begin
      E.Update;
      Sleep(5);
    end;
    Assert.AreEqual(620.0, NowMs - Start, 150, 'endet mit der Musik');
    E.StartItem(T.Id);
    Sleep(100);
    E.StopAll(0);
    E.StartItem(T.Id); // während die Musik noch ausblendet
    Sleep(200);
    Assert.IsTrue(E.TimelinePosition(T.Id) > 50);
    E.NewProject;
    Assert.IsFalse(E.IsActive(T.Id));
  finally
    E.Free;
  end;
end;

initialization
  TDUnitX.RegisterTestFixture(TTimelineTests);
  TDUnitX.RegisterTestFixture(TRecordTests);
  TDUnitX.RegisterTestFixture(TAudioSceneTests);
  TDUnitX.RegisterTestFixture(TClockTests);
  TDUnitX.RegisterTestFixture(TMediaTests);

end.
