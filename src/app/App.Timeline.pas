unit App.Timeline;

{ Zeitleiste wie in einem Schnittprogramm: Blöcke mit der Maus verschieben, an den
  Rändern kürzen, an den Ecken ein- und ausblenden.

  Beim Ziehen wird nur eine Kopie (FDraft) verändert und gezeigt. Erst beim Loslassen
  geht das Ergebnis als ein einziger Schritt ins Projekt. }

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, System.Types, System.UITypes,
  System.Generics.Collections, Vcl.Controls, Vcl.Graphics, Vcl.Forms, Vcl.StdCtrls, Vcl.ExtCtrls, Vcl.Menus,
  PCD.Types, PCD.Items, PCD.Project, PCD.Color, PCD.Media, App.Controls, App.Controller, App.Dialogs;

type
  TTimelineDrag = (tdNone, tdSeek, tdMove, tdLeft, tdRight, tdFadeIn, tdFadeOut, tdSelect, tdPan, tdHeight,
    tdVolume, tdTrack, tdLoop, tdMarker);

  TTimelineHit = record
    Drag: TTimelineDrag;
    Track, Clip: Integer; // -1 = keiner
    Marker: Integer;
    Mute: Boolean;
  end;

  TTimelineView = class(TPcdControl)
  private type
    TCopied = record
      Track: Integer;
      Clip: TClip;
    end;
  private
    FController: TController;
    FId: string;
    FCache: TBitmap;
    FDirty, FBusy: Boolean;
    FScale: Double;  // Pixel je Millisekunde
    FLeft: Double;   // Zeit am linken Rand
    FTop: Integer;   // senkrechter Bildlauf
    FCursor: Double; // Stelle, solange nichts läuft
    FStartedAt: Double;
    FWasActive: Boolean;
    FSelected: TArray<string>;
    FTrack: Integer;
    FSnap: Boolean;
    FCopied: TArray<TCopied>;
    FMenu: TPopupMenu;
    { Ziehen }
    FDraft: TTimeline;
    FDrag: TTimelineDrag;
    FHit: TTimelineHit;
    FDragStart, FMouse: TPoint;
    FDragMs: Double;
    FMoved, FAltSnap: Boolean;
    FDragLeft: Double;
    FDragTop: Integer;
    FSnapLine: Double; // -1 = nicht eingerastet
    FGhost: string;
    FLastX: Integer;
    FOnSelect: TNotifyEvent;
    procedure SetId(const Value: string);
    function Timeline: TTimeline;
    function Shown: TTimeline;
    function HeaderWidth: Integer;
    function RulerHeight: Integer;
    function XOf(Ms: Double): Integer;
    function MsOf(X: Integer): Double;
    function TrackRect(Index: Integer): TRect;
    function ClipRect(Track: Integer; const C: TClip): TRect;
    function MuteRect(Index: Integer): TRect;
    function VolumeRect(Index: Integer): TRect;
    function HitTest(X, Y: Integer): TTimelineHit;
    function TrackAt(Y: Integer): Integer;
    function GridStep: Double;
    function Snapped(Ms: Double; const Skip: TArray<string>; out Hit: Boolean): Double;
    function SnapOne(Ms: Double; const Skip: TArray<string>): Double;
    procedure TextOn(R: TRect; const Value: string; Size: Integer; Color: TColor; Flags: Cardinal = 0;
      const FontName: string = '');
    procedure PaintCache;
    procedure PaintRuler(T: TTimeline);
    procedure PaintHeader(T: TTimeline; Index: Integer);
    procedure PaintClip(T: TTimeline; Track: Integer; const C: TClip);
    procedure PaintWave(const R: TRect; const C: TClip; D: TAudioData; Color: TColor);
    procedure BeginDraft;
    procedure Commit(const What: string);
    procedure CancelDrag;
    procedure DragTo(X, Y: Integer);
    procedure Edit(const What: string; const Proc: TProc<TTimeline>);
    procedure Select(const Ids: TArray<string>);
    procedure ShowMenu(X, Y: Integer);
    procedure RenameTrack(Index: Integer);
    procedure RenameMarker(Index: Integer);
    procedure FindFile(const ClipId: string);
    procedure Limit;
    procedure UpdateCursor(X, Y: Integer);
    function IsChosen(const ClipId: string): Boolean;
  protected
    procedure Paint; override;
    procedure Resize; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure DblClick; override;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure Changed;
    procedure UpdateLive;
    procedure WheelScroll(Shift: TShiftState; Delta: Integer; Screen: TPoint);
    procedure Zoom(Factor: Double; AtX: Integer = -1);
    procedure ShowAll;
    /// Aktuelle Stelle, auch wenn nichts läuft
    function Position: Double;
    procedure Seek(Ms: Double);
    procedure PlayPause;
    procedure Stop;
    procedure ToggleRecording;
    procedure InsertItem(const ItemId: string);
    procedure InsertMusic(const FileNames: TArray<string>; Screen: TPoint; AtPoint: Boolean);
    procedure ChooseMusic;
    /// Element aus der Liste wird über die Spuren gezogen
    procedure DropPreview(const ItemId: string; Screen: TPoint);
    procedure DropEnd(Accept: Boolean);
    procedure SplitSelected;
    procedure DeleteSelected;
    procedure CopySelected;
    procedure Paste;
    procedure DuplicateSelected;
    procedure AddMarker;
    /// Tasten; False = nicht zuständig
    function HandleKey(Key: Word; Shift: TShiftState): Boolean;
    { Für Tests: Lage in der Ansicht }
    function ClipBounds(const ClipId: string): TRect;
    function TimeX(Ms: Double): Integer;
    function TrackMiddle(Index: Integer): Integer;
    property Controller: TController read FController write FController;
    property Id: string read FId write SetId;
    property SelectedClips: TArray<string> read FSelected;
    property Track: Integer read FTrack;
    property SnapActive: Boolean read FSnap write FSnap;
    property OnSelect: TNotifyEvent read FOnSelect write FOnSelect;
  end;

  /// Zeitleiste mit Werkzeugleiste und Liste der Szenen und Abläufe
  TTimelineDock = class(TPanel)
  private
    FForm: TPcdForm;
    FController: TController;
    FView: TTimelineView;
    FLibrary: TPcdList;
    FSearch: TEdit;
    FSearchClear: TPcdButton;
    FPlay, FRecord, FLoop, FSnapBtn: TPcdButton;
    FTime, FNote: TLabel;
    procedure ToolClick(Sender: TObject);
    procedure LibraryActivate(Sender: TObject; const Id: string);
    procedure LibraryDrag(Sender: TObject; const Id: string; Screen: TPoint; Phase: TPcdDragPhase);
    procedure SearchChange(Sender: TObject);
    procedure SearchClearClick(Sender: TObject);
    procedure SearchKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure ShowLibrary;
  public
    constructor Create(AForm: TPcdForm; AParent: TWinControl; AController: TController); reintroduce;
    procedure Refresh;
    procedure UpdateLive;
    property View: TTimelineView read FView;
    property Items: TPcdList read FLibrary;
  end;

  /// Schmale Leiste für die laufende Zeitleiste in den anderen Bereichen
  TTransportBar = class(TPanel)
  private
    FController: TController;
    FId: string;
    FPlay: TPcdButton;
    FName, FTime: TLabel;
    FSlider: TPcdSlider;
    procedure PlayClick(Sender: TObject);
    procedure StopClick(Sender: TObject);
    procedure SliderChange(Sender: TObject; Value: Double);
  protected
    procedure Resize; override;
  public
    constructor Create(AForm: TPcdForm; AParent: TWinControl; AController: TController); reintroduce;
    /// Sucht die laufende Zeitleiste; False = keine
    function UpdateLive: Boolean;
  end;

implementation

uses
  PCD.Lang, System.Math, System.StrUtils, Vcl.Dialogs, PCD.Clock, App.Theme;

const
  KindColors: array [TItemKind] of TColor = (TColor($3C9BE8), TColor($D98F45), TColor($D0649A), TColor($A0A830),
    TColor($808080), TColor($808080), TColor($808080), TColor($808080));
  AudioColor = TColor($6E9E50);
  MinScale = 0.0005; // eine Stunde auf 1800 Pixel
  MaxScale = 2;

type
  /// Menüeintrag mit direkt angehängter Aktion
  TActionItem = class(TMenuItem)
  public
    Proc: TProc;
    procedure Click; override;
  end;

procedure TActionItem.Click;
begin
  if Assigned(Proc) then
    Proc();
end;

{ TTimelineView }

constructor TTimelineView.Create(AOwner: TComponent);
begin
  inherited;
  FBackColor := ColBack;
  FCache := TBitmap.Create;
  FCache.PixelFormat := pf32bit;
  FMenu := TPopupMenu.Create(Self);
  FScale := 0.05;
  FSnap := True;
  FSnapLine := -1;
  FDirty := True;
end;

destructor TTimelineView.Destroy;
begin
  FDraft.Free;
  FCache.Free;
  inherited;
end;

function TTimelineView.Timeline: TTimeline;
var
  Item: TShowItem;
begin
  Result := nil;
  if (FController = nil) or (FId = '') then
    Exit;
  Item := FController.Engine.Project.FindItem(FId);
  if Item is TTimeline then
    Result := TTimeline(Item);
end;

function TTimelineView.Shown: TTimeline;
begin
  Result := FDraft;
  if Result = nil then
    Result := Timeline;
end;

procedure TTimelineView.SetId(const Value: string);
begin
  if FId = Value then
    Exit;
  CancelDrag;
  FId := Value;
  FSelected := nil;
  FTrack := 0;
  FCursor := 0;
  FStartedAt := 0;
  FTop := 0;
  FWasActive := False;
  ShowAll;
  if Assigned(FOnSelect) then
    FOnSelect(Self);
end;

{ --- Maße --- }

function TTimelineView.HeaderWidth: Integer;
begin
  Result := S(170);
end;

function TTimelineView.RulerHeight: Integer;
begin
  Result := S(36);
end;

function TTimelineView.XOf(Ms: Double): Integer;
begin
  Result := HeaderWidth + Round(EnsureRange((Ms - FLeft) * FScale, -20000, 20000));
end;

function TTimelineView.MsOf(X: Integer): Double;
begin
  Result := FLeft + (X - HeaderWidth) / FScale;
end;

function TTimelineView.TimeX(Ms: Double): Integer;
begin
  Result := XOf(Ms);
end;

function TTimelineView.TrackMiddle(Index: Integer): Integer;
begin
  Result := TrackRect(Index).CenterPoint.Y;
end;

function TTimelineView.TrackRect(Index: Integer): TRect;
var
  I: Integer;
begin
  Result := Rect(0, RulerHeight - FTop, Width, RulerHeight - FTop);
  if Shown <> nil then
    for I := 0 to Min(Index, High(Shown.Tracks)) do
    begin
      Result.Top := Result.Bottom;
      Result.Bottom := Result.Top + S(Shown.Tracks[I].Height);
    end;
end;

function TTimelineView.ClipRect(Track: Integer; const C: TClip): TRect;
begin
  Result := TrackRect(Track);
  Result.Left := XOf(C.StartMs);
  Result.Right := Max(Result.Left + S(3), XOf(C.EndMs));
  Inc(Result.Top, S(2));
  Dec(Result.Bottom, S(3));
end;

function TTimelineView.ClipBounds(const ClipId: string): TRect;
var
  T, I: Integer;
begin
  Result := TRect.Empty;
  if (Shown <> nil) and Shown.FindClip(ClipId, T, I) then
    Result := ClipRect(T, Shown.Tracks[T].Clips[I]);
end;

function TTimelineView.MuteRect(Index: Integer): TRect;
begin
  Result := TrackRect(Index);
  Result := Rect(HeaderWidth - S(34), Result.Top + S(4), HeaderWidth - S(6), Result.Top + S(28));
end;

function TTimelineView.VolumeRect(Index: Integer): TRect;
begin
  Result := TrackRect(Index);
  Result := Rect(S(12), Result.Bottom - S(24), HeaderWidth - S(12), Result.Bottom - S(8));
  if (Shown = nil) or not Shown.Tracks[Index].Audio or (Shown.Tracks[Index].Height < 56) then
    Result := TRect.Empty;
end;

function TTimelineView.TrackAt(Y: Integer): Integer;
var
  R: TRect;
begin
  if Shown <> nil then
    for Result := 0 to High(Shown.Tracks) do
    begin
      R := TrackRect(Result);
      if (Y >= R.Top) and (Y < R.Bottom) then
        Exit;
    end;
  Result := -1;
end;

procedure TTimelineView.Limit;
var
  Content: Integer;
begin
  FScale := EnsureRange(FScale, MinScale, MaxScale);
  FLeft := EnsureRange(FLeft, 0, MaxTimelineMs);
  Content := 0;
  if Shown <> nil then
    Content := TrackRect(High(Shown.Tracks)).Bottom + FTop;
  FTop := EnsureRange(FTop, 0, Max(0, Content + S(20) - Height));
end;

function TTimelineView.GridStep: Double;
var
  T: TTimeline;
  Beat: Double;
begin
  Result := 0;
  T := Shown;
  if (T = nil) or (T.Bpm <= 0) then
    Exit;
  Beat := 60000 / T.Bpm;
  Result := Beat;
  while Result * FScale < S(7) do
    if Result < Beat * T.BeatsPerBar - 0.1 then
      Result := Beat * T.BeatsPerBar
    else
      Result := Result * 2;
end;

function TTimelineView.Snapped(Ms: Double; const Skip: TArray<string>; out Hit: Boolean): Double;
var
  Best: Double;
  T: TTimeline;
  Track: TTrack;
  C: TClip;
  M: TMarker;
  Step: Double;

  procedure Try_(At: Double);
  begin
    if Abs(At - Ms) < Best then
    begin
      Best := Abs(At - Ms);
      Snapped := At;
      Hit := True;
    end;
  end;

begin
  Result := Ms;
  Hit := False;
  T := Shown;
  if not FSnap or FAltSnap or (T = nil) then
    Exit;
  Best := S(8) / FScale;
  Try_(0);
  if FDrag <> tdSeek then
    Try_(Position);
  for M in T.Markers do
    Try_(M.TimeMs);
  if T.LoopToMs > T.LoopFromMs then
  begin
    Try_(T.LoopFromMs);
    Try_(T.LoopToMs);
  end;
  for Track in T.Tracks do
    for C in Track.Clips do
      if IndexText(C.Id, Skip) < 0 then
      begin
        Try_(C.StartMs);
        Try_(C.EndMs);
      end;
  Step := GridStep;
  if Step > 0 then
  begin
    Best := Min(Best, S(5) / FScale); // Blöcke und Marken gehen vor
    Try_(T.BeatOffsetMs + Round((Ms - T.BeatOffsetMs) / Step) * Step);
  end;
end;

function TTimelineView.SnapOne(Ms: Double; const Skip: TArray<string>): Double;
var
  Hit: Boolean;
begin
  Result := Max(0, Snapped(Ms, Skip, Hit));
  FSnapLine := IfThen(Hit, Result, -1);
end;

function TTimelineView.HitTest(X, Y: Integer): TTimelineHit;
var
  T: TTimeline;
  R: TRect;
  I, Edge: Integer;
  C: TClip;

  function Near(PX, PY: Integer): Boolean;
  begin
    Result := (Abs(X - PX) <= S(7)) and (Abs(Y - PY) <= S(8));
  end;

begin
  Result.Drag := tdNone;
  Result.Track := -1;
  Result.Clip := -1;
  Result.Marker := -1;
  Result.Mute := False;
  T := Shown;
  if T = nil then
    Exit;
  if Y < RulerHeight then
  begin
    if X < HeaderWidth then
      Exit;
    for I := 0 to High(T.Markers) do
      if (Y >= S(12)) and (X >= XOf(T.Markers[I].TimeMs) - S(3)) and (X <= XOf(T.Markers[I].TimeMs) + S(11)) then
        Result.Marker := I;
    if Result.Marker >= 0 then
      Result.Drag := tdMarker
    else if Y < S(12) then
      Result.Drag := tdLoop
    else
      Result.Drag := tdSeek;
    Exit;
  end;
  // Unterkante einer Spur ändert deren Höhe
  if X < HeaderWidth then
    for I := 0 to High(T.Tracks) do
      if Abs(Y - TrackRect(I).Bottom) <= S(4) then
      begin
        Result.Track := I;
        Result.Drag := tdHeight;
        Exit;
      end;
  Result.Track := TrackAt(Y);
  if Result.Track < 0 then
  begin
    Result.Drag := tdSelect;
    Exit;
  end;
  if X < HeaderWidth then
  begin
    Result.Mute := MuteRect(Result.Track).Contains(Point(X, Y));
    if VolumeRect(Result.Track).Contains(Point(X, Y)) then
      Result.Drag := tdVolume
    else
      Result.Drag := tdTrack;
    Exit;
  end;
  Result.Drag := tdSelect;
  // Der spätere Block liegt in der Überblendung oben
  for I := High(T.Tracks[Result.Track].Clips) downto 0 do
  begin
    C := T.Tracks[Result.Track].Clips[I];
    R := ClipRect(Result.Track, C);
    if (X < R.Left - S(3)) or (X > R.Right + S(3)) then
      Continue;
    Result.Clip := I;
    Edge := Min(S(6), Max(1, R.Width div 4));
    if (R.Width > S(24)) and Near(R.Left + Round(C.FadeInMs * FScale), R.Top + S(5)) then
      Result.Drag := tdFadeIn
    else if (R.Width > S(24)) and Near(R.Right - Round(C.FadeOutMs * FScale), R.Top + S(5)) then
      Result.Drag := tdFadeOut
    else if X < R.Left + Edge then
      Result.Drag := tdLeft
    else if X > R.Right - Edge then
      Result.Drag := tdRight
    else
      Result.Drag := tdMove;
    Exit;
  end;
end;

{ --- Zeichnen --- }

procedure TTimelineView.TextOn(R: TRect; const Value: string; Size: Integer; Color: TColor; Flags: Cardinal;
  const FontName: string);
begin
  with FCache.Canvas do
  begin
    Font.Name := IfThen(FontName = '', TextFont, FontName);
    Font.Height := -S(Size);
    Font.Style := [];
    Font.Color := Color;
    Brush.Style := bsClear;
    DrawText(Handle, PChar(Value), Length(Value), R, DT_SINGLELINE or DT_VCENTER or DT_NOPREFIX or DT_END_ELLIPSIS or Flags);
    Brush.Style := bsSolid;
  end;
end;

procedure TTimelineView.PaintRuler(T: TTimeline);
const
  Steps: array [0 .. 15] of Integer = (10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 15000, 30000, 60000,
    300000, 600000, 3600000);
var
  C: TCanvas;
  Step, I, X, Digits: Integer;
  Ms: Int64;
  R: TRect;
  M: TMarker;
begin
  C := FCache.Canvas;
  C.Brush.Color := ColPanel;
  C.FillRect(Rect(0, 0, Width, RulerHeight));
  Step := Steps[High(Steps)];
  for I := High(Steps) downto 0 do
    if Steps[I] * FScale >= S(68) then
      Step := Steps[I];
  Digits := 0;
  if Step < 1000 then
    Digits := IfThen(Step < 100, 2, 1);
  C.Pen.Width := 1;
  C.Pen.Color := ColBorder;
  Ms := Trunc(FLeft / Step) * Step;
  while XOf(Ms) < Width do
  begin
    X := XOf(Ms);
    if X >= HeaderWidth then
    begin
      C.MoveTo(X, S(22));
      C.LineTo(X, RulerHeight);
      TextOn(Rect(X + S(4), S(13), X + S(80), RulerHeight), TimeText(Ms, Digits), 11, ColDim);
    end;
    Inc(Ms, Step);
  end;
  // Wiederholung
  C.Brush.Color := ColRaised;
  C.FillRect(Rect(HeaderWidth, 0, Width, S(11)));
  if T.LoopToMs > T.LoopFromMs then
  begin
    R := Rect(Max(HeaderWidth, XOf(T.LoopFromMs)), S(1), XOf(T.LoopToMs), S(10));
    if R.Right > R.Left then
      FillRound(C, R, S(3), IfThen(T.Loop, ColAccent, ColHover), clNone);
  end;
  for M in T.Markers do
  begin
    X := XOf(M.TimeMs);
    if (X < HeaderWidth) or (X > Width) then
      Continue;
    C.Brush.Color := ColOk;
    C.Pen.Color := ColOk;
    C.Polygon([Point(X, S(13)), Point(X + S(10), S(17)), Point(X, S(22))]);
    C.MoveTo(X, S(13));
    C.LineTo(X, Height);
    TextOn(Rect(X + S(13), S(12), X + S(140), S(24)), M.Name, 11, ColText);
  end;
  C.Brush.Color := ColPanel;
  C.FillRect(Rect(0, 0, HeaderWidth, RulerHeight));
  TextOn(Rect(S(12), S(8), HeaderWidth - S(4), RulerHeight), Tr('Spuren'), 12, ColDim);
end;

procedure TTimelineView.PaintHeader(T: TTimeline; Index: Integer);
var
  R, V: TRect;
  C: TCanvas;
  Track: TTrack;
begin
  C := FCache.Canvas;
  Track := T.Tracks[Index];
  R := TrackRect(Index);
  R.Right := HeaderWidth;
  C.Brush.Color := IfThen(Index = FTrack, ColRaised, ColPanel);
  C.FillRect(R);
  C.Brush.Color := IfThen(Track.Audio, AudioColor, ColAccent);
  C.FillRect(Rect(0, R.Top, S(4), R.Bottom - 1));
  TextOn(Rect(S(12), R.Top + S(4), HeaderWidth - S(38), R.Top + S(28)), Track.Name, 13,
    IfThen(Track.Muted, ColDim, ColText));
  V := MuteRect(Index);
  if Track.Muted then
    FillRound(C, V, S(4), ColDanger);
  TextOn(V, IfThen(Track.Audio, IfThen(Track.Muted, IcMute, IcSpeaker), IcLight), 13,
    IfThen(Track.Muted, ColText, ColDim), DT_CENTER, IconFont);
  V := VolumeRect(Index);
  if not V.IsEmpty then
  begin
    V.Inflate(0, -S(5));
    FillRound(C, V, S(3), ColBack, ColBorder);
    V.Right := V.Left + Round(V.Width * Track.Volume);
    FillRound(C, V, S(3), IfThen(Track.Muted, ColDim, AudioColor));
  end;
  C.Pen.Color := ColBorder;
  C.MoveTo(0, R.Bottom - 1);
  C.LineTo(Width, R.Bottom - 1);
  C.MoveTo(HeaderWidth - 1, R.Top);
  C.LineTo(HeaderWidth - 1, R.Bottom);
end;

procedure TTimelineView.PaintWave(const R: TRect; const C: TClip; D: TAudioData; Color: TColor);
var
  X, First, Last, From, Till, I, Mid, Low, High: Integer;
  Inside, Env, Half: Double;
  P: TPeak;
begin
  Mid := (R.Top + R.Bottom) div 2;
  Half := R.Height / 2 / 127;
  FCache.Canvas.Pen.Width := 1;
  FCache.Canvas.Pen.Color := Color;
  First := Max(R.Left, HeaderWidth);
  Last := Min(R.Right, Width);
  for X := First to Last - 1 do
  begin
    Inside := MsOf(X) - C.StartMs;
    From := Trunc((Inside + C.OffsetMs) / 10);
    Till := Max(From, Trunc((Inside + 1 / FScale + C.OffsetMs) / 10) - 1);
    Low := 0;
    High := 0;
    for I := From to Till do
    begin
      P := D.Peak(I);
      Low := Min(Low, P.Low);
      High := Max(High, P.High);
    end;
    Env := C.Volume;
    // Am Rand kann Inside durch das Runden auf Pixel knapp außerhalb des Blocks liegen
    if (C.FadeInMs > 0) and (Inside < C.FadeInMs) then
      Env := Env * Sin(EnsureRange(Inside / C.FadeInMs, 0, 1) * Pi / 2);
    if (C.FadeOutMs > 0) and (C.LengthMs - Inside < C.FadeOutMs) then
      Env := Env * Sin(EnsureRange((C.LengthMs - Inside) / C.FadeOutMs, 0, 1) * Pi / 2);
    FCache.Canvas.MoveTo(X, Mid - Round(High * Half * Env));
    FCache.Canvas.LineTo(X, Mid - Round(Low * Half * Env) + 1);
  end;
end;

procedure TTimelineView.PaintClip(T: TTimeline; Track: Integer; const C: TClip);
var
  R, V: TRect;
  Canvas: TCanvas;
  Item: TShowItem;
  Name: string;
  Base: TColor;
  D: IAudioData;
  Colors: TArray<TRGB>;
  I, X1, X2, Y1, Y2: Integer;
  Chosen, Missing: Boolean;
begin
  R := ClipRect(Track, C);
  if (R.Right < HeaderWidth) or (R.Left > Width) then
    Exit;
  Canvas := FCache.Canvas;
  Chosen := IsChosen(C.Id);
  Missing := False;
  if T.Tracks[Track].Audio then
  begin
    Name := ChangeFileExt(ExtractFileName(C.FileName), '');
    Base := AudioColor;
    D := FController.Engine.AudioFile(C.FileName);
    if D = nil then
    begin
      Missing := True;
      Name := Tr('Datei fehlt: ') + ExtractFileName(C.FileName);
    end
    else if D.Data.State = asFailed then
    begin
      Missing := True;
      Name := Name + ': ' + D.Data.Error;
    end
    else if D.Data.State = asLoading then
      FBusy := True;
  end
  else
  begin
    Item := FController.Engine.Project.FindItem(C.ItemId);
    if Item = nil then
      Exit;
    Name := Item.Name;
    Base := KindColors[Item.Kind];
    Colors := FController.ItemColors(Item);
  end;
  if Missing then
    Base := ColDanger;
  if T.Tracks[Track].Muted then
    Base := Blend(Base, ColBack, 0.65);

  Canvas.Pen.Width := 1;
  Canvas.Pen.Color := Blend(ColBack, Base, 0.8);
  Canvas.Brush.Color := Blend(ColBack, Base, 0.22);
  Canvas.Rectangle(R);
  // Der helle Teil zeigt, wie stark der Block an jeder Stelle wirkt
  X1 := R.Left + Round(C.FadeInMs * FScale);
  X2 := R.Right - 1 - Round(C.FadeOutMs * FScale);
  Y1 := R.Top + 1;
  Y2 := R.Bottom - 2;
  if D = nil then
  begin
    Canvas.Brush.Color := Blend(ColBack, Base, 0.55);
    Canvas.Pen.Color := Canvas.Brush.Color;
    Canvas.Polygon([Point(R.Left + 1, Y2), Point(X1, Y1), Point(Max(X1, X2), Y1), Point(R.Right - 2, Y2)]);
  end
  else
    PaintWave(Rect(R.Left, R.Top + S(16), R.Right, R.Bottom - 1), C, D.Data, Blend(ColBack, Base, 0.95));
  if (C.FadeInMs > 0) or (C.FadeOutMs > 0) then
  begin
    Canvas.Pen.Color := Blend(Base, ColText, 0.45);
    Canvas.MoveTo(R.Left, Y2);
    Canvas.LineTo(X1, Y1);
    if C.FadeOutMs > 0 then
    begin
      Canvas.MoveTo(X2, Y1);
      Canvas.LineTo(R.Right - 1, Y2);
    end;
  end;

  // Beschriftung bleibt auch lesbar, wenn der Anfang links aus dem Bild ragt
  V := Rect(Max(R.Left, HeaderWidth) + S(8), R.Top + S(1), Min(R.Right, Width) - S(6), R.Top + S(18));
  if V.Width > S(14) then
    TextOn(V, Name, 12, ColText);
  if (Colors <> nil) and (R.Height > S(34)) and (R.Width > S(30)) then
  begin
    V := Rect(Max(R.Left, HeaderWidth) + S(8), R.Bottom - S(14), 0, R.Bottom - S(5));
    for I := 0 to High(Colors) do
    begin
      V.Right := V.Left + S(9);
      if V.Right > R.Right - S(4) then
        Break;
      FillCircle(Canvas, V, ToColor(Colors[I]), ColBack);
      V.Offset(S(12), 0);
    end;
  end;
  if Chosen then
  begin
    Canvas.Brush.Style := bsClear;
    Canvas.Pen.Color := ColText;
    Canvas.Pen.Width := S(2);
    Canvas.Rectangle(Rect(R.Left + 1, R.Top + 1, R.Right, R.Bottom));
    Canvas.Pen.Width := 1;
    Canvas.Brush.Style := bsSolid;
  end;
  // Anfasser zum Ein- und Ausblenden
  if (R.Width > S(24)) and (Chosen or (FHit.Track = Track) and (FHit.Clip >= 0) and
    (FHit.Clip <= High(T.Tracks[Track].Clips)) and (T.Tracks[Track].Clips[FHit.Clip].Id = C.Id)) then
  begin
    FillCircle(Canvas, Rect(X1 - S(5), R.Top, X1 + S(5), R.Top + S(10)), ColText, ColBack);
    FillCircle(Canvas, Rect(X2 - S(5), R.Top, X2 + S(5), R.Top + S(10)), ColText, ColBack);
  end;
end;

procedure TTimelineView.PaintCache;
var
  C: TCanvas;
  T: TTimeline;
  I, X: Integer;
  R: TRect;
  Step, Ms: Double;
  Clip: TClip;
  Empty: Boolean;
begin
  FDirty := False;
  FBusy := False;
  if (FCache.Width <> Width) or (FCache.Height <> Height) then
    FCache.SetSize(Width, Height);
  C := FCache.Canvas;
  C.Brush.Style := bsSolid;
  C.Brush.Color := ColBack;
  C.FillRect(ClientRect);
  T := Shown;
  if T = nil then
    Exit;
  Limit;
  for I := 0 to High(T.Tracks) do
    if I = FTrack then
    begin
      R := TrackRect(I);
      C.Brush.Color := Blend(ColBack, ColRaised, 0.45);
      C.FillRect(R);
    end;
  // Takte und Schläge
  Step := GridStep;
  if Step > 0 then
  begin
    Ms := T.BeatOffsetMs + Floor((FLeft - T.BeatOffsetMs) / Step) * Step;
    while XOf(Ms) < Width do
    begin
      X := XOf(Ms);
      I := Round((Ms - T.BeatOffsetMs) * T.Bpm / 60000);
      C.Pen.Color := IfThen(I mod T.BeatsPerBar = 0, ColBorder, Blend(ColBack, ColBorder, 0.45));
      if (X >= HeaderWidth) and (Ms >= 0) then
      begin
        C.MoveTo(X, RulerHeight);
        C.LineTo(X, Height);
      end;
      Ms := Ms + Step;
    end;
  end;
  Empty := True;
  for I := 0 to High(T.Tracks) do
  begin
    for Clip in T.Tracks[I].Clips do
    begin
      PaintClip(T, I, Clip);
      Empty := False;
    end;
    PaintHeader(T, I);
  end;
  PaintRuler(T);
  if Empty then
  begin
    R := Rect(HeaderWidth + S(20), RulerHeight, Width - S(20), RulerHeight + S(60));
    TextOn(R, Tr('Ziehe Szenen und Abläufe aus der Liste rechts auf eine Spur. Musik kommt über "Musik" oder aus dem Explorer.'),
      14, ColDim);
  end;
  if FDrag = tdSelect then
  begin
    R := TRect.Create(FDragStart, FMouse, True);
    C.Brush.Style := bsClear;
    C.Pen.Color := ColAccent;
    C.Rectangle(R);
    C.Brush.Style := bsSolid;
  end;
  if (FDrag = tdTrack) and FMoved then
  begin
    I := TrackAt(FMouse.Y);
    if I >= 0 then
    begin
      R := TrackRect(I);
      C.Brush.Color := ColAccent;
      X := IfThen(I > FHit.Track, R.Bottom, R.Top);
      C.FillRect(Rect(0, X - S(2), Width, X + S(1)));
    end;
  end;
  if FSnapLine >= 0 then
  begin
    C.Pen.Color := ColWarn;
    C.MoveTo(XOf(FSnapLine), RulerHeight);
    C.LineTo(XOf(FSnapLine), Height);
  end;
end;

procedure TTimelineView.Paint;
var
  X: Integer;
  Color: TColor;
begin
  if FDirty or (FCache.Width <> Width) or (FCache.Height <> Height) then
    PaintCache;
  BitBlt(Canvas.Handle, 0, 0, Width, Height, FCache.Canvas.Handle, 0, 0, SRCCOPY);
  if Shown = nil then
    Exit;
  X := XOf(Position);
  FLastX := X;
  if X < HeaderWidth then
    Exit;
  Color := ColText;
  if FController.RecordingId = FId then
    Color := ColDanger;
  Canvas.Brush.Color := Color;
  Canvas.FillRect(Rect(X, S(12), X + Max(1, S(1)), Height));
  Canvas.Pen.Color := Color;
  Canvas.Polygon([Point(X - S(6), S(12)), Point(X + S(6), S(12)), Point(X, S(22))]);
end;

procedure TTimelineView.Resize;
begin
  inherited;
  FDirty := True;
  Invalidate;
end;

procedure TTimelineView.Changed;
var
  Ids: TArray<string>;
  Id: string;
  T, I: Integer;
begin
  if (FId <> '') and (Timeline = nil) then
    Id := '';
  if Timeline <> nil then
  begin
    for Id in FSelected do
      if Timeline.FindClip(Id, T, I) then
        Ids := Ids + [Id];
    FTrack := EnsureRange(FTrack, 0, High(Timeline.Tracks));
  end;
  if Length(Ids) <> Length(FSelected) then
    Select(Ids);
  FDirty := True;
  Invalidate;
end;

procedure TTimelineView.UpdateLive;
var
  Active: Boolean;
  X, Edge: Integer;
begin
  if Timeline = nil then
    Exit;
  Active := FController.Engine.TimelinePosition(FId) >= 0;
  if FWasActive and not Active then
    FCursor := FStartedAt; // zu Ende: wieder dort, wo gestartet wurde
  if Active and not FWasActive then
  begin
    FStartedAt := FController.Engine.TimelinePosition(FId);
    if FStartedAt < 500 then
      FStartedAt := 0;
  end;
  if Active <> FWasActive then
    Invalidate;
  FWasActive := Active;
  X := XOf(Position);
  if FDrag in [tdMove, tdLeft, tdRight, tdSeek, tdSelect, tdLoop, tdMarker] then
  begin
    // Am Rand weiterscrollen
    Edge := 0;
    if FMoved and (FMouse.X > Width - S(16)) then
      Edge := 1
    else if FMoved and (FMouse.X < HeaderWidth + S(12)) and (FLeft > 0) then
      Edge := -1;
    if Edge <> 0 then
    begin
      FLeft := Max(0, FLeft + Edge * S(10) / FScale);
      DragTo(FMouse.X, FMouse.Y);
    end;
  end
  else if (FDrag = tdNone) and FController.Engine.TimelineRunning(FId) and
    ((X > Width - S(30)) or (X < HeaderWidth)) then
  begin
    FLeft := Max(0, Position - S(60) / FScale); // umblättern
    FDirty := True;
    Invalidate;
  end;
  if FBusy then // Wellenform wächst beim Einlesen
  begin
    FDirty := True;
    Invalidate;
  end;
  if XOf(Position) <> FLastX then
    Invalidate;
end;

{ --- Ansicht --- }

procedure TTimelineView.Zoom(Factor: Double; AtX: Integer);
var
  Ms: Double;
begin
  if AtX < HeaderWidth then
    AtX := EnsureRange(XOf(Position), HeaderWidth, Max(HeaderWidth, Width));
  Ms := MsOf(AtX);
  FScale := EnsureRange(FScale * Factor, MinScale, MaxScale);
  FLeft := Max(0, Ms - (AtX - HeaderWidth) / FScale);
  FDirty := True;
  Invalidate;
end;

procedure TTimelineView.ShowAll;
var
  Len: Integer;
begin
  Len := 60000;
  if (Timeline <> nil) and (Timeline.LengthMs > 0) then
    Len := Timeline.LengthMs;
  FLeft := 0;
  FScale := EnsureRange((Width - HeaderWidth - S(40)) / Len, MinScale, 0.3);
  FDirty := True;
  Invalidate;
end;

procedure TTimelineView.WheelScroll(Shift: TShiftState; Delta: Integer; Screen: TPoint);
var
  P: TPoint;
begin
  P := ScreenToClient(Screen);
  if (ssCtrl in Shift) or (P.X < HeaderWidth) then
    Dec(FTop, MulDiv(Delta, S(40), WHEEL_DELTA))
  else if ssShift in Shift then
    FLeft := Max(0, FLeft - Delta / WHEEL_DELTA * S(100) / FScale)
  else
    Zoom(Power(1.25, Delta / WHEEL_DELTA), P.X);
  Limit;
  FDirty := True;
  Invalidate;
end;

function TTimelineView.Position: Double;
begin
  Result := FController.Engine.TimelinePosition(FId);
  if Result < 0 then
    Result := FCursor;
end;

procedure TTimelineView.Seek(Ms: Double);
begin
  FCursor := EnsureRange(Ms, 0, MaxTimelineMs);
  FController.Engine.SeekTimeline(FId, FCursor);
  Invalidate;
end;

procedure TTimelineView.PlayPause;
var
  From: Double;
begin
  if Timeline = nil then
    Exit;
  From := -1;
  if not FController.Engine.IsActive(FId) then
  begin
    if (Timeline.LengthMs = 0) and (FController.RecordingId <> FId) then
      Exit;
    if (FCursor >= Timeline.LengthMs) and (FController.RecordingId <> FId) then
      FCursor := 0;
    From := FCursor;
  end;
  FController.PlayPause(FId, From);
end;

procedure TTimelineView.Stop;
begin
  if FController.RecordingId = FId then
    FController.StopRecording;
  if FController.Engine.IsActive(FId) then
    FController.Engine.StopItem(FId)
  else
    Seek(0);
  UpdateLive;
end;

procedure TTimelineView.ToggleRecording;
begin
  if FController.RecordingId <> '' then
    FController.StopRecording
  else if Timeline <> nil then
  begin
    FController.StartRecording(FId, FTrack);
    if not FController.Engine.TimelinePlaying(FId) then
      PlayPause;
  end;
  Invalidate;
end;

{ --- Ändern --- }

function TTimelineView.IsChosen(const ClipId: string): Boolean;
begin
  Result := IndexText(ClipId, FSelected) >= 0;
end;

procedure TTimelineView.Select(const Ids: TArray<string>);
begin
  FSelected := Ids;
  FDirty := True;
  Invalidate;
  if Assigned(FOnSelect) then
    FOnSelect(Self);
end;

procedure TTimelineView.Edit(const What: string; const Proc: TProc<TTimeline>);
begin
  if Timeline = nil then
    Exit;
  FController.BeginEdit(Format('%s: %s', [Timeline.Name, What]));
  try
    Proc(Timeline);
  finally
    FController.EndEdit(False);
  end;
end;

procedure TTimelineView.BeginDraft;
begin
  if FDraft = nil then
    FDraft := TTimeline.Create;
  FDraft.CopyContent(Timeline);
  FDraft.Loop := Timeline.Loop;
  FDraft.LoopFromMs := Timeline.LoopFromMs;
  FDraft.LoopToMs := Timeline.LoopToMs;
  FDraft.Bpm := Timeline.Bpm;
  FDraft.BeatOffsetMs := Timeline.BeatOffsetMs;
  FDraft.BeatsPerBar := Timeline.BeatsPerBar;
end;

procedure TTimelineView.Commit(const What: string);
var
  D: TTimeline;
begin
  D := FDraft;
  FDraft := nil;
  try
    if (D <> nil) and (Timeline <> nil) then
      Edit(What,
        procedure(T: TTimeline)
        begin
          T.CopyContent(D);
          T.Loop := D.Loop;
          T.LoopFromMs := D.LoopFromMs;
          T.LoopToMs := D.LoopToMs;
        end);
  finally
    D.Free;
  end;
end;

procedure TTimelineView.CancelDrag;
begin
  FreeAndNil(FDraft);
  FDrag := tdNone;
  FGhost := '';
  FSnapLine := -1;
  FDirty := True;
  Invalidate;
end;

procedure TTimelineView.InsertItem(const ItemId: string);
begin
  if Timeline <> nil then
    Select([FController.AddClip(FId, ItemId, FTrack, Round(Position))]);
end;

procedure TTimelineView.InsertMusic(const FileNames: TArray<string>; Screen: TPoint; AtPoint: Boolean);
var
  P: TPoint;
  Name: string;
  Ms: Double;
  Track: Integer;
  Clip: TClip;
  Empty: Boolean;
begin
  if (Timeline = nil) or (FileNames = nil) then
    Exit;
  Empty := Timeline.LengthMs = 0;
  Ms := Position;
  Track := FTrack;
  if AtPoint then
  begin
    P := ScreenToClient(Screen);
    Track := TrackAt(P.Y);
    Ms := Max(0, SnapOne(MsOf(P.X), nil));
    FSnapLine := -1;
  end;
  if Empty then
    Ms := 0; // das erste Stück beginnt am Anfang
  for Name in FileNames do
  begin
    Select([FController.AddMusic(FId, Name, Track, Round(Ms))]);
    if Timeline.GetClip(FSelected[0], Clip) then
      Ms := Clip.EndMs;
  end;
  if Empty then
    ShowAll;
end;

procedure TTimelineView.ChooseMusic;
var
  Files: TArray<string>;
begin
  Files := ChooseAudioFiles(GetParentForm(Self), True);
  if Files <> nil then
    InsertMusic(Files, Point(0, 0), False);
end;

procedure TTimelineView.DropPreview(const ItemId: string; Screen: TPoint);
var
  P: TPoint;
  C: TClip;
  Track: Integer;
begin
  if Timeline = nil then
    Exit;
  P := ScreenToClient(Screen);
  FAltSnap := GetKeyState(VK_MENU) < 0;
  FSnapLine := -1;
  Track := TrackAt(P.Y);
  FreeAndNil(FDraft);
  FGhost := '';
  if (P.X >= HeaderWidth) and (P.X < Width) and (Track >= 0) and not Timeline.Tracks[Track].Audio then
  begin
    BeginDraft;
    C := FController.NewClip(FId, ItemId, 0);
    C.StartMs := Round(SnapOne(Max(0, MsOf(P.X) - S(12) / FScale), nil));
    FDraft.AddClip(Track, C);
    FGhost := C.Id;
    FTrack := Track;
  end;
  FDirty := True;
  Invalidate;
end;

procedure TTimelineView.DropEnd(Accept: Boolean);
var
  Id: string;
begin
  Id := FGhost;
  if Accept and (Id <> '') then
  begin
    Commit(Tr('Block einfügen'));
    Select([Id]);
  end;
  CancelDrag;
end;

procedure TTimelineView.SplitSelected;
var
  Ids, New: TArray<string>;
  At: Integer;
  T: TTrack;
  C: TClip;
begin
  if Timeline = nil then
    Exit;
  At := Round(Position);
  Ids := FSelected;
  if Ids = nil then // nichts markiert: alles unter dem Abspielstrich
    for T in Timeline.Tracks do
      for C in T.Clips do
        Ids := Ids + [C.Id];
  BeginDraft;
  New := FDraft.SplitClips(Ids, At);
  if New = nil then
    CancelDrag
  else
  begin
    Commit(Tr('Teilen'));
    Select(New);
  end;
end;

procedure TTimelineView.DeleteSelected;
var
  Ids: TArray<string>;
begin
  Ids := FSelected;
  if Ids = nil then
    Exit;
  Edit(Tr('Blöcke löschen'),
    procedure(T: TTimeline)
    begin
      T.DeleteClips(Ids);
    end);
end;

procedure TTimelineView.CopySelected;
var
  Id: string;
  T, I: Integer;
  C: TCopied;
begin
  if FSelected = nil then
    Exit;
  FCopied := nil;
  for Id in FSelected do
    if Timeline.FindClip(Id, T, I) then
    begin
      C.Track := T;
      C.Clip := Timeline.Tracks[T].Clips[I];
      FCopied := FCopied + [C];
    end;
end;

procedure TTimelineView.Paste;
var
  First: Integer;
  C: TCopied;
  Clip: TClip;
  Ids: TArray<string>;
begin
  if (FCopied = nil) or (Timeline = nil) then
    Exit;
  First := MaxInt;
  for C in FCopied do
    First := Min(First, C.Clip.StartMs);
  BeginDraft;
  for C in FCopied do
  begin
    Clip := C.Clip;
    Clip.Id := NewId;
    Clip.StartMs := EnsureRange(Clip.StartMs - First + Round(Position), 0, MaxTimelineMs - Clip.LengthMs);
    if (C.Track > High(FDraft.Tracks)) or (FDraft.Tracks[C.Track].Audio <> (Clip.FileName <> '')) or
      ((Clip.ItemId <> '') and (FController.Engine.Project.FindItem(Clip.ItemId) = nil)) then
      Continue;
    FDraft.Tracks[C.Track].Clips := FDraft.Tracks[C.Track].Clips + [Clip];
    Ids := Ids + [Clip.Id];
  end;
  FDraft.Settle(Ids);
  if Ids = nil then
    CancelDrag
  else
    Commit(Tr('Einfügen'));
  Select(Ids);
end;

procedure TTimelineView.DuplicateSelected;
var
  Id: string;
  C: TClip;
  First, Last: Integer;
  New: TArray<string>;
begin
  if FSelected = nil then
    Exit;
  First := MaxInt;
  Last := 0;
  for Id in FSelected do
    if Timeline.GetClip(Id, C) then
    begin
      First := Min(First, C.StartMs);
      Last := Max(Last, C.EndMs);
    end;
  BeginDraft;
  New := FDraft.DuplicateClips(FSelected, Last - First);
  Commit(Tr('Verdoppeln'));
  Select(New);
end;

procedure TTimelineView.AddMarker;
var
  At: Integer;
begin
  At := Round(Position);
  Edit(Tr('Marke setzen'),
    procedure(T: TTimeline)
    begin
      T.SetMarker(At, Tr('Marke ') + (Length(T.Markers) + 1).ToString);
    end);
end;

procedure TTimelineView.RenameTrack(Index: Integer);
var
  Name: string;
begin
  Name := Timeline.Tracks[Index].Name;
  if AskText(Tr('Spur'), Tr('Name der Spur'), Name) then
    Edit(Tr('Spur umbenennen'),
      procedure(T: TTimeline)
      begin
        T.Tracks[Index].Name := Name;
      end);
end;

procedure TTimelineView.RenameMarker(Index: Integer);
var
  Name: string;
begin
  Name := Timeline.Markers[Index].Name;
  if AskText(Tr('Marke'), Tr('Name der Marke'), Name) then
    Edit(Tr('Marke umbenennen'),
      procedure(T: TTimeline)
      begin
        T.Markers[Index].Name := Name;
      end);
end;

procedure TTimelineView.FindFile(const ClipId: string);
var
  D: TOpenDialog;
  C: TClip;
  Name: string;
begin
  if not Timeline.GetClip(ClipId, C) then
    Exit;
  D := TOpenDialog.Create(nil);
  try
    D.Title := ExtractFileName(C.FileName) + Tr(' suchen');
    D.Filter := Tr('Musik|*') + StringReplace(AudioExtensions, ';', ';*', [rfReplaceAll]);
    D.Options := D.Options + [ofFileMustExist];
    if not D.Execute(GetParentForm(Self).Handle) then
      Exit;
    Name := D.FileName;
  finally
    D.Free;
  end;
  Edit(Tr('Musikdatei zuordnen'),
    procedure(T: TTimeline)
    var
      I, K: Integer;
    begin
      for I := 0 to High(T.Tracks) do
        for K := 0 to High(T.Tracks[I].Clips) do
          if SameText(T.Tracks[I].Clips[K].FileName, C.FileName) then
            T.Tracks[I].Clips[K].FileName := Name;
    end);
end;

procedure TTimelineView.ShowMenu(X, Y: Integer);
var
  H: TTimelineHit;
  Index: Integer;
  Id: string;
  P: TPoint;

  procedure Add(const Text: string; const Proc: TProc; Enabled: Boolean = True);
  var
    M: TActionItem;
  begin
    M := TActionItem.Create(FMenu);
    M.Caption := Text;
    M.Proc := Proc;
    M.Enabled := Enabled;
    FMenu.Items.Add(M);
  end;

begin
  FMenu.Items.Clear;
  H := HitTest(X, Y);
  if H.Marker >= 0 then
  begin
    Index := H.Marker;
    Add(Tr('Marke umbenennen …'), procedure begin RenameMarker(Index) end);
    Add(Tr('Marke löschen'),
      procedure
      begin
        Edit(Tr('Marke löschen'), procedure(T: TTimeline) begin T.DeleteMarker(T.Markers[Index].TimeMs) end);
      end);
  end
  else if Y < RulerHeight then
  begin
    Add(Tr('Marke am Abspielstrich setzen (M)'), AddMarker);
    Add(Tr('Wiederholung aufheben'),
      procedure
      begin
        Edit(Tr('Wiederholung aufheben'),
          procedure(T: TTimeline)
          begin
            T.Loop := False;
            T.LoopFromMs := 0;
            T.LoopToMs := 0;
          end);
      end, Timeline.LoopToMs > Timeline.LoopFromMs);
  end
  else if X < HeaderWidth then
  begin
    Index := H.Track;
    Add(Tr('Neue Lichtspur'), procedure begin FTrack := FController.AddTrack(FId, False); Changed end);
    Add(Tr('Neue Musikspur'), procedure begin FTrack := FController.AddTrack(FId, True); Changed end);
    if Index >= 0 then
    begin
      Add('-', nil);
      Add(Tr('Umbenennen …'), procedure begin RenameTrack(Index) end);
      Add(Tr('Spur löschen'),
        procedure
        begin
          Edit(Tr('Spur löschen'), procedure(T: TTimeline) begin Delete(T.Tracks, Index, 1) end);
        end);
    end;
  end
  else
  begin
    if H.Clip >= 0 then
    begin
      Id := Timeline.Tracks[H.Track].Clips[H.Clip].Id;
      if not IsChosen(Id) then
        Select([Id]);
      Add(Tr('Am Abspielstrich teilen (S)'), SplitSelected);
      Add(Tr('Verdoppeln (Strg+D)'), DuplicateSelected);
      Add(Tr('Kopieren (Strg+C)'), CopySelected);
      Add(Tr('Löschen (Entf)'), DeleteSelected);
      if Timeline.Tracks[H.Track].Audio then
        Add(Tr('Andere Datei zuordnen …'), procedure begin FindFile(Id) end);
      Add('-', nil);
    end;
    Add(Tr('Einfügen (Strg+V)'), Paste, FCopied <> nil);
    Add(Tr('Musik einfügen …'), ChooseMusic);
    Add(Tr('Auswahl wiederholen'),
      procedure
      begin
        Edit(Tr('Wiederholung'),
          procedure(T: TTimeline)
          var
            C: TClip;
            Each: string;
          begin
            T.LoopFromMs := MaxInt;
            T.LoopToMs := 0;
            for Each in FSelected do
              if T.GetClip(Each, C) then
              begin
                T.LoopFromMs := Min(T.LoopFromMs, C.StartMs);
                T.LoopToMs := Max(T.LoopToMs, C.EndMs);
              end;
            T.Loop := True;
          end);
      end, FSelected <> nil);
  end;
  P := ClientToScreen(Point(X, Y));
  FMenu.Popup(P.X, P.Y);
end;

{ --- Maus --- }

procedure TTimelineView.UpdateCursor(X, Y: Integer);
var
  H: TTimelineHit;
begin
  H := HitTest(X, Y);
  case H.Drag of
    tdLeft, tdRight: Cursor := crSizeWE;
    tdFadeIn, tdFadeOut, tdVolume: Cursor := crHandPoint;
    tdHeight: Cursor := crSizeNS;
  else
    Cursor := crDefault;
  end;
  if (H.Track <> FHit.Track) or (H.Clip <> FHit.Clip) then
  begin
    FHit := H;
    FDirty := True;
    Invalidate;
  end;
end;

procedure TTimelineView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Id: string;
  Index: Integer;
begin
  inherited;
  if Timeline = nil then
    Exit;
  if CanFocus then
    SetFocus;
  CancelDrag;
  FHit := HitTest(X, Y);
  FDragStart := Point(X, Y);
  FMouse := FDragStart;
  FDragMs := MsOf(X);
  FDragLeft := FLeft;
  FDragTop := FTop;
  FMoved := False;
  if FHit.Track >= 0 then
    FTrack := FHit.Track;
  if Button in [mbRight, mbMiddle] then
  begin
    FDrag := tdPan;
    Exit;
  end;
  if FHit.Mute then
  begin
    Index := FHit.Track;
    Edit(Tr('Spur stumm schalten'), procedure(T: TTimeline) begin T.Tracks[Index].Muted := not T.Tracks[Index].Muted end);
    Exit;
  end;
  FDrag := FHit.Drag;
  if FHit.Clip >= 0 then
  begin
    Id := Timeline.Tracks[FHit.Track].Clips[FHit.Clip].Id;
    if ssCtrl in Shift then
    begin
      if IsChosen(Id) then
      begin
        Delete(FSelected, IndexText(Id, FSelected), 1);
        FDrag := tdNone;
        Select(FSelected);
      end
      else
        Select(FSelected + [Id]);
    end
    else if not IsChosen(Id) then
      Select([Id]);
  end
  else if (FDrag = tdSelect) and not(ssCtrl in Shift) then
    Select(nil);
  if FDrag in [tdSeek, tdVolume] then
    DragTo(X, Y);
  FDirty := True;
  Invalidate;
end;

procedure TTimelineView.MouseMove(Shift: TShiftState; X, Y: Integer);
begin
  inherited;
  if (Timeline = nil) or (FGhost <> '') then
    Exit;
  if FDrag = tdNone then
  begin
    UpdateCursor(X, Y);
    Exit;
  end;
  FAltSnap := ssAlt in Shift;
  FMouse := Point(X, Y);
  // Ein Klick mit leicht zittriger Hand verschiebt noch nichts
  if not FMoved and (Abs(X - FDragStart.X) < S(4)) and (Abs(Y - FDragStart.Y) < S(4)) then
    Exit;
  FMoved := True;
  DragTo(X, Y);
end;

procedure TTimelineView.DragTo(X, Y: Integer);
var
  Ms, A, B: Double;
  C: TClip;
  Base: TTimeline;
  Track, Steps, I: Integer;
  HitA, HitB: Boolean;
  D: IAudioData;
  Name: string;
  R: TRect;
begin
  Base := Timeline;
  if Base = nil then
  begin
    CancelDrag;
    Exit;
  end;
  Ms := MsOf(X);
  FSnapLine := -1;
  C := Default(TClip);
  if FDrag in [tdMove, tdLeft, tdRight, tdFadeIn, tdFadeOut] then
  begin
    if (FHit.Track > High(Base.Tracks)) or (FHit.Clip > High(Base.Tracks[FHit.Track].Clips)) then
    begin
      CancelDrag;
      Exit;
    end;
    C := Base.Tracks[FHit.Track].Clips[FHit.Clip];
  end;
  if FDrag in [tdMove, tdLeft, tdRight, tdFadeIn, tdFadeOut, tdHeight, tdVolume, tdLoop, tdMarker] then
    BeginDraft;
  case FDrag of
    tdSeek: Seek(SnapOne(Ms, nil));
    tdPan:
      begin
        FLeft := Max(0, FDragLeft - (X - FDragStart.X) / FScale);
        FTop := FDragTop - (Y - FDragStart.Y);
        Limit;
      end;
    tdMove:
      begin
        Ms := C.StartMs + Ms - FDragMs;
        A := Snapped(Ms, FSelected, HitA);
        B := Snapped(Ms + C.LengthMs, FSelected, HitB) - C.LengthMs;
        if HitA and (not HitB or (Abs(A - Ms) <= Abs(B - Ms))) then
        begin
          Ms := A;
          FSnapLine := A;
        end
        else if HitB then
        begin
          Ms := B;
          FSnapLine := B + C.LengthMs;
        end;
        // Spurwechsel zählt nur Spuren derselben Art
        Steps := 0;
        Track := TrackAt(Y);
        if Track >= 0 then
          for I := Min(Track, FHit.Track) + 1 to Max(Track, FHit.Track) do
            Inc(Steps, Ord(Base.Tracks[IfThen(Track > FHit.Track, I, I - 1)].Audio = Base.Tracks[FHit.Track].Audio));
        if Track < FHit.Track then
          Steps := -Steps;
        FDraft.MoveClips(FSelected, Round(Ms) - C.StartMs, Steps);
      end;
    tdLeft:
      begin
        Ms := EnsureRange(SnapOne(Ms, [C.Id]), Max(0, IfThen(C.FileName <> '', C.StartMs - C.OffsetMs, 0)),
          C.EndMs - MinClipMs);
        C.CutStart(Round(Ms));
        FDraft.SetClip(C);
        FDraft.Settle([C.Id]);
      end;
    tdRight:
      begin
        Ms := EnsureRange(SnapOne(Ms, [C.Id]), C.StartMs + MinClipMs, MaxTimelineMs);
        if C.FileName <> '' then
        begin
          D := FController.Engine.AudioFile(C.FileName);
          if (D <> nil) and (D.Data.DurationMs > C.OffsetMs + MinClipMs) then
            Ms := Min(Ms, C.StartMs + D.Data.DurationMs - C.OffsetMs);
        end;
        C.LengthMs := Round(Ms) - C.StartMs;
        FDraft.SetClip(C);
        FDraft.Settle([C.Id]);
      end;
    tdFadeIn:
      begin
        C.FadeInMs := Round(EnsureRange(SnapOne(Ms, [C.Id]) - C.StartMs, 0, C.LengthMs - C.FadeOutMs));
        FDraft.SetClip(C);
      end;
    tdFadeOut:
      begin
        C.FadeOutMs := Round(EnsureRange(C.EndMs - SnapOne(Ms, [C.Id]), 0, C.LengthMs - C.FadeInMs));
        FDraft.SetClip(C);
      end;
    tdHeight:
      begin
        I := Base.Tracks[FHit.Track].Height + MulDiv(Y - FDragStart.Y, 96, S(96));
        FDraft.Tracks[FHit.Track].Height := EnsureRange(I, MinTrackHeight, MaxTrackHeight);
      end;
    tdVolume:
      begin
        R := VolumeRect(FHit.Track);
        FDraft.Tracks[FHit.Track].Volume := EnsureRange((X - R.Left) / Max(1, R.Width), 0, 1);
      end;
    tdLoop:
      begin
        A := SnapOne(FDragMs, nil);
        B := SnapOne(Ms, nil);
        FDraft.LoopFromMs := Round(Min(A, B));
        FDraft.LoopToMs := Round(Max(A, B));
        FDraft.Loop := FDraft.LoopToMs > FDraft.LoopFromMs;
      end;
    tdMarker:
      begin
        Name := Base.Markers[FHit.Marker].Name;
        FDraft.DeleteMarker(Base.Markers[FHit.Marker].TimeMs);
        FDraft.SetMarker(Round(SnapOne(Ms, nil)), Name);
      end;
  end;
  FDirty := True;
  Invalidate;
end;

procedure TTimelineView.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
const
  Names: array [TTimelineDrag] of string = ('', '', 'Blöcke verschieben', 'Anfang ändern', 'Ende ändern', 'Einblenden',
    'Ausblenden', '', '', 'Spurhöhe', 'Lautstärke', 'Spur verschieben', 'Wiederholung', 'Marke verschieben');
var
  Kind: TTimelineDrag;
  Moved: Boolean;
  Ids: TArray<string>;
  R, Hit: TRect;
  T: TTimeline;
  I, From: Integer;
  C: TClip;
begin
  Kind := FDrag;
  Moved := FMoved;
  FDrag := tdNone;
  FSnapLine := -1;
  T := Timeline;
  if T = nil then
    Exit;
  case Kind of
    tdPan:
      if not Moved and (Button = mbRight) then
        ShowMenu(X, Y);
    tdSelect:
      if Moved then
      begin
        R := TRect.Create(FDragStart, Point(X, Y), True);
        if ssCtrl in Shift then
          Ids := FSelected;
        for I := 0 to High(T.Tracks) do
          for C in T.Tracks[I].Clips do
            if IntersectRect(Hit, R, ClipRect(I, C)) and (IndexText(C.Id, Ids) < 0) then
              Ids := Ids + [C.Id];
        Select(Ids);
      end;
    tdTrack:
      begin
        From := FHit.Track;
        I := TrackAt(Y);
        if Moved and (I >= 0) and (I <> From) then
        begin
          FTrack := I;
          Edit(Tr(Names[Kind]),
            procedure(T: TTimeline)
            var
              Track: TTrack;
            begin
              Track := T.Tracks[From];
              Delete(T.Tracks, From, 1);
              Insert(Track, T.Tracks, I);
            end);
        end;
      end;
    tdMove, tdLeft, tdRight, tdFadeIn, tdFadeOut, tdHeight, tdVolume, tdLoop, tdMarker:
      if FDraft <> nil then
        Commit(Tr(Names[Kind]));
  end;
  FreeAndNil(FDraft);
  FDirty := True;
  Invalidate;
  inherited;
end;

procedure TTimelineView.DblClick;
var
  H: TTimelineHit;
begin
  inherited;
  if Timeline = nil then
    Exit;
  H := HitTest(FMouse.X, FMouse.Y);
  CancelDrag;
  if H.Marker >= 0 then
    RenameMarker(H.Marker)
  else if (H.Drag = tdTrack) and not H.Mute then
    RenameTrack(H.Track)
  else if (H.Drag = tdSelect) and (FMouse.Y > RulerHeight) then
    ShowAll;
end;

function TTimelineView.HandleKey(Key: Word; Shift: TShiftState): Boolean;
var
  Step: Integer;
  Ids: TArray<string>;
  T: TTrack;
  C: TClip;
begin
  Result := Timeline <> nil;
  if not Result then
    Exit;
  Shift := Shift * [ssCtrl, ssAlt, ssShift];
  if Shift = [ssCtrl] then
    case Key of
      Ord('C'): CopySelected;
      Ord('X'):
        begin
          CopySelected;
          DeleteSelected;
        end;
      Ord('V'): Paste;
      Ord('D'): DuplicateSelected;
      Ord('A'):
        begin
          for T in Timeline.Tracks do
            for C in T.Clips do
              Ids := Ids + [C.Id];
          Select(Ids);
        end;
    else
      Result := False;
    end
  else if (Shift = []) or (Shift = [ssShift]) then
    case Key of
      VK_SPACE: PlayPause;
      VK_HOME: Seek(0);
      VK_END: Seek(Timeline.LengthMs);
      VK_DELETE: DeleteSelected;
      Ord('S'): SplitSelected;
      Ord('M'): AddMarker;
      VK_ESCAPE:
        if FDrag <> tdNone then
          CancelDrag
        else
          Select(nil);
      VK_LEFT, VK_RIGHT:
        begin
          Step := IfThen(ssShift in Shift, 1000, 100);
          if Key = VK_LEFT then
            Step := -Step;
          Ids := FSelected;
          if Ids = nil then
            Seek(Position + Step)
          else
            Edit(Tr('Blöcke verschieben'), procedure(T: TTimeline) begin T.MoveClips(Ids, Step, 0) end);
        end;
    else
      Result := False;
    end
  else
    Result := False;
end;

{ TTimelineDock }

const
  ToolStart = 1;
  ToolPlay = 2;
  ToolStop = 3;
  ToolRecord = 4;
  ToolLoop = 5;
  ToolSnap = 6;
  ToolFit = 7;
  ToolLight = 8;
  ToolMusic = 9;
  ToolSplit = 10;
  ToolMarker = 11;

constructor TTimelineDock.Create(AForm: TPcdForm; AParent: TWinControl; AController: TController);
var
  Bar, Side: TPanel;
  X: Integer;

  function Tool(Id: Integer; const Text, Icon, HintText: string; Style: TPcdButtonStyle = bsFlat): TPcdButton;
  begin
    Result := FForm.AddButton(Bar, Text, Icon, X, 5, IfThen(Text = '', 40, 0), ToolClick, Style);
    Result.Tag := Id;
    Result.Hint := HintText;
    Result.ShowHint := True;
    Result.TabStop := False;
    Inc(X, Result.Width + 4);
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
  Color := ColPanel;
  Height := 330;

  Side := FForm.AddPanel(Self, alRight, 236, ColPanel);
  Bar := FForm.AddPanel(Side, alTop, 42, ColPanel);
  FForm.AddLabel(Bar, Tr('Auf eine Spur ziehen'), 12, 13, 220);
  Bar := FForm.AddPanel(Side, alBottom, 42, ColPanel);
  FSearch := FForm.AddEdit(Bar, 6, 7, 190);
  FSearch.TextHint := Tr('Suchen: Name, Kategorie, Art');
  FSearch.OnChange := SearchChange;
  FSearch.OnKeyDown := SearchKeyDown;
  FSearchClear := FForm.AddButton(Bar, '', IcCancel, 200, 4, 30, SearchClearClick, bsFlat);
  FSearchClear.Hint := Tr('Suche leeren (Esc)');
  FSearchClear.ShowHint := True;
  FSearchClear.TabStop := False;
  FSearchClear.Enabled := False;
  FLibrary := TPcdList.Create(AForm);
  FLibrary.Parent := Side;
  FLibrary.AlignWithMargins := True;
  FLibrary.Margins.SetBounds(6, 0, 0, 0);
  FLibrary.Align := alClient;
  FLibrary.BackColor := ColBack;
  FLibrary.EmptyText := Tr('Speichere zuerst unter "Programmieren" eine Szene.');
  FLibrary.OnActivate := LibraryActivate;
  FLibrary.OnDragOut := LibraryDrag;

  Bar := FForm.AddPanel(Self, alTop, 44, ColPanel);
  X := 8;
  Tool(ToolStart, '', IcToStart, Tr('Zum Anfang (Pos1)'));
  FPlay := Tool(ToolPlay, '', IcPlay, Tr('Abspielen und anhalten (Leertaste)'), bsPrimary);
  Tool(ToolStop, '', IcStop, Tr('Beenden und Licht ausblenden'));
  FRecord := Tool(ToolRecord, '', IcRecord,
    Tr('Aufnehmen: Was du währenddessen startest, wird zu Blöcken auf der markierten Spur'));
  FTime := FForm.AddLabel(Bar, '0:00,0', X + 8, 7, 126, False);
  FTime.Font.Height := -22;
  FTime.Height := 30;
  Inc(X, 140);
  FLoop := Tool(ToolLoop, '', IcLoop, Tr('Wiederholen. Den Bereich ziehst du ganz oben über dem Zeitlineal auf.'));
  FSnapBtn := Tool(ToolSnap, Tr('Einrasten'), '', Tr('Blöcke rasten an Rändern, Marken und Takten ein (Alt: vorübergehend aus)'));
  Tool(ToolSplit, Tr('Teilen'), '', Tr('Blöcke am Abspielstrich teilen (S)'));
  Tool(ToolMarker, Tr('Marke'), '', Tr('Marke am Abspielstrich setzen (M)'));
  Tool(ToolFit, '', IcFit, Tr('Alles zeigen'));
  Inc(X, 12);
  Tool(ToolLight, Tr('Lichtspur'), IcAdd, Tr('Weitere Lichtspur'));
  Tool(ToolMusic, Tr('Musik'), IcAdd, Tr('Musikdatei einfügen'));
  FNote := FForm.AddLabel(Bar, '', X + 6, 13, 600);
  FNote.Font.Color := ColWarn;

  FView := TTimelineView.Create(AForm);
  FView.Controller := AController;
  FView.Parent := Self;
  FView.Align := alClient;
end;

procedure TTimelineDock.ToolClick(Sender: TObject);
var
  T: TTimeline;
begin
  if FView.Timeline = nil then
    Exit;
  case TControl(Sender).Tag of
    ToolStart: FView.Seek(0);
    ToolPlay: FView.PlayPause;
    ToolStop: FView.Stop;
    ToolRecord: FView.ToggleRecording;
    ToolLoop:
      FView.Edit(Tr('Wiederholung'), procedure(T: TTimeline) begin T.Loop := not T.Loop end);
    ToolSnap: FView.SnapActive := not FView.SnapActive;
    ToolFit: FView.ShowAll;
    ToolLight: FController.AddTrack(FView.Id, False);
    ToolMusic: FView.ChooseMusic;
    ToolSplit: FView.SplitSelected;
    ToolMarker: FView.AddMarker;
  end;
  T := FView.Timeline;
  if T <> nil then
    FLoop.Down := T.Loop;
  UpdateLive;
end;

procedure TTimelineDock.LibraryActivate(Sender: TObject; const Id: string);
begin
  FView.InsertItem(Id);
end;

procedure TTimelineDock.LibraryDrag(Sender: TObject; const Id: string; Screen: TPoint; Phase: TPcdDragPhase);
begin
  case Phase of
    dpMove: FView.DropPreview(Id, Screen);
    dpDrop: FView.DropEnd(True);
    dpCancel: FView.DropEnd(False);
  end;
end;

procedure TTimelineDock.SearchChange(Sender: TObject);
begin
  FSearchClear.Enabled := FSearch.Text <> '';
  ShowLibrary;
  if FSearch.Text = '' then
    Exit;
  FLibrary.WheelScroll(MaxInt div 1000); // Treffer von oben zeigen
end;

procedure TTimelineDock.SearchClearClick(Sender: TObject);
begin
  FSearch.Clear;
  if FSearch.CanFocus then
    FSearch.SetFocus;
end;

procedure TTimelineDock.SearchKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    FSearch.Clear;
    Key := 0;
  end;
end;

/// Jedes Wort muss im Namen, in der Kategorie oder in der Art vorkommen
procedure TTimelineDock.ShowLibrary;
const
  Plural: array [ikScene .. ikNodes] of string = ('Szenen', 'Sequenzen', 'Effekte', 'Lichtpunkte');
var
  K: TItemKind;
  Item: TShowItem;
  I: TPcdItem;
  Items: TArray<TPcdItem>;
  First, Any: Boolean;
  Words: TArray<string>;

  function Matches(Item: TShowItem): Boolean;
  var
    W, Text: string;
  begin
    Text := (Item.Name + ' ' + Item.Category + ' ' + Tr(Plural[Item.Kind]) + ' ' + Tr(ItemKindNames[Item.Kind])).ToLower;
    Result := True;
    for W in Words do
      Result := Result and Text.Contains(W);
  end;

begin
  Words := string(FSearch.Text).ToLower.Split([' '], TStringSplitOptions.ExcludeEmpty);
  Any := False;
  for K := ikScene to ikNodes do
  begin
    First := True;
    for Item in FController.Engine.Project.AllItems do
      if Item.Kind = K then
      begin
        Any := True;
        if not Matches(Item) then
          Continue;
        I := Default(TPcdItem);
        if First then
        begin
          I.Id := '#' + Tr(Plural[K]);
          I.Title := Tr(Plural[K]);
          I.Header := True;
          Items := Items + [I];
          I := Default(TPcdItem);
          First := False;
        end;
        I.Id := Item.Id;
        I.Title := Item.Name;
        I.Colors := FController.ItemColors(Item);
        Items := Items + [I];
      end;
  end;
  FLibrary.EmptyText := IfThen(Any, Tr('Nichts gefunden.'), Tr('Speichere zuerst unter "Programmieren" eine Szene.'));
  FLibrary.SetItems(Items);
end;

procedure TTimelineDock.Refresh;
begin
  ShowLibrary;
  if FView.Timeline <> nil then
    FLoop.Down := FView.Timeline.Loop;
  FView.Changed;
end;

procedure TTimelineDock.UpdateLive;
var
  Playing: Boolean;
  Note: string;
  T: TTimeline;
begin
  FView.UpdateLive;
  T := FView.Timeline;
  if T = nil then
    Exit;
  Playing := FController.Engine.TimelinePlaying(FView.Id);
  if FPlay.Icon <> IfThen(Playing, IcPause, IcPlay) then
  begin
    FPlay.Icon := IfThen(Playing, IcPause, IcPlay);
    FPlay.Invalidate;
  end;
  FRecord.Down := FController.RecordingId = FView.Id;
  FRecord.Style := TPcdButtonStyle(IfThen(FRecord.Down, Ord(bsDanger), Ord(bsFlat)));
  FSnapBtn.Down := FView.SnapActive;
  if FTime.Caption <> TimeText(FView.Position, 1) then
    FTime.Caption := TimeText(FView.Position, 1);
  Note := FController.Engine.TimelineError(FView.Id);
  if (Note = '') and T.Timecode and Playing and not FController.Engine.TimelineRunning(FView.Id) then
    Note := IfThen(FController.Engine.Timecode.Seen, Tr('Timecode steht'), Tr('wartet auf Timecode'));
  if FRecord.Down then
    Note := Tr('Aufnahme: Starte Szenen über Fernbedienung, Kontrollpanel oder die Listen');
  if FNote.Caption <> Note then
    FNote.Caption := Note;
end;

{ TTransportBar }

constructor TTransportBar.Create(AForm: TPcdForm; AParent: TWinControl; AController: TController);
begin
  inherited Create(AForm);
  FController := AController;
  Parent := AParent;
  BevelOuter := bvNone;
  ShowCaption := False;
  StyleElements := [];
  ParentBackground := False;
  Color := ColPanel;
  Height := 48;
  FPlay := AForm.AddButton(Self, '', IcPause, 10, 6, 44, PlayClick, bsPrimary);
  AForm.AddButton(Self, '', IcStop, 58, 6, 44, StopClick, bsFlat);
  FName := AForm.AddLabel(Self, '', 116, 14, 250, False);
  FTime := AForm.AddLabel(Self, '', 374, 14, 140);
  FSlider := TPcdSlider.Create(AForm);
  FSlider.Parent := Self;
  FSlider.Compact := True;
  FSlider.Active := True;
  FSlider.SetBounds(520, 7, 400, 34);
  FSlider.OnChange := SliderChange;
end;

procedure TTransportBar.Resize;
begin
  inherited;
  if FSlider <> nil then
    FSlider.Width := Max(FSlider.Height, ClientWidth - FSlider.Left - FSlider.Height div 3);
end;

procedure TTransportBar.PlayClick(Sender: TObject);
begin
  if FController.Engine.IsActive(FId) then
    FController.PlayPause(FId);
end;

procedure TTransportBar.StopClick(Sender: TObject);
begin
  if FController.Engine.Project.FindItem(FId) <> nil then
    FController.Engine.StopItem(FId);
end;

procedure TTransportBar.SliderChange(Sender: TObject; Value: Double);
var
  Item: TShowItem;
begin
  Item := FController.Engine.Project.FindItem(FId);
  if Item is TTimeline then
    FController.Engine.SeekTimeline(FId, Value * TTimeline(Item).LengthMs);
end;

function TTransportBar.UpdateLive: Boolean;
var
  Item, Found: TShowItem;
  Icon: string;
begin
  Found := nil;
  for Item in FController.Engine.Project.Flows do
    if (Item.Kind = ikTimeline) and FController.Engine.IsActive(Item.Id) and ((Found = nil) or (Item.Id = FId)) then
      Found := Item;
  Result := Found <> nil;
  if not Result then
    Exit;
  FId := Found.Id;
  if FName.Caption <> Found.Name then
    FName.Caption := Found.Name;
  if FTime.Caption <> FController.ItemInfo(Found) then
    FTime.Caption := FController.ItemInfo(Found);
  Icon := IfThen(FController.Engine.TimelinePlaying(FId), IcPause, IcPlay);
  if FPlay.Icon <> Icon then
  begin
    FPlay.Icon := Icon;
    FPlay.Invalidate;
  end;
  if not FSlider.IsDragging then
    FSlider.Value := EnsureRange(FController.Engine.TimelinePosition(FId) / Max(1, TTimeline(Found).LengthMs), 0, 1);
end;

end.
