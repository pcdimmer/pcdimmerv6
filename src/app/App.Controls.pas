unit App.Controls;

{ Eigene Bedienelemente: groß genug für Touchscreens, dunkel und ohne
  Fremdkomponenten. Alle Maße sind für 96 dpi angegeben, S() rechnet um. }

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Types,
  System.UITypes, Vcl.Controls, Vcl.Graphics, PCD.Types, PCD.Color, PCD.FixtureType;

type
  TPcdControl = class(TCustomControl)
  private
    FHover: Boolean;
    procedure WMEraseBkgnd(var Msg: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure CMMouseLeave(var Msg: TMessage); message CM_MOUSELEAVE;
    procedure CMEnabledChanged(var Msg: TMessage); message CM_ENABLEDCHANGED;
    procedure CMTextChanged(var Msg: TMessage); message CM_TEXTCHANGED;
    procedure WMGetDlgCode(var Msg: TWMGetDlgCode); message WM_GETDLGCODE;
    procedure WMFocus(var Msg: TMessage); message WM_SETFOCUS;
    procedure WMBlur(var Msg: TMessage); message WM_KILLFOCUS;
  protected
    FBackColor: TColor;
    FWantsArrows: Boolean;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure Text(R: TRect; const Value: string; Size: Integer; Color: TColor;
      Flags: Cardinal = 0; Bold: Boolean = False; const FontName: string = '');
    property Hover: Boolean read FHover;
  public
    constructor Create(AOwner: TComponent); override;
    function S(Value: Integer): Integer;
    property BackColor: TColor read FBackColor write FBackColor;
  end;

  TPcdButtonStyle = (bsNormal, bsPrimary, bsFlat, bsTab, bsDanger);

  TPcdButton = class(TPcdControl)
  private
    FStyle: TPcdButtonStyle;
    FIcon: string;
    FDown, FPressed: Boolean;
    FOnPress: TNotifyEvent;
    procedure SetOnPress(const Value: TNotifyEvent);
    procedure WMGestureStatus(var Msg: TMessage); message WM_TABLET_QUERYSYSTEMGESTURESTATUS;
    procedure WMTouch(var Msg: TMessage); message WM_TOUCH;
    procedure SetDown(Value: Boolean);
    procedure SetStyle(Value: TPcdButtonStyle);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure CreateWnd; override;
  public
    constructor Create(AOwner: TComponent); override;
    /// Reagiert schon beim Drücken statt beim Loslassen, für den Takt
    property OnPress: TNotifyEvent read FOnPress write SetOnPress;
    /// Breite (96 dpi), die Symbol und Text brauchen
    function IdealWidth: Integer;
    property Icon: string read FIcon write FIcon;
    property Down: Boolean read FDown write SetDown;
    property Style: TPcdButtonStyle read FStyle write SetStyle;
    property Caption;
    property OnClick;
  end;

/// Windows bildet Berührungen zusätzlich als Maus nach
function IsTouchMouse: Boolean;

type
  TPcdValueEvent = procedure(Sender: TObject; Value: Double) of object;

  TPcdSlider = class(TPcdControl)
  private
    FValue: Double;
    FActive: Boolean;
    FDragging: Boolean;
    FCompact, FCentered: Boolean;
    FOnChange: TPcdValueEvent;
    FOnRelease: TNotifyEvent;
    FOnFormat: TFunc<Double, string>;
    procedure SetValue(Value: Double);
    procedure SetActive(Value: Boolean);
    function BarRect: TRect;
    function ReleaseRect: TRect;
    procedure Change(NewValue: Double);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    property Value: Double read FValue write SetValue;
    /// Der Wert ist gerade direkt eingestellt (farbige Anzeige, × zum Loslassen)
    property Active: Boolean read FActive write SetActive;
    property Compact: Boolean read FCompact write FCompact;
    /// Balken von der Mitte aus (Drehrichtungen)
    property Centered: Boolean read FCentered write FCentered;
    property IsDragging: Boolean read FDragging;
    property Caption;
    property OnChange: TPcdValueEvent read FOnChange write FOnChange;
    property OnRelease: TNotifyEvent read FOnRelease write FOnRelease;
    /// Andere Anzeige als Prozent
    property OnFormat: TFunc<Double, string> read FOnFormat write FOnFormat;
  end;

  /// Logo in der Kopfzeile; Klick öffnet das Info-Fenster
  TPcdLogo = class(TPcdControl)
  protected
    procedure Paint; override;
  public
    IconOnly: Boolean;
    property OnClick;
  end;

  TPcdColorEvent = procedure(Sender: TObject; const Color: TRGB) of object;

  /// Farbfläche (Farbton waagerecht, Sättigung senkrecht), Helligkeit und Schnellfarben
  TPcdColorPicker = class(TPcdControl)
  private
    FField: TBitmap;
    FHue, FSat, FBright: Single;
    FDrag: Integer; // 0 = nichts, 1 = Fläche, 2 = Helligkeit
    FOnColor: TPcdColorEvent;
    function FieldRect: TRect;
    function BrightRect: TRect;
    function SwatchRect(Index: Integer): TRect;
    procedure BuildField(W, H: Integer);
    procedure Track(X, Y: Integer);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    destructor Destroy; override;
    /// Übernimmt die aktuelle Gerätefarbe (nicht während des Ziehens)
    procedure ShowColor(const C: TRGB);
    property OnColor: TPcdColorEvent read FOnColor write FOnColor;
  end;

  TPcdXYEvent = procedure(Sender: TObject; X, Y: Double) of object;

  TPcdXYPad = class(TPcdControl)
  private
    FX, FY: Double;
    FDragging: Boolean;
    FOnMoveXY: TPcdXYEvent;
    FHasArea: Boolean;
    FArea: TCalibration;
    FNote: string;
    FHeads: TArray<TCalibration>; // Bereiche aller bedienten Geräte
    FExtra: Double; // so weit reicht die Fläche über 0..1 hinaus
    function ToView(X, Y: Double): TPoint;
    function Reach(X, Y: Double): Integer;
    function ReachColor(Count: Integer): TColor;
    procedure MoveTo_(X, Y: Double);
    procedure Track(X, Y: Integer; Fine: Boolean);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure DblClick; override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure ShowPosition(X, Y: Double);
    /// Zeigt klein in der Ecke, welcher Teil des ganzen Bewegungsbereichs benutzt wird
    procedure ShowArea(Has: Boolean; const Area: TCalibration; const Note: string);
    /// Darf eines der Geräte über seine Ecken hinaus, wird die Fläche größer und zeigt in
    /// Grün, Orange und Rot, ob alle, einige oder nur ein Gerät eine Stelle erreichen
    procedure ShowReach(const Heads: TArray<TCalibration>);
    /// Stelle in Pixeln, die zu diesen Werten gehört
    function PointOf(X, Y: Double): TPoint;
    property Extra: Double read FExtra;
    property HasArea: Boolean read FHasArea;
    property Note: string read FNote;
    property OnMoveXY: TPcdXYEvent read FOnMoveXY write FOnMoveXY;
  end;

  /// Auswahl aus Farbrad, Gobos und anderen benannten Bereichen
  TPcdSlotGrid = class(TPcdControl)
  private
    FSlots: TArray<TFixtureRange>;
    FValue: Double;
    FHot: Integer;
    FOnChange: TPcdValueEvent;
    function Columns: Integer;
    function SlotRect(Index: Integer): TRect;
    function SlotAt(X, Y: Integer): Integer;
    procedure SetValue(V: Double);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure SetSlots(const ASlots: TArray<TFixtureRange>);
    function NeededHeight: Integer;
    property Value: Double read FValue write SetValue;
    property Caption;
    property OnChange: TPcdValueEvent read FOnChange write FOnChange;
  end;

  /// Pixel eines Matrixgeräts zum Auswählen. Lange Leisten brechen in mehrere Zeilen um.
  TPcdPixelMap = class(TPcdControl)
  private
    FColumns: Integer;           // des Geräts; 0 = eine Leiste
    FCells: TArray<Integer>;     // Pixel je Platz
    FColors: TArray<TRGB>;       // je Pixel
    FChosen, FBase: TArray<Boolean>;
    FFrom, FTo: Integer;
    FDragging, FToggleOff: Boolean;
    FOnChoose: TNotifyEvent;
    function PerRow: Integer;
    function Rows: Integer;
    function CellSize: Integer;
    function PlaceAt(X, Y: Integer): Integer;
    function AllRect: TRect;
    function AnyChosen: Boolean;
    procedure Apply;
    procedure Choose(const NewChosen: TArray<Boolean>);
    function GetSelection: TArray<Integer>;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    /// Columns = 0: eine Leiste; Cells nennt den Pixel an jedem Platz
    procedure SetLayout(Columns: Integer; const Cells: TArray<Integer>);
    procedure ShowCells(const Colors: TArray<TRGB>; const Chosen: TArray<Integer>);
    function NeededHeight: Integer;
    function PlaceRect(Place: Integer): TRect;
    property Selection: TArray<Integer> read GetSelection;
    property OnChoose: TNotifyEvent read FOnChoose write FOnChoose;
  end;

  TPcdItem = record
    Id: string;
    Title, Sub: string;
    Header: Boolean;
    Icon: string;
    Image: string;
    Colors: TArray<TRGB>;
    Active: Boolean;
    Progress: Single; // 0..1 laufender Übergang
    Warning: Boolean;
  end;

  TPcdItemEvent = procedure(Sender: TObject; const Id: string) of object;
  TPcdDragPhase = (dpMove, dpDrop, dpCancel);
  TPcdDragEvent = procedure(Sender: TObject; const Id: string; Screen: TPoint; Phase: TPcdDragPhase) of object;

  /// Gemeinsame Grundlage für Liste und Kacheln
  TPcdItems = class(TPcdControl)
  private
    FItems: TArray<TPcdItem>;
    FSelected: TStringList;
    FScroll: Integer;
    FHot, FAnchor: Integer;
    FMultiSelect, FToggle: Boolean;
    FEmptyText: string;
    FScrollDrag: Integer;
    FOnSelect: TNotifyEvent;
    FOnActivate, FOnIcon: TPcdItemEvent;
    FOnDragOut: TPcdDragEvent;
    FDragId: string;
    FDragFrom: TPoint;
    FDragging: Boolean;
    procedure SetScroll(Value: Integer);
    function MaxScroll: Integer;
    function ThumbRect: TRect;
  protected
    procedure Paint; override;
    procedure PaintItem(const Item: TPcdItem; R: TRect; Selected, Hot: Boolean); virtual; abstract;
    function ItemRect(Index: Integer): TRect; virtual; abstract; // ohne Bildlauf
    function ContentHeight: Integer; virtual;
    function IsIconHit(const R: TRect; X, Y: Integer): Boolean; virtual;
    function ItemAt(X, Y: Integer): Integer;
    procedure Resize; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    procedure DblClick; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure SetItems(const Items: TArray<TPcdItem>);
    procedure SetSelection(const Ids: TArray<string>; ScrollTo: Boolean = False);
    property Items: TArray<TPcdItem> read FItems;
    function Selection: TArray<string>;
    function Count: Integer;
    function SelectedId: string;
    procedure WheelScroll(Delta: Integer);
    /// Aktualisiert nur die Laufanzeige
    procedure SetActive(const Id: string; Active: Boolean; Progress: Single);
    property MultiSelect: Boolean read FMultiSelect write FMultiSelect;
    /// Jeder Klick schaltet die Auswahl des Eintrags um
    property Toggle: Boolean read FToggle write FToggle;
    property EmptyText: string read FEmptyText write FEmptyText;
    property OnSelect: TNotifyEvent read FOnSelect write FOnSelect;
    property OnActivate: TPcdItemEvent read FOnActivate write FOnActivate;
    property OnIcon: TPcdItemEvent read FOnIcon write FOnIcon;
    /// Ein Eintrag wird mit gedrückter Maustaste aus der Liste gezogen
    property OnDragOut: TPcdDragEvent read FOnDragOut write FOnDragOut;
    property OnMouseUp;
    property PopupMenu;
  end;

  TPcdList = class(TPcdItems)
  protected
    procedure PaintItem(const Item: TPcdItem; R: TRect; Selected, Hot: Boolean); override;
    function ItemRect(Index: Integer): TRect; override;
    function IsIconHit(const R: TRect; X, Y: Integer): Boolean; override;
  end;

  /// Große Tasten für den Showbetrieb: ein Druck startet oder beendet
  TPcdTiles = class(TPcdItems)
  protected
    procedure PaintItem(const Item: TPcdItem; R: TRect; Selected, Hot: Boolean); override;
    function ItemRect(Index: Integer): TRect; override;
    function IsIconHit(const R: TRect; X, Y: Integer): Boolean; override;
  end;

implementation

uses
  PCD.Lang, System.Math, Vcl.Forms, App.Theme;

const
  SwatchCount = 12;
  Swatches: array [0 .. SwatchCount - 1] of Integer = ($FFFFFF, $FFC58A, $FF0000, $FF5A00, $FFA800,
    $FFFF00, $00FF00, $00FFA0, $00FFFF, $0000FF, $8000FF, $FF00A0);

{ TPcdControl }

constructor TPcdControl.Create(AOwner: TComponent);
begin
  inherited;
  ControlStyle := [csCaptureMouse, csClickEvents, csDoubleClicks, csSetCaption, csOpaque];
  DoubleBuffered := True;
  FBackColor := ColPanel;
  Width := 100;
  Height := 32;
end;

function TPcdControl.S(Value: Integer): Integer;
begin
  Result := MulDiv(Value, FCurrentPPI, 96);
end;

procedure TPcdControl.WMEraseBkgnd(var Msg: TWMEraseBkgnd);
begin
  Msg.Result := 1;
end;

procedure TPcdControl.CMMouseLeave(var Msg: TMessage);
begin
  inherited;
  FHover := False;
  Invalidate;
end;

procedure TPcdControl.CMEnabledChanged(var Msg: TMessage);
begin
  inherited;
  Invalidate;
end;

procedure TPcdControl.CMTextChanged(var Msg: TMessage);
begin
  inherited;
  Invalidate;
end;

procedure TPcdControl.WMGetDlgCode(var Msg: TWMGetDlgCode);
begin
  inherited;
  if FWantsArrows then
    Msg.Result := Msg.Result or DLGC_WANTARROWS;
end;

procedure TPcdControl.WMFocus(var Msg: TMessage);
begin
  inherited;
  Invalidate;
end;

procedure TPcdControl.WMBlur(var Msg: TMessage);
begin
  inherited;
  Invalidate;
end;

procedure TPcdControl.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  if not FHover then
  begin
    FHover := True;
    Invalidate;
  end;
  inherited;
end;

procedure TPcdControl.Text(R: TRect; const Value: string; Size: Integer; Color: TColor;
  Flags: Cardinal; Bold: Boolean; const FontName: string);
var
  T: string;
begin
  if FontName = '' then
    Canvas.Font.Name := TextFont
  else
    Canvas.Font.Name := FontName;
  Canvas.Font.Height := -S(Size);
  Canvas.Font.Color := Color;
  if Bold then
    Canvas.Font.Style := [fsBold]
  else
    Canvas.Font.Style := [];
  Canvas.Brush.Style := bsClear;
  T := Value;
  if Flags and DT_WORDBREAK = 0 then
    Flags := Flags or DT_SINGLELINE or DT_VCENTER;
  DrawText(Canvas.Handle, PChar(T), Length(T), R, Flags or DT_NOPREFIX or DT_END_ELLIPSIS);
end;

{ TPcdButton }

constructor TPcdButton.Create(AOwner: TComponent);
begin
  inherited;
  TabStop := True;
  Cursor := crHandPoint;
end;

function IsTouchMouse: Boolean;
begin
  Result := (GetMessageExtraInfo and $FFFFFF00) = $FF515700;
end;

procedure TPcdButton.CreateWnd;
begin
  inherited;
  if Assigned(FOnPress) then
    RegisterTouchWindow(Handle, 0);
end;

procedure TPcdButton.SetOnPress(const Value: TNotifyEvent);
begin
  FOnPress := Value;
  if HandleAllocated then
    RegisterTouchWindow(Handle, 0);
end;

procedure TPcdButton.WMGestureStatus(var Msg: TMessage);
begin
  // Ohne das wartet Windows beim Berühren auf Gesten und der Druck käme verspätet
  if Assigned(FOnPress) then
    Msg.Result := $00000001 or $00000008 or $00000100 or $00000200 or $00010000
  else
    inherited;
end;

procedure TPcdButton.WMTouch(var Msg: TMessage);
var
  Inputs: TArray<TTouchInput>;
  T: TTouchInput;
begin
  SetLength(Inputs, LoWord(Msg.WParam));
  if (Inputs <> nil) and GetTouchInputInfo(Msg.LParam, Length(Inputs), @Inputs[0], SizeOf(TTouchInput)) then
  begin
    CloseTouchInputHandle(Msg.LParam);
    for T in Inputs do
      if (T.dwFlags and TOUCHEVENTF_DOWN <> 0) and Enabled and Assigned(FOnPress) then
        FOnPress(Self);
  end;
  Msg.Result := 0;
end;

procedure TPcdButton.SetDown(Value: Boolean);
begin
  if FDown <> Value then
  begin
    FDown := Value;
    Invalidate;
  end;
end;

procedure TPcdButton.SetStyle(Value: TPcdButtonStyle);
begin
  FStyle := Value;
  Invalidate;
end;

function TPcdButton.IdealWidth: Integer;
var
  B: TBitmap;
begin
  B := TBitmap.Create;
  try
    B.Canvas.Font.Name := TextFont;
    B.Canvas.Font.Height := -14;
    Result := B.Canvas.TextWidth(Caption) + 28;
  finally
    B.Free;
  end;
  if FIcon <> '' then
    Result := IfThen(Caption = '', 40, Result + 22);
end;

procedure TPcdButton.Paint;
var
  Fill, Ink, Border: TColor;
  R, IconR: TRect;
  W: Integer;
begin
  R := ClientRect;
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(R);
  Ink := ColText;
  Border := clNone;
  case FStyle of
    bsPrimary:
      begin
        Fill := ColAccent;
        Ink := ColOnAccent;
        if Hover then
          Fill := Blend(Fill, clWhite, 0.18);
      end;
    bsFlat, bsTab:
      begin
        Fill := FBackColor;
        if Hover then
          Fill := ColRaised;
      end;
  else
    Fill := ColRaised;
    if Hover then
      Fill := ColHover;
  end;
  if FDown then
    case FStyle of
      bsDanger:
        begin
          Fill := ColDanger;
          Ink := clWhite;
        end;
      bsTab: Ink := ColAccent;
    else
      Fill := ColAccent;
      Ink := ColOnAccent;
    end;
  if FPressed then
    Fill := Blend(Fill, clBlack, 0.2);
  if not Enabled then
  begin
    Fill := IfThen(FStyle in [bsFlat, bsTab], FBackColor, Blend(ColPanel, ColRaised, 0.5));
    Ink := Blend(ColPanel, ColDim, 0.5);
  end
  else if Focused then
    Border := ColDim;
  FillRound(Canvas, R, S(6), Fill, Border);
  if FDown and (FStyle = bsTab) then
    FillRound(Canvas, Rect(S(10), Height - S(3), Width - S(10), Height), S(1), ColAccent);
  if FIcon <> '' then
  begin
    IconR := R;
    if Caption <> '' then
    begin
      Canvas.Font.Name := TextFont;
      Canvas.Font.Height := -S(14);
      Canvas.Font.Style := [];
      W := Canvas.TextWidth(Caption) + S(24);
      IconR.Left := Max(S(8), (Width - W) div 2);
      IconR.Right := IconR.Left + S(18);
      R.Left := IconR.Right + S(6);
      Text(R, Caption, 14, Ink, DT_LEFT);
    end;
    Text(IconR, FIcon, 16, Ink, DT_CENTER, False, IconFont);
  end
  else
    Text(R, Caption, 14, Ink, DT_CENTER);
end;

procedure TPcdButton.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FPressed := Button = mbLeft;
  Invalidate;
  inherited;
  if FPressed and Assigned(FOnPress) and not IsTouchMouse then
    FOnPress(Self);
end;

procedure TPcdButton.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FPressed := False;
  Invalidate;
  inherited;
end;

procedure TPcdButton.KeyDown(var Key: Word; Shift: TShiftState);
begin
  if Key in [VK_SPACE, VK_RETURN] then
  begin
    Key := 0;
    if Assigned(FOnPress) then
      FOnPress(Self)
    else
      Click;
  end
  else
    inherited;
end;

{ TPcdSlider }

constructor TPcdSlider.Create(AOwner: TComponent);
begin
  inherited;
  TabStop := True;
  FWantsArrows := True;
  Height := 48;
end;

procedure TPcdSlider.SetValue(Value: Double);
begin
  Value := EnsureRange(Value, 0, 1);
  if not FDragging and (Abs(FValue - Value) > 1E-6) then
  begin
    FValue := Value;
    Invalidate;
  end;
end;

procedure TPcdSlider.SetActive(Value: Boolean);
begin
  if FActive <> Value then
  begin
    FActive := Value;
    Invalidate;
  end;
end;

function TPcdSlider.BarRect: TRect;
begin
  if FCompact then
    Result := Rect(S(9), Height div 2 - S(4), Width - S(52), Height div 2 + S(4))
  else
    Result := Rect(S(9), Height - S(20), Width - S(9), Height - S(12));
end;

function TPcdSlider.ReleaseRect: TRect;
begin
  Result := Rect(Width - S(28), 0, Width, S(24));
end;

procedure TPcdSlider.Paint;
var
  B, F: TRect;
  X: Integer;
  C: TColor;
  T: string;
begin
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(ClientRect);
  B := BarRect;
  if FActive or FCompact then
    C := ColAccent
  else
    C := ColDim;
  if Assigned(FOnFormat) then
    T := FOnFormat(FValue)
  else
    T := Round(FValue * 100).ToString + ' %';
  if FCompact then
    Text(Rect(Width - S(44), 0, Width, Height), T, 13, ColText, DT_LEFT)
  else
  begin
    Text(Rect(S(2), 0, Width - S(IfThen(Assigned(FOnFormat), 112, 80)), S(24)), Caption, 13, IfThen(FActive, ColText, ColDim));
    X := Width - S(4);
    if FActive and Assigned(FOnRelease) then
    begin
      Text(ReleaseRect, IcCancel, 10, ColDim, DT_CENTER, False, IconFont);
      X := Width - S(28);
    end;
    Text(Rect(X - S(IfThen(Assigned(FOnFormat), 92, 60)), 0, X, S(24)), T, 13, ColText, DT_RIGHT);
  end;
  FillRound(Canvas, B, S(4), ColRaised);
  X := B.Left + Round(B.Width * FValue);
  F := B;
  F.Right := X;
  if FCentered then
    F := Rect(Min(X, B.CenterPoint.X), B.Top, Max(X, B.CenterPoint.X), B.Bottom);
  if F.Width > S(3) then
    FillRound(Canvas, F, S(4), C);
  FillCircle(Canvas, Rect(X - S(8), B.CenterPoint.Y - S(8), X + S(8), B.CenterPoint.Y + S(8)),
    IfThen(Hover or FDragging, clWhite, ColText), IfThen(Focused, ColAccent, FBackColor), S(2));
end;

procedure TPcdSlider.Change(NewValue: Double);
begin
  NewValue := EnsureRange(NewValue, 0, 1);
  if NewValue = FValue then
    Exit;
  FValue := NewValue;
  Invalidate;
  if Assigned(FOnChange) then
    FOnChange(Self, FValue);
end;

procedure TPcdSlider.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button <> mbLeft then
    Exit;
  if CanFocus then
    SetFocus;
  if FActive and not FCompact and Assigned(FOnRelease) and ReleaseRect.Contains(Point(X, Y)) then
  begin
    FOnRelease(Self);
    Exit;
  end;
  FDragging := True;
  Change((X - BarRect.Left) / Max(1, BarRect.Width));
end;

procedure TPcdSlider.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if FDragging then
    Change((X - BarRect.Left) / Max(1, BarRect.Width));
end;

procedure TPcdSlider.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FDragging := False;
  Invalidate;
  inherited;
end;

procedure TPcdSlider.KeyDown(var Key: Word; Shift: TShiftState);
begin
  case Key of
    VK_RIGHT, VK_UP: Change(FValue + 0.01);
    VK_LEFT, VK_DOWN: Change(FValue - 0.01);
    VK_PRIOR: Change(FValue + 0.1);
    VK_NEXT: Change(FValue - 0.1);
    VK_HOME: Change(0);
    VK_END: Change(1);
  else
    inherited;
    Exit;
  end;
  Key := 0;
end;

{ TPcdLogo }

procedure TPcdLogo.Paint;
begin
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(ClientRect);
  if Assigned(OnClick) and Hover then
    FillRound(Canvas, ClientRect, S(6), ColRaised);
  DrawLogo(Canvas, Rect(S(3), S(3), Width - S(3), Height - S(3)), IconOnly);
end;

{ TPcdColorPicker }

destructor TPcdColorPicker.Destroy;
begin
  FField.Free;
  inherited;
end;

function TPcdColorPicker.FieldRect: TRect;
begin
  Result := Rect(S(2), S(2), Width - S(2), Height - S(94));
end;

function TPcdColorPicker.BrightRect: TRect;
begin
  Result := Rect(S(2), Height - S(84), Width - S(2), Height - S(66));
end;

function TPcdColorPicker.SwatchRect(Index: Integer): TRect;
var
  W: Double;
  Row: Integer;
begin
  Row := Index div 6;
  W := (Width - S(4)) / 6;
  Result.Left := S(2) + Round((Index mod 6) * W);
  Result.Right := S(2) + Round((Index mod 6 + 1) * W) - S(4);
  Result.Top := Height - S(56) + Row * S(28);
  Result.Bottom := Result.Top + S(24);
end;

procedure TPcdColorPicker.BuildField(W, H: Integer);
var
  X, Y: Integer;
  P: PRGBTriple;
  Base: TArray<TRGB>;
  C: TRGB;
  Sat: Single;
begin
  FreeAndNil(FField);
  FField := TBitmap.Create;
  FField.PixelFormat := pf24bit;
  FField.SetSize(W, H);
  SetLength(Base, W);
  for X := 0 to W - 1 do
    Base[X] := HsvToRgb(X / W, 1, 1);
  for Y := 0 to H - 1 do
  begin
    P := FField.ScanLine[Y];
    Sat := 1 - Y / Max(1, H - 1);
    for X := 0 to W - 1 do
    begin
      C := Base[X];
      P.rgbtRed := Round(255 * (1 - Sat * (1 - C.R)));
      P.rgbtGreen := Round(255 * (1 - Sat * (1 - C.G)));
      P.rgbtBlue := Round(255 * (1 - Sat * (1 - C.B)));
      Inc(P);
    end;
  end;
end;

procedure TPcdColorPicker.Paint;
var
  F, B, R: TRect;
  I, X, Y: Integer;
  Full: TColor;
begin
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(ClientRect);
  F := FieldRect;
  if (F.Width < 8) or (F.Height < 8) then
    Exit;
  if (FField = nil) or (FField.Width <> F.Width) or (FField.Height <> F.Height) then
    BuildField(F.Width, F.Height);
  Canvas.Draw(F.Left, F.Top, FField);
  X := F.Left + Round(FHue * (F.Width - 1));
  Y := F.Top + Round((1 - FSat) * (F.Height - 1));
  R := Rect(X - S(8), Y - S(8), X + S(8), Y + S(8));
  FillCircle(Canvas, R, ToColor(HsvToRgb(FHue, FSat, 1)), clBlack, S(4));
  FillCircle(Canvas, R, clNone, clWhite, S(2));

  B := BrightRect;
  Full := ToColor(HsvToRgb(FHue, FSat, 1));
  for I := 0 to B.Width - 1 do
  begin
    Canvas.Pen.Color := Blend(clBlack, Full, I / Max(1, B.Width - 1));
    Canvas.MoveTo(B.Left + I, B.Top);
    Canvas.LineTo(B.Left + I, B.Bottom);
  end;
  X := B.Left + Round(FBright * (B.Width - 1));
  FillRound(Canvas, Rect(X - S(4), B.Top - S(3), X + S(4), B.Bottom + S(3)), S(3), clNone, clWhite, S(2));

  for I := 0 to SwatchCount - 1 do
    FillRound(Canvas, SwatchRect(I), S(5), ToColor(TRGB.FromInt(Swatches[I])));
end;

procedure TPcdColorPicker.Track(X, Y: Integer);
var
  F: TRect;
begin
  if FDrag = 1 then
  begin
    F := FieldRect;
    FHue := EnsureRange((X - F.Left) / Max(1, F.Width - 1), 0, 0.9999);
    FSat := 1 - EnsureRange((Y - F.Top) / Max(1, F.Height - 1), 0, 1);
    if FBright = 0 then
      FBright := 1;
  end
  else
  begin
    F := BrightRect;
    FBright := EnsureRange((X - F.Left) / Max(1, F.Width - 1), 0, 1);
  end;
  Invalidate;
  if Assigned(FOnColor) then
    FOnColor(Self, HsvToRgb(FHue, FSat, FBright));
end;

procedure TPcdColorPicker.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
  R: TRect;
  C: TRGB;
begin
  inherited;
  if Button <> mbLeft then
    Exit;
  for I := 0 to SwatchCount - 1 do
    if SwatchRect(I).Contains(Point(X, Y)) then
    begin
      C := TRGB.FromInt(Swatches[I]);
      RgbToHsv(C, FHue, FSat, FBright);
      Invalidate;
      if Assigned(FOnColor) then
        FOnColor(Self, C);
      Exit;
    end;
  R := BrightRect;
  R.Inflate(0, S(4));
  if R.Contains(Point(X, Y)) then
    FDrag := 2
  else if FieldRect.Contains(Point(X, Y)) then
    FDrag := 1
  else
    Exit;
  Track(X, Y);
end;

procedure TPcdColorPicker.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if FDrag <> 0 then
    Track(X, Y);
end;

procedure TPcdColorPicker.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FDrag := 0;
  inherited;
end;

procedure TPcdColorPicker.ShowColor(const C: TRGB);
var
  H, St, V: Single;
begin
  if FDrag <> 0 then
    Exit;
  RgbToHsv(C, H, St, V);
  // Bei Schwarz und Weiß ist der Farbton unbestimmt, dann bleibt der bisherige
  if V <= 0.002 then
  begin
    H := FHue;
    St := FSat;
  end
  else if St <= 0.002 then
    H := FHue;
  if (Abs(H - FHue) < 0.002) and (Abs(St - FSat) < 0.002) and (Abs(V - FBright) < 0.002) then
    Exit;
  FHue := H;
  FSat := St;
  FBright := V;
  Invalidate;
end;

{ TPcdXYPad }

function SameArea(const A, B: TCalibration): Boolean; forward;

constructor TPcdXYPad.Create(AOwner: TComponent);
begin
  inherited;
  TabStop := True;
  FWantsArrows := True;
  FX := 0.5;
  FY := 0.5;
end;

procedure TPcdXYPad.ShowPosition(X, Y: Double);
begin
  if FDragging or ((Abs(X - FX) < 1E-5) and (Abs(Y - FY) < 1E-5)) then
    Exit;
  FX := X;
  FY := Y;
  Invalidate;
end;

procedure TPcdXYPad.ShowArea(Has: Boolean; const Area: TCalibration; const Note: string);
begin
  if (Has = FHasArea) and (Note = FNote) and (not Has or SameArea(Area, FArea)) then
    Exit;
  FHasArea := Has;
  FArea := Area;
  FNote := Note;
  Invalidate;
end;

function SameArea(const A, B: TCalibration): Boolean;
begin
  Result := CompareMem(@A.Pan, @B.Pan, SizeOf(A.Pan)) and CompareMem(@A.Tilt, @B.Tilt, SizeOf(A.Tilt)) and
    (A.PanCenter = B.PanCenter) and (A.TiltCenter = B.TiltCenter) and (A.Extra = B.Extra) and
    (Pointer(A.Beyond) = Pointer(B.Beyond)); // dasselbe Gitter, solange sich nichts geändert hat
end;

procedure TPcdXYPad.ShowReach(const Heads: TArray<TCalibration>);
var
  I: Integer;
  Same: Boolean;
begin
  Same := Length(Heads) = Length(FHeads);
  for I := 0 to High(Heads) do
    Same := Same and SameArea(Heads[I], FHeads[I]);
  if Same or FDragging then
    Exit;
  FHeads := Copy(Heads);
  FExtra := 0;
  for I := 0 to High(Heads) do
    FExtra := Max(FExtra, Heads[I].Extra);
  Invalidate;
end;

function TPcdXYPad.ToView(X, Y: Double): TPoint;
begin
  Result := Point(Round((X + FExtra) / (1 + 2 * FExtra) * (Width - 1)), Round((Y + FExtra) / (1 + 2 * FExtra) * (Height - 1)));
end;

function TPcdXYPad.PointOf(X, Y: Double): TPoint;
begin
  Result := ToView(X, Y);
end;

/// Anzahl der Geräte, die diese Stelle erreichen
function TPcdXYPad.Reach(X, Y: Double): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(FHeads) do
    Inc(Result, Ord(FHeads[I].Reaches(X, Y)));
end;

function TPcdXYPad.ReachColor(Count: Integer): TColor;
begin
  if Count = Length(FHeads) then
    Result := ColOk
  else if Count > 1 then
    Result := ColAccent
  else if Count = 1 then
    Result := ColDanger
  else
    Result := ColDim;
end;

procedure TPcdXYPad.Paint;
var
  X, Y, I, Count: Integer;
  Pan, Tilt: Double;
  Dot: TColor;
  A, B: TPoint;

  procedure PaintReach;
  const
    Cells = 24;
  var
    CX, CY: Integer;
    N: Integer;
  begin
    for CY := 0 to Cells - 1 do
      for CX := 0 to Cells - 1 do
      begin
        N := Reach((CX + 0.5) / Cells * (1 + 2 * FExtra) - FExtra, (CY + 0.5) / Cells * (1 + 2 * FExtra) - FExtra);
        if N = 0 then
          Continue;
        Canvas.Brush.Color := Blend(ColBack, ReachColor(N), 0.22);
        Canvas.FillRect(Rect(S(2) + CX * (Width - S(4)) div Cells, S(2) + CY * (Height - S(4)) div Cells,
          S(2) + (CX + 1) * (Width - S(4)) div Cells, S(2) + (CY + 1) * (Height - S(4)) div Cells));
      end;
  end;

  procedure PaintArea;
  var
    R: TRect;
    P: array [0 .. 3] of TPoint;
    K: Integer;
  begin
    R := Rect(Width - S(78), Height - S(78), Width - S(8), Height - S(8));
    FillRound(Canvas, R, S(4), ColPanel, ColBorder);
    for K := 0 to 3 do
      P[K] := Point(R.Left + Round(FArea.Pan[K] * (R.Width - 1)), R.Top + Round(FArea.Tilt[K] * (R.Height - 1)));
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := Blend(ColPanel, ColAccent, 0.35);
    Canvas.Pen.Color := ColAccent;
    Canvas.Polygon(P);
    FArea.Map(FX, FY, Pan, Tilt);
    K := S(3);
    with Point(R.Left + Round(Pan * (R.Width - 1)), R.Top + Round(Tilt * (R.Height - 1))) do
      FillCircle(Canvas, Rect(X - K, Y - K, X + K, Y + K), ColText);
  end;

begin
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(ClientRect);
  FillRound(Canvas, ClientRect, S(6), ColBack, IfThen(Focused, ColDim, ColBorder));
  Canvas.Pen.Color := ColRaised;
  if FExtra > 0 then
    PaintReach;
  A := ToView(0, 0);
  B := ToView(1, 1);
  Canvas.Pen.Width := 1;
  for I := 1 to 3 do
  begin
    Canvas.MoveTo(A.X + (B.X - A.X) * I div 4, Max(S(2), A.Y));
    Canvas.LineTo(A.X + (B.X - A.X) * I div 4, Min(Height - S(2), B.Y));
    Canvas.MoveTo(Max(S(2), A.X), A.Y + (B.Y - A.Y) * I div 4);
    Canvas.LineTo(Min(Width - S(2), B.X), A.Y + (B.Y - A.Y) * I div 4);
  end;
  if FExtra > 0 then
  begin
    // Bis hierhin reichen die Ecken der Kalibrierung
    Canvas.Brush.Style := bsClear;
    Canvas.Pen.Color := ColDim;
    Canvas.Rectangle(A.X, A.Y, B.X + 1, B.Y + 1);
    Canvas.Brush.Style := bsSolid;
  end;
  Count := Reach(FX, FY);
  Dot := ColAccent;
  if FExtra > 0 then
    Dot := ReachColor(Count);
  if FHasArea then
  begin
    PaintArea;
    Text(Rect(S(8), Height - S(22), Width - S(84), Height - S(4)),
      Format(Tr('am Gerät: Pan %.1f %%   Tilt %.1f %%'), [Pan * 100, Tilt * 100]), 12, ColDim);
  end;
  if FNote <> '' then
    Text(Rect(S(8), Height - S(IfThen(FHasArea, 40, 22)), Width - S(IfThen(FHasArea, 84, 8)),
      Height - S(IfThen(FHasArea, 22, 4))), FNote, 12, ColAccent);
  A := ToView(EnsureRange(FX, -FExtra, 1 + FExtra), EnsureRange(FY, -FExtra, 1 + FExtra));
  X := A.X;
  Y := A.Y;
  Canvas.Pen.Width := 1;
  Canvas.Pen.Color := Blend(ColBack, Dot, 0.5);
  Canvas.MoveTo(X, S(2));
  Canvas.LineTo(X, Height - S(2));
  Canvas.MoveTo(S(2), Y);
  Canvas.LineTo(Width - S(2), Y);
  FillCircle(Canvas, Rect(X - S(9), Y - S(9), X + S(9), Y + S(9)), Dot, ColText, S(2));
  Text(Rect(S(8), S(4), Width, S(22)), Format(Tr('Pan %.1f %%   Tilt %.1f %%'), [FX * 100, FY * 100]), 12,
    IfThen(FExtra > 0, ColText, ColDim));
  if (FExtra > 0) and (Count < Length(FHeads)) then
    Text(Rect(S(8), S(22), Width, S(40)), Format(Tr('%d von %d erreichen diese Stelle'), [Count, Length(FHeads)]), 12, ColText);
end;

procedure TPcdXYPad.MoveTo_(X, Y: Double);
begin
  FX := EnsureRange(X, -FExtra, 1 + FExtra);
  FY := EnsureRange(Y, -FExtra, 1 + FExtra);
  Invalidate;
  if Assigned(FOnMoveXY) then
    FOnMoveXY(Self, FX, FY);
end;

procedure TPcdXYPad.Track(X, Y: Integer; Fine: Boolean);
begin
  MoveTo_(X / Max(1, Width - 1) * (1 + 2 * FExtra) - FExtra, Y / Max(1, Height - 1) * (1 + 2 * FExtra) - FExtra);
end;

procedure TPcdXYPad.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button = mbLeft then
  begin
    if CanFocus then
      SetFocus;
    if ssDouble in Shift then
      Exit;
    FDragging := True;
    Track(X, Y, False);
  end;
end;

procedure TPcdXYPad.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if FDragging then
    Track(X, Y, False);
end;

procedure TPcdXYPad.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FDragging := False;
  inherited;
end;

procedure TPcdXYPad.DblClick;
begin
  inherited;
  MoveTo_(0.5, 0.5);
end;

procedure TPcdXYPad.KeyDown(var Key: Word; Shift: TShiftState);
var
  Step: Double;
begin
  // Pfeiltasten für die Feinjustage, mit Umschalt noch zehnmal feiner
  Step := 0.005;
  if ssShift in Shift then
    Step := 0.0005;
  case Key of
    VK_LEFT: MoveTo_(FX - Step, FY);
    VK_RIGHT: MoveTo_(FX + Step, FY);
    VK_UP: MoveTo_(FX, FY - Step);
    VK_DOWN: MoveTo_(FX, FY + Step);
  else
    inherited;
    Exit;
  end;
  Key := 0;
end;

{ TPcdSlotGrid }

function FunctionIcon(Func: TRangeFunction): string;
begin
  case Func of
    rfNone: Result := IcLight;
    rfStrobe, rfRandomStrobe, rfPulse: Result := #$E945;
    rfShake: Result := IcMove;
    rfSound: Result := #$E8D6;
    rfReset: Result := IcUndo;
  else
    Result := IcPlay;
  end;
end;

constructor TPcdSlotGrid.Create(AOwner: TComponent);
begin
  inherited;
  FHot := -1;
  FValue := -1;
end;

procedure TPcdSlotGrid.SetSlots(const ASlots: TArray<TFixtureRange>);
begin
  FSlots := ASlots;
  Invalidate;
end;

function TPcdSlotGrid.Columns: Integer;
begin
  Result := Max(1, Width div S(74));
end;

function TPcdSlotGrid.NeededHeight: Integer;
begin
  Result := S(26) + ((Length(FSlots) + Columns - 1) div Columns) * S(60);
end;

function TPcdSlotGrid.SlotRect(Index: Integer): TRect;
var
  W: Double;
begin
  W := Width / Columns;
  Result.Left := Round((Index mod Columns) * W);
  Result.Right := Round((Index mod Columns + 1) * W) - S(4);
  Result.Top := S(24) + (Index div Columns) * S(60);
  Result.Bottom := Result.Top + S(56);
end;

function TPcdSlotGrid.SlotAt(X, Y: Integer): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FSlots) do
    if SlotRect(I).Contains(Point(X, Y)) then
      Exit(I);
  Result := -1;
end;

procedure TPcdSlotGrid.SetValue(V: Double);
begin
  if Abs(V - FValue) > 1E-6 then
  begin
    FValue := V;
    Invalidate;
  end;
end;

procedure TPcdSlotGrid.Paint;
var
  I: Integer;
  R, C: TRect;
  Selected: Boolean;
  Raw: Double;
begin
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(ClientRect);
  Text(Rect(S(2), 0, Width, S(22)), Caption, 13, ColDim);
  Raw := FValue * 255;
  for I := 0 to High(FSlots) do
  begin
    R := SlotRect(I);
    Selected := (Raw >= FSlots[I].ValueFrom - 0.5) and (Raw < FSlots[I].ValueTo + 0.5);
    FillRound(Canvas, R, S(6), IfThen(I = FHot, ColHover, ColRaised),
      IfThen(Selected, ColAccent, clNone), S(2));
    C := Rect(R.CenterPoint.X - S(13), R.Top + S(5), R.CenterPoint.X + S(13), R.Top + S(31));
    if FSlots[I].Color >= 0 then
      FillCircle(Canvas, C, ToColor(TRGB.FromInt(FSlots[I].Color)))
    else if not DrawImage(Canvas, C, GoboImageFile(FSlots[I].Image)) then
      case FSlots[I].Func of
        rfOpen: FillCircle(Canvas, C, clWhite);
        rfClosed: FillCircle(Canvas, C, ColBack, ColDim, S(2));
        rfSlot: Text(C, FSlots[I].ValueFrom.ToString, 13, ColDim, DT_CENTER);
      else
        Text(C, FunctionIcon(FSlots[I].Func), 16, ColDim, DT_CENTER, False, IconFont);
      end;
    Text(Rect(R.Left + S(3), R.Bottom - S(22), R.Right - S(3), R.Bottom - S(3)), FSlots[I].Title, 11,
      IfThen(Selected, ColAccent, ColText), DT_CENTER);
  end;
end;

procedure TPcdSlotGrid.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
begin
  inherited;
  I := SlotAt(X, Y);
  if (Button <> mbLeft) or (I < 0) then
    Exit;
  Value := ByteToValue((FSlots[I].ValueFrom + FSlots[I].ValueTo) div 2);
  if Assigned(FOnChange) then
    FOnChange(Self, FValue);
end;

procedure TPcdSlotGrid.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
begin
  inherited;
  I := SlotAt(X, Y);
  if I <> FHot then
  begin
    FHot := I;
    if I >= 0 then
      Hint := FSlots[I].Title;
    ShowHint := I >= 0;
    Application.CancelHint;
    Invalidate;
  end;
end;

{ TPcdPixelMap }

const
  PixelTop = 26;

procedure TPcdPixelMap.SetLayout(Columns: Integer; const Cells: TArray<Integer>);
begin
  FColumns := Columns;
  FCells := Cells;
  FColors := nil;
  FChosen := nil;
  SetLength(FColors, Length(Cells));
  SetLength(FChosen, Length(Cells));
  Invalidate;
end;

procedure TPcdPixelMap.ShowCells(const Colors: TArray<TRGB>; const Chosen: TArray<Integer>);
var
  New: TArray<Boolean>;
  I: Integer;
  Same: Boolean;
begin
  SetLength(New, Length(FCells));
  for I in Chosen do
    if I < Length(New) then
      New[I] := True;
  Same := Length(Colors) = Length(FColors);
  for I := 0 to High(New) do
    Same := Same and (New[I] = FChosen[I]) and (Colors[I].ToInt = FColors[I].ToInt);
  if Same then
    Exit;
  FColors := Copy(Colors);
  SetLength(FColors, Length(FCells));
  FChosen := New;
  Invalidate;
end;

function TPcdPixelMap.PerRow: Integer;
begin
  Result := FColumns;
  if Result = 0 then
    Result := EnsureRange(Width div S(22), 1, Max(1, Length(FCells)));
end;

function TPcdPixelMap.Rows: Integer;
begin
  Result := Max(1, (Length(FCells) + PerRow - 1) div PerRow);
end;

function TPcdPixelMap.CellSize: Integer;
begin
  Result := Max(3, Min(S(34), Width div PerRow));
  if FColumns > 0 then
    Result := Max(3, Min(Result, S(260) div Rows));
end;

function TPcdPixelMap.NeededHeight: Integer;
begin
  Result := S(PixelTop) + Rows * CellSize + S(2);
end;

function TPcdPixelMap.PlaceRect(Place: Integer): TRect;
begin
  Result := Bounds(Place mod PerRow * CellSize, S(PixelTop) + Place div PerRow * CellSize, CellSize, CellSize);
end;

function TPcdPixelMap.PlaceAt(X, Y: Integer): Integer;
begin
  X := EnsureRange(X div CellSize, 0, PerRow - 1);
  Y := EnsureRange((Y - S(PixelTop)) div CellSize, 0, Rows - 1);
  Result := Min(Y * PerRow + X, High(FCells));
end;

function TPcdPixelMap.AllRect: TRect;
begin
  Result := Rect(Width - S(110), 0, Width, S(PixelTop) - S(2));
end;

function TPcdPixelMap.AnyChosen: Boolean;
begin
  Result := GetSelection <> nil;
end;

function TPcdPixelMap.GetSelection: TArray<Integer>;
var
  I: Integer;
begin
  Result := nil;
  for I := 0 to High(FChosen) do
    if FChosen[I] then
      Result := Result + [I];
end;

procedure TPcdPixelMap.Paint;
var
  I, Gap: Integer;
  R: TRect;
  C: TColor;
  Light: TRGB;
  T: string;
begin
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(ClientRect);
  if FCells = nil then
    Exit;
  T := Tr('Pixel anklicken, um sie einzeln zu setzen');
  if AnyChosen then
  begin
    T := Format(Tr('%d von %d Pixeln gewählt'), [Length(Selection), Length(FCells)]);
    Text(AllRect, Tr('ganzes Gerät'), 13, ColAccent, DT_RIGHT);
  end;
  Text(Rect(S(2), 0, IfThen(AnyChosen, AllRect.Left, Width), S(PixelTop) - S(2)), T, 13,
    IfThen(AnyChosen, ColText, ColDim));
  Gap := IfThen(CellSize >= S(12), S(2), 1);
  for I := 0 to High(FCells) do
  begin
    R := PlaceRect(I);
    R.Right := R.Right - Gap;
    R.Bottom := R.Bottom - Gap;
    Light := FColors[FCells[I]];
    C := ToColor(Light);
    if Light.ToInt = 0 then
      C := ColRaised;
    if FChosen[FCells[I]] then
    begin
      // Der dunkle Zwischenring hält die Markierung auch auf oranger Farbe sichtbar
      FillRound(Canvas, R, S(3), ColAccent);
      if CellSize >= S(12) then
      begin
        R.Inflate(-S(2), -S(2));
        FillRound(Canvas, R, S(2), ColBack);
      end;
      R.Inflate(-S(1), -S(1));
      Canvas.Brush.Style := bsSolid;
      Canvas.Brush.Color := C;
      Canvas.FillRect(R);
    end
    else
      FillRound(Canvas, R, S(3), C, ColBorder);
    if CellSize >= S(20) then
      Text(R, (FCells[I] + 1).ToString, 11, IfThen(Light.R * 0.3 + Light.G * 0.6 + Light.B * 0.1 > 0.5, clBlack, ColText),
        DT_CENTER);
  end;
end;

procedure TPcdPixelMap.Choose(const NewChosen: TArray<Boolean>);
var
  I: Integer;
  Same: Boolean;
begin
  Same := True;
  for I := 0 to High(NewChosen) do
    Same := Same and (NewChosen[I] = FChosen[I]);
  if Same then
    Exit;
  FChosen := NewChosen;
  Invalidate;
  if Assigned(FOnChoose) then
    FOnChoose(Self);
end;

procedure TPcdPixelMap.Apply;
var
  I: Integer;
  New: TArray<Boolean>;
  Hit: Boolean;
begin
  New := Copy(FBase);
  for I := 0 to High(FCells) do
  begin
    if FColumns = 0 then
      Hit := InRange(I, Min(FFrom, FTo), Max(FFrom, FTo)) // Leiste: von … bis
    else
      Hit := InRange(I mod FColumns, Min(FFrom mod FColumns, FTo mod FColumns), Max(FFrom mod FColumns, FTo mod FColumns)) and
        InRange(I div FColumns, Min(FFrom div FColumns, FTo div FColumns), Max(FFrom div FColumns, FTo div FColumns));
    if Hit then
      New[FCells[I]] := not FToggleOff;
  end;
  Choose(New);
end;

procedure TPcdPixelMap.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Add: Boolean;
begin
  inherited;
  if (Button <> mbLeft) or (FCells = nil) then
    Exit;
  if Y < S(PixelTop) then
  begin
    if AnyChosen and AllRect.Contains(Point(X, Y)) then
    begin
      FBase := nil;
      SetLength(FBase, Length(FCells));
      Choose(FBase);
    end;
    Exit;
  end;
  if (X >= PerRow * CellSize) or (Y >= S(PixelTop) + Rows * CellSize) then
    Exit;
  Add := (ssCtrl in Shift) or (ssShift in Shift);
  FBase := nil;
  if Add then
    FBase := Copy(FChosen)
  else
    SetLength(FBase, Length(FCells));
  FFrom := PlaceAt(X, Y);
  FTo := FFrom;
  FToggleOff := Add and FChosen[FCells[FFrom]];
  FDragging := True;
  Apply;
end;

procedure TPcdPixelMap.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if not FDragging or (PlaceAt(X, Y) = FTo) then
    Exit;
  FTo := PlaceAt(X, Y);
  Apply;
end;

procedure TPcdPixelMap.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FDragging := False;
  inherited;
end;

{ TPcdItems }

constructor TPcdItems.Create(AOwner: TComponent);
begin
  inherited;
  FSelected := TStringList.Create;
  FHot := -1;
  FAnchor := -1;
  FScrollDrag := -1;
  TabStop := True;
  FWantsArrows := True;
end;

destructor TPcdItems.Destroy;
begin
  FSelected.Free;
  inherited;
end;

procedure TPcdItems.SetItems(const Items: TArray<TPcdItem>);
var
  I, K: Integer;
  Found: Boolean;
begin
  FItems := Items;
  FHot := -1;
  FAnchor := -1;
  for I := FSelected.Count - 1 downto 0 do
  begin
    Found := False;
    for K := 0 to High(FItems) do
      Found := Found or (FItems[K].Id = FSelected[I]);
    if not Found then
      FSelected.Delete(I);
  end;
  SetScroll(FScroll);
  Invalidate;
end;

procedure TPcdItems.SetSelection(const Ids: TArray<string>; ScrollTo: Boolean);
var
  Id: string;
  I: Integer;
  R: TRect;
begin
  FSelected.Clear;
  for Id in Ids do
    FSelected.Add(Id);
  if ScrollTo and (FSelected.Count > 0) then
    for I := 0 to High(FItems) do
      if FItems[I].Id = FSelected[0] then
      begin
        R := ItemRect(I);
        if R.Bottom - FScroll > Height then
          SetScroll(R.Bottom - Height)
        else if R.Top < FScroll then
          SetScroll(R.Top);
        Break;
      end;
  Invalidate;
end;

function TPcdItems.Selection: TArray<string>;
begin
  Result := FSelected.ToStringArray;
end;

function TPcdItems.Count: Integer;
begin
  Result := Length(FItems);
end;

function TPcdItems.SelectedId: string;
begin
  Result := '';
  if FSelected.Count = 1 then
    Result := FSelected[0];
end;

procedure TPcdItems.SetActive(const Id: string; Active: Boolean; Progress: Single);
var
  I: Integer;
begin
  for I := 0 to High(FItems) do
    if (FItems[I].Id = Id) and ((FItems[I].Active <> Active) or
      (Abs(FItems[I].Progress - Progress) > 0.004)) then
    begin
      FItems[I].Active := Active;
      FItems[I].Progress := Progress;
      Invalidate;
    end;
end;

function TPcdItems.ContentHeight: Integer;
begin
  Result := 0;
  if FItems <> nil then
    Result := ItemRect(High(FItems)).Bottom + S(4);
end;

function TPcdItems.MaxScroll: Integer;
begin
  Result := Max(0, ContentHeight - Height);
end;

procedure TPcdItems.SetScroll(Value: Integer);
begin
  Value := EnsureRange(Value, 0, MaxScroll);
  if Value <> FScroll then
  begin
    FScroll := Value;
    Invalidate;
  end;
end;

procedure TPcdItems.WheelScroll(Delta: Integer);
begin
  SetScroll(FScroll - MulDiv(Delta, S(60), WHEEL_DELTA));
end;

procedure TPcdItems.Resize;
begin
  inherited;
  SetScroll(FScroll);
  Invalidate;
end;

function TPcdItems.ThumbRect: TRect;
var
  H: Integer;
begin
  Result := TRect.Empty;
  if MaxScroll = 0 then
    Exit;
  H := Max(S(28), MulDiv(Height, Height, ContentHeight));
  Result.Top := MulDiv(Height - H, FScroll, MaxScroll);
  Result.Bottom := Result.Top + H;
  Result.Right := Width - S(2);
  Result.Left := Result.Right - S(6);
end;

function TPcdItems.ItemAt(X, Y: Integer): Integer;
var
  I: Integer;
begin
  for I := 0 to High(FItems) do
    if not FItems[I].Header and ItemRect(I).Contains(Point(X, Y + FScroll)) then
      Exit(I);
  Result := -1;
end;

function TPcdItems.IsIconHit(const R: TRect; X, Y: Integer): Boolean;
begin
  Result := False;
end;

procedure TPcdItems.Paint;
var
  I: Integer;
  R: TRect;
begin
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(ClientRect);
  if FItems = nil then
  begin
    R := ClientRect;
    R.Inflate(-S(14), -S(14));
    Text(R, FEmptyText, 13, ColDim, DT_WORDBREAK);
    Exit;
  end;
  for I := 0 to High(FItems) do
  begin
    R := ItemRect(I);
    R.Offset(0, -FScroll);
    if (R.Bottom >= 0) and (R.Top <= Height) then
      PaintItem(FItems[I], R, FSelected.IndexOf(FItems[I].Id) >= 0, I = FHot);
  end;
  R := ThumbRect;
  if not R.IsEmpty then
    FillRound(Canvas, R, S(3), ColHover);
end;

procedure TPcdItems.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I, K: Integer;
  Id: string;
  R: TRect;
begin
  if CanFocus then
    SetFocus;
  R := ThumbRect;
  if (Button = mbLeft) and not R.IsEmpty and (X >= R.Left - S(6)) then
  begin
    FScrollDrag := Y - R.Top;
    if not InRange(FScrollDrag, 0, R.Height) then
      FScrollDrag := R.Height div 2;
    MouseMove(Shift, X, Y);
    Exit;
  end;
  I := ItemAt(X, Y);
  if I < 0 then
  begin
    if FMultiSelect and (FSelected.Count > 0) then
    begin
      FSelected.Clear;
      Invalidate;
      if Assigned(FOnSelect) then
        FOnSelect(Self);
    end;
    inherited;
    Exit;
  end;
  Id := FItems[I].Id;
  FDragId := '';
  if Assigned(FOnDragOut) and (Button = mbLeft) and not FItems[I].Header then
    FDragId := Id;
  FDragFrom := Point(X, Y);
  R := ItemRect(I);
  R.Offset(0, -FScroll);
  if (Button = mbLeft) and Assigned(FOnIcon) and IsIconHit(R, X, Y) then
  begin
    FOnIcon(Self, Id);
    Exit;
  end;
  if FMultiSelect and (ssShift in Shift) and (FAnchor >= 0) then
  begin
    FSelected.Clear;
    for K := Min(I, FAnchor) to Max(I, FAnchor) do
      if not FItems[K].Header then
        FSelected.Add(FItems[K].Id);
  end
  else if FToggle or (FMultiSelect and (ssCtrl in Shift)) then
  begin
    FAnchor := I;
    if FSelected.IndexOf(Id) >= 0 then
      FSelected.Delete(FSelected.IndexOf(Id))
    else
      FSelected.Add(Id);
  end
  else if (Button = mbLeft) or (FSelected.IndexOf(Id) < 0) then
  begin
    FAnchor := I;
    FSelected.Clear;
    FSelected.Add(Id);
  end;
  Invalidate;
  if Assigned(FOnSelect) then
    FOnSelect(Self);
  inherited;
end;

procedure TPcdItems.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
begin
  inherited;
  if (FDragId <> '') and (FDragging or (Abs(X - FDragFrom.X) + Abs(Y - FDragFrom.Y) > S(8))) then
  begin
    FDragging := True;
    Cursor := crDrag;
    FOnDragOut(Self, FDragId, ClientToScreen(Point(X, Y)), dpMove);
    Exit;
  end;
  if FScrollDrag >= 0 then
  begin
    SetScroll(MulDiv(Y - FScrollDrag, MaxScroll, Max(1, Height - ThumbRect.Height)));
    Exit;
  end;
  I := ItemAt(X, Y);
  if I <> FHot then
  begin
    FHot := I;
    Invalidate;
  end;
end;

procedure TPcdItems.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Id: string;
begin
  FScrollDrag := -1;
  Id := FDragId;
  FDragId := '';
  if FDragging then
  begin
    FDragging := False;
    Cursor := crDefault;
    FOnDragOut(Self, Id, ClientToScreen(Point(X, Y)), dpDrop);
  end;
  inherited;
end;

procedure TPcdItems.DblClick;
var
  P: TPoint;
  I: Integer;
begin
  inherited;
  P := ScreenToClient(Mouse.CursorPos);
  I := ItemAt(P.X, P.Y);
  if (I >= 0) and Assigned(FOnActivate) then
    FOnActivate(Self, FItems[I].Id);
end;

procedure TPcdItems.KeyDown(var Key: Word; Shift: TShiftState);
var
  I, Step: Integer;
begin
  Step := 0;
  case Key of
    VK_UP, VK_LEFT: Step := -1;
    VK_DOWN, VK_RIGHT: Step := 1;
    VK_RETURN:
      if (SelectedId <> '') and Assigned(FOnActivate) then
      begin
        Key := 0;
        FOnActivate(Self, SelectedId);
        Exit;
      end;
  end;
  if Step = 0 then
  begin
    inherited;
    Exit;
  end;
  Key := 0;
  I := -1;
  if FSelected.Count > 0 then
    for I := High(FItems) downto 0 do
      if FItems[I].Id = FSelected[FSelected.Count - 1] then
        Break;
  repeat
    Inc(I, Step);
  until (I < 0) or (I > High(FItems)) or not FItems[I].Header;
  if (I < 0) or (I > High(FItems)) then
    Exit;
  FAnchor := I;
  SetSelection([FItems[I].Id], True);
  if Assigned(FOnSelect) then
    FOnSelect(Self);
end;

{ TPcdList }

function TPcdList.ItemRect(Index: Integer): TRect;
begin
  Result := Rect(S(4), S(4) + Index * S(42), Width - S(12), S(4) + Index * S(42) + S(40));
end;

function TPcdList.IsIconHit(const R: TRect; X, Y: Integer): Boolean;
begin
  Result := X < R.Left + S(38);
end;

procedure TPcdList.PaintItem(const Item: TPcdItem; R: TRect; Selected, Hot: Boolean);
var
  L, I, X: Integer;
  B: TRect;
begin
  if Item.Header then
  begin
    Text(Rect(R.Left + S(4), R.Top + S(12), R.Right, R.Bottom), Item.Title, 12, ColDim, 0, True);
    Exit;
  end;
  if Selected then
    FillRound(Canvas, R, S(6), Blend(ColRaised, ColAccent, 0.22), ColAccent)
  else if Hot then
    FillRound(Canvas, R, S(6), ColRaised);
  L := R.Left + S(10);
  if (Item.Image <> '') and DrawImage(Canvas, Rect(R.Left + S(5), R.Top + S(5), R.Left + S(35), R.Top + S(35)), Item.Image) then
    L := R.Left + S(42)
  else if Item.Icon <> '' then
  begin
    Text(Rect(R.Left, R.Top, R.Left + S(38), R.Bottom), Item.Icon, 15, IfThen(Item.Active, ColAccent, ColDim),
      DT_CENTER, False, IconFont);
    L := R.Left + S(40);
  end;
  X := R.Right - S(8);
  for I := High(Item.Colors) downto 0 do
  begin
    Dec(X, S(13));
    FillCircle(Canvas, Rect(X, R.CenterPoint.Y - S(6), X + S(12), R.CenterPoint.Y + S(6)),
      ToColor(Item.Colors[I]), ColBack);
  end;
  if Item.Sub = '' then
    Text(Rect(L, R.Top, X - S(4), R.Bottom), Item.Title, 14, IfThen(Item.Active, ColAccent, ColText))
  else
  begin
    Text(Rect(L, R.Top + S(3), X - S(4), R.Top + S(22)), Item.Title, 14, IfThen(Item.Active, ColAccent, ColText));
    Text(Rect(L, R.Top + S(20), X - S(4), R.Bottom - S(2)), Item.Sub, 11, IfThen(Item.Warning, ColWarn, ColDim));
  end;
  if Item.Active and (Item.Progress < 1) then
  begin
    B := Rect(R.Left + S(6), R.Bottom - S(3), R.Left + S(6) + Round((R.Width - S(12)) * Item.Progress), R.Bottom - S(1));
    FillRound(Canvas, B, S(1), ColAccent);
  end;
end;

{ TPcdTiles }

function TPcdTiles.ItemRect(Index: Integer): TRect;
var
  Cols, I, Col, Y: Integer;
  W: Double;
begin
  // Überschriften nehmen eine ganze Zeile ein
  Cols := Max(1, (Width - S(16)) div S(170));
  W := (Width - S(16)) / Cols;
  Col := 0;
  Y := S(4);
  for I := 0 to Index do
  begin
    if FItems[I].Header then
    begin
      if Col > 0 then
        Inc(Y, S(100));
      Col := 0;
      Result := Rect(S(6), Y, Width - S(16), Y + S(34));
      if I < Index then
        Inc(Y, S(34));
      Continue;
    end;
    if Col = Cols then
    begin
      Col := 0;
      Inc(Y, S(100));
    end;
    Result := Rect(S(4) + Round(Col * W), Y, S(4) + Round((Col + 1) * W) - S(8), Y + S(92));
    Inc(Col);
  end;
end;

function TPcdTiles.IsIconHit(const R: TRect; X, Y: Integer): Boolean;
begin
  Result := True; // die ganze Kachel ist die Taste
end;

procedure TPcdTiles.PaintItem(const Item: TPcdItem; R: TRect; Selected, Hot: Boolean);
var
  I, W, X: Integer;
  Fill: TColor;
begin
  if Item.Header then
  begin
    Text(R, Item.Title, 14, ColDim, 0, True);
    Exit;
  end;
  Fill := ColRaised;
  if Item.Active then
    Fill := Blend(ColRaised, ColAccent, 0.35);
  if Hot then
    Fill := Blend(Fill, clWhite, 0.06);
  FillRound(Canvas, R, S(8), Fill, IfThen(Item.Active, ColAccent, ColBorder), IfThen(Item.Active, S(3), 1));
  if Item.Colors <> nil then
  begin
    W := (R.Width - S(24)) div Length(Item.Colors);
    X := R.Left + S(12);
    for I := 0 to High(Item.Colors) do
    begin
      FillRound(Canvas, Rect(X, R.Top + S(12), X + W - S(3), R.Top + S(20)), S(3), ToColor(Item.Colors[I]));
      Inc(X, W);
    end;
  end;
  Text(Rect(R.Left + S(12), R.Top + S(24), R.Right - S(10), R.Bottom - S(26)), Item.Title, 17, ColText, 0, True);
  Text(Rect(R.Left + S(12), R.Bottom - S(30), R.Right - S(10), R.Bottom - S(10)), Item.Sub, 12, ColDim);
  if Item.Active and (Item.Progress < 1) then
    FillRound(Canvas, Rect(R.Left + S(10), R.Bottom - S(9), R.Left + S(10) +
      Round((R.Width - S(20)) * Item.Progress), R.Bottom - S(5)), S(2), ColAccent);
end;

end.
