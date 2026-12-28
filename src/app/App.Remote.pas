unit App.Remote;

{ Verbindet die Fernbedienungen mit dem Programm: Webserver, MIDI-Geräte, X-Touch
  und Stream Deck. Alles, was dort ankommt, läuft über Post in den Hauptthread. }

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.SyncObjs, System.Generics.Collections,
  PCD.Types, PCD.Items, PCD.Project, App.Controller, App.Midi, App.Surface, App.Xctl, App.StreamDeck, App.Web,
  App.Api, App.Osc, PCD.Tools;

type
  TMidiMode = (mmOff, mmFree, mmDesk);

  /// Gilt für diesen Rechner, nicht für das Projekt
  TRemoteSettings = record
    WebEnabled: Boolean;
    WebPort: Integer;
    WebPin: string;
    XctlEnabled: Boolean;
    DeckEnabled: Boolean;
    DeckBrightness: Integer;
    { Externe Programme und KI }
    AiEnabled: Boolean;
    AiPort: Integer;
    AiKey: string;
    AiLevel: TApiLevel;
    AiStrobe: Boolean;
    AiNetwork: Boolean; // auch von anderen Rechnern im Heimnetz
    OscEnabled: Boolean;
    OscPort: Integer;
  end;

  TMidiLink = class
  public
    Device: TMidiDevice;
    Mode: TMidiMode;
    Port: TMidiPort;          // nil = nicht benutzt
    Surface: TControlSurface; // nur als Bedienpult
    destructor Destroy; override;
  end;

  TRemoteHub = class
  private type
    THeld = record
      Binding: TRemoteBinding;
      FixtureIds: TArray<string>;
    end;
    TRecent = record
      Value: Double;
      Time: UInt64;
    end;
  private
    FController: TController;
    FFileName: string; // leer = nichts speichern (Tests)
    FWnd: HWND;
    FQueue: TList<TProc>;
    FLock: TCriticalSection;
    FWeb: TWebServer;
    FApi: TApiServer;
    FOsc: TOscServer;
    FXctl: TXctlServer;
    FMidi: TObjectList<TMidiLink>;
    FDecks: TObjectList<TDeckDevice>;
    FHeld: TDictionary<string, THeld>;
    FRecent: TDictionary<string, TRecent>;
    FFeedback: TDictionary<string, Integer>;
    FNextSurface, FNextFeedback, FNextDeck, FRescanAt: UInt64;
    FLearn: TProc<string>;
    FActive: Boolean;
    procedure WndProc(var Msg: TMessage);
    procedure RunQueue;
    procedure MidiMessage(Port: TMidiPort; const Data: TBytes);
    procedure SurfaceNote(Note: Integer; Pressed: Boolean);
    procedure SendFeedback(Now: UInt64);
    procedure ScanMidi(Force: Boolean);
    procedure ScanDecks;
    procedure OpenMidi(L: TMidiLink);
    function Targets(const B: TRemoteBinding): TArray<TFixture>;
    function Current(const B: TRemoteBinding): Double;
    procedure SetValue(const Source: string; const B: TRemoteBinding; Value: Double);
    procedure Press(const Source: string; const B: TRemoteBinding);
    procedure Release(const Source: string);
  public
    Settings: TRemoteSettings;
    WebError, XctlError, AiError, OscError, LastError: string;
    constructor Create(Controller: TController);
    destructor Destroy; override;
    /// Startet, was in den Einstellungen eingeschaltet ist
    procedure Activate(const SettingsFile: string);
    procedure Load;
    procedure Save;
    procedure ApplyWeb;
    procedure ApplyAi;
    procedure ApplyOsc;
    procedure ApplyXctl;
    procedure ApplyDecks;
    procedure SetBrightness(Percent: Integer);
    procedure SetMidiMode(L: TMidiLink; Mode: TMidiMode);
    procedure Tick(Now: UInt64);
    procedure ProjectChanged;
    /// Aus jedem Thread: im Hauptthread ausführen
    procedure Post(const P: TProc);
    /// Ein Regler oder eine Taste wurde bewegt (0..1)
    procedure Input(const Source: string; Value: Double);
    /// Die nächste Bewegung wird gemeldet statt ausgeführt; nil bricht ab
    procedure Learn(const Done: TProc<string>);
    /// Aktueller Stand einer Zuordnung für LEDs und Motorregler
    function BindingState(const B: TRemoteBinding): Double;
    /// Adresse für den Browser
    function WebAddress(const IP: string): string;
    property Web: TWebServer read FWeb;
    property Api: TApiServer read FApi;
    property Osc: TOscServer read FOsc;
    property Xctl: TXctlServer read FXctl;
    property Midi: TObjectList<TMidiLink> read FMidi;
    property Decks: TObjectList<TDeckDevice> read FDecks;
  end;

/// Lesbarer Name einer Quelle, z. B. "Regler 7 (Kanal 1)"
function SourceTitle(const Source: string): string;

implementation

uses
  PCD.Lang, System.Math, System.StrUtils, System.IniFiles;

function SourceTitle(const Source: string): string;
var
  P: TArray<string>;
begin
  P := Source.Split([':']);
  if (Length(P) = 2) and (P[0] = 'pult') then
    Exit(Tr('Pult-Taste ') + P[1]);
  if Length(P) <> 4 then
    Exit(Source);
  if P[1] = 'note' then
    Result := Format(Tr('Taste %s'), [P[3]])
  else if P[1] = 'cc' then
    Result := Format(Tr('Regler %s'), [P[3]])
  else if P[1] = 'pitch' then
    Result := Tr('Motorregler')
  else
    Result := Format(Tr('Programm %s'), [P[3]]);
  Result := Result + Format(Tr(' (Kanal %s)'), [P[2]]);
end;

function IsButton(const Source: string): Boolean;
begin
  Result := Source.StartsWith('midi:note:') or Source.StartsWith('midi:program:') or Source.StartsWith('pult:');
end;

destructor TMidiLink.Destroy;
begin
  if Surface <> nil then
    Surface.ReleaseAll;
  Port.Free;
  Surface.Free;
  inherited;
end;

constructor TRemoteHub.Create(Controller: TController);
begin
  inherited Create;
  FController := Controller;
  FLock := TCriticalSection.Create;
  FQueue := TList<TProc>.Create;
  FMidi := TObjectList<TMidiLink>.Create(True);
  FDecks := TObjectList<TDeckDevice>.Create(True);
  FHeld := TDictionary<string, THeld>.Create;
  FRecent := TDictionary<string, TRecent>.Create;
  FFeedback := TDictionary<string, Integer>.Create;
  FWnd := AllocateHWnd(WndProc);
  FWeb := TWebServer.Create(Controller, Post);
  FApi := TApiServer.Create(Controller, Post);
  Load;
end;

destructor TRemoteHub.Destroy;
begin
  FApi.Free;
  FOsc.Free;
  FWeb.Free;
  FXctl.Free;
  FDecks.Free;
  FMidi.Free;
  if FWnd <> 0 then
    DeallocateHWnd(FWnd);
  FFeedback.Free;
  FRecent.Free;
  FHeld.Free;
  FQueue.Free;
  FLock.Free;
  inherited;
end;

{ --- Warteschlange --- }

procedure TRemoteHub.Post(const P: TProc);
var
  First: Boolean;
begin
  FLock.Enter;
  try
    First := FQueue.Count = 0;
    FQueue.Add(P);
  finally
    FLock.Leave;
  end;
  if First then
    PostMessage(FWnd, WM_APP, 0, 0);
end;

procedure TRemoteHub.RunQueue;
var
  L: TArray<TProc>;
  P: TProc;
begin
  FLock.Enter;
  try
    L := FQueue.ToArray;
    FQueue.Clear;
  finally
    FLock.Leave;
  end;
  for P in L do
    try
      P();
    except
      // Kein Meldungsfenster mitten in der Show
      on E: Exception do
        LastError := E.Message;
    end;
end;

procedure TRemoteHub.WndProc(var Msg: TMessage);
begin
  case Msg.Msg of
    WM_APP: RunQueue;
    WM_DEVICECHANGE:
      begin
        if FActive then
          FRescanAt := GetTickCount64 + 700; // Windows meldet mehrmals hintereinander
        Msg.Result := 1;
      end;
  else
    Msg.Result := DefWindowProc(FWnd, Msg.Msg, Msg.WParam, Msg.LParam);
  end;
end;

{ --- Einstellungen --- }

procedure TRemoteHub.Load;
var
  Ini: TIniFile;
begin
  Settings := Default(TRemoteSettings);
  Settings.WebPort := 8080;
  Settings.DeckBrightness := 70;
  Settings.AiPort := 8090;
  Settings.AiLevel := alProgram;
  Settings.OscPort := 8000;
  if FFileName <> '' then
  begin
    Ini := TIniFile.Create(FFileName);
    try
      Settings.WebEnabled := Ini.ReadBool('Web', 'Ein', False);
      Settings.WebPort := EnsureRange(Ini.ReadInteger('Web', 'Port', 8080), 1, 65535);
      Settings.WebPin := Ini.ReadString('Web', 'PIN', '');
      Settings.XctlEnabled := Ini.ReadBool('X-Touch', 'Ein', False);
      Settings.DeckEnabled := Ini.ReadBool('StreamDeck', 'Ein', False);
      Settings.DeckBrightness := EnsureRange(Ini.ReadInteger('StreamDeck', 'Helligkeit', 70), 5, 100);
      Settings.AiEnabled := Ini.ReadBool('KI', 'Ein', False);
      Settings.AiPort := EnsureRange(Ini.ReadInteger('KI', 'Port', 8090), 1, 65535);
      Settings.AiKey := Ini.ReadString('KI', 'Schluessel', '');
      Settings.AiLevel := TApiLevel(EnsureRange(Ini.ReadInteger('KI', 'Darf', Ord(alProgram)), 0, Ord(High(TApiLevel))));
      Settings.AiStrobe := Ini.ReadBool('KI', 'Strobe', False);
      Settings.AiNetwork := Ini.ReadBool('KI', 'Netzwerk', False);
      Settings.OscEnabled := Ini.ReadBool('OSC', 'Ein', False);
      Settings.OscPort := EnsureRange(Ini.ReadInteger('OSC', 'Port', 8000), 1, 65535);
    finally
      Ini.Free;
    end;
  end;
  if Length(Settings.WebPin) < 4 then
    Settings.WebPin := NewPin;
  if Length(Settings.AiKey) < 32 then
  begin
    Settings.AiKey := NewApiKey;
    // PCDimmerMcp liest den Schlüssel aus der Datei
    if Settings.AiEnabled then
      Save;
  end;
end;

procedure TRemoteHub.Save;
var
  Ini: TIniFile;
begin
  if FFileName = '' then
    Exit;
  Ini := TIniFile.Create(FFileName);
  try
    Ini.WriteBool('Web', 'Ein', Settings.WebEnabled);
    Ini.WriteInteger('Web', 'Port', Settings.WebPort);
    Ini.WriteString('Web', 'PIN', Settings.WebPin);
    Ini.WriteBool('X-Touch', 'Ein', Settings.XctlEnabled);
    Ini.WriteBool('StreamDeck', 'Ein', Settings.DeckEnabled);
    Ini.WriteInteger('StreamDeck', 'Helligkeit', Settings.DeckBrightness);
    Ini.WriteBool('KI', 'Ein', Settings.AiEnabled);
    Ini.WriteInteger('KI', 'Port', Settings.AiPort);
    Ini.WriteString('KI', 'Schluessel', Settings.AiKey);
    Ini.WriteInteger('KI', 'Darf', Ord(Settings.AiLevel));
    Ini.WriteBool('KI', 'Strobe', Settings.AiStrobe);
    Ini.WriteBool('KI', 'Netzwerk', Settings.AiNetwork);
    Ini.WriteBool('OSC', 'Ein', Settings.OscEnabled);
    Ini.WriteInteger('OSC', 'Port', Settings.OscPort);
  finally
    Ini.Free;
  end;
end;

procedure TRemoteHub.Activate(const SettingsFile: string);
begin
  FFileName := SettingsFile;
  Load;
  FActive := True;
  ApplyWeb;
  ApplyAi;
  ApplyOsc;
  ApplyXctl;
  ScanMidi(True);
  ApplyDecks;
end;

procedure TRemoteHub.ApplyWeb;
begin
  WebError := '';
  FWeb.Stop;
  if not Settings.WebEnabled then
    Exit;
  try
    FWeb.Start('', Settings.WebPort, Settings.WebPin);
  except
    on E: EPCDError do
      WebError := E.Message;
  end;
end;

procedure TRemoteHub.ApplyAi;
begin
  AiError := '';
  FApi.Stop;
  FApi.Api.Level := Settings.AiLevel;
  FApi.Api.AllowStrobe := Settings.AiStrobe;
  if not Settings.AiEnabled then
    Exit;
  try
    FApi.Start(IfThen(Settings.AiNetwork, '', '127.0.0.1'), Settings.AiPort, Settings.AiKey);
  except
    on E: EPCDError do
      AiError := E.Message;
  end;
end;

procedure TRemoteHub.ApplyOsc;
begin
  OscError := '';
  FreeAndNil(FOsc);
  if not Settings.OscEnabled then
    Exit;
  try
    FOsc := TOscServer.Create(FController, Post, Settings.OscPort);
  except
    on E: EPCDError do
      OscError := E.Message;
  end;
end;

procedure TRemoteHub.ApplyXctl;
begin
  XctlError := '';
  FreeAndNil(FXctl);
  if not Settings.XctlEnabled then
    Exit;
  try
    FXctl := TXctlServer.Create(FController, Post, SurfaceNote);
  except
    on E: EPCDError do
      XctlError := E.Message;
  end;
end;

procedure TRemoteHub.ApplyDecks;
begin
  if not Settings.DeckEnabled then
    FDecks.Clear
  else
    ScanDecks;
end;

procedure TRemoteHub.SetBrightness(Percent: Integer);
var
  D: TDeckDevice;
begin
  Settings.DeckBrightness := Percent;
  for D in FDecks do
    D.SetBrightness(Percent);
end;

function TRemoteHub.WebAddress(const IP: string): string;
begin
  Result := 'http://' + IP;
  if Settings.WebPort <> 80 then
    Result := Result + ':' + Settings.WebPort.ToString;
end;

{ --- Geräte suchen --- }

procedure TRemoteHub.OpenMidi(L: TMidiLink);
var
  Port: TMidiPort;
begin
  if L.Surface <> nil then
    L.Surface.ReleaseAll;
  FreeAndNil(L.Port);
  FreeAndNil(L.Surface);
  if L.Mode = mmOff then
    Exit;
  L.Port := TMidiPort.Create(L.Device.Name, L.Device.InIndex, L.Device.OutIndex, Post, MidiMessage,
    FController.Engine.Timecode);
  if L.Mode = mmDesk then
  begin
    Port := L.Port;
    L.Surface := TControlSurface.Create(FController, False,
      procedure(const Data: TBytes)
      begin
        Port.Send(Data);
      end);
    L.Surface.OnUnused := SurfaceNote;
  end;
end;

procedure TRemoteHub.SetMidiMode(L: TMidiLink; Mode: TMidiMode);
var
  Ini: TIniFile;
begin
  L.Mode := Mode;
  if FFileName <> '' then
  begin
    Ini := TIniFile.Create(FFileName);
    try
      Ini.WriteInteger('MIDI', L.Device.Name, Ord(Mode));
    finally
      Ini.Free;
    end;
  end;
  FFeedback.Clear;
  OpenMidi(L);
end;

procedure TRemoteHub.ScanMidi(Force: Boolean);
var
  Found: TArray<TMidiDevice>;
  D: TMidiDevice;
  L: TMidiLink;
  I: Integer;
  Same: Boolean;
  Ini: TIniFile;
begin
  Found := MidiDevices;
  Same := Length(Found) = FMidi.Count;
  for I := 0 to High(Found) do
    Same := Same and (Found[I].Name = FMidi[I].Device.Name) and (Found[I].OutIndex = FMidi[I].Device.OutIndex);
  if Same and not Force then
    Exit;
  FMidi.Clear;
  FFeedback.Clear;
  Ini := nil;
  if FFileName <> '' then
    Ini := TIniFile.Create(FFileName);
  try
    for D in Found do
    begin
      L := TMidiLink.Create;
      FMidi.Add(L);
      L.Device := D;
      if Ini <> nil then
        L.Mode := TMidiMode(EnsureRange(Ini.ReadInteger('MIDI', D.Name, 0), 0, 2));
      OpenMidi(L);
    end;
  finally
    Ini.Free;
  end;
end;

procedure TRemoteHub.ScanDecks;
var
  Found: TArray<TPair<string, Word>>;
  P: TPair<string, Word>;
  I: Integer;
  Known: Boolean;
  D: TDeckDevice;
  M: TDeckModel;
begin
  Found := FindDecks;
  for I := FDecks.Count - 1 downto 0 do
  begin
    Known := False;
    for P in Found do
      Known := Known or (P.Key = FDecks[I].Path);
    if not Known or FDecks[I].Lost or (FDecks[I].Error <> '') then
      FDecks.Delete(I);
  end;
  for P in Found do
  begin
    Known := False;
    for D in FDecks do
      Known := Known or (D.Path = P.Key);
    if Known or not FindDeckModel(P.Value, M) then
      Continue;
    D := TDeckDevice.Create(FController, P.Key, M, Post);
    FDecks.Add(D);
    D.SetBrightness(Settings.DeckBrightness);
  end;
end;

{ --- Eingaben --- }

procedure TRemoteHub.Learn(const Done: TProc<string>);
begin
  FLearn := Done;
end;

procedure TRemoteHub.MidiMessage(Port: TMidiPort; const Data: TBytes);
var
  L: TMidiLink;
  Source: string;
  Value: Double;
begin
  for L in FMidi do
    if L.Port = Port then
    begin
      if L.Surface <> nil then
        L.Surface.Receive(Data)
      else if ParseMidi(Data, Source, Value) then
      begin
        Input(Source, Value);
        if Source.StartsWith('midi:program:') then
          Input(Source, 0); // kennt kein Loslassen
      end;
      Exit;
    end;
end;

procedure TRemoteHub.SurfaceNote(Note: Integer; Pressed: Boolean);
begin
  Input('pult:' + Note.ToString, Ord(Pressed));
end;

function TRemoteHub.Targets(const B: TRemoteBinding): TArray<TFixture>;
var
  G: TFixtureGroup;
begin
  if B.GroupId = '' then
    Exit(FController.SelectedFixtures);
  Result := nil;
  for G in FController.Engine.Project.Groups do
    if G.Id = B.GroupId then
      Result := FController.FixturesOf(G.FixtureIds);
end;

function PanelOf(const B: TRemoteBinding): TPanelButton;
begin
  Result := Default(TPanelButton);
  Result.Action := B.Action;
  Result.ItemId := B.ItemId;
  Result.Color := -1;
end;

function TRemoteHub.Current(const B: TRemoteBinding): Double;
var
  F: TFixture;
begin
  if B.Attribute = '' then
    Exit(FController.PanelState(PanelOf(B), nil).Value);
  for F in Targets(B) do
  begin
    Result := FController.Engine.GetAttribute(F.Id, B.Attribute);
    if Result >= 0 then
      Exit;
  end;
  Result := 0;
end;

function TRemoteHub.BindingState(const B: TRemoteBinding): Double;
begin
  if (B.Attribute <> '') or (B.Action in FaderActions) then
    Result := Current(B)
  else
    Result := Ord(FController.PanelState(PanelOf(B), nil).Active);
end;

procedure TRemoteHub.SetValue(const Source: string; const B: TRemoteBinding; Value: Double);
var
  R: TRecent;
begin
  R.Value := EnsureRange(Value, 0, 1);
  R.Time := GetTickCount64;
  FRecent.AddOrSetValue(Source, R);
  if B.Attribute <> '' then
    FController.SetAttributeOf(Targets(B), B.Attribute, R.Value)
  else
    FController.PanelFader(PanelOf(B), R.Value);
end;

procedure TRemoteHub.Press(const Source: string; const B: TRemoteBinding);
var
  H: THeld;
  F: TFixture;
begin
  H.Binding := B;
  H.FixtureIds := nil;
  if B.Attribute <> '' then
  begin
    for F in Targets(B) do
      H.FixtureIds := H.FixtureIds + [F.Id];
    FController.SetAttributeOf(FController.FixturesOf(H.FixtureIds), B.Attribute, 1);
  end
  else if B.Action in FaderActions then
    FController.PanelFader(PanelOf(B), IfThen(Current(B) > 0, 0, 1))
  else
    FController.PanelPress(PanelOf(B));
  FHeld.AddOrSetValue(Source, H);
end;

procedure TRemoteHub.Release(const Source: string);
var
  H: THeld;
begin
  // Zählt, was beim Drücken galt, auch wenn sich Auswahl oder Belegung geändert haben
  if not FHeld.TryGetValue(Source, H) then
    Exit;
  FHeld.Remove(Source);
  if H.Binding.Attribute <> '' then
    FController.ReleaseAttributeOf(FController.FixturesOf(H.FixtureIds), H.Binding.Attribute)
  else if not(H.Binding.Action in FaderActions) then
    FController.PanelRelease(PanelOf(H.Binding));
end;

procedure TRemoteHub.Input(const Source: string; Value: Double);
var
  B: TRemoteBinding;
  Done: TProc<string>;
  R: TRecent;
  Pressed: Boolean;
begin
  if Assigned(FLearn) then
  begin
    if Value <= 0 then
      Exit;
    Done := FLearn;
    FLearn := nil;
    Done(Source);
    Exit;
  end;
  Pressed := Value > 0;
  if not IsButton(Source) then
    Pressed := Value >= 0.5;
  if not Pressed then
    Release(Source);
  for B in FController.Engine.Project.Bindings do
  begin
    if B.Source <> Source then
      Continue;
    if IsButton(Source) then
    begin
      if Pressed and not FHeld.ContainsKey(Source) then
        Press(Source, B);
    end
    else if (B.Attribute <> '') or (B.Action in FaderActions) then
    begin
      if B.Relative then
      begin
        // Der Kern übernimmt Werte erst mit dem nächsten Takt
        if FRecent.TryGetValue(Source, R) and (GetTickCount64 - R.Time < 150) then
          SetValue(Source, B, R.Value + RelativeSteps(Value) / 127)
        else
          SetValue(Source, B, Current(B) + RelativeSteps(Value) / 127);
      end
      else
        SetValue(Source, B, Value);
    end
    else if Pressed and not FHeld.ContainsKey(Source) then
      Press(Source, B); // Regler über die Mitte schalten Tasten
    Exit;
  end;
end;

procedure TRemoteHub.ProjectChanged;
var
  L: TMidiLink;
  D: TDeckDevice;
begin
  FWeb.ProjectChanged;
  if FXctl <> nil then
    FXctl.Changed;
  for L in FMidi do
    if L.Surface <> nil then
      L.Surface.Changed;
  for D in FDecks do
    D.View.Changed;
end;

{ --- Rückmeldung --- }

procedure TRemoteHub.SendFeedback(Now: UInt64);
var
  B: TRemoteBinding;
  L: TMidiLink;
  Key: string;
  V, Old: Integer;
  R: TRecent;
  Keep: TDictionary<string, Boolean>;
  P: TPair<string, Integer>;
begin
  Keep := TDictionary<string, Boolean>.Create;
  try
    for B in FController.Engine.Project.Bindings do
    begin
      if B.Relative or not B.Source.StartsWith('midi:') then
        Continue;
      Keep.AddOrSetValue(B.Source, True);
      if FRecent.TryGetValue(B.Source, R) and (Now - R.Time < 400) then
        Continue; // Motorregler nicht gegen den Finger bewegen
      V := Round(EnsureRange(BindingState(B), 0, 1) * 1000);
      for L in FMidi do
        if (L.Mode = mmFree) and (L.Port <> nil) and L.Port.HasOutput then
        begin
          Key := L.Device.Name + '|' + B.Source;
          if FFeedback.TryGetValue(Key, Old) and (Old = V) then
            Continue;
          FFeedback.AddOrSetValue(Key, V);
          L.Port.Send(BuildMidi(B.Source, V / 1000));
        end;
    end;
    // LEDs entfernter Zuordnungen ausschalten
    for P in FFeedback.ToArray do
    begin
      Key := P.Key.Substring(P.Key.LastIndexOf('|') + 1);
      if Keep.ContainsKey(Key) then
        Continue;
      FFeedback.Remove(P.Key);
      for L in FMidi do
        if (L.Port <> nil) and (L.Mode = mmFree) and P.Key.StartsWith(L.Device.Name + '|') and IsButton(Key) then
          L.Port.Send(BuildMidi(Key, 0));
    end;
  finally
    Keep.Free;
  end;
end;

procedure TRemoteHub.Tick(Now: UInt64);
var
  L: TMidiLink;
  D: TDeckDevice;
begin
  FWeb.Tick(Now);
  if Now >= FNextSurface then
  begin
    FNextSurface := Now + 40;
    if FXctl <> nil then
      FXctl.Tick(Now);
    for L in FMidi do
      if L.Surface <> nil then
        L.Surface.Tick(Now);
  end;
  if Now >= FNextDeck then
  begin
    FNextDeck := Now + 60;
    for D in FDecks do
      if D.Lost then
        FRescanAt := IfThen(FRescanAt = 0, Now + 500, FRescanAt)
      else if D.Error = '' then
        D.View.Tick(Now);
  end;
  if Now >= FNextFeedback then
  begin
    FNextFeedback := Now + 100;
    SendFeedback(Now);
  end;
  if (FRescanAt > 0) and (Now >= FRescanAt) then
  begin
    FRescanAt := 0;
    ScanMidi(False);
    if Settings.DeckEnabled then
      ScanDecks;
  end;
end;

end.
