unit App.Stage3D;

{ Einfache räumliche Darstellung der Bühne für die Bühnenansicht. Zeichnet mit Direct2D und
  rechnet die Perspektive selbst: Raum, Strahlen, Lichtflecke auf Boden und Wänden, Gobos.
  Woher die Richtungen kommen, steht in PCD.Aim. }

interface

uses
  Winapi.D2D1, System.Types, System.Generics.Collections, PCD.Aim, PCD.Color, PCD.Project, App.Controller;

const
  GoboSize = 64;

type
  /// Helligkeit eines Gobos, eingelesen aus seinem Bild
  TGoboMask = class
    Light: array [0 .. GoboSize - 1, 0 .. GoboSize - 1] of Single;
    Tint: TRGB;
    Plain: Boolean; // nichts zu sehen: offen oder unbrauchbar
    constructor Create(const FileName: string);
    /// X und Y von -1 bis 1
    function At(X, Y: Single): Single;
  end;

  /// Umriss auf dem Lichtfleck, Koordinaten von -1 bis 1
  TOutline = TArray<TPointF>;

  TStage3D = class
  private
    FTarget: ID2D1RenderTarget;
    FBrush: ID2D1SolidColorBrush;
    FFont: IDWriteTextFormat;
    FController: TController;
    FWidth, FHeight, FPpi: Integer;
    FYaw, FPitch, FZoom: Double;
    FShift: TPointF; // Verschiebung in Fensterbreiten
    FEye, FRight, FUp, FForward: TVec;
    FFocal: Double;
    FMasks: TObjectDictionary<string, TGoboMask>;
    FTurns: TDictionary<string, Double>; // Drehung laufender Gobos in Umdrehungen
    FDrawnAt: UInt64;
    FPassed: Double; // Sekunden seit dem vorigen Bild
    FMoving: Boolean;
    function MaskOf(const Image: string): TGoboMask;
    /// Umrisse der beleuchteten Stellen für zwei Helligkeiten; False = kein Muster
    function Pattern(F: TFixture; const V: TFixtureVisual; out Soft, Hard: TArray<TOutline>; out Tint: TRGB): Boolean;
    procedure DrawPattern(const B: TBeam; const C: TRGB; const Soft, Hard: TArray<TOutline>);
    procedure Aim;
    function Project: TProject;
    function Depth(const P: TVec): Double;
    /// Kürzt eine Strecke, die hinter die Kamera reicht
    function Clip(const From, P: TVec): TVec;
    function ToScreen(const P: TVec): TD2D1Point2F;
    function Shape(const Points: TArray<TD2D1Point2F>): ID2D1Geometry;
    procedure SetBrush(const C: TRGB; Opacity: Single);
    procedure Line(const A, B: TVec; Width: Single = 1);
    procedure DrawRoom;
    procedure DrawBeam(const B: TBeam; const C: TRGB; Strength: Single);
    procedure DrawLight(F: TFixture; const V: TFixtureVisual);
    procedure DrawBody(F: TFixture; const V: TFixtureVisual);
    function CellPoint(F: TFixture; CX, CY: Double): TVec;
  public
    constructor Create;
    destructor Destroy; override;
    /// Im letzten Bild drehte sich etwas, es muss weiter gezeichnet werden
    property Moving: Boolean read FMoving;
    procedure Reset;
    procedure Turn(DX, DY: Integer);
    procedure Pan(DX, DY: Integer);
    procedure Zoom(Factor: Double);
    procedure SetView(Controller: TController; Width, Height, Ppi: Integer);
    procedure Draw(const Target: ID2D1RenderTarget; const Brush: ID2D1SolidColorBrush; const Font: IDWriteTextFormat;
      const Visuals: TArray<TFixtureVisual>);
    function FixtureAt(X, Y: Integer): TFixture;
    function PointOf(const P: TVec): TPoint;
  end;

implementation

uses
  PCD.Lang, System.SysUtils, System.Math, System.UITypes, System.Generics.Defaults, Winapi.Windows, Vcl.Graphics,
  Vcl.Direct2D, App.Theme;

const
  Near = 0.4;
  BodySize = 0.16;

function Rgb3(C: TColor): TRGB;
begin
  Result := TRGB.Create(GetRValue(C) / 255, GetGValue(C) / 255, GetBValue(C) / 255);
end;

/// Kleinste Hülle um alle Punkte
function Hull(Points: TArray<TD2D1Point2F>): TArray<TD2D1Point2F>;

  function Turn(const A, B, C: TD2D1Point2F): Double;
  begin
    Result := (B.X - A.X) * (C.Y - A.Y) - (B.Y - A.Y) * (C.X - A.X);
  end;

var
  H: TArray<TD2D1Point2F>;
  N, I, First: Integer;
begin
  if Length(Points) < 3 then
    Exit(Points);
  TArray.Sort<TD2D1Point2F>(Points, TComparer<TD2D1Point2F>.Construct(
    function(const A, B: TD2D1Point2F): Integer
    begin
      Result := CompareValue(A.X, B.X, 1E-6);
      if Result = 0 then
        Result := CompareValue(A.Y, B.Y, 1E-6);
    end));
  SetLength(H, 2 * Length(Points) + 1);
  N := 0;
  for I := 0 to High(Points) do
  begin
    while (N >= 2) and (Turn(H[N - 2], H[N - 1], Points[I]) <= 0) do
      Dec(N);
    H[N] := Points[I];
    Inc(N);
  end;
  First := N + 1;
  for I := High(Points) - 1 downto 0 do
  begin
    while (N >= First) and (Turn(H[N - 2], H[N - 1], Points[I]) <= 0) do
      Dec(N);
    H[N] := Points[I];
    Inc(N);
  end;
  SetLength(H, Max(1, N - 1));
  Result := H;
end;

{ TGoboMask }

constructor TGoboMask.Create(const FileName: string);
var
  B: TBitmap;
  X, Y, Lit, All: Integer;
  P: PRGBQuad;
  Top, Sum: Double;
  C: TRGB;
begin
  inherited Create;
  Plain := True;
  Tint := TRGB.Create(1, 1, 1);
  if FileName = '' then
    Exit;
  B := TBitmap.Create;
  try
    B.PixelFormat := pf32bit;
    B.SetSize(GoboSize, GoboSize);
    B.Canvas.Brush.Color := clBlack;
    B.Canvas.FillRect(Rect(0, 0, GoboSize, GoboSize));
    if not DrawImage(B.Canvas, Rect(0, 0, GoboSize, GoboSize), FileName) then
      Exit;
    GdiFlush;
    Top := 0;
    Sum := 0;
    Lit := 0;
    All := 0;
    C := TRGB.Create(0, 0, 0);
    for Y := 0 to GoboSize - 1 do
    begin
      P := B.ScanLine[Y];
      for X := 0 to GoboSize - 1 do
      begin
        // Außerhalb des Kreises ist die Blende, was dort im Bild steht, zählt nicht
        if Hypot(X + 0.5 - GoboSize / 2, Y + 0.5 - GoboSize / 2) < GoboSize / 2 - 1.5 then
        begin
          Light[Y, X] := Max(P.rgbRed, Max(P.rgbGreen, P.rgbBlue)) / 255;
          Top := Max(Top, Light[Y, X]);
          Sum := Sum + Light[Y, X];
          Inc(All);
          if Light[Y, X] > 0.5 then
          begin
            C := TRGB.Create(C.R + P.rgbRed, C.G + P.rgbGreen, C.B + P.rgbBlue);
            Inc(Lit);
          end;
        end;
        Inc(P);
      end;
    end;
    if (Lit = 0) or (Sum / All > 0.93) then
      Exit;
    Plain := False;
    for Y := 0 to GoboSize - 1 do
      for X := 0 to GoboSize - 1 do
        Light[Y, X] := Light[Y, X] / Top;
    Top := Max(C.R, Max(C.G, C.B));
    Tint := TRGB.Create(C.R / Top, C.G / Top, C.B / Top);
  finally
    B.Free;
  end;
end;

function TGoboMask.At(X, Y: Single): Single;
var
  I, K: Integer;
begin
  X := (X + 1) * GoboSize / 2 - 0.5;
  Y := (Y + 1) * GoboSize / 2 - 0.5;
  I := Floor(X);
  K := Floor(Y);
  if (I < 0) or (K < 0) or (I >= GoboSize - 1) or (K >= GoboSize - 1) then
    Exit(0);
  X := X - I;
  Y := Y - K;
  Result := (Light[K, I] * (1 - X) + Light[K, I + 1] * X) * (1 - Y) + (Light[K + 1, I] * (1 - X) + Light[K + 1, I + 1] * X) * Y;
end;

const
  FieldSize = 44;

type
  TField = array [0 .. FieldSize, 0 .. FieldSize] of Single;

/// Geschlossene Umrisse aller Stellen über Level (Marching Squares). Der Rand von Field muss dunkel sein
function Outlines(const Field: TField; Level: Single): TArray<TOutline>;
const
  // Kanten eines Feldes: 0 oben, 1 rechts, 2 unten, 3 links. Je Muster der Ecken von welcher Kante zu
  // welcher, das Helle liegt immer auf derselben Seite. Ecken: 1 oben links, 2 oben rechts,
  // 4 unten rechts, 8 unten links
  Lines: array [0 .. 15] of array [0 .. 3] of ShortInt = ((-1, -1, -1, -1), (3, 0, -1, -1), (0, 1, -1, -1), (3, 1, -1, -1),
    (1, 2, -1, -1), (3, 0, 1, 2), (0, 2, -1, -1), (3, 2, -1, -1), (2, 3, -1, -1), (2, 0, -1, -1), (0, 1, 2, 3), (2, 1, -1, -1),
    (1, 3, -1, -1), (1, 0, -1, -1), (0, 3, -1, -1), (-1, -1, -1, -1));
  Edges = 2 * (FieldSize + 1) * (FieldSize + 1);
var
  Next: array [0 .. Edges - 1] of Integer; // 0 = keine, sonst Nummer der Folgekante + 1

  function EdgeOf(X, Y, Side: Integer): Integer;
  begin
    case Side of
      0: Result := 2 * (Y * (FieldSize + 1) + X);
      1: Result := 2 * (Y * (FieldSize + 1) + X + 1) + 1;
      2: Result := 2 * ((Y + 1) * (FieldSize + 1) + X);
    else
      Result := 2 * (Y * (FieldSize + 1) + X) + 1;
    end;
  end;

  function PointOn(Edge: Integer): TPointF;
  var
    X, Y: Integer;
    A, B, K: Single;
  begin
    X := (Edge div 2) mod (FieldSize + 1);
    Y := (Edge div 2) div (FieldSize + 1);
    A := Field[Y, X];
    if Odd(Edge) then
      B := Field[Y + 1, X]
    else
      B := Field[Y, X + 1];
    K := 0.5;
    if Abs(B - A) > 1E-6 then
      K := EnsureRange((Level - A) / (B - A), 0, 1);
    Result := PointF((X + K * Ord(not Odd(Edge))) / FieldSize * 2 - 1, (Y + K * Ord(Odd(Edge))) / FieldSize * 2 - 1);
  end;

var
  X, Y, I, Kind, E, N: Integer;
  O: TOutline;
begin
  Result := nil;
  FillChar(Next, SizeOf(Next), 0);
  for Y := 0 to FieldSize - 1 do
    for X := 0 to FieldSize - 1 do
    begin
      Kind := Ord(Field[Y, X] > Level) + 2 * Ord(Field[Y, X + 1] > Level) + 4 * Ord(Field[Y + 1, X + 1] > Level) +
        8 * Ord(Field[Y + 1, X] > Level);
      for I := 0 to 1 do
        if Lines[Kind][I * 2] >= 0 then
          Next[EdgeOf(X, Y, Lines[Kind][I * 2])] := EdgeOf(X, Y, Lines[Kind][I * 2 + 1]) + 1;
    end;
  for I := 0 to Edges - 1 do
    if Next[I] > 0 then
    begin
      SetLength(O, 32);
      N := 0;
      E := I;
      repeat
        if N = Length(O) then
          SetLength(O, N * 2);
        O[N] := PointOn(E);
        Inc(N);
        Kind := Next[E];
        Next[E] := 0;
        E := Kind - 1;
      until (E < 0) or (Next[E] = 0);
      SetLength(O, N);
      if N > 3 then
        Result := Result + [O];
      O := nil;
    end;
end;

/// Fläche mit Vorzeichen: bei beleuchteten Stellen positiv, bei Löchern darin negativ
function AreaOf(const O: TOutline): Double;
var
  I, K: Integer;
begin
  Result := 0;
  K := High(O);
  for I := 0 to High(O) do
  begin
    Result := Result + (O[I].X * O[K].Y - O[K].X * O[I].Y) / 2;
    K := I;
  end;
end;

{ TStage3D }

constructor TStage3D.Create;
begin
  inherited;
  FMasks := TObjectDictionary<string, TGoboMask>.Create([doOwnsValues]);
  FTurns := TDictionary<string, Double>.Create;
  Reset;
end;

destructor TStage3D.Destroy;
begin
  FTurns.Free;
  FMasks.Free;
  inherited;
end;

function TStage3D.MaskOf(const Image: string): TGoboMask;
begin
  if not FMasks.TryGetValue(Image, Result) then
  begin
    Result := TGoboMask.Create(GoboImageFile(Image));
    FMasks.Add(Image, Result);
  end;
end;

function TStage3D.Pattern(F: TFixture; const V: TFixtureVisual; out Soft, Hard: TArray<TOutline>; out Tint: TRGB): Boolean;
const
  FullSpeed = 0.6; // Umdrehungen je Sekunde
var
  Masks: array [0 .. 1] of TGoboMask;
  SA, CA: array [0 .. 1] of Double;
  I, X, Y: Integer;
  Turn: Double;
  PX, PY, L: Single;
  Field: TField;
begin
  Result := False;
  Tint := TRGB.Create(1, 1, 1);
  for I := 0 to 1 do
  begin
    Masks[I] := nil;
    if V.Gobos[I].Image = '' then
      Continue;
    Masks[I] := MaskOf(V.Gobos[I].Image);
    if Masks[I].Plain then
    begin
      Masks[I] := nil;
      Continue;
    end;
    Result := True;
    Tint := TRGB.Create(Tint.R * Masks[I].Tint.R, Tint.G * Masks[I].Tint.G, Tint.B * Masks[I].Tint.B);
    if not FTurns.TryGetValue(F.Id + I.ToString, Turn) then
      Turn := 0;
    if V.Gobos[I].Speed <> 0 then
    begin
      Turn := Frac(Turn + V.Gobos[I].Speed * FullSpeed * FPassed);
      FTurns.AddOrSetValue(F.Id + I.ToString, Turn);
      FMoving := True;
    end;
    SinCos((Turn + V.Gobos[I].Turn) * 2 * Pi, SA[I], CA[I]);
  end;
  if not Result then
    Exit;
  FillChar(Field, SizeOf(Field), 0);
  for Y := 1 to FieldSize - 1 do
    for X := 1 to FieldSize - 1 do
    begin
      PX := X / FieldSize * 2 - 1;
      PY := Y / FieldSize * 2 - 1;
      L := 1;
      for I := 0 to 1 do
        if Masks[I] <> nil then
          L := L * Masks[I].At(PX * CA[I] + PY * SA[I], PY * CA[I] - PX * SA[I]);
      Field[Y, X] := L;
    end;
  Soft := Outlines(Field, 0.3);
  Hard := Outlines(Field, 0.62);
end;

/// Strahl durch ein Gobo: das Muster auf Boden und Wänden und je heller Stelle ein Teilstrahl
procedure TStage3D.DrawPattern(const B: TBeam; const C: TRGB; const Soft, Hard: TArray<TOutline>);
const
  MaxRays = 10; // mehr Teilstrahlen sind nicht mehr zu unterscheiden
var
  Side, Other: TVec;
  Spread: Double;
  M, Strength: Single;

  function Project_(const O: TOutline): TArray<TD2D1Point2F>;
  var
    I: Integer;
  begin
    SetLength(Result, Length(O));
    for I := 0 to High(O) do
      Result[I] := ToScreen(Clip(B.From, HitRoom(Project, B.From, B.Dir + (Side * O[I].X + Other * O[I].Y) * Spread).P));
  end;

  procedure Spot(const List: TArray<TOutline>; Opacity: Single);
  var
    Path: ID2D1PathGeometry;
    Sink: ID2D1GeometrySink;
    O: TOutline;
    P: TArray<TD2D1Point2F>;
    I: Integer;
  begin
    if (List = nil) or Failed(D2DFactory.CreatePathGeometry(Path)) or Failed(Path.Open(Sink)) then
      Exit;
    Sink.SetFillMode(D2D1_FILL_MODE_ALTERNATE);
    for O in List do
    begin
      P := Project_(O);
      Sink.BeginFigure(P[0], D2D1_FIGURE_BEGIN_FILLED);
      for I := 1 to High(P) do
        Sink.AddLine(P[I]);
      Sink.EndFigure(D2D1_FIGURE_END_CLOSED);
    end;
    if Failed(Sink.Close) then
      Exit;
    SetBrush(TRGB.Create(C.R / M, C.G / M, C.B / M), Opacity);
    FTarget.FillGeometry(Path, FBrush);
  end;

var
  Rays: TArray<TOutline>;
  O: TOutline;
  Stops: array [0 .. 1] of TD2D1GradientStop;
  List: ID2D1GradientStopCollection;
  Props: TD2D1LinearGradientBrushProperties;
  Fade: ID2D1LinearGradientBrush;
  G: ID2D1Geometry;
begin
  M := Max(C.R, Max(C.G, C.B));
  if (M <= 0.003) or (Depth(B.From) < Near) then
    Exit;
  Strength := Power(M, 0.6);
  Side := B.Dir.Cross(TVec.Create(0, 0, 1));
  if Side.Length < 0.01 then
    Side := TVec.Create(1, 0, 0);
  Side := Side.Normal;
  Other := B.Dir.Cross(Side).Normal;
  Spread := Tan(DegToRad(EnsureRange(B.Angle, 1, 160) / 2));
  Rays := nil;
  for O in Soft do
    if AreaOf(O) > 0.004 then
      Rays := Rays + [O];
  TArray.Sort<TOutline>(Rays, TComparer<TOutline>.Construct(
    function(const A, B: TOutline): Integer
    begin
      Result := CompareValue(AreaOf(B), AreaOf(A));
    end));
  if Length(Rays) > MaxRays then
    SetLength(Rays, MaxRays);
  Stops[0].position := 0;
  Stops[0].color := D2D1ColorF(C.R / M, C.G / M, C.B / M, 0.42 * Strength / Power(Max(1, Length(Rays)), 0.4));
  Stops[1].position := 1;
  Stops[1].color := D2D1ColorF(C.R / M, C.G / M, C.B / M, 0.09 * Strength);
  Props.startPoint := ToScreen(B.From);
  Props.endPoint := ToScreen(Clip(B.From, HitRoom(Project, B.From, B.Dir).P));
  if (Rays <> nil) and Succeeded(FTarget.CreateGradientStopCollection(@Stops[0], 2, D2D1_GAMMA_2_2, D2D1_EXTEND_MODE_CLAMP, List)) and
    Succeeded(FTarget.CreateLinearGradientBrush(Props, nil, List, Fade)) then
    for O in Rays do
    begin
      G := Shape(Hull(Project_(O) + [ToScreen(B.From)]));
      if G <> nil then
        FTarget.FillGeometry(G, Fade);
    end;
  Spot(Soft, 0.3 * Strength);
  Spot(Hard, 0.35 * Strength);
end;

procedure TStage3D.Reset;
begin
  FYaw := 0.35;
  FPitch := 0.3;
  FZoom := 1;
  FShift := PointF(0, 0);
end;

procedure TStage3D.Turn(DX, DY: Integer);
begin
  FYaw := FYaw - DX * 0.007;
  FPitch := EnsureRange(FPitch + DY * 0.007, -0.05, 1.5);
end;

procedure TStage3D.Pan(DX, DY: Integer);
begin
  FShift.X := EnsureRange(FShift.X + DX / Max(1, FWidth), -2, 2);
  FShift.Y := EnsureRange(FShift.Y + DY / Max(1, FHeight), -2, 2);
end;

procedure TStage3D.Zoom(Factor: Double);
begin
  FZoom := EnsureRange(FZoom * Factor, 0.4, 8);
end;

function TStage3D.Project: TProject;
begin
  Result := FController.Engine.Project;
end;

procedure TStage3D.SetView(Controller: TController; Width, Height, Ppi: Integer);
begin
  FController := Controller;
  FWidth := Width;
  FHeight := Height;
  FPpi := Ppi;
  Aim;
end;

/// Stellt die Kamera so weit weg, dass die ganze Bühne ins Bild passt
procedure TStage3D.Aim;
var
  Middle: TVec;
  Distance, SY, CY, SP, CP: Double;
  I: Integer;
  Fits: Boolean;
  P: TD2D1Point2F;
  Corner: TVec;
begin
  SinCos(FYaw, SY, CY);
  SinCos(FPitch, SP, CP);
  Middle := TVec.Create(Project.StageWidth / 2, Project.StageDepth / 2, Project.StageHeight * 0.45);
  FForward := TVec.Create(-CP * SY, -CP * CY, -SP);
  FRight := TVec.Create(CY, -SY, 0);
  FUp := FForward.Cross(FRight);
  FFocal := 1.6 * Min(FWidth, FHeight);
  Distance := 3;
  repeat
    Distance := Distance * 1.06;
    FEye := Middle - FForward * Distance;
    Fits := True;
    for I := 0 to 7 do
    begin
      Corner := TVec.Create(Project.StageWidth * (I and 1), Project.StageDepth * ((I shr 1) and 1),
        Project.StageHeight * (I shr 2));
      Fits := Fits and (Depth(Corner) > Near);
      if not Fits then
        Break;
      Corner := Corner - FEye;
      P := D2D1PointF(FFocal * Corner.Dot(FRight) / Corner.Dot(FForward), FFocal * Corner.Dot(FUp) / Corner.Dot(FForward));
      Fits := (Abs(P.X) < FWidth * 0.46) and (Abs(P.Y) < FHeight * 0.44);
    end;
  until Fits or (Distance > 2000);
  FFocal := FFocal * FZoom;
end;

function TStage3D.Depth(const P: TVec): Double;
begin
  Result := (P - FEye).Dot(FForward);
end;

function TStage3D.Clip(const From, P: TVec): TVec;
var
  A, B: Double;
begin
  Result := P;
  A := Depth(From);
  B := Depth(P);
  if (B < Near) and (A > Near) then
    Result := From + (P - From) * ((A - Near) / (A - B));
end;

function TStage3D.ToScreen(const P: TVec): TD2D1Point2F;
var
  V: TVec;
  Z: Double;
begin
  V := P - FEye;
  Z := Max(V.Dot(FForward), Near * 0.9);
  Result := D2D1PointF(FWidth * (0.5 + FShift.X) + FFocal * V.Dot(FRight) / Z,
    FHeight * (0.5 + FShift.Y) - FFocal * V.Dot(FUp) / Z);
end;

function TStage3D.PointOf(const P: TVec): TPoint;
var
  S: TD2D1Point2F;
begin
  S := ToScreen(P);
  Result := Point(Round(S.X), Round(S.Y));
end;

procedure TStage3D.SetBrush(const C: TRGB; Opacity: Single);
begin
  FBrush.SetColor(D2D1ColorF(C.R, C.G, C.B, Opacity));
end;

function TStage3D.Shape(const Points: TArray<TD2D1Point2F>): ID2D1Geometry;
var
  Path: ID2D1PathGeometry;
  Sink: ID2D1GeometrySink;
  I: Integer;
begin
  Result := nil;
  if (Length(Points) < 3) or Failed(D2DFactory.CreatePathGeometry(Path)) or Failed(Path.Open(Sink)) then
    Exit;
  Sink.BeginFigure(Points[0], D2D1_FIGURE_BEGIN_FILLED);
  for I := 1 to High(Points) do
    Sink.AddLine(Points[I]);
  Sink.EndFigure(D2D1_FIGURE_END_CLOSED);
  if Succeeded(Sink.Close) then
    Result := Path;
end;

procedure TStage3D.Line(const A, B: TVec; Width: Single);
begin
  if (Depth(A) < Near) and (Depth(B) < Near) then
    Exit;
  FTarget.DrawLine(ToScreen(Clip(B, A)), ToScreen(Clip(A, B)), FBrush, Width);
end;

procedure TStage3D.DrawRoom;
var
  W, D, H: Double;
  I: Integer;
  G: ID2D1Geometry;
  P: TD2D1Point2F;
  Text: string;

  procedure Face(const A, B, C, E: TVec; Color: TColor);
  begin
    G := Shape([ToScreen(A), ToScreen(B), ToScreen(C), ToScreen(E)]);
    if G = nil then
      Exit;
    SetBrush(Rgb3(Color), 1);
    FTarget.FillGeometry(G, FBrush);
  end;

begin
  W := Project.StageWidth;
  D := Project.StageDepth;
  H := Project.StageHeight;
  // Rückwand und Boden als Flächen, die Seiten nur angedeutet
  if FEye.Y > 0 then
    Face(TVec.Create(0, 0, 0), TVec.Create(W, 0, 0), TVec.Create(W, 0, H), TVec.Create(0, 0, H), $26201E);
  if FEye.Z > 0 then
    Face(TVec.Create(0, 0, 0), TVec.Create(W, 0, 0), TVec.Create(W, D, 0), TVec.Create(0, D, 0), $2A2522);
  SetBrush(Rgb3(ColBorder), 0.5);
  for I := 0 to Round(W) do
    Line(TVec.Create(Min(I, W), 0, 0), TVec.Create(Min(I, W), D, 0));
  for I := 0 to Round(D) do
    Line(TVec.Create(0, Min(I, D), 0), TVec.Create(W, Min(I, D), 0));
  SetBrush(Rgb3(ColDim), 0.35);
  Line(TVec.Create(0, 0, 0), TVec.Create(0, 0, H));
  Line(TVec.Create(W, 0, 0), TVec.Create(W, 0, H));
  Line(TVec.Create(0, D, 0), TVec.Create(0, D, H));
  Line(TVec.Create(W, D, 0), TVec.Create(W, D, H));
  Line(TVec.Create(0, 0, H), TVec.Create(W, 0, H));
  Line(TVec.Create(0, D, H), TVec.Create(W, D, H));
  Line(TVec.Create(0, 0, H), TVec.Create(0, D, H));
  Line(TVec.Create(W, 0, H), TVec.Create(W, D, H));
  SetBrush(Rgb3(ColDim), 0.9);
  Line(TVec.Create(0, D, 0), TVec.Create(W, D, 0), 2);
  P := ToScreen(TVec.Create(W / 2, D, 0));
  Text := Tr('Publikum');
  FTarget.DrawText(PChar(Text), Length(Text), FFont, D2D1RectF(P.X - 200, P.Y + 6, P.X + 200, P.Y + 40), FBrush);
end;

/// Lichtkegel vom Gerät bis dahin, wo er auftrifft, und der Fleck dort
procedure TStage3D.DrawBeam(const B: TBeam; const C: TRGB; Strength: Single);
const
  Rays = 20;
  Rings = 6;
var
  Hit: THit;
  First: TSurface;
  Split: Boolean;
  Parts: array [TSurface] of TArray<TD2D1Point2F>;
  U: TSurface;
  K: Integer;
  M: Single;
  Side, Other, Dir: TVec;
  I: Integer;
  S, Co, SA, CA: Double;
  Spot, Points: TArray<TD2D1Point2F>;
  Center: TVec;
  Stops: array [0 .. 1] of TD2D1GradientStop;
  List: ID2D1GradientStopCollection;
  Props: TD2D1LinearGradientBrushProperties;
  Fade: ID2D1LinearGradientBrush;
  G: ID2D1Geometry;
begin
  M := Max(C.R, Max(C.G, C.B));
  if (M <= 0.003) or (Depth(B.From) < Near) then
    Exit;
  Split := False;
  First := sfFloor;
  Side := B.Dir.Cross(TVec.Create(0, 0, 1));
  if Side.Length < 0.01 then
    Side := TVec.Create(1, 0, 0);
  Side := Side.Normal;
  Other := B.Dir.Cross(Side).Normal;
  SinCos(DegToRad(B.Angle / 2), SA, CA);
  SetLength(Spot, Rays);
  for I := 0 to Rays - 1 do
  begin
    SinCos(I * 2 * Pi / Rays, S, Co);
    Dir := B.Dir * CA + (Side * Co + Other * S) * SA;
    Hit := HitRoom(Project, B.From, Dir);
    Spot[I] := ToScreen(Clip(B.From, Hit.P));
    if I = 0 then
      First := Hit.Surface;
    Split := Split or (Hit.Surface <> First);
  end;
  if Split then
  begin
    // Der Fleck reicht über eine Kante des Raums: jede Fläche für sich zeichnen
    for K := 0 to Rings * 2 do
    begin
      SinCos(DegToRad(B.Angle / 2) * K / (Rings * 2), SA, CA);
      for I := 0 to Rays * 2 - 1 do
      begin
        SinCos(I * Pi / Rays, S, Co);
        Hit := HitRoom(Project, B.From, B.Dir * CA + (Side * Co + Other * S) * SA);
        Parts[Hit.Surface] := Parts[Hit.Surface] + [ToScreen(Clip(B.From, Hit.P))];
      end;
    end;
    for U := Low(TSurface) to High(TSurface) do
      Parts[U] := Hull(Parts[U]);
  end
  else
    Parts[First] := Spot;
  Center := Clip(B.From, HitRoom(Project, B.From, B.Dir).P);
  M := Power(M, 0.6);
  Strength := Strength * M;
  M := Max(C.R, Max(C.G, C.B));
  Stops[0].position := 0;
  Stops[0].color := D2D1ColorF(C.R / M, C.G / M, C.B / M, 0.5 * Strength);
  Stops[1].position := 1;
  Stops[1].color := D2D1ColorF(C.R / M, C.G / M, C.B / M, 0.1 * Strength);
  Points := Hull(Copy(Spot) + [ToScreen(B.From)]);
  G := Shape(Points);
  Props.startPoint := ToScreen(B.From);
  Props.endPoint := ToScreen(Center);
  if (G <> nil) and Succeeded(FTarget.CreateGradientStopCollection(@Stops[0], 2, D2D1_GAMMA_2_2, D2D1_EXTEND_MODE_CLAMP, List)) and
    Succeeded(FTarget.CreateLinearGradientBrush(Props, nil, List, Fade)) then
    FTarget.FillGeometry(G, Fade);
  SetBrush(TRGB.Create(C.R / M, C.G / M, C.B / M), 0.45 * Strength);
  for U := Low(TSurface) to High(TSurface) do
  begin
    G := Shape(Parts[U]);
    if G <> nil then
      FTarget.FillGeometry(G, FBrush);
  end;
end;

/// Punkt am Gerät; CX und CY in Pixeln ab der Gerätemitte
function TStage3D.CellPoint(F: TFixture; CX, CY: Double): TVec;
var
  Si, Co: Double;
begin
  SinCos(DegToRad(F.Rotation), Si, Co);
  Result := TVec.Create(F.X + (CX * Co - CY * Si) * CellSizeMeters, F.Y + (CX * Si + CY * Co) * CellSizeMeters, F.Z);
end;

procedure TStage3D.DrawLight(F: TFixture; const V: TFixtureVisual);
const
  MaxBeams = 16; // je Gerät, sonst wird es bei großen Matrizen zu langsam
var
  B: TBeam;
  I, K, Step, CX, CY, N: Integer;
  C, Tint: TRGB;
  Soft, Hard: TArray<TOutline>;
begin
  if V.Intensity <= 0.003 then
    Exit;
  B := BeamOf(Project, F, V.Pan, V.Tilt, FController.IsRawAim(F));
  if (Length(V.Cells) = 1) and Pattern(F, V, Soft, Hard, Tint) then
  begin
    DrawPattern(B, TRGB.Create(V.Cells[0].R * Tint.R, V.Cells[0].G * Tint.G, V.Cells[0].B * Tint.B), Soft, Hard);
    Exit;
  end;
  Step := Max(1, Ceil(Length(V.Cells) / MaxBeams));
  I := 0;
  while I <= High(V.Cells) do
  begin
    C := TRGB.Create(0, 0, 0);
    N := Min(Step, Length(V.Cells) - I);
    for K := I to I + N - 1 do
      C := TRGB.Create(C.R + V.Cells[K].R / N, C.G + V.Cells[K].G / N, C.B + V.Cells[K].B / N);
    if Length(V.Cells) > 1 then
    begin
      CellPosition(F.FixtureType, I + N div 2, CX, CY);
      B.From := CellPoint(F, CX - (F.FixtureType.CellsX - 1) / 2, CY - (F.FixtureType.CellsY - 1) / 2);
    end;
    DrawBeam(B, C, IfThen(Length(V.Cells) > 1, 0.55, 1));
    Inc(I, Step);
  end;
end;

procedure TStage3D.DrawBody(F: TFixture; const V: TFixtureVisual);
var
  P, Q: TD2D1Point2F;
  E: TD2D1Ellipse;
  R, W, H, X, Y: Double;
  I, CX, CY: Integer;
  G: ID2D1Geometry;
  Selected: Boolean;
  B: TBeam;
  C: TRGB;

  function Quad(X1, Y1, X2, Y2: Double): ID2D1Geometry;
  begin
    Result := Shape([ToScreen(CellPoint(F, X1, Y1)), ToScreen(CellPoint(F, X2, Y1)), ToScreen(CellPoint(F, X2, Y2)),
      ToScreen(CellPoint(F, X1, Y2))]);
  end;

begin
  if Depth(PositionOf(F)) < Near then
    Exit;
  Selected := FController.IsSelected(F.Id);
  P := ToScreen(PositionOf(F));
  R := Max(MulDiv(4, FPpi, 96), BodySize * FFocal / Depth(PositionOf(F)));
  if Selected and (F.Z > 0.05) then
  begin
    // Lot zum Boden: So ist zu erkennen, über welcher Stelle das Gerät hängt
    SetBrush(Rgb3(ColAccent), 0.5);
    Line(PositionOf(F), TVec.Create(F.X, F.Y, 0));
  end;
  if Length(V.Cells) > 1 then
  begin
    W := F.FixtureType.CellsX / 2;
    H := F.FixtureType.CellsY / 2;
    G := Quad(-W - 0.2, -H - 0.2, W + 0.2, H + 0.2);
    if G <> nil then
    begin
      SetBrush(Rgb3(ColRaised), 1);
      FTarget.FillGeometry(G, FBrush);
      SetBrush(Rgb3(IfThen(Selected, ColAccent, ColDim)), 1);
      FTarget.DrawGeometry(G, FBrush, IfThen(Selected, 2.5, 1));
    end;
    for I := 0 to High(V.Cells) do
    begin
      CellPosition(F.FixtureType, I, CX, CY);
      X := CX - W;
      Y := CY - H;
      G := Quad(X + 0.1, Y + 0.1, X + 0.9, Y + 0.9);
      C := V.Cells[I];
      if (G = nil) or (Max(C.R, Max(C.G, C.B)) < 0.01) then
        Continue;
      SetBrush(C, 1);
      FTarget.FillGeometry(G, FBrush);
    end;
  end
  else
  begin
    // Der Strich zeigt, wohin das Gerät gerichtet ist, auch wenn es dunkel ist
    B := BeamOf(Project, F, V.Pan, V.Tilt, FController.IsRawAim(F));
    Q := ToScreen(Clip(B.From, B.From + B.Dir * 0.6));
    SetBrush(Rgb3(IfThen(Selected, ColAccent, ColDim)), 1);
    FTarget.DrawLine(P, Q, FBrush, 2);
    E.point := P;
    E.radiusX := R;
    E.radiusY := R;
    SetBrush(Rgb3(ColRaised), 1);
    FTarget.FillEllipse(E, FBrush);
    if V.Intensity > 0.003 then
    begin
      SetBrush(V.Cells[0], Min(1, V.Intensity * 2));
      FTarget.FillEllipse(E, FBrush);
    end;
    SetBrush(Rgb3(IfThen(Selected, ColAccent, ColDim)), 1);
    FTarget.DrawEllipse(E, FBrush, IfThen(Selected, 2.5, 1));
  end;
  if Selected then
  begin
    SetBrush(Rgb3(ColAccent), 1);
    FTarget.DrawText(PChar(F.Name), Length(F.Name), FFont, D2D1RectF(P.X - 200, P.Y + R + 4, P.X + 200, P.Y + R + 40), FBrush);
  end;
end;

procedure TStage3D.Draw(const Target: ID2D1RenderTarget; const Brush: ID2D1SolidColorBrush; const Font: IDWriteTextFormat;
  const Visuals: TArray<TFixtureVisual>);
var
  Order: TArray<Integer>;
  I: Integer;
begin
  FTarget := Target;
  FBrush := Brush;
  FFont := Font;
  FPassed := EnsureRange((GetTickCount64 - FDrawnAt) / 1000, 0, 0.2);
  FDrawnAt := GetTickCount64;
  FMoving := False;
  try
    DrawRoom;
    SetLength(Order, Length(Visuals));
    for I := 0 to High(Order) do
      Order[I] := I;
    // Fernes zuerst, Nahes darüber
    TArray.Sort<Integer>(Order, TComparer<Integer>.Construct(
      function(const A, B: Integer): Integer
      begin
        Result := CompareValue(Depth(PositionOf(Project.Fixtures[B])), Depth(PositionOf(Project.Fixtures[A])));
        if Result = 0 then
          Result := A - B;
      end));
    for I in Order do
      DrawLight(Project.Fixtures[I], Visuals[I]);
    for I in Order do
      DrawBody(Project.Fixtures[I], Visuals[I]);
  finally
    FTarget := nil;
    FBrush := nil;
    FFont := nil;
  end;
end;

function TStage3D.FixtureAt(X, Y: Integer): TFixture;
var
  F: TFixture;
  P, Q: TD2D1Point2F;
  D, Best, W, K, L: Double;
begin
  Result := nil;
  Best := MulDiv(14, FPpi, 96);
  for F in Project.Fixtures do
  begin
    if Depth(PositionOf(F)) < Near then
      Continue;
    // Abstand zur Mittellinie des Geräts, bei Einzellampen ein Punkt
    W := (F.FixtureType.CellsX - 1) / 2;
    P := ToScreen(CellPoint(F, -W, 0));
    Q := ToScreen(CellPoint(F, W, 0));
    L := Sqr(Q.X - P.X) + Sqr(Q.Y - P.Y);
    K := 0;
    if L > 0.01 then
      K := EnsureRange(((X - P.X) * (Q.X - P.X) + (Y - P.Y) * (Q.Y - P.Y)) / L, 0, 1);
    D := Hypot(X - P.X - K * (Q.X - P.X), Y - P.Y - K * (Q.Y - P.Y));
    if D < Best then
    begin
      Best := D;
      Result := F;
    end;
  end;
end;

end.
