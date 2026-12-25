unit App.Channels;

{ Kanalübersicht: alle 512 Kanäle eines Universums als Kacheln, mit dem Wert, der
  gerade wirklich ausgegeben wird, und dem Namen des Gerätekanals. }

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Types, System.UITypes, Vcl.Controls, Vcl.Graphics,
  Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, PCD.Types, PCD.Color, PCD.FixtureType, PCD.Project,
  App.Controls, App.Controller, App.Dialogs, App.Panel;

type
  TChannelInfo = record
    FixtureId, Device, Channel: string;
    Color: TColor;       // Farbe des Balkens
    DeviceColor: TColor; // je Gerät verschieden
    Conflict: Boolean;   // mehrere Geräte auf dieser Adresse
  end;

  TChannelGrid = class(TPcdControl)
  private
    FController: TController;
    FUniverse: Integer;
    FInfo: array [0 .. UniverseSize - 1] of TChannelInfo;
    FValues: TDmxUniverse;
    FShown: TArray<Integer>; // Adressen in der Reihenfolge der Kacheln
    FScroll, FHot, FGrab: Integer;
    FFilter: string;
    FUsedOnly: Boolean;
    FOnHot: TNotifyEvent;
    function Columns: Integer;
    function MaxScroll: Integer;
    function ThumbRect: TRect;
    procedure SetScroll(Value: Integer);
    procedure SetUniverse(Value: Integer);
    procedure SetFilter(const Value: string);
    procedure SetUsedOnly(Value: Boolean);
    procedure ChooseShown;
    procedure ShowHot(Address: Integer);
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    /// Liest die Geräte neu ein
    procedure Refresh;
    procedure UpdateLive;
    procedure WheelScroll(Delta: Integer);
    /// Kachel einer 0-basierten Adresse in Fensterkoordinaten; leer = nicht in der Liste
    function TileRect(Address: Integer): TRect;
    function AddressAt(X, Y: Integer): Integer;
    /// Beschreibung der Kachel unter dem Mauszeiger
    function HotText: string;
    function Info(Address: Integer): TChannelInfo;
    function ShownCount: Integer;
    property Universe: Integer read FUniverse write SetUniverse;
    property Filter: string read FFilter write SetFilter;
    property UsedOnly: Boolean read FUsedOnly write SetUsedOnly;
    property OnHot: TNotifyEvent read FOnHot write FOnHot;
  end;

  TChannelForm = class(TPcdForm)
  private
    FTabs: TPageTabs;
    FGrid: TChannelGrid;
    FSearch: TEdit;
    FUsed: TCheckBox;
    FNote: TLabel;
    FController: TController;
    procedure TabSelect(Sender: TObject);
    procedure SearchChange(Sender: TObject);
    procedure UsedClick(Sender: TObject);
    procedure GridHot(Sender: TObject);
  protected
    procedure Build; override;
    procedure DoClose(var Action: TCloseAction); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
  public
    procedure Open(AController: TController);
    procedure ProjectChanged;
    procedure UpdateLive;
    property Grid: TChannelGrid read FGrid;
  end;

implementation

uses
  PCD.Lang, System.Math, System.StrUtils, App.Theme;

const
  TileWidth = 122;
  TileHeight = 66;
  Gap = 4;

function KindColor(Kind: TChannelKind): TColor;
begin
  case Kind of
    ckRed: Result := TColor($4040F0);
    ckGreen: Result := TColor($50C850);
    ckBlue: Result := TColor($F07840);
    ckWhite, ckDimmer: Result := TColor($E6E6E6);
    ckAmber: Result := TColor($30A0FF);
    ckUV: Result := TColor($F050A0);
    ckCyan: Result := TColor($D8D040);
    ckMagenta: Result := TColor($D050E0);
    ckYellow: Result := TColor($40E0E8);
  else
    Result := ColAccent;
  end;
end;

{ TChannelGrid }

constructor TChannelGrid.Create(AOwner: TComponent);
begin
  inherited;
  TabStop := True;
  FWantsArrows := True;
  FHot := -1;
  FGrab := -1;
end;

function TChannelGrid.Columns: Integer;
begin
  Result := Max(1, (Width - S(12)) div S(TileWidth));
end;

function TChannelGrid.MaxScroll: Integer;
begin
  Result := Max(0, (Length(FShown) + Columns - 1) div Columns * S(TileHeight) + S(Gap) - Height);
end;

procedure TChannelGrid.SetScroll(Value: Integer);
begin
  Value := EnsureRange(Value, 0, MaxScroll);
  if FScroll = Value then
    Exit;
  FScroll := Value;
  Invalidate;
end;

function TChannelGrid.ThumbRect: TRect;
var
  H, Content: Integer;
begin
  Result := TRect.Empty;
  if MaxScroll = 0 then
    Exit;
  Content := MaxScroll + Height;
  H := Max(S(30), MulDiv(Height, Height, Content));
  Result := Rect(Width - S(8), MulDiv(Height - H, FScroll, MaxScroll), Width - S(2), 0);
  Result.Bottom := Result.Top + H;
end;

function TChannelGrid.TileRect(Address: Integer): TRect;
var
  I, N, W: Integer;
begin
  Result := TRect.Empty;
  N := -1;
  for I := 0 to High(FShown) do
    if FShown[I] = Address then
    begin
      N := I;
      Break;
    end;
  if N < 0 then
    Exit;
  W := (Width - S(12)) div Columns;
  Result := Bounds(N mod Columns * W, N div Columns * S(TileHeight) - FScroll, W - S(Gap), S(TileHeight - Gap));
end;

function TChannelGrid.AddressAt(X, Y: Integer): Integer;
var
  Column, Index: Integer;
begin
  Result := -1;
  Column := X div Max(1, (Width - S(12)) div Columns);
  if (X < 0) or (Y < 0) or (Column >= Columns) then
    Exit;
  Index := (Y + FScroll) div S(TileHeight) * Columns + Column;
  if InRange(Index, 0, High(FShown)) and TileRect(FShown[Index]).Contains(Point(X, Y)) then
    Result := FShown[Index];
end;

function TChannelGrid.Info(Address: Integer): TChannelInfo;
begin
  Result := FInfo[Address];
end;

function TChannelGrid.ShownCount: Integer;
begin
  Result := Length(FShown);
end;

procedure TChannelGrid.SetUniverse(Value: Integer);
begin
  if FUniverse = Value then
    Exit;
  FUniverse := Value;
  FScroll := 0;
  Refresh;
end;

procedure TChannelGrid.SetFilter(const Value: string);
begin
  FFilter := Trim(Value);
  FScroll := 0;
  ChooseShown;
end;

procedure TChannelGrid.SetUsedOnly(Value: Boolean);
begin
  FUsedOnly := Value;
  FScroll := 0;
  ChooseShown;
end;

procedure TChannelGrid.ChooseShown;
var
  I: Integer;
  Text, Word: string;
  Show: Boolean;
begin
  FShown := nil;
  for I := 0 to UniverseSize - 1 do
  begin
    Show := not FUsedOnly or (FInfo[I].FixtureId <> '');
    if Show and (FFilter <> '') then
    begin
      Text := Format('%s %s %d', [FInfo[I].Device, FInfo[I].Channel, I + 1]).ToLower;
      for Word in FFilter.ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty) do
        Show := Show and Text.Contains(Word);
    end;
    if Show then
      FShown := FShown + [I];
  end;
  ShowHot(-1);
  FScroll := EnsureRange(FScroll, 0, MaxScroll);
  Invalidate;
end;

procedure TChannelGrid.Refresh;
var
  F: TFixture;
  C: TFixtureChannel;
  Cell, Base, N: Integer;

  procedure Put(Address: Integer; const Name: string);
  begin
    if Address >= UniverseSize then
      Exit;
    if FInfo[Address].FixtureId <> '' then
    begin
      FInfo[Address].Conflict := True;
      FInfo[Address].Device := FInfo[Address].Device + ' + ' + F.Name;
      Exit;
    end;
    FInfo[Address].FixtureId := F.Id;
    FInfo[Address].Device := F.Name;
    FInfo[Address].Channel := Name;
    if F.FixtureType.CellCount > 1 then
      FInfo[Address].Channel := Format('%s %d', [Name, Cell + 1]);
    FInfo[Address].Color := KindColor(C.Kind);
    FInfo[Address].DeviceColor := ToColor(HsvToRgb(Frac(N * 0.618034), 0.55, 0.9));
  end;

begin
  for N := 0 to UniverseSize - 1 do
    FInfo[N] := Default(TChannelInfo);
  N := 0;
  if FController <> nil then
    for F in FController.Engine.Project.Fixtures do
    begin
      Inc(N);
      if F.Universe <> FUniverse then
        Continue;
      for Cell := 0 to F.FixtureType.CellCount - 1 do
      begin
        Base := F.Address + Cell * F.FixtureType.ChannelCount;
        for C in F.FixtureType.Channels do
        begin
          Put(Base + C.Offset, IfThen(C.Name <> '', C.Name, C.Title));
          if C.FineOffset >= 0 then
            Put(Base + C.FineOffset, IfThen(C.Name <> '', C.Name, C.Title) + Tr(' fein'));
        end;
      end;
    end;
  ChooseShown;
  UpdateLive;
end;

procedure TChannelGrid.UpdateLive;
var
  Frame: TDmxFrame;
  New: TDmxUniverse;
  I: Integer;
  R: TRect;
  HotChanged: Boolean;
begin
  if FController = nil then
    Exit;
  Frame := FController.Engine.Kernel.GetFrame;
  if InRange(FUniverse, 0, High(Frame)) then
    New := Frame[FUniverse]
  else
    FillChar(New, SizeOf(New), 0);
  if CompareMem(@New, @FValues, SizeOf(New)) then
    Exit;
  HotChanged := (FHot >= 0) and (New[FHot] <> FValues[FHot]);
  // Nur geänderte Kacheln im sichtbaren Bereich neu zeichnen
  if HandleAllocated then
    for I := FScroll div S(TileHeight) * Columns to
      Min(High(FShown), ((FScroll + Height) div S(TileHeight) + 1) * Columns - 1) do
      if New[FShown[I]] <> FValues[FShown[I]] then
      begin
        R := TileRect(FShown[I]);
        InvalidateRect(Handle, R, False);
      end;
  FValues := New;
  if HotChanged and Assigned(FOnHot) then
    FOnHot(Self);
end;

function TChannelGrid.HotText: string;
var
  I: TChannelInfo;
begin
  Result := '';
  if FHot < 0 then
    Exit;
  I := FInfo[FHot];
  Result := Format(Tr('Kanal %d.%d'), [FUniverse + 1, FHot + 1]);
  if I.FixtureId <> '' then
    Result := Result + '   ·   ' + I.Device + '   ·   ' + I.Channel
  else
    Result := Result + Tr('   ·   frei');
  Result := Result + Format(Tr('   ·   Wert %d (%d %%)'), [FValues[FHot], Round(FValues[FHot] / 2.55)]);
  if I.Conflict then
    Result := Result + Tr('   ·   mehrere Geräte auf dieser Adresse!');
end;

procedure TChannelGrid.ShowHot(Address: Integer);

  procedure Repaint(Tile: Integer);
  var
    R: TRect;
  begin
    R := TileRect(Tile);
    if HandleAllocated and not R.IsEmpty then
      InvalidateRect(Handle, R, False);
  end;

begin
  if FHot = Address then
    Exit;
  Repaint(FHot);
  FHot := Address;
  Repaint(FHot);
  if Assigned(FOnHot) then
    FOnHot(Self);
end;

procedure TChannelGrid.Paint;
var
  I, Address: Integer;
  R, Clip, B: TRect;
  C: TChannelInfo;
  Fill, Border: TColor;
  Selected: Boolean;
begin
  Clip := Canvas.ClipRect;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(Clip);
  for I := FScroll div S(TileHeight) * Columns to
    Min(High(FShown), ((FScroll + Height) div S(TileHeight) + 1) * Columns - 1) do
  begin
    Address := FShown[I];
    R := TileRect(Address);
    if not R.IntersectsWith(Clip) then
      Continue;
    C := FInfo[Address];
    Selected := (C.FixtureId <> '') and FController.IsSelected(C.FixtureId);
    Fill := IfThen(C.FixtureId <> '', ColRaised, Blend(FBackColor, ColRaised, 0.35));
    if Address = FHot then
      Fill := Blend(Fill, ColHover, 0.7);
    Border := clNone;
    if C.Conflict then
      Border := ColDanger
    else if Selected then
      Border := ColAccent;
    FillRound(Canvas, R, S(5), Fill, Border, IfThen(Border = clNone, 1, 2));
    if C.FixtureId <> '' then
    begin
      Canvas.Brush.Style := bsSolid;
      Canvas.Brush.Color := C.DeviceColor;
      Canvas.FillRect(Rect(R.Left + S(3), R.Top + S(7), R.Left + S(6), R.Bottom - S(12)));
    end;
    Text(Rect(R.Left + S(11), R.Top + S(3), R.Right, R.Top + S(21)), (Address + 1).ToString, 12, ColDim);
    Text(Rect(R.Left + S(44), R.Top + S(3), R.Right - S(7), R.Top + S(23)), FValues[Address].ToString, 16,
      IfThen(FValues[Address] > 0, ColText, ColDim), DT_RIGHT, FValues[Address] > 0);
    if C.FixtureId <> '' then
    begin
      Text(Rect(R.Left + S(11), R.Top + S(22), R.Right - S(5), R.Top + S(38)), C.Channel, 12, ColText);
      Text(Rect(R.Left + S(11), R.Top + S(37), R.Right - S(5), R.Top + S(52)), C.Device, 11, ColDim);
    end;
    B := Rect(R.Left + S(7), R.Bottom - S(7), R.Right - S(7), R.Bottom - S(4));
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := FBackColor;
    Canvas.FillRect(B);
    B.Right := B.Left + Round(B.Width * FValues[Address] / 255);
    Canvas.Brush.Color := IfThen(C.FixtureId <> '', C.Color, ColDim);
    Canvas.FillRect(B);
  end;
  if FShown = nil then
    Text(ClientRect, IfThen(FFilter <> '', Tr('Nichts gefunden.'), Tr('In diesem Universum ist kein Gerät eingerichtet.')),
      14, ColDim, DT_CENTER);
  if MaxScroll > 0 then
    FillRound(Canvas, ThumbRect, S(3), ColBorder);
end;

procedure TChannelGrid.Resize;
begin
  inherited;
  FScroll := EnsureRange(FScroll, 0, MaxScroll);
  Invalidate;
end;

procedure TChannelGrid.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Address: Integer;
  Id: string;
  F: TFixture;
  Ids: TArray<string>;
begin
  inherited;
  if CanFocus then
    SetFocus;
  if Button <> mbLeft then
    Exit;
  if (MaxScroll > 0) and (X >= Width - S(12)) then
  begin
    FGrab := EnsureRange(Y - ThumbRect.Top, 0, ThumbRect.Height);
    MouseMove(Shift, X, Y);
    Exit;
  end;
  Address := AddressAt(X, Y);
  if Address < 0 then
    Exit;
  Id := FInfo[Address].FixtureId;
  if ssCtrl in Shift then
    for F in FController.SelectedFixtures do
      if F.Id <> Id then
        Ids := Ids + [F.Id];
  if (Id <> '') and not((ssCtrl in Shift) and FController.IsSelected(Id)) then
    Ids := Ids + [Id];
  FController.Select(Ids);
end;

procedure TChannelGrid.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if FGrab >= 0 then
    SetScroll(MulDiv(Y - FGrab, MaxScroll, Max(1, Height - ThumbRect.Height)))
  else
    ShowHot(AddressAt(X, Y));
end;

procedure TChannelGrid.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FGrab := -1;
  inherited;
end;

procedure TChannelGrid.KeyDown(var Key: Word; Shift: TShiftState);
begin
  case Key of
    VK_UP: SetScroll(FScroll - S(TileHeight));
    VK_DOWN: SetScroll(FScroll + S(TileHeight));
    VK_PRIOR: SetScroll(FScroll - Height);
    VK_NEXT: SetScroll(FScroll + Height);
    VK_HOME: SetScroll(0);
    VK_END: SetScroll(MaxScroll);
  else
    inherited;
    Exit;
  end;
  Key := 0;
end;

procedure TChannelGrid.WheelScroll(Delta: Integer);
begin
  SetScroll(FScroll - MulDiv(Delta, S(TileHeight), WHEEL_DELTA));
end;

{ TChannelForm }

procedure TChannelForm.Build;
var
  Bar: TPanel;
begin
  Caption := Tr('Kanalübersicht');
  KeyPreview := True;
  Color := ColBack;
  ClientWidth := 1010;
  ClientHeight := 640;
  Position := poOwnerFormCenter;
  Constraints.MinWidth := 420;
  Constraints.MinHeight := 260;
  FTabs := TPageTabs.Create(Self);
  FTabs.Parent := Self;
  FTabs.Align := alTop;
  FTabs.Height := 40;
  FTabs.BackColor := ColPanel;
  FTabs.OnSelect := TabSelect;
  Bar := AddPanel(Self, alTop, 44, ColPanel);
  Bar.Top := 100;
  FSearch := AddEdit(Bar, 10, 8, 240);
  FSearch.TextHint := Tr('Suchen: Gerät, Kanal, Adresse');
  FSearch.OnChange := SearchChange;
  FUsed := AddCheck(Bar, Tr('Nur belegte Kanäle'), 264, 10, 170);
  FUsed.OnClick := UsedClick;
  Bar := AddPanel(Self, alBottom, 28, ColPanel);
  FNote := AddLabel(Bar, '', 12, 5, 1900);
  FNote.ShowAccelChar := False;
  FGrid := TChannelGrid.Create(Self);
  FGrid.Parent := Self;
  FGrid.AlignWithMargins := True;
  FGrid.Margins.SetBounds(8, 8, 2, 4);
  FGrid.Align := alClient;
  FGrid.BackColor := ColBack;
  FGrid.OnHot := GridHot;
  ActiveControl := FGrid;
end;

procedure TChannelForm.Open(AController: TController);
begin
  FController := AController;
  FGrid.FController := AController;
  ProjectChanged;
  GridHot(nil);
  Show;
end;

procedure TChannelForm.ProjectChanged;
var
  Ids, Names: TArray<string>;
  I: Integer;
begin
  for I := 0 to Max(1, FController.Engine.Patch.UniverseCount) - 1 do
  begin
    Ids := Ids + [I.ToString];
    Names := Names + [Format(Tr('Universum %d'), [I + 1])];
  end;
  FTabs.SetPages(Ids, Names);
  FGrid.FUniverse := Min(FGrid.FUniverse, High(Ids));
  FTabs.SelectPage(FGrid.FUniverse.ToString);
  FGrid.Refresh;
end;

procedure TChannelForm.UpdateLive;
begin
  FGrid.UpdateLive;
end;

procedure TChannelForm.TabSelect(Sender: TObject);
begin
  FGrid.Universe := StrToIntDef(FTabs.SelectedId, 0);
end;

procedure TChannelForm.SearchChange(Sender: TObject);
begin
  FGrid.Filter := FSearch.Text;
end;

procedure TChannelForm.UsedClick(Sender: TObject);
begin
  FGrid.UsedOnly := FUsed.Checked;
end;

procedure TChannelForm.GridHot(Sender: TObject);
begin
  FNote.Caption := IfThen(FGrid.HotText <> '', FGrid.HotText,
    Tr('Die Zahlen sind die Werte, die gerade ausgegeben werden · Klick auf eine Kachel wählt das Gerät aus'));
end;

procedure TChannelForm.DoClose(var Action: TCloseAction);
begin
  Action := caFree;
end;

procedure TChannelForm.KeyDown(var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    Key := 0;
    if (ActiveControl = FSearch) and (FSearch.Text <> '') then
      FSearch.Clear
    else
      Close;
  end
  else if Key = VK_F8 then
  begin
    Key := 0;
    Close;
  end
  else if Key = VK_F12 then
  begin
    Key := 0;
    FController.Engine.Kernel.Blackout := not FController.Engine.Kernel.Blackout;
  end;
  inherited;
end;

function TChannelForm.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
begin
  FGrid.WheelScroll(WheelDelta);
  Result := True;
end;

end.
