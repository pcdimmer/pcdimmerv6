unit App.Dialogs;

{ Dialoge: Rückfragen, Szeneneigenschaften, Geräteassistent und DMX-Ausgänge.
  Fensterinhalte werden im Code für 96 dpi aufgebaut und dann skaliert. }

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Types,
  System.UITypes, Vcl.Controls, Vcl.Graphics, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, PCD.Types,
  PCD.Items, PCD.FixtureType, PCD.Project, PCD.Color, PCD.Output, PCD.Output.ArtNet, App.Controls, App.Controller;

type

  /// Grundlage aller Fenster
  TPcdForm = class(TForm)
  protected
    procedure Build; virtual; abstract;
  public
    constructor Create(AOwner: TComponent); override;
    procedure ScaleForPPI(NewPPI: Integer); override;
    function AddLabel(AParent: TWinControl; const Text: string; X, Y, W: Integer;
      Dim: Boolean = True): TLabel;
    function AddEdit(AParent: TWinControl; X, Y, W: Integer): TEdit;
    function AddCheck(AParent: TWinControl; const Text: string; X, Y, W: Integer): TCheckBox;
    function AddButton(AParent: TWinControl; const Text, Icon: string; X, Y, W: Integer;
      OnClick: TNotifyEvent; Style: TPcdButtonStyle = App.Controls.bsNormal): TPcdButton;
    function AddPanel(AParent: TWinControl; Align: TAlign; Size: Integer; Color: TColor): TPanel;
  end;

  TPcdDialog = class(TPcdForm)
  private
    FButtonX: Integer;
    procedure CloseClick(Sender: TObject);
  protected
    FBar: TPanel;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    /// Schaltflächen von rechts nach links
    function AddBarButton(const Text: string; ModalCode: TModalResult;
      Style: TPcdButtonStyle = App.Controls.bsNormal; OnClick: TNotifyEvent = nil): TPcdButton;
    procedure Setup(const Title: string; W, H: Integer);
    /// OK oder Enter; ohne inherited bleibt der Dialog offen
    procedure Accept; virtual;
  end;

/// Liefert den Index der gewählten Schaltfläche oder -1 bei Abbruch
function AskUser(const Title, Text: string; const Buttons: array of string): Integer;
procedure ShowNote(const Title, Text: string);
function AskText(const Title, Prompt: string; var Value: string): Boolean;
/// Zeiten in Sekunden mit Komma oder Punkt
function ParseSeconds(const Text: string; out Ms: Integer): Boolean;
function SecondsText(Ms: Integer): string;

type
  TSceneProps = record
    Name, Category: string;
    FadeMs, ReleaseMs: Integer;
    WholeLook: Boolean;
  end;

/// Auswahl aus Szenen und Abläufen; Kinds begrenzt die Arten
function ChooseItems(Controller: TController; const Title: string; Kinds: TItemKinds; Multi: Boolean;
  var Ids: TArray<string>; const ExceptId: string = ''): Boolean;
function PickColor(const Title: string; var Color: Integer): Boolean;
/// Tag im Kalender wählen; die Uhrzeit bleibt
function PickDate(var Date: TDateTime): Boolean;
/// Musikdateien auswählen; leer = abgebrochen
function ChooseAudioFiles(Parent: TCustomForm; Multi: Boolean): TArray<string>;

function EditSceneProps(const Title: string; AskLook: Boolean; Categories: TStrings;
  var Props: TSceneProps): Boolean;
procedure ShowAddFixtures(Controller: TController);
procedure ShowOutputs(Controller: TController);
/// Logo, Version und Lizenz
/// Liefert das Kürzel der gewählten Sprache
function ShowAbout: string;

implementation

uses
  PCD.Lang, Winapi.ShellAPI, Winapi.CommCtrl, Winapi.UxTheme, Vcl.ComCtrls, System.Math, System.StrUtils,
  System.Generics.Collections, Vcl.Dialogs, PCD.Media, PCD.Output.Usb, PCD.Output.Serial, App.Theme, App.DeviceEditor;

{ TPcdForm }

constructor TPcdForm.Create(AOwner: TComponent);
begin
  CreateNew(AOwner);
  Position := poDesigned;
  FCurrentPPI := 96;
  PixelsPerInch := 96;
  Color := ColPanel;
  StyleElements := [seBorder];
  Font.Name := TextFont;
  Font.Height := -14;
  Font.Color := ColText;
  Build;
  ScaleForPPI(Screen.PixelsPerInch);
end;

procedure TPcdForm.ScaleForPPI(NewPPI: Integer);
var
  Old, W, H: Integer;
begin
  Old := FCurrentPPI;
  W := Constraints.MinWidth;
  H := Constraints.MinHeight;
  // Bei Fenstern aus CreateNew bleiben hier Merker für das Laden aus einer .dfm stehen. Mit ihnen
  // skaliert die VCL nur den Inhalt, nicht das Fenster
  ScalingFlags := [];
  inherited;
  if FCurrentPPI = Old then
    Exit;
  // Die VCL kürzt die Mindestgröße auf die noch nicht skalierte Fenstergröße. Größer als der
  // Bildschirm darf sie nicht werden
  Constraints.MinWidth := Min(MulDiv(W, FCurrentPPI, Old), Screen.WorkAreaWidth);
  Constraints.MinHeight := Min(MulDiv(H, FCurrentPPI, Old), Screen.WorkAreaHeight);
end;

function TPcdForm.AddLabel(AParent: TWinControl; const Text: string; X, Y, W: Integer;
  Dim: Boolean): TLabel;
begin
  Result := TLabel.Create(Self);
  Result.Parent := AParent;
  Result.AutoSize := False;
  Result.StyleElements := [];
  Result.Transparent := True;
  Result.SetBounds(X, Y, W, 20);
  Result.Caption := Text;
  if Dim then
    Result.Font.Color := ColDim
  else
    Result.Font.Color := ColText;
end;

function TPcdForm.AddEdit(AParent: TWinControl; X, Y, W: Integer): TEdit;
begin
  Result := TEdit.Create(Self);
  Result.Parent := AParent;
  Result.SetBounds(X, Y, W, 27);
  Result.StyleElements := [seBorder];
  Result.Color := ColBack;
end;

function TPcdForm.AddCheck(AParent: TWinControl; const Text: string; X, Y, W: Integer): TCheckBox;
begin
  Result := TCheckBox.Create(Self);
  Result.Parent := AParent;
  Result.SetBounds(X, Y, W, 22);
  Result.Caption := Text;
end;

function TPcdForm.AddButton(AParent: TWinControl; const Text, Icon: string; X, Y, W: Integer;
  OnClick: TNotifyEvent; Style: TPcdButtonStyle): TPcdButton;
begin
  Result := TPcdButton.Create(Self);
  Result.Parent := AParent;
  Result.Caption := Text;
  Result.Icon := Icon;
  Result.Style := Style;
  if W = 0 then
    W := Result.IdealWidth;
  Result.SetBounds(X, Y, W, 34);
  Result.OnClick := OnClick;
end;

function TPcdForm.AddPanel(AParent: TWinControl; Align: TAlign; Size: Integer; Color: TColor): TPanel;
begin
  Result := TPanel.Create(Self);
  Result.Parent := AParent;
  Result.BevelOuter := bvNone;
  Result.ShowCaption := False;
  Result.StyleElements := [];
  Result.ParentBackground := False;
  Result.Color := Color;
  if Align in [alLeft, alRight] then
    Result.Width := Size
  else
    Result.Height := Size;
  Result.Align := Align;
end;

{ TPcdDialog }

procedure TPcdDialog.Setup(const Title: string; W, H: Integer);
begin
  Caption := Title;
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  KeyPreview := True;
  ClientWidth := W;
  ClientHeight := H;
  FBar := AddPanel(Self, alBottom, 54, ColBack);
  FButtonX := W - 12;
end;

function TPcdDialog.AddBarButton(const Text: string; ModalCode: TModalResult;
  Style: TPcdButtonStyle; OnClick: TNotifyEvent): TPcdButton;
var
  B: TPcdButton;
  W: Integer;
begin
  B := AddButton(FBar, Text, '', 0, 10, 0, OnClick, Style);
  W := Max(100, B.Width);
  Dec(FButtonX, W);
  B.SetBounds(FButtonX, 10, W, 34);
  Dec(FButtonX, 8);
  B.Tag := ModalCode;
  if not Assigned(OnClick) then
    B.OnClick := CloseClick;
  Result := B;
end;

procedure TPcdDialog.CloseClick(Sender: TObject);
begin
  if TPcdButton(Sender).Tag = mrOk then
    Accept
  else
    ModalResult := TPcdButton(Sender).Tag;
end;

procedure TPcdDialog.Accept;
begin
  ModalResult := mrOk;
end;

procedure TPcdDialog.KeyDown(var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    Key := 0;
    ModalResult := mrCancel;
  end
  else if (Key = VK_RETURN) and not(ActiveControl is TPcdControl) and
    not((ActiveControl is TComboBox) and TComboBox(ActiveControl).DroppedDown) then
  begin
    Key := 0;
    Accept;
  end;
  inherited;
end;

{ --- Rückfragen --- }

type
  TAskForm = class(TPcdDialog)
  protected
    procedure Build; override;
  public
    class var ATitle, AText, APrompt, AValue: string;
    class var AButtons: TArray<string>;
    var Edit: TEdit;
  end;

procedure TAskForm.Build;
var
  L: TLabel;
  R: TRect;
  I: Integer;
begin
  R := Rect(0, 0, 420, 0);
  Canvas.Font.Name := TextFont;
  Canvas.Font.Height := -14;
  DrawText(Canvas.Handle, PChar(AText), Length(AText), R, DT_CALCRECT or DT_WORDBREAK or DT_NOPREFIX);
  Setup(ATitle, 460, R.Bottom + 100 + IfThen(APrompt <> '', 34, 0));
  L := AddLabel(Self, AText, 20, 20, 420, False);
  L.WordWrap := True;
  L.ShowAccelChar := False;
  L.Height := R.Bottom + 6;
  if APrompt <> '' then
  begin
    Edit := AddEdit(Self, 20, 26 + R.Bottom, 420);
    Edit.Text := AValue;
  end;
  for I := 0 to High(AButtons) do
    if I = 0 then
      AddBarButton(AButtons[I], mrOk, bsPrimary)
    else
      AddBarButton(AButtons[I], 100 + I);
end;

function RunAsk(const Title, Text, Prompt: string; const Buttons: array of string;
  var Value: string): Integer;
var
  F: TAskForm;
  I: Integer;
begin
  TAskForm.ATitle := Title;
  TAskForm.AText := Text;
  TAskForm.APrompt := Prompt;
  TAskForm.AValue := Value;
  TAskForm.AButtons := nil;
  for I := 0 to High(Buttons) do
    TAskForm.AButtons := TAskForm.AButtons + [Buttons[I]];
  F := TAskForm.Create(Screen.ActiveCustomForm);
  try
    if F.Edit <> nil then
      F.ActiveControl := F.Edit;
    I := F.ShowModal;
    Result := -1;
    if I = mrOk then
      Result := 0
    else if I > 100 then
      Result := I - 100;
    if F.Edit <> nil then
      Value := Trim(F.Edit.Text);
  finally
    F.Free;
  end;
end;

function AskUser(const Title, Text: string; const Buttons: array of string): Integer;
var
  Dummy: string;
begin
  Result := RunAsk(Title, Text, '', Buttons, Dummy);
end;

procedure ShowNote(const Title, Text: string);
begin
  AskUser(Title, Text, [Tr('OK')]);
end;

function AskText(const Title, Prompt: string; var Value: string): Boolean;
begin
  Result := (RunAsk(Title, Prompt, Prompt, [Tr('OK'), Tr('Abbrechen')], Value) = 0) and (Value <> '');
end;

function ParseSeconds(const Text: string; out Ms: Integer): Boolean;
var
  V: Double;
  FS: TFormatSettings;
begin
  FS := TFormatSettings.Invariant;
  Result := TryStrToFloat(Trim(Text).Replace(',', '.'), V, FS) and (V >= 0) and (V <= 3600);
  if Result then
    Ms := Round(V * 1000);
end;

function SecondsText(Ms: Integer): string;
begin
  Result := FormatFloat('0.###', Ms / 1000);
end;

{ --- Info --- }

type
  TAboutForm = class(TPcdDialog)
  protected
    procedure Build; override;
    procedure LicenseClick(Sender: TObject);
  public
    Choice: TComboBox;
    Languages: TArray<TLanguage>;
  end;

/// Neben dem Programm heißt die Datei "Lizenz.txt", in der Entwicklungsumgebung "LICENSE"
function LicenseFile: string;
begin
  Result := FindAsset('Lizenz.txt');
  if Result = '' then
    Result := FindAsset('LICENSE');
end;

procedure TAboutForm.Build;
var
  Major, Minor, Release: Cardinal;
  Version: string;
  L: TLanguage;
begin
  Setup(Tr('Über PC_DIMMER'), 460, 310);
  Color := ColBack;
  with TPcdLogo.Create(Self) do
  begin
    Parent := Self;
    BackColor := ColBack;
    SetBounds(36, 28, 388, 86);
  end;
  Version := '6';
  if GetProductVersion(ParamStr(0), Major, Minor, Release) then
    Version := Format('%d.%d.%d', [Major, Minor, Release]);
  AddLabel(Self, Tr('Version ') + Version, 40, 128, 380);
  AddLabel(Self, Tr('Lichtsteuerung für kleine Bühnen und Feste'), 40, 152, 380);
  AddLabel(Self, Tr('Freie Software unter der GNU General Public License'), 40, 176, 380);
  // Auch wer die eingestellte Sprache nicht versteht, soll die Auswahl finden
  AddLabel(Self, IfThen(Language = 'en', 'Language', Tr('Sprache') + ' / Language'), 40, 215, 170);
  Choice := TComboBox.Create(Self);
  Choice.Parent := Self;
  Choice.Style := csDropDownList;
  Choice.SetBounds(220, 210, 200, 27);
  Choice.StyleElements := [seBorder];
  Choice.Color := ColPanel;
  Languages := LanguagesIn(LanguageTable);
  for L in Languages do
    if L.Code = Language then
      Choice.ItemIndex := Choice.Items.Add(L.Name)
    else
      Choice.Items.Add(L.Name);
  AddBarButton(Tr('Schließen'), mrCancel, bsPrimary);
  if LicenseFile <> '' then
    AddBarButton(Tr('Lizenz lesen'), 0, App.Controls.bsNormal, LicenseClick);
end;

procedure TAboutForm.LicenseClick(Sender: TObject);
begin
  ShellExecute(Handle, nil, 'notepad.exe', PChar('"' + LicenseFile + '"'), nil, SW_SHOWNORMAL);
end;

function ShowAbout: string;
begin
  Result := Language;
  with TAboutForm.Create(Screen.ActiveCustomForm) do
    try
      ShowModal;
      if Choice.ItemIndex >= 0 then
        Result := Languages[Choice.ItemIndex].Code;
    finally
      Free;
    end;
end;

{ --- Auswahl von Szenen und Abläufen --- }

type
  TChooseForm = class(TPcdDialog)
  private
    FItems: TArray<TPcdItem>;
    FSearch: TEdit;
    procedure SearchChange(Sender: TObject);
    procedure ListSelect(Sender: TObject);
  protected
    procedure Build; override;
    procedure Accept; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure ItemActivate(Sender: TObject; const Id: string);
  public
    List: TPcdList;
    /// Auch Gewähltes, das die Suche gerade ausblendet, in der Reihenfolge des Anklickens
    Chosen: TArray<string>;
    procedure Fill(const Items: TArray<TPcdItem>; const Ids: TArray<string>);
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  end;

procedure TChooseForm.Build;
var
  P: TPanel;
begin
  Setup('', 460, 560);
  P := AddPanel(Self, alTop, 48, ColPanel);
  FSearch := AddEdit(P, 12, 11, 436);
  FSearch.TextHint := Tr('Suchen: Name oder Kategorie');
  FSearch.OnChange := SearchChange;
  List := TPcdList.Create(Self);
  List.Parent := Self;
  List.Align := alClient;
  List.OnActivate := ItemActivate;
  List.OnSelect := ListSelect;
  AddBarButton(Tr('Übernehmen'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
  ActiveControl := FSearch;
end;

procedure TChooseForm.Fill(const Items: TArray<TPcdItem>; const Ids: TArray<string>);
begin
  FItems := Items;
  Chosen := Ids;
  SearchChange(nil);
end;

procedure TChooseForm.SearchChange(Sender: TObject);
var
  I, Header: TPcdItem;
  Shown: TArray<TPcdItem>;
  Word, Kind: string;
  Match, WithHeader: Boolean;
begin
  WithHeader := False;
  for I in FItems do
  begin
    if I.Header then
    begin
      Header := I;
      Kind := I.Title;
      WithHeader := False;
      Continue;
    end;
    // Jedes eingegebene Wort muss vorkommen, die Reihenfolge ist egal
    Match := True;
    for Word in string(FSearch.Text).ToLower.Split([' ']) do
      Match := Match and ((Word = '') or (I.Title + ' ' + I.Sub + ' ' + Kind).ToLower.Contains(Word));
    if not Match then
      Continue;
    if not WithHeader then
      Shown := Shown + [Header];
    WithHeader := True;
    Shown := Shown + [I];
  end;
  if FItems = nil then
    List.EmptyText := Tr('Es gibt noch nichts zum Auswählen. Lege zuerst unter "Programmieren" Szenen an.')
  else
    List.EmptyText := Tr('Nichts gefunden.');
  List.SetSelection(Chosen);
  List.SetItems(Shown); // verwirft Gewähltes, das nicht zu sehen ist
  if (List.Selection = nil) and not List.Toggle and (Trim(FSearch.Text) <> '') and (Shown <> nil) then
    List.SetSelection([Shown[1].Id]); // Enter übernimmt den ersten Treffer
  List.SetSelection(List.Selection, True);
end;

procedure TChooseForm.ListSelect(Sender: TObject);
var
  Id: string;
  I: TPcdItem;
  Keep: TArray<string>;
  Visible: Boolean;
begin
  if not List.Toggle then
  begin
    Chosen := List.Selection;
    Exit;
  end;
  for Id in Chosen do
  begin
    Visible := False;
    for I in List.Items do
      Visible := Visible or (I.Id = Id);
    if not Visible or MatchStr(Id, List.Selection) then
      Keep := Keep + [Id];
  end;
  for Id in List.Selection do
    if not MatchStr(Id, Keep) then
      Keep := Keep + [Id];
  Chosen := Keep;
end;

procedure TChooseForm.Accept;
begin
  if not List.Toggle then
    Chosen := List.Selection;
  if List.Toggle or (Chosen <> nil) then
    inherited;
end;

procedure TChooseForm.KeyDown(var Key: Word; Shift: TShiftState);
begin
  if (ActiveControl = FSearch) and (Key in [VK_UP, VK_DOWN]) then
  begin
    if List.Toggle then
      List.SetFocus
    else
      SendMessage(List.Handle, WM_KEYDOWN, Key, 0);
    Key := 0;
  end;
  inherited;
end;

function TChooseForm.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  List.WheelScroll(WheelDelta);
  Result := True;
end;

procedure TChooseForm.ItemActivate(Sender: TObject; const Id: string);
begin
  if not List.Toggle then
  begin
    List.SetSelection([Id]);
    Accept;
  end;
end;

function ChooseItems(Controller: TController; const Title: string; Kinds: TItemKinds; Multi: Boolean;
  var Ids: TArray<string>; const ExceptId: string): Boolean;
const
  Plural: array [TItemKind] of string = ('Szenen', 'Sequenzen', 'Effekte', 'Lichtpunkte', 'Cuelisten', 'Zeitleisten', 'Audioszenen', 'Zeitsteuerungen');
var
  F: TChooseForm;
  Items: TArray<TPcdItem>;
  I: TPcdItem;
  K: TItemKind;
  S: TShowItem;
  Any: Boolean;
begin
  for K := Low(TItemKind) to High(TItemKind) do
  begin
    Any := False;
    for S in Controller.Engine.Project.AllItems do
      if (S.Kind = K) and (K in Kinds) and (S.Id <> ExceptId) then
      begin
        I := Default(TPcdItem);
        if not Any then
        begin
          I.Id := '#' + Tr(Plural[K]);
          I.Title := Tr(Plural[K]);
          I.Header := True;
          Items := Items + [I];
          I := Default(TPcdItem);
          Any := True;
        end;
        I.Id := S.Id;
        I.Title := S.Name;
        I.Sub := S.Category;
        I.Colors := Controller.ItemColors(S);
        Items := Items + [I];
      end;
  end;
  F := TChooseForm.Create(Screen.ActiveCustomForm);
  try
    F.Caption := Title;
    F.List.Toggle := Multi;
    F.List.MultiSelect := Multi;
    F.Fill(Items, Ids);
    Result := F.ShowModal = mrOk;
    if Result then
      Ids := F.Chosen;
  finally
    F.Free;
  end;
end;

{ --- Datum wählen --- }

type
  TDateForm = class(TPcdDialog)
  protected
    procedure Build; override;
    procedure CalendarDouble(Sender: TObject);
    procedure DoShow; override;
  public
    Calendar: TMonthCalendar;
  end;

procedure TDateForm.Build;
begin
  Setup(Tr('Datum wählen'), 300, 290);
  Calendar := TMonthCalendar.Create(Self);
  Calendar.Parent := Self;
  Calendar.SetBounds(12, 12, 276, 212);
  Calendar.OnDblClick := CalendarDouble;
  AddBarButton(Tr('Übernehmen'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
end;

procedure TDateForm.DoShow;
var
  R: TRect;
begin
  inherited;
  // Ohne das helle Design von Windows gelten die eigenen Farben
  SetWindowTheme(Calendar.Handle, '', '');
  Calendar.CalColors.BackColor := ColPanel;
  Calendar.CalColors.MonthBackColor := ColPanel;
  Calendar.CalColors.TextColor := ColText;
  Calendar.CalColors.TitleBackColor := ColAccent; // auch die Schrift der Wochentage
  Calendar.CalColors.TitleTextColor := ColBack;
  Calendar.CalColors.TrailingTextColor := ColDim;
  if SendMessage(Calendar.Handle, MCM_GETMINREQRECT, 0, LPARAM(@R)) <> 0 then
  begin
    // Die Größe hängt von Sprache und Schrift ab
    ClientWidth := Max(ClientWidth, R.Width + 2 * Calendar.Left);
    ClientHeight := R.Height + 2 * Calendar.Top + FBar.Height;
    Calendar.SetBounds((ClientWidth - R.Width) div 2, Calendar.Top, R.Width, R.Height);
  end;
end;

procedure TDateForm.CalendarDouble(Sender: TObject);
begin
  Accept;
end;

function PickDate(var Date: TDateTime): Boolean;
var
  F: TDateForm;
begin
  F := TDateForm.Create(Screen.ActiveCustomForm);
  try
    F.Calendar.Date := Trunc(Date);
    Result := F.ShowModal = mrOk;
    if Result then
      Date := Trunc(F.Calendar.Date) + Frac(Date);
  finally
    F.Free;
  end;
end;

{ --- Farbe wählen --- }

type
  TColorForm = class(TPcdDialog)
  protected
    procedure Build; override;
    procedure PickerColor(Sender: TObject; const C: TRGB);
  public
    Picker: TPcdColorPicker;
    Color: Integer;
  end;

procedure TColorForm.Build;
begin
  Setup(Tr('Farbe'), 380, 360);
  Picker := TPcdColorPicker.Create(Self);
  Picker.Parent := Self;
  Picker.SetBounds(16, 16, 348, 280);
  Picker.OnColor := PickerColor;
  AddBarButton(Tr('Übernehmen'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
end;

procedure TColorForm.PickerColor(Sender: TObject; const C: TRGB);
begin
  Color := C.ToInt;
end;

function PickColor(const Title: string; var Color: Integer): Boolean;
var
  F: TColorForm;
begin
  F := TColorForm.Create(Screen.ActiveCustomForm);
  try
    F.Caption := Title;
    F.Color := Color;
    if Color >= 0 then
      F.Picker.ShowColor(TRGB.FromInt(Color))
    else
      F.Color := $FFFFFF;
    Result := F.ShowModal = mrOk;
    if Result then
      Color := F.Color;
  finally
    F.Free;
  end;
end;

function ChooseAudioFiles(Parent: TCustomForm; Multi: Boolean): TArray<string>;
var
  D: TOpenDialog;
begin
  Result := nil;
  D := TOpenDialog.Create(nil);
  try
    D.Filter := Tr('Musik|*') + StringReplace(AudioExtensions, ';', ';*', [rfReplaceAll]);
    D.Options := D.Options + [ofFileMustExist];
    if Multi then
      D.Options := D.Options + [ofAllowMultiSelect];
    if D.Execute(Parent.Handle) then
      Result := D.Files.ToStringArray;
  finally
    D.Free;
  end;
end;

{ --- Szeneneigenschaften --- }

type
  TSceneForm = class(TPcdDialog)
  protected
    procedure Build; override;
    procedure Accept; override;
  public
    class var AskLook: Boolean;
    class var ATitle: string;
    var NameEdit, FadeEdit, ReleaseEdit: TEdit;
    Category: TComboBox;
    Direct, Whole: TRadioButton;
  end;

procedure TSceneForm.Build;
begin
  Setup(ATitle, 440, IfThen(AskLook, 318, 234));
  AddLabel(Self, Tr('Name'), 20, 16, 200);
  NameEdit := AddEdit(Self, 20, 36, 400);
  AddLabel(Self, Tr('Kategorie (freiwillig, ordnet die Tasten)'), 20, 72, 400);
  Category := TComboBox.Create(Self);
  Category.Parent := Self;
  Category.SetBounds(20, 92, 400, 27);
  Category.StyleElements := [seBorder];
  Category.Color := ColBack;
  AddLabel(Self, Tr('Einblenden (Sekunden)'), 20, 128, 190);
  FadeEdit := AddEdit(Self, 20, 148, 190);
  AddLabel(Self, Tr('Ausblenden (Sekunden)'), 230, 128, 190);
  ReleaseEdit := AddEdit(Self, 230, 148, 190);
  if AskLook then
  begin
    Direct := TRadioButton.Create(Self);
    Direct.Parent := Self;
    Direct.SetBounds(20, 192, 400, 22);
    Direct.Caption := Tr('Nur die gerade eingestellten Werte speichern');
    Direct.Checked := True;
    Whole := TRadioButton.Create(Self);
    Whole.Parent := Self;
    Whole.SetBounds(20, 220, 400, 22);
    Whole.Caption := Tr('Das ganze sichtbare Bühnenbild speichern');
  end;
  AddBarButton(Tr('Speichern'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
  ActiveControl := NameEdit;
end;

procedure TSceneForm.Accept;
var
  Ms: Integer;
begin
  if Trim(NameEdit.Text) = '' then
    ShowNote(Tr('Szene'), Tr('Gib der Szene einen Namen.'))
  else if not ParseSeconds(FadeEdit.Text, Ms) or not ParseSeconds(ReleaseEdit.Text, Ms) then
    ShowNote(Tr('Szene'), Tr('Die Zeiten müssen Zahlen zwischen 0 und 3600 sein, zum Beispiel 1,5.'))
  else
    inherited;
end;

function EditSceneProps(const Title: string; AskLook: Boolean; Categories: TStrings;
  var Props: TSceneProps): Boolean;
var
  F: TSceneForm;
begin
  TSceneForm.AskLook := AskLook;
  TSceneForm.ATitle := Title;
  F := TSceneForm.Create(Screen.ActiveCustomForm);
  try
    F.NameEdit.Text := Props.Name;
    F.Category.Items.Assign(Categories);
    F.Category.Text := Props.Category;
    F.FadeEdit.Text := SecondsText(Props.FadeMs);
    F.ReleaseEdit.Text := SecondsText(Props.ReleaseMs);
    Result := F.ShowModal = mrOk;
    if Result then
    begin
      Props.Name := Trim(F.NameEdit.Text);
      Props.Category := Trim(F.Category.Text);
      ParseSeconds(F.FadeEdit.Text, Props.FadeMs);
      ParseSeconds(F.ReleaseEdit.Text, Props.ReleaseMs);
      Props.WholeLook := AskLook and F.Whole.Checked;
    end;
  finally
    F.Free;
  end;
end;

{ --- Geräteassistent --- }

type
  /// Belegung eines Universums als 32 × 16 Felder
  TAddressMap = class(TPcdControl)
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    Used: array [0 .. UniverseSize - 1] of Boolean;
    First, Count, Step: Integer;
    OnPick: TPcdValueEvent;
  end;

  TPreview = class(TPcdControl)
  protected
    procedure Paint; override;
  public
    FixtureType: TFixtureType;
  end;

  TAddForm = class(TPcdDialog)
  private
    FSearch, FCount, FName, FUniverse, FAddress: TEdit;
    FGroup: TCheckBox;
    FList: TPcdList;
    FPreview: TPreview;
    FMap: TAddressMap;
    FInfo: TLabel;
    FNameEdited, FUpdating, FAddressEdited: Boolean;
    FType: TFixtureType;
    FEditBtn, FCopyBtn, FDeleteBtn: TPcdButton;
    procedure SearchChange(Sender: TObject);
    procedure SelectType(Sender: TObject);
    procedure TypeActivated(Sender: TObject; const Id: string);
    procedure NewDevice(Sender: TObject);
    procedure EditDeviceClick(Sender: TObject);
    procedure CopyDevice(Sender: TObject);
    procedure DeleteDeviceClick(Sender: TObject);
    procedure RunEditor(Source: TFixtureType; Mode: Integer);
    procedure InputChange(Sender: TObject);
    procedure MapPick(Sender: TObject; Value: Double);
    procedure UpdateInfo;
    function ReadOptions(out O: TAddFixtureOptions; out Error: string): Boolean;
  protected
    procedure Build; override;
    procedure Accept; override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    class var Controller: TController;
  end;

procedure TAddressMap.Paint;
var
  I: Integer;
  W, H: Double;
  R: TRect;
  C: TColor;
  Mine: Boolean;
begin
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(ClientRect);
  W := Width / 32;
  H := Height / 16;
  for I := 0 to UniverseSize - 1 do
  begin
    R := Rect(Round((I mod 32) * W), Round((I div 32) * H), Round((I mod 32 + 1) * W) - 1,
      Round((I div 32 + 1) * H) - 1);
    Mine := (First >= 0) and (I >= First) and (I < First + Count * Step);
    if Mine and Used[I] then
      C := ColDanger
    else if Mine then
      C := IfThen(Odd((I - First) div Step), Blend(ColAccent, clBlack, 0.3), ColAccent)
    else if Used[I] then
      C := ColDim
    else
      C := ColRaised;
    Canvas.Brush.Color := C;
    Canvas.FillRect(R);
  end;
end;

procedure TAddressMap.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Assigned(OnPick) then
    OnPick(Self, EnsureRange(Y * 16 div Max(1, Height), 0, 15) * 32 + EnsureRange(X * 32 div Max(1, Width), 0, 31));
end;

procedure TPreview.Paint;
var
  C: TFixtureChannel;
  T: string;
begin
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(ClientRect);
  if FixtureType = nil then
    Exit;
  DrawImage(Canvas, Rect(0, 0, S(84), S(84)), FixtureImageFile(FixtureType.Image));
  Text(Rect(S(98), 0, Width, S(24)), FixtureType.Name, 17, ColText, 0, True);
  T := FixtureType.Vendor + '  ·  ' + FixtureType.ChannelCount.ToString + Tr(' Kanäle');
  if FixtureType.CellCount > 1 then
    T := T + Format(Tr(' × %d Zellen = %d'), [FixtureType.CellCount, FixtureType.Footprint]);
  Text(Rect(S(98), S(24), Width, S(44)), T, 13, ColDim);
  T := '';
  for C in FixtureType.Channels do
    T := T + IfThen(T = '', '', ', ') + C.Name;
  Text(Rect(S(98), S(46), Width, S(90)), T, 12, ColDim, DT_WORDBREAK);
end;

procedure TAddForm.Build;
begin
  Setup(Tr('Geräte hinzufügen'), 860, 590);
  FSearch := AddEdit(Self, 16, 16, 320);
  FSearch.TextHint := Tr('Suchen: Hersteller oder Gerät');
  FSearch.OnChange := SearchChange;
  FList := TPcdList.Create(Self);
  FList.Parent := Self;
  FList.BackColor := ColBack;
  FList.SetBounds(16, 52, 320, 430);
  FList.EmptyText := Tr('Kein passendes Gerät. Mit "Neu" kannst du es selbst beschreiben.');
  AddButton(Self, Tr('Neu'), IcAdd, 16, 490, 96, NewDevice);
  FEditBtn := AddButton(Self, Tr('Ändern'), IcEdit, 116, 490, 94, EditDeviceClick);
  FCopyBtn := AddButton(Self, Tr('Kopie'), IcCopy, 214, 490, 80, CopyDevice);
  FDeleteBtn := AddButton(Self, '', IcDelete, 296, 490, 40, DeleteDeviceClick);
  FDeleteBtn.Hint := Tr('Eigenes Gerät löschen');
  FDeleteBtn.ShowHint := True;
  FList.OnSelect := SelectType;
  FList.OnActivate := TypeActivated;

  FPreview := TPreview.Create(Self);
  FPreview.Parent := Self;
  FPreview.SetBounds(360, 16, 484, 94);

  AddLabel(Self, Tr('Anzahl'), 360, 122, 90);
  FCount := AddEdit(Self, 360, 142, 90);
  FCount.Text := '1';
  FCount.NumbersOnly := True;
  AddLabel(Self, Tr('Name'), 466, 122, 200);
  FName := AddEdit(Self, 466, 142, 378);
  AddLabel(Self, Tr('Universum'), 360, 180, 90);
  FUniverse := AddEdit(Self, 360, 200, 90);
  FUniverse.NumbersOnly := True;
  AddLabel(Self, Tr('DMX-Adresse'), 466, 180, 120);
  FAddress := AddEdit(Self, 466, 200, 90);
  FAddress.NumbersOnly := True;
  FGroup := AddCheck(Self, Tr('Gleich als Gruppe anlegen'), 590, 203, 250);
  FGroup.Checked := True;

  AddLabel(Self, Tr('Belegung des Universums (Anklicken setzt die Startadresse)'), 360, 240, 480);
  FMap := TAddressMap.Create(Self);
  FMap.Parent := Self;
  FMap.SetBounds(360, 262, 484, 200);
  FMap.OnPick := MapPick;
  FInfo := AddLabel(Self, '', 360, 470, 484, False);
  FInfo.WordWrap := True;
  FInfo.Height := 54;

  AddBarButton(Tr('Hinzufügen'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
  FCount.OnChange := InputChange;
  FName.OnChange := InputChange;
  FUniverse.OnChange := InputChange;
  FAddress.OnChange := InputChange;
  ActiveControl := FSearch;
end;

procedure TAddForm.SearchChange(Sender: TObject);
var
  T: TFixtureType;
  Items: TArray<TPcdItem>;
  I: TPcdItem;
begin
  for T in Controller.DeviceLibrary.Search(FSearch.Text) do
  begin
    I := Default(TPcdItem);
    I.Id := T.Key;
    I.Title := T.Name;
    I.Sub := Format(Tr('%s · %d Kanäle'), [T.Vendor, T.Footprint]);
    I.Image := FixtureImageFile(T.Image);
    Items := Items + [I];
  end;
  FList.SetItems(Items);
  if (FList.SelectedId = '') and (Items <> nil) then
    FList.SetSelection([Items[0].Id]);
  SelectType(nil);
end;

procedure TAddForm.SelectType(Sender: TObject);
var
  T: TFixtureType;
begin
  FType := nil;
  for T in Controller.DeviceLibrary.Types do
    if T.Key = FList.SelectedId then
      FType := T;
  FEditBtn.Enabled := FType <> nil;
  FCopyBtn.Enabled := FType <> nil;
  FDeleteBtn.Enabled := Controller.IsOwnDevice(FType);
  FPreview.FixtureType := FType;
  FPreview.Invalidate;
  if (FType <> nil) and not FNameEdited then
  begin
    FUpdating := True;
    FName.Text := FType.Name;
    FUpdating := False;
  end;
  UpdateInfo;
end;

procedure TAddForm.TypeActivated(Sender: TObject; const Id: string);
begin
  Accept;
end;

procedure TAddForm.RunEditor(Source: TFixtureType; Mode: Integer);
var
  Key: string;
begin
  if not EditDevice(Controller, Source, TDeviceEditMode(Mode), nil, Key) then
    Exit;
  FNameEdited := False;
  FSearch.Text := '';
  SearchChange(nil);
  FList.SetSelection([Key], True);
  SelectType(nil);
end;

procedure TAddForm.NewDevice(Sender: TObject);
begin
  RunEditor(nil, Ord(demNew));
end;

procedure TAddForm.EditDeviceClick(Sender: TObject);
begin
  if FType <> nil then
    RunEditor(FType, Ord(demEdit));
end;

procedure TAddForm.CopyDevice(Sender: TObject);
begin
  if FType <> nil then
    RunEditor(FType, Ord(demCopy));
end;

procedure TAddForm.DeleteDeviceClick(Sender: TObject);
begin
  if (FType = nil) or (AskUser(Tr('Gerät löschen'), Format(Tr('"%s" aus deiner Gerätebibliothek löschen? ' +
    'Projekte, die das Gerät schon benutzen, funktionieren weiter.'), [FType.Name]), [Tr('Löschen'), Tr('Abbrechen')]) <> 0) then
    Exit;
  Controller.DeleteDevice(FType.Key);
  FType := nil;
  SearchChange(nil);
end;

procedure TAddForm.InputChange(Sender: TObject);
begin
  if FUpdating then
    Exit;
  if Sender = FName then
    FNameEdited := FName.Text <> '';
  if (Sender = FAddress) or (Sender = FUniverse) then
    FAddressEdited := True;
  UpdateInfo;
end;

procedure TAddForm.MapPick(Sender: TObject; Value: Double);
begin
  FAddress.Text := (Round(Value) + 1).ToString;
end;

function TAddForm.ReadOptions(out O: TAddFixtureOptions; out Error: string): Boolean;
begin
  Error := '';
  O.Count := StrToIntDef(FCount.Text, 0);
  O.Name := Trim(FName.Text);
  O.Universe := StrToIntDef(FUniverse.Text, 0) - 1;
  O.Address := StrToIntDef(FAddress.Text, 0) - 1;
  O.CreateGroup := FGroup.Checked;
  if FType = nil then
    Error := Tr('Wähle links ein Gerät aus.')
  else if not InRange(O.Count, 1, 200) then
    Error := Tr('Die Anzahl muss zwischen 1 und 200 liegen.')
  else if O.Name = '' then
    Error := Tr('Gib einen Namen ein.')
  else if not InRange(O.Universe, 0, 32767) then
    Error := Tr('Das Universum muss mindestens 1 sein.')
  else if not InRange(O.Address, 0, UniverseSize - 1) then
    Error := Tr('Die Adresse muss zwischen 1 und 512 liegen.');
  Result := Error = '';
end;

procedure TAddForm.UpdateInfo;
var
  O: TAddFixtureOptions;
  Error: string;
  F: TFixture;
  I, U, A: Integer;
begin
  if (FType <> nil) and not FAddressEdited then
  begin
    // Vorschlag: erste Lücke, in die möglichst alle Geräte zusammen passen
    I := EnsureRange(StrToIntDef(FCount.Text, 1), 1, 200) * FType.Footprint;
    Controller.Engine.Project.FindFreeAddress(Min(UniverseSize, I), U, A);
    if I > UniverseSize then
      Controller.Engine.Project.FindFreeAddress(FType.Footprint, U, A);
    FUpdating := True;
    FUniverse.Text := (U + 1).ToString;
    FAddress.Text := (A + 1).ToString;
    FUpdating := False;
  end;
  FillChar(FMap.Used, SizeOf(FMap.Used), 0);
  FMap.First := -1;
  if ReadOptions(O, Error) then
  begin
    for F in Controller.Engine.Project.Fixtures do
      if F.Universe = O.Universe then
        for I := F.Address to Min(UniverseSize - 1, F.LastAddress) do
          FMap.Used[I] := True;
    FMap.First := O.Address;
    FMap.Count := O.Count;
    FMap.Step := FType.Footprint;
    Error := Controller.CheckAddress(FType, O.Count, O.Universe, O.Address);
    if Error <> '' then
      Error := Error + Tr(' Betroffene Geräte kommen automatisch an die nächste freie Stelle.')
    else if O.Count = 1 then
      Error := Format(Tr('Stelle am Gerät die DMX-Adresse %d ein.'), [O.Address + 1])
    else
      Error := Format(Tr('Stelle an den Geräten die DMX-Adressen %d, %d%s ein.'), [O.Address + 1,
        O.Address + 1 + FType.Footprint, IfThen(O.Count > 2, ', … ' +
        (O.Address + 1 + (O.Count - 1) * FType.Footprint).ToString, '')]);
  end;
  FInfo.Caption := Error;
  FMap.Invalidate;
end;

procedure TAddForm.Accept;
var
  O: TAddFixtureOptions;
  Error: string;
begin
  if not ReadOptions(O, Error) then
  begin
    ShowNote(Tr('Geräte hinzufügen'), Error);
    Exit;
  end;
  Controller.AddFixtures(FType, O);
  inherited;
end;

function TAddForm.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  FList.WheelScroll(WheelDelta);
  Result := True;
end;

procedure ShowAddFixtures(Controller: TController);
var
  F: TAddForm;
begin
  TAddForm.Controller := Controller;
  F := TAddForm.Create(Screen.ActiveCustomForm);
  try
    F.SearchChange(nil);
    F.ShowModal;
  finally
    F.Free;
  end;
end;

{ --- DMX-Ausgänge --- }

type
  TOutputForm = class(TPcdDialog)
  private
    FList: TPcdList;
    FPage: TPanel;
    FName, FHost, FFirst, FCount, FPort: TEdit;
    FEnabled: TCheckBox;
    FSerial: TComboBox;
    FHostLabel, FCountLabel, FPortLabel, FHelp, FStatus: TLabel;
    FSearch: TPcdButton;
    FFound: TPcdList;
    FTimer: TTimer;
    FUpdating: Boolean;
    FNodes: TArray<TArtNetNode>;
    FSearching: Boolean;
    function Current: TOutputConfig;
    procedure FillList;
    procedure ShowCurrent(Sender: TObject);
    procedure Apply(Sender: TObject);
    procedure AddOutput(const Driver, AName: string);
    procedure AddClick(Sender: TObject);
    procedure FillPorts(const Selected: string);
    procedure DeleteOutput(Sender: TObject);
    procedure StartSearch(Sender: TObject);
    procedure SearchDone(const Nodes: TArray<TArtNetNode>; const Interfaces: TArray<TUsbInterface>;
      const Error: string);
    procedure FoundSelected(Sender: TObject);
    procedure Tick(Sender: TObject);
  protected
    procedure Build; override;
    procedure Accept; override;
    procedure DoClose(var Action: TCloseAction); override;
  public
    class var Controller: TController;
  end;

type
  TDriverKind = (dkNetwork, dkUsb, dkSerial);

  TDriverInfo = record
    Key, Name, Title: string;
    Kind: TDriverKind;
    Help: string;
  end;

const
  UsbHelp = 'Bei nur einem Interface kann alles so bleiben. Mit fester Seriennummer ' +
    'bleibt die Zuordnung auch an einer anderen USB-Buchse gleich.';
  ComHelp = 'Bei nur einem USB-Interface kann alles so bleiben, sonst wähle hier seinen Anschluss. ' +
    'Der Name steht auch im Geräte-Manager von Windows unter "Anschlüsse".';
  DriverInfos: array [0 .. 8] of TDriverInfo = (
    (Key: 'artnet'; Name: 'Art-Net'; Title: 'Art-Net (Netzwerk)'; Kind: dkNetwork;
     Help: 'Die Art-Net-Adresse beginnt bei 0 und muss mit der Einstellung am Gerät ' +
       'übereinstimmen (Net × 256 + Subnet × 16 + Universe).'),
    (Key: 'fx5'; Name: 'DE-Interface'; Title: 'DE-Interface / FX5 (USB)'; Kind: dkUsb;
     Help: UsbHelp),
    (Key: 'nodleu1'; Name: 'Nodle U1'; Title: 'Nodle U1 / R4S (USB)'; Kind: dkUsb;
     Help: UsbHelp),
    (Key: 'dmx4all'; Name: 'DMX4ALL'; Title: 'DMX4ALL (USB oder seriell)'; Kind: dkSerial; Help: ComHelp),
    (Key: 'enttecpro'; Name: 'Enttec Pro'; Title: 'Enttec DMX USB Pro'; Kind: dkSerial; Help: ComHelp),
    (Key: 'enttecopen'; Name: 'Enttec Open'; Title: 'Enttec Open DMX USB'; Kind: dkSerial; Help: ComHelp),
    (Key: 'eurolitepro'; Name: 'Eurolite Pro'; Title: 'Eurolite USB-DMX512-PRO'; Kind: dkSerial; Help: ComHelp),
    (Key: 'eurolitepro2'; Name: 'Eurolite Pro 2'; Title: 'Eurolite USB-DMX512-PRO MK2'; Kind: dkSerial; Help: ComHelp),
    (Key: 'minidmx'; Name: 'MiniDMX'; Title: 'MiniDMX (seriell)'; Kind: dkSerial; Help: ComHelp));

function DriverInfo(const Driver: string): TDriverInfo;
var
  I: TDriverInfo;
begin
  for I in DriverInfos do
    if I.Key = Driver then
    begin
      Result := I;
      Result.Title := Tr(I.Title);
      Result.Help := Tr(I.Help);
      Exit;
    end;
  // Aus einer neueren Programmversion
  Result := Default(TDriverInfo);
  Result.Key := Driver;
  Result.Name := Driver;
  Result.Title := Driver;
  Result.Kind := dkUsb;
end;

function DriverTitle(const Driver: string): string;
begin
  Result := DriverInfo(Driver).Title;
end;

function StatusText(C: TOutputConfig; const S: TOutputStatus): string;
begin
  if not C.Enabled then
    Exit(Tr('Ausgeschaltet'));
  case S.State of
    osRunning: Result := Format(Tr('Läuft, %d Pakete gesendet'), [S.PacketsSent]);
    osConnecting: Result := Tr('Verbindet …');
    osError: Result := S.Message;
  else
    Result := Tr('Nicht gestartet');
  end;
end;

procedure TOutputForm.Build;
var
  P: TPanel;
  I: Integer;
begin
  Setup(Tr('DMX-Ausgänge'), 820, 560);
  FList := TPcdList.Create(Self);
  FList.Parent := Self;
  FList.BackColor := ColBack;
  FList.SetBounds(16, 16, 300, 236);
  FList.EmptyText := Tr('Noch kein Ausgang. Füge unten dein DMX-Interface hinzu.');
  FList.OnSelect := ShowCurrent;
  AddLabel(Self, Tr('Hinzufügen'), 16, 262, 200);
  for I := 0 to High(DriverInfos) do
    AddButton(Self, DriverInfos[I].Name, IcAdd, 16 + I mod 2 * 154, 284 + I div 2 * 40, 146, AddClick).Tag := I;
  AddButton(Self, Tr('Entfernen'), IcDelete, 170, 444, 146, DeleteOutput);

  P := AddPanel(Self, alNone, 1, ColPanel);
  P.SetBounds(336, 12, 470, 484);
  FPage := P;
  FEnabled := AddCheck(P, Tr('Ausgang eingeschaltet'), 0, 4, 300);
  AddLabel(P, Tr('Name'), 0, 34, 200);
  FName := AddEdit(P, 0, 54, 450);
  FHostLabel := AddLabel(P, Tr('IP-Adresse (255.255.255.255 = an alle)'), 0, 90, 300);
  FHost := AddEdit(P, 0, 110, 220);
  FSerial := TComboBox.Create(Self);
  FSerial.Parent := P;
  FSerial.Style := csDropDownList;
  FSerial.SetBounds(0, 110, 220, 27);
  FSerial.StyleElements := [seBorder];
  FSerial.Color := ColBack;
  FSearch := AddButton(P, Tr('Im Netz suchen'), IcSearch, 232, 106, 160, StartSearch);
  AddLabel(P, Tr('Ab Universum'), 0, 146, 140);
  FFirst := AddEdit(P, 0, 166, 130);
  FCountLabel := AddLabel(P, Tr('Anzahl Universen'), 160, 146, 140);
  FCount := AddEdit(P, 160, 166, 130);
  FPortLabel := AddLabel(P, Tr('Erste Art-Net-Adresse'), 320, 146, 150);
  FPort := AddEdit(P, 320, 166, 130);
  FHelp := AddLabel(P, '', 0, 202, 450);
  FHelp.WordWrap := True;
  FHelp.Height := 58;
  FFound := TPcdList.Create(Self);
  FFound.Parent := P;
  FFound.BackColor := ColBack;
  FFound.SetBounds(0, 264, 450, 150);
  FFound.OnSelect := FoundSelected;
  FStatus := AddLabel(P, '', 0, 424, 450, False);
  FStatus.WordWrap := True;
  FStatus.Height := 56;
  FName.OnExit := Apply;
  FHost.OnExit := Apply;
  FFirst.OnExit := Apply;
  FCount.OnExit := Apply;
  FPort.OnExit := Apply;
  FEnabled.OnClick := Apply;
  FSerial.OnChange := Apply;
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 300;
  FTimer.OnTimer := Tick;
  AddBarButton(Tr('Schließen'), mrOk, bsPrimary);
end;

function TOutputForm.Current: TOutputConfig;
var
  O: TOutputConfig;
begin
  for O in Controller.Engine.Project.Outputs do
    if O.Id = FList.SelectedId then
      Exit(O);
  Result := nil;
end;

procedure TOutputForm.FillList;
var
  O: TOutputConfig;
  I: TPcdItem;
  Items: TArray<TPcdItem>;
  S: TOutputStatus;
begin
  for O in Controller.Engine.Project.Outputs do
  begin
    S := Controller.Engine.Outputs.Status(O.Id);
    I := Default(TPcdItem);
    I.Id := O.Id;
    I.Title := O.Name;
    I.Sub := StatusText(O, S);
    I.Warning := O.Enabled and (S.State = osError);
    I.Icon := IcNetwork;
    I.Active := O.Enabled and (S.State = osRunning);
    I.Progress := 1;
    Items := Items + [I];
  end;
  FList.SetItems(Items);
end;

/// "COM3 USB Serial Port" -> "COM3"
function FirstWord(const Text: string): string;
begin
  Result := Copy(Text, 1, Pos(' ', Text + ' ') - 1);
end;

procedure TOutputForm.FillPorts(const Selected: string);
var
  P: TSerialPortInfo;
  I: Integer;
begin
  FSerial.Items.Clear;
  FSerial.Items.Add(Tr('Automatisch'));
  for P in ListSerialPorts do
    FSerial.Items.Add(P.Port + IfThen(P.Title = '', '', ' ' + P.Title));
  FSerial.ItemIndex := 0;
  if Selected = '' then
    Exit;
  for I := 1 to FSerial.Items.Count - 1 do
    if SameText(FirstWord(FSerial.Items[I]), Selected) then
      FSerial.ItemIndex := I;
  if FSerial.ItemIndex = 0 then
    FSerial.ItemIndex := FSerial.Items.Add(Selected + Tr(' (nicht angeschlossen)'));
end;

procedure TOutputForm.ShowCurrent(Sender: TObject);
var
  O: TOutputConfig;
  Info: TDriverInfo;
  I: Integer;
begin
  O := Current;
  FPage.Visible := O <> nil;
  if O = nil then
    Exit;
  FUpdating := True;
  try
    Info := DriverInfo(O.Driver);
    FEnabled.Checked := O.Enabled;
    FName.Text := O.Name;
    FHost.Visible := Info.Kind = dkNetwork;
    FSerial.Visible := Info.Kind <> dkNetwork;
    // Serielle Interfaces haben genau einen DMX-Ausgang
    FCount.Visible := Info.Kind <> dkSerial;
    FCountLabel.Visible := FCount.Visible;
    FPort.Visible := FCount.Visible;
    FPortLabel.Visible := FCount.Visible;
    FHost.Text := O.Setting('host', '255.255.255.255');
    FHelp.Caption := Info.Help;
    case Info.Kind of
      dkNetwork:
        begin
          FHostLabel.Caption := Tr('IP-Adresse (255.255.255.255 = an alle)');
          FSearch.Caption := Tr('Im Netz suchen');
          FPortLabel.Caption := Tr('Erste Art-Net-Adresse');
        end;
      dkSerial:
        begin
          FHostLabel.Caption := Tr('Anschluss');
          FSearch.Caption := Tr('Neu suchen');
          FillPorts(O.Setting('port', ''));
        end;
      dkUsb:
        begin
          FHostLabel.Caption := Tr('Interface');
          FSearch.Caption := Tr('Interfaces suchen');
          FPortLabel.Caption := Tr('Interface-Nummer');
          FSerial.Items.Clear;
          FSerial.Items.Add(Tr('Automatisch (nach Nummer)'));
          if O.Setting('serial', '') <> '' then
            FSerial.Items.Add(O.Setting('serial', ''));
          FSerial.ItemIndex := FSerial.Items.Count - 1;
        end;
    end;
    if O.Routes <> nil then
    begin
      FFirst.Text := (O.Routes[0].Universe + 1).ToString;
      FCount.Text := Length(O.Routes).ToString;
      FPort.Text := (O.Routes[0].Port + Ord(Info.Kind <> dkNetwork)).ToString;
    end;
    for I := 1 to High(O.Routes) do
      if (O.Routes[I].Universe <> O.Routes[0].Universe + I) or (O.Routes[I].Port <> O.Routes[0].Port + I) then
        FHelp.Caption := Tr('Dieser Ausgang hat eine eigene Zuordnung der Universen. Sie wird ersetzt, ' +
          'sobald du hier Universum, Anzahl oder Adresse änderst.');
    FFound.Visible := Info.Kind <> dkSerial;
    FFound.SetItems(nil);
    FFound.EmptyText := Tr('Mit "Suchen" erscheinen hier die gefundenen Geräte.');
  finally
    FUpdating := False;
  end;
end;

procedure TOutputForm.Apply(Sender: TObject);
var
  O: TOutputConfig;
  Kind: TDriverKind;
  First, Count, Port, I: Integer;
  Before: string;
  Routes: TArray<TOutputRoute>;
  RoutesEdited: Boolean;

  procedure Store(const Name, Value: string);
  begin
    if Value <> '' then
      O.Settings.AddOrSetValue(Name, Value)
    else
      O.Settings.Remove(Name);
  end;

begin
  O := Current;
  if FUpdating or (O = nil) then
    Exit;
  Kind := DriverInfo(O.Driver).Kind;
  First := StrToIntDef(FFirst.Text, 0) - 1;
  Count := 1;
  Port := 0;
  if Kind <> dkSerial then
  begin
    Count := StrToIntDef(FCount.Text, 0);
    Port := StrToIntDef(FPort.Text, -1) - Ord(Kind <> dkNetwork);
  end;
  if not InRange(First, 0, 32767) or not InRange(Count, 1, 512) or (Port < 0) or
    (Port + Count > IfThen(Kind = dkNetwork, 32768, 8)) then
  begin
    FStatus.Caption := Tr('Bitte prüfe die Zahlen: Universum und Anzahl beginnen bei 1') +
      IfThen(Kind = dkNetwork, Tr(', die Art-Net-Adresse bei 0.'), Tr(', es sind höchstens 8 Interfaces möglich.'));
    Exit;
  end;
  RoutesEdited := (O.Routes = nil) or (First <> O.Routes[0].Universe) or (Count <> Length(O.Routes)) or
    (Port <> O.Routes[0].Port);
  Before := Controller.Engine.Project.OutputsAsText;
  Controller.BeginEdit(Tr('DMX-Ausgang ändern'), 'output' + O.Id);
  O.Enabled := FEnabled.Checked;
  if Trim(FName.Text) <> '' then
    O.Name := Trim(FName.Text);
  case Kind of
    dkNetwork: O.Settings.AddOrSetValue('host', Trim(FHost.Text));
    dkSerial: Store('port', IfThen(FSerial.ItemIndex > 0, FirstWord(FSerial.Text), ''));
    dkUsb: Store('serial', IfThen(FSerial.ItemIndex > 0, FSerial.Text, ''));
  end;
  if RoutesEdited then
  begin
    SetLength(Routes, Count);
    for I := 0 to Count - 1 do
    begin
      Routes[I].Universe := First + I;
      Routes[I].Port := Port + I;
    end;
    O.Routes := Routes;
  end;
  if Before <> Controller.Engine.Project.OutputsAsText then
    Controller.EndOutputEdit;
  FillList;
end;

procedure TOutputForm.AddOutput(const Driver, AName: string);
var
  O: TOutputConfig;
  R: TOutputRoute;
begin
  Controller.BeginEdit(Tr('DMX-Ausgang hinzufügen'));
  O := TOutputConfig.Create;
  O.Driver := Driver;
  O.Name := AName;
  O.Enabled := True;
  if Driver = 'artnet' then
    O.Settings.Add('host', '255.255.255.255');
  R.Universe := 0;
  R.Port := 0;
  O.Routes := [R];
  Controller.Engine.Project.Outputs.Add(O);
  Controller.EndOutputEdit;
  FillList;
  FList.SetSelection([O.Id]);
  ShowCurrent(nil);
end;

procedure TOutputForm.AddClick(Sender: TObject);
begin
  AddOutput(DriverInfos[TControl(Sender).Tag].Key, DriverInfos[TControl(Sender).Tag].Name);
end;

procedure TOutputForm.DeleteOutput(Sender: TObject);
var
  O: TOutputConfig;
begin
  O := Current;
  if O = nil then
    Exit;
  Controller.BeginEdit(Format(Tr('Ausgang "%s" entfernen'), [O.Name]));
  Controller.Engine.Project.Outputs.Remove(O);
  Controller.EndOutputEdit;
  FillList;
  ShowCurrent(nil);
end;

type
  // Die Suche dauert Sekunden und läuft deshalb nebenher. Das Fenster kann
  // vorher geschlossen werden, dann verfällt das Ergebnis.
  TSearchThread = class(TThread)
  protected
    procedure Execute; override;
  public
    Driver: string;
    Nodes: TArray<TArtNetNode>;
    Interfaces: TArray<TUsbInterface>;
    Error: string;
  end;

var
  OpenOutputForm: TOutputForm;

procedure TSearchThread.Execute;
begin
  FreeOnTerminate := True;
  try
    if Driver = 'artnet' then
      Nodes := DiscoverArtNet
    else
      Interfaces := ListUsbInterfaces(Driver);
  except
    on E: Exception do
      Error := E.Message;
  end;
  Synchronize(
    procedure
    begin
      if OpenOutputForm <> nil then
        OpenOutputForm.SearchDone(Nodes, Interfaces, Error);
    end);
end;

procedure TOutputForm.StartSearch(Sender: TObject);
var
  T: TSearchThread;
begin
  if FSearching or (Current = nil) then
    Exit;
  if DriverInfo(Current.Driver).Kind = dkSerial then
  begin
    ShowCurrent(nil);
    Exit;
  end;
  FSearching := True;
  FSearch.Enabled := False;
  FFound.SetItems(nil);
  FFound.EmptyText := Tr('Suche läuft …');
  FFound.Invalidate;
  T := TSearchThread.Create(True);
  T.Driver := Current.Driver;
  T.Start;
end;

procedure TOutputForm.SearchDone(const Nodes: TArray<TArtNetNode>; const Interfaces: TArray<TUsbInterface>;
  const Error: string);
var
  N: TArtNetNode;
  I: TPcdItem;
  Items: TArray<TPcdItem>;
  Ports: string;
  Usb: TUsbInterface;
  P: Integer;
begin
  FSearching := False;
  FSearch.Enabled := True;
  FNodes := Nodes;
  for N in Nodes do
  begin
    Ports := '';
    for P in N.Outputs do
      Ports := Ports + IfThen(Ports = '', '', ', ') + P.ToString;
    I := Default(TPcdItem);
    I.Id := N.IP;
    I.Title := N.ShortName;
    I.Sub := N.IP + IfThen(Ports = '', '', Tr(' · Art-Net-Adresse ') + Ports);
    I.Icon := IcNetwork;
    Items := Items + [I];
  end;
  for Usb in Interfaces do
  begin
    I := Default(TPcdItem);
    I.Id := Usb.Serial;
    I.Title := Format('%d: %s', [Length(Items) + 1, Usb.Name]);
    I.Sub := Tr('Seriennummer ') + Usb.Serial;
    I.Icon := IcNetwork;
    Items := Items + [I];
  end;
  if Error <> '' then
    FFound.EmptyText := Error
  else if (Current <> nil) and (DriverInfo(Current.Driver).Kind = dkUsb) then
    FFound.EmptyText := Tr('Kein Interface gefunden. Ist es eingesteckt?')
  else
    FFound.EmptyText := Tr('Nichts gefunden. Ist das Gerät eingeschaltet und im selben Netz? ' +
      'Die Windows-Firewall kann die Antworten ebenfalls blockieren.');
  FFound.SetItems(Items);
end;

procedure TOutputForm.FoundSelected(Sender: TObject);
var
  N: TArtNetNode;
  O: TOutputConfig;
begin
  O := Current;
  if (O = nil) or (FFound.SelectedId = '') then
    Exit;
  if O.Driver = 'artnet' then
  begin
    FHost.Text := FFound.SelectedId;
    for N in FNodes do
      if (N.IP = FFound.SelectedId) and (N.Outputs <> nil) then
        FPort.Text := N.Outputs[0].ToString;
  end
  else
  begin
    if FSerial.Items.IndexOf(FFound.SelectedId) < 0 then
      FSerial.Items.Add(FFound.SelectedId);
    FSerial.ItemIndex := FSerial.Items.IndexOf(FFound.SelectedId);
  end;
  Apply(nil);
end;

procedure TOutputForm.Tick(Sender: TObject);
var
  O: TOutputConfig;
begin
  FillList;
  O := Current;
  if O <> nil then
    FStatus.Caption := DriverTitle(O.Driver) + ': ' + StatusText(O, Controller.Engine.Outputs.Status(O.Id));
end;

procedure TOutputForm.Accept;
begin
  Apply(nil); // Enter in einem Eingabefeld übernimmt den Wert
  inherited;
end;

procedure TOutputForm.DoClose(var Action: TCloseAction);
begin
  Apply(nil);
  inherited;
end;

procedure ShowOutputs(Controller: TController);
var
  F: TOutputForm;
begin
  TOutputForm.Controller := Controller;
  F := TOutputForm.Create(Screen.ActiveCustomForm);
  try
    F.FillList;
    if Controller.Engine.Project.Outputs.Count > 0 then
      F.FList.SetSelection([Controller.Engine.Project.Outputs[0].Id]);
    F.ShowCurrent(nil);
    OpenOutputForm := F;
    F.ShowModal;
  finally
    OpenOutputForm := nil;
    F.Free;
  end;
end;

end.
