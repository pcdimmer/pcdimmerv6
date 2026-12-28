unit App.Flow;

{ Bearbeitet Sequenzen, Effekte, Knotensteuerungen und Cuelisten. Jedes Feld ist
  mit zwei kleinen Funktionen (lesen, schreiben) an das Element gebunden, das
  Anzeigen, Übernehmen und Rückgängig läuft dadurch überall gleich. }

interface

uses
  Winapi.Windows, System.SysUtils, System.Classes, System.Types, System.UITypes,
  System.Generics.Collections, Vcl.Controls, Vcl.Graphics, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls,
  PCD.Types, PCD.Items, PCD.Project, PCD.Kernel, PCD.Color, PCD.Flow, PCD.Media, App.Controls, App.Controller, App.Dialogs,
  App.StageView;

type
  TPcdIndexEvent = procedure(Sender: TObject; Index: Integer) of object;

  /// Reihe von Farbfeldern; Klick ändert, + fügt hinzu, Rechtsklick entfernt
  TColorRow = class(TPcdControl)
  private
    function FieldRect(Index: Integer): TRect;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    Colors: TArray<Integer>; // $RRGGBB
    MinCount, MaxCount: Integer;
    OnChange: TNotifyEvent;
  end;

  /// Zeigt die Figur bzw. den Verlauf eines Effekts mit laufenden Geräten
  TEffectView = class(TPcdControl)
  private
    FPath: TPath;
    FPhase: Double;
    FDrag: Integer;
    function Area: TRect;
    function ToView(const P: TPathPoint): TPoint;
    function PointAt(X, Y: Integer): Integer;
  protected
    procedure Paint; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
  public
    Effect: TEffect; // nur während der Anzeige gültig, wird bei jedem Refresh gesetzt
    Points: TArray<TPathPoint>;
    OnPoints: TNotifyEvent;
    procedure Reload;
    procedure Advance(Ms: Double; Bpm: Double);
  end;

  TFlowPanel = class(TPanel)
  private type
    TBind = record
      Body: TWinControl; // nil = gilt für alle Arten
      Control: TControl;
      What: string;
      GetText: TFunc<TShowItem, string>;
      SetText: TFunc<TShowItem, string, Boolean>;
      GetValue: TFunc<TShowItem, Double>;
      SetValue: TProc<TShowItem, Double>;
    end;
  private
    FForm: TPcdForm;
    FController: TController;
    FStage: TStageView;
    FItemId: string;
    FBinds: TList<TBind>;
    FUpdating: Boolean;
    FEmpty, FKind, FFixtures, FLength, FCueHint: TLabel;
    FHead: TPanel;
    FScroll: TScrollBox;
    FBodies: array [TItemKind] of TPanel;
    FParts: array [TEffectTarget] of TPanel;
    FTargets: array [TEffectTarget] of TPcdButton;
    FStart: TPcdButton;
    FFadeLabel, FReleaseLabel: TLabel;
    FFadeEdit, FReleaseEdit: TEdit;
    FSteps, FCues, FNodes: TPcdList;
    FShape: TComboBox;
    FView: TEffectView;
    FEffectColors, FMoodColors: TColorRow;
    FCommon: TPanel;        // Versatz und Umlauf, nicht bei Stimmungen
    FChaseWidth: TPcdSlider;
    FPixelCheck: TCheckBox;
    FMoodHint: TLabel;
    FMoodTempo, FMoodStrength: TPcdSlider;
    FMoodLength: TEdit;
    FMoodLengthLabel: TLabel;
    FMoodSame, FMoodBeat: TCheckBox;
    FPicker: TPcdColorPicker;
    FLastTick: UInt64;
    FFixturePart: TPanel;
    { Audioszene }
    FAudioFile, FAudioInfo: TLabel;
    { Zeitsteuerung }
    FTarget: TPcdButton;
    FDays: array [0 .. 6] of TPcdButton;
    FDates: array [Boolean] of TEdit; // False = Ende, True = Start
    FDateLabels: array [Boolean] of TLabel;
    FDatePicks: array [Boolean] of TPcdButton;
    FTimes: array [Boolean] of TEdit;
    FScheduleNote: TLabel;
    { Zeitleiste }
    FClipIds: TArray<string>;
    FClipTitle, FTimeNote: TLabel;
    FSwap, FFindBeat: TPcdButton;
    FClipVolume: TPcdSlider;
    FOffsetLabel: TLabel;
    FOffset, FLead: TEdit;
    FSound: TComboBox;
    FSoundIds: TArray<string>;
    FOnSound: TNotifyEvent;
    FActive: Boolean;
    procedure SetActive(Value: Boolean);
    { Bindungen }
    procedure BindText(Body: TWinControl; E: TWinControl; const What: string;
      const Get: TFunc<TShowItem, string>; const Put: TFunc<TShowItem, string, Boolean>);
    procedure BindValue(Body: TWinControl; C: TControl; const What: string;
      const Get: TFunc<TShowItem, Double>; const Put: TProc<TShowItem, Double>);
    function FindBind(C: TObject; out B: TBind): Boolean;
    procedure TextExit(Sender: TObject);
    procedure SliderChange(Sender: TObject; Value: Double);
    procedure ChoiceChange(Sender: TObject);
    function Slider(Body: TWinControl; const Title: string; X, Y, W: Integer; const What: string;
      const Get: TFunc<TShowItem, Double>; const Put: TProc<TShowItem, Double>): TPcdSlider;
    function Field(Body: TWinControl; const Title: string; X, Y, W: Integer; const What: string;
      const Get: TFunc<TShowItem, string>; const Put: TFunc<TShowItem, string, Boolean>): TEdit;
    function Check(Body: TWinControl; const Title: string; X, Y, W: Integer; const What: string;
      const Get: TFunc<TShowItem, Double>; const Put: TProc<TShowItem, Double>): TCheckBox;
    function Combo(Body: TWinControl; X, Y, W: Integer): TComboBox;
    function ItemList(Body: TWinControl; Y, H: Integer; const EmptyText: string): TPcdList;
    procedure Modify(const What, Key: string; const Proc: TProc<TShowItem>);
    { Aufbau }
    procedure BuildHead;
    procedure BuildSequence;
    procedure BuildEffect;
    procedure BuildMood;
    procedure BuildNodes;
    procedure BuildCues;
    procedure BuildTimeline;
    procedure BuildAudio;
    procedure BuildSchedule;
    procedure RefreshSchedule(S: TSchedule);
    procedure ShowScheduleNote(S: TSchedule);
    procedure TargetItemClick(Sender: TObject);
    procedure DayClick(Sender: TObject);
    procedure DatePickClick(Sender: TObject);
    procedure ChooseFileClick(Sender: TObject);
    procedure RefreshAudio(A: TAudioScene);
    procedure RefreshTimeline(T: TTimeline);
    procedure SetClipIds(const Value: TArray<string>);
    procedure SwapClick(Sender: TObject);
    procedure FindBeatClick(Sender: TObject);
    procedure SoundDropDown(Sender: TObject);
    procedure SoundChange(Sender: TObject);
    procedure LeadExit(Sender: TObject);
    procedure RefreshLists(Item: TShowItem);
    { Aktionen }
    procedure StartClick(Sender: TObject);
    procedure SelectionChange(Sender: TObject);
    procedure AddScenesClick(Sender: TObject);
    procedure AddValuesClick(Sender: TObject);
    procedure LoadStepClick(Sender: TObject);
    procedure ReplaceStepClick(Sender: TObject);
    procedure MoveClick(Sender: TObject);
    procedure RemoveClick(Sender: TObject);
    procedure TargetClick(Sender: TObject);
    procedure ShapeChange(Sender: TObject);
    procedure ViewPoints(Sender: TObject);
    procedure EffectColorsChange(Sender: TObject);
    procedure UseSelectionClick(Sender: TObject);
    procedure ShowFixturesClick(Sender: TObject);
    procedure AllFixturesClick(Sender: TObject);
    procedure AddNodeClick(Sender: TObject);
    procedure PickerColor(Sender: TObject; const C: TRGB);
    procedure RecordCueClick(Sender: TObject);
    procedure ReplaceCueClick(Sender: TObject);
    procedure CueItemsClick(Sender: TObject);
    procedure CueJumpClick(Sender: TObject; const Id: string);
    procedure SetItemId(const Value: string);
    function Current: TShowItem;
    /// Index des (ersten) markierten Eintrags oder -1
    function Row(List: TPcdList): Integer;
    procedure SelectRows(List: TPcdList; const Rows: TArray<Integer>);
  public
    constructor Create(AForm: TPcdForm; AParent: TWinControl; AController: TController; AStage: TStageView); reintroduce;
    destructor Destroy; override;
    procedure Refresh;
    procedure UpdateLive(const Playing: TArray<TPlaybackInfo>);
    procedure WheelScroll(Delta: Integer);
    /// Auf der Bühne wurde ein Lichtpunkt angeklickt
    procedure NodeClicked(Index: Integer);
    procedure NodeMoved(Index: Integer; X, Y: Double);
    property ItemId: string read FItemId write SetItemId;
    /// Markierte Blöcke der Zeitleiste
    property ClipIds: TArray<string> read FClipIds write SetClipIds;
    /// Tonausgabe geändert (gilt für diesen Rechner, nicht fürs Projekt)
    property OnSound: TNotifyEvent read FOnSound write FOnSound;
    /// Bereich ist sichtbar; nur dann erscheinen Lichtpunkte auf der Bühne
    property Active: Boolean read FActive write SetActive;
  end;

/// Lauflicht-Assistent für die ausgewählten Geräte; liefert die Id oder ''
function ShowChaserAssistant(Controller: TController): string;

implementation

uses
  PCD.Lang, System.Math, System.StrUtils, System.DateUtils, PCD.Clock, PCD.Wasapi, App.Theme;

const
  PanelWidth = 398;
  Inner = 366;
  Left0 = 16;

function ParseNumber(const Text: string; Lo, Hi: Double; out V: Double): Boolean;
begin
  Result := TryStrToFloat(Trim(Text).Replace(',', '.'), V, TFormatSettings.Invariant) and (V >= Lo) and (V <= Hi);
end;

/// Leer = -1
function OptionalMs(const T: string): Integer;
begin
  Result := -1;
  if (T <> '') and not ParseSeconds(T, Result) then
    raise EConvertError.Create(T);
end;

function OptionalText(Ms: Integer): string;
begin
  Result := '';
  if Ms >= 0 then
    Result := SecondsText(Ms);
end;

{ TColorRow }

function TColorRow.FieldRect(Index: Integer): TRect;
begin
  Result := Rect(S(2) + Index * S(44), S(2), S(2) + Index * S(44) + S(38), Height - S(2));
end;

procedure TColorRow.Paint;
var
  I: Integer;
begin
  Canvas.Brush.Color := BackColor;
  Canvas.FillRect(ClientRect);
  for I := 0 to High(Colors) do
    FillRound(Canvas, FieldRect(I), S(6), ToColor(TRGB.FromInt(Colors[I])), ColBorder);
  if Length(Colors) < MaxCount then
  begin
    FillRound(Canvas, FieldRect(Length(Colors)), S(6), ColRaised, ColBorder);
    Text(FieldRect(Length(Colors)), IcAdd, 13, ColText, DT_CENTER, False, IconFont);
  end;
end;

procedure TColorRow.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  I, C: Integer;
begin
  inherited;
  for I := 0 to Min(Length(Colors), MaxCount - 1) do
    if FieldRect(I).Contains(Point(X, Y)) then
    begin
      if Button = mbRight then
      begin
        if (I > High(Colors)) or (Length(Colors) <= MinCount) then
          Exit;
        Delete(Colors, I, 1);
      end
      else
      begin
        C := $FFFFFF;
        if I < Length(Colors) then
          C := Colors[I];
        if not PickColor(Tr('Farbe'), C) then
          Exit;
        if I < Length(Colors) then
          Colors[I] := C
        else
          Colors := Colors + [C];
      end;
      Invalidate;
      if Assigned(OnChange) then
        OnChange(Self);
      Exit;
    end;
end;

{ TEffectView }

procedure TEffectView.Reload;
begin
  if Effect <> nil then
  begin
    if FDrag < 0 then
      Points := Copy(Effect.Points);
    BuildPath(Effect.Shape, Points, FPath);
  end;
  Invalidate;
end;

procedure TEffectView.Advance(Ms, Bpm: Double);
begin
  if Effect = nil then
    Exit;
  if Effect.OnBeat then
    FPhase := FPhase + Ms * Bpm / 60000 / Effect.CycleBeats
  else if Effect.Shape in OneShotMoods then
    FPhase := FPhase + Ms / 5000 // Vorschau im Zeitraffer
  else
    FPhase := FPhase + Ms * Effect.Speed / Effect.CycleMs;
  if Effect.Shape in OneShotMoods then
    FPhase := Frac(FPhase / 1.3) * 1.3
  else if Effect.Target <> etMood then
    FPhase := Frac(FPhase);
  Invalidate;
end;

function TEffectView.Area: TRect;
var
  W: Integer;
begin
  // Quadratisch, damit ein Kreis rund aussieht
  W := Min(Width, Height) div 2 - S(12);
  Result := Rect(Width div 2 - W, Height div 2 - W, Width div 2 + W, Height div 2 + W);
end;

function TEffectView.ToView(const P: TPathPoint): TPoint;
var
  R: TRect;
begin
  R := Area;
  Result := Point(R.CenterPoint.X + Round(P.X * R.Width / 2), R.CenterPoint.Y - Round(P.Y * R.Height / 2));
end;

function TEffectView.PointAt(X, Y: Integer): Integer;
var
  P: TPoint;
begin
  for Result := High(Points) downto 0 do
  begin
    P := ToView(Points[Result]);
    if Hypot(P.X - X, P.Y - Y) <= S(10) then
      Exit;
  end;
  Result := -1;
end;

procedure TEffectView.Paint;
var
  I, N, X: Integer;
  P: TPoint;
  R: TRect;
  Ph, V, W: Double;
  C: TColor;
  Tint: TRGB;
begin
  Canvas.Brush.Color := BackColor;
  Canvas.FillRect(ClientRect);
  FillRound(Canvas, ClientRect, S(6), ColBack, ColBorder);
  if Effect = nil then
    Exit;
  N := EnsureRange(Length(Effect.FixtureIds), 1, 24);
  if Effect.Target = etPosition then
  begin
    R := Area;
    Canvas.Pen.Color := ColBorder;
    Canvas.Pen.Width := 1;
    Canvas.MoveTo(R.Left, R.CenterPoint.Y);
    Canvas.LineTo(R.Right, R.CenterPoint.Y);
    Canvas.MoveTo(R.CenterPoint.X, R.Top);
    Canvas.LineTo(R.CenterPoint.X, R.Bottom);
    if (Effect.Shape = esCustom) and (Length(Points) < 2) then
      Text(Rect(S(10), S(6), Width - S(10), S(26)), Tr('Klicke mindestens zwei Punkte an'), 12, ColDim, DT_CENTER)
    else
    begin
      Canvas.Pen.Color := ColDim;
      Canvas.Pen.Width := S(2);
      P := ToView(FPath[PathSamples - 1]);
      Canvas.MoveTo(P.X, P.Y);
      for I := 0 to PathSamples - 1 do
      begin
        P := ToView(FPath[I]);
        Canvas.LineTo(P.X, P.Y);
      end;
    end;
    if Effect.Shape = esCustom then
      for I := 0 to High(Points) do
      begin
        P := ToView(Points[I]);
        FillCircle(Canvas, Rect(P.X - S(6), P.Y - S(6), P.X + S(6), P.Y + S(6)), ColRaised, ColText, S(1));
      end;
  end;
  for I := 0 to N - 1 do
  begin
    if Effect.Wings then
      V := Effect.Spread * Min(I, N - 1 - I) / ((N + 1) div 2)
    else
      V := Effect.Spread * I / N;
    Ph := FPhase;
    if Effect.Backwards then
      Ph := -Ph;
    Ph := Ph - V;
    Ph := Ph - Floor(Ph);
    if Effect.Target = etPosition then
    begin
      if (Effect.Shape = esCustom) and (Length(Points) < 2) then
        Break;
      P := ToView(FPath[Trunc(Ph * PathSamples) mod PathSamples]);
      if Effect.Wings and (I >= (N + 1) div 2) then
        P.X := Width - P.X;
      FillCircle(Canvas, Rect(P.X - S(4), P.Y - S(4), P.X + S(4), P.Y + S(4)), ColAccent);
    end
    else
    begin
      // Ein Balken je Gerät
      W := (Width - S(20)) / N;
      X := S(10) + Round(I * W);
      if Effect.Target = etMood then
      begin
        V := MoodValue(Effect, FPhase, IfThen(Effect.Spread > 0, I + 1, 0), Effect.Spread * I / N, Tint);
        C := Blend(ColBack, ToColor(Tint), V);
      end
      else if Effect.Target = etDimmer then
      begin
        if Effect.Shape = esSparkle then
          V := Max(0, Sin((FPhase + I * 0.37) * 6.283 * (1 + I mod 3)))
        else
          V := WaveValue(Effect.Shape, Ph);
        V := Effect.Low + (Effect.High - Effect.Low) * V;
        C := Blend(ColBack, ColText, V);
      end
      else
        C := ToColor(EffectColor(Effect, Ph));
      FillRound(Canvas, Rect(X, S(20), X + Max(S(3), Round(W) - S(4)), Height - S(20)), S(4), C, ColBorder);
    end;
  end;
end;

procedure TEffectView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if (Effect = nil) or (Effect.Shape <> esCustom) or (Effect.Target <> etPosition) then
    Exit;
  FDrag := PointAt(X, Y);
  if Button = mbRight then
  begin
    if FDrag >= 0 then
      Delete(Points, FDrag, 1);
    FDrag := -1;
    if Assigned(OnPoints) then
      OnPoints(Self);
    Exit;
  end;
  if (FDrag < 0) and (Length(Points) < 32) then
  begin
    Points := Points + [TPathPoint.Create(0, 0)];
    FDrag := High(Points);
  end;
  MouseMove(Shift, X, Y);
end;

procedure TEffectView.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  R: TRect;
begin
  inherited;
  if (FDrag < 0) or (FDrag > High(Points)) then
    Exit;
  R := Area;
  Points[FDrag] := TPathPoint.Create(EnsureRange((X - R.CenterPoint.X) / (R.Width / 2), -1, 1),
    EnsureRange((R.CenterPoint.Y - Y) / (R.Height / 2), -1, 1));
  Reload;
end;

procedure TEffectView.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
begin
  if FDrag >= 0 then
  begin
    FDrag := -1;
    if Assigned(OnPoints) then
      OnPoints(Self);
  end;
  inherited;
end;

{ TFlowPanel }

constructor TFlowPanel.Create(AForm: TPcdForm; AParent: TWinControl; AController: TController; AStage: TStageView);
var
  K: TItemKind;
begin
  inherited Create(AForm);
  FForm := AForm;
  FController := AController;
  FStage := AStage;
  FBinds := TList<TBind>.Create;
  Parent := AParent;
  BevelOuter := bvNone;
  ShowCaption := False;
  StyleElements := [];
  ParentBackground := False;
  Color := ColPanel;
  Align := alClient;

  FEmpty := FForm.AddLabel(Self, Tr('Wähle links einen Ablauf aus oder lege mit "Neu" einen an.') + sLineBreak +
    sLineBreak + Tr('Sequenz: Szenen laufen nacheinander ab.') + sLineBreak + sLineBreak +
    Tr('Fertiger Effekt: Feuer, Kerze, Gewitter und mehr mit einem Klick.') + sLineBreak + sLineBreak +
    Tr('Bewegung und Effekt: Kreise mit Moving Heads, Helligkeits- und Farbwellen.') + sLineBreak + sLineBreak +
    Tr('Lichtpunkte: farbige Punkte auf der Bühne färben die Geräte in ihrer Nähe.') + sLineBreak + sLineBreak +
    Tr('Cueliste: der Ablauf einer Vorstellung, Taste für Taste.') + sLineBreak + sLineBreak +
    Tr('Zeitleiste: Licht passend zur Musik, wie in einem Schnittprogramm.') + sLineBreak + sLineBreak +
    Tr('Audioszene: spielt eine Audiodatei ab, ohne das Licht zu verändern.') + sLineBreak + sLineBreak +
    Tr('Zeitsteuerung: startet und beendet etwas an einem Tag oder jeden Tag zur eingestellten Uhrzeit.'), Left0, 20, Inner);
  FEmpty.WordWrap := True;
  FEmpty.Height := 540;

  FScroll := TScrollBox.Create(Self);
  FScroll.Parent := Self;
  FScroll.Align := alClient;
  FScroll.BorderStyle := bsNone;
  FScroll.StyleElements := [seBorder];
  FScroll.Color := ColPanel;
  FScroll.ParentBackground := False;
  FScroll.HorzScrollBar.Visible := False;
  FScroll.VertScrollBar.Tracking := True;
  FHead := FForm.AddPanel(FScroll, alTop, 156, ColPanel);
  for K := ikSequence to High(TItemKind) do
    FBodies[K] := FForm.AddPanel(FScroll, alTop, 560, ColPanel);
  FFixturePart := FForm.AddPanel(FScroll, alTop, 84, ColPanel);
  BuildHead;
  BuildSequence;
  BuildEffect;
  BuildNodes;
  BuildCues;
  BuildTimeline;
  BuildAudio;
  BuildSchedule;
end;

destructor TFlowPanel.Destroy;
begin
  FBinds.Free;
  inherited;
end;

function TFlowPanel.Current: TShowItem;
begin
  Result := nil;
  if (FItemId <> '') and (FController <> nil) then
    Result := FController.Engine.Project.FindItem(FItemId);
  if (Result <> nil) and (Result.Kind = ikScene) then
    Result := nil;
end;

function TFlowPanel.Row(List: TPcdList): Integer;
var
  S: string;
begin
  Result := MaxInt;
  for S in List.Selection do
    Result := Min(Result, StrToIntDef(S, MaxInt));
  if Result = MaxInt then
    Result := -1;
end;

procedure TFlowPanel.SelectRows(List: TPcdList; const Rows: TArray<Integer>);
var
  Ids: TArray<string>;
  I: Integer;
begin
  for I in Rows do
    Ids := Ids + [I.ToString];
  List.SetSelection(Ids, True);
  Refresh;
end;

{ --- Bindungen --- }

procedure TFlowPanel.BindText(Body: TWinControl; E: TWinControl; const What: string;
  const Get: TFunc<TShowItem, string>; const Put: TFunc<TShowItem, string, Boolean>);
var
  B: TBind;
begin
  B := Default(TBind);
  B.Body := Body;
  B.Control := E;
  B.What := What;
  B.GetText := Get;
  B.SetText := Put;
  FBinds.Add(B);
end;

procedure TFlowPanel.BindValue(Body: TWinControl; C: TControl; const What: string;
  const Get: TFunc<TShowItem, Double>; const Put: TProc<TShowItem, Double>);
var
  B: TBind;
begin
  B := Default(TBind);
  B.Body := Body;
  B.Control := C;
  B.What := What;
  B.GetValue := Get;
  B.SetValue := Put;
  FBinds.Add(B);
end;

function TFlowPanel.FindBind(C: TObject; out B: TBind): Boolean;
var
  Each: TBind;
begin
  for Each in FBinds do
    if Each.Control = C then
    begin
      B := Each;
      Exit(True);
    end;
  Result := False;
end;

function TFlowPanel.Slider(Body: TWinControl; const Title: string; X, Y, W: Integer; const What: string;
  const Get: TFunc<TShowItem, Double>; const Put: TProc<TShowItem, Double>): TPcdSlider;
begin
  Result := TPcdSlider.Create(Self);
  Result.Parent := Body;
  Result.Caption := Title;
  Result.SetBounds(X, Y, W, 46);
  Result.Active := True;
  Result.OnChange := SliderChange;
  BindValue(Body, Result, What, Get, Put);
end;

function TFlowPanel.Field(Body: TWinControl; const Title: string; X, Y, W: Integer; const What: string;
  const Get: TFunc<TShowItem, string>; const Put: TFunc<TShowItem, string, Boolean>): TEdit;
begin
  FForm.AddLabel(Body, Title, X, Y, W);
  Result := FForm.AddEdit(Body, X, Y + 20, W);
  Result.OnExit := TextExit;
  BindText(Body, Result, What, Get, Put);
end;

function TFlowPanel.Check(Body: TWinControl; const Title: string; X, Y, W: Integer; const What: string;
  const Get: TFunc<TShowItem, Double>; const Put: TProc<TShowItem, Double>): TCheckBox;
begin
  Result := FForm.AddCheck(Body, Title, X, Y, W);
  Result.OnClick := ChoiceChange;
  BindValue(Body, Result, What, Get, Put);
end;

function TFlowPanel.Combo(Body: TWinControl; X, Y, W: Integer): TComboBox;
begin
  Result := TComboBox.Create(Self);
  Result.Parent := Body;
  Result.Style := csDropDownList;
  Result.SetBounds(X, Y, W, 27);
  Result.StyleElements := [seBorder];
  Result.Color := ColBack;
end;

function TFlowPanel.ItemList(Body: TWinControl; Y, H: Integer; const EmptyText: string): TPcdList;
begin
  Result := TPcdList.Create(Self);
  Result.Parent := Body;
  Result.SetBounds(12, Y, Inner + 8, H);
  Result.BackColor := ColBack;
  Result.EmptyText := EmptyText;
  Result.OnSelect := SelectionChange;
end;

procedure TFlowPanel.Modify(const What, Key: string; const Proc: TProc<TShowItem>);
var
  Item: TShowItem;
begin
  Item := Current;
  if FUpdating or (Item = nil) then
    Exit;
  FController.BeginEdit(Format('%s: %s', [Item.Name, What]), IfThen(Key <> '', Item.Id + Key));
  try
    Proc(Item);
  finally
    FController.EndEdit(False); // zeigt über das Hauptfenster alles neu an
  end;
end;

procedure TFlowPanel.TextExit(Sender: TObject);
var
  B: TBind;
  Item: TShowItem;
  Text: string;
  Ok: Boolean;
begin
  Item := Current;
  if FUpdating or (Item = nil) or not FindBind(Sender, B) then
    Exit;
  if Sender is TEdit then
    Text := Trim(TEdit(Sender).Text)
  else
    Text := Trim(TComboBox(Sender).Text);
  if Sender is TEdit then
    TEdit(Sender).Modified := False;
  if Text = B.GetText(Item) then
    Exit;
  Ok := False;
  Modify(B.What, '', procedure(I: TShowItem) begin Ok := B.SetText(I, Text) end);
  if not Ok then
  begin
    Refresh; // ungültige Eingabe: alter Wert erscheint wieder
    MessageBeep(MB_ICONWARNING);
  end;
end;

procedure TFlowPanel.SliderChange(Sender: TObject; Value: Double);
var
  B: TBind;
begin
  if FindBind(Sender, B) then
    Modify(B.What, B.What, procedure(I: TShowItem) begin B.SetValue(I, Value) end);
end;

procedure TFlowPanel.ChoiceChange(Sender: TObject);
var
  B: TBind;
  V: Double;
begin
  if FUpdating or not FindBind(Sender, B) then
    Exit;
  if Sender is TCheckBox then
    V := Ord(TCheckBox(Sender).Checked)
  else
    V := TComboBox(Sender).ItemIndex;
  Modify(B.What, '', procedure(I: TShowItem) begin B.SetValue(I, V) end);
end;

{ --- Aufbau --- }

procedure TFlowPanel.BuildHead;
var
  C: TComboBox;
begin
  FKind := FForm.AddLabel(FHead, '', Left0, 18, 200);
  FStart := FForm.AddButton(FHead, Tr('Starten'), IcPlay, 252, 10, 130, StartClick, bsPrimary);
  Field(FHead, Tr('Name'), Left0, 48, 226, Tr('Name'),
    function(I: TShowItem): string begin Result := I.Name end,
    function(I: TShowItem; T: string): Boolean
    begin
      Result := T <> '';
      if Result then
        I.Name := T;
    end);
  FForm.AddLabel(FHead, Tr('Kategorie'), 252, 48, 130);
  C := Combo(FHead, 252, 68, 130);
  C.Style := csDropDown;
  C.OnExit := TextExit;
  C.OnSelect := TextExit;
  BindText(FHead, C, Tr('Kategorie'),
    function(I: TShowItem): string begin Result := I.Category end,
    function(I: TShowItem; T: string): Boolean begin I.Category := T; Result := True end);
  FFadeLabel := FForm.AddLabel(FHead, Tr('Einblenden (s)'), Left0, 102, 110);
  FFadeEdit := FForm.AddEdit(FHead, Left0, 122, 106);
  FFadeEdit.OnExit := TextExit;
  BindText(FHead, FFadeEdit, Tr('Einblenden'),
    function(I: TShowItem): string begin Result := SecondsText(I.FadeMs) end,
    function(I: TShowItem; T: string): Boolean begin Result := ParseSeconds(T, I.FadeMs) end);
  FReleaseLabel := FForm.AddLabel(FHead, Tr('Ausblenden (s)'), 136, 102, 106);
  FReleaseEdit := FForm.AddEdit(FHead, 136, 122, 106);
  FReleaseEdit.OnExit := TextExit;
  BindText(FHead, FReleaseEdit, Tr('Ausblenden'),
    function(I: TShowItem): string begin Result := SecondsText(I.ReleaseMs) end,
    function(I: TShowItem; T: string): Boolean begin Result := ParseSeconds(T, I.ReleaseMs) end);

  FFixtures := FForm.AddLabel(FFixturePart, '', Left0, 8, Inner);
  FForm.AddButton(FFixturePart, Tr('Auswahl übernehmen'), '', Left0, 32, 170, UseSelectionClick);
  FForm.AddButton(FFixturePart, Tr('Zeigen'), '', 194, 32, 90, ShowFixturesClick);
  FForm.AddButton(FFixturePart, Tr('Alle'), '', 292, 32, 90, AllFixturesClick);
end;

procedure TFlowPanel.BuildSequence;
var
  B: TPanel;
  C: TComboBox;
  S: TPcdSlider;

  /// Setzt einen Wert in allen markierten Schritten
  function StepField(const Title: string; X: Integer; const Get: TFunc<TSequenceStep, Double>;
    Lo, Hi: Double; const Put: TFunc<TSequenceStep, Double, TSequenceStep>): TEdit;
  begin
    Result := Field(B, Title, X, 316, 114, Title,
      function(I: TShowItem): string
      var
        R: Integer;
      begin
        R := Row(FSteps);
        Result := '';
        if (R >= 0) and (R <= High(TSequence(I).Steps)) then
          Result := FormatFloat('0.###', Get(TSequence(I).Steps[R]));
      end,
      function(I: TShowItem; T: string): Boolean
      var
        V: Double;
        Id: string;
      begin
        Result := ParseNumber(T, Lo, Hi, V);
        if Result then
          for Id in FSteps.Selection do
            if StrToInt(Id) <= High(TSequence(I).Steps) then
              TSequence(I).Steps[StrToInt(Id)] := Put(TSequence(I).Steps[StrToInt(Id)], V);
      end);
  end;

begin
  B := FBodies[ikSequence];
  B.Height := 510;
  FSteps := ItemList(B, 0, 226, Tr('Noch keine Schritte. "Szenen" fügt fertige Szenen als Schritte ein, ' +
    '"Werte" speichert, was gerade direkt eingestellt ist.'));
  FSteps.MultiSelect := True;
  FForm.AddButton(B, Tr('Szenen'), IcAdd, Left0, 234, 108, AddScenesClick);
  FForm.AddButton(B, Tr('Werte'), IcAdd, 132, 234, 104, AddValuesClick);
  with FForm.AddButton(B, '', IcUp, 244, 234, 42, MoveClick) do Tag := -1;
  with FForm.AddButton(B, '', IcDown, 292, 234, 42, MoveClick) do Tag := 1;
  FForm.AddButton(B, '', IcDelete, 340, 234, 42, RemoveClick);
  FForm.AddButton(B, Tr('Schritt bearbeiten'), IcEdit, Left0, 274, 178, LoadStepClick);
  FForm.AddButton(B, Tr('Schritt ersetzen'), IcCheck, 204, 274, 178, ReplaceStepClick);
  StepField(Tr('Überblenden (s)'), Left0,
    function(S: TSequenceStep): Double begin Result := S.FadeMs / 1000 end, 0, 3600,
    function(S: TSequenceStep; V: Double): TSequenceStep begin Result := S; Result.FadeMs := Round(V * 1000) end);
  StepField(Tr('Halten (s)'), 142,
    function(S: TSequenceStep): Double begin Result := S.HoldMs / 1000 end, 0, 3600,
    function(S: TSequenceStep; V: Double): TSequenceStep begin Result := S; Result.HoldMs := Round(V * 1000) end);
  StepField(Tr('Dauer (Schläge)'), 268,
    function(S: TSequenceStep): Double begin Result := S.Beats end, 0.125, 64,
    function(S: TSequenceStep; V: Double): TSequenceStep begin Result := S; Result.Beats := V end);
  FForm.AddLabel(B, Tr('Reihenfolge'), Left0, 370, 170);
  C := Combo(B, Left0, 390, 178);
  C.Items.CommaText := Tr('Vorwärts,Rückwärts,"Hin und her",Zufällig');
  C.OnChange := ChoiceChange;
  BindValue(B, C, Tr('Reihenfolge'),
    function(I: TShowItem): Double begin Result := Ord(TSequence(I).Mode) end,
    procedure(I: TShowItem; V: Double) begin TSequence(I).Mode := TSequenceMode(Round(V)) end);
  Field(B, Tr('Durchläufe (0 = endlos)'), 204, 370, 178, Tr('Durchläufe'),
    function(I: TShowItem): string begin Result := TSequence(I).Loops.ToString end,
    function(I: TShowItem; T: string): Boolean
    begin
      Result := InRange(StrToIntDef(T, -1), 0, 9999);
      if Result then
        TSequence(I).Loops := StrToInt(T);
    end);
  // 10 % bis 1000 %, in der Mitte 100 %
  S := Slider(B, Tr('Geschwindigkeit'), Left0, 426, Inner, Tr('Geschwindigkeit'),
    function(I: TShowItem): Double begin Result := EnsureRange(Log10(TSequence(I).Speed) / 2 + 0.5, 0, 1) end,
    procedure(I: TShowItem; V: Double)
    begin
      if Abs(V - 0.5) < 0.015 then
        V := 0.5; // die Mitte rastet ein
      TSequence(I).Speed := Power(10, V * 2 - 1);
    end);
  S.OnFormat := function(V: Double): string
    begin
      Result := Round(Power(10, V * 2 - 1) * 100).ToString + ' %';
    end;
  Check(B, Tr('Dem Takt folgen'), Left0, 478, 170, Tr('Takt'),
    function(I: TShowItem): Double begin Result := Ord(TSequence(I).OnBeat) end,
    procedure(I: TShowItem; V: Double) begin TSequence(I).OnBeat := V > 0 end);
  FLength := FForm.AddLabel(B, '', 194, 480, 188);
  FLength.Alignment := taRightJustify;
end;

procedure TFlowPanel.BuildEffect;
const
  Titles: array [TEffectTarget] of string = ('Bewegung', 'Helligkeit', 'Farbe', 'Stimmung');
var
  B, P: TPanel;
  T: TEffectTarget;
  O: TEffectOrder;
  Order: TComboBox;
begin
  B := FBodies[ikEffect];
  B.Height := 544;
  for T := Low(TEffectTarget) to High(TEffectTarget) do
  begin
    FTargets[T] := FForm.AddButton(B, Tr(Titles[T]), '', Left0 + Ord(T) * 92, 0, 90, TargetClick, bsTab);
    FTargets[T].Tag := Ord(T);
  end;
  FView := TEffectView.Create(Self);
  FView.Parent := B;
  FView.SetBounds(Left0, 40, Inner, 170);
  FView.OnPoints := ViewPoints;
  FView.FDrag := -1;
  FView.Hint := Tr('Eigene Figur: Klick setzt einen Punkt, Ziehen verschiebt, Rechtsklick entfernt');
  FView.ShowHint := True;
  FShape := Combo(B, Left0, 220, 178);
  FShape.OnChange := ShapeChange;

  for T := Low(TEffectTarget) to High(TEffectTarget) do
  begin
    P := FForm.AddPanel(B, alNone, 130, ColPanel);
    P.SetBounds(0, 254, PanelWidth, 130);
    FParts[T] := P;
  end;
  P := FParts[etPosition];
  Slider(P, Tr('Größe Pan'), Left0, 0, 178, Tr('Größe Pan'),
    function(I: TShowItem): Double begin Result := TEffect(I).SizePan end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).SizePan := V end);
  Slider(P, Tr('Größe Tilt'), 204, 0, 178, Tr('Größe Tilt'),
    function(I: TShowItem): Double begin Result := TEffect(I).SizeTilt end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).SizeTilt := V end);
  Check(P, Tr('Feste Mitte statt aktueller Position'), Left0, 52, Inner, Tr('Mitte'),
    function(I: TShowItem): Double begin Result := Ord(TEffect(I).FixedCenter) end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).FixedCenter := V > 0 end);
  Slider(P, Tr('Mitte Pan'), Left0, 78, 178, Tr('Mitte Pan'),
    function(I: TShowItem): Double begin Result := TEffect(I).CenterPan end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).CenterPan := V; TEffect(I).FixedCenter := True end);
  Slider(P, Tr('Mitte Tilt'), 204, 78, 178, Tr('Mitte Tilt'),
    function(I: TShowItem): Double begin Result := TEffect(I).CenterTilt end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).CenterTilt := V; TEffect(I).FixedCenter := True end);
  P := FParts[etDimmer];
  Slider(P, Tr('Dunkelster Wert'), Left0, 0, 178, Tr('Dunkelster Wert'),
    function(I: TShowItem): Double begin Result := TEffect(I).Low end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).Low := V end);
  Slider(P, Tr('Hellster Wert'), 204, 0, 178, Tr('Hellster Wert'),
    function(I: TShowItem): Double begin Result := TEffect(I).High end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).High := V end);
  P := FParts[etColor];
  FEffectColors := TColorRow.Create(Self);
  FEffectColors.Parent := P;
  FEffectColors.SetBounds(Left0, 4, 200, 38);
  FEffectColors.MinCount := 2;
  FEffectColors.MaxCount := 2;
  FEffectColors.OnChange := EffectColorsChange;
  FChaseWidth := Slider(P, Tr('Lauflänge'), 204, 0, 178, Tr('Lauflänge'),
    function(I: TShowItem): Double begin Result := TEffect(I).Width end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).Width := Max(0.01, V) end);
  Check(P, Tr('Geräte dafür einschalten (Dimmer auf)'), Left0, 56, Inner, Tr('Einschalten'),
    function(I: TShowItem): Double begin Result := Ord(TEffect(I).LightOn) end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).LightOn := V > 0 end);

  BuildMood;
  FCommon := FForm.AddPanel(B, alNone, 160, ColPanel);
  FCommon.SetBounds(0, 384, PanelWidth, 160);
  B := FCommon;
  Slider(B, Tr('Versatz zwischen den Geräten'), Left0, 4, Inner, Tr('Versatz'),
    function(I: TShowItem): Double begin Result := TEffect(I).Spread end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).Spread := V end);
  Field(B, Tr('Umlauf (s)'), Left0, 56, 86, Tr('Umlauf'),
    function(I: TShowItem): string begin Result := SecondsText(TEffect(I).CycleMs) end,
    function(I: TShowItem; T: string): Boolean
    var
      V: Double;
    begin
      Result := ParseNumber(T, 0.1, 600, V);
      if Result then
        TEffect(I).CycleMs := Round(V * 1000);
    end);
  Field(B, Tr('in Schlägen'), 112, 56, 82, Tr('Umlauf'),
    function(I: TShowItem): string begin Result := FormatFloat('0.###', TEffect(I).CycleBeats) end,
    function(I: TShowItem; T: string): Boolean
    var
      V: Double;
    begin
      Result := ParseNumber(T, 0.25, 256, V);
      if Result then
        TEffect(I).CycleBeats := V;
    end);
  Check(B, Tr('Dem Takt folgen'), 210, 52, 172, Tr('Takt'),
    function(I: TShowItem): Double begin Result := Ord(TEffect(I).OnBeat) end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).OnBeat := V > 0 end);
  Check(B, Tr('Gespiegelt (Flügel)'), 210, 74, 172, Tr('Spiegeln'),
    function(I: TShowItem): Double begin Result := Ord(TEffect(I).Wings) end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).Wings := V > 0 end);
  Check(B, Tr('Rückwärts'), 210, 96, 172, Tr('Richtung'),
    function(I: TShowItem): Double begin Result := Ord(TEffect(I).Backwards) end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).Backwards := V > 0 end);
  Order := Combo(B, Left0, 124, 178);
  for O := Low(TEffectOrder) to High(TEffectOrder) do
    Order.Items.Add(Tr(EffectOrderNames[O]));
  Order.OnChange := ChoiceChange;
  Order.Hint := Tr('In dieser Reihenfolge läuft der Effekt über die Geräte und Pixel');
  Order.ShowHint := True;
  BindValue(B, Order, Tr('Reihenfolge'),
    function(I: TShowItem): Double begin Result := Ord(TEffect(I).Order) end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).Order := TEffectOrder(Round(V)) end);
  FPixelCheck := Check(B, Tr('Pixel einzeln'), 210, 126, 172, Tr('Pixel einzeln'),
    function(I: TShowItem): Double begin Result := Ord(TEffect(I).Pixels) end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).Pixels := V > 0 end);
  FPixelCheck.Hint := Tr('Bei Pixelbars und Matrizen zählt jeder Pixel für sich, sonst das ganze Gerät');
  FPixelCheck.ShowHint := True;
end;

procedure TFlowPanel.BuildMood;
var
  P: TPanel;
  I: Integer;
begin
  P := FParts[etMood];
  P.Height := 252;
  FMoodHint := FForm.AddLabel(P, '', Left0, 4, Inner);
  FMoodColors := TColorRow.Create(Self);
  FMoodColors.Parent := P;
  FMoodColors.SetBounds(Left0, 28, 100, 38);
  FMoodColors.OnChange := EffectColorsChange;
  FMoodSame := Check(P, Tr('Alle Geräte gleich'), 210, 36, 172, Tr('Gleichlauf'),
    function(I: TShowItem): Double begin Result := Ord(TEffect(I).Spread = 0) end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).Spread := Ord(V = 0) end);
  Slider(P, Tr('Helligkeit'), Left0, 80, 178, Tr('Helligkeit'),
    function(I: TShowItem): Double begin Result := TEffect(I).High end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).High := V end);
  FMoodStrength := Slider(P, Tr('Stärke'), 204, 80, 178, Tr('Stärke'),
    function(I: TShowItem): Double begin Result := 1 - TEffect(I).Low end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).Low := 1 - V end);
  FMoodStrength.Hint := Tr('Wie weit die Lampen dabei dunkler werden');
  FMoodStrength.ShowHint := True;
  // 25 % bis 400 %, in der Mitte 100 %
  FMoodTempo := Slider(P, Tr('Tempo'), Left0, 134, Inner, Tr('Tempo'),
    function(I: TShowItem): Double begin Result := EnsureRange(Log2(TEffect(I).Speed) / 4 + 0.5, 0, 1) end,
    procedure(I: TShowItem; V: Double)
    begin
      if Abs(V - 0.5) < 0.015 then
        V := 0.5;
      TEffect(I).Speed := Power(2, V * 4 - 2);
    end);
  FMoodTempo.OnFormat := function(V: Double): string
    begin
      Result := Round(Power(2, V * 4 - 2) * 100).ToString + ' %';
    end;
  FMoodLength := Field(P, Tr('Dauer (s)'), Left0, 134, 86, Tr('Dauer'),
    function(I: TShowItem): string begin Result := SecondsText(TEffect(I).CycleMs) end,
    function(I: TShowItem; T: string): Boolean
    var
      V: Double;
    begin
      Result := ParseNumber(T, 1, 3600, V);
      if Result then
        TEffect(I).CycleMs := Round(V * 1000);
    end);
  for I := 0 to P.ControlCount - 1 do
    if (P.Controls[I] is TLabel) and (TLabel(P.Controls[I]).Caption = Tr('Dauer (s)')) then
      FMoodLengthLabel := TLabel(P.Controls[I]);
  FMoodBeat := Check(P, Tr('Dem Takt folgen'), Left0, 190, Inner, Tr('Takt'),
    function(I: TShowItem): Double begin Result := Ord(TEffect(I).OnBeat) end,
    procedure(I: TShowItem; V: Double) begin TEffect(I).OnBeat := V > 0 end);
end;

procedure TFlowPanel.BuildNodes;
var
  B: TPanel;
  S: TPcdSlider;

  function NodeSlider(const Title: string; X, Y: Integer; const Get: TFunc<TLightNode, Double>;
    const Put: TFunc<TLightNode, Double, TLightNode>): TPcdSlider;
  begin
    Result := Slider(B, Title, X, Y, 178, Title,
      function(I: TShowItem): Double
      var
        R: Integer;
      begin
        R := Row(FNodes);
        Result := 0;
        if (R >= 0) and (R <= High(TNodeSet(I).Nodes)) then
          Result := Get(TNodeSet(I).Nodes[R]);
      end,
      procedure(I: TShowItem; V: Double)
      var
        R: Integer;
      begin
        R := Row(FNodes);
        if (R >= 0) and (R <= High(TNodeSet(I).Nodes)) then
          TNodeSet(I).Nodes[R] := Put(TNodeSet(I).Nodes[R], V);
      end);
  end;

begin
  B := FBodies[ikNodes];
  B.Height := 512;
  FNodes := ItemList(B, 0, 134, Tr('Lege mit "Lichtpunkt" einen Punkt an und ziehe ihn auf der Bühne umher.'));
  FForm.AddButton(B, Tr('Lichtpunkt'), IcAdd, Left0, 142, 178, AddNodeClick);
  FForm.AddButton(B, '', IcDelete, 340, 142, 42, RemoveClick);
  FPicker := TPcdColorPicker.Create(Self);
  FPicker.Parent := B;
  FPicker.SetBounds(Left0, 186, Inner, 220);
  FPicker.OnColor := PickerColor;
  S := NodeSlider(Tr('Reichweite'), Left0, 412,
    function(N: TLightNode): Double begin Result := EnsureRange((N.Radius - 0.5) / 11.5, 0, 1) end,
    function(N: TLightNode; V: Double): TLightNode begin Result := N; Result.Radius := 0.5 + V * 11.5 end);
  S.OnFormat := function(V: Double): string begin Result := FormatFloat('0.0', 0.5 + V * 11.5) + ' m' end;
  NodeSlider(Tr('Helligkeit'), 204, 412,
    function(N: TLightNode): Double begin Result := N.Level end,
    function(N: TLightNode; V: Double): TLightNode begin Result := N; Result.Level := V end);
  NodeSlider(Tr('Weiß dazu'), Left0, 462,
    function(N: TLightNode): Double begin Result := N.White end,
    function(N: TLightNode; V: Double): TLightNode begin Result := N; Result.White := V end);
  NodeSlider(Tr('Amber dazu'), 204, 462,
    function(N: TLightNode): Double begin Result := N.Amber end,
    function(N: TLightNode; V: Double): TLightNode begin Result := N; Result.Amber := V end);
end;

procedure TFlowPanel.BuildCues;
var
  B: TPanel;

  function CueField(const Title: string; X, Y, W: Integer; const Get: TFunc<TCue, string>;
    const Put: TFunc<TCue, string, TCue>): TEdit;
  begin
    Result := Field(B, Title, X, Y, W, Title,
      function(I: TShowItem): string
      var
        R: Integer;
      begin
        R := Row(FCues);
        Result := '';
        if (R >= 0) and (R <= High(TCueList(I).Cues)) then
          Result := Get(TCueList(I).Cues[R]);
      end,
      function(I: TShowItem; T: string): Boolean
      var
        R: Integer;
      begin
        R := Row(FCues);
        Result := (R >= 0) and (R <= High(TCueList(I).Cues));
        if Result then
          try
            TCueList(I).Cues[R] := Put(TCueList(I).Cues[R], T);
          except
            on EConvertError do
              Result := False;
          end;
      end);
  end;

begin
  B := FBodies[ikCueList];
  B.Height := 520;
  FCues := ItemList(B, 0, 250, Tr('Starte alles, was im ersten Bild laufen soll, und klicke dann auf ' +
    '"Bild aufnehmen". Danach stellst du das nächste Bild ein und nimmst es auf.'));
  FCues.OnIcon := CueJumpClick;
  FCues.OnActivate := CueJumpClick;
  FForm.AddButton(B, Tr('Bild aufnehmen'), IcRecord, Left0, 258, 220, RecordCueClick, bsPrimary);
  with FForm.AddButton(B, '', IcUp, 244, 258, 42, MoveClick) do Tag := -1;
  with FForm.AddButton(B, '', IcDown, 292, 258, 42, MoveClick) do Tag := 1;
  FForm.AddButton(B, '', IcDelete, 340, 258, 42, RemoveClick);
  FForm.AddButton(B, Tr('Inhalt wählen …'), IcEdit, Left0, 298, 178, CueItemsClick);
  FForm.AddButton(B, Tr('Cue ersetzen'), IcCheck, 204, 298, 178, ReplaceCueClick);
  CueField(Tr('Name des Cues'), Left0, 340, 178,
    function(C: TCue): string begin Result := C.Name end,
    function(C: TCue; T: string): TCue begin Result := C; Result.Name := T end);
  CueField(Tr('Stichwort / Notiz'), 204, 340, 178,
    function(C: TCue): string begin Result := C.Comment end,
    function(C: TCue; T: string): TCue begin Result := C; Result.Comment := T end);
  CueField(Tr('Überblenden (s)'), Left0, 394, 178,
    function(C: TCue): string begin Result := OptionalText(C.FadeMs) end,
    function(C: TCue; T: string): TCue begin Result := C; Result.FadeMs := OptionalMs(T) end)
    .TextHint := Tr('wie die Szenen');
  CueField(Tr('Automatisch weiter nach (s)'), 204, 394, 178,
    function(C: TCue): string begin Result := OptionalText(C.FollowMs) end,
    function(C: TCue; T: string): TCue begin Result := C; Result.FollowMs := OptionalMs(T) end)
    .TextHint := Tr('wartet auf GO');
  Check(B, Tr('Nach dem letzten Cue wieder von vorn beginnen'), Left0, 454, Inner, Tr('Wiederholung'),
    function(I: TShowItem): Double begin Result := Ord(TCueList(I).Wrap) end,
    procedure(I: TShowItem; V: Double) begin TCueList(I).Wrap := V > 0 end);
  FCueHint := FForm.AddLabel(B, Tr('Im Bereich "Show" schaltet GO oder die Leertaste zum nächsten Cue.'),
    Left0, 482, Inner);
  FCueHint.WordWrap := True;
  FCueHint.Height := 36;
end;

type
  TClipPut = reference to function(var C: TClip; const Text: string): Boolean;

procedure TFlowPanel.BuildTimeline;
var
  B: TPanel;

  function ClipField(const Title: string; X, Y: Integer; Move: Boolean; const Get: TFunc<TClip, string>;
    const Put: TClipPut): TEdit;
  begin
    Result := Field(B, Title, X, Y, 178, Title,
      function(I: TShowItem): string
      var
        C: TClip;
      begin
        Result := '';
        if (FClipIds <> nil) and TTimeline(I).GetClip(FClipIds[0], C) then
          Result := Get(C);
      end,
      function(I: TShowItem; Text: string): Boolean
      var
        Id: string;
        C, New: TClip;
      begin
        Result := False;
        for Id in FClipIds do
          if TTimeline(I).GetClip(Id, C) then
          begin
            New := C;
            if not Put(New, Text) then
              Exit(False);
            Result := True;
            if Move then
            begin
              // Mehrere markierte Blöcke behalten ihren Abstand
              TTimeline(I).MoveClips(FClipIds, New.StartMs - C.StartMs, 0);
              Exit;
            end;
            TTimeline(I).SetClip(New);
            if New.LengthMs <> C.LengthMs then
              TTimeline(I).Settle([Id]);
          end;
      end);
  end;

  /// Nur mit Musik sinnvoll; Tag blendet das Feld bei Lichtblöcken aus
  procedure Heading(const Text: string; Y: Integer);
  begin
    with FForm.AddLabel(B, Text, Left0, Y, Inner, False) do
      Font.Style := [fsBold];
  end;

begin
  B := FBodies[ikTimeline];
  B.Height := 610;
  FClipTitle := FForm.AddLabel(B, '', Left0, 6, 240, False);
  FClipTitle.Font.Style := [fsBold];
  FSwap := FForm.AddButton(B, Tr('Austauschen …'), '', 252, 0, 130, SwapClick);
  ClipField(Tr('Beginn'), Left0, 36, True,
    function(C: TClip): string begin Result := TimeText(C.StartMs) end,
    function(var C: TClip; const T: string): Boolean begin Result := ParseTime(T, C.StartMs) end);
  ClipField(Tr('Länge'), 204, 36, False,
    function(C: TClip): string begin Result := TimeText(C.LengthMs) end,
    function(var C: TClip; const T: string): Boolean
    begin
      Result := ParseTime(T, C.LengthMs) and (C.LengthMs >= MinClipMs);
    end);
  ClipField(Tr('Einblenden (s)'), Left0, 90, False,
    function(C: TClip): string begin Result := SecondsText(C.FadeInMs) end,
    function(var C: TClip; const T: string): Boolean
    begin
      Result := ParseSeconds(T, C.FadeInMs);
      C.FadeInMs := Min(C.FadeInMs, C.LengthMs - C.FadeOutMs);
    end);
  ClipField(Tr('Ausblenden (s)'), 204, 90, False,
    function(C: TClip): string begin Result := SecondsText(C.FadeOutMs) end,
    function(var C: TClip; const T: string): Boolean
    begin
      Result := ParseSeconds(T, C.FadeOutMs);
      C.FadeOutMs := Min(C.FadeOutMs, C.LengthMs - C.FadeInMs);
    end);
  FOffsetLabel := FForm.AddLabel(B, Tr('Beginn in der Datei'), Left0, 144, 178);
  FOffset := ClipField('', Left0, 144, False,
    function(C: TClip): string begin Result := TimeText(C.OffsetMs) end,
    function(var C: TClip; const T: string): Boolean
    begin
      Result := (C.FileName <> '') and ParseTime(T, C.OffsetMs);
    end);
  FClipVolume := Slider(B, Tr('Lautstärke'), 204, 148, 178, Tr('Lautstärke'),
    function(I: TShowItem): Double
    var
      C: TClip;
    begin
      Result := 0;
      if (FClipIds <> nil) and TTimeline(I).GetClip(FClipIds[0], C) then
        Result := C.Volume;
    end,
    procedure(I: TShowItem; V: Double)
    var
      Id: string;
      C: TClip;
    begin
      for Id in FClipIds do
        if TTimeline(I).GetClip(Id, C) then
        begin
          C.Volume := V;
          TTimeline(I).SetClip(C);
        end;
    end);

  Heading(Tr('Takt der Musik'), 210);
  FFindBeat := FForm.AddButton(B, Tr('Takt erkennen'), '', 252, 202, 130, FindBeatClick);
  Field(B, Tr('Tempo (BPM)'), Left0, 238, 112, Tr('Tempo'),
    function(I: TShowItem): string
    begin
      Result := '';
      if TTimeline(I).Bpm > 0 then
        Result := FormatFloat('0.##', TTimeline(I).Bpm);
    end,
    function(I: TShowItem; T: string): Boolean
    var
      V: Double;
    begin
      if T = '' then
        V := 0;
      Result := (T = '') or ParseNumber(T, 20, 400, V);
      if Result then
        TTimeline(I).Bpm := V;
    end).TextHint := Tr('kein Takt');
  Field(B, Tr('Erster Schlag'), 143, 238, 112, Tr('Erster Schlag'),
    function(I: TShowItem): string begin Result := TimeText(TTimeline(I).BeatOffsetMs) end,
    function(I: TShowItem; T: string): Boolean begin Result := ParseTime(T, TTimeline(I).BeatOffsetMs) end);
  Field(B, Tr('Schläge je Takt'), 270, 238, 112, Tr('Schläge je Takt'),
    function(I: TShowItem): string begin Result := TTimeline(I).BeatsPerBar.ToString end,
    function(I: TShowItem; T: string): Boolean
    begin
      Result := InRange(StrToIntDef(T, 0), 1, 16);
      if Result then
        TTimeline(I).BeatsPerBar := StrToInt(T);
    end);

  Heading(Tr('Timecode'), 302);
  Check(B, Tr('Folgt MIDI-Timecode (MTC)'), Left0, 326, 220, Tr('Timecode'),
    function(I: TShowItem): Double begin Result := Ord(TTimeline(I).Timecode) end,
    procedure(I: TShowItem; V: Double) begin TTimeline(I).Timecode := V > 0 end);
  Field(B, Tr('Timecode am Anfang'), 252, 302, 130, Tr('Timecode am Anfang'),
    function(I: TShowItem): string begin Result := TimeText(TTimeline(I).TimecodeOffsetMs) end,
    function(I: TShowItem; T: string): Boolean begin Result := ParseTime(T, TTimeline(I).TimecodeOffsetMs) end);
  FTimeNote := FForm.AddLabel(B, '', Left0, 354, Inner);
  FTimeNote.WordWrap := True;
  FTimeNote.Height := 40;

  Heading(Tr('Ton'), 406);
  Slider(B, Tr('Lautstärke der ganzen Zeitleiste'), Left0, 430, Inner, Tr('Gesamtlautstärke'),
    function(I: TShowItem): Double begin Result := TTimeline(I).Volume end,
    procedure(I: TShowItem; V: Double) begin TTimeline(I).Volume := V end);
  FForm.AddLabel(B, Tr('Ausgabe über (dieser Rechner)'), Left0, 490, 240);
  FSound := Combo(B, Left0, 510, 240);
  FSound.OnDropDown := SoundDropDown;
  FSound.OnSelect := SoundChange;
  FForm.AddLabel(B, Tr('Licht früher (ms)'), 268, 490, 114);
  FLead := FForm.AddEdit(B, 268, 510, 114);
  FLead.OnExit := LeadExit;
  FLead.Hint := Tr('Gleicht träge Scheinwerfer oder eine verzögerte Tonanlage aus; negativ = später');
  FLead.ShowHint := True;
end;

procedure TFlowPanel.BuildAudio;
var
  B: TPanel;
  S: TPcdSlider;
begin
  B := FBodies[ikAudio];
  B.Height := 330;
  FForm.AddLabel(B, Tr('Datei'), Left0, 4, 100);
  FAudioFile := FForm.AddLabel(B, '', Left0, 26, Inner, False);
  FAudioFile.ShowAccelChar := False;
  FAudioFile.EllipsisPosition := epPathEllipsis;
  FAudioFile.ShowHint := True;
  FForm.AddButton(B, Tr('Datei wählen …'), IcOpen, Left0, 52, 170, ChooseFileClick);
  Slider(B, Tr('Grundlautstärke'), Left0, 104, Inner, Tr('Lautstärke'),
    function(I: TShowItem): Double begin Result := TAudioScene(I).Volume end,
    procedure(I: TShowItem; V: Double) begin TAudioScene(I).Volume := V end);
  S := Slider(B, Tr('Panorama (links / rechts)'), Left0, 160, Inner, Tr('Panorama'),
    function(I: TShowItem): Double begin Result := (TAudioScene(I).Pan + 1) / 2 end,
    procedure(I: TShowItem; V: Double)
    begin
      V := V * 2 - 1;
      if Abs(V) < 0.03 then
        V := 0; // die Mitte ist leicht zu treffen
      TAudioScene(I).Pan := V;
    end);
  S.Centered := True;
  S.OnFormat :=
    function(V: Double): string
    var
      P: Integer;
    begin
      P := Round((V * 2 - 1) * 100);
      if P < 0 then
        Result := Format('L %d %%', [-P])
      else if P > 0 then
        Result := Format('R %d %%', [P])
      else
        Result := Tr('Mitte');
    end;
  FAudioInfo := FForm.AddLabel(B, '', Left0, 222, Inner);
  FAudioInfo.WordWrap := True;
  FAudioInfo.ShowAccelChar := False;
  FAudioInfo.Height := 100;
end;

/// Uhrzeiten wie "18", "18:30", "18.30" oder "18:30:15"
function ParseClock(const Text: string; var At: TDateTime): Boolean;
var
  P: TArray<string>;
  N: array [0 .. 2] of Integer;
  I: Integer;
  T: TDateTime;
begin
  Result := False;
  P := Text.Replace('.', ':').Replace(',', ':').Split([':']);
  if (P = nil) or (Length(P) > 3) then
    Exit;
  FillChar(N, SizeOf(N), 0);
  for I := 0 to High(P) do
    if not TryStrToInt(Trim(P[I]), N[I]) or not InRange(N[I], 0, 59) then
      Exit;
  Result := TryEncodeTime(N[0], N[1], N[2], 0, T);
  if Result then
    At := Trunc(At) + T;
end;

/// Datum in der Schreibweise von Windows; ohne Jahr gilt der nächste solche Tag
function ParseDay(const Text: string; var At: TDateTime): Boolean;
var
  D: TDateTime;
  T: string;
begin
  T := Text.TrimRight([FormatSettings.DateSeparator]);
  if T.CountChar(FormatSettings.DateSeparator) = 1 then
  begin
    Result := TryStrToDate(T + FormatSettings.DateSeparator + YearOf(Now).ToString, D);
    if Result and (D < Date) then
      D := IncYear(D);
  end
  else
    Result := TryStrToDate(T, D);
  Result := Result and InRange(YearOf(D), 2000, 2200);
  if Result then
    At := Trunc(D) + Frac(At);
end;

/// Setzt Start oder Ende. Läge das Ende dadurch vor dem Start, rückt es mit
procedure SetMoment(S: TSchedule; Start: Boolean; At: TDateTime);
var
  Length: Double;
begin
  if not Start then
  begin
    S.StopAt := At;
    Exit;
  end;
  Length := S.StopAt - S.StartAt;
  S.StartAt := At;
  if (S.Mode = smOnce) and (CompareDateTime(S.StopAt, At) <= 0) and (Length > 0) then
    S.StopAt := At + Length;
end;

procedure TFlowPanel.BuildSchedule;
const
  Short: array [0 .. 6] of string = ('Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So');
var
  B: TPanel;
  C: TComboBox;
  I: Integer;

  procedure Moment(Start: Boolean; Y: Integer);
  begin
    Check(B, IfThen(Start, Tr('Starten'), Tr('Beenden')), Left0, Y, Inner, IfThen(Start, Tr('Starten'), Tr('Beenden')),
      function(I: TShowItem): Double
      begin
        Result := Ord(IfThen(Start, Ord(TSchedule(I).StartOn), Ord(TSchedule(I).StopOn)));
      end,
      procedure(I: TShowItem; V: Double)
      begin
        if Start then
          TSchedule(I).StartOn := V > 0
        else
          TSchedule(I).StopOn := V > 0;
      end);
    FForm.AddLabel(B, Tr('Uhrzeit'), Left0, Y + 26, 100);
    FTimes[Start] := FForm.AddEdit(B, Left0, Y + 46, 100);
    FTimes[Start].OnExit := TextExit;
    BindText(B, FTimes[Start], Tr('Uhrzeit'),
      function(I: TShowItem): string
      begin
        Result := ClockText(IfThen(Start, TSchedule(I).StartAt, TSchedule(I).StopAt));
      end,
      function(I: TShowItem; T: string): Boolean
      var
        At: TDateTime;
      begin
        At := IfThen(Start, TSchedule(I).StartAt, TSchedule(I).StopAt);
        Result := ParseClock(T, At);
        if Result then
          SetMoment(TSchedule(I), Start, At);
      end);
    FDateLabels[Start] := FForm.AddLabel(B, Tr('Datum'), 136, Y + 26, 200);
    FDates[Start] := FForm.AddEdit(B, 136, Y + 46, 190);
    FDates[Start].OnExit := TextExit;
    BindText(B, FDates[Start], Tr('Datum'),
      function(I: TShowItem): string
      begin
        Result := DateToStr(IfThen(Start, TSchedule(I).StartAt, TSchedule(I).StopAt));
      end,
      function(I: TShowItem; T: string): Boolean
      var
        At: TDateTime;
      begin
        At := IfThen(Start, TSchedule(I).StartAt, TSchedule(I).StopAt);
        Result := ParseDay(T, At);
        if Result then
          SetMoment(TSchedule(I), Start, At);
      end);
    FDatePicks[Start] := FForm.AddButton(B, '', IcCalendar, 338, Y + 42, 44, DatePickClick);
    FDatePicks[Start].Tag := Ord(Start);
    FDatePicks[Start].Hint := Tr('Kalender öffnen');
    FDatePicks[Start].ShowHint := True;
  end;

begin
  B := FBodies[ikSchedule];
  B.Height := 470;
  FForm.AddLabel(B, Tr('Schaltet'), Left0, 0, 200);
  FTarget := FForm.AddButton(B, '', '', Left0, 20, Inner, TargetItemClick);
  FForm.AddLabel(B, Tr('Wie oft?'), Left0, 66, 200);
  C := Combo(B, Left0, 86, 226);
  C.Items.Add(Tr('Einmal'));
  C.Items.Add(Tr('Jeden Tag'));
  C.Items.Add(Tr('An bestimmten Wochentagen'));
  C.OnChange := ChoiceChange;
  BindValue(B, C, Tr('Wie oft?'),
    function(I: TShowItem): Double begin Result := Ord(TSchedule(I).Mode) end,
    procedure(I: TShowItem; V: Double) begin TSchedule(I).Mode := TScheduleMode(Round(V)) end);
  for I := 0 to 6 do
  begin
    FDays[I] := FForm.AddButton(B, Tr(Short[I]), '', Left0 + I * 53, 124, 48, DayClick);
    FDays[I].Tag := I;
  end;
  Moment(True, 172);
  Moment(False, 262);
  FScheduleNote := FForm.AddLabel(B, '', Left0, 352, Inner);
  FScheduleNote.WordWrap := True;
  FScheduleNote.Height := 110;
end;

procedure TFlowPanel.RefreshSchedule(S: TSchedule);
var
  Target: TShowItem;
  I: Integer;
  Start: Boolean;
begin
  Target := FController.Engine.Project.FindItem(S.ItemId);
  if Target = nil then
    FTarget.Caption := Tr('Auswählen …')
  else
    FTarget.Caption := Target.Name;
  for I := 0 to 6 do
  begin
    FDays[I].Visible := S.Mode = smWeekly;
    FDays[I].Down := S.Days and (1 shl I) <> 0;
  end;
  for Start in [False, True] do
  begin
    FTimes[Start].Enabled := (Start and S.StartOn) or (not Start and S.StopOn);
    FDates[Start].Enabled := FTimes[Start].Enabled;
    FDatePicks[Start].Enabled := FTimes[Start].Enabled;
    FDates[Start].Visible := S.Mode = smOnce;
    FDateLabels[Start].Visible := S.Mode = smOnce;
    FDatePicks[Start].Visible := S.Mode = smOnce;
  end;
  ShowScheduleNote(S);
end;

procedure TFlowPanel.ShowScheduleNote(S: TSchedule);
var
  Text: string;
  At: TDateTime;
  Start, Good: Boolean;
begin
  Good := False;
  Text := FController.Engine.ScheduleError(S.Id);
  if Text <> '' then
    // Meldung beim letzten Schalten
  else if FController.Engine.Project.FindItem(S.ItemId) = nil then
    Text := Tr('Wähle oben aus, was geschaltet werden soll.')
  else if not S.StartOn and not S.StopOn then
    Text := Tr('Stelle eine Zeit zum Starten oder Beenden ein.')
  else if (S.Mode = smOnce) and S.StartOn and S.StopOn and (CompareDateTime(S.StopAt, S.StartAt) <= 0) then
    Text := Tr('Das Ende liegt vor dem Start.')
  else if not S.NextEvent(FController.Engine.Clock, At, Start) then
    Text := IfThen(S.Mode = smWeekly, Tr('Wähle mindestens einen Wochentag aus.'),
      Tr('Die eingestellte Zeit ist schon vorbei.'))
  else if not S.Enabled then
    Text := Tr('Ausgeschaltet: Zu den eingestellten Zeiten passiert nichts.')
  else
  begin
    Good := True;
    Text := Format(IfThen(Start, Tr('Nächster Start: %s'), Tr('Nächstes Ende: %s')), [FController.DayTimeText(At)]) +
      sLineBreak + Tr('PC_DIMMER muss dann laufen und dieses Projekt geöffnet haben. Der PC geht bis dahin ' +
      'nicht von selbst in den Ruhezustand.');
  end;
  if FScheduleNote.Caption <> Text then
    FScheduleNote.Caption := Text;
  FScheduleNote.Font.Color := IfThen(Good, ColDim, ColWarn);
end;

procedure TFlowPanel.TargetItemClick(Sender: TObject);
var
  Ids: TArray<string>;
begin
  if not(Current is TSchedule) then
    Exit;
  Ids := [TSchedule(Current).ItemId];
  if ChooseItems(FController, Tr('Was soll zu festen Zeiten laufen?'), [ikScene .. ikAudio], False, Ids) and (Ids <> nil) then
    Modify(Tr('Schaltet'), '', procedure(I: TShowItem) begin TSchedule(I).ItemId := Ids[0] end);
end;

procedure TFlowPanel.DayClick(Sender: TObject);
var
  Bit: Integer;
begin
  Bit := 1 shl TPcdButton(Sender).Tag;
  Modify(Tr('Wochentage'), '', procedure(I: TShowItem) begin TSchedule(I).Days := TSchedule(I).Days xor Bit end);
end;

procedure TFlowPanel.DatePickClick(Sender: TObject);
var
  Start: Boolean;
  At: TDateTime;
begin
  if not(Current is TSchedule) then
    Exit;
  Start := TPcdButton(Sender).Tag = 1;
  At := IfThen(Start, TSchedule(Current).StartAt, TSchedule(Current).StopAt);
  if PickDate(At) then
    Modify(Tr('Datum'), '', procedure(I: TShowItem) begin SetMoment(TSchedule(I), Start, At) end);
end;

procedure TFlowPanel.RefreshAudio(A: TAudioScene);
var
  D: IAudioData;
  Text: string;
begin
  FAudioFile.Hint := A.FileName;
  FAudioFile.Font.Color := ColText;
  Text := Tr('Die Szene spielt die Datei einmal ab und ändert kein Licht. Sie lässt sich starten wie jede ' +
    'andere Szene: im Bereich "Show", in Cuelisten und über die Fernbedienung.');
  if A.FileName = '' then
    FAudioFile.Caption := Tr('noch keine Datei')
  else
  begin
    FAudioFile.Caption := ExtractFileName(A.FileName);
    D := FController.Engine.AudioFile(A.FileName);
    if D = nil then
    begin
      FAudioFile.Font.Color := ColWarn;
      Text := Tr('Die Datei wurde nicht gefunden: ') + A.FileName;
    end
    else if D.Data.State = asFailed then
    begin
      FAudioFile.Font.Color := ColWarn;
      Text := D.Data.Error;
    end;
  end;
  FAudioInfo.Caption := Text;
end;

procedure TFlowPanel.ChooseFileClick(Sender: TObject);
var
  Files: TArray<string>;
  Item: TShowItem;
begin
  Item := Current;
  if not(Item is TAudioScene) then
    Exit;
  Files := ChooseAudioFiles(FForm, False);
  if Files <> nil then
    Modify(Tr('Datei'), '', procedure(I: TShowItem) begin TAudioScene(I).FileName := Files[0] end);
end;

procedure TFlowPanel.SetClipIds(const Value: TArray<string>);
begin
  FClipIds := Value;
  Refresh;
end;

procedure TFlowPanel.RefreshTimeline(T: TTimeline);
var
  C: TClip;
  Item: TShowItem;
  Audio, Any: Boolean;
  B: TBind;
begin
  Any := (FClipIds <> nil) and T.GetClip(FClipIds[0], C);
  Audio := Any and (C.FileName <> '');
  if not Any then
    FClipTitle.Caption := Tr('Kein Block markiert')
  else if Length(FClipIds) > 1 then
    FClipTitle.Caption := Format(Tr('%d Blöcke'), [Length(FClipIds)])
  else if Audio then
    FClipTitle.Caption := ExtractFileName(C.FileName)
  else
  begin
    Item := FController.Engine.Project.FindItem(C.ItemId);
    if Item <> nil then
      FClipTitle.Caption := Item.Name;
  end;
  FSwap.Visible := Any and not Audio;
  FOffsetLabel.Visible := Audio;
  FOffset.Visible := Audio;
  FClipVolume.Visible := Audio;
  for B in FBinds do
    if (B.Body = FBodies[ikTimeline]) and (B.Control is TEdit) and (B.Control.Top < FOffset.Top) then
      B.Control.Enabled := Any;
  FFindBeat.Enabled := T.HasAudio;
  FTimeNote.Caption := IfThen(T.Timecode, Tr('Der MIDI-Eingang muss unter "Fernbedienung" eingeschaltet sein. Nach dem ' +
    'Starten wartet die Zeitleiste auf den Timecode.'), Tr('Die Zeitleiste läuft nach ihrer eigenen Uhr.'));
  if FSound.Items.Count = 0 then
    SoundDropDown(nil);
  if not FLead.Focused then
    FLead.Text := FController.Engine.LightLeadMs.ToString;
end;

procedure TFlowPanel.SwapClick(Sender: TObject);
var
  Ids: TArray<string>;
  C: TClip;
begin
  if (FClipIds = nil) or not(Current is TTimeline) or not TTimeline(Current).GetClip(FClipIds[0], C) then
    Exit;
  Ids := [C.ItemId];
  if ChooseItems(FController, Tr('Szene oder Ablauf'), ClipKinds, False, Ids) and (Ids <> nil) then
    Modify(Tr('Block austauschen'), '',
      procedure(I: TShowItem)
      var
        Id: string;
        C: TClip;
      begin
        for Id in FClipIds do
          if TTimeline(I).GetClip(Id, C) and (C.ItemId <> '') then
          begin
            C.ItemId := Ids[0];
            TTimeline(I).SetClip(C);
          end;
      end);
end;

procedure TFlowPanel.FindBeatClick(Sender: TObject);
begin
  Screen.Cursor := crHourGlass;
  try
    FController.FindBeat(FItemId);
  finally
    Screen.Cursor := crDefault;
  end;
end;

procedure TFlowPanel.SoundDropDown(Sender: TObject);
var
  D: TAudioDevice;
begin
  FSoundIds := [''];
  FSound.Items.Clear;
  FSound.Items.Add(Tr('Standardgerät von Windows'));
  for D in AudioDevices do
  begin
    FSoundIds := FSoundIds + [D.Id];
    FSound.Items.Add(D.Name);
  end;
  FSound.ItemIndex := Max(0, IndexText(FController.Engine.AudioDevice, FSoundIds));
end;

procedure TFlowPanel.SoundChange(Sender: TObject);
begin
  if not InRange(FSound.ItemIndex, 0, High(FSoundIds)) then
    Exit;
  FController.Engine.AudioDevice := FSoundIds[FSound.ItemIndex];
  if Assigned(FOnSound) then
    FOnSound(Self);
end;

procedure TFlowPanel.LeadExit(Sender: TObject);
var
  V: Integer;
begin
  if TryStrToInt(Trim(FLead.Text), V) and InRange(V, -1000, 1000) then
    FController.Engine.LightLeadMs := V
  else
    MessageBeep(MB_ICONWARNING);
  FLead.Text := FController.Engine.LightLeadMs.ToString;
  if Assigned(FOnSound) then
    FOnSound(Self);
end;

{ --- Anzeige --- }

procedure TFlowPanel.SetItemId(const Value: string);
begin
  if FItemId <> Value then
  begin
    FItemId := Value;
    FClipIds := nil;
    FSteps.SetSelection(['0']);
    FCues.SetSelection(['0']);
    FNodes.SetSelection(['0']);
    FScroll.VertScrollBar.Position := 0;
  end;
  Refresh;
end;

procedure TFlowPanel.SetActive(Value: Boolean);
begin
  FActive := Value;
  Refresh;
end;

procedure TFlowPanel.RefreshLists(Item: TShowItem);
var
  List: TArray<TPcdItem>;
  P: TPcdItem;
  I: Integer;
  Id: string;
  Other: TShowItem;
  Names: string;
begin
  case Item.Kind of
    ikSequence:
      begin
        for I := 0 to High(TSequence(Item).Steps) do
          with TSequence(Item).Steps[I] do
          begin
            P := Default(TPcdItem);
            P.Id := I.ToString;
            Names := '';
            for Id in SceneIds do
            begin
              Other := FController.Engine.Project.FindItem(Id);
              if Other <> nil then
                Names := Names + IfThen(Names <> '', ' + ') + Other.Name;
            end;
            P.Title := Format('%d  %s', [I + 1, IfThen(Name <> '', Name, IfThen(Names <> '', Names, Tr('leer')))]);
            if TSequence(Item).OnBeat then
              P.Sub := Format(Tr('%s Schläge'), [FormatFloat('0.###', Beats)])
            else
              P.Sub := Format(Tr('%s s überblenden, %s s halten'), [SecondsText(FadeMs), SecondsText(HoldMs)]);
            P.Colors := FController.StepColors(TSequence(Item).Steps[I]);
            P.Progress := 1;
            List := List + [P];
          end;
        FSteps.SetItems(List);
        FLength.Caption := Format(Tr('Durchlauf: %.1f s'),
          [SequenceLength(TSequence(Item), FController.Engine.Kernel.Bpm) / 1000]);
      end;
    ikNodes:
      begin
        for I := 0 to High(TNodeSet(Item).Nodes) do
        begin
          P := Default(TPcdItem);
          P.Id := I.ToString;
          P.Title := TNodeSet(Item).Nodes[I].Name;
          P.Colors := [TRGB.FromInt(TNodeSet(Item).Nodes[I].Color)];
          List := List + [P];
        end;
        FNodes.SetItems(List);
        if (Row(FNodes) < 0) and (List <> nil) then
          FNodes.SetSelection(['0']);
      end;
    ikCueList:
      begin
        for I := 0 to High(TCueList(Item).Cues) do
          with TCueList(Item).Cues[I] do
          begin
            P := Default(TPcdItem);
            P.Id := I.ToString;
            P.Icon := IcPlay;
            P.Title := Format('%d  %s', [I + 1, Name]);
            Names := '';
            for Id in ItemIds do
            begin
              Other := FController.Engine.Project.FindItem(Id);
              if Other <> nil then
              begin
                Names := Names + IfThen(Names <> '', ', ') + Other.Name;
                P.Colors := P.Colors + FController.ItemColors(Other);
              end;
            end;
            if Length(P.Colors) > 5 then
              SetLength(P.Colors, 5);
            P.Sub := IfThen(Names <> '', Names, Tr('dunkel'));
            if FollowMs >= 0 then
              P.Sub := '→ ' + SecondsText(FollowMs) + ' s · ' + P.Sub;
            P.Progress := 1;
            List := List + [P];
          end;
        FCues.SetItems(List);
      end;
  end;
end;

procedure TFlowPanel.Refresh;
var
  Item, Other: TShowItem;
  K: TItemKind;
  T: TEffectTarget;
  S: TEffectShape;
  B: TBind;
  Cats: TStringList;
  Text: string;
  E: TEffect;
  Ids: TArray<string>;
  I: Integer;
begin
  Item := Current;
  FView.Effect := nil;
  FEmpty.Visible := Item = nil;
  FScroll.Visible := Item <> nil;
  if Item = nil then
  begin
    FStage.EditNodes('', -1);
    Exit;
  end;
  FUpdating := True;
  try
    // alTop stapelt nach der Position, deshalb gezielt von oben nach unten einblenden
    for K := ikSequence to High(TItemKind) do
      FBodies[K].Visible := K = Item.Kind;
    FFixturePart.Visible := Item.Kind in [ikEffect, ikNodes];
    if FFixturePart.Visible then
      FFixturePart.Top := FBodies[Item.Kind].Top + FBodies[Item.Kind].Height;
    FHead.Top := -FScroll.VertScrollBar.Position;
    FKind.Caption := Tr(ItemKindNames[Item.Kind]);
    FFadeLabel.Visible := Item.Kind in [ikEffect, ikNodes, ikAudio];
    FFadeEdit.Visible := FFadeLabel.Visible;
    // Eine Cueliste nutzt die Zeiten ihrer Szenen
    FReleaseLabel.Visible := not(Item.Kind in [ikCueList, ikSchedule]);
    FReleaseEdit.Visible := FReleaseLabel.Visible;
    FReleaseEdit.Left := FFadeEdit.Left + IfThen(FFadeEdit.Visible, MulDiv(FFadeEdit.Width, 120, 106));
    FReleaseLabel.Left := FReleaseEdit.Left;
    if Item is TTimeline then
      RefreshTimeline(TTimeline(Item));
    if Item is TAudioScene then
      RefreshAudio(TAudioScene(Item));
    if Item is TSchedule then
      RefreshSchedule(TSchedule(Item));
    RefreshLists(Item);

    for B in FBinds do
    begin
      if (B.Body <> FHead) and (B.Body <> FBodies[Item.Kind]) and
        not((Item.Kind = ikEffect) and (B.Body.Parent = FBodies[ikEffect])) then
        Continue;
      if Assigned(B.GetText) then
      begin
        Text := B.GetText(Item);
        if B.Control is TComboBox then
        begin
          Cats := TStringList.Create;
          try
            for Other in FController.Engine.Project.AllItems do
              if (Other.Category <> '') and (Cats.IndexOf(Other.Category) < 0) then
                Cats.Add(Other.Category);
            if not TComboBox(B.Control).Items.Equals(Cats) then
              TComboBox(B.Control).Items.Assign(Cats);
          finally
            Cats.Free;
          end;
          TComboBox(B.Control).Text := Text;
        end
        else if not(TEdit(B.Control).Focused and TEdit(B.Control).Modified) then
          TEdit(B.Control).Text := Text;
      end
      else if B.Control is TPcdSlider then
      begin
        if not TPcdSlider(B.Control).IsDragging then
          TPcdSlider(B.Control).Value := B.GetValue(Item);
      end
      else if B.Control is TCheckBox then
        TCheckBox(B.Control).Checked := B.GetValue(Item) > 0
      else
        TComboBox(B.Control).ItemIndex := Round(B.GetValue(Item));
    end;

    Ids := nil;
    if Item.Kind = ikEffect then
    begin
      E := TEffect(Item);
      for T := Low(TEffectTarget) to High(TEffectTarget) do
      begin
        FTargets[T].Down := T = E.Target;
        FParts[T].Visible := T = E.Target;
      end;
      FShape.Items.BeginUpdate;
      try
        FShape.Items.Clear;
        for S in EffectShapesFor[E.Target] do
          FShape.Items.AddObject(Tr(EffectShapeNames[S]), TObject(Ord(S)));
        FShape.ItemIndex := FShape.Items.IndexOfObject(TObject(Ord(E.Shape)));
      finally
        FShape.Items.EndUpdate;
      end;
      FEffectColors.Colors := [E.Color1, E.Color2];
      FEffectColors.Visible := E.Shape in [esTwoColors, esChase];
      FChaseWidth.Visible := E.Shape = esChase;
      FPixelCheck.Enabled := E.Target <> etPosition;
      FEffectColors.Invalidate;
      FCommon.Visible := E.Target <> etMood;
      if E.Target = etMood then
      begin
        FMoodHint.Caption := Tr(Moods[E.Shape].Hint);
        if E.Shape in OneShotMoods then
          FMoodHint.Caption := Tr(Moods[E.Shape].Hint) + Tr(' und bleibt so (Vorschau schneller)');
        FMoodColors.MaxCount := Moods[E.Shape].ColorCount;
        FMoodColors.MinCount := FMoodColors.MaxCount;
        FMoodColors.Colors := [E.Color1, E.Color2];
        SetLength(FMoodColors.Colors, FMoodColors.MaxCount);
        FMoodColors.Visible := FMoodColors.MaxCount > 0;
        FMoodColors.Invalidate;
        FMoodSame.Visible := not(E.Shape in OneShotMoods);
        FMoodStrength.Visible := FMoodSame.Visible;
        FMoodTempo.Visible := FMoodSame.Visible;
        FMoodLength.Visible := not FMoodSame.Visible;
        FMoodLengthLabel.Visible := FMoodLength.Visible;
        FMoodBeat.Visible := E.Shape = esDisco;
      end;
      FView.Effect := E;
      FView.Reload;
      Ids := E.FixtureIds;
    end;
    I := -1;
    if Item.Kind = ikNodes then
    begin
      Ids := TNodeSet(Item).FixtureIds;
      I := Row(FNodes);
      if (I >= 0) and (I <= High(TNodeSet(Item).Nodes)) then
        FPicker.ShowColor(TRGB.FromInt(TNodeSet(Item).Nodes[I].Color));
    end;
    if FActive and (Item.Kind = ikNodes) then
      FStage.EditNodes(Item.Id, I)
    else
      FStage.EditNodes('', -1);
    if (Item.Kind = ikNodes) and (Ids = nil) then
      FFixtures.Caption := Tr('Wirkt auf alle Geräte')
    else
      FFixtures.Caption := Format(Tr('Wirkt auf %d Geräte'), [Length(Ids)]);
  finally
    FUpdating := False;
  end;
end;

procedure TFlowPanel.UpdateLive(const Playing: TArray<TPlaybackInfo>);
var
  Item: TShowItem;
  I, Step: Integer;
  P: TPlaybackInfo;
  Active: Boolean;
  Now: UInt64;
  Text: string;
begin
  Item := Current;
  if Item = nil then
    Exit;
  Active := FController.Engine.IsActive(Item.Id);
  if Item is TSchedule then
    Text := IfThen(Active, Tr('Ausschalten'), Tr('Einschalten'))
  else
    Text := IfThen(Active, Tr('Beenden'), Tr('Starten'));
  if (FStart.Down <> Active) or (FStart.Caption <> Text) then
  begin
    FStart.Down := Active;
    FStart.Caption := Text;
    FStart.Icon := IfThen(Active, IcStop, IcPlay);
    FStart.Style := TPcdButtonStyle(IfThen(Active, Ord(bsNormal), Ord(bsPrimary)));
  end;
  Now := GetTickCount64;
  case Item.Kind of
    ikSequence:
      begin
        Step := -1;
        for P in Playing do
          if (P.Id = Item.Id) and not P.Releasing then
            Step := P.Step;
        for I := 0 to High(TSequence(Item).Steps) do
          FSteps.SetActive(I.ToString, I = Step, 1);
      end;
    ikCueList:
      begin
        Step := FController.Engine.CueIndex(Item.Id);
        for I := 0 to High(TCueList(Item).Cues) do
          FCues.SetActive(I.ToString, I = Step, 1);
      end;
    ikAudio:
      if Active and (FController.Engine.TimelineError(Item.Id) <> '') then
        FAudioInfo.Caption := FController.Engine.TimelineError(Item.Id);
    ikSchedule: ShowScheduleNote(TSchedule(Item));
    ikEffect:
      if FLastTick > 0 then
        FView.Advance(Min(200, Now - FLastTick), FController.Engine.Kernel.Bpm);
  end;
  FLastTick := Now;
end;

procedure TFlowPanel.WheelScroll(Delta: Integer);
begin
  FScroll.VertScrollBar.Position := FScroll.VertScrollBar.Position - MulDiv(Delta, 60, WHEEL_DELTA);
end;

{ --- Aktionen --- }

procedure TFlowPanel.StartClick(Sender: TObject);
begin
  if Current <> nil then
    FController.ToggleItem(FItemId);
end;

procedure TFlowPanel.SelectionChange(Sender: TObject);
begin
  Refresh;
end;

procedure TFlowPanel.AddScenesClick(Sender: TObject);
var
  Ids: TArray<string>;
  N, I: Integer;
  Rows: TArray<Integer>;
begin
  if not ChooseItems(FController, Tr('Szenen als Schritte einfügen'), [ikScene], True, Ids) or (Ids = nil) then
    Exit;
  N := Length(TSequence(Current).Steps);
  FController.AddSteps(FItemId, Ids);
  for I := N to N + High(Ids) do
    Rows := Rows + [I];
  SelectRows(FSteps, Rows);
end;

procedure TFlowPanel.AddValuesClick(Sender: TObject);
begin
  SelectRows(FSteps, [FController.RecordStep(FItemId)]);
end;

procedure TFlowPanel.LoadStepClick(Sender: TObject);
begin
  if Row(FSteps) >= 0 then
    FController.LoadStep(FItemId, Row(FSteps));
end;

procedure TFlowPanel.ReplaceStepClick(Sender: TObject);
begin
  if Row(FSteps) >= 0 then
    FController.RecordStep(FItemId, Row(FSteps));
end;

procedure TFlowPanel.MoveClick(Sender: TObject);
var
  List: TPcdList;
  A, B: Integer;
begin
  if Current = nil then
    Exit;
  List := FSteps;
  if Current.Kind = ikCueList then
    List := FCues;
  A := Row(List);
  B := A + TPcdButton(Sender).Tag;
  if (A < 0) or (B < 0) then
    Exit;
  Modify(Tr('Reihenfolge'), '',
    procedure(I: TShowItem)
    var
      S: TSequenceStep;
      C: TCue;
    begin
      if I is TSequence then
      begin
        if B > High(TSequence(I).Steps) then
          B := A;
        S := TSequence(I).Steps[A];
        TSequence(I).Steps[A] := TSequence(I).Steps[B];
        TSequence(I).Steps[B] := S;
      end
      else
      begin
        if B > High(TCueList(I).Cues) then
          B := A;
        C := TCueList(I).Cues[A];
        TCueList(I).Cues[A] := TCueList(I).Cues[B];
        TCueList(I).Cues[B] := C;
      end;
    end);
  SelectRows(List, [B]);
end;

procedure TFlowPanel.RemoveClick(Sender: TObject);
var
  List: TPcdList;
  First: Integer;
begin
  if Current = nil then
    Exit;
  case Current.Kind of
    ikSequence: List := FSteps;
    ikNodes: List := FNodes;
  else
    List := FCues;
  end;
  First := Row(List);
  if First < 0 then
    Exit;
  Modify(Tr('Löschen'), '',
    procedure(I: TShowItem)
    var
      K: Integer;
      Ids: TStringList;
    begin
      Ids := TStringList.Create;
      try
        Ids.AddStrings(List.Selection);
        for K := 1000 downto 0 do
          if Ids.IndexOf(K.ToString) >= 0 then
            case I.Kind of
              ikSequence: if K <= High(TSequence(I).Steps) then Delete(TSequence(I).Steps, K, 1);
              ikNodes: if K <= High(TNodeSet(I).Nodes) then Delete(TNodeSet(I).Nodes, K, 1);
              ikCueList: if K <= High(TCueList(I).Cues) then Delete(TCueList(I).Cues, K, 1);
            end;
      finally
        Ids.Free;
      end;
    end);
  SelectRows(List, [Max(0, First - 1)]);
end;

procedure TFlowPanel.TargetClick(Sender: TObject);
const
  First: array [TEffectTarget] of TEffectShape = (esCircle, esWave, esRainbow, esFire);
var
  T: TEffectTarget;
begin
  T := TEffectTarget(TPcdButton(Sender).Tag);
  if (Current is TEffect) and (TEffect(Current).Target <> T) then
    Modify(Tr('Art'), '',
      procedure(I: TShowItem)
      var
        Plain: TEffect;
      begin
        if T = etMood then
          TEffect(I).SetMood(First[T])
        else
        begin
          if TEffect(I).Target = etMood then
          begin
            // Tempo und Farben einer Stimmung passen nicht zu den einfachen Effekten
            Plain := TEffect.Create;
            TEffect(I).Low := Plain.Low;
            TEffect(I).Color1 := Plain.Color1;
            TEffect(I).Color2 := Plain.Color2;
            TEffect(I).Spread := Plain.Spread;
            TEffect(I).CycleMs := Plain.CycleMs;
            TEffect(I).CycleBeats := Plain.CycleBeats;
            TEffect(I).OnBeat := False;
            TEffect(I).Speed := 1;
            Plain.Free;
          end;
          TEffect(I).Target := T;
          TEffect(I).Shape := First[T];
        end;
      end);
end;

procedure TFlowPanel.ShapeChange(Sender: TObject);
var
  S: TEffectShape;
begin
  if FUpdating or (FShape.ItemIndex < 0) then
    Exit;
  S := TEffectShape(Integer(FShape.Items.Objects[FShape.ItemIndex]));
  Modify(Tr('Form'), '',
    procedure(I: TShowItem)
    var
      High: Double;
    begin
      if TEffect(I).Target = etMood then
      begin
        High := TEffect(I).High;
        TEffect(I).SetMood(S);
        TEffect(I).High := High;
      end
      else
      begin
        if (S = esChase) and (TEffect(I).Shape <> S) then
        begin
          // Ein Lauflicht soll gleich als solches zu erkennen sein
          TEffect(I).Color2 := 0;
          TEffect(I).Order := eoAcross;
        end;
        TEffect(I).Shape := S;
      end;
    end);
end;

procedure TFlowPanel.ViewPoints(Sender: TObject);
begin
  Modify(Tr('Figur'), '', procedure(I: TShowItem) begin TEffect(I).Points := Copy(FView.Points) end);
end;

procedure TFlowPanel.EffectColorsChange(Sender: TObject);
var
  Colors: TArray<Integer>;
begin
  Colors := TColorRow(Sender).Colors;
  Modify(Tr('Farben'), '',
    procedure(I: TShowItem)
    begin
      TEffect(I).Color1 := Colors[0];
      if Length(Colors) > 1 then
        TEffect(I).Color2 := Colors[1];
    end);
end;

procedure TFlowPanel.UseSelectionClick(Sender: TObject);
var
  F: TFixture;
  Ids: TArray<string>;
begin
  for F in FController.SelectedFixtures do
    Ids := Ids + [F.Id];
  if Ids = nil then
    raise EPCDError.Create(Tr('Wähle zuerst auf der Bühne die Geräte aus.'));
  Modify(Tr('Geräte'), '',
    procedure(I: TShowItem)
    begin
      if I is TEffect then
        TEffect(I).FixtureIds := Ids
      else
        TNodeSet(I).FixtureIds := Ids;
    end);
end;

procedure TFlowPanel.AllFixturesClick(Sender: TObject);
begin
  Modify(Tr('Geräte'), '',
    procedure(I: TShowItem)
    var
      F: TFixture;
      Ids: TArray<string>;
    begin
      if I is TNodeSet then
        TNodeSet(I).FixtureIds := nil
      else
      begin
        for F in FController.Engine.Project.Fixtures do
          Ids := Ids + [F.Id];
        TEffect(I).FixtureIds := Ids;
      end;
    end);
end;

procedure TFlowPanel.ShowFixturesClick(Sender: TObject);
begin
  if Current is TEffect then
    FController.Select(TEffect(Current).FixtureIds)
  else if Current is TNodeSet then
    if TNodeSet(Current).FixtureIds = nil then
      FController.SelectAll
    else
      FController.Select(TNodeSet(Current).FixtureIds);
end;

procedure TFlowPanel.AddNodeClick(Sender: TObject);
const
  Palette: array [0 .. 5] of Integer = ($FF4000, $0040FF, $00FF40, $FF00A0, $FFC000, $00E0FF);
var
  N: TLightNode;
  Count: Integer;
begin
  Count := Length(TNodeSet(Current).Nodes);
  N := Default(TLightNode);
  N.Name := Tr('Punkt ') + (Count + 1).ToString;
  N.X := 2 + (Count * 3) mod 9;
  N.Y := 4;
  N.Radius := 4;
  N.Level := 1;
  N.Color := Palette[Count mod Length(Palette)];
  Modify(Tr('Lichtpunkt'), '', procedure(I: TShowItem) begin TNodeSet(I).Nodes := TNodeSet(I).Nodes + [N] end);
  SelectRows(FNodes, [Count]);
end;

procedure TFlowPanel.PickerColor(Sender: TObject; const C: TRGB);
var
  R, V: Integer;
begin
  R := Row(FNodes);
  V := C.ToInt;
  if (Current is TNodeSet) and InRange(R, 0, High(TNodeSet(Current).Nodes)) then
    Modify(Tr('Farbe'), Tr('Farbe') + R.ToString, procedure(I: TShowItem) begin TNodeSet(I).Nodes[R].Color := V end);
end;

procedure TFlowPanel.NodeClicked(Index: Integer);
begin
  SelectRows(FNodes, [Index]);
end;

procedure TFlowPanel.NodeMoved(Index: Integer; X, Y: Double);
begin
  Modify(Tr('Lichtpunkt verschieben'), 'Bewegen' + Index.ToString,
    procedure(I: TShowItem)
    begin
      if (I is TNodeSet) and InRange(Index, 0, High(TNodeSet(I).Nodes)) then
      begin
        TNodeSet(I).Nodes[Index].X := X;
        TNodeSet(I).Nodes[Index].Y := Y;
      end;
    end);
end;

procedure TFlowPanel.RecordCueClick(Sender: TObject);
begin
  SelectRows(FCues, [FController.RecordCue(FItemId)]);
end;

procedure TFlowPanel.ReplaceCueClick(Sender: TObject);
begin
  if Row(FCues) >= 0 then
    FController.RecordCue(FItemId, Row(FCues));
end;

procedure TFlowPanel.CueItemsClick(Sender: TObject);
var
  Ids: TArray<string>;
  R: Integer;
begin
  R := Row(FCues);
  if R >= 0 then
    Ids := TCueList(Current).Cues[R].ItemIds;
  if not ChooseItems(FController, Tr('Was läuft in diesem Cue?'), [ikScene, ikSequence, ikEffect, ikNodes], True, Ids) then
    Exit;
  Modify(Tr('Inhalt des Cues'), '',
    procedure(I: TShowItem)
    begin
      if R < 0 then
      begin
        R := Length(TCueList(I).Cues);
        TCueList(I).Cues := TCueList(I).Cues + [TCue.Create(Tr('Cue ') + (R + 1).ToString)];
      end;
      TCueList(I).Cues[R].ItemIds := Ids;
    end);
  SelectRows(FCues, [R]);
end;

procedure TFlowPanel.CueJumpClick(Sender: TObject; const Id: string);
begin
  SelectRows(FCues, [StrToInt(Id)]);
  FController.Engine.CueJump(FItemId, StrToInt(Id));
end;

{ --- Lauflicht-Assistent --- }

type
  TChaserForm = class(TPcdDialog)
  protected
    procedure Build; override;
    procedure Accept; override;
  public
    NameEdit, FadeEdit, HoldEdit, WidthEdit: TEdit;
    Pattern: TComboBox;
    Colors, Back: TColorRow;
    Cells: TCheckBox;
    Info: TLabel;
  end;

procedure TChaserForm.Build;
var
  P: TChaserPattern;
begin
  Setup(Tr('Lauflicht-Assistent'), 460, 392);
  Info := AddLabel(Self, '', 20, 14, 420, False);
  AddLabel(Self, Tr('Name'), 20, 44, 200);
  NameEdit := AddEdit(Self, 20, 64, 420);
  AddLabel(Self, Tr('Muster'), 20, 102, 200);
  Pattern := TComboBox.Create(Self);
  Pattern.Parent := Self;
  Pattern.Style := csDropDownList;
  Pattern.SetBounds(20, 122, 276, 27);
  Pattern.StyleElements := [seBorder];
  Pattern.Color := ColBack;
  for P := Low(TChaserPattern) to High(TChaserPattern) do
    Pattern.Items.Add(Tr(ChaserNames[P]));
  Pattern.ItemIndex := 0;
  AddLabel(Self, Tr('Gleichzeitig an'), 310, 102, 130);
  WidthEdit := AddEdit(Self, 310, 122, 130);
  WidthEdit.Text := '1';
  AddLabel(Self, Tr('Farben (Klick ändert, Rechtsklick entfernt)'), 20, 160, 300);
  Colors := TColorRow.Create(Self);
  Colors.Parent := Self;
  Colors.SetBounds(20, 180, 280, 38);
  Colors.Colors := [$FF0000];
  Colors.MinCount := 1;
  Colors.MaxCount := 6;
  AddLabel(Self, Tr('Hintergrund'), 310, 160, 130);
  Back := TColorRow.Create(Self);
  Back.Parent := Self;
  Back.SetBounds(310, 180, 130, 38);
  Back.MaxCount := 1;
  Back.Hint := Tr('Leer = dunkel');
  Back.ShowHint := True;
  AddLabel(Self, Tr('Überblenden (Sekunden)'), 20, 230, 200);
  FadeEdit := AddEdit(Self, 20, 250, 204);
  FadeEdit.Text := SecondsText(200);
  AddLabel(Self, Tr('Halten (Sekunden)'), 236, 230, 200);
  HoldEdit := AddEdit(Self, 236, 250, 204);
  HoldEdit.Text := SecondsText(300);
  Cells := AddCheck(Self, Tr('LED-Leisten Feld für Feld ansteuern'), 20, 294, 420);
  Cells.Checked := True;
  AddBarButton(Tr('Anlegen und starten'), mrOk, bsPrimary);
  AddBarButton(Tr('Abbrechen'), mrCancel);
  ActiveControl := NameEdit;
end;

procedure TChaserForm.Accept;
var
  Ms: Integer;
begin
  if Trim(NameEdit.Text) = '' then
    ShowNote(Caption, Tr('Gib dem Lauflicht einen Namen.'))
  else if not ParseSeconds(FadeEdit.Text, Ms) or not ParseSeconds(HoldEdit.Text, Ms) then
    ShowNote(Caption, Tr('Die Zeiten müssen Zahlen zwischen 0 und 3600 sein, zum Beispiel 0,5.'))
  else if not InRange(StrToIntDef(WidthEdit.Text, 0), 1, 512) then
    ShowNote(Caption, Tr('"Gleichzeitig an" muss mindestens 1 sein.'))
  else
    inherited;
end;

function ShowChaserAssistant(Controller: TController): string;
var
  F: TChaserForm;
  O: TChaserOptions;
  X: TFixture;
  Matrix: Boolean;
  N: Integer;
  I: TShowItem;
begin
  Result := '';
  O := Default(TChaserOptions);
  Matrix := False;
  for X in Controller.SelectedFixtures do
  begin
    O.FixtureIds := O.FixtureIds + [X.Id];
    Matrix := Matrix or (X.FixtureType.CellCount > 1);
  end;
  if O.FixtureIds = nil then
  begin
    ShowNote(Tr('Lauflicht-Assistent'), Tr('Wähle zuerst auf der Bühne die Geräte für das Lauflicht aus. ' +
      'Mit gedrückter Maustaste kannst du mehrere einrahmen.'));
    Exit;
  end;
  N := 1;
  for I in Controller.Engine.Project.Flows do
    if I.Name.StartsWith(Tr('Lauflicht')) then
      Inc(N);
  F := TChaserForm.Create(Screen.ActiveCustomForm);
  try
    F.Info.Caption := Format(Tr('Für die %d ausgewählten Geräte'), [Length(O.FixtureIds)]);
    F.NameEdit.Text := Tr('Lauflicht ') + N.ToString;
    F.Cells.Visible := Matrix;
    if F.ShowModal <> mrOk then
      Exit;
    O.Pattern := TChaserPattern(F.Pattern.ItemIndex);
    O.Colors := F.Colors.Colors;
    O.Background := -1;
    if F.Back.Colors <> nil then
      O.Background := F.Back.Colors[0];
    O.Width := StrToInt(F.WidthEdit.Text);
    ParseSeconds(F.FadeEdit.Text, O.FadeMs);
    ParseSeconds(F.HoldEdit.Text, O.HoldMs);
    O.Cells := F.Cells.Checked;
    Result := Controller.CreateChaser(Trim(F.NameEdit.Text), O);
    Controller.Engine.StartItem(Result);
  finally
    F.Free;
  end;
end;

end.
