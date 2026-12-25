unit App.Panel;

{ Showbereich: Kontrollpanel mit frei belegbaren Seiten und die Cue-Leiste.
  Die Tasten reagieren auf Maus und Touchscreen, auch mit mehreren Fingern. }

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Types, System.UITypes,
  System.Generics.Collections, Vcl.Controls, Vcl.Graphics, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls,
  PCD.Types, PCD.Items, PCD.Project, PCD.Kernel, PCD.Color, App.Controls, App.Controller, App.Dialogs;

type
  /// Raster einer Seite
  TPanelGrid = class(TPcdControl)
  private type
    TContact = record
      Button: TPanelButton;
      X, Y: Integer;
    end;
  private
    FController: TController;
    FPageId: string;
    FContacts: TDictionary<Integer, TContact>; // je Finger, Maus = -1
    FStates: TArray<TPanelState>;
    FEditing: Boolean;
    FDragFrom, FDragPos: TPoint; // Feld und Mausposition beim Verschieben
    FDragging: Boolean;
    procedure WMTouch(var Msg: TMessage); message WM_TOUCH;
    procedure WMGestureStatus(var Msg: TMessage); message $02CC; // WM_TABLET_QUERYSYSTEMGESTURESTATUS
    function Page: TPanelPage;
    function CellRect(Column, Row: Integer): TRect;
    function CellAt(X, Y: Integer; out Cell: TPoint): Boolean;
    function FaderValue(const B: TPanelButton; X: Integer): Double;
    procedure SetEditing(Value: Boolean);
    procedure SetPageId(const Value: string);
    procedure ReleaseAll;
  protected
    procedure CreateWnd; override;
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    { Berührungen: Id unterscheidet mehrere Finger }
    procedure Press(Id, X, Y: Integer);
    procedure Move(Id, X, Y: Integer);
    procedure Release(Id: Integer);
    procedure EditCell(Column, Row: Integer);
    procedure UpdateLive(const Playing: TArray<TPlaybackInfo>);
    function CellCenter(Column, Row: Integer): TPoint;
    property Controller: TController read FController write FController;
    property PageId: string read FPageId write SetPageId;
    property Editing: Boolean read FEditing write SetEditing;
  end;

  /// Seitenreiter
  TPageTabs = class(TPcdControl)
  private
    FNames, FIds: TArray<string>;
    FIndex: Integer;
    FOnSelect: TNotifyEvent;
    function TabRect(Index: Integer): TRect;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    procedure SetPages(const Ids, Names: TArray<string>);
    procedure SelectPage(const Id: string);
    function SelectedId: string;
    property OnSelect: TNotifyEvent read FOnSelect write FOnSelect;
  end;

  TShowPanel = class(TPanel)
  private
    FForm: TPcdForm;
    FController: TController;
    FTabs: TPageTabs;
    FGrid: TPanelGrid;
    FTiles: TPcdTiles;
    FEditBtn, FAddBtn, FPropsBtn, FDeleteBtn: TPcdButton;
    FTop: TPanel;
    { Cue-Leiste }
    FCueBar: TPanel;
    FCueList: TComboBox;
    FCueNow, FCueNext, FCueWait: TLabel;
    FCueIds: TArray<string>;
    { Takt von Hand }
    FBeatBar: TPanel;
    FBeatBtn: TPcdButton;
    FUpdating: Boolean;
    procedure BeatPress(Sender: TObject);
    procedure TabSelect(Sender: TObject);
    procedure EditClick(Sender: TObject);
    procedure AddPageClick(Sender: TObject);
    procedure PageClick(Sender: TObject);
    procedure DeletePageClick(Sender: TObject);
    procedure TileClick(Sender: TObject; const Id: string);
    procedure CueListChange(Sender: TObject);
    procedure CueGoClick(Sender: TObject);
    procedure CueBackClick(Sender: TObject);
    procedure CueStopClick(Sender: TObject);
    procedure ShowPage;
    procedure RefreshTiles;
    function CueListId: string;
  public
    constructor Create(AForm: TPcdForm; AParent: TWinControl; AController: TController); reintroduce;
    procedure Refresh;
    procedure UpdateLive(const Playing: TArray<TPlaybackInfo>);
    /// Nächster Cue der gewählten Liste; False, wenn es keine Cueliste gibt
    function Go: Boolean;
    property Grid: TPanelGrid read FGrid;
    property Tiles: TPcdTiles read FTiles;
  end;

const
  ActionNames: array [TPanelAction] of string = ('Ein- und ausschalten', 'Nur solange gedrückt',
    'Starten und alles andere beenden', 'Regler (Helligkeit bzw. Stärke)', 'Cueliste: GO', 'Cueliste: zurück',
    'Blackout', 'Alles beenden', 'Takt antippen', 'Gesamthelligkeit');

implementation

uses
  PCD.Lang, System.Math, System.StrUtils, App.Theme;

const
  CueActions = [paGo, paBack];

{ --- Tasteneigenschaften --- }

type
  TButtonForm = class(TPcdDialog)
  protected
    procedure Build; override;
    procedure Accept; override;
    procedure FunctionChange(Sender: TObject);
    procedure ChooseClick(Sender: TObject);
    procedure RemoveClick(Sender: TObject);
  public
    class var Controller: TController;
    var Action: TComboBox;
    ItemBtn, RemoveBtn: TPcdButton;
    TitleEdit: TEdit;
    ColorRow: TPcdControl;
    ItemId: string;
    ColorValue: Integer;
    procedure ShowItem;
    procedure ColorClick(Sender: TObject);
    procedure NoColorClick(Sender: TObject);
  end;

  TPageForm = class(TPcdDialog)
  protected
    procedure Build; override;
    procedure Accept; override;
  public
    NameEdit, ColumnsEdit, RowsEdit: TEdit;
  end;

  TColorField = class(TPcdControl)
  protected
    procedure Paint; override;
  public
    Value: Integer;
    property OnClick;
  end;

procedure TColorField.Paint;
begin
  Canvas.Brush.Color := BackColor;
  Canvas.FillRect(ClientRect);
  if Value >= 0 then
    FillRound(Canvas, ClientRect, S(6), ToColor(TRGB.FromInt(Value)), ColBorder)
  else
  begin
    FillRound(Canvas, ClientRect, S(6), ColRaised, ColBorder);
    Text(ClientRect, Tr('keine'), 13, ColDim, DT_CENTER);
  end;
end;

procedure TButtonForm.Build;
var
  A: TPanelAction;
begin
  Setup(Tr('Taste belegen'), 440, 320);
  AddLabel(Self, Tr('Funktion'), 20, 16, 200);
  Action := TComboBox.Create(Self);
  Action.Parent := Self;
  Action.Style := csDropDownList;
  Action.SetBounds(20, 36, 400, 27);
  Action.StyleElements := [seBorder];
  Action.Color := ColBack;
  Action.DropDownCount := 12;
  for A := Low(TPanelAction) to High(TPanelAction) do
    Action.Items.Add(Tr(ActionNames[A]));
  Action.OnChange := FunctionChange;
  AddLabel(Self, Tr('Szene oder Ablauf'), 20, 76, 300);
  ItemBtn := AddButton(Self, '', '', 20, 96, 400, ChooseClick);
  AddLabel(Self, Tr('Beschriftung (leer = Name)'), 20, 144, 300);
  TitleEdit := AddEdit(Self, 20, 164, 400);
  AddLabel(Self, Tr('Farbe'), 20, 204, 200);
  ColorRow := TColorField.Create(Self);
  ColorRow.Parent := Self;
  ColorRow.SetBounds(20, 224, 150, 34);
  TColorField(ColorRow).OnClick := ColorClick;
  AddButton(Self, Tr('keine Farbe'), '', 180, 224, 120, NoColorClick);
  AddBarButton(Tr('Übernehmen'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
  RemoveBtn := AddButton(FBar, Tr('Taste entfernen'), IcDelete, 12, 10, 0, RemoveClick);
end;

procedure TButtonForm.ShowItem;
var
  I: TShowItem;
  A: TPanelAction;
begin
  A := TPanelAction(Action.ItemIndex);
  I := Controller.Engine.Project.FindItem(ItemId);
  if (I <> nil) and (A in CueActions) and not((I is TCueList) or (I is TTimeline)) then
    I := nil;
  if I = nil then
    ItemId := '';
  ItemBtn.Enabled := A in ItemActions;
  if not ItemBtn.Enabled then
    ItemBtn.Caption := Tr('nicht nötig')
  else if I = nil then
    ItemBtn.Caption := Tr('Auswählen …')
  else
    ItemBtn.Caption := I.Name;
  TColorField(ColorRow).Value := ColorValue;
  ColorRow.Invalidate;
end;

procedure TButtonForm.FunctionChange(Sender: TObject);
begin
  ShowItem;
end;

procedure TButtonForm.ColorClick(Sender: TObject);
begin
  if PickColor(Tr('Farbe der Taste'), ColorValue) then
    ShowItem;
end;

procedure TButtonForm.NoColorClick(Sender: TObject);
begin
  ColorValue := -1;
  ShowItem;
end;

procedure TButtonForm.ChooseClick(Sender: TObject);
var
  Ids: TArray<string>;
  Kinds: TItemKinds;
begin
  Kinds := [Low(TItemKind) .. High(TItemKind)];
  if TPanelAction(Action.ItemIndex) in CueActions then
    Kinds := [ikCueList, ikTimeline];
  if ItemId <> '' then
    Ids := [ItemId];
  if ChooseItems(Controller, Tr('Szene oder Ablauf'), Kinds, False, Ids) and (Ids <> nil) then
    ItemId := Ids[0];
  ShowItem;
end;

procedure TButtonForm.RemoveClick(Sender: TObject);
begin
  ModalResult := mrNo;
end;

procedure TButtonForm.Accept;
begin
  if (TPanelAction(Action.ItemIndex) in ItemActions) and (ItemId = '') then
    ChooseClick(nil);
  if not(TPanelAction(Action.ItemIndex) in ItemActions) or (ItemId <> '') then
    inherited;
end;

procedure TPageForm.Build;
begin
  Setup(Tr('Seite des Kontrollpanels'), 440, 200);
  AddLabel(Self, Tr('Name'), 20, 16, 200);
  NameEdit := AddEdit(Self, 20, 36, 400);
  AddLabel(Self, Tr('Spalten'), 20, 74, 190);
  ColumnsEdit := AddEdit(Self, 20, 94, 194);
  AddLabel(Self, Tr('Zeilen'), 226, 74, 190);
  RowsEdit := AddEdit(Self, 226, 94, 194);
  AddBarButton(Tr('Übernehmen'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
end;

procedure TPageForm.Accept;
begin
  if Trim(NameEdit.Text) = '' then
    ShowNote(Caption, Tr('Gib der Seite einen Namen.'))
  else if not InRange(StrToIntDef(ColumnsEdit.Text, 0), 1, MaxPanelColumns) or
    not InRange(StrToIntDef(RowsEdit.Text, 0), 1, MaxPanelRows) then
    ShowNote(Caption, Format(Tr('Möglich sind 1 bis %d Spalten und 1 bis %d Zeilen.'), [MaxPanelColumns, MaxPanelRows]))
  else
    inherited;
end;

{ TPanelGrid }

constructor TPanelGrid.Create(AOwner: TComponent);
begin
  inherited;
  FContacts := TDictionary<Integer, TContact>.Create;
  BackColor := ColBack;
end;

destructor TPanelGrid.Destroy;
begin
  FContacts.Free;
  inherited;
end;

procedure TPanelGrid.CreateWnd;
begin
  inherited;
  RegisterTouchWindow(Handle, 0);
end;

procedure TPanelGrid.WMGestureStatus(var Msg: TMessage);
begin
  // Ohne das wartet Windows beim Berühren auf Gesten und die Taste käme verspätet
  Msg.Result := $00000001 or $00000008 or $00000100 or $00000200 or $00010000;
end;

procedure TPanelGrid.WMTouch(var Msg: TMessage);
var
  Inputs: TArray<TTouchInput>;
  T: TTouchInput;
  P: TPoint;
begin
  SetLength(Inputs, LoWord(Msg.WParam));
  if (Inputs <> nil) and GetTouchInputInfo(Msg.LParam, Length(Inputs), @Inputs[0], SizeOf(TTouchInput)) then
    try
      for T in Inputs do
      begin
        P := ScreenToClient(Point(T.x div 100, T.y div 100));
        if T.dwFlags and TOUCHEVENTF_DOWN <> 0 then
        begin
          if FEditing then
            Continue; // beim Einrichten genügt die Mausnachbildung
          Press(Integer(T.dwID and $7FFFFFFF), P.X, P.Y);
        end
        else if T.dwFlags and TOUCHEVENTF_UP <> 0 then
          Release(Integer(T.dwID and $7FFFFFFF))
        else if T.dwFlags and TOUCHEVENTF_MOVE <> 0 then
          Move(Integer(T.dwID and $7FFFFFFF), P.X, P.Y);
      end;
    finally
      CloseTouchInputHandle(Msg.LParam);
    end;
  Msg.Result := 0;
end;

function TPanelGrid.Page: TPanelPage;
begin
  Result := nil;
  if FController <> nil then
    Result := FController.Engine.Project.FindPanel(FPageId);
end;

procedure TPanelGrid.SetPageId(const Value: string);
begin
  if FPageId <> Value then
    ReleaseAll;
  FPageId := Value;
  FStates := nil;
  Invalidate;
end;

procedure TPanelGrid.SetEditing(Value: Boolean);
begin
  ReleaseAll;
  FEditing := Value;
  Invalidate;
end;

procedure TPanelGrid.ReleaseAll;
var
  Id: Integer;
begin
  // Keine Taste darf hängen bleiben, wenn die Seite verschwindet
  for Id in FContacts.Keys.ToArray do
    Release(Id);
end;

function TPanelGrid.CellRect(Column, Row: Integer): TRect;
var
  P: TPanelPage;
begin
  P := Page;
  Result := Rect(S(6) + MulDiv(Width - S(12), Column, P.Columns), S(4) + MulDiv(Height - S(8), Row, P.Rows),
    S(6) + MulDiv(Width - S(12), Column + 1, P.Columns), S(4) + MulDiv(Height - S(8), Row + 1, P.Rows));
  Result.Inflate(-S(3), -S(3));
end;

function TPanelGrid.CellCenter(Column, Row: Integer): TPoint;
begin
  Result := CellRect(Column, Row).CenterPoint;
end;

function TPanelGrid.CellAt(X, Y: Integer; out Cell: TPoint): Boolean;
var
  P: TPanelPage;
  C, R: Integer;
begin
  P := Page;
  if P <> nil then
    for R := 0 to P.Rows - 1 do
      for C := 0 to P.Columns - 1 do
        if CellRect(C, R).Contains(Point(X, Y)) then
        begin
          Cell := Point(C, R);
          Exit(True);
        end;
  Result := False;
end;

function TPanelGrid.FaderValue(const B: TPanelButton; X: Integer): Double;
var
  R: TRect;
begin
  R := CellRect(B.Column, B.Row);
  R.Inflate(-S(12), 0);
  Result := EnsureRange((X - R.Left) / Max(1, R.Width), 0, 1);
end;

procedure TPanelGrid.Press(Id, X, Y: Integer);
var
  Cell: TPoint;
  C: TContact;
  I: Integer;
begin
  if not CellAt(X, Y, Cell) then
    Exit;
  I := Page.ButtonAt(Cell.X, Cell.Y);
  if I < 0 then
    Exit;
  C.Button := Page.Buttons[I];
  C.X := X;
  C.Y := Y;
  FContacts.AddOrSetValue(Id, C);
  if C.Button.Action in FaderActions then
    FController.PanelFader(C.Button, FaderValue(C.Button, X))
  else
    FController.PanelPress(C.Button);
  Invalidate;
end;

procedure TPanelGrid.Move(Id, X, Y: Integer);
var
  C: TContact;
begin
  if FContacts.TryGetValue(Id, C) and (C.Button.Action in FaderActions) and (C.X <> X) and (Page <> nil) then
  begin
    C.X := X;
    FContacts[Id] := C;
    FController.PanelFader(C.Button, FaderValue(C.Button, X));
  end;
end;

procedure TPanelGrid.Release(Id: Integer);
var
  C: TContact;
begin
  if not FContacts.TryGetValue(Id, C) then
    Exit;
  FContacts.Remove(Id);
  FController.PanelRelease(C.Button);
  Invalidate;
end;

procedure TPanelGrid.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if FEditing then
  begin
    FDragging := CellAt(X, Y, FDragFrom) and (Button = mbLeft);
    FDragPos := Point(X, Y);
    Exit;
  end;
  if (Button = mbLeft) and not IsTouchMouse then
    Press(-1, X, Y);
end;

procedure TPanelGrid.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if FEditing then
  begin
    FDragPos := Point(X, Y);
    if FDragging then
      Invalidate;
  end
  else if not IsTouchMouse then
    Move(-1, X, Y);
end;

procedure TPanelGrid.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Cell, From: TPoint;
  A, B: Integer;
  P: TPanelPage;
begin
  inherited;
  if not FEditing then
  begin
    Release(-1);
    Exit;
  end;
  if not FDragging then
    Exit;
  FDragging := False;
  Invalidate;
  if not CellAt(X, Y, Cell) then
    Exit;
  From := FDragFrom;
  P := Page;
  if Cell = From then
  begin
    EditCell(Cell.X, Cell.Y);
    Exit;
  end;
  A := P.ButtonAt(From.X, From.Y);
  if A < 0 then
    Exit;
  FController.BeginEdit(Tr('Taste verschieben'));
  B := P.ButtonAt(Cell.X, Cell.Y);
  P.Buttons[A].Column := Cell.X;
  P.Buttons[A].Row := Cell.Y;
  if B >= 0 then
  begin
    P.Buttons[B].Column := From.X; // Plätze tauschen
    P.Buttons[B].Row := From.Y;
  end;
  FController.EndEdit(False);
end;

procedure TPanelGrid.EditCell(Column, Row: Integer);
var
  F: TButtonForm;
  P: TPanelPage;
  B: TPanelButton;
  I, Code: Integer;
begin
  P := Page;
  I := P.ButtonAt(Column, Row);
  B := Default(TPanelButton);
  B.Color := -1;
  if I >= 0 then
    B := P.Buttons[I];
  TButtonForm.Controller := FController;
  F := TButtonForm.Create(Screen.ActiveCustomForm);
  try
    F.Action.ItemIndex := Ord(B.Action);
    F.ItemId := B.ItemId;
    F.TitleEdit.Text := B.Title;
    F.ColorValue := B.Color;
    F.RemoveBtn.Visible := I >= 0;
    F.ShowItem;
    Code := F.ShowModal;
    P := Page;
    if (P = nil) or not(Code in [mrOk, mrNo]) then
      Exit;
    if Code = mrNo then
    begin
      FController.BeginEdit(Tr('Taste entfernen'));
      P.DeleteButton(Column, Row);
    end
    else
    begin
      B.Column := Column;
      B.Row := Row;
      B.Action := TPanelAction(F.Action.ItemIndex);
      B.ItemId := '';
      if B.Action in ItemActions then
        B.ItemId := F.ItemId;
      B.Title := Trim(F.TitleEdit.Text);
      B.Color := F.ColorValue;
      FController.BeginEdit(Tr('Taste belegen'));
      P.SetButton(B);
    end;
    FController.EndEdit(False);
  finally
    F.Free;
  end;
end;

procedure TPanelGrid.UpdateLive(const Playing: TArray<TPlaybackInfo>);
var
  P: TPanelPage;
  I: Integer;
  St: TArray<TPanelState>;
  Same: Boolean;
begin
  P := Page;
  if P = nil then
    Exit;
  SetLength(St, Length(P.Buttons));
  Same := Length(St) = Length(FStates);
  for I := 0 to High(St) do
  begin
    St[I] := FController.PanelState(P.Buttons[I], Playing);
    Same := Same and (St[I].Active = FStates[I].Active) and (St[I].Value = FStates[I].Value) and
      (St[I].Title = FStates[I].Title) and (St[I].Sub = FStates[I].Sub) and
      (Abs(St[I].Progress - FStates[I].Progress) < 0.004);
  end;
  if Same then
    Exit;
  FStates := St;
  Invalidate;
end;

procedure TPanelGrid.Paint;
var
  P: TPanelPage;
  C, R, I, K, W, X: Integer;
  B: TPanelButton;
  St: TPanelState;
  Cell, Bar: TRect;
  Fill, Base, Ink: TColor;
  Pressed: Boolean;
  Contact: TContact;
  Colors: TArray<TRGB>;
  Item: TShowItem;
begin
  Canvas.Brush.Color := BackColor;
  Canvas.FillRect(ClientRect);
  P := Page;
  if P = nil then
    Exit;
  for R := 0 to P.Rows - 1 do
    for C := 0 to P.Columns - 1 do
    begin
      Cell := CellRect(C, R);
      I := P.ButtonAt(C, R);
      if I < 0 then
      begin
        if FEditing then
        begin
          FillRound(Canvas, Cell, S(8), ColPanel, ColBorder);
          Text(Cell, IcAdd, 16, ColDim, DT_CENTER, False, IconFont);
        end;
        Continue;
      end;
      B := P.Buttons[I];
      St := Default(TPanelState);
      St.Title := '…';
      if I <= High(FStates) then
        St := FStates[I];
      Pressed := False;
      for Contact in FContacts.Values do
        Pressed := Pressed or ((Contact.Button.Column = C) and (Contact.Button.Row = R));
      Base := ColRaised;
      if B.Color >= 0 then
        Base := Blend(ColRaised, ToColor(TRGB.FromInt(B.Color)), 0.45);
      Fill := Base;
      Ink := ColText;
      if B.Action = paBlackout then
      begin
        if St.Active then
          Fill := ColDanger;
      end
      else if St.Active and not(B.Action in FaderActions) then
        if B.Color >= 0 then
          Fill := ToColor(TRGB.FromInt(B.Color))
        else
          Fill := Blend(ColRaised, ColAccent, 0.4);
      if St.Active and (B.Color >= 0) and not(B.Action in FaderActions) and
        (GetRValue(Fill) * 3 + GetGValue(Fill) * 6 + GetBValue(Fill) > 1400) then
        Ink := ColOnAccent; // dunkle Schrift auf hellen Farben
      if Pressed then
        Fill := Blend(Fill, clWhite, 0.15);
      FillRound(Canvas, Cell, S(8), Fill, IfThen(St.Active, ColAccent, ColBorder), IfThen(St.Active, S(3), 1));
      if B.Action in FaderActions then
      begin
        Bar := Rect(Cell.Left + S(12), Cell.Bottom - S(24), Cell.Right - S(12), Cell.Bottom - S(12));
        FillRound(Canvas, Bar, S(5), ColBack);
        K := Round(Bar.Width * St.Value);
        if K > S(4) then
          FillRound(Canvas, Rect(Bar.Left, Bar.Top, Bar.Left + K, Bar.Bottom), S(5), ColAccent);
        K := Bar.Left + K;
        FillCircle(Canvas, Rect(K - S(10), Bar.CenterPoint.Y - S(10), K + S(10), Bar.CenterPoint.Y + S(10)),
          clWhite, ColBack, S(2));
        Text(Rect(Cell.Left + S(10), Cell.Top + S(4), Cell.Right - S(54), Bar.Top - S(4)), St.Title, 15, Ink, 0, True);
        Text(Rect(Cell.Right - S(54), Cell.Top + S(4), Cell.Right - S(10), Bar.Top - S(4)), St.Sub, 13, ColDim, DT_RIGHT);
        Continue;
      end;
      Colors := nil;
      if B.Action in [paToggle, paFlash, paSolo] then
      begin
        Item := FController.Engine.Project.FindItem(B.ItemId);
        if Item <> nil then
          Colors := FController.ItemColors(Item);
      end;
      if (Colors <> nil) and (Cell.Height > S(56)) then
      begin
        W := (Cell.Width - S(20)) div Length(Colors);
        X := Cell.Left + S(10);
        for K := 0 to High(Colors) do
        begin
          FillRound(Canvas, Rect(X, Cell.Top + S(9), X + W - S(3), Cell.Top + S(15)), S(3), ToColor(Colors[K]));
          Inc(X, W);
        end;
      end;
      K := 0;
      if (St.Sub <> '') and (Cell.Height > S(56)) then
      begin
        K := S(22);
        Text(Rect(Cell.Left + S(8), Cell.Bottom - S(30), Cell.Right - S(8), Cell.Bottom - S(10)), St.Sub, 12,
          IfThen(Ink = ColOnAccent, Ink, ColDim), DT_CENTER);
      end;
      Text(Rect(Cell.Left + S(8), Cell.Top + S(8), Cell.Right - S(8), Cell.Bottom - S(6) - K), St.Title,
        IfThen(B.Action = paGo, 24, 16), Ink, DT_CENTER, True);
      if St.Active and (St.Progress < 1) then
        FillRound(Canvas, Rect(Cell.Left + S(8), Cell.Bottom - S(9), Cell.Left + S(8) +
          Round((Cell.Width - S(16)) * St.Progress), Cell.Bottom - S(5)), S(2), ColAccent);
    end;
  if FDragging and (P.ButtonAt(FDragFrom.X, FDragFrom.Y) >= 0) then
  begin
    Cell := CellRect(FDragFrom.X, FDragFrom.Y);
    Cell.Offset(FDragPos.X - Cell.CenterPoint.X, FDragPos.Y - Cell.CenterPoint.Y);
    FillRound(Canvas, Cell, S(8), clNone, ColAccent, S(2));
  end;
end;

{ TPageTabs }

function TPageTabs.TabRect(Index: Integer): TRect;
var
  I, X, W: Integer;
begin
  X := S(6);
  Canvas.Font.Name := TextFont;
  Canvas.Font.Height := -S(15);
  Result := TRect.Empty;
  for I := 0 to Index do
  begin
    W := Max(S(64), Canvas.TextWidth(FNames[I]) + S(28));
    Result := Rect(X, 0, X + W, Height);
    Inc(X, W + S(2));
  end;
end;

procedure TPageTabs.Paint;
var
  I: Integer;
  R: TRect;
begin
  Canvas.Brush.Color := BackColor;
  Canvas.FillRect(ClientRect);
  for I := 0 to High(FNames) do
  begin
    R := TabRect(I);
    Text(R, FNames[I], 15, IfThen(I = FIndex, ColAccent, ColText), DT_CENTER);
    if I = FIndex then
      FillRound(Canvas, Rect(R.Left + S(8), R.Bottom - S(5), R.Right - S(8), R.Bottom - S(2)), S(1), ColAccent);
  end;
end;

procedure TPageTabs.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I: Integer;
begin
  inherited;
  for I := 0 to High(FNames) do
    if TabRect(I).Contains(Point(X, Y)) then
    begin
      FIndex := I;
      Invalidate;
      if Assigned(FOnSelect) then
        FOnSelect(Self);
      Exit;
    end;
end;

procedure TPageTabs.SetPages(const Ids, Names: TArray<string>);
var
  Old: string;
begin
  Old := SelectedId;
  FIds := Ids;
  FNames := Names;
  SelectPage(Old);
end;

procedure TPageTabs.SelectPage(const Id: string);
var
  I: Integer;
begin
  FIndex := 0;
  for I := 0 to High(FIds) do
    if FIds[I] = Id then
      FIndex := I;
  Invalidate;
end;

function TPageTabs.SelectedId: string;
begin
  Result := '';
  if InRange(FIndex, 0, High(FIds)) then
    Result := FIds[FIndex];
end;

{ TShowPanel }

constructor TShowPanel.Create(AForm: TPcdForm; AParent: TWinControl; AController: TController);
var
  Side: TPanel;

  function Tool(const Icon, HintText: string; X: Integer; Click: TNotifyEvent): TPcdButton;
  begin
    Result := FForm.AddButton(Side, '', Icon, X, 6, 40, Click, bsFlat);
    Result.BackColor := ColBack;
    Result.Hint := HintText;
    Result.ShowHint := True;
    Result.TabStop := False;
  end;

begin
  inherited Create(AForm);
  FForm := AForm;
  FController := AController;
  Parent := AParent;
  BevelOuter := bvNone;
  ShowCaption := False;
  StyleElements := [];
  ParentBackground := False;
  Color := ColBack;
  Align := alClient;

  FTop := FForm.AddPanel(Self, alTop, 46, ColBack);
  Side := FForm.AddPanel(FTop, alRight, 184, ColBack);
  FAddBtn := Tool(IcAdd, Tr('Neue Seite anlegen'), 4, AddPageClick);
  FPropsBtn := Tool(IcSettings, Tr('Name und Raster der Seite'), 48, PageClick);
  FDeleteBtn := Tool(IcDelete, Tr('Seite löschen'), 92, DeletePageClick);
  FEditBtn := Tool(IcEdit, Tr('Tasten einrichten: Klick belegt, Ziehen verschiebt'), 136, EditClick);
  FTabs := TPageTabs.Create(Self);
  FTabs.Parent := FTop;
  FTabs.BackColor := ColBack;
  FTabs.Align := alClient;
  FTabs.OnSelect := TabSelect;

  FCueBar := FForm.AddPanel(Self, alBottom, 92, ColPanel);
  Side := FForm.AddPanel(FCueBar, alRight, 304, ColPanel);
  with FForm.AddButton(Side, Tr('Zurück'), IcBack, 4, 14, 96, CueBackClick) do
  begin
    Height := 64;
    TabStop := False;
  end;
  with FForm.AddButton(Side, Tr('GO'), '', 106, 14, 126, CueGoClick, bsPrimary) do
  begin
    Height := 64;
    TabStop := False;
    Hint := Tr('Nächster Cue (Leertaste)');
    ShowHint := True;
  end;
  with FForm.AddButton(Side, '', IcStop, 238, 14, 56, CueStopClick) do
  begin
    Height := 64;
    TabStop := False;
    Hint := Tr('Cueliste beenden');
    ShowHint := True;
  end;
  FCueList := TComboBox.Create(Self);
  FCueList.Parent := FCueBar;
  FCueList.Style := csDropDownList;
  FCueList.SetBounds(12, 12, 200, 27);
  FCueList.StyleElements := [seBorder];
  FCueList.Color := ColBack;
  FCueList.TabStop := False;
  FCueList.OnChange := CueListChange;
  FCueWait := FForm.AddLabel(FCueBar, '', 224, 15, 200);
  FCueNow := FForm.AddLabel(FCueBar, '', 12, 44, 420, False);
  FCueNow.Font.Height := -17;
  FCueNow.Height := 24;
  FCueNext := FForm.AddLabel(FCueBar, '', 12, 68, 420);

  FBeatBar := FForm.AddPanel(Self, alBottom, 76, ColPanel);
  FBeatBar.Visible := False;
  FBeatBtn := FForm.AddButton(FBeatBar, Tr('Takt'), '', 12, 10, 200, nil);
  FBeatBtn.AlignWithMargins := True;
  FBeatBtn.Margins.SetBounds(12, 10, 12, 8);
  FBeatBtn.Align := alClient;
  FBeatBtn.TabStop := False;
  FBeatBtn.OnPress := BeatPress;
  FBeatBtn.Hint := Tr('Schaltet den Takt einen Schlag weiter (Taste T)');
  FBeatBtn.ShowHint := True;

  FTiles := TPcdTiles.Create(Self);
  FTiles.Parent := Self;
  FTiles.BackColor := ColBack;
  FTiles.Align := alClient;
  FTiles.EmptyText := Tr('Hier erscheinen deine Szenen und Abläufe als große Tasten. Lege sie unter ' +
    '"Programmieren" und "Abläufe" an.');
  FTiles.OnIcon := TileClick;
  FGrid := TPanelGrid.Create(Self);
  FGrid.Parent := Self;
  FGrid.Controller := FController;
  FGrid.Align := alClient;
  FGrid.Visible := False;
end;

procedure TShowPanel.BeatPress(Sender: TObject);
begin
  FController.Engine.Tap;
end;

procedure TShowPanel.TabSelect(Sender: TObject);
begin
  ShowPage;
end;

procedure TShowPanel.ShowPage;
var
  Id: string;
begin
  Id := FTabs.SelectedId;
  FGrid.PageId := Id;
  FGrid.Visible := Id <> '';
  FTiles.Visible := Id = '';
  FEditBtn.Enabled := Id <> '';
  if Id = '' then
    FGrid.Editing := False;
  FEditBtn.Icon := IfThen(FGrid.Editing, IcCheck, IcEdit);
  FEditBtn.Style := TPcdButtonStyle(IfThen(FGrid.Editing, Ord(bsPrimary), Ord(bsFlat)));
  FPropsBtn.Visible := FGrid.Editing;
  FDeleteBtn.Visible := FGrid.Editing;
  FGrid.UpdateLive(FController.Engine.Kernel.GetPlaybacks);
end;

procedure TShowPanel.EditClick(Sender: TObject);
begin
  FGrid.Editing := not FGrid.Editing;
  ShowPage;
end;

procedure TShowPanel.AddPageClick(Sender: TObject);
var
  Name, Id: string;
begin
  Name := Tr('Seite ') + (FController.Engine.Project.Panels.Count + 1).ToString;
  if not AskText(Tr('Kontrollpanel'), Tr('Name der neuen Seite'), Name) then
    Exit;
  Id := FController.AddPanelPage(Name);
  FTabs.SelectPage(Id);
  FGrid.PageId := Id;
  FGrid.Editing := True;
  ShowPage;
end;

procedure TShowPanel.PageClick(Sender: TObject);
var
  F: TPageForm;
  P: TPanelPage;
  I: Integer;
begin
  P := FController.Engine.Project.FindPanel(FGrid.PageId);
  if P = nil then
    Exit;
  F := TPageForm.Create(Screen.ActiveCustomForm);
  try
    F.NameEdit.Text := P.Name;
    F.ColumnsEdit.Text := P.Columns.ToString;
    F.RowsEdit.Text := P.Rows.ToString;
    if F.ShowModal <> mrOk then
      Exit;
    FController.BeginEdit(Tr('Seite des Kontrollpanels ändern'));
    P.Name := Trim(F.NameEdit.Text);
    P.Columns := StrToInt(F.ColumnsEdit.Text);
    P.Rows := StrToInt(F.RowsEdit.Text);
    // Tasten außerhalb des neuen Rasters wären unerreichbar
    for I := High(P.Buttons) downto 0 do
      if (P.Buttons[I].Column >= P.Columns) or (P.Buttons[I].Row >= P.Rows) then
        P.DeleteButton(P.Buttons[I].Column, P.Buttons[I].Row);
    FController.EndEdit(False);
  finally
    F.Free;
  end;
end;

procedure TShowPanel.DeletePageClick(Sender: TObject);
begin
  FController.DeletePanelPage(FGrid.PageId);
end;

procedure TShowPanel.TileClick(Sender: TObject; const Id: string);
begin
  FController.ToggleItem(Id);
end;

procedure TShowPanel.RefreshTiles;
var
  Tiles: TArray<TPcdItem>;
  Cats: TStringList;
  Item: TShowItem;
  C: string;
  All: TArray<TShowItem>;

  procedure Header(const Text: string);
  var
    T: TPcdItem;
  begin
    if Text = '' then
      Exit;
    T := Default(TPcdItem);
    T.Id := '#' + Text;
    T.Title := Text;
    T.Header := True;
    Tiles := Tiles + [T];
  end;

  procedure Add(Item: TShowItem);
  var
    T: TPcdItem;
  begin
    T := Default(TPcdItem);
    T.Id := Item.Id;
    T.Title := Item.Name;
    T.Sub := FController.ItemInfo(Item);
    if Item.Kind = ikScene then
      T.Sub := Tr('Einblenden ') + SecondsText(Item.FadeMs) + ' s';
    T.Colors := FController.ItemColors(Item);
    T.Active := FController.Engine.IsActive(Item.Id);
    T.Progress := 1;
    Tiles := Tiles + [T];
  end;

begin
  All := FController.Engine.Project.AllItems;
  Cats := TStringList.Create;
  try
    for Item in All do
      if (Item.Category <> '') and (Cats.IndexOf(Item.Category) < 0) then
        Cats.Add(Item.Category);
    // Szenen ohne Kategorie, eigene Kategorien, zuletzt die übrigen Abläufe
    for Item in All do
      if (Item.Kind = ikScene) and (Item.Category = '') then
        Add(Item);
    for C in Cats do
    begin
      Header(C);
      for Item in All do
        if SameText(Item.Category, C) then
          Add(Item);
    end;
    C := Tr('Abläufe');
    for Item in All do
      if (Item.Kind <> ikScene) and (Item.Category = '') then
      begin
        Header(C);
        C := '';
        Add(Item);
      end;
  finally
    Cats.Free;
  end;
  FTiles.SetItems(Tiles);
end;

procedure TShowPanel.Refresh;
var
  Ids, Names: TArray<string>;
  P: TPanelPage;
  Item: TShowItem;
  Old: string;
begin
  Ids := [''];
  Names := [Tr('Alle')];
  for P in FController.Engine.Project.Panels do
  begin
    Ids := Ids + [P.Id];
    Names := Names + [P.Name];
  end;
  FTabs.SetPages(Ids, Names);
  ShowPage;
  RefreshTiles;

  Old := CueListId;
  FCueIds := nil;
  FUpdating := True;
  try
    FCueList.Items.Clear;
    for Item in FController.Engine.Project.Flows do
      if Item.Kind = ikCueList then
      begin
        FCueIds := FCueIds + [Item.Id];
        FCueList.Items.Add(Item.Name);
        if Item.Id = Old then
          FCueList.ItemIndex := FCueList.Items.Count - 1;
      end;
    if FCueList.ItemIndex < 0 then
      FCueList.ItemIndex := Min(0, FCueList.Items.Count - 1);
  finally
    FUpdating := False;
  end;
  FCueBar.Visible := FCueIds <> nil;
  FBeatBar.Visible := FController.Engine.Project.Beat.Source = bsManual;
  if FBeatBar.Visible then
    FBeatBar.Top := FCueBar.Top - 1; // darüber
end;

function TShowPanel.CueListId: string;
begin
  Result := '';
  if InRange(FCueList.ItemIndex, 0, High(FCueIds)) then
    Result := FCueIds[FCueList.ItemIndex];
end;

procedure TShowPanel.CueListChange(Sender: TObject);
begin
  FForm.ActiveControl := nil; // sonst ginge die Leertaste an die Auswahlliste
end;

procedure TShowPanel.CueGoClick(Sender: TObject);
begin
  Go;
end;

function TShowPanel.Go: Boolean;
begin
  Result := CueListId <> '';
  if Result then
    FController.Engine.CueGo(CueListId);
end;

procedure TShowPanel.CueBackClick(Sender: TObject);
begin
  FController.Engine.CueBack(CueListId);
end;

procedure TShowPanel.CueStopClick(Sender: TObject);
begin
  FController.Engine.StopItem(CueListId);
end;

procedure TShowPanel.UpdateLive(const Playing: TArray<TPlaybackInfo>);
var
  Item: TShowItem;
  P: TPlaybackInfo;
  L: TCueList;
  Index, Next: Integer;
  Progress: Single;
  Wait: Double;

  procedure Show(L: TLabel; const Text: string);
  begin
    if L.Caption <> Text then
      L.Caption := Text;
  end;

  function CueText(Index: Integer): string;
  begin
    Result := Format('%d  %s', [Index + 1, L.Cues[Index].Name]);
    if L.Cues[Index].Comment <> '' then
      Result := Result + '  –  ' + L.Cues[Index].Comment;
  end;

begin
  if FBeatBar.Visible then
    FBeatBtn.Down := Frac(FController.Engine.Kernel.Beat) < 0.25;
  if FGrid.Visible then
    FGrid.UpdateLive(Playing)
  else
    for Item in FController.Engine.Project.AllItems do
    begin
      Progress := 1;
      for P in Playing do
        if (P.Id = Item.Id) and not P.Releasing then
          Progress := P.Progress;
      if Item.Kind in [ikSequence, ikEffect] then
        Progress := 1; // sonst flackert der Balken bei jedem Schritt
      FTiles.SetActive(Item.Id, FController.Engine.IsActive(Item.Id), Progress);
    end;
  if FCueIds = nil then
    Exit;
  Item := FController.Engine.Project.FindItem(CueListId);
  if Item = nil then
    Exit;
  L := TCueList(Item);
  Index := FController.Engine.CueIndex(L.Id);
  if L.Cues = nil then
  begin
    Show(FCueNow, Tr('Diese Cueliste ist noch leer.'));
    Show(FCueNext, Tr('Unter "Abläufe" kannst du Bilder aufnehmen.'));
    Show(FCueWait, '');
    Exit;
  end;
  if Index < 0 then
    Show(FCueNow, Tr('Bereit'))
  else
    Show(FCueNow, CueText(Index));
  Next := Index + 1;
  if (Next > High(L.Cues)) and L.Wrap then
    Next := 0;
  if Next > High(L.Cues) then
    Show(FCueNext, Tr('Ende der Liste'))
  else
    Show(FCueNext, Tr('Als Nächstes: ') + CueText(Next));
  Wait := FController.Engine.CueRemainingMs(L.Id);
  Show(FCueWait, IfThen(Wait >= 0, Format(Tr('weiter in %.1f s'), [Wait / 1000])));
end;

end.
