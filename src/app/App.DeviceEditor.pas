unit App.DeviceEditor;

{ Geräteeditor: beschreibt die Kanäle eines Geräts und was in welchem Wertebereich
  geschieht. Die Vorschau ist das echte Bedienfeld an einer eigenen kleinen
  Steuerklasse; deren DMX-Werte gehen beim Testen unverändert an das Gerät. }

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Types, System.UITypes,
  System.Generics.Collections, Vcl.Controls, Vcl.Graphics, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Menus,
  PCD.Types, PCD.FixtureType, PCD.Project, App.Controls, App.Controller, App.Dialogs, App.ControlPanel;

type
  TBorderEvent = procedure(Sender: TObject; Index: Integer; AtStart: Boolean; Value: Integer) of object;

  /// Die Bereiche eines Kanals als Balken von 0 bis 255. Grenzen lassen sich ziehen,
  /// ein Klick dazwischen stellt den Kanalwert ein.
  TRangeBar = class(TPcdControl)
  private
    FRanges: TArray<TFixtureRange>;
    FSelected, FValue: Integer;
    FDrag: (rdNone, rdValue, rdBorder);
    FDragIndex: Integer;
    FDragStart: Boolean;
    FOnValue: TPcdValueEvent;
    FOnBorder: TBorderEvent;
    function BarRect: TRect;
    function XOf(Value: Double): Integer;
    function ValueOf(X: Integer): Integer;
    function BorderAt(X: Integer; out Index: Integer; out AtStart: Boolean): Boolean;
    procedure SetValue(V: Integer);
    procedure Track(X: Integer);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure Show(const Ranges: TArray<TFixtureRange>; Selected: Integer);
    /// Mitte des Balkens an einem Kanalwert (Fensterkoordinate)
    function PointOf(Value: Integer): TPoint;
    property Value: Integer read FValue write SetValue;
    property OnValue: TPcdValueEvent read FOnValue write FOnValue;
    property OnBorder: TBorderEvent read FOnBorder write FOnBorder;
  end;

  TDeviceEditMode = (
    demNew,      // leeres Gerät
    demEdit,     // Gerät der Bibliothek
    demCopy,     // neues Gerät auf Grundlage eines vorhandenen
    demProject); // Gerätetyp des geöffneten Projekts

  TImageButton = class(TPcdControl)
  protected
    procedure Paint; override;
  public
    FileName: string;
    property OnClick;
  end;

  TDeviceForm = class(TPcdDialog)
  private type
    TState = record
      Json: string;
      OldKeys: TArray<string>;
      MergeKey: string;
      Channel, Range: Integer;
    end;
  private
    FController, FPreview: TController;
    FType: TFixtureType;
    FMode: TDeviceEditMode;
    FSourceKey: string;
    FUndo: TList<TState>;
    FChannel, FRange: Integer; // ausgewählter Platz und Bereich, -1 = keiner
    FUpdating, FChanged: Boolean;
    FPreviewDue: UInt64;       // 0 = Vorschau ist aktuell
    FRaw: Integer;             // von Hand gewählter Kanalwert, -1 = Vorschau gilt
    FFrame: TBytes;
    FTimer: TTimer;
    { links }
    FImage: TImageButton;
    FVendor, FName, FCellsX, FCellsY: TEdit;
    FOrder: TComboBox;
    FChannels: TPcdList;
    FAddMenu, FTemplateMenu, FRangeMenu: TPopupMenu;
    FAddBtn, FTemplateBtn, FUpBtn, FDownBtn, FDeleteBtn, FUndoBtn: TPcdButton;
    { Mitte }
    FChannelPage: TPanel;
    FKind, FFine, FFunc: TComboBox;
    FChannelName, FDefault, FFrom, FTo, FRangeName: TEdit;
    FDefaultLabel, FValueLabel, FNoChannel: TLabel;
    FFade, FReversed: TCheckBox;
    FRangeBar: TRangeBar;
    FAddRangeBtn, FDeleteRangeBtn, FStartBtn, FEndBtn, FColorBtn, FImageBtn: TPcdButton;
    FRanges: TPcdList;
    FRangePage: TPanel;
    FProblem: TLabel;
    { rechts }
    FPanel: TControlPanel;
    FTest: TCheckBox;
    FUniverse, FAddress: TEdit;
    FTestInfo: TLabel;
    function Combo(AParent: TWinControl; X, Y, W: Integer; Change: TNotifyEvent): TComboBox;
    function Field(AParent: TWinControl; const Text: string; X, Y, W: Integer): TEdit;
    procedure BuildLeft;
    procedure BuildChannel;
    procedure BuildRight;
    procedure BuildMenus;
    function Channel: TFixtureChannel; // Kanal des gewählten Platzes oder nil
    function HasRange: Boolean;
    { Bearbeiten: vor jeder Änderung BeginEdit, danach EndEdit }
    procedure BeginEdit(const MergeKey: string = '');
    procedure EndEdit;
    procedure UndoClick(Sender: TObject);
    procedure SortRanges(C: TFixtureChannel);
    procedure InsertChannel(Kind: TChannelKind; At: Integer);
    procedure InsertFine(Coarse: TFixtureChannel; At: Integer);
    procedure AddRange(Func: TRangeFunction);
    procedure SetRanges(const Ranges: TArray<TFixtureRange>);
    procedure FillWheel;
    procedure RefreshAll;
    procedure RefreshChannel;
    procedure RefreshProblems;
    procedure RefreshBar;
    procedure RebuildPreview;
    procedure SetRaw(Value: Integer);
    procedure FieldExit(Sender: TObject);
    procedure ListSelect(Sender: TObject);
    procedure RangeSelect(Sender: TObject);
    procedure KindChange(Sender: TObject);
    procedure FineChange(Sender: TObject);
    procedure FadeClick(Sender: TObject);
    procedure FuncChange(Sender: TObject);
    procedure ReversedClick(Sender: TObject);
    procedure OrderChange(Sender: TObject);
    procedure ImageClick(Sender: TObject);
    procedure MenuClick(Sender: TObject);
    procedure AddKindClick(Sender: TObject);
    procedure AddFineClick(Sender: TObject);
    procedure AddFreeClick(Sender: TObject);
    procedure TemplateClick(Sender: TObject);
    procedure AddFuncClick(Sender: TObject);
    procedure RangeTemplateClick(Sender: TObject);
    procedure MoveClick(Sender: TObject);
    procedure DeleteChannelClick(Sender: TObject);
    procedure DeleteRangeClick(Sender: TObject);
    procedure BorderHere(Sender: TObject);
    procedure BorderMoved(Sender: TObject; Index: Integer; AtStart: Boolean; Value: Integer);
    procedure BarValue(Sender: TObject; Value: Double);
    procedure ColorClick(Sender: TObject);
    procedure GoboClick(Sender: TObject);
    procedure TestClick(Sender: TObject);
    procedure Tick(Sender: TObject);
  protected
    procedure Build; override;
    procedure Accept; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    SavedKey: string;
    destructor Destroy; override;
    procedure Load(Controller: TController; Source: TFixtureType; Mode: TDeviceEditMode; Fixture: TFixture);
    function CloseQuery: Boolean; override;
    property Device: TFixtureType read FType;
    property Preview: TController read FPreview;
  end;

/// Öffnet den Geräteeditor. Key ist der Schlüssel des gespeicherten Geräts.
/// Fixture: Gerät im Projekt, dessen Adresse zum Testen vorgeschlagen wird.
function EditDevice(Controller: TController; Source: TFixtureType; Mode: TDeviceEditMode;
  Fixture: TFixture; out Key: string): Boolean;

implementation

uses
  PCD.Lang, System.Math, System.StrUtils, System.IOUtils, System.JSON, PCD.Json, PCD.Color, App.Theme;

const
  SnapKinds: TChannelKinds = [ckGeneric, ckShutter, ckColorWheel1, ckColorWheel2, ckGobo1, ckGobo2, ckGobo1Rot,
    ckGobo2Rot, ckPrism, ckPrismRot];

  /// "+" = Feinkanal des vorigen Kanals
  Templates: array [0 .. 7, 0 .. 1] of string = (
    ('Dimmer', 'dimmer'),
    ('RGB', 'r g b'),
    ('RGBW', 'r g b w'),
    ('Dimmer, RGB, Strobe', 'dimmer r g b shutter'),
    ('Dimmer, RGBW, Strobe', 'dimmer r g b w shutter'),
    ('Dimmer, RGBWA+UV, Strobe', 'dimmer r g b w a uv shutter'),
    ('Moving Head Spot', 'pan + tilt + speed dimmer shutter color1 gobo1 gobo1rot prisma focus'),
    ('Moving Head Wash', 'pan + tilt + speed dimmer shutter r g b w zoom'));

  RangeTemplates: array [0 .. 4] of string = ('Offen, dann Strobe', 'Geschlossen, offen, Strobe',
    'Drehung: links, Stopp, rechts', 'Dimmer, dann Strobe', 'Rad mit gleich großen Plätzen …');

  KnownColors: array [0 .. 15] of record Name: string; Color: Integer end = (
    (Name: 'weiß'; Color: $FFFFFF), (Name: 'offen'; Color: $FFFFFF), (Name: 'rot'; Color: $FF0000),
    (Name: 'grün'; Color: $00FF00), (Name: 'blau'; Color: $0000FF), (Name: 'gelb'; Color: $FFFF00),
    (Name: 'orange'; Color: $FF8000), (Name: 'cyan'; Color: $00FFFF), (Name: 'türkis'; Color: $00E0C0),
    (Name: 'magenta'; Color: $FF00FF), (Name: 'pink'; Color: $FF50A0), (Name: 'rosa'; Color: $FF90B0),
    (Name: 'lila'; Color: $8000FF), (Name: 'violett'; Color: $8000FF), (Name: 'hellblau'; Color: $60B0FF),
    (Name: 'hellgrün'; Color: $80FF60));

{ --- Bildauswahl --- }

type
  TImageForm = class(TPcdDialog)
  protected
    procedure Build; override;
    procedure Accept; override;
    procedure SearchChange(Sender: TObject);
    procedure Activate(Sender: TObject; const Id: string); reintroduce;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    Search: TEdit;
    List: TPcdList;
    Folder: string;
    Files: TArray<string>;
  end;

procedure TImageForm.Build;
begin
  Setup(Tr('Bild wählen'), 420, 560);
  Search := AddEdit(Self, 16, 14, 388);
  Search.TextHint := Tr('Suchen');
  Search.OnChange := SearchChange;
  List := TPcdList.Create(Self);
  List.Parent := Self;
  List.BackColor := ColBack;
  List.SetBounds(16, 50, 388, 446);
  List.OnActivate := Activate;
  List.EmptyText := Tr('Kein passendes Bild.');
  AddBarButton(Tr('Übernehmen'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
  ActiveControl := Search;
end;

procedure TImageForm.SearchChange(Sender: TObject);
var
  Items: TArray<TPcdItem>;
  I: TPcdItem;
  F: string;
begin
  for F in Files do
    if (Search.Text = '') or ContainsText(TPath.GetFileNameWithoutExtension(F), Trim(Search.Text)) then
    begin
      I := Default(TPcdItem);
      I.Id := ExtractFileName(F);
      I.Title := TPath.GetFileNameWithoutExtension(F);
      I.Image := F;
      Items := Items + [I];
    end;
  List.SetItems(Items);
end;

procedure TImageForm.Activate(Sender: TObject; const Id: string);
begin
  List.SetSelection([Id]);
  Accept;
end;

procedure TImageForm.Accept;
begin
  if List.SelectedId <> '' then
    inherited;
end;

function TImageForm.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  List.WheelScroll(WheelDelta);
  Result := True;
end;

/// Folder relativ zum Programmordner; Image nur der Dateiname
function ChooseImage(const Title, Folder: string; var Image: string): Boolean;
var
  F: TImageForm;
  Path: string;
begin
  F := TImageForm.Create(Screen.ActiveCustomForm);
  try
    F.Caption := Title;
    Path := FindAsset(Folder);
    if Path <> '' then
      F.Files := TDirectory.GetFiles(Path, '*.png');
    F.SearchChange(nil);
    F.List.SetSelection([Image], True);
    Result := F.ShowModal = mrOk;
    if Result then
      Image := F.List.SelectedId;
  finally
    F.Free;
  end;
end;

{ TImageButton }

procedure TImageButton.Paint;
begin
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(ClientRect);
  FillRound(Canvas, ClientRect, S(6), IfThen(Hover, ColHover, ColRaised));
  DrawImage(Canvas, Rect(S(4), S(4), Width - S(4), Height - S(4)), FileName);
end;

{ TRangeBar }

function FunctionColor(const R: TFixtureRange): TColor;
begin
  if R.Color >= 0 then
    Exit(ToColor(TRGB.FromInt(R.Color)));
  case R.Func of
    rfNone: Result := ColBack;
    rfOpen: Result := TColor($D8D4D0);
    rfClosed: Result := TColor($181412);
    rfStrobe, rfRandomStrobe, rfPulse: Result := TColor($C060A0);
    rfRotateLeft: Result := TColor($B08040);
    rfRotateRight: Result := TColor($70A040);
    rfStop: Result := TColor($807870);
    rfShake: Result := TColor($4080B0);
    rfProgram, rfSound: Result := TColor($A06060);
    rfReset: Result := ColDanger;
    rfLevel: Result := ColAccent;
  else
    Result := ColHover;
  end;
end;

constructor TRangeBar.Create(AOwner: TComponent);
begin
  inherited;
  FSelected := -1;
  FValue := -1;
  TabStop := True;
  FWantsArrows := True;
end;

function TRangeBar.BarRect: TRect;
begin
  Result := Rect(S(8), S(20), Width - S(8), Height - S(16));
end;

function TRangeBar.XOf(Value: Double): Integer;
begin
  Result := BarRect.Left + Round(Value * BarRect.Width / 256);
end;

function TRangeBar.ValueOf(X: Integer): Integer;
begin
  Result := EnsureRange(Floor((X - BarRect.Left) * 256 / Max(1, BarRect.Width)), 0, 255);
end;

function TRangeBar.PointOf(Value: Integer): TPoint;
begin
  Result := Point(XOf(Value + 0.5), BarRect.CenterPoint.Y);
end;

function TRangeBar.BorderAt(X: Integer; out Index: Integer; out AtStart: Boolean): Boolean;
var
  I, D, Best: Integer;
begin
  Best := S(5);
  Index := -1;
  AtStart := False;
  for I := 0 to High(FRanges) do
  begin
    // Der äußere Rand (0 und 255) bleibt, wo er ist
    D := Abs(X - XOf(FRanges[I].ValueTo + 1));
    if (D < Best) and (FRanges[I].ValueTo < 255) then
    begin
      Best := D;
      Index := I;
      AtStart := False;
    end;
    D := Abs(X - XOf(FRanges[I].ValueFrom));
    if (D < Best) and (FRanges[I].ValueFrom > 0) then
    begin
      Best := D;
      Index := I;
      AtStart := True;
    end;
  end;
  Result := Index >= 0;
end;

procedure TRangeBar.Show(const Ranges: TArray<TFixtureRange>; Selected: Integer);
begin
  FRanges := Copy(Ranges);
  FSelected := Selected;
  Invalidate;
end;

procedure TRangeBar.SetValue(V: Integer);
begin
  if V <> FValue then
  begin
    FValue := V;
    Invalidate;
  end;
end;

procedure TRangeBar.Paint;
var
  I, X, W: Integer;
  R, B: TRect;
  C, Ink: TColor;
  Range: TFixtureRange;
  Shown: TArray<TFixtureRange>;
begin
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(ClientRect);
  B := BarRect;
  // Nicht beschriebene Werte bleiben schraffiert
  Canvas.Brush.Color := ColBack;
  Canvas.FillRect(B);
  Canvas.Brush.Style := bsFDiagonal;
  Canvas.Brush.Color := ColBorder;
  SetBkColor(Canvas.Handle, ColorToRGB(ColBack));
  Canvas.FillRect(B);
  Canvas.Brush.Style := bsSolid;
  Shown := FRanges;
  if Shown = nil then
    Shown := [TFixtureRange.Create(rfLevel, 0, 255, Tr('ganzer Kanal'))];
  for I := 0 to High(Shown) do
  begin
    Range := Shown[I];
    R := Rect(XOf(Range.ValueFrom), B.Top, XOf(Range.ValueTo + 1), B.Bottom);
    C := FunctionColor(Range);
    if Range.Func in VariableFunctions then
    begin
      // Verlauf zeigt, wo es dunkel/langsam und wo hell/schnell ist
      W := Max(1, R.Width);
      for X := 0 to W - 1 do
      begin
        Canvas.Brush.Color := Blend(ColPanel, C, 0.25 + 0.75 * IfThen(Range.Reversed, W - 1 - X, X) / W);
        Canvas.FillRect(Rect(R.Left + X, R.Top, R.Left + X + 1, R.Bottom));
      end;
      C := Blend(ColPanel, C, 0.6);
    end
    else
    begin
      Canvas.Brush.Color := C;
      Canvas.FillRect(R);
    end;
    Canvas.Brush.Color := ColPanel;
    Canvas.FillRect(Rect(R.Right - 1, R.Top, R.Right, R.Bottom));
    Ink := ColText;
    if GetRValue(C) * 3 + GetGValue(C) * 6 + GetBValue(C) > 1400 then
      Ink := ColOnAccent;
    if R.Width > S(26) then
      Text(Rect(R.Left + S(3), R.Top, R.Right - S(3), R.Bottom), Range.Title, 11, Ink, DT_CENTER);
  end;
  if InRange(FSelected, 0, High(FRanges)) then
  begin
    R := Rect(XOf(FRanges[FSelected].ValueFrom), B.Top, XOf(FRanges[FSelected].ValueTo + 1), B.Bottom);
    R.Inflate(S(2), S(2));
    Canvas.Brush.Color := clWhite;
    for I := 1 to S(2) do
    begin
      Canvas.FrameRect(R);
      R.Inflate(-1, -1);
    end;
  end;
  Text(Rect(B.Left, B.Bottom, B.Left + S(40), Height), '0', 11, ColDim);
  Text(Rect(B.Right - S(40), B.Bottom, B.Right, Height), '255', 11, ColDim, DT_RIGHT);
  if FValue >= 0 then
  begin
    X := XOf(FValue + 0.5);
    Canvas.Brush.Color := IfThen(Focused, ColAccent, clWhite);
    Canvas.FillRect(Rect(X - S(1), B.Top - S(5), X + S(1), B.Bottom + S(4)));
    R := Rect(X - S(17), 0, X + S(17), S(16));
    R.Offset(EnsureRange(R.Left, 0, Width - R.Width) - R.Left, 0);
    FillRound(Canvas, R, S(4), IfThen(Focused, ColAccent, ColHover));
    Text(R, FValue.ToString, 12, IfThen(Focused, ColOnAccent, ColText), DT_CENTER);
  end;
end;

procedure TRangeBar.Track(X: Integer);
begin
  case FDrag of
    rdValue:
      begin
        Value := ValueOf(X);
        if Assigned(FOnValue) then
          FOnValue(Self, FValue);
      end;
    rdBorder:
      if Assigned(FOnBorder) then
        // Eine Grenze liegt zwischen zwei Werten
        FOnBorder(Self, FDragIndex, FDragStart,
          EnsureRange(Round((X - BarRect.Left) * 256 / Max(1, BarRect.Width)) - Ord(not FDragStart), 0, 255));
  end;
end;

procedure TRangeBar.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button <> mbLeft then
    Exit;
  if CanFocus then
    SetFocus;
  if BorderAt(X, FDragIndex, FDragStart) then
    FDrag := rdBorder
  else
  begin
    FDrag := rdValue;
    Track(X);
  end;
end;

procedure TRangeBar.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
  AtStart: Boolean;
begin
  inherited;
  if FDrag <> rdNone then
    Track(X)
  else if BorderAt(X, I, AtStart) then
    Cursor := crHSplit
  else
    Cursor := crDefault;
end;

procedure TRangeBar.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  FDrag := rdNone;
end;

procedure TRangeBar.KeyDown(var Key: Word; Shift: TShiftState);
var
  Step: Integer;
begin
  inherited;
  Step := IfThen(ssShift in Shift, 10, 1);
  case Key of
    VK_LEFT, VK_DOWN: Step := -Step;
    VK_RIGHT, VK_UP: ;
  else
    Exit;
  end;
  Key := 0;
  Value := EnsureRange(FValue + Step, 0, 255);
  if Assigned(FOnValue) then
    FOnValue(Self, FValue);
end;

{ --- Aufbau --- }

function TDeviceForm.Combo(AParent: TWinControl; X, Y, W: Integer; Change: TNotifyEvent): TComboBox;
begin
  Result := TComboBox.Create(Self);
  Result.Parent := AParent;
  Result.Style := csDropDownList;
  Result.DropDownCount := 20;
  Result.SetBounds(X, Y, W, 27);
  Result.StyleElements := [seBorder];
  Result.Color := ColBack;
  Result.OnChange := Change;
end;

function TDeviceForm.Field(AParent: TWinControl; const Text: string; X, Y, W: Integer): TEdit;
begin
  AddLabel(AParent, Text, X, Y, W);
  Result := AddEdit(AParent, X, Y + 20, W);
  Result.OnExit := FieldExit;
end;

procedure TDeviceForm.Build;
begin
  FUndo := TList<TState>.Create;
  FChannel := -1;
  FRange := -1;
  FRaw := -1;
  Setup(Tr('Geräteeditor'), 1164, 664);
  BuildMenus;
  BuildLeft;
  BuildChannel;
  BuildRight;
  AddBarButton(Tr('Speichern'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
  FUndoBtn := AddButton(FBar, Tr('Rückgängig'), IcUndo, 12, 10, 0, UndoClick, bsFlat);
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 40;
  FTimer.Enabled := False;
  FTimer.OnTimer := Tick;
end;

procedure TDeviceForm.BuildLeft;
var
  P: TPanel;
begin
  P := AddPanel(Self, alNone, 1, ColPanel);
  P.SetBounds(0, 0, 292, 610);
  FImage := TImageButton.Create(Self);
  FImage.Parent := P;
  FImage.SetBounds(16, 28, 76, 77);
  FImage.Cursor := crHandPoint;
  FImage.OnClick := ImageClick;
  FImage.Hint := Tr('Gerätebild wählen');
  FImage.ShowHint := True;
  FVendor := Field(P, Tr('Hersteller'), 104, 8, 172);
  FName := Field(P, Tr('Gerätename'), 104, 58, 172);
  AddLabel(P, Tr('Leuchtfelder (waagerecht × senkrecht)'), 16, 112, 270);
  FCellsX := AddEdit(P, 16, 132, 44);
  FCellsX.OnExit := FieldExit;
  AddLabel(P, '×', 66, 136, 12);
  FCellsY := AddEdit(P, 80, 132, 44);
  FCellsY.OnExit := FieldExit;
  FOrder := Combo(P, 134, 132, 142, OrderChange);
  FOrder.Items.AddStrings([Tr('Zeilenweise'), Tr('Zeilen im Zickzack'), Tr('Spaltenweise'), Tr('Spalten im Zickzack')]);
  AddLabel(P, Tr('DMX-Kanäle wie im Handbuch'), 16, 168, 260);
  FChannels := TPcdList.Create(Self);
  FChannels.Parent := P;
  FChannels.BackColor := ColBack;
  FChannels.SetBounds(16, 190, 260, 332);
  FChannels.EmptyText := Tr('Wähle eine Vorlage oder füge die Kanäle in der Reihenfolge des Handbuchs hinzu.');
  FChannels.OnSelect := ListSelect;
  FAddBtn := AddButton(P, Tr('Kanal'), IcAdd, 16, 530, 92, MenuClick, bsPrimary);
  FTemplateBtn := AddButton(P, '', IcNew, 114, 530, 38, MenuClick);
  FTemplateBtn.Hint := Tr('Mit einer Vorlage beginnen');
  FTemplateBtn.ShowHint := True;
  FUpBtn := AddButton(P, '', IcUp, 156, 530, 38, MoveClick);
  FUpBtn.Hint := Tr('Einen Platz nach vorn');
  FUpBtn.ShowHint := True;
  FDownBtn := AddButton(P, '', IcDown, 197, 530, 38, MoveClick);
  FDownBtn.Hint := Tr('Einen Platz nach hinten');
  FDownBtn.ShowHint := True;
  FDeleteBtn := AddButton(P, '', IcDelete, 238, 530, 38, DeleteChannelClick);
  FDeleteBtn.Hint := Tr('Kanal entfernen, alle folgenden rücken auf');
  FDeleteBtn.ShowHint := True;
end;

procedure TDeviceForm.BuildChannel;
var
  P: TPanel;
  K: TChannelKind;
  F: TRangeFunction;
begin
  P := AddPanel(Self, alNone, 1, ColPanel);
  P.SetBounds(292, 0, 516, 610);
  FNoChannel := AddLabel(P, Tr('Wähle links einen Kanal aus.'), 16, 40, 480);
  FNoChannel.WordWrap := True;
  FNoChannel.Height := 60;
  FProblem := AddLabel(P, '', 16, 540, 484);
  FProblem.WordWrap := True;
  FProblem.Height := 64;

  FChannelPage := AddPanel(P, alNone, 1, ColPanel);
  FChannelPage.SetBounds(0, 0, 516, 536);
  P := FChannelPage;
  AddLabel(P, Tr('Kanalart'), 16, 8, 180);
  FKind := Combo(P, 16, 28, 180, KindChange);
  for K := Low(TChannelKind) to High(TChannelKind) do
    FKind.Items.Add(Tr(ChannelKindNames[K]));
  FChannelName := Field(P, Tr('Bezeichnung'), 208, 8, 160);
  AddLabel(P, Tr('Feinkanal (16 Bit)'), 380, 8, 120);
  FFine := Combo(P, 380, 28, 120, FineChange);
  FDefaultLabel := AddLabel(P, Tr('Grundstellung'), 16, 62, 180);
  FDefault := AddEdit(P, 16, 82, 80);
  FDefault.OnExit := FieldExit;
  FFade := AddCheck(P, Tr('Weich überblenden (sonst springen)'), 208, 84, 290);
  FFade.OnClick := FadeClick;

  AddLabel(P, Tr('Bereiche: Grenzen ziehen, Klick stellt den Kanalwert ein'), 16, 120, 484);
  FRangeBar := TRangeBar.Create(Self);
  FRangeBar.Parent := P;
  FRangeBar.SetBounds(8, 140, 500, 84);
  FRangeBar.OnValue := BarValue;
  FRangeBar.OnBorder := BorderMoved;
  FAddRangeBtn := AddButton(P, Tr('Bereich'), IcAdd, 16, 230, 104, MenuClick, bsPrimary);
  FDeleteRangeBtn := AddButton(P, '', IcDelete, 126, 230, 40, DeleteRangeClick);
  FDeleteRangeBtn.Hint := Tr('Bereich entfernen');
  FDeleteRangeBtn.ShowHint := True;
  FStartBtn := AddButton(P, Tr('Beginnt hier'), IcNext, 180, 230, 130, BorderHere);
  FStartBtn.Hint := Tr('Der gewählte Bereich beginnt beim eingestellten Kanalwert');
  FStartBtn.ShowHint := True;
  FEndBtn := AddButton(P, Tr('Endet hier'), IcBack, 316, 230, 120, BorderHere);
  FEndBtn.Hint := Tr('Der gewählte Bereich endet beim eingestellten Kanalwert');
  FEndBtn.ShowHint := True;
  FValueLabel := AddLabel(P, '', 446, 238, 60);

  FRanges := TPcdList.Create(Self);
  FRanges.Parent := P;
  FRanges.BackColor := ColBack;
  FRanges.SetBounds(16, 272, 484, 150);
  FRanges.EmptyText := Tr('Ohne Bereiche ist der ganze Kanal ein einfacher Regler von 0 bis 255. Lege Bereiche an, ' +
    'wenn der Kanal abschnittsweise Verschiedenes tut.');
  FRanges.OnSelect := RangeSelect;

  FRangePage := AddPanel(P, alNone, 1, ColPanel);
  FRangePage.SetBounds(0, 426, 516, 110);
  P := FRangePage;
  FFrom := Field(P, Tr('Von'), 16, 0, 56);
  FFrom.NumbersOnly := True;
  FTo := Field(P, Tr('Bis'), 80, 0, 56);
  FTo.NumbersOnly := True;
  AddLabel(P, Tr('Funktion'), 148, 0, 160);
  FFunc := Combo(P, 148, 20, 160, FuncChange);
  for F := Low(TRangeFunction) to High(TRangeFunction) do
    FFunc.Items.Add(Tr(RangeFunctionNames[F]));
  FRangeName := Field(P, Tr('Name (freiwillig)'), 320, 0, 180);
  FReversed := AddCheck(P, Tr('Umgekehrt: am Anfang schnell bzw. hell'), 16, 60, 290);
  FReversed.OnClick := ReversedClick;
  FColorBtn := AddButton(P, Tr('Farbe'), '', 320, 54, 86, ColorClick);
  FImageBtn := AddButton(P, Tr('Gobobild'), '', 412, 54, 88, GoboClick);
end;

procedure TDeviceForm.BuildRight;
var
  P, B: TPanel;
begin
  P := AddPanel(Self, alNone, 1, ColBack);
  P.SetBounds(808, 0, 356, 610);
  AddLabel(AddPanel(P, alTop, 34, ColBack), Tr('Vorschau: So wird das Gerät bedient'), 14, 9, 330);
  B := AddPanel(P, alBottom, 118, ColBack);
  FPanel := TControlPanel.Create(Self);
  FPanel.Parent := P;
  FPanel.Align := alClient;
  FPanel.EmptyText := Tr('Sobald es Kanäle gibt, erscheinen hier die Bedienelemente.');
  FTest := AddCheck(B, Tr('Am angeschlossenen Gerät testen'), 14, 10, 320);
  FTest.OnClick := TestClick;
  AddLabel(B, Tr('Universum'), 14, 41, 70);
  FUniverse := AddEdit(B, 86, 38, 50);
  FUniverse.NumbersOnly := True;
  FUniverse.Text := '1';
  AddLabel(B, Tr('DMX-Adresse'), 150, 41, 90);
  FAddress := AddEdit(B, 240, 38, 60);
  FAddress.NumbersOnly := True;
  FAddress.Text := '1';
  FTestInfo := AddLabel(B, '', 14, 72, 330);
  FTestInfo.WordWrap := True;
  FTestInfo.Height := 42;
end;

procedure TDeviceForm.BuildMenus;

  function Add(AParent: TMenuItem; const Text: string; ATag: Integer; Click: TNotifyEvent): TMenuItem;
  begin
    Result := TMenuItem.Create(Self);
    Result.Caption := Text;
    Result.Tag := ATag;
    Result.OnClick := Click;
    AParent.Add(Result);
  end;

  procedure Kinds(const Title: string; const List: array of TChannelKind);
  var
    M: TMenuItem;
    K: TChannelKind;
  begin
    M := FAddMenu.Items;
    if Title <> '' then
      M := Add(M, Title, 0, nil);
    for K in List do
      Add(M, Tr(ChannelKindNames[K]), Ord(K), AddKindClick);
  end;

var
  I: Integer;
  F: TRangeFunction;
begin
  FAddMenu := TPopupMenu.Create(Self);
  Kinds('', [ckDimmer, ckShutter, ckRed, ckGreen, ckBlue, ckWhite, ckAmber, ckUV, ckPan, ckTilt]);
  Kinds(Tr('Farbräder und CMY'), [ckColorWheel1, ckColorWheel2, ckCyan, ckMagenta, ckYellow]);
  Kinds(Tr('Gobos und Prisma'), [ckGobo1, ckGobo1Rot, ckGobo2, ckGobo2Rot, ckPrism, ckPrismRot]);
  Kinds(Tr('Optik'), [ckFocus, ckZoom, ckIris, ckFrost]);
  Kinds(Tr('Weitere'), [ckSpeed, ckFog, ckGeneric]);
  Add(FAddMenu.Items, '-', 0, nil);
  Add(FAddMenu.Items, Tr('Feinkanal zum gewählten Kanal'), 0, AddFineClick);
  Add(FAddMenu.Items, Tr('Freier Platz (ohne Funktion)'), 0, AddFreeClick);

  FTemplateMenu := TPopupMenu.Create(Self);
  for I := 0 to High(Templates) do
    Add(FTemplateMenu.Items, Tr(Templates[I, 0]), I, TemplateClick);

  FRangeMenu := TPopupMenu.Create(Self);
  for F := Low(TRangeFunction) to High(TRangeFunction) do
    if F <> rfNone then
      Add(FRangeMenu.Items, Tr(RangeFunctionNames[F]), Ord(F), AddFuncClick);
  Add(FRangeMenu.Items, '-', 0, nil);
  for I := 0 to High(RangeTemplates) do
    Add(FRangeMenu.Items, Tr(RangeTemplates[I]), I, RangeTemplateClick);
end;

destructor TDeviceForm.Destroy;
begin
  if FTimer <> nil then
    FTimer.Enabled := False;
  if FController <> nil then
    FController.Engine.Kernel.SetProbe(0, 0, nil);
  if FPanel <> nil then
    FPanel.Controller := nil;
  FPreview.Free;
  FType.Free;
  FUndo.Free;
  inherited;
end;

procedure TDeviceForm.Load(Controller: TController; Source: TFixtureType; Mode: TDeviceEditMode;
  Fixture: TFixture);
var
  C: TFixtureChannel;
begin
  FController := Controller;
  FMode := Mode;
  if Source = nil then
  begin
    FType := TFixtureType.Create;
    FType.Image := 'ledpar64.png';
  end
  else
  begin
    FType := Source.Clone;
    FSourceKey := Source.Key;
  end;
  if Mode = demCopy then
    FType.Name := FType.Name + Tr(' (Kopie)');
  if Mode in [demNew, demCopy] then
    FSourceKey := '';
  FType.Key := 'editor';
  FType.AssignKeys;
  for C in FType.Channels do
    C.OldKey := C.Key;
  if Source <> nil then
    // AssignKeys kann bei fremden Dateien andere Schlüssel vergeben
    for var I := 0 to Min(Source.Channels.Count, FType.Channels.Count) - 1 do
      for C in FType.Channels do
        if C.Offset = Source.Channels[I].Offset then
          C.OldKey := Source.Channels[I].Key;
  if Fixture <> nil then
  begin
    FUniverse.Text := (Fixture.Universe + 1).ToString;
    FAddress.Text := (Fixture.Address + 1).ToString;
  end;
  if FType.Channels.Count > 0 then
    FChannel := FType.Channels[0].Offset;
  FPreview := TController.Create;
  FPanel.Controller := FPreview;
  RefreshAll;
  RebuildPreview;
  FTimer.Enabled := True;
end;

{ --- Zustand und Rückgängig --- }

function TDeviceForm.Channel: TFixtureChannel;
var
  Fine: Boolean;
begin
  Result := nil;
  if FChannel >= 0 then
    Result := FType.ChannelAt(FChannel, Fine);
end;

function TDeviceForm.HasRange: Boolean;
begin
  Result := (Channel <> nil) and InRange(FRange, 0, High(Channel.Ranges));
end;

procedure TDeviceForm.BeginEdit(const MergeKey: string);
var
  S: TState;
  O: TJSONObject;
  C: TFixtureChannel;
begin
  FChanged := True;
  if (MergeKey <> '') and (FUndo.Count > 0) and (FUndo.Last.MergeKey = MergeKey) then
    Exit;
  O := FType.ToJson;
  try
    S.Json := O.ToJSON;
  finally
    O.Free;
  end;
  S.OldKeys := nil;
  for C in FType.Channels do
    S.OldKeys := S.OldKeys + [C.OldKey];
  S.MergeKey := MergeKey;
  S.Channel := FChannel;
  S.Range := FRange;
  FUndo.Add(S);
  if FUndo.Count > 200 then
    FUndo.Delete(0);
end;

procedure TDeviceForm.EndEdit;
begin
  FType.AssignKeys;
  FPreviewDue := GetTickCount64 + 150;
  RefreshAll;
end;

procedure TDeviceForm.UndoClick(Sender: TObject);
var
  S: TState;
  V: TJSONValue;
  T: TFixtureType;
  I: Integer;
begin
  if FUndo.Count = 0 then
    Exit;
  S := FUndo.Last;
  FUndo.Delete(FUndo.Count - 1);
  T := TFixtureType.Create;
  V := ParseJson(TEncoding.UTF8.GetBytes(S.Json));
  try
    // Ein leeres Gerät lässt sich nicht aus JSON laden
    if Length(S.OldKeys) > 0 then
      T.FromJson(TJSONObject(V))
    else
    begin
      T.Key := 'editor';
      T.Name := TJSONObject(V).Str('name');
      T.Vendor := TJSONObject(V).Str('vendor');
      T.Image := TJSONObject(V).Str('image');
      T.ChannelCount := TJSONObject(V).Int('channelCount');
    end;
    for I := 0 to T.Channels.Count - 1 do
      T.Channels[I].OldKey := S.OldKeys[I];
  except
    V.Free;
    T.Free;
    raise;
  end;
  V.Free;
  FType.Free;
  FType := T;
  FChannel := S.Channel;
  FRange := S.Range;
  EndEdit;
end;

{ --- Anzeige --- }

procedure TDeviceForm.RefreshAll;
var
  Items: TArray<TPcdItem>;
  I: TPcdItem;
  K: Integer;
  C: TFixtureChannel;
  Fine: Boolean;
  R: TFixtureRange;
begin
  FUpdating := True;
  try
    FVendor.Text := FType.Vendor;
    FName.Text := FType.Name;
    FImage.FileName := FixtureImageFile(FType.Image);
    FImage.Invalidate;
    FCellsX.Text := FType.CellsX.ToString;
    FCellsY.Text := FType.CellsY.ToString;
    FOrder.ItemIndex := EnsureRange(FType.CellOrder - 1, 0, 3);
    FOrder.Enabled := FType.CellCount > 1;
    FChannel := EnsureRange(FChannel, -1, FType.ChannelCount - 1);
    for K := 0 to FType.ChannelCount - 1 do
    begin
      C := FType.ChannelAt(K, Fine);
      I := Default(TPcdItem);
      I.Id := K.ToString;
      if C = nil then
      begin
        I.Title := Format(Tr('%d  frei'), [K + 1]);
        I.Sub := Tr('ohne Funktion');
      end
      else if Fine then
      begin
        I.Title := Format(Tr('%d  %s fein'), [K + 1, C.Title]);
        I.Sub := Format(Tr('zu Kanal %d'), [C.Offset + 1]);
      end
      else
      begin
        I.Title := Format('%d  %s', [K + 1, C.Title]);
        if C.Name <> C.Title then
          I.Sub := C.Name;
        if C.FineOffset >= 0 then
          I.Sub := Tr('16 Bit');
        if C.Ranges <> nil then
          I.Sub := Format(Tr('%d Bereiche'), [Length(C.Ranges)]);
        for R in C.Ranges do
          if (R.Color >= 0) and (Length(I.Colors) < 5) then
            I.Colors := I.Colors + [TRGB.FromInt(R.Color)];
      end;
      Items := Items + [I];
    end;
    FChannels.SetItems(Items);
    if FChannel >= 0 then
      FChannels.SetSelection([FChannel.ToString], True)
    else
      FChannels.SetSelection([]);
    FUpBtn.Enabled := FChannel > 0;
    FDownBtn.Enabled := (FChannel >= 0) and (FChannel < FType.ChannelCount - 1);
    FDeleteBtn.Enabled := FChannel >= 0;
    FUndoBtn.Enabled := FUndo.Count > 0;
  finally
    FUpdating := False;
  end;
  RefreshChannel;
end;

/// Alle Fehler, dazu Hinweise zum gewählten Kanal
procedure TDeviceForm.RefreshProblems;
var
  M: TMessageList;
  Text: string;
  P: TPCDMessage;
  Severity: TMessageSeverity;
begin
  M := TMessageList.Create;
  try
    FType.Check(M);
    Text := '';
    for Severity := msError downto msWarning do
      for P in M do
        if (P.Severity = Severity) and (Text.CountChar(#10) < 3) and ((Severity = msError) or
          not P.Text.StartsWith(Tr('Kanal ')) or P.Text.StartsWith(Format(Tr('Kanal %d '), [FChannel + 1]))) then
          Text := Text + P.Text + sLineBreak;
    FProblem.Caption := Text;
    FProblem.Font.Color := IfThen(M.CountOf(msError) > 0, ColDanger, ColWarn);
  finally
    M.Free;
  end;
end;

procedure TDeviceForm.RefreshChannel;
var
  C: TFixtureChannel;
  Fine, Scaled: Boolean;
  K: Integer;
  Other: TFixtureChannel;
begin
  RefreshProblems;
  FUpdating := True;
  try
    Fine := False;
    C := nil;
    if FChannel >= 0 then
      C := FType.ChannelAt(FChannel, Fine);
    FChannelPage.Visible := (C <> nil) and not Fine;
    if FType.ChannelCount = 0 then
      FNoChannel.Caption := Tr('Beginne links mit einer Vorlage (Blatt-Symbol) oder füge die Kanäle einzeln hinzu.')
    else if Fine then
      FNoChannel.Caption := Format(Tr('Dieser Kanal liefert die Feinstufen für "%s". Einstellungen stehen bei Kanal %d.'),
        [C.Title, C.Offset + 1])
    else if FChannel >= 0 then
      FNoChannel.Caption := Tr('Dieser Platz hat keine Funktion. Er bleibt immer auf 0. ' +
        'Bei einem anderen Kanal kannst du ihn als Feinkanal eintragen.')
    else
      FNoChannel.Caption := Tr('Wähle links einen Kanal aus.');
    if not FChannelPage.Visible then
      Exit;
    Scaled := C.Kind in ScaledKinds;
    FKind.ItemIndex := Ord(C.Kind);
    FChannelName.Text := C.Name;
    FFine.Items.BeginUpdate;
    FFine.Items.Clear;
    FFine.Items.AddObject(Tr('keiner'), TObject(-1));
    FFine.ItemIndex := 0;
    for K := 0 to FType.ChannelCount - 1 do
    begin
      Other := FType.ChannelAt(K, Fine);
      if (Other = nil) or (Fine and (Other = C)) then
      begin
        FFine.Items.AddObject(Format(Tr('Kanal %d'), [K + 1]), TObject(NativeInt(K)));
        if K = C.FineOffset then
          FFine.ItemIndex := FFine.Items.Count - 1;
      end;
    end;
    FFine.Items.EndUpdate;
    FDefaultLabel.Caption := IfThen(Scaled, Tr('Grundstellung (0–100 %)'), Tr('Grundstellung (0–255)'));
    FDefault.Text := Round(C.Default * IfThen(Scaled, 100, 255)).ToString;
    FFade.Checked := C.Fade;
  finally
    FUpdating := False;
  end;
  RefreshBar;
end;

procedure TDeviceForm.RefreshBar;
var
  C: TFixtureChannel;
  Items: TArray<TPcdItem>;
  I: TPcdItem;
  K: Integer;
  R: TFixtureRange;
begin
  C := Channel;
  if C = nil then
    Exit;
  FUpdating := True;
  try
    FRange := EnsureRange(FRange, -1, High(C.Ranges));
    if (FRange < 0) and (C.Ranges <> nil) then
      FRange := 0;
    FRangeBar.Show(C.Ranges, FRange);
    for K := 0 to High(C.Ranges) do
    begin
      R := C.Ranges[K];
      I := Default(TPcdItem);
      I.Id := K.ToString;
      I.Title := Format('%d – %d   %s', [R.ValueFrom, R.ValueTo, R.Title]);
      if R.Name <> '' then
        I.Sub := Tr(RangeFunctionNames[R.Func]);
      if (R.Func in VariableFunctions) and R.Reversed then
        I.Sub := I.Sub + IfThen(I.Sub <> '', ', ', '') + Tr('umgekehrt');
      if R.Color >= 0 then
        I.Colors := [TRGB.FromInt(R.Color)];
      if R.Image <> '' then
        I.Image := GoboImageFile(R.Image);
      Items := Items + [I];
    end;
    FRanges.SetItems(Items);
    FRangePage.Visible := FRange >= 0;
    FDeleteRangeBtn.Enabled := FRange >= 0;
    FStartBtn.Enabled := FRange >= 0;
    FEndBtn.Enabled := FRange >= 0;
    if FRange < 0 then
      Exit;
    FRanges.SetSelection([FRange.ToString], True);
    R := C.Ranges[FRange];
    FFrom.Text := R.ValueFrom.ToString;
    FTo.Text := R.ValueTo.ToString;
    FFunc.ItemIndex := Ord(R.Func);
    FRangeName.Text := R.Name;
    FReversed.Checked := R.Reversed;
    FReversed.Enabled := R.Func in VariableFunctions;
    FColorBtn.Enabled := R.Func in [rfSlot, rfShake];
    FImageBtn.Enabled := FColorBtn.Enabled;
  finally
    FUpdating := False;
  end;
end;

procedure TDeviceForm.RebuildPreview;
var
  O: TAddFixtureOptions;
  T: TFixtureType;
begin
  FPreviewDue := 0;
  if (FType.Channels.Count = 0) or (FType.Footprint > UniverseSize) then
  begin
    FPreview.NewProject;
    FPanel.Rebuild;
    Exit;
  end;
  T := FType.Clone;
  try
    if T.Name = '' then
      T.Name := Tr('Neues Gerät');
    if FPreview.Engine.Project.Fixtures.Count = 0 then
    begin
      O := Default(TAddFixtureOptions);
      O.Count := 1;
      O.Name := T.Name;
      FPreview.AddFixtures(T, O);
      FPreview.SelectAll;
      // Mit offenem Dimmer sieht man am Gerät sofort, was die Kanäle tun
      FPreview.SetAttribute('dimmer', 1);
    end
    else
    begin
      FPreview.ReplaceDevice(T.Key, T);
      FPreview.Engine.Project.Fixtures[0].Name := T.Name;
    end;
  finally
    T.Free;
  end;
  FPanel.Rebuild;
  FPreview.Engine.Kernel.Tick(GetTickCount64);
  FFrame := nil; // durch die Änderung andere Werte sind keine Bedienung
end;

procedure TDeviceForm.Tick(Sender: TObject);
var
  Bytes: TBytes;
  C: TFixtureChannel;
  I, U, A: Integer;
  Changed: Boolean;
begin
  if (FPreviewDue > 0) and (GetTickCount64 >= FPreviewDue) then
    RebuildPreview;
  FPreview.Engine.Kernel.Tick(GetTickCount64);
  FPanel.UpdateLive;
  if FPreview.Engine.Project.Fixtures.Count = 0 then
  begin
    FController.Engine.Kernel.SetProbe(0, 0, nil);
    Exit;
  end;
  SetLength(Bytes, FPreview.Engine.Project.Fixtures[0].FixtureType.Footprint);
  Move(FPreview.Engine.Kernel.GetFrame[0][0], Bytes[0], Length(Bytes));
  Changed := (Length(FFrame) = Length(Bytes)) and not CompareMem(@FFrame[0], @Bytes[0], Length(Bytes));
  FFrame := Copy(Bytes);
  if Changed then
    FRaw := -1; // in der Vorschau wurde etwas bedient
  C := Channel;
  if (C <> nil) and (C.Offset < Length(Bytes)) then
  begin
    if FRaw >= 0 then
    begin
      // In allen Leuchtfeldern denselben Kanal
      I := C.Offset;
      while I < Length(Bytes) do
      begin
        Bytes[I] := FRaw;
        Inc(I, FType.ChannelCount);
      end;
    end;
    FRangeBar.Value := Bytes[C.Offset];
  end;

  U := StrToIntDef(FUniverse.Text, 0) - 1;
  A := StrToIntDef(FAddress.Text, 0) - 1;
  if not FTest.Checked then
  begin
    FTestInfo.Caption := Tr('Schließe das Gerät an und stelle seine Startadresse ein.');
    FController.Engine.Kernel.SetProbe(0, 0, nil);
  end
  else if not InRange(A, 0, UniverseSize - 1) or not InRange(U, 0, FController.Engine.Patch.UniverseCount - 1) then
  begin
    FTestInfo.Caption := Tr('Dieses Universum oder diese Adresse gibt es nicht. Richte zuerst einen DMX-Ausgang ein.');
    FController.Engine.Kernel.SetProbe(0, 0, nil);
  end
  else
  begin
    if FController.Engine.Kernel.Blackout then
      FTestInfo.Caption := Tr('Blackout ist eingeschaltet, deshalb bleibt das Gerät dunkel.')
    else if FController.Engine.Project.Outputs.Count = 0 then
      FTestInfo.Caption := Tr('Es ist noch kein DMX-Ausgang eingerichtet.')
    else
      FTestInfo.Caption := Tr('Das Gerät folgt der Vorschau und dem Balken.');
    FController.Engine.Kernel.SetProbe(U, A, Bytes);
  end;
end;

procedure TDeviceForm.TestClick(Sender: TObject);
begin
  if FTest.Checked and (FPreview.Engine.Project.Fixtures.Count > 0) then
  begin
    FPreview.SetAttribute('dimmer', 1);
    FPreview.SetColor(TRGB.Create(1, 1, 1));
  end;
end;

{ --- Kanäle --- }

procedure TDeviceForm.MenuClick(Sender: TObject);
var
  B: TPcdButton;
  P: TPoint;
begin
  B := TPcdButton(Sender);
  P := B.ClientToScreen(Point(0, B.Height));
  if Sender = FAddBtn then
    FAddMenu.Popup(P.X, P.Y)
  else if Sender = FTemplateBtn then
    FTemplateMenu.Popup(P.X, P.Y)
  else
    FRangeMenu.Popup(P.X, P.Y);
end;

procedure TDeviceForm.InsertChannel(Kind: TChannelKind; At: Integer);
var
  C: TFixtureChannel;
begin
  FType.InsertOffset(At);
  C := TFixtureChannel.Create;
  C.Kind := Kind;
  C.Name := Tr(ChannelKindNames[Kind]);
  C.Offset := At;
  C.Fade := not(Kind in SnapKinds);
  if Kind in [ckPan, ckTilt] then
    C.Default := 0.5;
  FType.Channels.Add(C);
  FChannel := At;
  FRange := -1;
end;

procedure TDeviceForm.InsertFine(Coarse: TFixtureChannel; At: Integer);
begin
  FType.InsertOffset(At);
  Coarse.FineOffset := At;
end;

procedure TDeviceForm.AddKindClick(Sender: TObject);
var
  Kind: TChannelKind;
  At: Integer;
  Fine: Boolean;
  C: TFixtureChannel;
begin
  Kind := TChannelKind(TMenuItem(Sender).Tag);
  At := FChannel + 1;
  if FChannel < 0 then
    At := FType.ChannelCount;
  // Nicht zwischen einen Kanal und seinen Feinkanal
  if At < FType.ChannelCount then
  begin
    C := FType.ChannelAt(At, Fine);
    if Fine and (C.Offset = At - 1) then
      Inc(At);
  end;
  if FType.ChannelCount >= UniverseSize then
    Exit;
  BeginEdit;
  InsertChannel(Kind, At);
  FRaw := -1;
  EndEdit;
end;

procedure TDeviceForm.AddFineClick(Sender: TObject);
var
  C: TFixtureChannel;
begin
  C := Channel;
  if (C = nil) or (C.FineOffset >= 0) then
  begin
    ShowNote(Tr('Feinkanal'), Tr('Wähle zuerst einen Kanal aus, der noch keinen Feinkanal hat, zum Beispiel Pan.'));
    Exit;
  end;
  BeginEdit;
  InsertFine(C, C.Offset + 1);
  EndEdit;
end;

procedure TDeviceForm.AddFreeClick(Sender: TObject);
begin
  BeginEdit;
  FType.InsertOffset(FType.ChannelCount);
  FChannel := FType.ChannelCount - 1;
  EndEdit;
end;

procedure TDeviceForm.TemplateClick(Sender: TObject);
var
  Part: string;
begin
  BeginEdit;
  while FType.ChannelCount > 0 do
    FType.DeleteOffset(FType.ChannelCount - 1);
  for Part in Templates[TMenuItem(Sender).Tag, 1].Split([' ']) do
    if Part = '+' then
      InsertFine(FType.Channels.Last, FType.ChannelCount)
    else
    begin
      InsertChannel(ChannelKindFromKey(Part), FType.ChannelCount);
      case FType.Channels.Last.Kind of
        ckShutter:
          FType.Channels.Last.Ranges := [TFixtureRange.Create(rfOpen, 0, 9), TFixtureRange.Create(rfStrobe, 10, 255)];
        ckGobo1Rot:
          FType.Channels.Last.Ranges := [TFixtureRange.Create(rfNone, 0, 127, Tr('Position')),
            TFixtureRange.Create(rfRotateLeft, 128, 189), TFixtureRange.Create(rfStop, 190, 193),
            TFixtureRange.Create(rfRotateRight, 194, 255)];
      end;
      if FType.Channels.Last.Kind = ckGobo1Rot then
      begin
        FType.Channels.Last.Ranges[1].Reversed := True;
        FType.Channels.Last.Default := ByteToValue(191);
      end;
    end;
  FChannel := 0;
  FRange := -1;
  FRaw := -1;
  EndEdit;
end;

procedure TDeviceForm.MoveClick(Sender: TObject);
var
  Target: Integer;
begin
  Target := FChannel + IfThen(Sender = FUpBtn, -1, 1);
  if (FChannel < 0) or not InRange(Target, 0, FType.ChannelCount - 1) then
    Exit;
  BeginEdit;
  FType.SwapOffsets(FChannel, Target);
  FChannel := Target;
  EndEdit;
end;

procedure TDeviceForm.DeleteChannelClick(Sender: TObject);
begin
  if FChannel < 0 then
    Exit;
  BeginEdit;
  FType.DeleteOffset(FChannel);
  FRange := -1;
  FRaw := -1;
  EndEdit;
end;

procedure TDeviceForm.ListSelect(Sender: TObject);
begin
  if FUpdating then
    Exit;
  FChannel := StrToIntDef(FChannels.SelectedId, -1);
  FRange := -1;
  FRaw := -1;
  FUpBtn.Enabled := FChannel > 0;
  FDownBtn.Enabled := (FChannel >= 0) and (FChannel < FType.ChannelCount - 1);
  FDeleteBtn.Enabled := FChannel >= 0;
  RefreshChannel;
end;

procedure TDeviceForm.KindChange(Sender: TObject);
var
  C: TFixtureChannel;
  Old: string;
begin
  C := Channel;
  if FUpdating or (C = nil) or (FKind.ItemIndex = Ord(C.Kind)) then
    Exit;
  BeginEdit;
  Old := Tr(ChannelKindNames[C.Kind]);
  C.Kind := TChannelKind(FKind.ItemIndex);
  if (C.Name = '') or (C.Name = Old) then
    C.Name := Tr(ChannelKindNames[C.Kind]);
  C.Fade := not(C.Kind in SnapKinds);
  EndEdit;
end;

procedure TDeviceForm.FineChange(Sender: TObject);
var
  C: TFixtureChannel;
begin
  C := Channel;
  if FUpdating or (C = nil) or (FFine.ItemIndex < 0) then
    Exit;
  BeginEdit;
  C.FineOffset := NativeInt(FFine.Items.Objects[FFine.ItemIndex]);
  EndEdit;
end;

procedure TDeviceForm.FadeClick(Sender: TObject);
begin
  if FUpdating or (Channel = nil) then
    Exit;
  BeginEdit;
  Channel.Fade := FFade.Checked;
  EndEdit;
end;

procedure TDeviceForm.OrderChange(Sender: TObject);
begin
  if FUpdating then
    Exit;
  BeginEdit;
  FType.CellOrder := FOrder.ItemIndex + 1;
  EndEdit;
end;

procedure TDeviceForm.ImageClick(Sender: TObject);
var
  Image: string;
begin
  Image := FType.Image;
  if not ChooseImage(Tr('Gerätebild wählen'), 'Devicepictures', Image) then
    Exit;
  BeginEdit;
  FType.Image := Image;
  EndEdit;
end;

/// Textfelder gelten beim Verlassen oder mit Enter
procedure TDeviceForm.FieldExit(Sender: TObject);
var
  C: TFixtureChannel;
  Text: string;
  N, I: Integer;
begin
  if FUpdating or (FType = nil) then
    Exit;
  C := Channel;
  Text := Trim(TEdit(Sender).Text);
  N := StrToIntDef(Text, -1);
  if Sender = FVendor then
  begin
    if Text = FType.Vendor then
      Exit;
    BeginEdit;
    FType.Vendor := Text;
  end
  else if Sender = FName then
  begin
    if Text = FType.Name then
      Exit;
    BeginEdit;
    FType.Name := Text;
  end
  else if (Sender = FCellsX) or (Sender = FCellsY) then
  begin
    if (Sender = FCellsX) and (N = FType.CellsX) or (Sender = FCellsY) and (N = FType.CellsY) then
      Exit;
    if InRange(N, 1, UniverseSize) then
    begin
      BeginEdit;
      if Sender = FCellsX then
        FType.CellsX := N
      else
        FType.CellsY := N;
    end;
  end
  else if C = nil then
    Exit
  else if Sender = FChannelName then
  begin
    if Text = C.Name then
      Exit;
    BeginEdit;
    C.Name := Text;
  end
  else if Sender = FDefault then
  begin
    I := IfThen(C.Kind in ScaledKinds, 100, 255);
    if N = Round(C.Default * I) then
      Exit;
    if InRange(N, 0, I) then
    begin
      BeginEdit;
      C.Default := N / I;
    end;
  end
  else if not HasRange then
    Exit
  else if Sender = FRangeName then
  begin
    if Text = C.Ranges[FRange].Name then
      Exit;
    BeginEdit;
    C.Ranges[FRange].Name := Text;
    if (C.Ranges[FRange].Color < 0) and (C.Kind in [ckColorWheel1, ckColorWheel2]) then
      for I := 0 to High(KnownColors) do
        if SameText(KnownColors[I].Name, Text) or SameText(Tr(KnownColors[I].Name), Text) then
          C.Ranges[FRange].Color := KnownColors[I].Color;
  end
  else if (Sender = FFrom) or (Sender = FTo) then
  begin
    with C.Ranges[FRange] do
      if (Sender = FFrom) and (N = ValueFrom) or (Sender = FTo) and (N = ValueTo) then
        Exit;
    if InRange(N, 0, 255) then
    begin
      BeginEdit;
      if Sender = FFrom then
      begin
        C.Ranges[FRange].ValueFrom := N;
        C.Ranges[FRange].ValueTo := Max(N, C.Ranges[FRange].ValueTo);
      end
      else
      begin
        C.Ranges[FRange].ValueTo := N;
        C.Ranges[FRange].ValueFrom := Min(N, C.Ranges[FRange].ValueFrom);
      end;
      SortRanges(C);
    end;
  end;
  EndEdit;
end;

{ --- Bereiche --- }

/// Ordnet nach Anfangswert, die Auswahl wandert mit
procedure TDeviceForm.SortRanges(C: TFixtureChannel);
var
  I, K: Integer;
  R: TFixtureRange;
begin
  for I := 1 to High(C.Ranges) do
  begin
    K := I;
    while (K > 0) and (C.Ranges[K].ValueFrom < C.Ranges[K - 1].ValueFrom) do
    begin
      R := C.Ranges[K];
      C.Ranges[K] := C.Ranges[K - 1];
      C.Ranges[K - 1] := R;
      if FRange = K then
        FRange := K - 1
      else if FRange = K - 1 then
        FRange := K;
      Dec(K);
    end;
  end;
end;

procedure TDeviceForm.AddRange(Func: TRangeFunction);
var
  C: TFixtureChannel;
  Used: array [0 .. 255] of Boolean;
  R: TFixtureRange;
  I, Lo, Hi: Integer;
begin
  C := Channel;
  if C = nil then
    Exit;
  FillChar(Used, SizeOf(Used), 0);
  for R in C.Ranges do
    for I := R.ValueFrom to R.ValueTo do
      Used[I] := True;
  // Zuerst die Lücke am eingestellten Wert, sonst die erste
  Lo := FRangeBar.Value;
  if (Lo < 0) or Used[Lo] then
  begin
    Lo := 0;
    while (Lo < 256) and Used[Lo] do
      Inc(Lo);
  end
  else
    while (Lo > 0) and not Used[Lo - 1] do
      Dec(Lo);
  if Lo > 255 then
  begin
    // Alles belegt: den Bereich am eingestellten Wert teilen
    I := FRange;
    if FRangeBar.Value >= 0 then
      I := Max(0, C.RangeAt(ByteToValue(FRangeBar.Value)));
    if (I < 0) or (C.Ranges[I].ValueFrom = C.Ranges[I].ValueTo) then
    begin
      ShowNote(Tr('Bereich'), Tr('Hier ist kein Platz. Verkleinere zuerst einen anderen Bereich.'));
      Exit;
    end;
    Hi := C.Ranges[I].ValueTo;
    Lo := FRangeBar.Value;
    if (Lo <= C.Ranges[I].ValueFrom) or (Lo > Hi) then
      Lo := (C.Ranges[I].ValueFrom + Hi + 1) div 2;
    BeginEdit;
    C.Ranges[I].ValueTo := Lo - 1;
  end
  else
  begin
    Hi := Lo;
    while (Hi < 255) and not Used[Hi + 1] do
      Inc(Hi);
    BeginEdit;
  end;
  C.Ranges := C.Ranges + [TFixtureRange.Create(Func, Lo, Hi)];
  FRange := High(C.Ranges);
  SortRanges(C);
  if (Length(C.Ranges) > 1) and not(C.Kind in ScaledKinds) then
    C.Fade := False;
  EndEdit;
end;

procedure TDeviceForm.SetRanges(const Ranges: TArray<TFixtureRange>);
begin
  BeginEdit;
  Channel.Ranges := Ranges;
  if (Length(Ranges) > 1) and not(Channel.Kind in ScaledKinds) then
    Channel.Fade := False;
  FRange := 0;
  EndEdit;
end;

procedure TDeviceForm.AddFuncClick(Sender: TObject);
begin
  AddRange(TRangeFunction(TMenuItem(Sender).Tag));
end;

procedure TDeviceForm.FillWheel;
var
  Text: string;
  Parts: TArray<string>;
  Count, Last, I: Integer;
  List: TArray<TFixtureRange>;
begin
  Text := Tr('8 bis 63');
  if not AskText(Tr('Rad mit gleich großen Plätzen'), Tr('Wie viele Plätze hat das Rad, und bei welchem Kanalwert endet ' +
    'der letzte? Zum Beispiel: 8 bis 63'), Text) then
    Exit;
  for I := 1 to Length(Text) do
    if not CharInSet(Text[I], ['0' .. '9']) then
      Text[I] := ' ';
  Parts := Text.Split([' '], TStringSplitOptions.ExcludeEmpty);
  Count := 0;
  Last := 255;
  if Length(Parts) > 0 then
    Count := StrToIntDef(Parts[0], 0);
  if Length(Parts) > 1 then
    Last := StrToIntDef(Parts[1], -1);
  if not InRange(Last, 0, 255) or not InRange(Count, 1, Last + 1) then
  begin
    ShowNote(Tr('Rad'), Tr('Gib zwei Zahlen ein, zum Beispiel: 8 bis 63'));
    Exit;
  end;
  for I := 0 to Count - 1 do
    List := List + [TFixtureRange.Create(rfSlot, I * (Last + 1) div Count, (I + 1) * (Last + 1) div Count - 1,
      IfThen(I = 0, Tr('Offen'), Tr('Platz ') + (I + 1).ToString))];
  if Channel.Kind in [ckColorWheel1, ckColorWheel2] then
    List[0].Color := $FFFFFF;
  SetRanges(List);
end;

procedure TDeviceForm.RangeTemplateClick(Sender: TObject);
var
  L: TArray<TFixtureRange>;
begin
  if Channel = nil then
    Exit;
  case TMenuItem(Sender).Tag of
    0: L := [TFixtureRange.Create(rfOpen, 0, 9), TFixtureRange.Create(rfStrobe, 10, 255)];
    1: L := [TFixtureRange.Create(rfClosed, 0, 31), TFixtureRange.Create(rfOpen, 32, 63),
        TFixtureRange.Create(rfStrobe, 64, 255)];
    2:
      begin
        L := [TFixtureRange.Create(rfRotateLeft, 0, 126), TFixtureRange.Create(rfStop, 127, 128),
          TFixtureRange.Create(rfRotateRight, 129, 255)];
        L[0].Reversed := True;
      end;
    3: L := [TFixtureRange.Create(rfLevel, 0, 189), TFixtureRange.Create(rfStrobe, 190, 255)];
  else
    FillWheel;
    Exit;
  end;
  SetRanges(L);
end;

procedure TDeviceForm.DeleteRangeClick(Sender: TObject);
var
  C: TFixtureChannel;
begin
  if not HasRange then
    Exit;
  C := Channel;
  BeginEdit;
  Delete(C.Ranges, FRange, 1);
  FRange := Min(FRange, High(C.Ranges));
  EndEdit;
end;

procedure TDeviceForm.RangeSelect(Sender: TObject);
begin
  if FUpdating or (Channel = nil) then
    Exit;
  FRange := StrToIntDef(FRanges.SelectedId, -1);
  if HasRange then
    SetRaw((Channel.Ranges[FRange].ValueFrom + Channel.Ranges[FRange].ValueTo) div 2);
  RefreshBar;
end;

procedure TDeviceForm.SetRaw(Value: Integer);
begin
  FRaw := Value;
  FRangeBar.Value := Value;
end;

procedure TDeviceForm.BarValue(Sender: TObject; Value: Double);
var
  I: Integer;
begin
  if Channel = nil then
    Exit;
  SetRaw(Round(Value));
  I := Channel.RangeAt(ByteToValue(FRaw));
  if (I >= 0) and (I <> FRange) then
  begin
    FRange := I;
    RefreshBar;
  end;
end;

/// Verschiebt eine Grenze. Schließt der Nachbar direkt an, wandert dessen Grenze mit.
procedure TDeviceForm.BorderMoved(Sender: TObject; Index: Integer; AtStart: Boolean; Value: Integer);
var
  C: TFixtureChannel;
  Other: Integer;
  Joined: Boolean;
begin
  C := Channel;
  if (C = nil) or not InRange(Index, 0, High(C.Ranges)) then
    Exit;
  Other := Index + IfThen(AtStart, -1, 1);
  Joined := False;
  if AtStart then
  begin
    Value := Min(Value, C.Ranges[Index].ValueTo);
    if Other >= 0 then
    begin
      Joined := C.Ranges[Other].ValueTo = C.Ranges[Index].ValueFrom - 1;
      Value := Max(Value, IfThen(Joined, C.Ranges[Other].ValueFrom, C.Ranges[Other].ValueTo) + 1);
    end;
    if Value = C.Ranges[Index].ValueFrom then
      Exit;
  end
  else
  begin
    Value := Max(Value, C.Ranges[Index].ValueFrom);
    if Other <= High(C.Ranges) then
    begin
      Joined := C.Ranges[Other].ValueFrom = C.Ranges[Index].ValueTo + 1;
      Value := Min(Value, IfThen(Joined, C.Ranges[Other].ValueTo, C.Ranges[Other].ValueFrom) - 1);
    end;
    if Value = C.Ranges[Index].ValueTo then
      Exit;
  end;
  BeginEdit(Format('border%d.%d.%d', [FChannel, Index, Ord(AtStart)]));
  if AtStart then
  begin
    C.Ranges[Index].ValueFrom := Value;
    if Joined then
      C.Ranges[Other].ValueTo := Value - 1;
  end
  else
  begin
    C.Ranges[Index].ValueTo := Value;
    if Joined then
      C.Ranges[Other].ValueFrom := Value + 1;
  end;
  FRange := Index;
  SetRaw(Value); // das Gerät zeigt, was an der Grenze geschieht
  EndEdit;
end;

procedure TDeviceForm.BorderHere(Sender: TObject);
begin
  if HasRange and (FRangeBar.Value >= 0) then
    BorderMoved(nil, FRange, Sender = FStartBtn, FRangeBar.Value);
end;

procedure TDeviceForm.FuncChange(Sender: TObject);
begin
  if FUpdating or not HasRange then
    Exit;
  BeginEdit;
  Channel.Ranges[FRange].Func := TRangeFunction(FFunc.ItemIndex);
  EndEdit;
end;

procedure TDeviceForm.ReversedClick(Sender: TObject);
begin
  if FUpdating or not HasRange then
    Exit;
  BeginEdit;
  Channel.Ranges[FRange].Reversed := FReversed.Checked;
  EndEdit;
end;

procedure TDeviceForm.ColorClick(Sender: TObject);
var
  Color: Integer;
begin
  if not HasRange then
    Exit;
  Color := Channel.Ranges[FRange].Color;
  if not PickColor(Tr('Farbe des Bereichs'), Color) then
    Exit;
  BeginEdit;
  Channel.Ranges[FRange].Color := Color;
  EndEdit;
end;

procedure TDeviceForm.GoboClick(Sender: TObject);
var
  Image: string;
begin
  if not HasRange then
    Exit;
  Image := Channel.Ranges[FRange].Image;
  if not ChooseImage(Tr('Gobobild wählen'), 'Devicepictures\Gobos', Image) then
    Exit;
  BeginEdit;
  Channel.Ranges[FRange].Image := Image;
  EndEdit;
end;

{ --- Fenster --- }

procedure TDeviceForm.KeyDown(var Key: Word; Shift: TShiftState);
begin
  if (Key = VK_RETURN) and (ActiveControl is TEdit) then
  begin
    // Enter übernimmt das Feld, gespeichert wird mit der Schaltfläche
    if (ActiveControl <> FUniverse) and (ActiveControl <> FAddress) then
      FieldExit(ActiveControl);
    Key := 0;
  end
  else if (Key = Ord('Z')) and (ssCtrl in Shift) and not(ActiveControl is TEdit) then
  begin
    UndoClick(nil);
    Key := 0;
  end;
  inherited;
end;

function TDeviceForm.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;

  function Over(C: TControl): Boolean;
  begin
    Result := C.Visible and C.ClientRect.Contains(C.ScreenToClient(MousePos));
  end;

begin
  Result := True;
  if Over(FChannels) then
    FChannels.WheelScroll(WheelDelta)
  else if FChannelPage.Visible and Over(FRanges) then
    FRanges.WheelScroll(WheelDelta)
  else if Over(FPanel) then
    FPanel.WheelScroll(WheelDelta);
end;

function TDeviceForm.CloseQuery: Boolean;
begin
  Result := inherited CloseQuery;
  if Result and FChanged and (ModalResult <> mrOk) then
    Result := AskUser(Tr('Geräteeditor'), Tr('Die Änderungen am Gerät sind noch nicht gespeichert.'),
      [Tr('Verwerfen'), Tr('Weiter bearbeiten')]) = 0;
end;

procedure TDeviceForm.Accept;
var
  M: TMessageList;
  P: TPCDMessage;
  Key: string;
  UseCount: Integer;
begin
  if ActiveControl is TEdit then
    if (ActiveControl <> FUniverse) and (ActiveControl <> FAddress) then
      FieldExit(ActiveControl);
  M := TMessageList.Create;
  try
    FType.Check(M);
    for P in M do
      if P.Severity = msError then
      begin
        ShowNote(Tr('Geräteeditor'), P.Text);
        Exit;
      end;
  finally
    M.Free;
  end;
  Key := FSourceKey;
  if Key = '' then
    Key := FController.NewDeviceKey(FType.Vendor, FType.Name);
  FType.Key := Key;
  try
    FController.SaveDevice(FType);
    UseCount := FController.DeviceUseCount(Key);
    if (UseCount > 0) and ((FMode = demProject) or (AskUser(Tr('Geräteeditor'),
      Format(Tr('Im geöffneten Projekt gibt es %d Geräte dieses Typs. Soll die Änderung auch dort gelten? ' +
      'Szenen behalten ihre Werte.'), [UseCount]), [Tr('Übernehmen'), Tr('Projekt nicht ändern')]) = 0)) then
      FController.ReplaceDevice(Key, FType);
  finally
    FType.Key := 'editor';
  end;
  SavedKey := Key;
  inherited;
end;

function EditDevice(Controller: TController; Source: TFixtureType; Mode: TDeviceEditMode;
  Fixture: TFixture; out Key: string): Boolean;
var
  F: TDeviceForm;
begin
  F := TDeviceForm.Create(Screen.ActiveCustomForm);
  try
    F.Load(Controller, Source, Mode, Fixture);
    Result := F.ShowModal = mrOk;
    Key := F.SavedKey;
  finally
    F.Free;
  end;
end;

end.
