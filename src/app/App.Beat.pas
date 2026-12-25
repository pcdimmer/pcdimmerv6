unit App.Beat;

{ Fenster zum Einstellen des Takts von der Soundkarte }

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Types, System.UITypes, Vcl.Controls, Vcl.Graphics,
  Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, PCD.Items, PCD.Beat, App.Controls, App.Controller, App.Dialogs;

type
  /// Zeigt, welche Töne gerade zu hören sind, und den ausgewerteten Bereich
  TBeatView = class(TPcdControl)
  private
    FBars: TArray<Single>;
    FGrab: Integer; // 0 = nichts, 1 = untere Grenze, 2 = obere Grenze, 3 = ganzer Bereich
    FGrabX: Integer;
    function ToX(Hz: Double): Integer;
    function ToHz(X: Integer): Double;
    function GrabAt(X: Integer): Integer;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    LowHz, HighHz: Double;
    Flash: Boolean;
    OnChange: TNotifyEvent;
    procedure Advance(Listener: TBeatListener);
  end;

procedure ShowBeatSettings(Controller: TController);
/// Was der Toneingang gerade meldet: Fehler, "kein Ton" oder das Tempo
function BeatStatus(Controller: TController; out Good: Boolean): string;

implementation

uses
  PCD.Lang, System.Math, System.StrUtils, PCD.Wasapi, App.Theme;

const
  LowEnd = 20;
  HighEnd = 10000;
  BarCount = 60;

function BeatStatus(Controller: TController; out Good: Boolean): string;
var
  L: TBeatListener;
begin
  Good := False;
  L := Controller.Engine.Listener;
  if L = nil then
    Exit('');
  Result := L.Error;
  if Result <> '' then
    Exit;
  if not L.HasSignal then
    Exit(Tr('kein Ton'));
  Good := True;
  Result := Format(Tr('%.0f BPM'), [Controller.Engine.Kernel.Bpm]);
end;

{ TBeatView }

function TBeatView.ToX(Hz: Double): Integer;
begin
  Result := Round(Ln(Hz / LowEnd) / Ln(HighEnd / LowEnd) * Width);
end;

function TBeatView.ToHz(X: Integer): Double;
begin
  Result := LowEnd * Power(HighEnd / LowEnd, EnsureRange(X / Max(1, Width), 0, 1));
end;

procedure TBeatView.Advance(Listener: TBeatListener);
var
  Now: TArray<Single>;
  I: Integer;
begin
  if Listener <> nil then
    Now := Listener.Spectrum(BarCount, LowEnd, HighEnd)
  else
    SetLength(Now, BarCount);
  if FBars = nil then
    SetLength(FBars, BarCount);
  for I := 0 to BarCount - 1 do
    FBars[I] := Max(Now[I], FBars[I] - 0.03); // fällt ruhig ab
  Invalidate;
end;

procedure TBeatView.Paint;
const
  Marks: array [0 .. 7] of Integer = (50, 100, 200, 500, 1000, 2000, 5000, 0);
var
  I, X, X2, Floor: Integer;
  B: TBitmap;
  R: TRect;
  Inside: Boolean;
  Hz: Double;
begin
  B := TBitmap.Create;
  try
    B.SetSize(Width, Height);
    B.Canvas.Brush.Color := ColBack;
    B.Canvas.FillRect(ClientRect);
    Floor := Height - S(20);
    B.Canvas.Brush.Color := Blend(ColBack, ColAccent, IfThen(Flash, 40, 15) / 100);
    B.Canvas.FillRect(Rect(ToX(LowHz), 0, ToX(HighHz), Floor));
    for I := 0 to High(FBars) do
    begin
      X := MulDiv(I, Width, BarCount);
      X2 := MulDiv(I + 1, Width, BarCount) - S(2);
      Hz := ToHz((X + X2) div 2);
      Inside := (Hz >= LowHz) and (Hz <= HighHz);
      B.Canvas.Brush.Color := IfThen(Inside, ColAccent, ColDim);
      B.Canvas.FillRect(Rect(X + S(1), Floor - Round(FBars[I] * (Floor - S(8))) - S(1), X2, Floor));
    end;
    B.Canvas.Brush.Color := ColText;
    for X in [ToX(LowHz), ToX(HighHz)] do
    begin
      B.Canvas.FillRect(Rect(X - S(1), 0, X + S(1), Floor));
      B.Canvas.FillRect(Rect(X - S(4), Floor div 2 - S(14), X + S(4), Floor div 2 + S(14)));
    end;
    Canvas.Draw(0, 0, B);
  finally
    B.Free;
  end;
  for I := 0 to High(Marks) - 1 do
  begin
    X := ToX(Marks[I]);
    R := Rect(X - S(30), Floor, X + S(30), Height);
    Text(R, IfThen(Marks[I] >= 1000, (Marks[I] div 1000).ToString + ' kHz', Marks[I].ToString + ' Hz'), 11, ColDim, DT_CENTER);
  end;
end;

function TBeatView.GrabAt(X: Integer): Integer;
var
  A, B: Integer;
begin
  A := Abs(X - ToX(LowHz));
  B := Abs(X - ToX(HighHz));
  if Min(A, B) <= S(12) then
    Result := IfThen(A < B, 1, 2)
  else if (X > ToX(LowHz)) and (X < ToX(HighHz)) then
    Result := 3
  else
    Result := IfThen(A < B, 1, 2);
end;

procedure TBeatView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if Button <> mbLeft then
    Exit;
  FGrab := GrabAt(X);
  FGrabX := X;
  MouseMove(Shift, X, Y);
end;

procedure TBeatView.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  F: Double;
begin
  inherited;
  if FGrab = 0 then
  begin
    Cursor := IfThen(GrabAt(X) = 3, crSizeAll, crSizeWE);
    Exit;
  end;
  case FGrab of
    1: LowHz := Min(ToHz(X), HighHz / 1.25);
    2: HighHz := Max(ToHz(X), LowHz * 1.25);
    3:
      begin
        F := EnsureRange(ToHz(X) / ToHz(FGrabX), LowEnd / LowHz, HighEnd / HighHz);
        LowHz := LowHz * F;
        HighHz := HighHz * F;
        FGrabX := X;
      end;
  end;
  Invalidate;
  if Assigned(OnChange) then
    OnChange(Self);
end;

procedure TBeatView.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  FGrab := 0;
  inherited;
end;

{ Fenster }

type
  TBeatForm = class(TPcdDialog)
  private
    FDevice: TComboBox;
    FIds: TArray<string>;
    FView: TBeatView;
    FRange, FStatus: TLabel;
    FSense: TPcdSlider;
    FTimer: TTimer;
    procedure DeviceChange(Sender: TObject);
    procedure ViewChange(Sender: TObject);
    procedure SenseChange(Sender: TObject; Value: Double);
    procedure BassClick(Sender: TObject);
    procedure Tick(Sender: TObject);
    procedure ShowValues;
  protected
    procedure Build; override;
  public
    class var Controller: TController;
  end;

procedure TBeatForm.Build;
var
  D: TAudioDevice;

  procedure Add(const Id, Name: string);
  begin
    FIds := FIds + [Id];
    FDevice.Items.Add(Name);
    if SameText(Id, Controller.Engine.BeatDevice) then
      FDevice.ItemIndex := High(FIds);
  end;

begin
  Setup(Tr('Takt von der Soundkarte'), 560, 450);
  AddLabel(Self, Tr('Eingang'), 20, 14, 300);
  FDevice := TComboBox.Create(Self);
  FDevice.Parent := Self;
  FDevice.Style := csDropDownList;
  FDevice.SetBounds(20, 34, 520, 27);
  FDevice.StyleElements := [seBorder];
  FDevice.Color := ColBack;
  FDevice.DropDownCount := 16;
  Add('', Tr('Mikrofon oder Eingang: Standardgerät von Windows'));
  Add(LoopPrefix, Tr('Musik von diesem PC mithören: Standardgerät von Windows'));
  for D in AudioDevices(True) do
    Add(D.Id, Tr('Eingang: ') + D.Name);
  for D in AudioDevices do
    Add(LoopPrefix + D.Id, Tr('Mithören: ') + D.Name);
  if FDevice.ItemIndex < 0 then
    Add(Controller.Engine.BeatDevice, Tr('Eingang ist nicht angeschlossen'));
  FDevice.OnChange := DeviceChange;

  FRange := AddLabel(Self, '', 20, 80, 360);
  AddButton(Self, Tr('Bassschläge'), '', 410, 70, 130, BassClick);
  FView := TBeatView.Create(Self);
  FView.Parent := Self;
  FView.SetBounds(20, 110, 520, 160);
  FView.BackColor := ColPanel;
  FView.OnChange := ViewChange;
  FSense := TPcdSlider.Create(Self);
  FSense.Parent := Self;
  FSense.Caption := Tr('Empfindlichkeit');
  FSense.SetBounds(16, 280, 528, 46);
  FSense.Active := True;
  FSense.OnChange := SenseChange;
  FStatus := AddLabel(Self, '', 20, 340, 520, False);
  FStatus.WordWrap := True;
  FStatus.Height := 48;
  AddBarButton(Tr('Schließen'), mrCancel, bsPrimary);
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 33;
  FTimer.OnTimer := Tick;
  ShowValues;
end;

procedure TBeatForm.ShowValues;
var
  B: TBeatSettings;
begin
  B := Controller.Engine.Project.Beat;
  FView.LowHz := B.LowHz;
  FView.HighHz := B.HighHz;
  FRange.Caption := Format(Tr('Ausgewerteter Bereich: %.0f bis %.0f Hz (Grenzen ziehen)'), [B.LowHz, B.HighHz]);
  if not FSense.IsDragging then
    FSense.Value := B.Sensitivity;
end;

procedure TBeatForm.DeviceChange(Sender: TObject);
begin
  Controller.Engine.BeatDevice := FIds[FDevice.ItemIndex];
end;

procedure TBeatForm.ViewChange(Sender: TObject);
var
  B: TBeatSettings;
begin
  B := Controller.Engine.Project.Beat;
  B.LowHz := Round(FView.LowHz);
  B.HighHz := Round(FView.HighHz);
  Controller.SetBeat(B, 'range');
  B := Controller.Engine.Project.Beat;
  FRange.Caption := Format(Tr('Ausgewerteter Bereich: %.0f bis %.0f Hz (Grenzen ziehen)'), [B.LowHz, B.HighHz]);
end;

procedure TBeatForm.SenseChange(Sender: TObject; Value: Double);
var
  B: TBeatSettings;
begin
  B := Controller.Engine.Project.Beat;
  B.Sensitivity := Value;
  Controller.SetBeat(B, 'sense');
end;

procedure TBeatForm.BassClick(Sender: TObject);
var
  B: TBeatSettings;
begin
  B := TBeatSettings.Default;
  B.Source := Controller.Engine.Project.Beat.Source;
  Controller.SetBeat(B);
  ShowValues;
end;

procedure TBeatForm.Tick(Sender: TObject);
var
  Good: Boolean;
  Text: string;
begin
  FView.Flash := Frac(Controller.Engine.Kernel.Beat) < 0.25;
  FView.Advance(Controller.Engine.Listener);
  Text := BeatStatus(Controller, Good);
  if Good then
    Text := Format(Tr('Erkannt: %s. Der markierte Bereich leuchtet bei jedem Schlag auf.'), [Text])
  else if (Controller.Engine.Listener <> nil) and (Controller.Engine.Listener.Error = '') then
    Text := Tr('Am gewählten Eingang ist kein Ton zu hören. Bis Musik kommt, bleibt der Takt stehen.');
  FStatus.Font.Color := IfThen(Good, ColText, ColWarn);
  if FStatus.Caption <> Text then
    FStatus.Caption := Text;
end;

procedure ShowBeatSettings(Controller: TController);
var
  F: TBeatForm;
begin
  TBeatForm.Controller := Controller;
  F := TBeatForm.Create(Screen.ActiveCustomForm);
  try
    F.ShowModal;
  finally
    F.Free;
  end;
end;

end.
