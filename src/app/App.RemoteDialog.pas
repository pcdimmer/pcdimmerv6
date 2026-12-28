unit App.RemoteDialog;

{ Fenster "Fernbedienung": Handy und Tablet, KI, MIDI, X-Touch, Stream Deck und OSC }

interface

uses
  App.Remote, App.Controller;

procedure ShowRemote(Hub: TRemoteHub; Controller: TController);

implementation

uses
  PCD.Lang, Winapi.Windows, Winapi.ShellAPI, System.SysUtils, System.Classes, System.Types, System.UITypes, System.Math,
  System.StrUtils, Vcl.Controls, Vcl.Graphics, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls,
  PCD.Types, PCD.Items, PCD.Project, PCD.FixtureType, PCD.Http, App.Theme, App.Controls, App.Dialogs, App.Midi,
  App.Xctl, App.StreamDeck, App.Web, App.QrCode, App.Panel, App.Api, PCD.Tools, PCD.Json, System.JSON, Vcl.Clipbrd;

type
  TQrView = class(TPcdControl)
  private
    FMatrix: TQrMatrix;
    FText: string;
    procedure SetText(const Value: string);
  protected
    procedure Paint; override;
  public
    property Code: string read FText write SetText;
  end;

  TBindingForm = class(TPcdDialog)
  private
    FAction, FAttribute, FGroup: TComboBox;
    FItem: TPcdButton;
    FAttributeLabel, FGroupLabel, FItemLabel: TLabel;
    FRelative: TCheckBox;
    FAttributes, FGroupIds: TArray<string>;
    FBinding: TRemoteBinding;
    procedure FunctionChange(Sender: TObject);
    procedure ChooseClick(Sender: TObject);
    procedure Fill;
    function IsAttribute: Boolean;
  protected
    procedure Build; override;
    procedure Accept; override;
  public
    class var Controller: TController;
  end;

  TPage = (rpWeb, rpAi, rpMidi, rpXTouch, rpDeck, rpOsc);

  TRemoteForm = class(TPcdDialog)
  private
    FTabs: array [TPage] of TPcdButton;
    FPages: array [TPage] of TPanel;
    FTimer: TTimer;
    FUpdating: Boolean;
    { Handy }
    FWebOn: TCheckBox;
    FQr: TQrView;
    FAddress, FPin, FWebStatus: TLabel;
    FIps: TComboBox;
    FPort: TEdit;
    FOpen: TPcdButton;
    { MIDI }
    FDevices, FBindings: TPcdList;
    FMidiMode: TComboBox;
    FLearnBtn, FRemoveBtn: TPcdButton;
    FMidiHelp: TLabel;
    FLearning: Boolean;
    FLearned: string;
    { X-Touch, Stream Deck }
    FXOn, FDeckOn: TCheckBox;
    FXStatus, FDeckStatus: TLabel;
    FBright: TPcdSlider;
    { KI und OSC }
    FAiOn, FAiStrobe, FAiNet, FOscOn: TCheckBox;
    FAiLevel: TComboBox;
    FAiPort, FOscPort: TEdit;
    FAiStatus, FAiAddress, FOscStatus: TLabel;
    procedure TabClick(Sender: TObject);
    procedure ShowPage(P: TPage);
    procedure WebChange(Sender: TObject);
    procedure PinClick(Sender: TObject);
    procedure OpenClick(Sender: TObject);
    procedure IpChange(Sender: TObject);
    procedure DeviceSelect(Sender: TObject);
    procedure ModeChange(Sender: TObject);
    procedure LearnClick(Sender: TObject);
    procedure RemoveClick(Sender: TObject);
    procedure BindingOpen(Sender: TObject; const Id: string);
    procedure XChange(Sender: TObject);
    procedure AiChange(Sender: TObject);
    procedure AiInstallClick(Sender: TObject);
    procedure AiConfigClick(Sender: TObject);
    procedure AiKeyClick(Sender: TObject);
    procedure AiNewKeyClick(Sender: TObject);
    procedure OscChange(Sender: TObject);
    procedure DeckChange(Sender: TObject);
    procedure BrightChange(Sender: TObject; Value: Double);
    procedure Tick(Sender: TObject);
    procedure RefreshWeb;
    procedure RefreshAi;
    procedure RefreshMidi;
    procedure EditBinding(const Source: string);
    procedure StopLearning;
    function DeviceIndex: Integer;
  protected
    procedure Build; override;
    procedure DoClose(var Action: TCloseAction); override;
  public
    class var Hub: TRemoteHub;
    class var Controller: TController;
  end;

const
  AttributeAction = 'Eigenschaft von Geräten';
  LearnText = 'Weise einem Regler oder einer Taste eine Funktion zu: „Anlernen“ drücken und ihn einmal bewegen.';

{ --- QR-Code --- }

procedure TQrView.SetText(const Value: string);
begin
  if Value = FText then
    Exit;
  FText := Value;
  FMatrix := nil;
  if Value <> '' then
    FMatrix := MakeQrCode(Value);
  Invalidate;
end;

procedure TQrView.Paint;
var
  N, Size, X, Y, L, T: Integer;
begin
  Canvas.Brush.Color := BackColor;
  Canvas.FillRect(ClientRect);
  if FMatrix = nil then
  begin
    FillRound(Canvas, ClientRect, S(8), ColRaised, ColBorder);
    Text(ClientRect, Tr('ausgeschaltet'), 14, ColDim, DT_CENTER);
    Exit;
  end;
  // heller Rand gehört zum Code, sonst erkennt ihn die Kamera nicht
  FillRound(Canvas, ClientRect, S(8), clWhite);
  N := Length(FMatrix);
  Size := Width div (N + 8);
  L := (Width - Size * N) div 2;
  T := (Height - Size * N) div 2;
  Canvas.Brush.Color := clBlack;
  for Y := 0 to N - 1 do
    for X := 0 to N - 1 do
      if FMatrix[Y][X] then
        Canvas.FillRect(Rect(L + X * Size, T + Y * Size, L + (X + 1) * Size, T + (Y + 1) * Size));
end;

{ --- Zuordnung --- }

procedure TBindingForm.Build;
var
  A: TPanelAction;
  F: TFixture;
  D: TDeviceControl;
  G: TFixtureGroup;
begin
  Setup(Tr('Zuordnung'), 440, 316);
  AddLabel(Self, Tr('Funktion'), 20, 16, 200);
  FAction := TComboBox.Create(Self);
  FAction.Parent := Self;
  FAction.Style := csDropDownList;
  FAction.SetBounds(20, 36, 400, 27);
  FAction.DropDownCount := 12;
  for A := Low(TPanelAction) to High(TPanelAction) do
    FAction.Items.Add(Tr(ActionNames[A]));
  FAction.Items.Add(Tr(AttributeAction));
  FAction.OnChange := FunctionChange;

  FItemLabel := AddLabel(Self, Tr('Szene oder Ablauf'), 20, 80, 300);
  FItem := AddButton(Self, '', '', 20, 100, 400, ChooseClick);

  FAttributeLabel := AddLabel(Self, Tr('Eigenschaft'), 20, 80, 300);
  FAttribute := TComboBox.Create(Self);
  FAttribute.Parent := Self;
  FAttribute.Style := csDropDownList;
  FAttribute.SetBounds(20, 100, 400, 27);
  FAttribute.DropDownCount := 16;
  FAttributes := ['dimmer'];
  FAttribute.Items.Add(Tr('Dimmer'));
  for F in Controller.Engine.Project.Fixtures do
    for D in TController.DeviceControls(F.FixtureType) do
      if IndexText(D.Attribute, FAttributes) < 0 then
      begin
        FAttributes := FAttributes + [D.Attribute];
        FAttribute.Items.Add(D.Title);
      end;
  FGroupLabel := AddLabel(Self, Tr('Gilt für'), 20, 140, 300);
  FGroup := TComboBox.Create(Self);
  FGroup.Parent := Self;
  FGroup.Style := csDropDownList;
  FGroup.SetBounds(20, 160, 400, 27);
  FGroupIds := [''];
  FGroup.Items.Add(Tr('die gerade ausgewählten Geräte'));
  for G in Controller.Engine.Project.Groups do
  begin
    FGroupIds := FGroupIds + [G.Id];
    FGroup.Items.Add(Tr('Gruppe ') + G.Name);
  end;
  FRelative := AddCheck(Self, Tr('Endlosregler (meldet nur Schritte)'), 20, 206, 400);
  AddBarButton(Tr('Übernehmen'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
end;

function TBindingForm.IsAttribute: Boolean;
begin
  Result := FAction.ItemIndex > Ord(High(TPanelAction));
end;

procedure TBindingForm.Fill;
begin
  Caption := SourceTitle(FBinding.Source);
  FAction.ItemIndex := Ord(FBinding.Action);
  if FBinding.Attribute <> '' then
    FAction.ItemIndex := Ord(High(TPanelAction)) + 1;
  FAttribute.ItemIndex := Max(0, IndexText(FBinding.Attribute, FAttributes));
  FGroup.ItemIndex := Max(0, IndexStr(FBinding.GroupId, FGroupIds));
  FRelative.Checked := FBinding.Relative;
  FRelative.Visible := FBinding.Source.StartsWith('midi:cc:');
  FunctionChange(nil);
end;

procedure TBindingForm.FunctionChange(Sender: TObject);
var
  Item: TShowItem;
  A: TPanelAction;
begin
  FAttributeLabel.Visible := IsAttribute;
  FAttribute.Visible := IsAttribute;
  FGroupLabel.Visible := IsAttribute;
  FGroup.Visible := IsAttribute;
  FItemLabel.Visible := False;
  FItem.Visible := False;
  if IsAttribute then
    Exit;
  A := TPanelAction(FAction.ItemIndex);
  FItemLabel.Visible := A in ItemActions;
  FItem.Visible := A in ItemActions;
  Item := Controller.Engine.Project.FindItem(FBinding.ItemId);
  if (A in [paGo, paBack]) and not((Item is TCueList) or (Item is TTimeline)) then
    Item := nil;
  if Item = nil then
  begin
    FBinding.ItemId := '';
    FItem.Caption := Tr('auswählen …');
  end
  else
    FItem.Caption := Item.Name;
end;

procedure TBindingForm.ChooseClick(Sender: TObject);
var
  Kinds: TItemKinds;
  Ids: TArray<string>;
begin
  Kinds := [Low(TItemKind) .. High(TItemKind)];
  if TPanelAction(FAction.ItemIndex) in [paGo, paBack] then
    Kinds := [ikCueList, ikTimeline];
  Ids := [FBinding.ItemId];
  if ChooseItems(Controller, Tr('Szene oder Ablauf'), Kinds, False, Ids) and (Ids <> nil) then
    FBinding.ItemId := Ids[0];
  FunctionChange(nil);
end;

procedure TBindingForm.Accept;
begin
  if IsAttribute then
  begin
    FBinding.Attribute := FAttributes[FAttribute.ItemIndex];
    FBinding.GroupId := FGroupIds[FGroup.ItemIndex];
    FBinding.ItemId := '';
    FBinding.Action := paFader;
  end
  else
  begin
    FBinding.Attribute := '';
    FBinding.GroupId := '';
    FBinding.Action := TPanelAction(FAction.ItemIndex);
    if not(FBinding.Action in ItemActions) then
      FBinding.ItemId := ''
    else if FBinding.ItemId = '' then
    begin
      ShowNote(Tr('Zuordnung'), Tr('Bitte wähle noch eine Szene oder einen Ablauf aus.'));
      Exit;
    end;
  end;
  FBinding.Relative := FRelative.Visible and FRelative.Checked;
  inherited;
end;

function BindingTitle(Controller: TController; const B: TRemoteBinding): string;
var
  F: TFixture;
  D: TDeviceControl;
  G: TFixtureGroup;
  Item: TShowItem;
begin
  if B.Attribute = '' then
  begin
    Result := Tr(ActionNames[B.Action]);
    Item := Controller.Engine.Project.FindItem(B.ItemId);
    if (B.Action in ItemActions) and (Item <> nil) then
      Result := Item.Name + ': ' + Result;
    Exit;
  end;
  Result := B.Attribute;
  if B.Attribute = 'dimmer' then
    Result := Tr('Dimmer');
  for F in Controller.Engine.Project.Fixtures do
    for D in TController.DeviceControls(F.FixtureType) do
      if SameText(D.Attribute, B.Attribute) then
        Result := D.Title;
  G := Controller.Engine.Project.FindGroup(B.GroupId);
  if G <> nil then
    Result := Result + Tr(' der Gruppe ') + G.Name
  else
    Result := Result + Tr(' der ausgewählten Geräte');
end;

{ --- Fenster --- }

procedure TRemoteForm.Build;
const
  Titles: array [TPage] of string = ('Handy und Tablet', 'KI', 'MIDI-Geräte', 'X-Touch', 'Stream Deck',
    'OSC');
var
  P: TPage;
  Page: TPanel;
  I: Integer;

  function Note(const Text: string; X, Y, W, H: Integer): TLabel;
  begin
    Result := AddLabel(Page, Text, X, Y, W);
    Result.WordWrap := True;
    Result.Height := H;
  end;

  function Head(const Text: string; X, Y, W: Integer): TLabel;
  begin
    Result := AddLabel(Page, Text, X, Y, W, False);
    Result.Font.Style := [fsBold];
  end;

const
  Keys: array [0 .. 15, 0 .. 1] of string = (
    ('TRACK', 'Regler zeigen die Eigenschaften der ausgewählten Geräte'),
    ('PAN', 'ein Regler je Gerät'),
    ('EQ', 'ein Regler je Gruppe'),
    ('SEND', 'ein Regler je Szene oder Ablauf'),
    ('PLUG-IN', 'ein Regler je Taste des Kontrollpanels'),
    ('Drehknopf', 'fein einstellen, drücken = loslassen'),
    ('REC / SOLO / MUTE', 'solange gedrückt 100 % / 66 % / 33 %'),
    ('SELECT', '0 %, Gerät auswählen bzw. Ablauf starten'),
    ('BANK / CHANNEL', 'acht bzw. einen Zug weiter'),
    ('Jogwheel', 'nächstes oder voriges Gerät'),
    ('MAIN-Regler', 'Gesamthelligkeit'),
    ('PLAY / REWIND', 'Cueliste: GO / zurück'),
    ('STOP', 'alles beenden'),
    ('F1 bis F8', 'die ersten acht Tasten des Kontrollpanels'),
    ('GLOBAL / CANCEL', 'alle Geräte auswählen / direkte Werte löschen'),
    ('CLICK / UNDO', 'Takt antippen / Rückgängig'));
  OscHelp: array [0 .. 10, 0 .. 1] of string = (
    ('/pcdimmer/master  0..1', 'Gesamthelligkeit'),
    ('/pcdimmer/blackout  0 | 1', 'Blackout'),
    ('/pcdimmer/stopall', 'alles beenden'),
    ('/pcdimmer/clear', 'direkt eingestellte Werte löschen'),
    ('/pcdimmer/tap   ·   /pcdimmer/tempo  120', 'Takt antippen oder einstellen'),
    ('/pcdimmer/item/<name>/start | stop | toggle', 'Szene oder Ablauf schalten'),
    ('/pcdimmer/item/<name>/level  0..1', 'Stärke einer Szene oder eines Ablaufs'),
    ('/pcdimmer/item/<name>/go | back | jump  3', 'Cueliste weiterschalten'),
    ('/pcdimmer/group/<name>/dimmer  0..1', 'Eigenschaft einer Gruppe, all = alle Geräte'),
    ('/pcdimmer/fixture/<name>/pan  0..1', 'Eigenschaft eines Geräts'),
    ('/pcdimmer/group/<name>/color  1 0.5 0', 'Farbe aus Rot, Grün und Blau'));
begin
  Setup(Tr('Fernbedienung'), 900, 580);
  for P := Low(TPage) to High(TPage) do
  begin
    FTabs[P] := AddButton(Self, Tr(Titles[P]), '', 16 + Ord(P) * 146, 12, 142, TabClick, bsTab);
    FTabs[P].Tag := Ord(P);
    FTabs[P].BackColor := ColPanel;
    FPages[P] := AddPanel(Self, alNone, 0, ColPanel);
    FPages[P].SetBounds(0, 60, 900, 460);
    FPages[P].Visible := False;
  end;

  Page := FPages[rpWeb];
  FWebOn := AddCheck(Page, Tr('Bedienung im Browser erlauben'), 20, 10, 400);
  FWebOn.OnClick := WebChange;
  FQr := TQrView.Create(Self);
  FQr.Parent := Page;
  FQr.BackColor := ColPanel;
  FQr.SetBounds(20, 46, 250, 250);
  Note(Tr('Handy oder Tablet mit demselben WLAN verbinden und den Code mit der Kamera öffnen. Oder die Adresse ' +
    'im Browser eintippen und mit der PIN anmelden.'), 296, 46, 440, 60);
  AddLabel(Page, Tr('Adresse'), 296, 118, 200);
  FAddress := AddLabel(Page, '', 296, 138, 440, False);
  FAddress.Font.Height := -20;
  FAddress.Height := 28;
  AddLabel(Page, 'PIN', 296, 178, 200);
  FPin := AddLabel(Page, '', 296, 198, 150, False);
  FPin.Font.Height := -20;
  FPin.Height := 28;
  AddButton(Page, Tr('Neue PIN'), '', 420, 192, 120, PinClick);
  FOpen := AddButton(Page, Tr('Auf diesem PC öffnen'), '', 550, 192, 190, OpenClick);
  FWebStatus := Note('', 296, 244, 440, 48);
  AddLabel(Page, Tr('Netzwerkanschluss dieses PCs'), 20, 318, 240);
  FIps := TComboBox.Create(Self);
  FIps.Parent := Page;
  FIps.Style := csDropDownList;
  FIps.SetBounds(20, 338, 250, 27);
  FIps.OnChange := IpChange;
  AddLabel(Page, 'Port', 296, 318, 80);
  FPort := AddEdit(Page, 296, 338, 80);
  FPort.OnExit := WebChange;
  Note(Tr('Beim ersten Einschalten fragt Windows, ob PC_DIMMER im Netzwerk erreichbar sein darf. Bitte für ' +
    '„private Netzwerke“ erlauben. Mit einer neuen PIN müssen sich alle Geräte neu anmelden.'), 20, 386, 720, 44);

  Page := FPages[rpMidi];
  FDevices := TPcdList.Create(Self);
  FDevices.Parent := Page;
  FDevices.BackColor := ColBack;
  FDevices.SetBounds(20, 10, 350, 130);
  FDevices.EmptyText := Tr('Kein MIDI-Gerät angeschlossen. Neue Geräte erscheinen hier von selbst.');
  FDevices.OnSelect := DeviceSelect;
  AddLabel(Page, Tr('Verwendung'), 392, 10, 200);
  FMidiMode := TComboBox.Create(Self);
  FMidiMode.Parent := Page;
  FMidiMode.Style := csDropDownList;
  FMidiMode.SetBounds(392, 30, 348, 27);
  FMidiMode.Items.Add(Tr('nicht benutzen'));
  FMidiMode.Items.Add(Tr('frei belegen'));
  FMidiMode.Items.Add(Tr('Bedienpult (Mackie Control, X-Touch über USB)'));
  FMidiMode.OnChange := ModeChange;
  Note(Tr('Ein Bedienpult richtet seine Regler von selbst nach den ausgewählten Geräten. Alle anderen Geräte ' +
    'belegst du unten frei.'), 392, 68, 348, 60);
  Head(Tr('Zuordnungen in diesem Projekt'), 20, 156, 400);
  FBindings := TPcdList.Create(Self);
  FBindings.Parent := Page;
  FBindings.BackColor := ColBack;
  FBindings.SetBounds(20, 180, 720, 182);
  FBindings.EmptyText := Tr('Noch nichts zugeordnet.');
  FBindings.OnActivate := BindingOpen;
  FLearnBtn := AddButton(Page, Tr('Anlernen'), IcRecord, 20, 372, 130, LearnClick, bsPrimary);
  FRemoveBtn := AddButton(Page, Tr('Entfernen'), IcDelete, 158, 372, 130, RemoveClick);
  FMidiHelp := Note(Tr(LearnText), 304, 370, 436, 44);

  Page := FPages[rpXTouch];
  FXOn := AddCheck(Page, Tr('Behringer X-Touch über Netzwerk'), 20, 10, 400);
  FXOn.OnClick := XChange;
  FXStatus := Note('', 44, 36, 690, 22);
  Note(Tr('Am X-Touch (SELECT des ersten Zugs beim Einschalten halten) die Betriebsart „Xctl“ und den Anschluss ' +
    '„Network“ einstellen und als Gegenstelle die Adresse dieses PCs eintragen. Über USB geht es auch: dann ' +
    'Betriebsart „MC“ und unter „MIDI-Geräte“ als Bedienpult wählen.'), 20, 62, 720, 62);
  for I := 0 to High(Keys) do
  begin
    AddLabel(Page, Tr(Keys[I, 0]), 20, 134 + I * 20, 150, False);
    AddLabel(Page, Tr(Keys[I, 1]), 180, 134 + I * 20, 560);
  end;

  Page := FPages[rpDeck];
  FDeckOn := AddCheck(Page, Tr('Elgato Stream Deck benutzen'), 20, 10, 400);
  FDeckOn.OnClick := DeckChange;
  FDeckStatus := Note('', 44, 36, 690, 44);
  FBright := TPcdSlider.Create(Self);
  FBright.Parent := Page;
  FBright.BackColor := ColPanel;
  FBright.SetBounds(20, 92, 350, 50);
  FBright.Caption := Tr('Helligkeit der Tasten');
  FBright.OnChange := BrightChange;
  Note(Tr('Das Stream Deck zeigt die Tasten des Kontrollpanels aus dem Bereich „Show“. Hat das Kontrollpanel mehrere ' +
    'Seiten oder mehr Tasten als das Gerät, blättert die letzte Taste weiter.'), 20, 160, 720, 44);
  Note(Tr('Regler: kurz drücken schaltet ein und aus, gedrückt halten dimmt – beim nächsten Mal in die andere ' +
    'Richtung.'), 20, 212, 720, 44);
  Note(Tr('Beende vorher das Programm „Stream Deck“ von Elgato (auch unten rechts neben der Uhr), sonst schreiben ' +
    'beide Programme gleichzeitig auf die Tasten.'), 20, 264, 720, 44);

  Page := FPages[rpAi];
  FAiOn := AddCheck(Page, Tr('Zugang für KI und andere Programme erlauben'), 20, 10, 500);
  FAiOn.OnClick := AiChange;
  FAiStatus := Note('', 44, 34, 830, 22);
  Note(Tr('Beschreibe mit eigenen Worten, wie die Bühne aussehen soll: Die KI legt Szenen, Bewegungen und Abläufe an. ' +
    'Alles lässt sich mit „Rückgängig“ zurücknehmen und liegt in der Kategorie „KI“. Deine eigenen Szenen kann sie ' +
    'nicht ändern oder löschen.'), 20, 60, 860, 44);
  Head('Claude Desktop', 20, 116, 400);
  AddButton(Page, Tr('In Claude Desktop einrichten'), '', 20, 138, 260, AiInstallClick, bsPrimary);
  Note(Tr('Öffnet die Erweiterung in Claude Desktop, dort „Installieren“ wählen. Einmal genügt, Schlüssel und Port ' +
    'findet sie selbst.'), 296, 136, 584, 40);
  Head(Tr('Was erlaubt ist'), 20, 190, 400);
  FAiLevel := TComboBox.Create(Self);
  FAiLevel.Parent := Page;
  FAiLevel.Style := csDropDownList;
  FAiLevel.SetBounds(20, 212, 420, 27);
  FAiLevel.Items.Add(Tr('nur ansehen'));
  FAiLevel.Items.Add(Tr('ansehen und bedienen'));
  FAiLevel.Items.Add(Tr('bedienen, Szenen und Effekte anlegen'));
  FAiLevel.OnChange := AiChange;
  FAiStrobe := AddCheck(Page, Tr('auch Strobe, schnelles Blinken und Nebel'), 460, 216, 420);
  FAiStrobe.OnClick := AiChange;
  Head(Tr('Andere KI-Programme und eigene Programme'), 20, 258, 600);
  Note(Tr('Programme, die MCP auf diesem PC unterstützen, brauchen nur den kopierten Eintrag in ihrer Konfiguration. ' +
    'Eigene Programme benutzen Adresse und Schlüssel.'), 20, 280, 860, 40);
  AddButton(Page, Tr('MCP-Eintrag kopieren'), IcCopy, 20, 324, 260, AiConfigClick);
  AddButton(Page, Tr('Schlüssel kopieren'), IcCopy, 290, 324, 260, AiKeyClick);
  AddButton(Page, Tr('Neuer Schlüssel'), '', 560, 324, 200, AiNewKeyClick);
  AddLabel(Page, Tr('Adresse'), 20, 370, 200);
  FAiAddress := AddLabel(Page, '', 20, 390, 420, False);
  AddLabel(Page, 'Port', 460, 370, 80);
  FAiPort := AddEdit(Page, 460, 388, 80);
  FAiPort.OnExit := AiChange;
  FAiNet := AddCheck(Page, Tr('auch von anderen PCs im Heimnetz'), 560, 390, 320);
  FAiNet.OnClick := AiChange;

  Page := FPages[rpOsc];
  FOscOn := AddCheck(Page, Tr('Steuerung über OSC erlauben'), 20, 10, 400);
  FOscOn.OnClick := OscChange;
  FOscStatus := Note('', 44, 36, 830, 22);
  AddLabel(Page, 'Port (UDP)', 20, 68, 120);
  FOscPort := AddEdit(Page, 20, 88, 80);
  FOscPort.OnExit := OscChange;
  Note(Tr('Für TouchOSC, QLab, Ableton Live und ähnliche Programme. Regler senden 0 bis 1. In Namen stehen Kleinbuchstaben ' +
    'und _ statt Leerzeichen, aus ä wird ae. OSC kennt kein Passwort: nur im eigenen Netz einschalten.'), 120, 68, 760, 64);
  for I := 0 to High(OscHelp) do
  begin
    AddLabel(Page, OscHelp[I, 0], 20, 146 + I * 22, 420, False);
    AddLabel(Page, Tr(OscHelp[I, 1]), 450, 146 + I * 22, 430);
  end;

  AddBarButton(Tr('Schließen'), mrOk, bsPrimary);
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 300;
  FTimer.OnTimer := Tick;
end;

procedure TRemoteForm.DoClose(var Action: TCloseAction);
begin
  if ActiveControl = FPort then
    WebChange(FPort);
  if ActiveControl = FAiPort then
    AiChange(FAiPort);
  if ActiveControl = FOscPort then
    OscChange(FOscPort);
  StopLearning;
  Hub.Save;
  inherited;
end;

procedure TRemoteForm.TabClick(Sender: TObject);
begin
  ShowPage(TPage(TPcdButton(Sender).Tag));
end;

procedure TRemoteForm.ShowPage(P: TPage);
var
  I: TPage;
begin
  StopLearning;
  for I := Low(TPage) to High(TPage) do
  begin
    FTabs[I].Down := I = P;
    FPages[I].Visible := I = P;
  end;
end;

{ --- Handy --- }

procedure TRemoteForm.RefreshWeb;
var
  Ip: string;
begin
  FUpdating := True;
  try
    FWebOn.Checked := Hub.Settings.WebEnabled;
    FPort.Text := Hub.Settings.WebPort.ToString;
    FPin.Caption := Hub.Settings.WebPin;
    Ip := FIps.Text;
    if Ip = '' then
      Ip := '127.0.0.1';
    FAddress.Caption := Hub.WebAddress(Ip);
    FOpen.Enabled := Hub.Web.Running;
    if Hub.Web.Running then
      FQr.Code := FAddress.Caption + '/#pin=' + Hub.Settings.WebPin
    else
      FQr.Code := '';
  finally
    FUpdating := False;
  end;
  Tick(nil);
end;

procedure TRemoteForm.WebChange(Sender: TObject);
var
  Port: Integer;
begin
  if FUpdating then
    Exit;
  Port := StrToIntDef(Trim(FPort.Text), 0);
  if not InRange(Port, 1, 65535) then
    Port := Hub.Settings.WebPort;
  if (Port <> Hub.Settings.WebPort) or (FWebOn.Checked <> Hub.Settings.WebEnabled) then
  begin
    Hub.Settings.WebPort := Port;
    Hub.Settings.WebEnabled := FWebOn.Checked;
    Hub.ApplyWeb;
    Hub.Save;
  end;
  RefreshWeb;
end;

procedure TRemoteForm.PinClick(Sender: TObject);
begin
  Hub.Settings.WebPin := NewPin;
  Hub.ApplyWeb;
  Hub.Save;
  RefreshWeb;
end;

procedure TRemoteForm.OpenClick(Sender: TObject);
begin
  ShellExecute(Handle, 'open', PChar(Hub.WebAddress('127.0.0.1') + '/#pin=' + Hub.Settings.WebPin), nil, nil,
    SW_SHOWNORMAL);
end;

procedure TRemoteForm.IpChange(Sender: TObject);
begin
  RefreshWeb;
end;

{ --- KI und OSC --- }

procedure TRemoteForm.RefreshAi;
var
  Host: string;
begin
  FUpdating := True;
  try
    FAiOn.Checked := Hub.Settings.AiEnabled;
    FAiLevel.ItemIndex := Ord(Hub.Settings.AiLevel);
    FAiStrobe.Checked := Hub.Settings.AiStrobe;
    FAiNet.Checked := Hub.Settings.AiNetwork;
    FAiPort.Text := Hub.Settings.AiPort.ToString;
    Host := '127.0.0.1';
    if Hub.Settings.AiNetwork and (FIps.Text <> '') then
      Host := FIps.Text;
    FAiAddress.Caption := Format('http://%s:%d/mcp   ·   /api/v1', [Host, Hub.Settings.AiPort]);
    FOscOn.Checked := Hub.Settings.OscEnabled;
    FOscPort.Text := Hub.Settings.OscPort.ToString;
  finally
    FUpdating := False;
  end;
  Tick(nil);
end;

procedure TRemoteForm.AiChange(Sender: TObject);
var
  Port: Integer;
begin
  if FUpdating then
    Exit;
  Port := StrToIntDef(Trim(FAiPort.Text), 0);
  if InRange(Port, 1, 65535) then
    Hub.Settings.AiPort := Port;
  Hub.Settings.AiEnabled := FAiOn.Checked;
  Hub.Settings.AiLevel := TApiLevel(Max(0, FAiLevel.ItemIndex));
  Hub.Settings.AiStrobe := FAiStrobe.Checked;
  Hub.Settings.AiNetwork := FAiNet.Checked;
  Hub.ApplyAi;
  Hub.Save;
  RefreshAi;
end;

procedure TRemoteForm.AiInstallClick(Sender: TObject);
var
  FileName: string;
begin
  FileName := FindAsset('PC_DIMMER.mcpb');
  if FileName = '' then
    raise EPCDError.Create(Tr('Die Datei PC_DIMMER.mcpb fehlt im Programmordner.'));
  if not Hub.Settings.AiEnabled then
  begin
    FAiOn.Checked := True; // löst AiChange aus
    Hub.Save;
  end;
  if ShellExecute(Handle, 'open', PChar(FileName), nil, nil, SW_SHOWNORMAL) <= 32 then
  begin
    // Ohne Claude Desktop kennt Windows die Dateiart nicht
    ShellExecute(Handle, nil, 'explorer.exe', PChar('/select,"' + FileName + '"'), nil, SW_SHOWNORMAL);
    ShowNote('Claude Desktop', Tr('Claude Desktop ist nicht installiert oder öffnet diese Datei nicht von selbst. Ziehe die ' +
      'markierte Datei in Claude Desktop auf Einstellungen > Erweiterungen.'));
  end;
end;

procedure TRemoteForm.AiConfigClick(Sender: TObject);
var
  O, S, P: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    S := TJSONObject.Create;
    O.AddPair('mcpServers', S);
    P := TJSONObject.Create;
    S.AddPair('pc-dimmer', P);
    P.PutStr('command', FindAsset('PCDimmerMcp.exe'));
    P.AddPair('args', TJSONArray.Create);
    Clipboard.AsText := TEncoding.UTF8.GetString(JsonToBytes(O));
  finally
    O.Free;
  end;
end;

procedure TRemoteForm.AiKeyClick(Sender: TObject);
begin
  Clipboard.AsText := Hub.Settings.AiKey;
end;

procedure TRemoteForm.AiNewKeyClick(Sender: TObject);
begin
  Hub.Settings.AiKey := NewApiKey;
  Hub.ApplyAi;
  Hub.Save;
  RefreshAi;
end;

procedure TRemoteForm.OscChange(Sender: TObject);
var
  Port: Integer;
begin
  if FUpdating then
    Exit;
  Port := StrToIntDef(Trim(FOscPort.Text), 0);
  if InRange(Port, 1, 65535) then
    Hub.Settings.OscPort := Port;
  Hub.Settings.OscEnabled := FOscOn.Checked;
  Hub.ApplyOsc;
  Hub.Save;
  RefreshAi;
end;

{ --- MIDI --- }

function TRemoteForm.DeviceIndex: Integer;
begin
  Result := StrToIntDef(FDevices.SelectedId, -1);
  if Result >= Hub.Midi.Count then
    Result := -1;
end;

procedure TRemoteForm.RefreshMidi;
const
  ModeTexts: array [TMidiMode] of string = ('nicht benutzt', 'frei belegt', 'Bedienpult');
var
  L: TArray<TPcdItem>;
  Item: TPcdItem;
  M: TMidiLink;
  B: TRemoteBinding;
begin
  L := nil;
  for M in Hub.Midi do
  begin
    Item := Default(TPcdItem);
    Item.Id := Length(L).ToString;
    Item.Title := M.Device.Name;
    Item.Sub := Tr(ModeTexts[M.Mode]);
    if (M.Port <> nil) and (M.Port.Error <> '') then
    begin
      Item.Sub := M.Port.Error;
      Item.Warning := True;
    end
    else if (M.Mode = mmDesk) and not M.Port.HasOutput then
      Item.Sub := Item.Sub + Tr(' (ohne Rückmeldung, kein Ausgang)');
    L := L + [Item];
  end;
  FDevices.SetItems(L);
  if (DeviceIndex < 0) and (L <> nil) then
    FDevices.SetSelection(['0']);
  DeviceSelect(nil);
  L := nil;
  for B in Controller.Engine.Project.Bindings do
  begin
    Item := Default(TPcdItem);
    Item.Id := B.Source;
    Item.Title := SourceTitle(B.Source);
    Item.Sub := BindingTitle(Controller, B);
    L := L + [Item];
  end;
  FBindings.SetItems(L);
end;

procedure TRemoteForm.DeviceSelect(Sender: TObject);
begin
  FMidiMode.Enabled := DeviceIndex >= 0;
  if DeviceIndex >= 0 then
    FMidiMode.ItemIndex := Ord(Hub.Midi[DeviceIndex].Mode)
  else
    FMidiMode.ItemIndex := -1;
end;

procedure TRemoteForm.ModeChange(Sender: TObject);
begin
  if DeviceIndex < 0 then
    Exit;
  Hub.SetMidiMode(Hub.Midi[DeviceIndex], TMidiMode(FMidiMode.ItemIndex));
  RefreshMidi;
end;

procedure TRemoteForm.StopLearning;
begin
  if not FLearning then
    Exit;
  FLearning := False;
  Hub.Learn(nil);
  FLearnBtn.Caption := Tr('Anlernen');
  FMidiHelp.Caption := Tr(LearnText);
  FMidiHelp.Font.Color := ColDim;
end;

procedure TRemoteForm.LearnClick(Sender: TObject);
var
  M: TMidiLink;
  Ready: Boolean;
begin
  if FLearning then
  begin
    StopLearning;
    Exit;
  end;
  Ready := (Hub.Xctl <> nil) and (Hub.Xctl.Devices.Count > 0);
  for M in Hub.Midi do
    Ready := Ready or (M.Mode <> mmOff);
  if not Ready then
  begin
    FMidiHelp.Caption := Tr('Stelle zuerst oben bei deinem MIDI-Gerät die Verwendung „frei belegen“ ein.');
    FMidiHelp.Font.Color := ColWarn;
    Exit;
  end;
  FLearning := True;
  FLearnBtn.Caption := Tr('Abbrechen');
  FMidiHelp.Caption := Tr('Bewege jetzt den Regler oder drücke die Taste …');
  FMidiHelp.Font.Color := ColAccent;
  Hub.Learn(
    procedure(Source: string)
    begin
      // Das Fenster öffnet erst der Zeitgeber, damit hier nichts wartet
      FLearned := Source;
    end);
end;

procedure TRemoteForm.EditBinding(const Source: string);
var
  F: TBindingForm;
  B: TRemoteBinding;
begin
  TBindingForm.Controller := Controller;
  F := TBindingForm.Create(Self);
  try
    F.FBinding := Default(TRemoteBinding);
    F.FBinding.Source := Source;
    if not Source.StartsWith('midi:note') and not Source.StartsWith('pult') and
      not Source.StartsWith('midi:program') then
      F.FBinding.Action := paFader;
    for B in Controller.Engine.Project.Bindings do
      if B.Source = Source then
        F.FBinding := B;
    F.Fill;
    if F.ShowModal <> mrOk then
      Exit;
    Controller.BeginEdit(Tr('Zuordnung ändern'));
    Controller.Engine.Project.SetBinding(F.FBinding);
    Controller.EndEdit(False);
  finally
    F.Free;
  end;
  RefreshMidi;
  FBindings.SetSelection([Source], True);
end;

procedure TRemoteForm.BindingOpen(Sender: TObject; const Id: string);
begin
  StopLearning;
  EditBinding(Id);
end;

procedure TRemoteForm.RemoveClick(Sender: TObject);
begin
  if FBindings.SelectedId = '' then
    Exit;
  Controller.BeginEdit(Tr('Zuordnung entfernen'));
  Controller.Engine.Project.DeleteBinding(FBindings.SelectedId);
  Controller.EndEdit(False);
  RefreshMidi;
end;

{ --- X-Touch und Stream Deck --- }

procedure TRemoteForm.XChange(Sender: TObject);
begin
  if FUpdating then
    Exit;
  Hub.Settings.XctlEnabled := FXOn.Checked;
  Hub.ApplyXctl;
  Hub.Save;
  Tick(nil);
end;

procedure TRemoteForm.DeckChange(Sender: TObject);
begin
  if FUpdating then
    Exit;
  Hub.Settings.DeckEnabled := FDeckOn.Checked;
  Hub.ApplyDecks;
  Hub.Save;
  Tick(nil);
end;

procedure TRemoteForm.BrightChange(Sender: TObject; Value: Double);
begin
  Hub.SetBrightness(Max(5, Round(Value * 100)));
end;

procedure TRemoteForm.Tick(Sender: TObject);
var
  D: TXctlDevice;
  K: TDeckDevice;
  Text, Source: string;
  Bad: Boolean;

  procedure Status(L: TLabel; const Value: string; Color: TColor);
  begin
    if L.Caption <> Value then
      L.Caption := Value;
    if L.Font.Color <> Color then
      L.Font.Color := Color;
  end;

begin
  if Hub.WebError <> '' then
    Status(FWebStatus, Hub.WebError + Tr(' Bitte einen anderen Port eintragen.'), ColWarn)
  else if not Hub.Web.Running then
    Status(FWebStatus, '', ColDim)
  else
    case Hub.Web.ClientCount of
      0: Status(FWebStatus, Tr('Bereit. Noch kein Gerät verbunden.'), ColDim);
      1: Status(FWebStatus, Tr('Ein Gerät ist verbunden.'), ColOk);
    else
      Status(FWebStatus, Format(Tr('%d Geräte sind verbunden.'), [Hub.Web.ClientCount]), ColOk);
    end;

  if Hub.AiError <> '' then
    Status(FAiStatus, Hub.AiError + Tr(' Bitte einen anderen Port eintragen.'), ColWarn)
  else if not Hub.Api.Running then
    Status(FAiStatus, Tr('ausgeschaltet'), ColDim)
  else if Hub.Api.Connected(GetTickCount64) then
    Status(FAiStatus, Tr('Ein Programm ist verbunden.'), ColOk)
  else
    Status(FAiStatus, Tr('Bereit. Noch kein Programm verbunden.'), ColDim);
  if Hub.OscError <> '' then
    Status(FOscStatus, Hub.OscError + Tr(' Bitte einen anderen Port eintragen.'), ColWarn)
  else if Hub.Osc = nil then
    Status(FOscStatus, Tr('ausgeschaltet'), ColDim)
  else if Hub.Osc.LastAddress = '' then
    Status(FOscStatus, Tr('Bereit. Noch nichts empfangen.'), ColDim)
  else
    Status(FOscStatus, Tr('Zuletzt empfangen: ') + Hub.Osc.LastAddress, ColOk);

  if Hub.XctlError <> '' then
    Status(FXStatus, Hub.XctlError, ColWarn)
  else if Hub.Xctl = nil then
    Status(FXStatus, Tr('ausgeschaltet'), ColDim)
  else
  begin
    Text := '';
    for D in Hub.Xctl.Devices do
      if D.Online then
        Text := Text + IfThen(Text = '', Tr('Verbunden: '), ', ') + D.IP;
    if Text = '' then
      Status(FXStatus, Tr('Wartet auf ein X-Touch …'), ColDim)
    else
      Status(FXStatus, Text, ColOk);
  end;

  Text := '';
  Bad := False;
  for K in Hub.Decks do
  begin
    if Text <> '' then
      Text := Text + ', ';
    Text := Text + K.View.Model.Name;
    if K.Error <> '' then
      Text := Text + ' (' + K.Error + ')';
    Bad := Bad or (K.Error <> '');
  end;
  if not Hub.Settings.DeckEnabled then
    Status(FDeckStatus, Tr('ausgeschaltet'), ColDim)
  else if Text = '' then
    Status(FDeckStatus, Tr('Kein Stream Deck gefunden. Es wird beim Anstecken automatisch erkannt.'), ColDim)
  else
    Status(FDeckStatus, Tr('Verbunden: ') + Text, TColor(IfThen(Bad, ColWarn, ColOk)));

  if Hub.Midi.Count <> FDevices.Count then
    RefreshMidi; // angesteckt oder abgezogen
  if FLearning and (FLearned <> '') then
  begin
    Source := FLearned;
    FLearned := '';
    StopLearning;
    EditBinding(Source);
  end;
end;

procedure ShowRemote(Hub: TRemoteHub; Controller: TController);
var
  F: TRemoteForm;
  Ip: string;
begin
  TRemoteForm.Hub := Hub;
  TRemoteForm.Controller := Controller;
  F := TRemoteForm.Create(Screen.ActiveCustomForm);
  try
    for Ip in LocalAddresses do
      F.FIps.Items.Add(Ip);
    if F.FIps.Items.Count > 0 then
      F.FIps.ItemIndex := 0;
    F.FUpdating := True;
    F.FXOn.Checked := Hub.Settings.XctlEnabled;
    F.FDeckOn.Checked := Hub.Settings.DeckEnabled;
    F.FBright.Value := Hub.Settings.DeckBrightness / 100;
    F.FUpdating := False;
    F.RefreshMidi;
    F.RefreshWeb;
    F.RefreshAi;
    F.ShowPage(rpWeb);
    F.ShowModal;
  finally
    F.Free;
  end;
end;

end.
