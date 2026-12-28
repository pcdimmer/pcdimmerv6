unit App.Calibration;

{ Kalibrierung von Bewegtscheinwerfern: Vier Ecken grenzen den Bewegungsbereich ein.
  Ein fünfter Punkt in der Mitte gleicht die Wölbung dazwischen aus.
  Während des Einstellens fährt der echte Scheinwerfer jede Bewegung sofort mit. }

interface

uses
  System.Classes, App.Controller;

/// Ab der ersten der genannten Geräte; leer = alle Bewegtscheinwerfer des Projekts
procedure ShowCalibration(Controller: TController; const FixtureIds: TArray<string>);

implementation

uses
  PCD.Lang, Winapi.Windows, System.SysUtils, System.Types, System.UITypes, System.Math, System.StrUtils, Vcl.Controls,
  Vcl.Graphics, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, PCD.Types, PCD.Project, PCD.Aim, App.Controls, App.Dialogs, App.Theme;

const
  CornerNames: array [0 .. 3] of string = ('oben links', 'oben rechts', 'unten rechts', 'unten links');
  FloorNames: array [0 .. 3] of string = ('hinten links', 'hinten rechts', 'vorne rechts', 'vorne links');
  Center = 4; // der fünfte Punkt
  SecondItem = -3; // Zeile der Zusatzpunkte in der Liste

type
  /// Zeigt den ganzen Bewegungsbereich des Geräts mit dem kalibrierten Viereck
  TCornerField = class(TPcdControl)
  private
    FCal: TCalibration;
    FHas: Boolean;
    FCorner: Integer; // 0..3 = Ecke, 4 = Mitte, -1 = das ganze Viereck wird verschoben
    FLast: Integer;   // letzter einstellbarer Punkt
    FDragging: Boolean;
    FFrom: TPoint;
    FStart: TCalibration;
    FDot: TPointF;
    FOnMove, FOnPick: TNotifyEvent;
    function ToView(Pan, Tilt: Double): TPoint;
    function PointOf(Index: Integer): TPoint;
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
    Active: Integer; // Index, NoArea oder StageAreaIndex
    Stage: TCalibration;
    StageReady, Hanging: Boolean;
    /// Freiwillige Zusatzpunkte auf der anderen Fläche
    Second: TCalibration;
    SecondReady: Boolean;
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
    FExtra: TPcdSlider;
    FLight: TCheckBox;
    FNote, FCornerLabel, FTask: TLabel;
    FDeleteBtn, FCopyBtn, FPasteBtn, FResetBtn: TPcdButton;
    FCopy: TCalibration;
    FHasCopy, FUpdating: Boolean;
    FPosition: TPointF; // zuletzt angefahrene Stellung des Geräts
    FSecond: Boolean;   // die Zusatzpunkte sind zu sehen, nicht die Bühnenkalibrierung selbst
    FProbe: TFixture;   // das Gerät mit den noch nicht übernommenen Punkten
    FHelp: string;
    function Slot: Integer;
    function IsSecond: Boolean;
    procedure FillProbe;
    /// Bereich, so wie er nach dem Übernehmen gilt
    function PadArea: TCalibration;
    procedure Aim(Pan, Tilt: Double);
    procedure AimCorner;
    procedure Store(const Cal: TCalibration);
    function IsStage: Boolean;
    function Current: TCalibration;
    procedure ShowReach;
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
    procedure ExtraChange(Sender: TObject; Value: Double);
    procedure CopyClick(Sender: TObject);
    procedure PasteClick(Sender: TObject);
    procedure ResetClick(Sender: TObject);
  protected
    procedure Build; override;
    procedure Accept; override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    destructor Destroy; override;
    procedure Load(AController: TController; const Fixtures: TArray<TFixture>);
    procedure Apply;
  end;

{ TCornerField }

constructor TCornerField.Create(AOwner: TComponent);
begin
  inherited;
  TabStop := True;
  FWantsArrows := True;
  FLast := Center;
  FDot := PointF(0.5, 0.5);
end;

function TCornerField.ToView(Pan, Tilt: Double): TPoint;
begin
  Result := Point(Round(Pan * (Width - 1)), Round(Tilt * (Height - 1)));
end;

function TCornerField.PointOf(Index: Integer): TPoint;
var
  Pan, Tilt: Double;
begin
  if Index < Center then
    Exit(ToView(FCal.Pan[Index], FCal.Tilt[Index]));
  FCal.Map(0.5, 0.5, Pan, Tilt);
  Result := ToView(Pan, Tilt);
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
  for I := 0 to FLast do
  begin
    D := PointOf(I).Distance(Point(X, Y));
    // Liegen Punkte übereinander, bleibt die markierte greifbar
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
  if FCorner = Center then
    FCal.SetCenter(FStart, DX, DY)
  else if FCorner >= 0 then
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
    N: Integer;
    L: array [0 .. 16] of TPoint;
  begin
    // Mit verschobener Mitte sind die Linien gebogen
    for N := 0 to High(L) do
    begin
      FCal.Map(X1 + (X2 - X1) * N / High(L), Y1 + (Y2 - Y1) * N / High(L), Pan, Tilt);
      L[N] := ToView(Pan, Tilt);
    end;
    Canvas.Polyline(L);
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
    for I := 0 to FLast do
    begin
      A := PointOf(I);
      FillCircle(Canvas, Rect(A.X - S(12), A.Y - S(12), A.X + S(12), A.Y + S(12)),
        IfThen(I = FCorner, ColAccent, ColRaised), IfThen(I = FCorner, ColText, ColAccent), S(2));
      Text(Rect(A.X - S(12), A.Y - S(12), A.X + S(12), A.Y + S(12)), (I + 1).ToString, 13,
        IfThen(I = FCorner, ColOnAccent, ColText), DT_CENTER, True);
    end
  else
  begin
    X := Width;
    Y := Height;
    Text(Rect(S(20), S(12), Round(X) - S(20), Round(Y / 2)), Tr('Wähle links "Bühnenkalibrierung", dann ziehst du hier die ' +
      'fünf Punkte der Bühne. Mit "Neu" entsteht ein eigener Bereich, zum Beispiel für eine Wand.'), 14, ColDim, DT_WORDBREAK);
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
  Setup(Tr('Bewegung kalibrieren'), 912, 590);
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

  AddLabel(Self, Tr('Punkte ziehen: Der Scheinwerfer fährt mit'), 260, 12, 380);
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
  FExtra := TPcdSlider.Create(Self);
  FExtra.Parent := Self;
  FExtra.Caption := Tr('Über die Ecken hinaus');
  FExtra.SetBounds(260, 464, 380, 46);
  FExtra.Active := True;
  FExtra.Hint := Tr('So weit darf der Scheinwerfer über die Ecken hinausfahren, zum Beispiel auf Wände. 0 % heißt: gar nicht');
  FExtra.ShowHint := True;
  FExtra.OnChange := ExtraChange;
  FExtra.OnFormat := function(V: Double): string
    begin
      Result := Round(V * MaxExtra * 100).ToString + ' %';
    end;
  FTask := AddLabel(Self, '', 16, 428, 224);
  FTask.WordWrap := True;
  FTask.AutoSize := False;
  FTask.Height := 90;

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
  FCopyBtn.Hint := Tr('Die fünf Punkte merken, auch für ein anderes Gerät');
  FCopyBtn.ShowHint := True;
  FResetBtn := AddButton(Self, Tr('Punkte zurücksetzen'), '', 660, 348, 236, ResetClick);
  FNote := AddLabel(Self, '', 660, 392, 236);
  FNote.WordWrap := True;
  FNote.Height := 118;
  AddBarButton(Tr('Übernehmen'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
end;

destructor TCalibrationForm.Destroy;
begin
  FProbe.Free;
  inherited;
end;

procedure TCalibrationForm.FillProbe;
var
  F: TFixture;
begin
  if FProbe = nil then
    FProbe := TFixture.Create;
  F := FController.Engine.Project.FindFixture(FEntries[FIndex].Id);
  if F = nil then
    Exit;
  FProbe.FixtureType := F.FixtureType;
  FProbe.X := F.X;
  FProbe.Y := F.Y;
  FProbe.Z := F.Z;
  FProbe.Rotation := F.Rotation;
  FProbe.PanRange := F.PanRange;
  FProbe.TiltRange := F.TiltRange;
  FProbe.StageArea := FEntries[FIndex].Stage;
  FProbe.StageReady := True;
  FProbe.SecondArea := FEntries[FIndex].Second;
  FProbe.SecondReady := FEntries[FIndex].SecondReady;
  FProbe.Calibration := StageAreaIndex;
end;

function TCalibrationForm.PadArea: TCalibration;
begin
  Result := FField.FCal;
  if IsStage and not IsSecond then
  begin
    FillProbe;
    if FProbe.FixtureType <> nil then
      CurrentArea(FController.Engine.Project, FProbe, Result);
  end;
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
    E.StageReady := F.StageReady;
    E.Hanging := F.Hanging;
    E.Stage := F.StageArea;
    if not F.StageReady then
      E.Stage := EstimateStageArea(FController.Engine.Project, F);
    E.Second := F.SecondArea;
    E.SecondReady := F.SecondReady;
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
    FNote.Caption := Tr('Pfeiltasten verschieben den markierten Punkt ganz fein, mit Umschalt noch feiner. ' +
      'Im Viereck ziehen verschiebt alles.');
  FHelp := FNote.Caption;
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
  if Slot = NoArea then
    Aim(0.5, 0.5)
  else if InRange(FField.FCorner, 0, 3) then
    Aim(FField.FCal.Pan[FField.FCorner], FField.FCal.Tilt[FField.FCorner])
  else
  begin
    FField.FCal.Map(0.5, 0.5, Pan, Tilt);
    Aim(Pan, Tilt);
  end;
end;

function TCalibrationForm.IsSecond: Boolean;
begin
  Result := FSecond and IsStage;
end;

procedure TCalibrationForm.Store(const Cal: TCalibration);
begin
  if IsSecond then
  begin
    FEntries[FIndex].Second := Cal;
    if not FEntries[FIndex].SecondReady then
    begin
      FEntries[FIndex].SecondReady := True;
      ShowList;
    end;
  end
  else if Slot >= 0 then
    FEntries[FIndex].List[Slot] := Cal
  else if IsStage then
  begin
    FEntries[FIndex].Stage := Cal;
    if not FEntries[FIndex].StageReady then
    begin
      FEntries[FIndex].StageReady := True;
      ShowList;
    end;
  end;
end;

function TCalibrationForm.IsStage: Boolean;
begin
  Result := Slot = StageAreaIndex;
end;

function TCalibrationForm.Current: TCalibration;
begin
  if IsSecond then
    Result := FEntries[FIndex].Second
  else if IsStage then
    Result := FEntries[FIndex].Stage
  else if Slot >= 0 then
    Result := FEntries[FIndex].List[Slot]
  else
    Result := TCalibration.Whole;
end;

procedure TCalibrationForm.ShowReach;
var
  Text: string;
begin
  FPad.ShowReach([PadArea]);
  Text := FHelp;
  if IsStage then
  begin
    FillProbe;
    if not AimModel(FController.Engine.Project, FProbe).Measured then
      Text := Tr('Die Punkte passen noch nicht zusammen. Stimmen sie am Gerät, dann Lage und Höhe des Geräts und die Bühnenmaße prüfen.')
    else if IsSecond and (FField.FLast < Center) then
      Text := Tr('Nur die vier Ecken: Das Gerät ist fast so hoch wie diese Fläche, die Mitte wäre nicht zu treffen.');
  end;
  if FNote.Caption <> Text then
  begin
    FNote.Caption := Text;
    FNote.Font.Color := IfThen(Text = FHelp, ColDim, ColText);
  end;
end;

procedure TCalibrationForm.ExtraChange(Sender: TObject; Value: Double);
begin
  if FUpdating or (Slot = NoArea) then
    Exit;
  FField.FCal.Extra := Value * MaxExtra;
  Store(FField.FCal);
  ShowReach;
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
  P.Id := IntToStr(StageAreaIndex);
  P.Title := Tr('Bühnenkalibrierung');
  if not FEntries[FIndex].StageReady then
    P.Sub := Tr('noch nicht eingestellt')
  else if FEntries[FIndex].Hanging then
    P.Sub := Tr('auf den Bühnenboden')
  else
    P.Sub := Tr('auf die Bühnendecke');
  Items := Items + [P];
  P.Id := IntToStr(SecondItem);
  P.Title := '  +  ' + Tr('Zusatzpunkte');
  if FEntries[FIndex].Hanging then
    P.Sub := Tr('auf die Bühnendecke')
  else
    P.Sub := Tr('auf den Bühnenboden');
  if not FEntries[FIndex].SecondReady then
    P.Sub := Tr('freiwillig, trifft genauer');
  Items := Items + [P];
  for I := 0 to High(FEntries[FIndex].List) do
  begin
    P := Default(TPcdItem);
    P.Id := I.ToString;
    P.Title := FEntries[FIndex].List[I].Name;
    Items := Items + [P];
  end;
  FList.SetItems(Items);
  FList.SetSelection([IfThen(IsSecond, SecondItem, Slot).ToString], True);
end;

procedure TCalibrationForm.ShowSlot;
var
  Has: Boolean;
  Cal: TCalibration;
begin
  Has := Slot <> NoArea;
  FField.FLast := Center;
  if IsSecond then
  begin
    FillProbe;
    if not FEntries[FIndex].SecondReady then
      FEntries[FIndex].Second := EstimateSecondArea(FController.Engine.Project, FProbe);
    if not SecondHasCenter(FController.Engine.Project, FProbe) then
      FField.FLast := Center - 1;
  end;
  Cal := Current;
  FField.FCorner := 0;
  FField.ShowCalibration(Has, Cal);
  FName.Text := IfThen(IsSecond, Tr('Zusatzpunkte'), IfThen(IsStage, Tr('Bühnenkalibrierung'), Cal.Name));
  FName.Enabled := Slot >= 0;
  FDeleteBtn.Enabled := Slot >= 0;
  FCopyBtn.Enabled := Has;
  FPasteBtn.Enabled := Has and FHasCopy;
  FResetBtn.Enabled := Has;
  FExtra.Visible := Has and not IsSecond;
  FUpdating := True;
  FExtra.Value := Cal.Extra / MaxExtra;
  FUpdating := False;
  if IsSecond and FEntries[FIndex].Hanging then
    FTask.Caption := Tr('Freiwillig: dieselben Punkte noch einmal an der Bühnendecke einstellen. Damit trifft das Gerät ' +
      'auch Wände und Publikum genauer.')
  else if IsSecond then
    FTask.Caption := Tr('Freiwillig: dieselben Punkte noch einmal am Bühnenboden einstellen. Damit trifft das Gerät ' +
      'auch Wände und Publikum genauer.')
  else if IsStage and FEntries[FIndex].Hanging then
    FTask.Caption := Tr('Der Scheinwerfer hängt: Lichtkegel nacheinander auf die vier Ecken des Bühnenbodens und dessen Mitte stellen, ' +
      'vom Publikum aus gesehen.')
  else if IsStage then
    FTask.Caption := Tr('Der Scheinwerfer steht: Lichtkegel nacheinander auf die vier Ecken der Bühnendecke und deren Mitte stellen, ' +
      'vom Publikum aus gesehen.')
  else
    FTask.Caption := '';
  ShowReach;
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
    if FField.FCorner = Center then
      FCornerLabel.Caption := Format(Tr('Punkt %d: %s'), [Center + 1, Tr('Mitte')])
    else if FField.FCorner >= 0 then
      FCornerLabel.Caption := Format(Tr('Punkt %d: %s'), [FField.FCorner + 1,
        IfThen(IsStage, Tr(FloorNames[FField.FCorner]), Tr(CornerNames[FField.FCorner]))])
    else
      FCornerLabel.Caption := Tr('Mitte des Vierecks');
    if Slot = NoArea then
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
var
  Item: Integer;
begin
  Item := StrToIntDef(FList.SelectedId, NoArea);
  FSecond := Item = SecondItem;
  if FSecond then
    Item := StageAreaIndex; // sie gehören zur Bühnenkalibrierung
  FEntries[FIndex].Active := Item;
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
  if FUpdating or (Slot = NoArea) or not TEdit(Sender).Modified then
    Exit;
  I := FField.FCorner;
  if (I >= 0) and TryStrToFloat(string(Trim(TEdit(Sender).Text)).Replace('.', ','), V, TFormatSettings.Create('de-DE')) and
    InRange(V, 0, 100) then
  begin
    Cal := FField.FCal;
    if I = Center then
    begin
      if Sender = FPan then
        Cal.SetCenter(Cal, V / 100 - FPosition.X, 0)
      else
        Cal.SetCenter(Cal, 0, V / 100 - FPosition.Y);
    end
    else if Sender = FPan then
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
  ShowReach;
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
  if Slot <> NoArea then
    PadArea.Map(X, Y, Pan, Tilt)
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
  Cal.Extra := FField.FCal.Extra;
  Store(Cal);
  ShowSlot;
end;

procedure TCalibrationForm.ResetClick(Sender: TObject);
var
  Cal: TCalibration;
  F: TFixture;
begin
  if IsSecond then
  begin
    FEntries[FIndex].SecondReady := False; // ShowSlot berechnet den Vorschlag neu
    ShowList;
    ShowSlot;
    Exit;
  end;
  Cal := TCalibration.Create(FField.FCal.Name);
  F := FController.Engine.Project.FindFixture(FEntries[FIndex].Id);
  if IsStage and (F <> nil) then
    Cal := EstimateStageArea(FController.Engine.Project, F);
  Cal.Extra := FField.FCal.Extra;
  Store(Cal);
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
    // Wer die geschätzten Punkte so übernimmt, ist mit ihnen zufrieden
    F.StageReady := E.StageReady or (E.Active = StageAreaIndex);
    if F.StageReady then
      F.StageArea := E.Stage;
    F.SecondReady := F.StageReady and E.SecondReady;
    if F.SecondReady then
      F.SecondArea := E.Second;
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
