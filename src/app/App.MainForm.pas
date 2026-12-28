unit App.MainForm;

{ Hauptfenster mit den Bereichen Einrichten, Programmieren, Abläufe und Show. Die
  Bühnenansicht ist in allen Bereichen dieselbe. }

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Types,
  System.UITypes, Vcl.Controls, Vcl.Graphics, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Menus,
  PCD.Types, PCD.Items, PCD.Project, App.Controller, App.Controls, App.StageView, App.ControlPanel, App.Dialogs, App.DeviceEditor,
  App.Flow, App.Panel, App.Beat, App.Moods, App.Remote, App.Timeline, App.Channels, App.Calibration, App.BeamDialog;

type
  TAppMode = (amSetup, amProgram, amFlow, amShow);

  TMainForm = class(TPcdForm)
  private
    FController: TController;
    FMode: TAppMode;
    FTop, FLeft, FRight, FBottom, FSetupPage, FProgramPage, FFlowPage, FInspector: TPanel;
    FTabs: array [TAppMode] of TPcdButton;
    FUndoBtn, FRedoBtn, FBlackoutBtn, FOutputBtn, FRemoteBtn, FStopBtn: TPcdButton;
    FRemote: TRemoteHub;
    FMaster: TPcdSlider;
    FStage: TStageView;
    FPanel: TControlPanel;
    FFixtures, FGroups, FScenes: TPcdList;
    FShow: TShowPanel;
    FFlow: TFlowPanel;
    FDock: TTimelineDock;
    FSplitter: TSplitter;
    FTransport: TTransportBar;
    FFlows: TPcdList;
    FNewMenu: TPopupMenu;
    FBpm: TEdit;
    FTap, FBeatSetup: TPcdButton;
    FBeatSource: TComboBox;
    FBpmLabel: TLabel;
    FTapHeld: Boolean;  // Taste T liegt noch unten
    FKeepAwake: Boolean; // Windows soll nicht in den Ruhezustand gehen
    FTopSide: TPanel;
    FMasterLabel: TLabel;
    FNarrow: Boolean;
    FEditBtn, FUpdateBtn, FClearBtn: TPcdButton;
    FOnlySelected: TCheckBox;
    FHint: TLabel;
    FInfo: TLabel;
    FTimer, FSaveTimer: TTimer;
    FSceneMenu, FGroupMenu: TPopupMenu;
    { Eigenschaften der ausgewählten Geräte }
    FInsTitle, FInsType, FInsWarning: TLabel;
    FInsName, FInsUniverse, FInsAddress, FInsRotation: TEdit;
    FInsX, FInsY, FInsHeight, FStageWidth, FStageDepth, FStageHeight: TEdit;
    FInsHeightLabel: TLabel;
    FInsRole: TComboBox;
    FStageBox, FAiBar: TPanel;
    FInsCurve: TComboBox;
    FInsPan, FInsTilt: TCheckBox;
    FInsEdit, FInsCalibrate: TPcdButton;
    FInsArea: TComboBox;
    FChannels: TChannelForm;
    FChannelBtn: TPcdButton;
    FUpdating: Boolean;
    FTick: Integer;
    FShownOnce: Boolean;
    FStatusUntil: UInt64;
    procedure BuildTop;
    procedure BuildSetup;
    procedure BuildProgram;
    procedure BuildInspector;
    procedure BuildFlow;
    procedure RefreshFlows;
    procedure ShowFlow(const Id: string);
    procedure NewMenuClick(Sender: TObject);
    procedure NewFlowClick(Sender: TObject);
    procedure CopyFlowClick(Sender: TObject);
    procedure DeleteFlowClick(Sender: TObject);
    procedure FlowSelect(Sender: TObject);
    procedure TapClick(Sender: TObject);
    procedure BpmExit(Sender: TObject);
    procedure BeatSourceChange(Sender: TObject);
    procedure BeatSetupClick(Sender: TObject);
    procedure RefreshBeat;
    procedure ShowTempo;
    procedure SetMode(Value: TAppMode);
    procedure ShowDock;
    procedure ClipSelect(Sender: TObject);
    procedure SoundChanged(Sender: TObject);
    procedure ArrangePanels;
    procedure ArrangeTop;
    procedure ControllerChanged(Changes: TChangeKindSet);
    procedure RefreshLists;
    procedure RefreshInspector;
    procedure RefreshSelection;
    procedure RefreshCaption;
    procedure TimerTick(Sender: TObject);
    procedure SaveTick(Sender: TObject);
    procedure TabClick(Sender: TObject);
    procedure NewClick(Sender: TObject);
    procedure OpenClick(Sender: TObject);
    procedure SaveClick(Sender: TObject);
    procedure UndoClick(Sender: TObject);
    procedure RedoClick(Sender: TObject);
    procedure OutputsClick(Sender: TObject);
    procedure RemoteClick(Sender: TObject);
    procedure BlackoutClick(Sender: TObject);
    procedure MasterChange(Sender: TObject; Value: Double);
    procedure AddFixtureClick(Sender: TObject);
    procedure DeleteClick(Sender: TObject);
    procedure FixtureListSelect(Sender: TObject);
    procedure GroupListSelect(Sender: TObject);
    procedure AddGroupClick(Sender: TObject);
    procedure DeleteGroupClick(Sender: TObject);
    procedure AboutClick(Sender: TObject);
    function CheckSelected: Boolean;
    procedure SaveSceneClick(Sender: TObject);
    procedure UpdateSceneClick(Sender: TObject);
    procedure EditSceneClick(Sender: TObject);
    procedure ScenePropsClick(Sender: TObject);
    procedure DeleteSceneClick(Sender: TObject);
    procedure SceneToggle(Sender: TObject; const Id: string);
    procedure ClearDirectClick(Sender: TObject);
    procedure MoodClick(Sender: TObject);
    procedure StopAllClick(Sender: TObject);
    procedure InspectorApply(Sender: TObject);
    procedure StageApply(Sender: TObject);
    procedure AiStopClick(Sender: TObject);
    procedure EditTypeClick(Sender: TObject);
    procedure CalibrateClick(Sender: TObject);
    procedure BeamClick(Sender: TObject);
    procedure ChannelsClick(Sender: TObject);
    procedure HandleException(Sender: TObject; E: Exception);
    procedure ReportMessages(const Title: string);
    function SaveProject(AskName: Boolean): Boolean;
    function ConfirmDiscard: Boolean;
    function Categories: TStringList;
    function InTextField: Boolean;
    procedure Status(const Text: string);
    procedure WMOpenFile(var Msg: TMessage); message WM_APP + 2;
    procedure WMSysCommand(var Msg: TWMSysCommand); message WM_SYSCOMMAND;
    procedure WMRearrange(var Msg: TMessage); message WM_APP + 3;
    procedure WMDropFiles(var Msg: TWMDropFiles); message WM_DROPFILES;
  protected
    procedure Build; override;
    procedure CreateParams(var Params: TCreateParams); override;
    procedure CreateWnd; override;
    procedure ChangeScale(M, D: Integer; isDpiChange: Boolean); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure KeyUp(var Key: Word; Shift: TShiftState); override;
    procedure Resize; override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    procedure DoShow; override;
    procedure Notification(AComponent: TComponent; Operation: TOperation); override;
  public
    /// Für Tests: kein letztes Projekt öffnen, keine Einstellungen schreiben
    SkipStartup: Boolean;
    /// Nach dem Beenden neu starten (andere Sprache)
    Restart: Boolean;
    destructor Destroy; override;
    function CloseQuery: Boolean; override;
    procedure OpenFile(const FileName: string);
    property Remote: TRemoteHub read FRemote;
    property Controller: TController read FController;
  end;

/// Stellt die gespeicherte Sprache ein, beim ersten Start die von Windows
procedure LoadLanguage;

implementation

uses
  PCD.Lang, System.Math, System.StrUtils, System.IOUtils, System.IniFiles, Winapi.ShellAPI, Vcl.Dialogs, PCD.Curves,
  PCD.Color, PCD.Kernel, PCD.Output, PCD.Media, PCD.Legacy, App.Theme, App.RemoteDialog;

const
  FileFilter = 'PC_DIMMER-Projekt (*.pcd6)|*.pcd6';

function AutosaveFile: string;
begin
  Result := TPath.Combine(UserFolder, 'Automatische Sicherung.pcd6');
end;

function SettingsFile: string;
begin
  Result := TPath.Combine(UserFolder, 'settings.ini');
end;

procedure LoadLanguage;
var
  Table, Code: string;
  Ini: TIniFile;
begin
  Table := LanguageTable;
  Ini := TIniFile.Create(SettingsFile);
  try
    Code := Ini.ReadString('Programm', 'Sprache', '');
  finally
    Ini.Free;
  end;
  if Code = '' then
    Code := SystemLanguage(Table);
  SetLanguage(Code, Table);
end;

{ --- Aufbau --- }

procedure TMainForm.Build;
var
  Bar: TPanel;
begin
  FController := TController.Create;
  ForceDirectories(TPath.Combine(UserFolder, 'Devices'));
  FController.LoadLibrary([FindAsset('Devices'), TPath.Combine(UserFolder, 'Devices')]);
  FController.OnChange := ControllerChanged;
  Application.OnException := HandleException;

  Caption := 'PC_DIMMER 6';
  KeyPreview := True;
  Color := ColBack;
  ClientWidth := 1400;
  ClientHeight := 820;
  Position := poScreenCenter;
  Constraints.MinWidth := 1090;
  Constraints.MinHeight := 560;

  BuildTop;
  FBottom := AddPanel(Self, alBottom, 28, ColBack);
  Bar := AddPanel(FBottom, alRight, 500, ColBack);
  FInfo := AddLabel(Bar, '', 0, 5, 488);
  FInfo.Alignment := taRightJustify;
  FAiBar := AddPanel(FBottom, alLeft, 250, ColBack);
  FAiBar.Visible := False;
  with AddButton(FAiBar, Tr('KI verbunden · Trennen'), '', 8, 2, 236, AiStopClick, bsFlat) do
  begin
    Height := 24;
    BackColor := ColBack;
    Hint := Tr('Ein anderes Programm steuert mit. Klicken schaltet den Zugang aus');
    ShowHint := True;
  end;
  Bar := AddPanel(FBottom, alClient, 0, ColBack);
  FHint := AddLabel(Bar, '', 12, 5, 1600);

  FLeft := AddPanel(Self, alLeft, 290, ColPanel);
  FRight := AddPanel(Self, alRight, 330, ColPanel);
  BuildSetup;
  BuildProgram;
  BuildInspector;
  BuildFlow;
  FShow := TShowPanel.Create(Self, FLeft, FController);

  FPanel := TControlPanel.Create(Self);
  FPanel.Controller := FController;
  FPanel.OnMood := MoodClick;
  FPanel.Parent := FRight;
  FPanel.Align := alClient;

  FStage := TStageView.Create(Self);
  FStage.Controller := FController;
  FStage.Parent := Self;
  FStage.Align := alClient;

  FFlow := TFlowPanel.Create(Self, FRight, FController, FStage);
  FStage.OnNodeClick := FFlow.NodeClicked;
  FStage.OnNodeMove := FFlow.NodeMoved;
  FFlow.OnSound := SoundChanged;

  FDock := TTimelineDock.Create(Self, Self, FController);
  FDock.Align := alBottom;
  FDock.Visible := False;
  FDock.View.OnSelect := ClipSelect;
  FSplitter := TSplitter.Create(Self);
  FSplitter.Parent := Self;
  FSplitter.Align := alBottom;
  FSplitter.Height := 6;
  FSplitter.MinSize := 200;
  FSplitter.ResizeStyle := rsUpdate;
  FSplitter.StyleElements := [];
  FSplitter.Color := ColBorder;
  FSplitter.Visible := False;
  FTransport := TTransportBar.Create(Self, Self, FController);
  FTransport.Align := alBottom;
  FTransport.Visible := False;

  FTimer := TTimer.Create(Self);
  FTimer.Interval := 15;
  FTimer.OnTimer := TimerTick;
  FSaveTimer := TTimer.Create(Self);
  FSaveTimer.Interval := 60000;
  FSaveTimer.OnTimer := SaveTick;

  FController.Engine.Start;
  FRemote := TRemoteHub.Create(FController);
  FRemote.Api.Api.OnNote :=
    procedure(Text: string)
    begin
      Status(Text);
    end;
  FMode := amShow; // damit SetMode wirkt
  SetMode(amSetup);
  ControllerChanged([ckProject, ckSelection, ckFile]);
end;

destructor TMainForm.Destroy;
begin
  FreeAndNil(FChannels);
  Application.OnException := nil;
  if FTimer <> nil then
    FTimer.Enabled := False;
  if FStage <> nil then
    FStage.Controller := nil;
  if FPanel <> nil then
    FPanel.Controller := nil;
  FreeAndNil(FRemote);
  FreeAndNil(FController);
  inherited;
end;

procedure TMainForm.BuildTop;
var
  X: Integer;
  Side: TPanel;

  function Btn(const Text, Icon, Hint: string; Click: TNotifyEvent; Style: TPcdButtonStyle = bsFlat;
    W: Integer = 0): TPcdButton;
  begin
    Result := AddButton(Side, Text, Icon, X, 11, W, Click, Style);
    Result.Hint := Hint;
    Result.ShowHint := Hint <> '';
    Result.BackColor := ColBack;
    Result.TabStop := False;
    Inc(X, Result.Width + 4);
  end;

const
  Titles: array [TAppMode] of string = ('Einrichten', 'Programmieren', 'Abläufe', 'Show');
var
  M: TAppMode;
begin
  FTop := AddPanel(Self, alTop, 56, ColBack);
  with TPcdLogo.Create(Self) do
  begin
    Parent := FTop;
    BackColor := ColBack;
    IconOnly := True;
    SetBounds(8, 9, 38, 38);
    Cursor := crHandPoint;
    Hint := Tr('Über PC_DIMMER') + ' · ' + IfThen(Language = 'en', 'Language', Tr('Sprache') + ' / Language');
    ShowHint := True;
    OnClick := AboutClick;
  end;
  Side := FTop;
  X := 54;
  Btn('', IcNew, Tr('Neues Projekt (Strg+N)'), NewClick);
  Btn('', IcOpen, Tr('Projekt öffnen (Strg+O)'), OpenClick);
  Btn('', IcSave, Tr('Speichern (Strg+S), mit Umschalt unter neuem Namen'), SaveClick);
  Inc(X, 4);
  FUndoBtn := Btn('', IcUndo, Tr('Rückgängig'), UndoClick);
  FRedoBtn := Btn('', IcRedo, Tr('Wiederholen'), RedoClick);
  Inc(X, 12);
  for M := Low(TAppMode) to High(TAppMode) do
  begin
    FTabs[M] := Btn(Tr(Titles[M]), '', '', TabClick, bsTab, 124);
    FTabs[M].Tag := Ord(M);
  end;
  Side := AddPanel(FTop, alRight, 764, ColBack);
  FTopSide := Side;
  X := 0;
  FStopBtn := Btn(Tr('Beenden'), IcStop, Tr('Alle laufenden Szenen und Abläufe ausblenden'), StopAllClick, bsFlat, 108);
  FOutputBtn := Btn(Tr('Ausgänge'), IcNetwork, Tr('DMX-Ausgänge einrichten'), OutputsClick, bsFlat, 170);
  FRemoteBtn := Btn('', IcPhone, Tr('Fernbedienung: Handy, KI, MIDI, X-Touch, Stream Deck und OSC'), RemoteClick, bsFlat, 44);
  FChannelBtn := Btn('', IcTiles, Tr('Kanalübersicht: alle DMX-Werte der Universen (F8)'), ChannelsClick, bsFlat, 44);
  FMasterLabel := AddLabel(Side, Tr('Gesamt'), X, 18, 52);
  FMaster := TPcdSlider.Create(Self);
  FMaster.Parent := Side;
  FMaster.Compact := True;
  FMaster.BackColor := ColBack;
  FMaster.SetBounds(X + 52, 11, 200, 34);
  FMaster.Value := 1;
  FMaster.OnChange := MasterChange;
  FMaster.Hint := Tr('Gesamthelligkeit (Grandmaster)');
  FMaster.ShowHint := True;
  FMaster.TabStop := False;
  X := 646;
  FBlackoutBtn := Btn(Tr('Blackout'), '', Tr('Alles dunkel, solange eingeschaltet (F12)'), BlackoutClick, bsDanger, 108);
end;

procedure TMainForm.BuildSetup;
var
  Bar: TPanel;
begin
  FSetupPage := AddPanel(FLeft, alClient, 0, ColPanel);
  Bar := AddPanel(FSetupPage, alTop, 54, ColPanel);
  AddButton(Bar, Tr('Gerät hinzufügen'), IcAdd, 10, 10, 216, AddFixtureClick, bsPrimary);
  with AddButton(Bar, '', IcDelete, 234, 10, 46, DeleteClick) do
  begin
    Hint := Tr('Ausgewählte Geräte löschen (Entf)');
    ShowHint := True;
  end;
  FFixtures := TPcdList.Create(Self);
  FFixtures.Parent := FSetupPage;
  FFixtures.Align := alClient;
  FFixtures.MultiSelect := True;
  FFixtures.EmptyText := Tr('Füge zuerst deine Scheinwerfer hinzu. Danach kannst du sie rechts auf der ' +
    'Bühne an ihren Platz ziehen.');
  FFixtures.OnSelect := FixtureListSelect;
end;

procedure TMainForm.BuildProgram;
var
  P, Bar: TPanel;

  procedure Item(Menu: TPopupMenu; const Caption: string; Click: TNotifyEvent);
  var
    M: TMenuItem;
  begin
    M := TMenuItem.Create(Menu);
    M.Caption := Caption;
    M.OnClick := Click;
    Menu.Items.Add(M);
  end;

  procedure Heading(const Text: string; Click: TNotifyEvent; const HintText: string);
  begin
    Bar := AddPanel(P, alTop, 40, ColPanel);
    AddLabel(Bar, Text, 12, 12, 150);
    if Assigned(Click) then
    begin
      with AddButton(Bar, '', IcAdd, 240, 4, 40, Click, bsFlat) do
      begin
        ShowHint := True;
        Hint := HintText;
      end;
    end;
  end;

begin
  FProgramPage := AddPanel(FLeft, alClient, 0, ColPanel);
  FGroupMenu := TPopupMenu.Create(Self);
  Item(FGroupMenu, Tr('Gruppe löschen'), DeleteGroupClick);
  FSceneMenu := TPopupMenu.Create(Self);
  Item(FSceneMenu, Tr('Werte bearbeiten'), EditSceneClick);
  Item(FSceneMenu, Tr('Name und Zeiten …'), ScenePropsClick);
  Item(FSceneMenu, Tr('Löschen'), DeleteSceneClick);

  // Szenen füllen den Platz unten, die Gruppen haben eine feste Höhe darüber
  P := AddPanel(FProgramPage, alTop, 260, ColPanel);
  Heading(Tr('Gruppen'), AddGroupClick, Tr('Ausgewählte Geräte als Gruppe speichern'));
  FGroups := TPcdList.Create(Self);
  FGroups.Parent := P;
  FGroups.Align := alClient;
  FGroups.EmptyText := Tr('Wähle Geräte aus und lege mit + eine Gruppe an.');
  FGroups.PopupMenu := FGroupMenu;
  FGroups.OnSelect := GroupListSelect;

  P := AddPanel(FProgramPage, alBottom, 162, ColPanel);
  AddButton(P, Tr('Als Szene speichern'), IcSave, 10, 8, 270, SaveSceneClick, bsPrimary);
  FOnlySelected := AddCheck(P, Tr('nur selektierte Geräte'), 14, 47, 266);
  FOnlySelected.Hint := Tr('Beim Speichern und Aktualisieren zählen nur die Geräte, die gerade ausgewählt sind');
  FOnlySelected.ShowHint := True;
  FUpdateBtn := AddButton(P, Tr('Szene aktualisieren'), IcCheck, 10, 78, 270, UpdateSceneClick);
  FClearBtn := AddButton(P, Tr('Einstellungen loslassen'), IcCancel, 10, 118, 270, ClearDirectClick);
  FClearBtn.Hint := Tr('Beendet die direkte Bedienung, laufende Szenen sind wieder zu sehen');
  FClearBtn.ShowHint := True;

  P := AddPanel(FProgramPage, alClient, 0, ColPanel);
  Heading(Tr('Szenen'), nil, '');
  FEditBtn := AddButton(Bar, '', IcEdit, 240, 4, 40, EditSceneClick, bsFlat);
  FEditBtn.Hint := Tr('Werte der markierten Szene zum Bearbeiten laden');
  FEditBtn.ShowHint := True;
  with AddButton(Bar, '', IcSettings, 196, 4, 40, ScenePropsClick, bsFlat) do
  begin
    Hint := Tr('Name, Kategorie und Zeiten');
    ShowHint := True;
  end;
  with AddButton(Bar, '', IcDelete, 152, 4, 40, DeleteSceneClick, bsFlat) do
  begin
    Hint := Tr('Markierte Szene löschen');
    ShowHint := True;
  end;
  FScenes := TPcdList.Create(Self);
  FScenes.Parent := P;
  FScenes.Align := alClient;
  FScenes.EmptyText := Tr('Stelle rechts Farben und Positionen ein und speichere sie als Szene.');
  FScenes.PopupMenu := FSceneMenu;
  FScenes.OnIcon := SceneToggle;
  FScenes.OnActivate := SceneToggle;
end;

procedure TMainForm.BuildInspector;
var
  C: TDimmerCurve;
  R: TFixtureRole;
begin
  FInspector := AddPanel(FRight, alClient, 0, ColPanel);
  FInsTitle := AddLabel(FInspector, '', 16, 14, 300, False);
  FInsTitle.Font.Height := -18;
  FInsTitle.Height := 26;
  FInsType := AddLabel(FInspector, '', 16, 42, 300);
  FInsType.Height := 40;
  FInsType.WordWrap := True;
  AddLabel(FInspector, Tr('Name'), 16, 88, 200);
  FInsName := AddEdit(FInspector, 16, 108, 298);
  AddLabel(FInspector, Tr('Universum'), 16, 146, 90);
  FInsUniverse := AddEdit(FInspector, 16, 166, 90);
  AddLabel(FInspector, Tr('DMX-Adresse'), 120, 146, 100);
  FInsAddress := AddEdit(FInspector, 120, 166, 90);
  AddLabel(FInspector, Tr('Drehung (°)'), 224, 146, 90);
  FInsRotation := AddEdit(FInspector, 224, 166, 90);
  AddLabel(FInspector, Tr('Links/rechts (m)'), 16, 204, 100);
  FInsX := AddEdit(FInspector, 16, 224, 90);
  AddLabel(FInspector, Tr('Hinten/vorne'), 120, 204, 100);
  FInsY := AddEdit(FInspector, 120, 224, 90);
  FInsHeightLabel := AddLabel(FInspector, '', 224, 204, 100);
  FInsHeight := AddEdit(FInspector, 224, 224, 90);
  FInsX.Hint := Tr('Abstand von der Bühnenmitte, links negativ, vom Publikum aus gesehen');
  FInsY.Hint := Tr('Abstand von der Bühnenmitte, hinten negativ, vorne zum Publikum positiv');
  FInsHeight.Hint := Tr('Höhe über dem Bühnenboden. Bewegtscheinwerfer über 1 m hängen, darunter stehen sie');
  FInsX.ShowHint := True;
  FInsY.ShowHint := True;
  FInsHeight.ShowHint := True;
  AddLabel(FInspector, Tr('Aufgabe'), 16, 262, 140);
  FInsRole := TComboBox.Create(Self);
  FInsRole.Parent := FInspector;
  FInsRole.Style := csDropDownList;
  FInsRole.SetBounds(16, 282, 144, 27);
  FInsRole.StyleElements := [seBorder];
  FInsRole.Color := ColBack;
  for R := Low(TFixtureRole) to High(TFixtureRole) do
    FInsRole.Items.Add(Tr(FixtureRoleNames[R]));
  FInsRole.OnChange := InspectorApply;
  AddLabel(FInspector, Tr('Dimmkurve'), 170, 262, 144);
  FInsCurve := TComboBox.Create(Self);
  FInsCurve.Parent := FInspector;
  FInsCurve.Style := csDropDownList;
  FInsCurve.SetBounds(170, 282, 144, 27);
  FInsCurve.StyleElements := [seBorder];
  FInsCurve.Color := ColBack;
  for C := Low(TDimmerCurve) to High(TDimmerCurve) do
    FInsCurve.Items.Add(Tr(CurveNames[C]));
  FInsPan := AddCheck(FInspector, Tr('Pan umkehren'), 16, 322, 140);
  FInsTilt := AddCheck(FInspector, Tr('Tilt umkehren'), 168, 322, 140);
  AddLabel(FInspector, Tr('Bewegungsbereich'), 16, 352, 200);
  FInsArea := TComboBox.Create(Self);
  FInsArea.Parent := FInspector;
  FInsArea.Style := csDropDownList;
  FInsArea.SetBounds(16, 373, 160, 27);
  FInsArea.StyleElements := [seBorder];
  FInsArea.Color := ColBack;
  FInsArea.OnChange := InspectorApply;
  FInsCalibrate := AddButton(FInspector, Tr('Kalibrieren …'), '', 184, 369, 130, CalibrateClick);
  FInsCalibrate.Hint := Tr('Bewegung auf fünf Punkte eingrenzen, der Scheinwerfer fährt dabei mit');
  FInsCalibrate.ShowHint := True;
  FInsEdit := AddButton(FInspector, Tr('Gerätetyp bearbeiten'), IcEdit, 16, 412, 298, EditTypeClick);
  with AddButton(FInspector, Tr('Strahl und Winkel …'), IcSettings, 16, 450, 298, BeamClick) do
  begin
    Hint := Tr('Richtung und Öffnungswinkel für die 3D-Ansicht und für KI-Programme genauer angeben');
    ShowHint := True;
  end;
  FInsWarning := AddLabel(FInspector, '', 16, 492, 298);
  FInsWarning.Font.Color := ColWarn;
  FInsWarning.WordWrap := True;
  FInsWarning.Height := 90;
  FInsName.OnExit := InspectorApply;
  FInsUniverse.OnExit := InspectorApply;
  FInsAddress.OnExit := InspectorApply;
  FInsRotation.OnExit := InspectorApply;
  FInsX.OnExit := InspectorApply;
  FInsY.OnExit := InspectorApply;
  FInsHeight.OnExit := InspectorApply;
  // Bühnengröße, sichtbar solange kein Gerät ausgewählt ist
  FStageBox := AddPanel(FInspector, alNone, 0, ColPanel);
  FStageBox.SetBounds(0, 90, 330, 130);
  AddLabel(FStageBox, Tr('Bühne'), 16, 0, 200, False).Font.Style := [fsBold];
  AddLabel(FStageBox, Tr('Breite (m)'), 16, 26, 100);
  FStageWidth := AddEdit(FStageBox, 16, 46, 90);
  FStageWidth.OnExit := StageApply;
  AddLabel(FStageBox, Tr('Tiefe (m)'), 120, 26, 100);
  FStageDepth := AddEdit(FStageBox, 120, 46, 90);
  FStageDepth.OnExit := StageApply;
  AddLabel(FStageBox, Tr('Höhe (m)'), 224, 26, 90);
  FStageHeight := AddEdit(FStageBox, 224, 46, 90);
  FStageHeight.Hint := Tr('Höhe der Bühnendecke über dem Boden');
  FStageHeight.ShowHint := True;
  FStageHeight.OnExit := StageApply;
  FInsCurve.OnChange := InspectorApply;
  FInsPan.OnClick := InspectorApply;
  FInsTilt.OnClick := InspectorApply;
end;

procedure TMainForm.BuildFlow;
var
  Bar: TPanel;

  procedure NewItem(const Text: string; Tag: Integer);
  var
    M: TMenuItem;
  begin
    M := TMenuItem.Create(FNewMenu);
    M.Caption := Text;
    M.Tag := Tag;
    M.OnClick := NewFlowClick;
    FNewMenu.Items.Add(M);
  end;

  procedure Tool(const Icon, HintText: string; X: Integer; Click: TNotifyEvent);
  begin
    with AddButton(Bar, '', Icon, X, 10, 46, Click) do
    begin
      Hint := HintText;
      ShowHint := True;
    end;
  end;

begin
  FNewMenu := TPopupMenu.Create(Self);
  NewItem(Tr('Fertiger Effekt: Feuer, Gewitter, Sterne …'), -2);
  NewItem(Tr('Lauflicht-Assistent …'), -1);
  NewItem(Tr('Leere Sequenz'), Ord(ikSequence));
  NewItem(Tr('Bewegung oder Effekt'), Ord(ikEffect));
  NewItem(Tr('Lichtpunkte (Knotensteuerung)'), Ord(ikNodes));
  NewItem(Tr('Cueliste'), Ord(ikCueList));
  NewItem(Tr('Zeitleiste mit Musik'), Ord(ikTimeline));
  NewItem(Tr('Audioszene (nur Ton) …'), Ord(ikAudio));
  NewItem(Tr('Zeitsteuerung (Datum und Uhrzeit) …'), Ord(ikSchedule));

  FFlowPage := AddPanel(FLeft, alClient, 0, ColPanel);
  Bar := AddPanel(FFlowPage, alTop, 54, ColPanel);
  AddButton(Bar, Tr('Neu'), IcAdd, 10, 10, 166, NewMenuClick, bsPrimary);
  Tool(IcCopy, Tr('Markierten Ablauf kopieren'), 184, CopyFlowClick);
  Tool(IcDelete, Tr('Markierten Ablauf löschen (Entf)'), 234, DeleteFlowClick);
  Bar := AddPanel(FFlowPage, alBottom, 92, ColPanel);
  AddLabel(Bar, Tr('Takt'), 12, 15, 74);
  FBeatSource := TComboBox.Create(Self);
  FBeatSource.Parent := Bar;
  FBeatSource.Style := csDropDownList;
  FBeatSource.SetBounds(90, 11, 190, 27);
  FBeatSource.StyleElements := [seBorder];
  FBeatSource.Color := ColBack;
  FBeatSource.Items.Add(Tr('Interner Takt'));
  FBeatSource.Items.Add(Tr('Soundkarte'));
  FBeatSource.Items.Add(Tr('Von Hand'));
  FBeatSource.OnChange := BeatSourceChange;
  FBpmLabel := AddLabel(Bar, '', 12, 54, 74);
  FBpmLabel.ShowHint := True;
  FBpm := AddEdit(Bar, 90, 50, 60);
  FBpm.OnExit := BpmExit;
  FTap := AddButton(Bar, Tr('Tippen'), '', 160, 47, 120, nil);
  FTap.OnPress := TapClick;
  FTap.ShowHint := True;
  FBeatSetup := AddButton(Bar, Tr('Einstellen …'), '', 90, 47, 190, BeatSetupClick);
  FBeatSetup.Hint := Tr('Eingang, Frequenzbereich und Empfindlichkeit');
  FBeatSetup.ShowHint := True;
  FFlows := TPcdList.Create(Self);
  FFlows.Parent := FFlowPage;
  FFlows.Align := alClient;
  FFlows.EmptyText := Tr('Hier entstehen Lauflichter, Bewegungen, Effekte, Cuelisten und Audioszenen. Wähle auf der ' +
    'Bühne Geräte aus und klicke auf "Neu".');
  FFlows.OnSelect := FlowSelect;
  FFlows.OnIcon := SceneToggle;
  FFlows.OnActivate := SceneToggle;
end;

procedure TMainForm.NewMenuClick(Sender: TObject);
var
  P: TPoint;
begin
  P := TControl(Sender).ClientToScreen(Point(0, TControl(Sender).Height));
  FNewMenu.Popup(P.X, P.Y);
end;

procedure TMainForm.NewFlowClick(Sender: TObject);
var
  Ids: TArray<string>;
begin
  if TMenuItem(Sender).Tag = -2 then
    MoodClick(nil)
  else if TMenuItem(Sender).Tag < 0 then
    ShowFlow(ShowChaserAssistant(FController))
  else if TMenuItem(Sender).Tag = Ord(ikAudio) then
    ShowFlow(FController.AddAudioScenes(ChooseAudioFiles(Self, True)))
  else if TMenuItem(Sender).Tag = Ord(ikSchedule) then
  begin
    if ChooseItems(FController, Tr('Was soll zu festen Zeiten laufen?'), [ikScene .. ikAudio], False, Ids) and
      (Ids <> nil) then
      ShowFlow(FController.CreateSchedule(Ids[0]));
  end
  else
    ShowFlow(FController.CreateItem(TItemKind(TMenuItem(Sender).Tag)).Id);
end;

procedure TMainForm.MoodClick(Sender: TObject);
var
  Id: string;
begin
  Id := ShowMoods(FController);
  if Id = '' then
    Exit;
  SetMode(amFlow); // dort lässt er sich gleich anpassen
  ShowFlow(Id);
end;

procedure TMainForm.ShowFlow(const Id: string);
begin
  if Id = '' then
    Exit;
  FFlows.SetSelection([Id], True);
  FFlow.ItemId := Id;
  ShowDock;
end;

procedure TMainForm.FlowSelect(Sender: TObject);
begin
  FFlow.ItemId := FFlows.SelectedId;
  ShowDock;
end;

procedure TMainForm.CopyFlowClick(Sender: TObject);
begin
  ShowFlow(FController.DuplicateItem(FFlows.SelectedId));
end;

procedure TMainForm.DeleteFlowClick(Sender: TObject);
begin
  FController.DeleteItem(FFlows.SelectedId);
end;

procedure TMainForm.TapClick(Sender: TObject);
begin
  FController.Engine.Tap;
end;

procedure TMainForm.BeatSourceChange(Sender: TObject);
var
  B: TBeatSettings;
begin
  B := FController.Engine.Project.Beat;
  if Ord(B.Source) = FBeatSource.ItemIndex then
    Exit;
  B.Source := TBeatSource(FBeatSource.ItemIndex);
  FController.SetBeat(B);
  ActiveControl := nil; // sonst ginge die Taste T an die Auswahlliste
end;

procedure TMainForm.BeatSetupClick(Sender: TObject);
begin
  ShowBeatSettings(FController);
  SoundChanged(nil);
end;

/// Zeigt zur gewählten Taktquelle die passende Bedienung
procedure TMainForm.RefreshBeat;
var
  Source: TBeatSource;
  X: Integer;
begin
  Source := FController.Engine.Project.Beat.Source;
  FBeatSource.ItemIndex := Ord(Source);
  FBpm.Visible := Source = bsInternal;
  FBeatSetup.Visible := Source = bsAudio;
  FTap.Visible := Source <> bsAudio;
  X := FBeatSetup.Left;
  if Source = bsInternal then
    Inc(X, MulDiv(70, FCurrentPPI, 96));
  FTap.SetBounds(X, FTap.Top, FBeatSetup.Left + FBeatSetup.Width - X, FTap.Height);
  if Source = bsManual then
  begin
    FTap.Caption := Tr('Nächster Schlag');
    FTap.Hint := Tr('Schaltet den Takt einen Schlag weiter (Taste T)');
  end
  else
  begin
    FTap.Caption := Tr('Tippen');
    FTap.Hint := Tr('Im Takt der Musik antippen (Taste T)');
  end;
  ShowTempo;
end;

procedure TMainForm.ShowTempo;
var
  Text: string;
  Good, Beat: Boolean;
begin
  Beat := Frac(FController.Engine.Kernel.Beat) < 0.25;
  FTap.Down := Beat;
  FBeatSetup.Down := Beat;
  Good := True;
  FBpmLabel.Hint := '';
  if FController.Engine.Project.Beat.Source = bsInternal then
    Text := Tr('Takt (BPM)')
  else if FController.Engine.Project.Beat.Source = bsManual then
    Text := Format(Tr('%.0f BPM'), [FController.Engine.Kernel.Bpm])
  else
  begin
    Text := BeatStatus(FController, Good);
    if (FController.Engine.Listener <> nil) and (FController.Engine.Listener.Error <> '') then
    begin
      FBpmLabel.Hint := Text;
      Text := Tr('Fehler');
    end;
  end;
  if FBpmLabel.Caption <> Text then
    FBpmLabel.Caption := Text;
  FBpmLabel.Font.Color := IfThen(Good, ColDim, ColWarn);
end;

procedure TMainForm.BpmExit(Sender: TObject);
var
  V: Integer;
begin
  V := Round(StrToFloatDef(FBpm.Text, 0));
  if FBpm.Modified and InRange(V, 20, 400) then
    FController.Engine.Kernel.SetTempo(V);
  FBpm.Modified := False;
end;

procedure TMainForm.RefreshFlows;
const
  Plural: array [TItemKind] of string = ('', 'Sequenzen', 'Bewegungen und Effekte', 'Lichtpunkte', 'Cuelisten', 'Zeitleisten', 'Audioszenen', 'Zeitsteuerungen');
var
  Items: TArray<TPcdItem>;
  I: TPcdItem;
  K: TItemKind;
  F: TShowItem;
  First: Boolean;
begin
  for K := ikSequence to High(TItemKind) do
  begin
    First := True;
    for F in FController.Engine.Project.Flows do
      if F.Kind = K then
      begin
        if First then
        begin
          I := Default(TPcdItem);
          I.Id := '#' + Tr(Plural[K]);
          I.Title := Tr(Plural[K]);
          I.Header := True;
          Items := Items + [I];
          First := False;
        end;
        I := Default(TPcdItem);
        I.Id := F.Id;
        I.Title := F.Name;
        I.Sub := FController.ItemInfo(F);
        I.Icon := IcPlay;
        I.Colors := FController.ItemColors(F);
        I.Active := FController.Engine.IsActive(F.Id);
        I.Progress := 1;
        Items := Items + [I];
      end;
  end;
  FFlows.SetItems(Items);
  RefreshBeat;
end;

procedure TMainForm.CreateParams(var Params: TCreateParams);
begin
  inherited;
  // Fenster aus CreateNew hält die VCL nicht für das Hauptfenster: Es gehörte dann dem
  // unsichtbaren Anwendungsfenster und fehlte in der Taskleiste
  Params.WndParent := 0;
  Params.ExStyle := Params.ExStyle or WS_EX_APPWINDOW;
end;

procedure TMainForm.CreateWnd;
begin
  inherited;
  DragAcceptFiles(Handle, True);
end;

procedure TMainForm.DoShow;
var
  Ini: TIniFile;
  Area: TRect;
begin
  inherited;
  if FShownOnce then
    Exit;
  FShownOnce := True;
  Ini := TIniFile.Create(SettingsFile);
  try
    Area := Monitor.WorkareaRect;
    if Ini.ReadBool('Fenster', 'Maximiert', False) or (Width > Area.Width) or (Height > Area.Height) then
      WindowState := wsMaximized;
  finally
    Ini.Free;
  end;
  PostMessage(Handle, WM_APP + 2, 0, 0);
end;

{ --- Bereiche --- }

/// Die Zeitleiste liegt unter der Bühne, solange eine ausgewählt ist
procedure TMainForm.ShowDock;
var
  Item: TShowItem;
  Show: Boolean;
begin
  if FDock = nil then
    Exit;
  Item := FController.Engine.Project.FindItem(FFlow.ItemId);
  Show := (FMode = amFlow) and (Item is TTimeline);
  if Show <> FDock.Visible then
  begin
    DisableAlign;
    try
      FDock.Visible := Show;
      FSplitter.Visible := Show;
      // Unten bleibt die Statuszeile, darüber Zeitleiste und Trennlinie
      FSplitter.Top := 0;
      FDock.Top := FSplitter.Height + 1;
      FBottom.Top := ClientHeight * 2;
    finally
      EnableAlign;
    end;
  end;
  ArrangePanels;
  if Show then
  begin
    FDock.View.Id := Item.Id;
    FDock.Refresh;
  end;
end;

procedure TMainForm.ClipSelect(Sender: TObject);
begin
  FFlow.ClipIds := FDock.View.SelectedClips;
end;

procedure TMainForm.SoundChanged(Sender: TObject);
var
  Ini: TIniFile;
begin
  if SkipStartup then
    Exit;
  Ini := TIniFile.Create(SettingsFile);
  try
    Ini.WriteString('Ton', 'Gerät', FController.Engine.AudioDevice);
    Ini.WriteInteger('Ton', 'LichtFrueherMs', FController.Engine.LightLeadMs);
    Ini.WriteString('Ton', 'TaktEingang', FController.Engine.BeatDevice);
  finally
    Ini.Free;
  end;
end;

procedure TMainForm.TabClick(Sender: TObject);
begin
  SetMode(TAppMode(TPcdButton(Sender).Tag));
end;

procedure TMainForm.SetMode(Value: TAppMode);
var
  M: TAppMode;
begin
  if FMode = Value then
    Exit;
  FMode := Value;
  DisableAlign;
  try
    for M := Low(TAppMode) to High(TAppMode) do
      FTabs[M].Down := M = FMode;
    FSetupPage.Visible := FMode = amSetup;
    FProgramPage.Visible := FMode = amProgram;
    FFlowPage.Visible := FMode = amFlow;
    FShow.Visible := FMode = amShow;
    FFlow.Visible := FMode = amFlow;
    FFlow.Active := FMode = amFlow;
    FInspector.Visible := FMode = amSetup;
    FPanel.Visible := FMode = amProgram;
    FRight.Visible := FMode <> amShow;
    FStage.AllowMove := FMode = amSetup;
    FStage.AllowPixels := FMode = amProgram;
    FController.ClearCells;
    ArrangePanels;
  finally
    EnableAlign;
  end;
  ShowDock;
  RefreshSelection;
end;

/// Kopfzeile: bei wenig Platz schmale Reiter und Symbole ohne Text
procedure TMainForm.ArrangeTop;
const
  NarrowTabs: array [TAppMode] of Integer = (92, 124, 80, 64);
  WideTabs: array [TAppMode] of Integer = (104, 126, 98, 92);
var
  M: TAppMode;
  Narrow: Boolean;
  X, SliderWidth, Room: Integer;

  function S(Value: Integer): Integer;
  begin
    Result := MulDiv(Value, FCurrentPPI, 96);
  end;

  procedure Put(C: TControl; Width: Integer);
  begin
    C.SetBounds(X, C.Top, S(Width), C.Height);
    Inc(X, S(Width) + S(4));
  end;

begin
  Narrow := ClientWidth < S(1492);
  X := FTabs[amSetup].Left;
  for M := Low(TAppMode) to High(TAppMode) do
  begin
    // In anderen Sprachen sind die Wörter länger
    Room := FTabs[M].IdealWidth;
    Put(FTabs[M], IfThen(Narrow, Max(NarrowTabs[M], Room - 14), Max(WideTabs[M], Room)));
  end;
  SliderWidth := 200;
  if Narrow then
    SliderWidth := EnsureRange(MulDiv(ClientWidth - X, 96, FCurrentPPI) - 274, 64, 200);
  FNarrow := Narrow;
  if Narrow then
    FOutputBtn.Caption := '';
  FStopBtn.Caption := IfThen(Narrow, '', Tr('Beenden'));
  X := 0;
  Put(FStopBtn, IfThen(Narrow, 36, 108));
  Put(FOutputBtn, IfThen(Narrow, 36, 170));
  Put(FRemoteBtn, IfThen(Narrow, 36, 44));
  Put(FChannelBtn, IfThen(Narrow, 36, 44));
  FMasterLabel.Visible := not Narrow;
  if not Narrow then
    Put(FMasterLabel, 52);
  Put(FMaster, SliderWidth);
  Inc(X, S(6));
  Put(FBlackoutBtn, IfThen(Narrow, 84, 100));
  FTopSide.Width := X + S(6);
end;

procedure TMainForm.ArrangePanels;
begin
  if FLeft = nil then
    Exit;
  if FMode = amShow then
    FLeft.Width := MulDiv(ClientWidth, 58, 100)
  else
    FLeft.Width := MulDiv(290, FCurrentPPI, 96);
  FRight.Width := MulDiv(IfThen(FMode = amFlow, 416, 330), FCurrentPPI, 96);
  // In kleinen Fenstern bleibt über der Zeitleiste Platz für Bühne und Eigenschaften
  if (FDock <> nil) and FDock.Visible then
    FDock.Height := Min(FDock.Height, Max(MulDiv(200, FCurrentPPI, 96), ClientHeight - MulDiv(330, FCurrentPPI, 96)));
  ArrangeTop;
end;

procedure TMainForm.ChangeScale(M, D: Integer; isDpiChange: Boolean);
begin
  inherited;
  // Die neue Auflösung gilt erst nach dem Skalieren
  if HandleAllocated then
    PostMessage(Handle, WM_APP + 3, 0, 0);
end;

/// Alt allein würde das Fenstermenü ansteuern und die nächste Taste verschlucken; hier
/// wählt Alt mit der Maus einzelne Pixel. Alt+Leertaste liefert Key = 32.
procedure TMainForm.WMSysCommand(var Msg: TWMSysCommand);
begin
  if (Msg.CmdType and $FFF0 = SC_KEYMENU) and (Msg.Key = 0) then
    Msg.Result := 0
  else
    inherited;
end;

procedure TMainForm.WMRearrange(var Msg: TMessage);
begin
  ArrangePanels;
end;

procedure TMainForm.Resize;
begin
  inherited;
  ArrangePanels;
end;

{ --- Anzeige aktualisieren --- }

procedure TMainForm.ControllerChanged(Changes: TChangeKindSet);
begin
  if FStage = nil then
    Exit;
  if ckProject in Changes then
    RefreshLists;
  if [ckProject, ckSelection] * Changes <> [] then
    RefreshSelection;
  RefreshCaption;
  FRemote.ProjectChanged;
  FStage.Changed;
  if FChannels <> nil then
    if ckProject in Changes then
      FChannels.ProjectChanged
    else
      FChannels.Grid.Invalidate; // Auswahl
end;

procedure TMainForm.RefreshCaption;
begin
  Caption := IfThen(FController.Modified, '• ', '') + IfThen(FController.FileName = '', Tr('Neues Projekt'),
    ChangeFileExt(ExtractFileName(FController.FileName), '')) + ' – PC_DIMMER 6';
  FUndoBtn.Enabled := FController.UndoText <> '';
  FUndoBtn.Hint := Tr('Rückgängig: ') + FController.UndoText + Tr(' (Strg+Z)');
  FRedoBtn.Enabled := FController.RedoText <> '';
  FRedoBtn.Hint := Tr('Wiederholen: ') + FController.RedoText + Tr(' (Strg+Y)');
end;

procedure TMainForm.RefreshLists;
var
  F: TFixture;
  G: TFixtureGroup;
  S: TScene;
  I: TPcdItem;
  Items: TArray<TPcdItem>;
  Cats: TStringList;
  Cat, Conflict: string;
begin
  for F in FController.Engine.Project.Fixtures do
  begin
    I := Default(TPcdItem);
    I.Id := F.Id;
    I.Title := F.Name;
    Conflict := FController.AddressConflict(F);
    I.Warning := Conflict <> '';
    I.Sub := Format('%d.%.3d', [F.Universe + 1, F.Address + 1]) + '  ' +
      IfThen(I.Warning, Conflict, F.FixtureType.Name);
    I.Image := FixtureImageFile(F.FixtureType.Image);
    Items := Items + [I];
  end;
  FFixtures.SetItems(Items);

  Items := nil;
  for G in FController.Engine.Project.Groups do
  begin
    I := Default(TPcdItem);
    I.Id := G.Id;
    I.Title := G.Name;
    I.Sub := Format(Tr('%d Geräte'), [Length(G.FixtureIds)]);
    I.Icon := IcGroup;
    Items := Items + [I];
  end;
  FGroups.SetItems(Items);

  Items := nil;
  Cats := Categories;
  try
    Cats.Insert(0, ''); // Szenen ohne Kategorie zuerst
    for Cat in Cats do
    begin
      if Cat <> '' then
      begin
        I := Default(TPcdItem);
        I.Id := '#' + Cat;
        I.Title := Cat;
        I.Header := True;
        Items := Items + [I];
      end;
      for S in FController.Engine.Project.Scenes do
        if SameText(S.Category, Cat) then
        begin
          I := Default(TPcdItem);
          I.Id := S.Id;
          I.Title := S.Name;
          I.Sub := SecondsText(S.FadeMs) + ' s';
          I.Icon := IcPlay;
          I.Colors := FController.SceneColors(S);
          I.Active := FController.Engine.Kernel.IsPlaying(S.Id);
          I.Progress := 1;
          Items := Items + [I];
        end;
    end;
  finally
    Cats.Free;
  end;
  FScenes.SetItems(Items);
  RefreshFlows;
  FFlow.Refresh;
  ShowDock;
  FShow.Refresh;
end;

function TMainForm.Categories: TStringList;
var
  S: TShowItem;
begin
  Result := TStringList.Create;
  Result.CaseSensitive := False;
  for S in FController.Engine.Project.AllItems do
    if (S.Category <> '') and (Result.IndexOf(S.Category) < 0) then
      Result.Add(S.Category);
end;

procedure TMainForm.RefreshSelection;
var
  G: TFixtureGroup;
  Id: string;
  Same: Boolean;
  F: TFixture;
  Ids: TArray<string>;
  S: TScene;
begin
  for F in FController.SelectedFixtures do
    Ids := Ids + [F.Id];
  FFixtures.SetSelection(Ids, True);
  G := FController.Engine.Project.FindGroup(FGroups.SelectedId);
  Same := (G <> nil) and (Length(G.FixtureIds) = Length(Ids));
  if Same then
    for Id in G.FixtureIds do
      Same := Same and FController.IsSelected(Id);
  if not Same then
    FGroups.SetSelection([]);
  if FMode = amSetup then
    RefreshInspector
  else if FMode = amProgram then
    FPanel.Rebuild;
  S := FController.Engine.Project.FindScene(FController.EditingSceneId);
  FUpdateBtn.Enabled := S <> nil;
  if S <> nil then
    FUpdateBtn.Caption := Format(Tr('"%s" aktualisieren'), [S.Name])
  else
    FUpdateBtn.Caption := Tr('Szene aktualisieren');
end;

procedure TMainForm.RefreshInspector;
var
  L: TArray<TFixture>;
  I: Integer;
  SameType: Boolean;
  F: TFixture;
  Single, CanAim: Boolean;
  Cal: TCalibration;
begin
  L := FController.SelectedFixtures;
  Single := Length(L) = 1;
  FUpdating := True;
  try
    for I := 0 to FInspector.ControlCount - 1 do
      FInspector.Controls[I].Visible := (FInspector.Controls[I] = FInsType) or
        ((L <> nil) <> (FInspector.Controls[I] = FStageBox));
    FStageWidth.Text := FormatFloat('0.##', FController.Engine.Project.StageWidth);
    FStageDepth.Text := FormatFloat('0.##', FController.Engine.Project.StageDepth);
    FStageHeight.Text := FormatFloat('0.##', FController.Engine.Project.StageHeight);
    if L = nil then
    begin
      FInsType.Caption := Tr('Wähle ein Gerät aus, um Adresse und Eigenschaften zu ändern.');
      Exit;
    end;
    FInsName.Enabled := Single;
    FInsUniverse.Enabled := Single;
    FInsAddress.Enabled := Single;
    FInsPan.Enabled := L[0].FixtureType.Has(ckPan);
    FInsTilt.Enabled := L[0].FixtureType.Has(ckTilt);
    SameType := True;
    for F in L do
      SameType := SameType and (F.FixtureType = L[0].FixtureType);
    FInsEdit.Enabled := SameType;
    FInsRotation.Text := FormatFloat('0.##', L[0].Rotation);
    FInsX.Enabled := Single;
    FInsY.Enabled := Single;
    FInsX.Text := '';
    FInsY.Text := '';
    FInsHeight.Text := FormatFloat('0.##', L[0].Z);
    if not L[0].CanCalibrate then
      FInsHeightLabel.Caption := Tr('Höhe (m)')
    else if L[0].Hanging then
      FInsHeightLabel.Caption := Tr('Höhe: hängt')
    else
      FInsHeightLabel.Caption := Tr('Höhe: steht');
    FInsRole.ItemIndex := Ord(L[0].Role);
    FInsCurve.ItemIndex := Ord(L[0].Curve);
    FInsPan.Checked := L[0].InvertPan;
    FInsTilt.Checked := L[0].InvertTilt;
    CanAim := False;
    for F in L do
      CanAim := CanAim or F.CanCalibrate;
    FInsCalibrate.Enabled := CanAim;
    // Für mehrere Geräte gilt der Platz in der Liste, beschriftet wie beim ersten
    FInsArea.Enabled := L[0].CanCalibrate;
    FInsArea.Items.Clear;
    FInsArea.Items.Add(Tr('ganzer Bereich'));
    if L[0].CanCalibrate then
    begin
      FInsArea.Items.Add(Tr('Bühnenkalibrierung'));
      for Cal in L[0].Calibrations do
        FInsArea.Items.Add(Cal.Name);
    end;
    FInsArea.ItemIndex := 0;
    if L[0].CanAim then
      FInsArea.ItemIndex := 1
    else if L[0].Calibration >= 0 then
      FInsArea.ItemIndex := Min(L[0].Calibration + 2, FInsArea.Items.Count - 1);
    FInsWarning.Caption := '';
    if Single then
    begin
      FInsTitle.Caption := L[0].Name;
      FInsType.Caption := Format(Tr('%s %s, %d Kanäle'), [L[0].FixtureType.Vendor, L[0].FixtureType.Name,
        L[0].FixtureType.Footprint]);
      FInsName.Text := L[0].Name;
      FInsUniverse.Text := (L[0].Universe + 1).ToString;
      FInsX.Text := FormatFloat('0.##', L[0].X - FController.Engine.Project.StageWidth / 2);
      FInsY.Text := FormatFloat('0.##', L[0].Y - FController.Engine.Project.StageDepth / 2);
      FInsAddress.Text := (L[0].Address + 1).ToString;
      FInsWarning.Caption := FController.AddressConflict(L[0]);
    end
    else
    begin
      FInsTitle.Caption := Format(Tr('%d Geräte'), [Length(L)]);
      FInsType.Caption := Tr('Höhe, Aufgabe, Drehung, Dimmkurve und Umkehrung gelten für alle ausgewählten Geräte.');
      FInsName.Text := '';
      FInsUniverse.Text := '';
      FInsAddress.Text := '';
    end;
  finally
    FUpdating := False;
  end;
end;

procedure TMainForm.EditTypeClick(Sender: TObject);
var
  L: TArray<TFixture>;
  Key: string;
begin
  L := FController.SelectedFixtures;
  if (L <> nil) and EditDevice(FController, L[0].FixtureType, demProject, L[0], Key) then
    Status(Tr('Gerätetyp geändert. Er steht auch in deiner Gerätebibliothek.'));
end;

procedure TMainForm.CalibrateClick(Sender: TObject);
var
  F: TFixture;
  Ids: TArray<string>;
begin
  for F in FController.SelectedFixtures do
    Ids := Ids + [F.Id];
  ShowCalibration(FController, Ids);
end;

procedure TMainForm.BeamClick(Sender: TObject);
begin
  EditBeams(FController);
end;

procedure TMainForm.ChannelsClick(Sender: TObject);
begin
  if FChannels = nil then
  begin
    FChannels := TChannelForm.Create(Self);
    FChannels.PopupMode := pmExplicit;
    FChannels.PopupParent := Self; // bleibt über dem Hauptfenster
    FChannels.Open(FController);
  end
  else if Sender = FChannelBtn then
    FChannels.Close
  else
    FChannels.BringToFront;
end;

procedure TMainForm.Notification(AComponent: TComponent; Operation: TOperation);
begin
  inherited;
  if (Operation = opRemove) and (AComponent = FChannels) then
    FChannels := nil;
end;

procedure TMainForm.StageApply(Sender: TObject);
var
  W, D, H: Double;
  P: TProject;
begin
  if FUpdating then
    Exit;
  P := FController.Engine.Project;
  if not TryStrToFloat(FStageWidth.Text, W) or not TryStrToFloat(FStageDepth.Text, D) or
    not TryStrToFloat(FStageHeight.Text, H) or not InRange(W, MinStageSize, MaxStageSize) or
    not InRange(D, MinStageSize, MaxStageSize) or not InRange(H, MinStageSize, MaxStageSize) then
  begin
    Status(Format(Tr('Die Bühne kann %.0f bis %.0f Meter breit, tief und hoch sein.'), [MinStageSize, MaxStageSize]));
    RefreshInspector;
    Exit;
  end;
  if SameValue(W, P.StageWidth, 0.006) and SameValue(D, P.StageDepth, 0.006) and SameValue(H, P.StageHeight, 0.006) then
    Exit;
  FController.SetStageSize(W, D, H);
  FStage.ShowAll;
end;

procedure TMainForm.AiStopClick(Sender: TObject);
begin
  FRemote.Settings.AiEnabled := False;
  FRemote.ApplyAi;
  FRemote.Save;
  FAiBar.Visible := False;
  Status(Tr('Der Zugang für KI und andere Programme ist ausgeschaltet.'));
end;

procedure TMainForm.InspectorApply(Sender: TObject);
var
  L: TArray<TFixture>;
  F: TFixture;
  U, A: Integer;
  Angle, X, Y: Double;
  Text, Key, Missing: string;
begin
  L := FController.SelectedFixtures;
  if FUpdating or (L = nil) then
    Exit;
  F := L[0];
  Key := 'props' + F.Id;
  if Sender = FInsName then
  begin
    Text := Trim(FInsName.Text);
    if (Length(L) <> 1) or (Text = '') or (Text = F.Name) then
      Exit;
    FController.BeginEdit(Tr('Gerät umbenennen'));
    F.Name := Text;
    FController.EndEdit(False);
  end
  else if (Sender = FInsUniverse) or (Sender = FInsAddress) then
  begin
    U := StrToIntDef(FInsUniverse.Text, 0) - 1;
    A := StrToIntDef(FInsAddress.Text, 0) - 1;
    if (Length(L) <> 1) or ((U = F.Universe) and (A = F.Address)) then
      Exit;
    if not InRange(U, 0, 32767) or not InRange(A, 0, UniverseSize - F.FixtureType.Footprint) then
    begin
      Status(Format(Tr('Adresse nicht möglich: Das Gerät braucht %d Kanäle und muss zwischen 1 und %d beginnen.'),
        [F.FixtureType.Footprint, UniverseSize - F.FixtureType.Footprint + 1]));
      RefreshInspector;
      Exit;
    end;
    FController.BeginEdit(Tr('DMX-Adresse ändern'));
    F.Universe := U;
    F.Address := A;
    FController.EndEdit;
  end
  else if Sender = FInsRotation then
  begin
    if not TryStrToFloat(FInsRotation.Text, Angle) or SameValue(Angle, F.Rotation) then
      Exit;
    FController.BeginEdit(Tr('Gerät drehen'));
    for F in L do
      F.Rotation := Angle;
    FController.EndEdit(False);
  end
  else if (Sender = FInsX) or (Sender = FInsY) then
  begin
    if (Length(L) <> 1) or not TryStrToFloat(FInsX.Text, X) or not TryStrToFloat(FInsY.Text, Y) then
    begin
      RefreshInspector;
      Exit;
    end;
    X := EnsureRange(X, -100, 100) + FController.Engine.Project.StageWidth / 2;
    Y := EnsureRange(Y, -100, 100) + FController.Engine.Project.StageDepth / 2;
    // Angezeigt wird gerundet: Ohne Eingabe bleibt der genaue Ort
    if SameValue(X, F.X, 0.006) and SameValue(Y, F.Y, 0.006) then
      Exit;
    FController.BeginEdit(Tr('Geräte verschieben'));
    F.X := X;
    F.Y := Y;
    FController.EndEdit(False);
  end
  else if Sender = FInsHeight then
  begin
    if not TryStrToFloat(FInsHeight.Text, X) or not InRange(X, 0, 50) then
    begin
      RefreshInspector;
      Exit;
    end;
    if not FInsHeight.Modified then
      Exit;
    FController.BeginEdit(Tr('Höhe ändern'));
    for F in L do
      F.Z := X;
    FController.EndEdit(False);
  end
  else
  begin
    FController.BeginEdit(Tr('Geräteeigenschaften ändern'), Key);
    for F in L do
    begin
      if Sender = FInsRole then
        F.Role := TFixtureRole(FInsRole.ItemIndex);
      if Sender = FInsCurve then
        F.Curve := TDimmerCurve(FInsCurve.ItemIndex);
      if Sender = FInsPan then
        F.InvertPan := FInsPan.Checked;
      if Sender = FInsTilt then
        F.InvertTilt := FInsTilt.Checked;
      if Sender = FInsArea then
        if FInsArea.ItemIndex = 0 then
          F.Calibration := NoArea
        else if (FInsArea.ItemIndex = 1) and F.CanPoint then
          F.Calibration := StageAreaIndex
        else if (FInsArea.ItemIndex >= 2) and (FInsArea.ItemIndex - 2 <= High(F.Calibrations)) then
          F.Calibration := FInsArea.ItemIndex - 2
        else if F.CanCalibrate then
          Missing := Missing + IfThen(Missing <> '', ', ') + F.Name;
    end;
    Text := FInsArea.Text;
    FController.EndEdit;
    if Missing <> '' then
    begin
      Status(Format(Tr('Für diese Geräte ist "%s" noch nicht angelegt, sie bleiben unverändert: %s'), [Text, Missing]));
      RefreshInspector;
    end;
  end;
end;

procedure TMainForm.Status(const Text: string);
begin
  FHint.Caption := Text;
  FHint.Font.Color := ColText;
  FStatusUntil := GetTickCount64 + 8000;
end;

procedure TMainForm.TimerTick(Sender: TObject);
var
  P: TPlaybackInfo;
  Playing: TArray<TPlaybackInfo>;
  S: TScene;
  Active: Boolean;
  Progress: Single;
  O: TOutputConfig;
  St: TOutputStatus;
  Bad, Good, Direct: Integer;
  Item: TShowItem;
  Bpm, OutputText: string;
begin
  if FController = nil then
    Exit;
  FController.Update; // Cuelisten mit automatischer Weiterschaltung, Zeitleisten
  FStage.UpdateLive;
  FRemote.Tick(GetTickCount64);
  if FDock.Visible then
    FDock.UpdateLive;
  Inc(FTick);
  if FTick mod 6 <> 0 then
    Exit;
  if FMode = amProgram then
    FPanel.UpdateLive;
  FChannelBtn.Down := FChannels <> nil;
  if FChannels <> nil then
    FChannels.UpdateLive;
  // Läuft eine Zeitleiste, ist sie in jedem Bereich zu bedienen
  Active := FTransport.UpdateLive and not FDock.Visible;
  if Active <> FTransport.Visible then
  begin
    FTransport.Visible := Active;
    FBottom.Top := ClientHeight * 2;
  end;

  Playing := FController.Engine.Kernel.GetPlaybacks;
  Good := 0;
  for S in FController.Engine.Project.Scenes do
  begin
    Active := False;
    Progress := 1;
    for P in Playing do
      if (P.Id = S.Id) and not P.Releasing then
      begin
        Active := True;
        Progress := P.Progress;
      end;
    FScenes.SetActive(S.Id, Active, Progress);
  end;
  for P in Playing do
    Inc(Good, Ord(not P.Releasing));
  if FMode = amFlow then
  begin
    for Item in FController.Engine.Project.Flows do
      FFlows.SetActive(Item.Id, FController.Engine.IsActive(Item.Id), 1);

    FFlow.UpdateLive(Playing);
    ShowTempo;
    if not FBpm.Focused then
    begin
      Bpm := Round(FController.Engine.Kernel.Bpm).ToString;
      if FBpm.Text <> Bpm then
        FBpm.Text := Bpm;
    end;
  end
  else if FMode = amShow then
    FShow.UpdateLive(Playing);
  if FTick mod 18 <> 0 then
    Exit;

  // Im Ruhezustand könnte die Zeitsteuerung nicht schalten; der Bildschirm darf ausgehen
  if FController.Engine.SchedulePending <> FKeepAwake then
  begin
    FKeepAwake := not FKeepAwake;
    if FKeepAwake then
      SetThreadExecutionState(ES_CONTINUOUS or ES_SYSTEM_REQUIRED)
    else
      SetThreadExecutionState(ES_CONTINUOUS);
  end;
  Direct := FController.DirectCount;
  FClearBtn.Enabled := Direct > 0;
  FStopBtn.Enabled := Good > 0;
  FBlackoutBtn.Down := FController.Engine.Kernel.Blackout;
  FAiBar.Visible := FRemote.Api.Connected(GetTickCount64);
  if not FMaster.IsDragging then
    FMaster.Value := FController.Engine.Kernel.GrandMaster;
  FInfo.Caption := Format(Tr('Aktiv: %d   ·   Direkt eingestellte Werte: %d   ·   Universen: %d'),
    [Good, Direct, FController.Engine.Patch.UniverseCount]);
  if GetTickCount64 > FStatusUntil then
  begin
    FHint.Font.Color := ColDim;
    case FMode of
      amSetup: FHint.Caption := Tr('Ziehen verschiebt Geräte · Mausrad zoomt · rechte Maustaste bewegt die Ansicht · Doppelklick zeigt alles');
      amProgram: FHint.Caption := Tr('Geräte anklicken oder mit der Maus einrahmen · Strg fügt hinzu · Alt wählt einzelne Pixel · Strg+A wählt alle');
      amFlow: if FDock.Visible then
          FHint.Caption := Tr('Blöcke ziehen · Ränder ändern die Länge, die runden Anfasser das Ein- und Ausblenden · Mausrad zoomt · rechte Maustaste: Menü und Verschieben')
        else
          FHint.Caption := Tr('Klick auf das Dreieck startet und beendet · Änderungen wirken sofort, auch während der Ablauf läuft');
      amShow: FHint.Caption := Tr('Eine Taste startet, ein zweiter Druck beendet · Leertaste schaltet die Cueliste weiter');
    end;
  end;

  Bad := 0;
  Good := 0;
  for O in FController.Engine.Project.Outputs do
    if O.Enabled then
    begin
      St := FController.Engine.Outputs.Status(O.Id);
      if St.State = osError then
      begin
        Inc(Bad);
        FOutputBtn.Hint := O.Name + ': ' + St.Message;
      end
      else if St.State = osRunning then
        Inc(Good);
    end;
  FOutputBtn.Style := TPcdButtonStyle(IfThen(Bad > 0, Ord(bsDanger), Ord(bsFlat)));
  FOutputBtn.Down := Bad > 0;
  if Bad > 0 then
    OutputText := Tr('Ausgang gestört')
  else if Good > 0 then
  begin
    OutputText := Tr('Ausgabe läuft');
    FOutputBtn.Hint := Tr('DMX-Ausgänge einrichten');
  end
  else
    OutputText := Tr('Kein Ausgang');
  if FNarrow then
    OutputText := ''; // das Symbol genügt, eine Störung färbt es rot
  if FOutputBtn.Caption <> OutputText then
    FOutputBtn.Caption := OutputText;
end;

{ --- Datei --- }

procedure TMainForm.ReportMessages(const Title: string);
begin
  if FController.Messages.Count > 0 then
    ShowNote(Title, FController.Messages.AsText);
  FController.Messages.Clear;
end;

function TMainForm.SaveProject(AskName: Boolean): Boolean;
var
  D: TSaveDialog;
  FileName: string;
begin
  FileName := FController.FileName;
  if AskName or (FileName = '') then
  begin
    D := TSaveDialog.Create(nil);
    try
      D.Filter := Tr(FileFilter);
      D.DefaultExt := 'pcd6';
      D.FileName := FileName;
      D.Options := D.Options + [ofOverwritePrompt, ofPathMustExist];
      if not D.Execute(Handle) then
        Exit(False);
      FileName := D.FileName;
    finally
      D.Free;
    end;
  end;
  FController.Save(FileName);
  if TFile.Exists(AutosaveFile) then
    TFile.Delete(AutosaveFile);
  Status(Tr('Gespeichert: ') + FileName);
  Result := True;
end;

function TMainForm.ConfirmDiscard: Boolean;
begin
  if not FController.Modified then
    Exit(True);
  case AskUser('PC_DIMMER 6', Tr('Das Projekt wurde geändert. Möchtest du es vorher speichern?'),
    [Tr('Speichern'), Tr('Nicht speichern'), Tr('Abbrechen')]) of
    0: Result := SaveProject(False);
    1: Result := True;
  else
    Result := False;
  end;
end;

procedure TMainForm.OpenFile(const FileName: string);
var
  Old: Boolean;
begin
  Old := IsLegacyProject(FileName);
  if Old then
    FController.Import(FileName)
  else
    FController.Open(FileName);
  FMaster.Value := FController.Engine.Kernel.GrandMaster;
  FStage.ShowAll;
  if Old then
    ReportMessages(Tr('Projekt aus Version 4 übernommen'))
  else
    ReportMessages(Tr('Hinweise zum Projekt'));
end;

procedure TMainForm.NewClick(Sender: TObject);
begin
  if ConfirmDiscard then
  begin
    FController.NewProject;
    FStage.ShowAll;
  end;
end;

procedure TMainForm.OpenClick(Sender: TObject);
var
  D: TOpenDialog;
begin
  if not ConfirmDiscard then
    Exit;
  D := TOpenDialog.Create(nil);
  try
    D.Filter := Tr('PC_DIMMER-Projekte (*.pcd6, *.pcdproj)|*.pcd6;*.pcdproj;*.pcdbkup|') + Tr(FileFilter) +
      Tr('|Projekt aus Version 4 (*.pcdproj, *.pcdbkup)|*.pcdproj;*.pcdbkup');
    D.Options := D.Options + [ofFileMustExist];
    if D.Execute(Handle) then
      OpenFile(D.FileName);
  finally
    D.Free;
  end;
end;

procedure TMainForm.SaveClick(Sender: TObject);
begin
  SaveProject(GetKeyState(VK_SHIFT) < 0);
end;

procedure TMainForm.WMOpenFile(var Msg: TMessage);
var
  Ini: TIniFile;
  Last: string;
begin
  if SkipStartup then
    Exit;
  FRemote.Activate(SettingsFile);
  Ini := TIniFile.Create(SettingsFile);
  try
    FController.Engine.AudioDevice := Ini.ReadString('Ton', 'Gerät', '');
    FController.Engine.LightLeadMs := Ini.ReadInteger('Ton', 'LichtFrueherMs', 0);
    FController.Engine.BeatDevice := Ini.ReadString('Ton', 'TaktEingang', '');
  finally
    Ini.Free;
  end;
  ReportMessages(Tr('Gerätebibliothek'));
  if TFile.Exists(AutosaveFile) then
  begin
    if AskUser('PC_DIMMER 6', Tr('PC_DIMMER wurde beim letzten Mal nicht richtig beendet. ' +
      'Möchtest du die automatische Sicherung wiederherstellen?'), [Tr('Wiederherstellen'), Tr('Verwerfen')]) = 0 then
    begin
      FController.Recover(AutosaveFile);
      FStage.ShowAll;
      ReportMessages(Tr('Hinweise zum Projekt'));
      Exit;
    end;
    TFile.Delete(AutosaveFile);
  end;
  if ParamCount > 0 then
    Last := ParamStr(1)
  else
  begin
    Ini := TIniFile.Create(SettingsFile);
    try
      Last := Ini.ReadString('Projekt', 'Zuletzt', '');
    finally
      Ini.Free;
    end;
    if not TFile.Exists(Last) then
      Last := '';
  end;
  if Last <> '' then
    OpenFile(Last);
end;

procedure TMainForm.WMDropFiles(var Msg: TWMDropFiles);
var
  Name: array [0 .. 1023] of Char;
  Names, Music: TArray<string>;
  I: Integer;
  P: TPoint;
begin
  for I := 0 to Integer(DragQueryFile(Msg.Drop, $FFFFFFFF, nil, 0)) - 1 do
  begin
    DragQueryFile(Msg.Drop, I, Name, Length(Name));
    Names := Names + [string(Name)];
    if IsAudioFile(Name) then
      Music := Music + [string(Name)];
  end;
  DragQueryPoint(Msg.Drop, P);
  DragFinish(Msg.Drop);
  if Music <> nil then
  begin
    if FDock.Visible then
    begin
      P := ClientToScreen(P);
      FDock.View.InsertMusic(Music, P, FDock.View.ClientRect.Contains(FDock.View.ScreenToClient(P)));
    end
    else if FMode = amFlow then
      ShowFlow(FController.AddAudioScenes(Music))
    else
      Status(Tr('Musik gehört in den Bereich "Abläufe": Dort entsteht aus jeder Datei eine Audioszene.'));
  end
  else if (Names <> nil) and
    (SameText(ExtractFileExt(Names[0]), ProjectFileExtension) or IsLegacyProject(Names[0])) and ConfirmDiscard then
    OpenFile(Names[0]);
end;

procedure TMainForm.SaveTick(Sender: TObject);
begin
  if FController.Modified and not SkipStartup then
    FController.Engine.Project.SaveToFile(AutosaveFile);
end;

function TMainForm.CloseQuery: Boolean;
var
  Ini: TIniFile;
begin
  Result := ConfirmDiscard;
  if not Result then
  begin
    Restart := False;
    Exit;
  end;
  if TFile.Exists(AutosaveFile) then
    TFile.Delete(AutosaveFile);
  Ini := TIniFile.Create(SettingsFile);
  try
    Ini.WriteString('Projekt', 'Zuletzt', FController.FileName);
    Ini.WriteBool('Fenster', 'Maximiert', WindowState = wsMaximized);
  finally
    Ini.Free;
  end;
end;

procedure TMainForm.HandleException(Sender: TObject; E: Exception);
begin
  if not(E is EAbort) then
    ShowNote('PC_DIMMER 6', E.Message);
end;

{ --- Bedienung --- }

procedure TMainForm.UndoClick(Sender: TObject);
begin
  FController.Undo;
end;

procedure TMainForm.RedoClick(Sender: TObject);
begin
  FController.Redo;
end;

procedure TMainForm.OutputsClick(Sender: TObject);
begin
  ShowOutputs(FController);
end;

procedure TMainForm.RemoteClick(Sender: TObject);
begin
  ShowRemote(FRemote, FController);
end;

procedure TMainForm.BlackoutClick(Sender: TObject);
begin
  FController.Engine.Kernel.Blackout := not FController.Engine.Kernel.Blackout;
  FBlackoutBtn.Down := FController.Engine.Kernel.Blackout;
end;

procedure TMainForm.MasterChange(Sender: TObject; Value: Double);
begin
  FController.Engine.Kernel.GrandMaster := Value;
end;

procedure TMainForm.AddFixtureClick(Sender: TObject);
var
  Before: Integer;
begin
  Before := FController.Engine.Project.Fixtures.Count;
  ShowAddFixtures(FController);
  if FController.Engine.Project.Fixtures.Count > Before then
    FStage.ShowAll;
end;

procedure TMainForm.DeleteClick(Sender: TObject);
begin
  FController.DeleteSelected;
end;

procedure TMainForm.FixtureListSelect(Sender: TObject);
begin
  FController.Select(FFixtures.Selection);
end;

procedure TMainForm.GroupListSelect(Sender: TObject);
var
  G: TFixtureGroup;
begin
  G := FController.Engine.Project.FindGroup(FGroups.SelectedId);
  if G <> nil then
    FController.Select(G.FixtureIds);
end;

procedure TMainForm.AddGroupClick(Sender: TObject);
var
  Name: string;
begin
  if FController.SelectedFixtures = nil then
    ShowNote(Tr('Gruppe'), Tr('Wähle zuerst auf der Bühne die Geräte für die Gruppe aus.'))
  else if AskText(Tr('Gruppe'), Tr('Name der Gruppe'), Name) then
    FController.CreateGroup(Name);
end;

procedure TMainForm.DeleteGroupClick(Sender: TObject);
begin
  FController.DeleteGroup(FGroups.SelectedId);
end;

procedure TMainForm.AboutClick(Sender: TObject);
var
  Code: string;
  Ini: TIniFile;
begin
  Code := ShowAbout;
  if Code = Language then
    Exit;
  Ini := TIniFile.Create(SettingsFile);
  try
    Ini.WriteString('Programm', 'Sprache', Code);
  finally
    Ini.Free;
  end;
  if AskUser('PC_DIMMER 6', Tr('Die neue Sprache gilt nach einem Neustart. Dabei geht das Licht kurz aus.'),
    [Tr('Jetzt neu starten'), Tr('Später')]) = 0 then
  begin
    Restart := True;
    Close;
  end;
end;

function TMainForm.CheckSelected: Boolean;
begin
  Result := not FOnlySelected.Checked or (FController.SelectedFixtures <> nil);
  if not Result then
    ShowNote(Tr('Nur selektierte Geräte'), Tr('Es ist kein Gerät ausgewählt. Wähle zuerst die Geräte aus, die in die ' +
      'Szene sollen, oder schalte "nur selektierte Geräte" aus.'));
end;

procedure TMainForm.SaveSceneClick(Sender: TObject);
var
  P: TSceneProps;
  S: TScene;
  Cats: TStringList;
begin
  if not CheckSelected then
    Exit;
  P := Default(TSceneProps);
  P.Name := Tr('Szene ') + (FController.Engine.Project.Scenes.Count + 1).ToString;
  P.FadeMs := 1000;
  P.ReleaseMs := 1000;
  Cats := Categories;
  try
    if not EditSceneProps(Tr('Als Szene speichern'), True, Cats, P) then
      Exit;
  finally
    Cats.Free;
  end;
  S := FController.CreateScene(P.Name, P.FadeMs, P.WholeLook, FOnlySelected.Checked);
  S.Category := P.Category;
  S.ReleaseMs := P.ReleaseMs;
  RefreshLists;
  FScenes.SetSelection([S.Id], True);
  if FOnlySelected.Checked then
    Status(Tr('Szene nur mit den ausgewählten Geräten gespeichert. Die Einstellungen bleiben aktiv, bis du sie loslässt.'))
  else
    Status(Tr('Szene gespeichert. Die Einstellungen bleiben aktiv, bis du sie loslässt.'));
end;

procedure TMainForm.UpdateSceneClick(Sender: TObject);
begin
  if not CheckSelected then
    Exit;
  FController.UpdateScene(FController.EditingSceneId, FOnlySelected.Checked);
  if FOnlySelected.Checked then
    Status(Tr('Szene aktualisiert, nur mit den ausgewählten Geräten.'))
  else
    Status(Tr('Szene aktualisiert.'));
end;

procedure TMainForm.EditSceneClick(Sender: TObject);
begin
  if FScenes.SelectedId <> '' then
    FController.EditScene(FScenes.SelectedId);
end;

procedure TMainForm.ScenePropsClick(Sender: TObject);
var
  S: TScene;
  P: TSceneProps;
  Cats: TStringList;
begin
  S := FController.Engine.Project.FindScene(FScenes.SelectedId);
  if S = nil then
    Exit;
  P.Name := S.Name;
  P.Category := S.Category;
  P.FadeMs := S.FadeMs;
  P.ReleaseMs := S.ReleaseMs;
  Cats := Categories;
  try
    if not EditSceneProps(Tr('Szene'), False, Cats, P) then
      Exit;
  finally
    Cats.Free;
  end;
  FController.BeginEdit(Format(Tr('Szene "%s" ändern'), [S.Name]));
  S.Name := P.Name;
  S.Category := P.Category;
  S.FadeMs := P.FadeMs;
  S.ReleaseMs := P.ReleaseMs;
  FController.EndEdit(False);
end;

procedure TMainForm.DeleteSceneClick(Sender: TObject);
begin
  if FScenes.SelectedId <> '' then
    FController.DeleteScene(FScenes.SelectedId);
end;

procedure TMainForm.SceneToggle(Sender: TObject; const Id: string);
begin
  FController.ToggleScene(Id);
  if FController.Engine.Kernel.IsPlaying(Id) and (FController.BlockedFixtures <> nil) then
    Status(Tr('Geräte mit Schloss sind von Hand eingestellt und folgen nicht. Ein Klick auf das Schloss gibt das Gerät frei.'));
end;

procedure TMainForm.ClearDirectClick(Sender: TObject);
begin
  FController.ClearDirect;
end;

procedure TMainForm.StopAllClick(Sender: TObject);
begin
  FController.Engine.StopAll(1000);
end;

function TMainForm.InTextField: Boolean;
begin
  Result := (ActiveControl is TCustomEdit) or (ActiveControl is TCustomComboBox);
end;

procedure TMainForm.KeyDown(var Key: Word; Shift: TShiftState);
var
  Handled: Boolean;
begin
  Handled := True;
  if Key = VK_F12 then
    BlackoutClick(nil)
  else if Key = VK_F8 then
    ChannelsClick(nil)
  else if (Shift * [ssCtrl, ssAlt] = [ssCtrl]) and (Key = Ord('S')) then
    SaveProject(ssShift in Shift)
  else if (Shift = [ssCtrl]) and (Key = Ord('O')) then
    OpenClick(nil)
  else if (Shift = [ssCtrl]) and (Key = Ord('N')) then
    NewClick(nil)
  else if InTextField then
  begin
    if Key = VK_RETURN then
      ActiveControl := nil // löst OnExit aus und übernimmt damit den Wert
    else
      Handled := False;
  end
  else if FDock.Visible and not((Key = VK_DELETE) and (ActiveControl = FFlows)) and
    FDock.View.HandleKey(Key, Shift) then
    // Zeitleiste
  else if (Shift = []) and (Key = Ord('T')) then
  begin
    // Beim Halten wiederholt Windows die Taste, das sind keine Schläge
    if not FTapHeld then
      FController.Engine.Tap;
    FTapHeld := True;
  end
  else if (Shift = [ssCtrl]) and (Key = Ord('Z')) then
    FController.Undo
  else if (Shift = [ssCtrl]) and (Key = Ord('Y')) then
    FController.Redo
  else if (Shift = [ssCtrl]) and (Key = Ord('A')) then
    FController.SelectAll
  else if (Key = VK_DELETE) and (FMode = amSetup) then
    FController.DeleteSelected
  else if (Key = VK_DELETE) and (FMode = amFlow) and (ActiveControl = FFlows) then
    DeleteFlowClick(nil)
  else if (Key = VK_SPACE) and (FMode = amShow) and FShow.Go then
    // Cueliste weitergeschaltet
  else if (Key = VK_ESCAPE) and FController.HasCells then
    FController.ClearCells // erst zurück zum ganzen Gerät
  else if Key = VK_ESCAPE then
    FController.Select([])
  else
    Handled := False;
  if Handled then
    Key := 0
  else
    inherited;
end;

procedure TMainForm.KeyUp(var Key: Word; Shift: TShiftState);
begin
  if Key = Ord('T') then
    FTapHeld := False;
  inherited;
end;

function TMainForm.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
var
  C: TWinControl;
begin
  // Das Mausrad wirkt immer auf das, worüber der Zeiger steht
  C := FindVCLWindow(MousePos);
  while (C <> nil) and (C <> Self) do
  begin
    if C is TPcdItems then
      TPcdItems(C).WheelScroll(WheelDelta)
    else if C is TControlPanel then
      TControlPanel(C).WheelScroll(WheelDelta)
    else if C is TFlowPanel then
      TFlowPanel(C).WheelScroll(WheelDelta)
    else if C is TTimelineView then
      TTimelineView(C).WheelScroll(Shift, WheelDelta, MousePos)
    else if C is TStageView then
      TStageView(C).DoMouseWheel(Shift, WheelDelta, MousePos)
    else
    begin
      C := C.Parent;
      Continue;
    end;
    Exit(True);
  end;
  Result := inherited;
end;

end.
