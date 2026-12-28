unit App.BeamDialog;

{ Erweiterte Angaben zum Strahl: Richtung fest montierter Scheinwerfer, Öffnungswinkel und
  Drehbereich von Bewegtscheinwerfern. Nur für 3D-Ansicht und KI-Programme, am Licht ändert
  sich dadurch nichts. }

interface

uses
  App.Controller;

/// Bearbeitet die ausgewählten Geräte
procedure EditBeams(Controller: TController);

implementation

uses
  PCD.Lang, System.SysUtils, System.Classes, System.Math, System.UITypes, Vcl.Controls, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls,
  PCD.Types, PCD.Project, PCD.Aim, App.Controls, App.Dialogs, App.Theme;

type
  TBeamForm = class(TPcdDialog)
  private
    FAuto: TCheckBox;
    FTilt, FTurn, FAngle, FPan, FTiltRange: TEdit;
    FPresets: array [0 .. 3] of TPcdButton;
    FError: TLabel;
    procedure AutoClick(Sender: TObject);
    procedure PresetClick(Sender: TObject);
  protected
    procedure Build; override;
    procedure Accept; override;
  public
    Tilt, Turn, Angle, PanRange, TiltRange: Double;
    procedure Load(Project: TProject; const Fixtures: TArray<TFixture>);
    procedure Apply(const Fixtures: TArray<TFixture>);
  end;

const
  PresetNames: array [0 .. 3] of string = ('nach unten', 'zum Publikum', 'zur Rückwand', 'nach oben');
  PresetTilt: array [0 .. 3] of Double = (0, 45, 45, 180);
  PresetTurn: array [0 .. 3] of Double = (0, 0, 180, 0);

procedure TBeamForm.Build;
var
  I: Integer;
begin
  Setup(Tr('Strahl und Winkel'), 520, 400);
  with AddLabel(Self, Tr('Diese Angaben ändern kein Licht. Sie sagen der 3D-Ansicht und KI-Programmen, wohin ein Scheinwerfer strahlt.'),
    16, 12, 488) do
  begin
    WordWrap := True;
    Height := 40;
  end;
  AddLabel(Self, Tr('Scheinwerfer mit fester Richtung'), 16, 58, 480, False);
  FAuto := AddCheck(Self, Tr('Richtung automatisch nach der Aufgabe'), 16, 82, 488);
  FAuto.OnClick := AutoClick;
  AddLabel(Self, Tr('Neigung (°)'), 16, 112, 150);
  FTilt := AddEdit(Self, 16, 132, 110);
  FTilt.Hint := Tr('0 = senkrecht nach unten, 90 = waagerecht, 180 = senkrecht nach oben');
  FTilt.ShowHint := True;
  AddLabel(Self, Tr('Richtung (°)'), 176, 112, 150);
  FTurn := AddEdit(Self, 176, 132, 110);
  FTurn.Hint := Tr('0 = zum Publikum, 90 = nach rechts, 180 = nach hinten, 270 = nach links, vom Publikum aus gesehen');
  FTurn.ShowHint := True;
  for I := 0 to High(FPresets) do
  begin
    FPresets[I] := AddButton(Self, Tr(PresetNames[I]), '', 16 + I * 123, 172, 119, PresetClick);
    FPresets[I].Tag := I;
  end;
  AddLabel(Self, Tr('Bewegtscheinwerfer'), 16, 222, 480, False);
  AddLabel(Self, Tr('Drehbereich Pan (°)'), 16, 246, 150);
  FPan := AddEdit(Self, 16, 266, 110);
  AddLabel(Self, Tr('Drehbereich Tilt (°)'), 176, 246, 150);
  FTiltRange := AddEdit(Self, 176, 266, 110);
  AddLabel(Self, Tr('Öffnungswinkel (°)'), 336, 246, 168);
  FAngle := AddEdit(Self, 336, 266, 110);
  FAngle.Hint := Tr('Breite des Lichtkegels: enger Spot etwa 10, PAR etwa 25, Flächenlicht 60 und mehr');
  FAngle.ShowHint := True;
  FError := AddLabel(Self, '', 16, 308, 488);
  FError.Font.Color := ColWarn;
  AddBarButton(Tr('Übernehmen'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
end;

procedure TBeamForm.Load(Project: TProject; const Fixtures: TArray<TFixture>);
var
  F, Fixed, Head: TFixture;
  I: Integer;
  T, D: Double;
begin
  Fixed := nil;
  Head := nil;
  for F in Fixtures do
    if F.CanCalibrate then
    begin
      if Head = nil then
        Head := F;
    end
    else if Fixed = nil then
      Fixed := F;
  FAngle.Text := FormatFloat('0.#', Fixtures[0].BeamAngle);
  FPan.Enabled := Head <> nil;
  FTiltRange.Enabled := Head <> nil;
  if Head <> nil then
  begin
    FPan.Text := FormatFloat('0.#', Head.PanRange);
    FTiltRange.Text := FormatFloat('0.#', Head.TiltRange);
  end;
  FAuto.Enabled := Fixed <> nil;
  for I := 0 to High(FPresets) do
    FPresets[I].Enabled := Fixed <> nil;
  if Fixed <> nil then
  begin
    FixedAngles(Project, Fixed, T, D);
    FTilt.Text := FormatFloat('0.#', T);
    FTurn.Text := FormatFloat('0.#', D - 360 * Floor(D / 360));
    FAuto.Checked := not Fixed.Aimed;
  end;
  AutoClick(nil);
end;

procedure TBeamForm.AutoClick(Sender: TObject);
begin
  FTilt.Enabled := FAuto.Enabled and not FAuto.Checked;
  FTurn.Enabled := FTilt.Enabled;
end;

procedure TBeamForm.PresetClick(Sender: TObject);
begin
  FAuto.Checked := False;
  AutoClick(nil);
  FTilt.Text := FormatFloat('0.#', PresetTilt[TControl(Sender).Tag]);
  FTurn.Text := FormatFloat('0.#', PresetTurn[TControl(Sender).Tag]);
end;

procedure TBeamForm.Accept;

  function Read(Edit: TEdit; Min, Max: Double; out Value: Double): Boolean;
  begin
    Value := 0;
    Result := not Edit.Enabled or TryStrToFloat(Trim(Edit.Text).Replace('.', ','), Value, TFormatSettings.Create('de-DE')) and
      InRange(Value, Min, Max);
    if Result then
      Exit;
    FError.Caption := Format(Tr('Hier geht eine Zahl von %.0f bis %.0f.'), [Min, Max]);
    ActiveControl := Edit;
  end;

begin
  if Read(FTilt, 0, 180, Tilt) and Read(FTurn, -360, 360, Turn) and Read(FAngle, 1, 120, Angle) and
    Read(FPan, 90, 900, PanRange) and Read(FTiltRange, 90, 360, TiltRange) then
    inherited;
end;

procedure TBeamForm.Apply(const Fixtures: TArray<TFixture>);
var
  F: TFixture;
begin
  for F in Fixtures do
  begin
    F.BeamAngle := Angle;
    if F.CanCalibrate then
    begin
      F.PanRange := PanRange;
      F.TiltRange := TiltRange;
      Continue;
    end;
    F.Aimed := not FAuto.Checked;
    if F.Aimed then
    begin
      F.AimTilt := Tilt;
      F.AimTurn := Turn;
    end;
  end;
end;

procedure EditBeams(Controller: TController);
var
  D: TBeamForm;
  L: TArray<TFixture>;
begin
  L := Controller.SelectedFixtures;
  if L = nil then
    Exit;
  D := TBeamForm.Create(Screen.ActiveCustomForm);
  try
    D.Load(Controller.Engine.Project, L);
    if D.ShowModal <> mrOk then
      Exit;
    Controller.BeginEdit(Tr('Strahl und Winkel ändern'));
    D.Apply(Controller.SelectedFixtures);
    Controller.EndEdit(False);
  finally
    D.Free;
  end;
end;

end.
