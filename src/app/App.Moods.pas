unit App.Moods;

{ Auswahl der fertigen Effekte: Jede Kachel zeigt ihren Effekt in Bewegung, ein Klick legt ihn
  für die ausgewählten Geräte an und startet ihn. }

interface

uses
  App.Controller;

/// Liefert die Id des neuen Effekts oder '' bei Abbruch
function ShowMoods(Controller: TController): string;

implementation

uses
  PCD.Lang, Winapi.Windows, System.SysUtils, System.Classes, System.Types, System.UITypes, System.Math, System.Generics.Collections,
  Vcl.Controls, Vcl.Graphics, Vcl.Forms, Vcl.ExtCtrls, PCD.Items, PCD.Color, PCD.Flow, App.Theme, App.Controls, App.Dialogs;

const
  Columns = 4;
  TileW = 172;
  TileH = 112;
  Gap = 10;
  Lamps = 5;

type
  TMoodTiles = class(TPcdControl)
  private
    FEffects: TObjectList<TEffect>;
    FSince: UInt64;
    FIndex: Integer;
    FTimer: TTimer;
    function TileRect(Index: Integer): TRect;
    function TileAt(X, Y: Integer): Integer;
    procedure Timer(Sender: TObject);
  protected
    procedure Paint; override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure KeyDown(var Key: Word; Shift: TShiftState); override;
  public
    OnChoose: TNotifyEvent;
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    function Chosen: TEffectShape;
  end;

  TMoodForm = class(TPcdDialog)
  private
    procedure Choose(Sender: TObject);
  protected
    procedure Build; override;
  public
    class var Info: string;
    var Tiles: TMoodTiles;
  end;

{ TMoodTiles }

constructor TMoodTiles.Create(AOwner: TComponent);
var
  M: TEffectShape;
  E: TEffect;
begin
  inherited;
  DoubleBuffered := True;
  TabStop := True;
  FWantsArrows := True;
  FEffects := TObjectList<TEffect>.Create;
  for M := Low(Moods) to High(Moods) do
  begin
    E := TEffect.Create;
    E.SetMood(M);
    if M in OneShotMoods then
      E.CycleMs := 5000; // in der Vorschau wartet niemand eine Minute
    FEffects.Add(E);
  end;
  FSince := GetTickCount64;
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 40;
  FTimer.OnTimer := Timer;
end;

destructor TMoodTiles.Destroy;
begin
  FEffects.Free;
  inherited;
end;

procedure TMoodTiles.Timer(Sender: TObject);
begin
  Invalidate;
end;

function TMoodTiles.Chosen: TEffectShape;
begin
  Result := FEffects[FIndex].Shape;
end;

function TMoodTiles.TileRect(Index: Integer): TRect;
begin
  Result := Bounds(S((Index mod Columns) * (TileW + Gap)), S((Index div Columns) * (TileH + Gap)), S(TileW), S(TileH));
end;

function TMoodTiles.TileAt(X, Y: Integer): Integer;
begin
  for Result := 0 to FEffects.Count - 1 do
    if TileRect(Result).Contains(Point(X, Y)) then
      Exit;
  Result := -1;
end;

procedure TMoodTiles.Paint;
var
  I, K, X, Y: Integer;
  R: TRect;
  E: TEffect;
  C: TRGB;
  Time, Level: Double;
begin
  Canvas.Brush.Color := BackColor;
  Canvas.FillRect(ClientRect);
  for I := 0 to FEffects.Count - 1 do
  begin
    E := FEffects[I];
    R := TileRect(I);
    if I = FIndex then
      FillRound(Canvas, R, S(8), Blend(ColRaised, ColAccent, 0.18), ColAccent, S(1))
    else
      FillRound(Canvas, R, S(8), ColRaised, ColBorder);
    Time := (GetTickCount64 - FSince) / E.CycleMs;
    if E.Shape in OneShotMoods then
      Time := Frac(Time / 1.3) * 1.3;
    Y := R.Top + S(32);
    for K := 0 to Lamps - 1 do
    begin
      Level := MoodValue(E, Time, Round(E.Spread) * (K + 1), E.Spread * K / Lamps, C);
      X := R.Left + R.Width * (2 * K + 1) div (2 * Lamps);
      FillCircle(Canvas, Rect(X - S(12), Y - S(12), X + S(12), Y + S(12)), Blend(ColBack, ToColor(C), Level), ColBorder, S(1));
    end;
    Text(Rect(R.Left + S(12), R.Top + S(58), R.Right - S(6), R.Top + S(80)), Tr(EffectShapeNames[E.Shape]), 15, ColText, 0, True);
    Text(Rect(R.Left + S(12), R.Top + S(82), R.Right - S(4), R.Top + S(102)), Tr(Moods[E.Shape].Hint), 12, ColDim);
  end;
end;

procedure TMoodTiles.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if TileAt(X, Y) >= 0 then
  begin
    FIndex := TileAt(X, Y);
    Cursor := crHandPoint;
  end
  else
    Cursor := crDefault;
end;

procedure TMoodTiles.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if (Button <> mbLeft) or (TileAt(X, Y) < 0) then
    Exit;
  FIndex := TileAt(X, Y);
  OnChoose(Self);
end;

procedure TMoodTiles.KeyDown(var Key: Word; Shift: TShiftState);
var
  Step: Integer;
begin
  Step := 0;
  case Key of
    VK_LEFT: Step := -1;
    VK_RIGHT: Step := 1;
    VK_UP: Step := -Columns;
    VK_DOWN: Step := Columns;
    VK_RETURN, VK_SPACE:
      begin
        Key := 0;
        OnChoose(Self);
        Exit;
      end;
  end;
  if (Step <> 0) and InRange(FIndex + Step, 0, FEffects.Count - 1) then
    Inc(FIndex, Step);
  if Step <> 0 then
    Key := 0;
  inherited;
end;

{ TMoodForm }

procedure TMoodForm.Build;
var
  Rows, W, H: Integer;
begin
  Rows := (Ord(High(Moods)) - Ord(Low(Moods)) + Columns) div Columns;
  W := Columns * (TileW + Gap) - Gap;
  H := Rows * (TileH + Gap) - Gap;
  Setup(Tr('Fertiger Effekt'), W + 40, H + 112);
  AddLabel(Self, Info, 20, 16, W);
  Tiles := TMoodTiles.Create(Self);
  Tiles.Parent := Self;
  Tiles.BackColor := Color;
  Tiles.SetBounds(20, 44, W, H);
  Tiles.OnChoose := Choose;
  AddBarButton(Tr('Abbrechen'), mrCancel);
  ActiveControl := Tiles;
end;

procedure TMoodForm.Choose(Sender: TObject);
begin
  ModalResult := mrOk;
end;

function ShowMoods(Controller: TController): string;
var
  F: TMoodForm;
  N: Integer;
begin
  Result := '';
  N := Length(Controller.MoodFixtures);
  if N = 0 then
  begin
    ShowNote(Tr('Fertiger Effekt'), Tr('Dafür ist mindestens ein Gerät mit Dimmer oder Farbmischung nötig.'));
    Exit;
  end;
  if Controller.SelectedFixtures = nil then
    TMoodForm.Info := Tr('Es ist nichts ausgewählt, der Effekt gilt deshalb für alle Lampen. Ein Klick startet ihn sofort.')
  else if N = 1 then
    TMoodForm.Info := Tr('Für das ausgewählte Gerät. Ein Klick startet den Effekt sofort.')
  else
    TMoodForm.Info := Format(Tr('Für die %d ausgewählten Geräte. Ein Klick startet den Effekt sofort.'), [N]);
  F := TMoodForm.Create(Screen.ActiveCustomForm);
  try
    if F.ShowModal = mrOk then
      Result := Controller.CreateMood(F.Tiles.Chosen);
  finally
    F.Free;
  end;
end;

end.
