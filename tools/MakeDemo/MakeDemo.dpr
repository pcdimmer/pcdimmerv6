program MakeDemo;

{ Erzeugt das Beispielprojekt examples\Kleine Bühne.pcd6 über dieselbe
  Steuerklasse wie die Oberfläche.  Aufruf: MakeDemo <Zieldatei> <Geräteordner> [<Sprache> <Texttabelle>] }

{$APPTYPE CONSOLE}

uses
  System.SysUtils, PCD.Lang, System.IOUtils, PCD.Types, PCD.Items, PCD.FixtureType, PCD.Project, PCD.Color, PCD.Flow, App.Controller;

var
  C: TController;

function Add(const Key, Name: string; Count: Integer; Y, X, Spacing: Double): TArray<string>;
var
  T: TFixtureType;
  O: TAddFixtureOptions;
  I: Integer;
  F: TFixture;
begin
  Result := nil;
  O.Count := Count;
  O.Name := Name;
  O.CreateGroup := True;
  for T in C.DeviceLibrary.Types do
    if T.Key = Key then
    begin
      C.Engine.Project.FindFreeAddress(T.Footprint * Count, O.Universe, O.Address);
      C.AddFixtures(T, O);
      Break;
    end;
  I := 0;
  for F in C.SelectedFixtures do
  begin
    F.X := X + I * Spacing;
    F.Y := Y;
    Result := Result + [F.Id];
    Inc(I);
  end;
  if Result = nil then
    raise Exception.Create('Gerät fehlt: ' + Key);
end;

procedure Scene(const Name, Category: string; FadeMs: Integer);
begin
  with C.CreateScene(Name, FadeMs) do
  begin
    ReleaseMs := FadeMs;
  end;
  C.Engine.Project.Scenes.Last.Category := Category;
  C.Engine.Kernel.ClearDirect(0);
end;

procedure Color(const Ids: TArray<string>; RGB: Integer; Dimmer: Double = 1);
begin
  C.Select(Ids);
  C.SetColor(TRGB.FromInt(RGB));
  C.SetAttribute('dimmer', Dimmer);
end;

/// Lauflichter, Bewegungen, Cueliste und Kontrollpanel
procedure Flows(const Back, Bar, Heads: TArray<string>);
var
  O: TChaserOptions;
  E: TEffect;
  N: TNodeSet;
  L: TCueList;
  T: TTimeline;
  P: TPanelPage;
  Chaser, Circle, Wave, Nodes: string;
  Column, Row: Integer;

  function Id(const Name: string): string;
  var
    I: TShowItem;
  begin
    for I in C.Engine.Project.AllItems do
      if I.Name = Name then
        Exit(I.Id);
    raise Exception.Create('Fehlt: ' + Name);
  end;

  procedure Cue(const Name, Comment: string; const Items: TArray<string>; FadeMs, FollowMs: Integer);
  var
    Q: TCue;
  begin
    Q := TCue.Create(Name);
    Q.Comment := Comment;
    Q.ItemIds := Items;
    Q.FadeMs := FadeMs;
    Q.FollowMs := FollowMs;
    L.Cues := L.Cues + [Q];
  end;

  /// Zeiten in Sekunden
  procedure Clip(Track: Integer; const Item: string; Start, Length, FadeIn, FadeOut: Double);
  var
    K: TClip;
  begin
    K := TClip.Create(Round(Start * 1000), Round(Length * 1000));
    K.ItemId := Item;
    K.FadeInMs := Round(FadeIn * 1000);
    K.FadeOutMs := Round(FadeOut * 1000);
    T.AddClip(Track, K);
  end;

  procedure Key(Action: TPanelAction; const Item: string; Color: Integer = -1; const Title: string = '');
  var
    B: TPanelButton;
  begin
    B.Column := Column;
    B.Row := Row;
    B.Action := Action;
    B.ItemId := Item;
    B.Title := Title;
    B.Color := Color;
    P.SetButton(B);
    Inc(Column);
    if Column = P.Columns then
    begin
      Column := 0;
      Inc(Row);
    end;
  end;

begin
  O := Default(TChaserOptions);
  O.FixtureIds := Back;
  O.Pattern := cpPingPong;
  O.Colors := [$FF0000, $FF8000, $FFFF00];
  O.Background := -1;
  O.Width := 1;
  O.FadeMs := 200;
  O.HoldMs := 150;
  Chaser := C.CreateChaser(Tr('Lauflicht warm'), O);

  C.Select(Heads);
  E := TEffect(C.CreateItem(ikEffect));
  E.Name := Tr('Kreisen');
  E.Wings := True;
  E.CycleMs := 6000;
  Circle := E.Id;

  C.Select(Bar);
  E := TEffect(C.CreateItem(ikEffect));
  E.Name := Tr('Regenbogenwelle');
  E.CycleMs := 5000;
  Wave := E.Id;

  C.Select([]);
  N := TNodeSet(C.CreateItem(ikNodes));
  N.Name := Tr('Feuer und Eis');
  Nodes := N.Id;

  L := TCueList(C.CreateItem(ikCueList));
  L.Name := Tr('Vorstellung');
  Cue(Tr('Einlass'), Tr('Saal öffnet'), [Id(Tr('Abendstimmung'))], -1, -1);
  Cue(Tr('Begrüßung'), Tr('Moderation tritt auf'), [Id(Tr('Bühne hell')), Id(Tr('Spots auf Sänger'))], 2000, -1);
  Cue(Tr('Erstes Lied'), Tr('nach dem Applaus'), [Nodes, Id(Tr('Spots auf Sänger')), Circle], 3000, -1);
  Cue(Tr('Refrain'), Tr('auf den Einsatz'), [Chaser, Wave, Id(Tr('Spots auf Sänger')), Circle], 300, -1);
  Cue(Tr('Schlussbild'), '', [Id(Tr('Regenbogen')), Id(Tr('Pixelbar Verlauf'))], 1000, 8000);
  Cue(Tr('Dunkel'), Tr('Vorhang'), nil, 3000, -1);

  // Zeitleiste: 32 Sekunden im Takt von 120 BPM, Musik fügt jeder selbst hinzu
  T := TTimeline(C.CreateItem(ikTimeline));
  T.Name := Tr('Lichtshow im Takt');
  T.Bpm := 120;
  T.Tracks[0].Name := Tr('Effekte');
  T.Tracks[1].Name := Tr('Grundlicht');
  Clip(1, Id(Tr('Abendstimmung')), 0, 8, 4, 0);
  Clip(1, Id(Tr('Regenbogen')), 8, 8, 1, 0);
  Clip(1, Id(Tr('Bühne hell')), 16, 8, 2, 0);
  Clip(1, Id(Tr('Abendstimmung')), 24, 8, 2, 4);
  Clip(0, Wave, 4, 8, 2, 2);
  Clip(0, Id(Tr('Spots auf Sänger')), 12, 4, 0.5, 0.5);
  Clip(0, Chaser, 16, 8, 0, 1);
  T.SetMarker(8000, Tr('Strophe'));
  T.SetMarker(16000, Tr('Refrain'));

  P := C.Engine.Project.FindPanel(C.AddPanelPage(Tr('Band')));
  Column := 0;
  Row := 0;
  Key(paToggle, Id(Tr('Abendstimmung')), $2040FF);
  Key(paToggle, Id(Tr('Bühne hell')), $FFC58A);
  Key(paToggle, Id(Tr('Regenbogen')));
  Key(paToggle, Id(Tr('Spots auf Sänger')), $FFFF00);
  Key(paStopAll, '');
  Key(paToggle, Chaser, $FF6000);
  Key(paToggle, Wave);
  Key(paToggle, Circle);
  Key(paToggle, Nodes);
  Key(paTap, '');
  Key(paFlash, Id(Tr('Bühne hell')), $FFFFFF, Tr('Blitz'));
  Key(paSolo, Id(Tr('Spots auf Sänger')), $FFFF00, Tr('Nur Spots'));
  Key(paFader, Id(Tr('Pixelbar Verlauf')), -1, Tr('Pixelbar'));
  Key(paMaster, '');
  Key(paBlackout, '');
  Key(paBack, L.Id);
  Key(paGo, L.Id, $30A040);
end;

var
  Back, Front, Bar, Heads: TArray<string>;
  I: Integer;
begin
  C := TController.Create;
  try
    try
      if ParamCount > 3 then
        SetLanguage(ParamStr(3), TFile.ReadAllText(ParamStr(4), TEncoding.UTF8));
      C.DeviceLibrary.Load([ParamStr(2)], C.Messages);
      Back := Add('Lightmaxx_LEDPar64', Tr('PAR hinten'), 6, 1, 1.5, 1.8);
      Bar := Add('Lightmaxx_Vector_PixelBAR_18x15W_RGBWA', Tr('Pixelbar'), 1, 2.6, 6, 0);
      Heads := Add('Ignition_Parsifal500', Tr('Moving Head'), 2, 3.8, 3, 6);
      Front := Add('Generic_RGBWScheinwerfer', Tr('PAR vorne'), 4, 7.2, 2.4, 2.4);
      Color(Back, $0030FF);
      Color(Front, $FF9A50, 0.5);
      Scene(Tr('Abendstimmung'), Tr('Grundlicht'), 3000);
      Color(Front, $FFC58A);
      Scene(Tr('Bühne hell'), Tr('Grundlicht'), 1500);
      for I := 0 to High(Back) do
        Color([Back[I]], Round(HsvToRgb(I / 6, 1, 1).R * 255) shl 16 or
          Round(HsvToRgb(I / 6, 1, 1).G * 255) shl 8 or Round(HsvToRgb(I / 6, 1, 1).B * 255));
      Scene(Tr('Regenbogen'), Tr('Effektlicht'), 500);
      Color(Bar, $FF0000);
      for I := 1 to 18 do
        C.Engine.SetAttribute(Bar[0], 'b@' + I.ToString, (I - 1) / 17);
      Scene(Tr('Pixelbar Verlauf'), Tr('Effektlicht'), 1000);
      Color(Heads, $FFFF00);
      C.SetAttribute('tilt', 0.68);
      C.Engine.SetAttribute(Heads[0], 'pan', 0.56);
      C.Engine.SetAttribute(Heads[1], 'pan', 0.44);
      Scene(Tr('Spots auf Sänger'), Tr('Moving Heads'), 1000);
      Flows(Back, Bar, Heads);
      C.Select([]);
      C.Engine.Project.Title := Tr('Kleine Bühne');
      C.Save(ParamStr(1));
      Writeln('Geschrieben: ', ParamStr(1), ', ', C.Engine.Project.Fixtures.Count, ' Geräte, ',
        C.Engine.Project.Scenes.Count, ' Szenen, ',
        C.Engine.Project.Flows.Count, ' Abläufe');
    except
      on E: Exception do
      begin
        Writeln(E.Message);
        ExitCode := 1;
      end;
    end;
  finally
    C.Free;
  end;
end.
