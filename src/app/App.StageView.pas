unit App.StageView;

{ Bühnenansicht von oben, mit Direct2D auf der Grafikkarte gezeichnet. Zeigt die
  tatsächlich ausgegebenen Farben, wählt Geräte aus und verschiebt sie.

    Mausrad              Zoom
    rechte/mittlere Taste ziehen   Ansicht verschieben
    Doppelklick ins Leere          alles zeigen
    Ziehen im Leeren               mehrere Geräte auswählen
    Strg oder Umschalt             zur Auswahl hinzufügen
    Alt (beim Programmieren)       einzelne Pixel statt ganzer Geräte }

interface

uses
  Winapi.Windows, Winapi.Messages, Winapi.D2D1, Winapi.Wincodec, System.SysUtils, System.Classes, System.Types,
  System.UITypes, System.Generics.Collections, Vcl.Controls, PCD.Types, PCD.Items, PCD.Kernel, PCD.Color, PCD.Project,
  PCD.FixtureType, App.Controller, App.Stage3D;

type
  TDragMode = (dmNone, dmPending, dmMove, dmMarquee, dmPan, dmNode, dmPixels, dmTurn);

  TNodeMoveEvent = procedure(Index: Integer; X, Y: Double) of object;
  TNodeClickEvent = procedure(Index: Integer) of object;

  TStageView = class(TCustomControl)
  private
    FController: TController;
    FWindowTarget: ID2D1HwndRenderTarget;
    FTarget: ID2D1RenderTarget; // Fenster oder beim Drucken ein Gerätekontext
    FBrush: ID2D1SolidColorBrush;
    FGlow: ID2D1Bitmap;
    FImaging: IWICImagingFactory;
    FLabelFormat, FHintFormat: IDWriteTextFormat;
    FImages: TDictionary<string, ID2D1Bitmap>;
    FScale: Double;            // Pixel je Meter
    FOriginX, FOriginY: Double; // Bühnenkoordinate der linken oberen Ecke
    FFitPending: Boolean;
    FMode: TDragMode;
    FDownPos, FLastPos: TPoint;
    FDragDX, FDragDY: Double;
    FMarqueeBase: TArray<string>;
    FPixelBase: TDictionary<string, TArray<Integer>>; // Auswahl vor dem Ziehen
    FCellStamp: Integer;
    FAllowMove, FAllowPixels, FShowAddress: Boolean;
    FValues: TArray<Single>;
    FMaster: Single;
    FDirty: Boolean;
    FFrameCount: Integer;
    FLockFormat: IDWriteTextFormat;
    FManual: TArray<TManualState>; // je Gerät
    FManualAt: UInt64;
    FNotice: TRect;  // Hinweis über der Bühne, leer = nicht zu sehen
    FReleased: Boolean; // der letzte Klick hat Geräte freigegeben
    FNodeItem: string; // Knotensteuerung, deren Lichtpunkte bearbeitet werden
    FNodeIndex: Integer;
    F3D: Boolean;
    FSpace: TStage3D;
    FSwitch: TRect; // Umschalter zwischen Draufsicht und 3D
    FOnNodeMove: TNodeMoveEvent;
    FOnNodeClick: TNodeClickEvent;
    function BadgeCenter(F: TFixture): TD2D1Point2F;
    function BadgeAt(X, Y: Integer): Integer;
    procedure DrawBadge(F: TFixture; State: TManualState);
    procedure DrawNotice;
    procedure DrawSwitch;
    procedure SetView3D(Value: Boolean);
    procedure ShowManualHint(X, Y: Integer);
    function EditedNodes: TNodeSet;
    function NodeAt(X, Y: Integer): Integer;
    procedure DrawNodes;
    procedure WMEraseBkgnd(var Msg: TWMEraseBkgnd); message WM_ERASEBKGND;
    procedure WMPaint(var Msg: TWMPaint); message WM_PAINT;
    procedure WMPrintClient(var Msg: TMessage); message WM_PRINTCLIENT;
    procedure CreateResources;
    procedure DropResources;
    procedure PaintToDC(DC: HDC);
    procedure CreateTools;
    procedure CreateGlow;
    function StageWidth: Double;
    function StageDepth: Double;
    function GetImage(const FileName: string; Size: Double): ID2D1Bitmap;
    function LoadImage(Decoder: IWICBitmapDecoder; Size: Integer): ID2D1Bitmap;
    procedure DrawEmpty;
    procedure Render;
    procedure DrawStage;
    procedure DrawLight(F: TFixture; const V: TFixtureVisual);
    procedure DrawFixture(F: TFixture; const V: TFixtureVisual);
    procedure Glow(X, Y, Radius: Double; const C: TRGB; Opacity: Single);
    procedure SetBrush(const C: TRGB; Opacity: Single = 1);
    function ToScreen(X, Y: Double): TD2D1Point2F;
    function Position(F: TFixture): TD2D1Point2F;
    function BeamTarget(F: TFixture; Pan, Tilt: Double): TD2D1Point2F;
    function HalfWidth(F: TFixture): Double;
    function HalfHeight(F: TFixture): Double;
    /// Gerät an dieser Stelle in der gerade gezeigten Ansicht
    function FixtureUnder(X, Y: Integer): TFixture;
    function FixtureAt(X, Y: Integer): TFixture;
    function MarqueeRect: TRect;
    procedure PickPixels;
    procedure SetAllowMove(Value: Boolean);
  protected
    procedure CreateWnd; override;
    procedure DestroyWnd; override;
    procedure Resize; override;
    procedure MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure MouseMove(Shift: TShiftState; X, Y: Integer); override;
    procedure MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer); override;
    procedure DblClick; override;
  public
    function DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean; override;
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    /// Regelmäßig aufrufen; zeichnet nur, wenn sich etwas geändert hat
    procedure UpdateLive;
    procedure ShowAll;
    procedure Changed;
    property Controller: TController read FController write FController;
    /// Geräte verschieben (nur beim Einrichten, sonst passiert es aus Versehen)
    property AllowMove: Boolean read FAllowMove write SetAllowMove;
    /// Mit gedrückter Alt-Taste einzelne Pixel wählen
    property AllowPixels: Boolean read FAllowPixels write FAllowPixels;
    /// Mittelpunkt eines Pixels in Fensterpixeln
    function CellPos(F: TFixture; Cell: Integer): TPoint;
    /// Mittelpunkt eines Geräts in Fensterpixeln
    function FixturePos(F: TFixture): TPoint;
    /// Stelle in Fensterpixeln, auf die der Lichtkegel eines Moving Heads zeigt
    function BeamPos(F: TFixture; Pan, Tilt: Double): TPoint;
    property FrameCount: Integer read FFrameCount;
    /// Räumliche Ansicht statt der Draufsicht. Verschoben wird nur in der Draufsicht
    property View3D: Boolean read F3D write SetView3D;
    property Space: TStage3D read FSpace;
    property SwitchRect: TRect read FSwitch;
    /// Mittelpunkt des Schlosses an einem von Hand eingestellten Gerät, sonst (-1, -1)
    function BadgePos(F: TFixture): TPoint;
    /// Hinweis über der Bühne; leer, wenn kein Gerät blockiert ist
    property NoticeRect: TRect read FNotice;
    /// Zeigt Lichtpunkte zum Verschieben; leere Id blendet sie aus
    procedure EditNodes(const ItemId: string; Index: Integer);
    function NodePos(Index: Integer): TPoint;
    property OnNodeMove: TNodeMoveEvent read FOnNodeMove write FOnNodeMove;
    property OnNodeClick: TNodeClickEvent read FOnNodeClick write FOnNodeClick;
  end;

implementation

uses
  PCD.Lang, System.Math, Winapi.DxgiFormat, Winapi.ActiveX, Vcl.Graphics, Vcl.Direct2D, Vcl.Forms, PCD.Aim, App.Theme;

const
  CellSize = CellSizeMeters;
  BodyRadius = 0.36;
  GridSnap = 0.1;
  D2DERR_RECREATE_TARGET = HResult($8899000C);

function ColorOf(C: TColor): TRGB;
begin
  Result := TRGB.Create(GetRValue(C) / 255, GetGValue(C) / 255, GetBValue(C) / 255);
end;

constructor TStageView.Create(AOwner: TComponent);
begin
  inherited;
  ControlStyle := [csCaptureMouse, csClickEvents, csDoubleClicks, csOpaque];
  FImages := TDictionary<string, ID2D1Bitmap>.Create;
  FPixelBase := TDictionary<string, TArray<Integer>>.Create;
  FSpace := TStage3D.Create;
  FScale := 60;
  FFitPending := True;
  TabStop := True;
end;

destructor TStageView.Destroy;
begin
  DropResources;
  FSpace.Free;
  FPixelBase.Free;
  FImages.Free;
  inherited;
end;

procedure TStageView.CreateWnd;
begin
  inherited;
  FDirty := True;
end;

procedure TStageView.DestroyWnd;
begin
  DropResources;
  inherited;
end;

procedure TStageView.WMEraseBkgnd(var Msg: TWMEraseBkgnd);
begin
  Msg.Result := 1;
end;

procedure TStageView.WMPaint(var Msg: TWMPaint);
var
  PS: TPaintStruct;
begin
  if Msg.DC <> 0 then
  begin
    PaintToDC(Msg.DC);
    Exit;
  end;
  BeginPaint(Handle, PS);
  try
    Render;
  finally
    EndPaint(Handle, PS);
  end;
end;

procedure TStageView.WMPrintClient(var Msg: TMessage);
begin
  PaintToDC(Msg.WParam);
end;

procedure TStageView.PaintToDC(DC: HDC);
var
  Target: ID2D1DCRenderTarget;
  R: TRect;
begin
  // Bildschirmfotos und Drucken: dieselbe Zeichnung in einen Gerätekontext
  R := ClientRect;
  if Failed(D2DFactory.CreateDCRenderTarget(D2D1RenderTargetProperties(D2D1_RENDER_TARGET_TYPE_DEFAULT,
    D2D1PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_IGNORE), 96, 96), Target)) or
    Failed(Target.BindDC(DC, R)) then
    Exit;
  DropResources;
  try
    FTarget := Target;
    CreateTools;
    Render;
  finally
    DropResources;
  end;
  Changed;
end;

procedure TStageView.DropResources;
begin
  FImages.Clear;
  FGlow := nil;
  FBrush := nil;
  FTarget := nil;
  FWindowTarget := nil;
  FLabelFormat := nil;
  FHintFormat := nil;
end;

procedure TStageView.CreateResources;
var
  Props: TD2D1RenderTargetProperties;
begin
  if FTarget <> nil then
    Exit;
  Props := D2D1RenderTargetProperties(D2D1_RENDER_TARGET_TYPE_DEFAULT);
  Props.dpiX := 96; // eine Einheit = ein Pixel, die Skalierung rechnen wir selbst
  Props.dpiY := 96;
  // Nicht auf den Bildwechsel des Monitors warten: Das hielte die ganze Oberfläche und die
  // Fernbedienungen auf. Windows setzt das Bild ohnehin sauber zusammen.
  if Failed(D2DFactory.CreateHwndRenderTarget(Props, D2D1HwndRenderTargetProperties(Handle,
    D2D1SizeU(Max(1, ClientWidth), Max(1, ClientHeight)), D2D1_PRESENT_OPTIONS_IMMEDIATELY), FWindowTarget)) then
    raise EPCDError.Create(Tr('Die Bühnenansicht kann nicht gezeichnet werden (Direct2D)'));
  FTarget := FWindowTarget;
  CreateTools;
end;

procedure TStageView.CreateTools;

  function Format(Size: Integer): IDWriteTextFormat;
  begin
    if Failed(DWriteFactory.CreateTextFormat(PChar(TextFont), nil, DWRITE_FONT_WEIGHT_NORMAL,
      DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_STRETCH_NORMAL, MulDiv(Size, FCurrentPPI, 96), 'de-de', Result)) then
      RaiseLastOSError;
    Result.SetTextAlignment(DWRITE_TEXT_ALIGNMENT_CENTER);
    Result.SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
  end;

var
  C: TD2D1ColorF;
begin
  C := D2D1ColorF(1, 1, 1, 1);
  FTarget.CreateSolidColorBrush(C, nil, FBrush);
  FLabelFormat := Format(12);
  if Failed(DWriteFactory.CreateTextFormat(PChar(IconFont), nil, DWRITE_FONT_WEIGHT_NORMAL,
    DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_STRETCH_NORMAL, MulDiv(12, FCurrentPPI, 96), 'de-de', FLockFormat)) then
    RaiseLastOSError;
  FLockFormat.SetTextAlignment(DWRITE_TEXT_ALIGNMENT_CENTER);
  FLockFormat.SetParagraphAlignment(DWRITE_PARAGRAPH_ALIGNMENT_CENTER);
  FHintFormat := Format(15);
  CreateGlow;
end;

procedure TStageView.CreateGlow;
const
  Size = 128;
var
  Data: array of Byte;
  X, Y: Integer;
  D: Double;
  Props: TD2D1BitmapProperties;
begin
  // Weiche Lichtscheibe als Maske, beim Zeichnen in Lampenfarbe gefüllt
  SetLength(Data, Size * Size);
  for Y := 0 to Size - 1 do
    for X := 0 to Size - 1 do
    begin
      D := Min(1, Hypot(X - (Size - 1) / 2, Y - (Size - 1) / 2) / (Size / 2 - 1));
      Data[Y * Size + X] := Round(255 * Sqr(1 - Sqr(D)));
    end;
  Props := D2D1BitmapProperties(D2D1PixelFormat(DXGI_FORMAT_A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED));
  if Failed(FTarget.CreateBitmap(D2D1SizeU(Size, Size), @Data[0], Size, Props, FGlow)) then
    FGlow := nil;
end;

/// Die Bilder gibt es nur in einer Größe. Direct2D wird beim starken Verkleinern unsauber,
/// deshalb entsteht hier je nach Zoom eine passend verkleinerte Fassung.
function TStageView.StageWidth: Double;
begin
  Result := DefaultStageWidth;
  if FController <> nil then
    Result := FController.Engine.Project.StageWidth;
end;

function TStageView.StageDepth: Double;
begin
  Result := DefaultStageDepth;
  if FController <> nil then
    Result := FController.Engine.Project.StageDepth;
end;

function TStageView.GetImage(const FileName: string; Size: Double): ID2D1Bitmap;
const
  Steps: array [0 .. 4] of Integer = (24, 32, 48, 64, 96);
var
  Decoder: IWICBitmapDecoder;
  Key: string;
  I, Step: Integer;
begin
  if FileName = '' then
    Exit(nil);
  Step := 0; // volle Größe
  for I := High(Steps) downto 0 do
    if Size <= Steps[I] then
      Step := Steps[I];
  Key := FileName + '|' + Step.ToString;
  if FImages.TryGetValue(Key, Result) then
    Exit;
  if FImaging = nil then
    CoCreateInstance(CLSID_WICImagingFactory, nil, CLSCTX_INPROC_SERVER, IWICImagingFactory, FImaging);
  Result := nil;
  if (FImaging <> nil) and Succeeded(FImaging.CreateDecoderFromFilename(PChar(FileName), GUID_NULL,
    GENERIC_READ, WICDecodeMetadataCacheOnDemand, Decoder)) then
    Result := LoadImage(Decoder, Step);
  FImages.Add(Key, Result);
end;

/// Size: längste Kante in Pixeln, 0 = volle Größe
function TStageView.LoadImage(Decoder: IWICBitmapDecoder; Size: Integer): ID2D1Bitmap;
var
  Frame: IWICBitmapFrameDecode;
  Converter: IWICFormatConverter;
  Scaler: IWICBitmapScaler;
  Source: IWICBitmapSource;
  W, H: UINT;
  Longest: Integer;
begin
  Result := nil;
  if Succeeded(Decoder.GetFrame(0, Frame)) and
    Succeeded(FImaging.CreateFormatConverter(Converter)) and
    Succeeded(Converter.Initialize(Frame, GUID_WICPixelFormat32bppPBGRA, WICBitmapDitherTypeNone,
    nil, 0, WICBitmapPaletteTypeCustom)) then
  begin
    Source := Converter;
    Converter.GetSize(W, H);
    Longest := Integer(Max(W, H));
    if (Size > 0) and (Longest > Size) and Succeeded(FImaging.CreateBitmapScaler(Scaler)) and
      Succeeded(Scaler.Initialize(Converter, Max(1, Round(Size / Longest * W)), Max(1, Round(Size / Longest * H)),
      WICBitmapInterpolationModeFant)) then
      Source := Scaler;
    FTarget.CreateBitmapFromWicBitmap(Source, nil, Result);
  end;
end;

/// Leere Bühne: Logo und Hinweis
procedure TStageView.DrawEmpty;
const
  EmptyText = 'Noch keine Geräte. Unter "Einrichten" auf "Gerät hinzufügen" klicken.';
var
  Key: string;
  Logo: ID2D1Bitmap;
  Decoder: IWICBitmapDecoder;
  Stream: IWICStream;
  Info: HRSRC;
  W: Integer;
  X, Y, H: Double;
  R: TD2D1RectF;
  Size: TD2D1SizeF;
begin
  W := Min(MulDiv(420, FCurrentPPI, 96), ClientWidth * 2 div 3);
  Key := '*logo|' + W.ToString;
  if not FImages.TryGetValue(Key, Logo) then
  begin
    if FImaging = nil then
      CoCreateInstance(CLSID_WICImagingFactory, nil, CLSCTX_INPROC_SERVER, IWICImagingFactory, FImaging);
    Info := FindResource(HInstance, 'LOGO', RT_RCDATA);
    if (Info <> 0) and (FImaging <> nil) and Succeeded(FImaging.CreateStream(Stream)) and
      Succeeded(Stream.InitializeFromMemory(LockResource(LoadResource(HInstance, Info)), SizeofResource(HInstance, Info))) and
      Succeeded(FImaging.CreateDecoderFromStream(Stream, GUID_NULL, WICDecodeMetadataCacheOnDemand, Decoder)) then
      Logo := LoadImage(Decoder, W);
    FImages.Add(Key, Logo);
  end;
  Y := ClientHeight / 2;
  if Logo <> nil then
  begin
    Logo.GetSize(Size);
    H := W * Size.height / Size.width;
    X := (ClientWidth - W) / 2;
    R := D2D1RectF(X, Y - H - 20, X + W, Y - 20);
    FTarget.DrawBitmap(Logo, @R, 0.85, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR, nil);
  end;
  SetBrush(ColorOf(ColDim));
  FTarget.DrawText(PChar(Tr(EmptyText)), Length(Tr(EmptyText)), FHintFormat, D2D1RectF(0, Y + 4, ClientWidth, Y + 36), FBrush);
end;

procedure TStageView.SetBrush(const C: TRGB; Opacity: Single);
begin
  FBrush.SetColor(D2D1ColorF(C.R, C.G, C.B, Opacity));
end;

function TStageView.ToScreen(X, Y: Double): TD2D1Point2F;
begin
  Result := D2D1PointF((X - FOriginX) * FScale, (Y - FOriginY) * FScale);
end;

/// Mit Bühnenkalibrierung zeigt der Lichtkegel auf die Stelle, die er wirklich trifft. Sonst
/// bewegt er sich in einem Quadrat um das Gerät, genau wie der Punkt auf der Pan/Tilt-Fläche.
function TStageView.BeamTarget(F: TFixture; Pan, Tilt: Double): TD2D1Point2F;
const
  Side = 4; // Kantenlänge in Metern
var
  X, Y, Si, Co: Double;
  B: TBeam;
  P: TVec;
begin
  if F.CanAim then
  begin
    B := BeamOf(FController.Engine.Project, F, Pan, Tilt, FController.IsRawAim(F));
    P := HitRoom(FController.Engine.Project, B.From, B.Dir).P;
    Result := ToScreen(P.X, P.Y);
    X := Position(F).X - ToScreen(F.X, F.Y).X; // während das Gerät verschoben wird
    Y := Position(F).Y - ToScreen(F.X, F.Y).Y;
    Result := D2D1PointF(Result.X + X, Result.Y + Y);
    Exit;
  end;
  X := (Pan - 0.5) * Side * FScale;
  Y := (Tilt - 0.5) * Side * FScale;
  SinCos(DegToRad(F.Rotation), Si, Co);
  Result := Position(F);
  Result.X := Result.X + X * Co - Y * Si;
  Result.Y := Result.Y + X * Si + Y * Co;
end;

function TStageView.BeamPos(F: TFixture; Pan, Tilt: Double): TPoint;
var
  T: TD2D1Point2F;
begin
  T := BeamTarget(F, Pan, Tilt);
  Result := Point(Round(T.X), Round(T.Y));
end;

function TStageView.Position(F: TFixture): TD2D1Point2F;
begin
  if (FMode = dmMove) and FController.IsSelected(F.Id) then
    Result := ToScreen(F.X + FDragDX, F.Y + FDragDY)
  else
    Result := ToScreen(F.X, F.Y);
end;

function TStageView.FixturePos(F: TFixture): TPoint;
var
  P: TD2D1Point2F;
begin
  P := ToScreen(F.X, F.Y);
  Result := Point(Round(P.X), Round(P.Y));
end;

function TStageView.HalfWidth(F: TFixture): Double;
begin
  Result := BodyRadius;
  if F.FixtureType.CellCount > 1 then
    Result := F.FixtureType.CellsX * CellSize / 2 + 0.06;
end;

function TStageView.HalfHeight(F: TFixture): Double;
begin
  Result := BodyRadius;
  if F.FixtureType.CellCount > 1 then
    Result := F.FixtureType.CellsY * CellSize / 2 + 0.06;
end;

procedure TStageView.Glow(X, Y, Radius: Double; const C: TRGB; Opacity: Single);
var
  R: TD2D1RectF;
  M: Single;
begin
  M := Max(C.R, Max(C.G, C.B));
  if (M <= 0.003) or (FGlow = nil) then
    Exit;
  // Volle Farbe mit Deckkraft nach Helligkeit wirkt wie Licht auf dunklem Boden
  SetBrush(TRGB.Create(C.R / M, C.G / M, C.B / M), Power(M, 0.6) * Opacity);
  R := D2D1RectF(X - Radius, Y - Radius, X + Radius, Y + Radius);
  FTarget.FillOpacityMask(FGlow, FBrush, D2D1_OPACITY_MASK_CONTENT_GRAPHICS, @R, nil);
end;

procedure TStageView.DrawStage;
var
  X, Y: Integer;
  A, B: TD2D1Point2F;
begin
  A := ToScreen(0, 0);
  B := ToScreen(StageWidth, StageDepth);
  SetBrush(ColorOf($2A2522));
  FTarget.FillRectangle(D2D1RectF(A.X, A.Y, B.X, B.Y), FBrush);
  SetBrush(ColorOf(ColBorder), 0.45);
  for X := 0 to Round(StageWidth) do
    FTarget.DrawLine(ToScreen(X, 0), ToScreen(X, StageDepth), FBrush, 1);
  for Y := 0 to Round(StageDepth) do
    FTarget.DrawLine(ToScreen(0, Y), ToScreen(StageWidth, Y), FBrush, 1);
  SetBrush(ColorOf(ColDim), 0.8);
  FTarget.DrawLine(ToScreen(0, StageDepth), ToScreen(StageWidth, StageDepth), FBrush, 2);
  FTarget.DrawText(PChar(Tr('Publikum')), Length(Tr('Publikum')), FLabelFormat, D2D1RectF(A.X, B.Y + 6, B.X, B.Y + 40), FBrush);
end;

procedure TStageView.DrawLight(F: TFixture; const V: TFixtureVisual);
var
  P, T: TD2D1Point2F;
  Distance, DX, DY, W: Double;
  I, CX, CY: Integer;
  C: TRGB;
  Path: ID2D1PathGeometry;
  Sink: ID2D1GeometrySink;
  Si, Co: Double;
begin
  if V.Intensity <= 0.003 then
    Exit;
  P := Position(F);
  if V.HasPanTilt then
  begin
    T := BeamTarget(F, V.Pan, V.Tilt);
    Distance := Hypot(T.X - P.X, T.Y - P.Y);
    C := V.Cells[0];
    W := 0.55 * FScale;
    if Distance > 0.4 * FScale then
    begin
      // quer zur Strahlrichtung
      DX := (T.Y - P.Y) / Distance;
      DY := (P.X - T.X) / Distance;
      if Succeeded(D2DFactory.CreatePathGeometry(Path)) and Succeeded(Path.Open(Sink)) then
      begin
        Sink.BeginFigure(D2D1PointF(P.X + DX * W * 0.2, P.Y + DY * W * 0.2), D2D1_FIGURE_BEGIN_FILLED);
        Sink.AddLine(D2D1PointF(T.X + DX * W * 0.7, T.Y + DY * W * 0.7));
        Sink.AddLine(D2D1PointF(T.X - DX * W * 0.7, T.Y - DY * W * 0.7));
        Sink.AddLine(D2D1PointF(P.X - DX * W * 0.2, P.Y - DY * W * 0.2));
        Sink.EndFigure(D2D1_FIGURE_END_CLOSED);
        Sink.Close;
        SetBrush(TRGB.Create(C.R / V.Intensity, C.G / V.Intensity, C.B / V.Intensity), V.Intensity * 0.28);
        FTarget.FillGeometry(Path, FBrush);
      end;
    end;
    Glow(T.X, T.Y, W * 1.5, C, 0.95);
    Exit;
  end;
  if Length(V.Cells) = 1 then
  begin
    Glow(P.X, P.Y, 1.25 * FScale, V.Cells[0], 0.85);
    Exit;
  end;
  SinCos(DegToRad(F.Rotation), Si, Co);
  for I := 0 to High(V.Cells) do
  begin
    CellPosition(F.FixtureType, I, CX, CY);
    DX := (CX - (F.FixtureType.CellsX - 1) / 2) * CellSize * FScale;
    DY := (CY - (F.FixtureType.CellsY - 1) / 2) * CellSize * FScale;
    Glow(P.X + DX * Co - DY * Si, P.Y + DX * Si + DY * Co, 0.5 * FScale, V.Cells[I], 0.5);
  end;
end;

procedure TStageView.DrawFixture(F: TFixture; const V: TFixtureVisual);
var
  P: TD2D1Point2F;
  R, Img: TD2D1RectF;
  W, H, S: Double;
  I, CX, CY: Integer;
  Bitmap: ID2D1Bitmap;
  Selected: Boolean;
  Name: string;
  M: TD2D1Matrix3x2F;
  Chosen: TArray<Integer>;
begin
  P := Position(F);
  W := HalfWidth(F) * FScale;
  H := HalfHeight(F) * FScale;
  Selected := FController.IsSelected(F.Id);
  M := TD2DMatrix3x2F.Rotation(F.Rotation, P.X, P.Y);
  FTarget.SetTransform(M);
  R := D2D1RectF(P.X - W, P.Y - H, P.X + W, P.Y + H);
  if Length(V.Cells) > 1 then
  begin
    SetBrush(ColorOf(ColBack));
    FTarget.FillRoundedRectangle(D2D1RoundedRect(R, 3, 3), FBrush);
    S := CellSize * FScale;
    for I := 0 to High(V.Cells) do
    begin
      CellPosition(F.FixtureType, I, CX, CY);
      SetBrush(ColorOf(ColRaised));
      Img := D2D1RectF(P.X + (CX - F.FixtureType.CellsX / 2) * S + 1, P.Y + (CY - F.FixtureType.CellsY / 2) * S + 1,
        P.X + (CX + 1 - F.FixtureType.CellsX / 2) * S - 1, P.Y + (CY + 1 - F.FixtureType.CellsY / 2) * S - 1);
      FTarget.FillRectangle(Img, FBrush);
      SetBrush(V.Cells[I], Min(1, 3 * Max(V.Cells[I].R, Max(V.Cells[I].G, V.Cells[I].B))));
      FTarget.FillRectangle(Img, FBrush);
    end;
    if Selected then
      Chosen := FController.CellsOf(F);
    for I in Chosen do
    begin
      CellPosition(F.FixtureType, I, CX, CY);
      Img := D2D1RectF(P.X + (CX - F.FixtureType.CellsX / 2) * S + 1, P.Y + (CY - F.FixtureType.CellsY / 2) * S + 1,
        P.X + (CX + 1 - F.FixtureType.CellsX / 2) * S - 1, P.Y + (CY + 1 - F.FixtureType.CellsY / 2) * S - 1);
      SetBrush(ColorOf(ColText));
      FTarget.DrawRectangle(Img, FBrush, 2);
    end;
  end
  else
  begin
    SetBrush(ColorOf(ColBack), 0.85);
    FTarget.FillRoundedRectangle(D2D1RoundedRect(R, W * 0.35, W * 0.35), FBrush);
    // Lichtfarbe als leuchtender Rahmen
    SetBrush(V.Cells[0], Min(1, V.Intensity * 2));
    FTarget.DrawRoundedRectangle(D2D1RoundedRect(R, W * 0.35, W * 0.35), FBrush, Max(2, FScale * 0.06));
    Bitmap := GetImage(FixtureImageFile(F.FixtureType.Image), W * 1.56);
    if Bitmap <> nil then
    begin
      Img := D2D1RectF(P.X - W * 0.78, P.Y - H * 0.78, P.X + W * 0.78, P.Y + H * 0.78);
      FTarget.DrawBitmap(Bitmap, @Img, 1, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR, nil);
    end;
  end;
  if Selected then
  begin
    R := D2D1RectF(R.Left - 4, R.Top - 4, R.Right + 4, R.Bottom + 4);
    SetBrush(ColorOf(ColAccent));
    FTarget.DrawRoundedRectangle(D2D1RoundedRect(R, W * 0.35 + 4, W * 0.35 + 4), FBrush, 2.5);
  end;
  FTarget.SetTransform(TD2DMatrix3x2F.Identity);

  if FScale > 34 then
  begin
    Name := F.Name;
    if FShowAddress then
      Name := Name + sLineBreak + Format('%d.%.3d', [F.Universe + 1, F.Address + 1]);
    S := Abs(H * Cos(DegToRad(F.Rotation))) + Abs(W * Sin(DegToRad(F.Rotation)));
    if Selected then
      SetBrush(ColorOf(ColAccent))
    else
      SetBrush(ColorOf(ColText), 0.9);
    FTarget.DrawText(PChar(Name), Length(Name), FLabelFormat,
      D2D1RectF(P.X - 200, P.Y + S + 6, P.X + 200, P.Y + S + 60), FBrush);
  end;
end;

{ --- Von Hand eingestellte Geräte --- }

function TStageView.BadgeCenter(F: TFixture): TD2D1Point2F;
var
  P: TD2D1Point2F;
  W, H, Si, Co: Double;
begin
  P := Position(F);
  SinCos(DegToRad(F.Rotation), Si, Co);
  W := HalfWidth(F) * FScale;
  H := HalfHeight(F) * FScale;
  Result := D2D1PointF(P.X + Abs(W * Co) + Abs(H * Si), P.Y - Abs(W * Si) - Abs(H * Co));
end;

function TStageView.BadgeAt(X, Y: Integer): Integer;
var
  P: TD2D1Point2F;
begin
  if (FController <> nil) and (Length(FManual) = FController.Engine.Project.Fixtures.Count) then
    for Result := High(FManual) downto 0 do
      if FManual[Result] <> msNone then
      begin
        P := BadgeCenter(FController.Engine.Project.Fixtures[Result]);
        if Hypot(P.X - X, P.Y - Y) <= MulDiv(11, FCurrentPPI, 96) then
          Exit;
      end;
  Result := -1;
end;

function TStageView.BadgePos(F: TFixture): TPoint;
var
  I: Integer;
  P: TD2D1Point2F;
begin
  Result := Point(-1, -1);
  I := FController.Engine.Project.Fixtures.IndexOf(F);
  if (I < 0) or (I > High(FManual)) or (FManual[I] = msNone) then
    Exit;
  P := BadgeCenter(F);
  Result := Point(Round(P.X), Round(P.Y));
end;

procedure TStageView.DrawBadge(F: TFixture; State: TManualState);
var
  P: TD2D1Point2F;
  R: Single;
  E: D2D1_ELLIPSE;
  Icon: string;
begin
  if State = msNone then
    Exit;
  P := BadgeCenter(F);
  // Ein Schloss, sobald etwas aufgehalten wird; sonst nur ein unauffälliger Hinweis
  if State = msBlocking then
  begin
    R := MulDiv(11, FCurrentPPI, 96);
    Icon := IcLock;
  end
  else
  begin
    R := MulDiv(9, FCurrentPPI, 96);
    Icon := IcHand;
  end;
  // Bei kleiner Darstellung soll das Gerät darunter erkennbar bleiben
  R := Max(MulDiv(7, FCurrentPPI, 96), Min(R, HalfHeight(F) * FScale * 0.7));
  E := D2D1Ellipse(P, R, R);
  if State = msBlocking then
    SetBrush(ColorOf(ColDanger))
  else
    SetBrush(ColorOf(ColRaised));
  FTarget.FillEllipse(E, FBrush);
  SetBrush(ColorOf(ColText), IfThen(State = msBlocking, 1, 0.5));
  FTarget.DrawEllipse(E, FBrush, 1.2);
  SetBrush(ColorOf(ColText));
  FTarget.DrawText(PChar(Icon), Length(Icon), FLockFormat, D2D1RectF(P.X - R, P.Y - R, P.X + R, P.Y + R), FBrush);
end;

procedure TStageView.DrawNotice;
var
  S: TManualState;
  N, W, H: Integer;
  Text, Icon: string;
  R: TD2D1RectF;
begin
  N := 0;
  for S in FManual do
    Inc(N, Ord(S = msBlocking));
  FNotice := Rect(0, 0, 0, 0);
  if N = 0 then
    Exit;
  if N = 1 then
    Text := Tr('1 Gerät ist durch Handbedienung blockiert  ·  Freigeben')
  else
    Text := Format(Tr('%d Geräte sind durch Handbedienung blockiert  ·  Alle freigeben'), [N]);
  W := MulDiv(430, FCurrentPPI, 96);
  if W > ClientWidth - 8 then
  begin
    Text := Format(Tr('%d blockiert  ·  Freigeben'), [N]);
    W := Min(ClientWidth - 8, MulDiv(210, FCurrentPPI, 96));
  end;
  H := MulDiv(30, FCurrentPPI, 96);
  FNotice := Bounds((ClientWidth - W) div 2, MulDiv(8, FCurrentPPI, 96), W, H);
  R := D2D1RectF(FNotice.Left, FNotice.Top, FNotice.Right, FNotice.Bottom);
  SetBrush(ColorOf(ColRaised));
  FTarget.FillRoundedRectangle(D2D1RoundedRect(R, H / 2, H / 2), FBrush);
  SetBrush(ColorOf(ColDanger));
  FTarget.DrawRoundedRectangle(D2D1RoundedRect(R, H / 2, H / 2), FBrush, 1.5);
  SetBrush(ColorOf(ColText));
  Icon := IcLock;
  FTarget.DrawText(PChar(Icon), Length(Icon), FLockFormat, D2D1RectF(R.left + 4, R.top, R.left + 4 + H, R.bottom), FBrush);
  FTarget.DrawText(PChar(Text), Length(Text), FLabelFormat,
    D2D1RectF(R.left + H, R.top + MulDiv(6, FCurrentPPI, 96), R.right - 8, R.bottom), FBrush);
end;

procedure TStageView.SetView3D(Value: Boolean);
begin
  if F3D = Value then
    Exit;
  F3D := Value;
  FMode := dmNone;
  Changed;
end;

/// Kleiner Umschalter oben rechts; hervorgehoben ist, was gerade zu sehen ist
procedure TStageView.DrawSwitch;
const
  Texts: array [Boolean] of string = ('2D', '3D');
var
  R: TD2D1RectF;
  B: Boolean;
  W, H: Integer;
begin
  W := MulDiv(38, FCurrentPPI, 96);
  H := MulDiv(26, FCurrentPPI, 96);
  FSwitch := Bounds(ClientWidth - 2 * W - MulDiv(10, FCurrentPPI, 96), MulDiv(10, FCurrentPPI, 96), 2 * W, H);
  SetBrush(ColorOf(ColRaised));
  FTarget.FillRoundedRectangle(D2D1RoundedRect(D2D1RectF(FSwitch.Left, FSwitch.Top, FSwitch.Right, FSwitch.Bottom), 5, 5), FBrush);
  for B := False to True do
  begin
    R := D2D1RectF(FSwitch.Left + W * Ord(B), FSwitch.Top, FSwitch.Left + W * (Ord(B) + 1), FSwitch.Bottom);
    if B = F3D then
    begin
      SetBrush(ColorOf(ColAccent));
      FTarget.FillRoundedRectangle(D2D1RoundedRect(R, 5, 5), FBrush);
    end;
    SetBrush(ColorOf(IfThen(B = F3D, ColOnAccent, ColText)));
    R.top := R.top + MulDiv(5, FCurrentPPI, 96);
    FTarget.DrawText(PChar(Texts[B]), 2, FLabelFormat, R, FBrush);
  end;
end;

procedure TStageView.ShowManualHint(X, Y: Integer);
var
  I: Integer;
  Text: string;
begin
  Text := '';
  I := -1;
  if not F3D then
    I := BadgeAt(X, Y);
  if FSwitch.Contains(Point(X, Y)) then
    Text := Tr('Draufsicht oder räumliche Ansicht. In 3D: links auswählen, rechts drehen, Mitte verschieben, Mausrad vergrößert, Doppelklick stellt zurück.')
  else if FNotice.Contains(Point(X, Y)) then
    Text := Tr('Verwirft die Handbedienung der blockierten Geräte, sie folgen dann wieder dem laufenden Ablauf')
  else if I >= 0 then
    if FManual[I] = msBlocking then
      Text := Tr('Von Hand eingestellt, folgt deshalb nicht dem laufenden Ablauf. Klick gibt das Gerät frei.')
    else
      Text := Tr('Von Hand eingestellt. Szenen und Abläufe wirken hier erst nach dem Freigeben. Klick gibt das Gerät frei.');
  if Text = Hint then
    Exit;
  Application.CancelHint;
  Hint := Text;
  ShowHint := Text <> '';
  Cursor := IfThen(Text <> '', crHandPoint, crDefault);
end;

function TStageView.EditedNodes: TNodeSet;
var
  Item: TShowItem;
begin
  Result := nil;
  if (FNodeItem = '') or (FController = nil) then
    Exit;
  Item := FController.Engine.Project.FindItem(FNodeItem);
  if Item is TNodeSet then
    Result := TNodeSet(Item);
end;

procedure TStageView.EditNodes(const ItemId: string; Index: Integer);
begin
  if (FNodeItem = ItemId) and (FNodeIndex = Index) then
    Exit;
  FNodeItem := ItemId;
  FNodeIndex := Index;
  if ItemId <> '' then
    F3D := False; // Lichtpunkte lassen sich nur in der Draufsicht verschieben
  Changed;
end;

function TStageView.NodeAt(X, Y: Integer): Integer;
var
  N: TNodeSet;
  P: TD2D1Point2F;
begin
  N := EditedNodes;
  if N <> nil then
    for Result := High(N.Nodes) downto 0 do
    begin
      P := ToScreen(N.Nodes[Result].X, N.Nodes[Result].Y);
      if Hypot(P.X - X, P.Y - Y) <= MulDiv(17, FCurrentPPI, 96) then
        Exit;
    end;
  Result := -1;
end;

function TStageView.NodePos(Index: Integer): TPoint;
var
  P: TD2D1Point2F;
begin
  Result := Point(-1, -1);
  if (EditedNodes = nil) or (Index > High(EditedNodes.Nodes)) then
    Exit;
  P := ToScreen(EditedNodes.Nodes[Index].X, EditedNodes.Nodes[Index].Y);
  Result := Point(Round(P.X), Round(P.Y));
end;

procedure TStageView.DrawNodes;
var
  N: TNodeSet;
  I: Integer;
  P: TD2D1Point2F;
  R: Single;
  C: TRGB;

  function Circle(Radius: Single): TD2D1Ellipse;
  begin
    Result.point := P;
    Result.radiusX := Radius;
    Result.radiusY := Radius;
  end;

begin
  N := EditedNodes;
  if N = nil then
    Exit;
  for I := 0 to High(N.Nodes) do
  begin
    P := ToScreen(N.Nodes[I].X, N.Nodes[I].Y);
    C := TRGB.FromInt(N.Nodes[I].Color);
    SetBrush(C, IfThen(I = FNodeIndex, 0.9, 0.35));
    FTarget.DrawEllipse(Circle(N.Nodes[I].Radius * FScale), FBrush, IfThen(I = FNodeIndex, 2, 1));
    R := MulDiv(13, FCurrentPPI, 96);
    SetBrush(C);
    FTarget.FillEllipse(Circle(R), FBrush);
    if I = FNodeIndex then
      SetBrush(ColorOf(ColAccent))
    else
      SetBrush(ColorOf(ColText));
    FTarget.DrawEllipse(Circle(R), FBrush, 3);
    SetBrush(ColorOf(ColText));
    FTarget.DrawText(PChar(N.Nodes[I].Name), Length(N.Nodes[I].Name), FLabelFormat,
      D2D1RectF(P.X - 100, P.Y + R + 4, P.X + 100, P.Y + R + 40), FBrush);
  end;
end;

procedure TStageView.Render;
var
  F: TFixture;
  V: TArray<TFixtureVisual>;
  I: Integer;
  R: TRect;
  B: TRGB;
begin
  if (FController = nil) or (ClientWidth < 1) or (ClientHeight < 1) then
    Exit;
  if FFitPending then
    ShowAll;
  CreateResources;
  FDirty := False;
  FCellStamp := FController.CellStamp;
  FValues := FController.Engine.Kernel.GetValues;
  FMaster := FController.Engine.Kernel.GrandMaster;
  if FController.Engine.Kernel.Blackout then
    FMaster := 0;
  FTarget.BeginDraw;
  FTarget.SetTransform(TD2DMatrix3x2F.Identity);
  B := ColorOf(ColBack);
  FTarget.Clear(D2D1ColorF(B.R, B.G, B.B, 1));
  SetLength(V, FController.Engine.Project.Fixtures.Count);
  for I := 0 to High(V) do
    V[I] := ComputeVisual(FController.Engine.Project.Fixtures[I], FController.Engine.Patch, FValues, FMaster);
  FManual := FController.ManualStates;
  FManualAt := GetTickCount64;
  if F3D then
  begin
    FSpace.SetView(FController, ClientWidth, ClientHeight, FCurrentPPI);
    FSpace.Draw(FTarget, FBrush, FLabelFormat, V);
  end
  else
  begin
    DrawStage;
    // Masken verlangen harte Kanten; die Masken selbst sind weich
    FTarget.SetAntialiasMode(D2D1_ANTIALIAS_MODE_ALIASED);
    for I := 0 to High(V) do
      DrawLight(FController.Engine.Project.Fixtures[I], V[I]);
    FTarget.SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
    I := 0;
    for F in FController.Engine.Project.Fixtures do
    begin
      DrawFixture(F, V[I]);
      Inc(I);
    end;
    for I := 0 to High(FManual) do
      DrawBadge(FController.Engine.Project.Fixtures[I], FManual[I]);
    DrawNodes;
  end;
  DrawNotice;
  DrawSwitch;
  if V = nil then
    DrawEmpty;
  if FMode in [dmMarquee, dmPixels] then
  begin
    R := MarqueeRect;
    SetBrush(ColorOf(ColAccent), 0.15);
    FTarget.FillRectangle(D2D1RectF(R.Left, R.Top, R.Right, R.Bottom), FBrush);
    SetBrush(ColorOf(ColAccent));
    FTarget.DrawRectangle(D2D1RectF(R.Left, R.Top, R.Right, R.Bottom), FBrush, 1);
  end;
  if FTarget.EndDraw = D2DERR_RECREATE_TARGET then
  begin
    DropResources; // z. B. nach Treiberwechsel oder Ruhezustand
    FDirty := True;
  end;
  Inc(FFrameCount);
end;

procedure TStageView.Changed;
begin
  FDirty := True;
end;

procedure TStageView.UpdateLive;
var
  V: TArray<Single>;
  M: Single;
  Manual: TArray<TManualState>;
  I: Integer;
begin
  if (FController = nil) or not HandleAllocated or not Visible then
    Exit;
  FDirty := FDirty or (FCellStamp <> FController.CellStamp) or F3D and FSpace.Moving;
  if not FDirty then
  begin
    V := FController.Engine.Kernel.GetValues;
    M := FController.Engine.Kernel.GrandMaster;
    if FController.Engine.Kernel.Blackout then
      M := 0;
    FDirty := (M <> FMaster) or (Length(V) <> Length(FValues)) or
      ((V <> nil) and not CompareMem(@V[0], @FValues[0], Length(V) * SizeOf(Single)));
  end;
  if not FDirty and (GetTickCount64 - FManualAt > 100) then
  begin
    FManualAt := GetTickCount64;
    Manual := FController.ManualStates;
    FDirty := Length(Manual) <> Length(FManual);
    if not FDirty then
      for I := 0 to High(Manual) do
        FDirty := FDirty or (Manual[I] <> FManual[I]);
  end;
  if FDirty then
    Invalidate;
end;

procedure TStageView.ShowAll;
var
  F: TFixture;
  X1, Y1, X2, Y2: Double;
begin
  FFitPending := False;
  X1 := 0;
  Y1 := 0;
  X2 := StageWidth;
  Y2 := StageDepth;
  if FController <> nil then
    for F in FController.Engine.Project.Fixtures do
    begin
      X1 := Min(X1, F.X - HalfWidth(F));
      X2 := Max(X2, F.X + HalfWidth(F));
      Y1 := Min(Y1, F.Y - HalfHeight(F));
      Y2 := Max(Y2, F.Y + HalfHeight(F));
    end;
  X1 := X1 - 0.5;
  X2 := X2 + 0.5;
  Y1 := Y1 - 0.5;
  Y2 := Y2 + 0.9;
  FScale := EnsureRange(Min(ClientWidth / (X2 - X1), ClientHeight / (Y2 - Y1)), 4, 400);
  FOriginX := (X1 + X2) / 2 - ClientWidth / 2 / FScale;
  FOriginY := (Y1 + Y2) / 2 - ClientHeight / 2 / FScale;
  Changed;
end;

procedure TStageView.Resize;
var
  Size: TD2D1SizeU;
begin
  inherited;
  if FWindowTarget <> nil then
  begin
    Size := D2D1SizeU(Max(1, ClientWidth), Max(1, ClientHeight));
    FWindowTarget.Resize(Size);
  end;
  FFitPending := True;
  Changed;
end;

procedure TStageView.SetAllowMove(Value: Boolean);
begin
  FAllowMove := Value;
  FShowAddress := Value;
  Changed;
end;

function TStageView.FixtureAt(X, Y: Integer): TFixture;
var
  I: Integer;
  P: TD2D1Point2F;
  F: TFixture;
  DX, DY, Si, Co, Slack: Double;
begin
  Slack := MulDiv(4, FCurrentPPI, 96);
  for I := FController.Engine.Project.Fixtures.Count - 1 downto 0 do
  begin
    F := FController.Engine.Project.Fixtures[I];
    P := ToScreen(F.X, F.Y);
    SinCos(-DegToRad(F.Rotation), Si, Co);
    DX := (X - P.X) * Co - (Y - P.Y) * Si;
    DY := (X - P.X) * Si + (Y - P.Y) * Co;
    if (Abs(DX) <= HalfWidth(F) * FScale + Slack) and (Abs(DY) <= HalfHeight(F) * FScale + Slack) then
      Exit(F);
  end;
  Result := nil;
end;

function TStageView.MarqueeRect: TRect;
begin
  Result := Rect(FDownPos.X, FDownPos.Y, FLastPos.X, FLastPos.Y);
  Result.NormalizeRect;
end;

function TStageView.CellPos(F: TFixture; Cell: Integer): TPoint;
var
  P: TD2D1Point2F;
  CX, CY: Integer;
  DX, DY, Si, Co: Double;
begin
  P := Position(F);
  SinCos(DegToRad(F.Rotation), Si, Co);
  CellPosition(F.FixtureType, Cell, CX, CY);
  DX := (CX - (F.FixtureType.CellsX - 1) / 2) * CellSize * FScale;
  DY := (CY - (F.FixtureType.CellsY - 1) / 2) * CellSize * FScale;
  Result := Point(Round(P.X + DX * Co - DY * Si), Round(P.Y + DX * Si + DY * Co));
end;

/// Wählt die Pixel unter dem Mauszeiger bzw. im aufgezogenen Rahmen. Geräte ohne
/// Pixel zählen als Ganzes.
procedure TStageView.PickPixels;
var
  F: TFixture;
  Ids: TArray<string>;
  Old, Cells: TArray<Integer>;
  Picked: TDictionary<string, TArray<Integer>>;
  R: TRect;
  I, K: Integer;
  Moved, InBase, Keep, Same: Boolean;
  P: TPoint;
  Hits: TArray<Integer>;

  /// Liegt der Punkt in dieser Zelle (auch bei gedrehten Geräten)?
  function Inside(const Q: TPoint; Cell: Integer): Boolean;
  var
    Si, Co, DX, DY, Half: Double;
  begin
    SinCos(-DegToRad(F.Rotation), Si, Co);
    P := CellPos(F, Cell);
    DX := (Q.X - P.X) * Co - (Q.Y - P.Y) * Si;
    DY := (Q.X - P.X) * Si + (Q.Y - P.Y) * Co;
    Half := CellSize * FScale / 2;
    Result := (DX >= -Half) and (DX < Half) and (DY >= -Half) and (DY < Half);
  end;

begin
  Moved := Hypot(FLastPos.X - FDownPos.X, FLastPos.Y - FDownPos.Y) > MulDiv(5, FCurrentPPI, 96);
  R := MarqueeRect;
  // Ein Strich quer über die Leiste soll genügen
  K := Round(CellSize * FScale * 0.4);
  R.Inflate(K, K);
  Picked := TDictionary<string, TArray<Integer>>.Create;
  try
    for F in FController.Engine.Project.Fixtures do
    begin
      InBase := FPixelBase.TryGetValue(F.Id, Old);
      Hits := nil;
      if F.FixtureType.CellCount = 1 then
      begin
        Keep := InBase or (Moved and MarqueeRect.Contains(FixturePos(F))) or
          (not Moved and (FixtureAt(FDownPos.X, FDownPos.Y) = F));
        if Keep then
          Picked.Add(F.Id, nil);
        Continue;
      end;
      for I := 0 to F.FixtureType.CellCount - 1 do
        if Inside(FDownPos, I) or (Moved and (Inside(FLastPos, I) or R.Contains(CellPos(F, I)))) then
          Hits := Hits + [I];
      Cells := Copy(Old);
      if not InBase then
        Cells := nil;
      for I in Hits do
      begin
        K := High(Cells);
        while (K >= 0) and (Cells[K] <> I) do
          Dec(K);
        if K < 0 then
          Cells := Cells + [I]
        else if not Moved then
          Delete(Cells, K, 1); // erneuter Klick nimmt den Pixel wieder heraus
      end;
      if (Cells <> nil) or (InBase and (Hits = nil)) then
        Picked.Add(F.Id, Cells);
    end;
    // Nur bei Änderungen melden, das Bedienfeld wird sonst ständig neu aufgebaut
    for F in FController.Engine.Project.Fixtures do
      if Picked.ContainsKey(F.Id) then
        Ids := Ids + [F.Id];
    Same := Length(Ids) = Length(FController.SelectedFixtures);
    for F in FController.SelectedFixtures do
      Same := Same and Picked.ContainsKey(F.Id);
    if not Same then
      FController.Select(Ids);
    for F in FController.SelectedFixtures do
      if Picked.TryGetValue(F.Id, Cells) then
        FController.SelectCells(F.Id, Cells);
  finally
    Picked.Free;
  end;
  Changed;
end;

function TStageView.FixtureUnder(X, Y: Integer): TFixture;
begin
  if F3D then
    Result := FSpace.FixtureAt(X, Y)
  else
    Result := FixtureAt(X, Y);
end;

procedure TStageView.MouseDown(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  F, S: TFixture;
  Ids: TArray<string>;
  Add: Boolean;
begin
  inherited;
  if CanFocus then
    SetFocus;
  FDownPos := Point(X, Y);
  FLastPos := FDownPos;
  if FSwitch.Contains(FDownPos) then
  begin
    if (Button = mbLeft) and not(ssDouble in Shift) then
      View3D := X >= FSwitch.CenterPoint.X;
    Exit;
  end;
  if F3D and not FNotice.Contains(FDownPos) then
  begin
    FReleased := False;
    if Button <> mbLeft then
    begin
      if Button = mbRight then
        FMode := dmTurn
      else
        FMode := dmPan;
      Exit;
    end;
  end;
  if FAllowPixels and not F3D and (Button = mbLeft) and (ssAlt in Shift) then
  begin
    FPixelBase.Clear;
    if (ssCtrl in Shift) or (ssShift in Shift) then
      for S in FController.SelectedFixtures do
        FPixelBase.Add(S.Id, FController.CellsOf(S));
    FMode := dmPixels;
    PickPixels;
    Exit;
  end;
  if ssDouble in Shift then
    Exit;
  FReleased := (Button = mbLeft) and (FNotice.Contains(FDownPos) or not F3D and (BadgeAt(X, Y) >= 0));
  if FReleased then
  begin
    if FNotice.Contains(FDownPos) then
      FController.ReleaseFixtures(FController.BlockedFixtures)
    else
      FController.ReleaseFixtures([FController.Engine.Project.Fixtures[BadgeAt(X, Y)].Id]);
    Changed;
    Exit;
  end;
  if Button in [mbRight, mbMiddle] then
  begin
    FMode := dmPan;
    Exit;
  end;
  if not F3D and (NodeAt(X, Y) >= 0) then
  begin
    FMode := dmNode;
    FNodeIndex := NodeAt(X, Y);
    if Assigned(FOnNodeClick) then
      FOnNodeClick(FNodeIndex);
    Exit;
  end;
  Add := (ssCtrl in Shift) or (ssShift in Shift);
  F := FixtureUnder(X, Y);
  if F = nil then
  begin
    FMarqueeBase := nil;
    if Add then
      for S in FController.SelectedFixtures do
        FMarqueeBase := FMarqueeBase + [S.Id]
    else
      FController.Select([]);
    FMode := dmMarquee;
    Exit;
  end;
  if Add then
  begin
    for S in FController.SelectedFixtures do
      if S <> F then
        Ids := Ids + [S.Id];
    if not FController.IsSelected(F.Id) then
      Ids := Ids + [F.Id];
    FController.Select(Ids);
  end
  else
  begin
    if not FController.IsSelected(F.Id) then
      FController.Select([F.Id]);
    FMode := dmPending;
  end;
end;

procedure TStageView.MouseMove(Shift: TShiftState; X, Y: Integer);
var
  F: TFixture;
  P: TD2D1Point2F;
  Ids: TArray<string>;
  R: TRect;
begin
  inherited;
  if FMode = dmNone then
    ShowManualHint(X, Y);
  if F3D and (FMode in [dmTurn, dmPan]) then
  begin
    if FMode = dmTurn then
      FSpace.Turn(X - FLastPos.X, Y - FLastPos.Y)
    else
      FSpace.Pan(X - FLastPos.X, Y - FLastPos.Y);
    FLastPos := Point(X, Y);
    Changed;
    Exit;
  end;
  case FMode of
    dmPan:
      begin
        FOriginX := FOriginX - (X - FLastPos.X) / FScale;
        FOriginY := FOriginY - (Y - FLastPos.Y) / FScale;
        Changed;
      end;
    dmPending:
      if FAllowMove and not F3D and (Hypot(X - FDownPos.X, Y - FDownPos.Y) > MulDiv(5, FCurrentPPI, 96)) then
        FMode := dmMove;
  end;
  FLastPos := Point(X, Y);
  case FMode of
    dmPixels: PickPixels;
    dmNode:
      if Assigned(FOnNodeMove) and (FLastPos <> FDownPos) then
        FOnNodeMove(FNodeIndex, FOriginX + X / FScale, FOriginY + Y / FScale);
    dmMove:
      begin
        // Raster bezogen auf die Bewegung; mit Alt frei
        FDragDX := (X - FDownPos.X) / FScale;
        FDragDY := (Y - FDownPos.Y) / FScale;
        if not(ssAlt in Shift) then
        begin
          FDragDX := Round(FDragDX / GridSnap) * GridSnap;
          FDragDY := Round(FDragDY / GridSnap) * GridSnap;
        end;
        Changed;
      end;
    dmMarquee:
      begin
        R := MarqueeRect;
        Ids := FMarqueeBase;
        for F in FController.Engine.Project.Fixtures do
        begin
          if F3D then
            P := D2D1PointF(FSpace.PointOf(PositionOf(F)).X, FSpace.PointOf(PositionOf(F)).Y)
          else
            P := ToScreen(F.X, F.Y);
          if (P.X >= R.Left) and (P.X <= R.Right) and (P.Y >= R.Top) and (P.Y <= R.Bottom) then
            Ids := Ids + [F.Id];
        end;
        FController.Select(Ids);
        Changed;
      end;
  end;
end;

procedure TStageView.MouseUp(Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  Mode: TDragMode;
  F: TFixture;
begin
  Mode := FMode;
  FMode := dmNone;
  if Mode = dmMove then
    FController.MoveSelected(FDragDX, FDragDY)
  else if (Mode = dmPending) and (Button = mbLeft) then
  begin
    // Einfacher Klick auf ein Gerät einer Mehrfachauswahl wählt nur dieses
    F := FixtureUnder(X, Y);
    if F <> nil then
      FController.Select([F.Id]);
  end;
  FDragDX := 0;
  FDragDY := 0;
  Changed;
  inherited;
end;

procedure TStageView.DblClick;
begin
  inherited;
  if FSwitch.Contains(FLastPos) then
    Exit;
  if F3D then
  begin
    if not FReleased and (FSpace.FixtureAt(FLastPos.X, FLastPos.Y) = nil) then
      FSpace.Reset;
    Changed;
  end
  else if not FReleased and (FixtureAt(FLastPos.X, FLastPos.Y) = nil) then
    ShowAll;
end;

function TStageView.DoMouseWheel(Shift: TShiftState; WheelDelta: Integer; MousePos: TPoint): Boolean;
var
  P: TPoint;
  X, Y, NewScale: Double;
begin
  if F3D then
  begin
    FSpace.Zoom(Power(1.15, WheelDelta / WHEEL_DELTA));
    Changed;
    Exit(True);
  end;
  P := ScreenToClient(MousePos);
  X := FOriginX + P.X / FScale;
  Y := FOriginY + P.Y / FScale;
  NewScale := EnsureRange(FScale * Power(1.15, WheelDelta / WHEEL_DELTA), 4, 400);
  FOriginX := X - P.X / NewScale;
  FOriginY := Y - P.Y / NewScale;
  FScale := NewScale;
  Changed;
  Result := True;
end;

end.
