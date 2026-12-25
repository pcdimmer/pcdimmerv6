unit App.Calibration;

{ Kalibrierung von Bewegtscheinwerfern: Vier Ecken grenzen den Bewegungsbereich ein.
  Während des Einstellens fährt der echte Scheinwerfer jede Bewegung sofort mit. }

interface

uses
  System.Classes, App.Controller;

/// Ab der ersten der genannten Geräte; leer = alle Bewegtscheinwerfer des Projekts
procedure ShowCalibration(Controller: TController; const FixtureIds: TArray<string>);

implementation

uses
  PCD.Lang, Winapi.Windows, System.SysUtils, System.Types, System.UITypes, System.Math, System.StrUtils, Vcl.Controls,
  Vcl.Graphics, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, PCD.Types, PCD.Project, App.Controls, App.Dialogs, App.Theme;

const
  CornerNames: array [0 .. 3] of string = ('oben links', 'oben rechts', 'unten rechts', 'unten links');

type
  /// Zeigt den ganzen Bewegungsbereich des Geräts mit dem kalibrierten Viereck
  TCornerField = class(TPcdControl)
  private
    FCal: TCalibration;
    FHas: Boolean;
    FCorner: Integer; // -1 = das ganze Viereck wird verschoben
    FDragging: Boolean;
    FFrom: TPoint;
    FStart: TCalibration;
    FDot: TPointF;
    FOnMove, FOnPick: TNotifyEvent;
    function ToView(Pan, Tilt: Double): TPoint;
    function CornerAt(X, Y: Integer): Integer;
    function Inside(X, Y: Integer): Boolean;
    procedure Shift_(DX, DY: Double);
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    constructor Create(AOwner: TComponent); override;
    procedure ShowCalibration(Has: Boolean; const Cal: TCalibration);
    /// Stelle, an der das Gerät gerade steht
    procedure ShowDot(Pan, Tilt: Double);
  end;

  TDeviceEntry = record
    Id: string;
    List: TArray<TCalibration>;
    Active: Integer;
  end;

  TCalibrationForm = class(TPcdDialog)
  private
    FController: TController;
    FEntries: TArray<TDeviceEntry>;
    FIndex: Integer;
    FDevice: TComboBox;
    FList: TPcdList;
    FName, FPan, FTilt: TEdit;
    FField: TCornerField;
    FPad: TPcdXYPad;
    FLight: TCheckBox;
    FNote, FCornerLabel: TLabel;
    FDeleteBtn, FCopyBtn, FPasteBtn, FResetBtn: TPcdButton;
    FCopy: TCalibration;
    FHasCopy, FUpdating: Boolean;
    FPosition: TPointF; // zuletzt angefahrene Stellung des Geräts
    function Slot: Integer;
    procedure Aim(Pan, Tilt: Double);
    procedure AimCorner;
    procedure Store(const Cal: TCalibration);
    procedure ShowList;
    procedure ShowSlot;
    procedure ShowNumbers;
    procedure DeviceChange(Sender: TObject);
    procedure ListSelect(Sender: TObject);
    procedure AddClick(Sender: TObject);
    procedure DeleteClick(Sender: TObject);
    procedure NameExit(Sender: TObject);
    procedure NumberExit(Sender: TObject);
    procedure FieldMove(Sender: TObject);
    procedure FieldPick(Sender: TObject);
    procedure PadMove(Sender: TObject; X, Y: Double);
    procedure LightClick(Sender: TObject);
    procedure CopyClick(Sender: TObject);
    procedure PasteClick(Sender: TObject);
    procedure ResetClick(Sender: TObject);
  protected
    procedure Build; override;
    procedure Accept; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    procedure Load(AController: TController; const Fixtures: TArray<TFixture>);
    procedure Apply;
  end;

{ TCornerField }

constructor TCornerField.Create(AOwner: TComponent);
begin
  inherited;
  TabStop := True;
  FWantsArrows := True;
  FDot := PointF(0.5, 0.5);
end;

function TCornerField.ToView(Pan, Tilt: Double): TPoint;
begin
  Result := Point(Round(Pan * (Width - 1)), Round(Tilt * (Height - 1)));
end;

procedure TCornerField.ShowCalibration(Has: Boolean; const Cal: TCalibration);
begin
  FHas := Has;
  FCal := Cal;
  Invalidate;
end;

procedure TCornerField.ShowDot(Pan, Tilt: Double);
begin
  FDot := PointF(Pan, Tilt);
  Invalidate;
end;

function TCornerField.CornerAt(X, Y: Integer): Integer;
var
  I: Integer;
  D, Best: Double;
begin
  Result := -1;
  Best := S(20);
  for I := 0 to 3 do
  begin
    D := ToView(FCal.Pan[I], FCal.Tilt[I]).Distance(Point(X, Y));
    // Liegen Ecken übereinander, bleibt die markierte greifbar
    if (D < Best) or (D = Best) and (I = FCorner) then
    begin
      Best := D;
      Result := I;
    end;
  end;
end;

function TCornerField.Inside(X, Y: Integer): Boolean;
var
  I, K: Integer;
  A, B: TPoint;
begin
  Result := False;
  K := 3;
  for I := 0 to 3 do
  begin
    A := ToView(FCal.Pan[I], FCal.Tilt[I]);
    B := ToView(FCal.Pan[K], FCal.Tilt[K]);
    if ((A.Y > Y) <> (B.Y > Y)) and (X < (B.X - A.X) * (Y - A.Y) / (B.Y - A.Y) + A.X) then
      Result := not Result;
    K := I;
  end;
end;

/// Verschiebt gegenüber FStart, ohne den Bewegungsbereich zu verlassen
procedure TCornerField.Shift_(DX, DY: Double);
var
  I: Integer;
begin
  if FCorner >= 0 then
  begin
    FCal.Pan[FCorner] := Clamp01(FStart.Pan[FCorner] + DX);
    FCal.Tilt[FCorner] := Clamp01(FStart.Tilt[FCorner] + DY);
  end
  else
  begin
    // Das Viereck behält seine Form
    DX := EnsureRange(DX, -MinValue(FStart.Pan), 1 - MaxValue(FStart.Pan));
    DY := EnsureRange(DY, -MinValue(FStart.Tilt), 1 - MaxValue(FStart.Tilt));
    for I := 0 to 3 do
    begin
      FCal.Pan[I] := FStart.Pan[I] + DX;
      FCal.Tilt[I] := FStart.Tilt[I] + DY;
    end;
  end;
  Invalidate;
  if Assigned(FOnMove) then
    FOnMove(Self);
end;

procedure TCornerField.Paint;
var
  I: Integer;
  P: array [0 .. 3] of TPoint;
  X, Y: Double;
  A: TPoint;

  procedure Line(X1, Y1, X2, Y2: Double);
  var
    Pan, Tilt: Double;
  begin
    FCal.Map(X1, Y1, Pan, Tilt);
    with ToView(Pan, Tilt) do
      Canvas.MoveTo(X, Y);
    FCal.Map(X2, Y2, Pan, Tilt);
    with ToView(Pan, Tilt) do
      Canvas.LineTo(X, Y);
  end;

begin
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(ClientRect);
  FillRound(Canvas, ClientRect, S(6), ColBack, IfThen(Focused, ColDim, ColBorder));
  Canvas.Pen.Width := 1;
  Canvas.Pen.Color := ColRaised;
  for I := 1 to 3 do
  begin
    Canvas.MoveTo(Width * I div 4, S(2));
    Canvas.LineTo(Width * I div 4, Height - S(2));
    Canvas.MoveTo(S(2), Height * I div 4);
    Canvas.LineTo(Width - S(2), Height * I div 4);
  end;
  if FHas then
  begin
    for I := 0 to 3 do
      P[I] := ToView(FCal.Pan[I], FCal.Tilt[I]);
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := Blend(ColBack, ColAccent, 0.18);
    Canvas.Pen.Color := ColAccent;
    Canvas.Pen.Width := S(2);
    Canvas.Polygon(P);
    // Das Gitter zeigt, wie die Bewegung verzerrt wird
    Canvas.Pen.Width := 1;
    Canvas.Pen.Color := Blend(ColBack, ColAccent, 0.45);
    for I := 1 to 3 do
    begin
      Line(I / 4, 0, I / 4, 1);
      Line(0, I / 4, 1, I / 4);
    end;
  end;
  with ToView(FDot.X, FDot.Y) do
    FillCircle(Canvas, Rect(X - S(5), Y - S(5), X + S(5), Y + S(5)), ColText);
  if FHas then
    for I := 0 to 3 do
    begin
      A := P[I];
      FillCircle(Canvas, Rect(A.X - S(12), A.Y - S(12), A.X + S(12), A.Y + S(12)),
        IfThen(I = FCorner, ColAccent, ColRaised), IfThen(I = FCorner, ColText, ColAccent), S(2));
      Text(Rect(A.X - S(12), A.Y - S(12), A.X + S(12), A.Y + S(12)), (I + 1).ToString, 13,
        IfThen(I = FCorner, ColOnAccent, ColText), DT_CENTER, True);
    end
  else
  begin
    X := Width;
    Y := Height;
    Text(Rect(S(20), S(12), Round(X) - S(20), Round(Y / 3)), Tr('Lege links mit "Neu" einen Bereich an. ' +
      'Danach ziehst du hier seine vier Ecken.'), 14, ColDim, DT_WORDBREAK);
  end;
end;

procedure TCornerField.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Corner: Integer;
begin
  inherited;
  if CanFocus then
    SetFocus;
  if (Button <> mbLeft) or not FHas then
    Exit;
  Corner := CornerAt(X, Y);
  if (Corner < 0) and not Inside(X, Y) then
    Exit;
  FCorner := Corner;
  FDragging := True;
  FFrom := Point(X, Y);
  FStart := FCal;
  Invalidate;
  if Assigned(FOnPick) then
    FOnPick(Self);
end;

procedure TCornerField.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if FDragging then
    Shift_((X - FFrom.X) / Max(1, Width - 1), (Y - FFrom.Y) / Max(1, Height - 1));
end;

procedure TCornerField.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FDragging := False;
  inherited;
end;

procedure TCornerField.KeyDown(var Key: Word; Shift: TShiftState);
var
  Step, DX, DY: Double;
begin
  // Pfeiltasten für die Feinjustage, mit Umschalt noch zehnmal feiner
  Step := IfThen(ssShift in Shift, 0.0005, 0.005);
  DX := 0;
  DY := 0;
  case Key of
    VK_LEFT: DX := -Step;
    VK_RIGHT: DX := Step;
    VK_UP: DY := -Step;
    VK_DOWN: DY := Step;
  end;
  if FHas and ((DX <> 0) or (DY <> 0)) then
  begin
    Key := 0;
    FStart := FCal;
    Shift_(DX, DY);
  end
  else
    inherited;
end;

{ TCalibrationForm }

procedure TCalibrationForm.Build;
begin
  Setup(Tr('Bewegung kalibrieren'), 912, 540);
  AddLabel(Self, Tr('Gerät'), 16, 12, 200);
  FDevice := TComboBox.Create(Self);
  FDevice.Parent := Self;
  FDevice.Style := csDropDownList;
  FDevice.SetBounds(16, 32, 224, 27);
  FDevice.StyleElements := [seBorder];
  FDevice.Color := ColBack;
  FDevice.OnChange := DeviceChange;
  AddLabel(Self, Tr('Bereiche (der markierte gilt)'), 16, 72, 224);
  FList := TPcdList.Create(Self);
  FList.Parent := Self;
  FList.SetBounds(16, 94, 224, 220);
  FList.BackColor := ColBack;
  FList.OnSelect := ListSelect;
  AddButton(Self, Tr('Neu'), IcAdd, 16, 322, 108, AddClick);
  FDeleteBtn := AddButton(Self, Tr('Löschen'), IcDelete, 132, 322, 108, DeleteClick);
  AddLabel(Self, Tr('Name'), 16, 366, 200);
  FName := AddEdit(Self, 16, 386, 224);
  FName.OnExit := NameExit;

  AddLabel(Self, Tr('Ecken ziehen: Der Scheinwerfer fährt mit'), 260, 12, 380);
  FField := TCornerField.Create(Self);
  FField.Parent := Self;
  FField.SetBounds(260, 32, 380, 380);
  FField.FOnMove := FieldMove;
  FField.FOnPick := FieldPick;
  FCornerLabel := AddLabel(Self, '', 260, 430, 150);
  AddLabel(Self, Tr('Pan %'), 416, 430, 44);
  FPan := AddEdit(Self, 460, 426, 66);
  FPan.OnExit := NumberExit;
  AddLabel(Self, Tr('Tilt %'), 536, 430, 40);
  FTilt := AddEdit(Self, 574, 426, 66);
  FTilt.OnExit := NumberExit;

  AddLabel(Self, Tr('Probefahrt im eingegrenzten Bereich'), 660, 12, 240);
  FPad := TPcdXYPad.Create(Self);
  FPad.Parent := Self;
  FPad.SetBounds(660, 32, 236, 236);
  FPad.OnMoveXY := PadMove;
  FLight := AddCheck(Self, Tr('Lampe dabei einschalten'), 660, 278, 236);
  FLight.Checked := True;
  FLight.OnClick := LightClick;
  FCopyBtn := AddButton(Self, Tr('Kopieren'), IcCopy, 660, 308, 114, CopyClick);
  FPasteBtn := AddButton(Self, Tr('Einfügen'), '', 782, 308, 114, PasteClick);
  FCopyBtn.Hint := Tr('Die vier Ecken merken, auch für ein anderes Gerät');
  FCopyBtn.ShowHint := True;
  FResetBtn := AddButton(Self, Tr('Ecken zurücksetzen'), '', 660, 348, 236, ResetClick);
  FNote := AddLabel(Self, '', 660, 392, 236);
  FNote.WordWrap := True;
  FNote.Height := 84;
  AddBarButton(Tr('Übernehmen'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
end;

procedure TCalibrationForm.Load(AController: TController; const Fixtures: TArray<TFixture>);
var
  F: TFixture;
  E: TDeviceEntry;
begin
  FController := AController;
  for F in Fixtures do
  begin
    E.Id := F.Id;
    E.List := Copy(F.Calibrations);
    E.Active := F.Calibration;
    FEntries := FEntries + [E];
    FDevice.Items.Add(F.Name);
  end;
  FDevice.ItemIndex := 0;
  FPosition := PointF(0.5, 0.5);
  if FController.Engine.Kernel.Blackout then
    FNote.Caption := Tr('Blackout ist eingeschaltet, deshalb bleibt das Gerät dunkel.')
  else if FController.Engine.Kernel.GrandMaster < 0.05 then
    FNote.Caption := Tr('Die Gesamthelligkeit steht auf null, deshalb bleibt das Gerät dunkel.')
  else if FController.Engine.Project.Outputs.Count = 0 then
    FNote.Caption := Tr('Es ist noch kein DMX-Ausgang eingerichtet.')
  else
    FNote.Caption := Tr('Pfeiltasten verschieben die markierte Ecke ganz fein, mit Umschalt noch feiner. ' +
      'Im Viereck ziehen verschiebt alle Ecken.');
  ShowList;
  ShowSlot;
end;

function TCalibrationForm.Slot: Integer;
begin
  Result := FEntries[FIndex].Active;
end;

procedure TCalibrationForm.Aim(Pan, Tilt: Double);
var
  F: TFixture;
begin
  FPosition := PointF(Pan, Tilt);
  FField.ShowDot(Pan, Tilt);
  F := FController.Engine.Project.FindFixture(FEntries[FIndex].Id);
  if F <> nil then
    FController.AimFixture(F, Pan, Tilt, FLight.Checked);
end;

procedure TCalibrationForm.AimCorner;
var
  Pan, Tilt: Double;
begin
  if Slot < 0 then
    Aim(0.5, 0.5)
  else if FField.FCorner >= 0 then
    Aim(FField.FCal.Pan[FField.FCorner], FField.FCal.Tilt[FField.FCorner])
  else
  begin
    FField.FCal.Map(0.5, 0.5, Pan, Tilt);
    Aim(Pan, Tilt);
  end;
end;

procedure TCalibrationForm.Store(const Cal: TCalibration);
begin
  if Slot >= 0 then
    FEntries[FIndex].List[Slot] := Cal;
end;

procedure TCalibrationForm.ShowList;
var
  Items: TArray<TPcdItem>;
  P: TPcdItem;
  I: Integer;
begin
  P := Default(TPcdItem);
  P.Id := '-1';
  P.Title := Tr('Ohne Kalibrierung');
  P.Sub := Tr('ganzer Bewegungsbereich');
  Items := [P];
  for I := 0 to High(FEntries[FIndex].List) do
  begin
    P := Default(TPcdItem);
    P.Id := I.ToString;
    P.Title := FEntries[FIndex].List[I].Name;
    Items := Items + [P];
  end;
  FList.SetItems(Items);
  FList.SetSelection([Slot.ToString], True);
end;

procedure TCalibrationForm.ShowSlot;
var
  Has: Boolean;
  Cal: TCalibration;
begin
  Has := Slot >= 0;
  Cal := TCalibration.Create('');
  if Has then
    Cal := FEntries[FIndex].List[Slot];
  FField.FCorner := 0;
  FField.ShowCalibration(Has, Cal);
  FName.Text := Cal.Name;
  FName.Enabled := Has;
  FDeleteBtn.Enabled := Has;
  FCopyBtn.Enabled := Has;
  FPasteBtn.Enabled := Has and FHasCopy;
  FResetBtn.Enabled := Has;
  FPan.Enabled := Has;
  FTilt.Enabled := Has;
  FPad.ShowPosition(0, 0);
  if not Has then
    FPad.ShowPosition(0.5, 0.5);
  AimCorner;
  ShowNumbers;
end;

procedure TCalibrationForm.ShowNumbers;
begin
  FUpdating := True;
  try
    if FField.FCorner >= 0 then
      FCornerLabel.Caption := Format(Tr('Ecke %d: %s'), [FField.FCorner + 1, Tr(CornerNames[FField.FCorner])])
    else
      FCornerLabel.Caption := Tr('Mitte des Vierecks');
    if Slot < 0 then
      FCornerLabel.Caption := '';
    FPan.Text := FormatFloat('0.00', FPosition.X * 100);
    FTilt.Text := FormatFloat('0.00', FPosition.Y * 100);
  finally
    FUpdating := False;
  end;
end;

procedure TCalibrationForm.DeviceChange(Sender: TObject);
begin
  FIndex := Max(0, FDevice.ItemIndex);
  ShowList;
  ShowSlot;
end;

procedure TCalibrationForm.ListSelect(Sender: TObject);
begin
  FEntries[FIndex].Active := StrToIntDef(FList.SelectedId, -1);
  ShowSlot;
end;

procedure TCalibrationForm.AddClick(Sender: TObject);
var
  C: TCalibration;
begin
  C := TCalibration.Create(Format(Tr('Bereich %d'), [Length(FEntries[FIndex].List) + 1]));
  FEntries[FIndex].List := FEntries[FIndex].List + [C];
  FEntries[FIndex].Active := High(FEntries[FIndex].List);
  ShowList;
  ShowSlot;
  if FField.CanFocus then
    FField.SetFocus;
end;

procedure TCalibrationForm.DeleteClick(Sender: TObject);
begin
  if Slot < 0 then
    Exit;
  Delete(FEntries[FIndex].List, Slot, 1);
  FEntries[FIndex].Active := Min(Slot, High(FEntries[FIndex].List));
  ShowList;
  ShowSlot;
end;

procedure TCalibrationForm.NameExit(Sender: TObject);
begin
  if (Slot < 0) or (Trim(FName.Text) = '') then
    Exit;
  FField.FCal.Name := Trim(FName.Text);
  Store(FField.FCal);
  ShowList;
end;

procedure TCalibrationForm.NumberExit(Sender: TObject);
var
  V: Double;
  Cal: TCalibration;
  I: Integer;
begin
  if FUpdating or (Slot < 0) or not TEdit(Sender).Modified then
    Exit;
  I := FField.FCorner;
  if (I >= 0) and TryStrToFloat(string(Trim(TEdit(Sender).Text)).Replace('.', ','), V, TFormatSettings.Create('de-DE')) and
    InRange(V, 0, 100) then
  begin
    Cal := FField.FCal;
    if Sender = FPan then
      Cal.Pan[I] := V / 100
    else
      Cal.Tilt[I] := V / 100;
    Store(Cal);
    FField.ShowCalibration(True, Cal);
    AimCorner;
  end
  else
    MessageBeep(MB_ICONWARNING);
  ShowNumbers;
end;

procedure TCalibrationForm.FieldMove(Sender: TObject);
begin
  Store(FField.FCal);
  AimCorner;
  ShowNumbers;
end;

procedure TCalibrationForm.FieldPick(Sender: TObject);
begin
  AimCorner;
  ShowNumbers;
end;

procedure TCalibrationForm.PadMove(Sender: TObject; X, Y: Double);
var
  Pan, Tilt: Double;
begin
  if Slot >= 0 then
    FField.FCal.Map(X, Y, Pan, Tilt)
  else
  begin
    Pan := X;
    Tilt := Y;
  end;
  Aim(Pan, Tilt);
end;

procedure TCalibrationForm.LightClick(Sender: TObject);
begin
  if FEntries <> nil then
    Aim(FPosition.X, FPosition.Y);
end;

procedure TCalibrationForm.CopyClick(Sender: TObject);
begin
  FCopy := FField.FCal;
  FHasCopy := True;
  FPasteBtn.Enabled := True;
end;

procedure TCalibrationForm.PasteClick(Sender: TObject);
var
  Cal: TCalibration;
begin
  Cal := FCopy;
  Cal.Name := FField.FCal.Name;
  Store(Cal);
  ShowSlot;
end;

procedure TCalibrationForm.ResetClick(Sender: TObject);
begin
  Store(TCalibration.Create(FField.FCal.Name));
  ShowSlot;
end;

procedure TCalibrationForm.Accept;
begin
  // Schaltflächen nehmen den Fokus nicht: Angefangene Eingaben zuerst übernehmen
  if ActiveControl is TEdit then
    ActiveControl := FField;
  inherited;
end;

procedure TCalibrationForm.KeyDown(var Key: Word; Shift: TShiftState);
begin
  // Enter in einem Eingabefeld übernimmt nur dessen Wert
  if (Key = VK_RETURN) and (ActiveControl is TEdit) then
  begin
    Key := 0;
    ActiveControl := FField;
  end;
  inherited;
end;

procedure TCalibrationForm.Apply;
var
  E: TDeviceEntry;
  F: TFixture;
begin
  FController.BeginEdit(Tr('Bewegung kalibrieren'));
  for E in FEntries do
  begin
    F := FController.Engine.Project.FindFixture(E.Id);
    if F = nil then
      Continue;
    F.Calibrations := E.List;
    F.Calibration := E.Active;
  end;
  FController.EndEdit;
end;

procedure ShowCalibration(Controller: TController; const FixtureIds: TArray<string>);
var
  D: TCalibrationForm;
  List, All: TArray<TFixture>;
  F: TFixture;
  Id: string;
  Ok: Boolean;
begin
  for F in Controller.Engine.Project.Fixtures do
    if F.CanCalibrate then
    begin
      All := All + [F];
      for Id in FixtureIds do
        if F.Id = Id then
          List := List + [F];
    end;
  if List = nil then
    List := All;
  if List = nil then
    raise EPCDError.Create(Tr('Das Projekt enthält keinen Scheinwerfer mit Pan und Tilt.'));
  D := TCalibrationForm.Create(Screen.ActiveCustomForm);
  try
    try
      D.Load(Controller, List);
      Ok := D.ShowModal = mrOk;
    finally
      Controller.EndAim; // das Gerät fährt dorthin zurück, wo es vorher war
    end;
    if Ok then
      D.Apply;
  finally
    D.Free;
  end;
end;

end.
