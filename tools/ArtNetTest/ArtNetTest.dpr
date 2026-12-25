program ArtNetTest;

{ Konsolenprogramm zum Test von Kernel und Art-Net-Ausgabe an echter Hardware.
  Aufruf ohne Parameter zeigt die Hilfe. }

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  Winapi.Windows,
  PCD.Types,
  PCD.FixtureType,
  PCD.Project,
  PCD.Kernel,
  PCD.Output,
  PCD.Output.ArtNet,
  PCD.Engine;

procedure ShowHelp;
begin
  Writeln('PC_DIMMER 6 - Art-Net-Test');
  Writeln;
  Writeln('  ArtNetTest suche [LokaleIP]');
  Writeln('      zeigt alle Art-Net-Geräte im Netz');
  Writeln;
  Writeln('  ArtNetTest <ZielIP> <Portadresse> <Gerätedatei> <Startadresse> [Anzahl] [LokaleIP]');
  Writeln('      blendet Farben, Dimmer und Pan/Tilt der Geräte langsam durch');
  Writeln('      Beispiel: ArtNetTest 192.168.1.50 0 Generic_RGBScheinwerfer.pcddevc 1 4');
end;

procedure Search(const LocalIP: string);
var
  N: TArtNetNode;
  Nodes: TArray<TArtNetNode>;
  P: Integer;
begin
  Writeln('Suche läuft ...');
  Nodes := DiscoverArtNet(LocalIP);
  if Nodes = nil then
    Writeln('Keine Geräte gefunden. Bei mehreren Netzwerkkarten die lokale IP angeben.');
  for N in Nodes do
  begin
    Writeln(N.IP, '  ', N.ShortName, '  (', N.LongName, ')');
    for P in N.Outputs do
      Writeln('    Ausgang mit Portadresse ', P);
  end;
end;

/// Wählt auf dem Farbrad den Eintrag, der der Farbe am nächsten kommt
procedure SetColorWheel(Engine: TPCDEngine; F: TFixture; R, G, B: Double);
var
  Wheel: TFixtureChannel;
  S: TFixtureRange;
  Distance, Best: Double;
  Value: Integer;
begin
  Wheel := F.FixtureType.FindKind(ckColorWheel1);
  if (Wheel = nil) or (R + G + B = 0) then
    Exit;
  Best := 1E9;
  Value := -1;
  for S in Wheel.Ranges do
    if S.Color >= 0 then
    begin
      Distance := Sqr((S.Color shr 16) / 255 - R) + Sqr(((S.Color shr 8) and $FF) / 255 - G) +
        Sqr((S.Color and $FF) / 255 - B);
      if Distance < Best then
      begin
        Best := Distance;
        Value := (S.ValueFrom + S.ValueTo) div 2;
      end;
    end;
  if Value >= 0 then
    Engine.SetAttribute(F.Id, Wheel.Key, ByteToValue(Value));
end;

procedure Run;
const
  Colors: array [0 .. 4] of record Name: string; R, G, B: Double end = (
    (Name: 'Rot'; R: 1; G: 0; B: 0), (Name: 'Grün'; R: 0; G: 1; B: 0),
    (Name: 'Blau'; R: 0; G: 0; B: 1), (Name: 'Weiß'; R: 1; G: 1; B: 1),
    (Name: 'Aus'; R: 0; G: 0; B: 0));
  FadeMs = 2000;
var
  Engine: TPCDEngine;
  T: TFixtureType;
  F: TFixture;
  O: TOutputConfig;
  R: TOutputRoute;
  M: TMessageList;
  I, C, Round, Start, Count: Integer;
  St: TOutputStatus;
  Level: Double;
begin
  Start := StrToInt(ParamStr(4));
  Count := StrToIntDef(ParamStr(5), 1);
  if not FileExists(ParamStr(3)) then
    raise EPCDError.Create('Gerätedatei nicht gefunden: ' + ParamStr(3));
  Engine := TPCDEngine.Create;
  M := TMessageList.Create;
  try
    T := Engine.Project.AddFixtureType(TFixtureType.CreateFromFile(ParamStr(3)));
    if (Start < 1) or (Count < 1) or (Start - 1 + Count * T.Footprint > UniverseSize) then
      raise EPCDError.Create('Die Geräte passen nicht in das Universum.');
    for I := 0 to Count - 1 do
      Engine.Project.AddFixture(T, Format('%s %d', [T.Name, I + 1]), 0, Start - 1 + I * T.Footprint);
    O := TOutputConfig.Create;
    O.Name := 'Test';
    O.Driver := 'artnet';
    O.Settings.Add('host', ParamStr(1));
    O.Settings.Add('localIp', ParamStr(6));
    R.Universe := 0;
    R.Port := StrToInt(ParamStr(2));
    O.Routes := [R];
    Engine.Project.Outputs.Add(O);
    Engine.OutputsChanged(M);
    if M.CountOf(msError) > 0 then
      raise EPCDError.Create(M.AsText);
    Engine.Start;
    Writeln(Count, ' x ', T.Vendor, ' ', T.Name, ' (', T.Footprint, ' Kanäle) ab Adresse ', Start);

    for Round := 0 to 1 do
      for C := 0 to High(Colors) do
      begin
        Level := Ord(C < High(Colors));
        for F in Engine.Project.Fixtures do
        begin
          if T.Has(ckDimmer) then
            Engine.SetAttribute(F.Id, 'dimmer', Level, FadeMs);
          Engine.SetAttribute(F.Id, 'r', Colors[C].R, FadeMs);
          Engine.SetAttribute(F.Id, 'g', Colors[C].G, FadeMs);
          Engine.SetAttribute(F.Id, 'b', Colors[C].B, FadeMs);
          SetColorWheel(Engine, F, Colors[C].R, Colors[C].G, Colors[C].B);
          Engine.SetAttribute(F.Id, 'pan', 0.4 + 0.2 * (C mod 2), FadeMs);
          Engine.SetAttribute(F.Id, 'tilt', 0.4 + 0.2 * Ord(C in [1, 2]), FadeMs);
        end;
        Sleep(FadeMs + 500);
        St := Engine.Outputs.Status(O.Id);
        Writeln(Format('%-5s  gesendet: %d Pakete  %s', [Colors[C].Name, St.PacketsSent, St.Message]));
      end;
    with Engine.Kernel.GetStats do
      Writeln(Format('Kernel: %d Schritte, größter Abstand %.1f ms', [TickCount, MaxIntervalMs]));
  finally
    M.Free;
    Engine.Free;
  end;
end;

begin
  SetConsoleOutputCP(CP_UTF8);
  SetTextCodePage(Output, CP_UTF8);
  try
    if SameText(ParamStr(1), 'suche') then
      Search(ParamStr(2))
    else if ParamCount >= 4 then
      Run
    else
      ShowHelp;
  except
    on E: Exception do
    begin
      Writeln('Fehler: ', E.Message);
      ExitCode := 1;
    end;
  end;
end.
