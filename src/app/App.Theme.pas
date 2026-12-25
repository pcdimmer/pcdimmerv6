unit App.Theme;

{ Farben, Symbole und Zeichenhilfen der Oberfläche. }

interface

uses
  Winapi.Windows, System.SysUtils, System.Types, System.UITypes, Vcl.Graphics,
  Winapi.GDIPAPI, Winapi.GDIPOBJ, PCD.Types, PCD.FixtureType, PCD.Color;

const
  // $BBGGRR
  ColBack = TColor($211D1B);
  ColPanel = TColor($2C2724);
  ColRaised = TColor($3B342F);
  ColHover = TColor($4A413B);
  ColBorder = TColor($4D443E);
  ColText = TColor($EDEAE8);
  ColDim = TColor($ACA29B);
  ColAccent = TColor($24A5F5);
  ColOnAccent = TColor($15110F);
  ColDanger = TColor($4D48E5);
  ColOk = TColor($58A746);
  ColWarn = TColor($2CC4F2);

  IconFont = 'Segoe MDL2 Assets';
  TextFont = 'Segoe UI';
  IcAdd = #$E710;
  IcNew = #$E8A5;
  IcOpen = #$E8E5;
  IcSave = #$E74E;
  IcUndo = #$E7A7;
  IcRedo = #$E7A6;
  IcDelete = #$E74D;
  IcSettings = #$E713;
  IcPlay = #$E768;
  IcStop = #$E71A;
  IcEdit = #$E70F;
  IcGroup = #$E902;
  IcSearch = #$E721;
  IcFit = #$E9A6;
  IcCancel = #$E711;
  IcNetwork = #$E968;
  IcLight = #$E793;
  IcCheck = #$E73E;
  IcCopy = #$E8C8;
  IcUp = #$E74A;
  IcDown = #$E74B;
  IcNext = #$E72A;
  IcBack = #$E72B;
  IcRecord = #$E7C8;
  IcMove = #$E7C2;
  IcPhone = #$E8EA;
  IcPause = #$E769;
  IcToStart = #$E892;
  IcLoop = #$E8EE;
  IcSpeaker = #$E767;
  IcMute = #$E74F;
  IcTiles = #$E80A;
  IcLock = #$E72E;
  IcHand = #$E7C9;
  IcFlash = #$E945;
  IcCalendar = #$E787;

function ToColor(const C: TRGB): TColor;
function Blend(A, B: TColor; Amount: Single): TColor;
procedure FillRound(Canvas: TCanvas; const R: TRect; Radius: Integer; Fill: TColor;
  Border: TColor = clNone; BorderWidth: Single = 1);
procedure FillCircle(Canvas: TCanvas; const R: TRect; Fill: TColor; Border: TColor = clNone;
  BorderWidth: Single = 1);
/// Zeichnet ein Bild eingepasst in R; False, wenn es das Bild nicht gibt
function DrawImage(Canvas: TCanvas; const R: TRect; const FileName: string): Boolean;
/// Logo, weiß auf dem vorhandenen Untergrund, links in R; IconOnly nur das Bildzeichen
procedure DrawLogo(Canvas: TCanvas; const R: TRect; IconOnly: Boolean = False);
/// Sucht im Programmordner und bis zu drei Ebenen darüber (Entwicklungsumgebung)
function FindAsset(const RelativeName: string): string;
function FixtureImageFile(const Image: string): string;
function GoboImageFile(const Image: string): string;
function UserFolder: string;

implementation

uses
  System.IOUtils, System.Classes, Winapi.ActiveX, System.Math, System.Generics.Collections;

var
  Images: TObjectDictionary<string, TGPImage>;
  Assets: TDictionary<string, string>;

function ToColor(const C: TRGB): TColor;
begin
  Result := RGB(ValueToByte(C.R), ValueToByte(C.G), ValueToByte(C.B));
end;

function Blend(A, B: TColor; Amount: Single): TColor;
begin
  Result := RGB(Round(GetRValue(A) + (GetRValue(B) - GetRValue(A)) * Amount),
    Round(GetGValue(A) + (GetGValue(B) - GetGValue(A)) * Amount),
    Round(GetBValue(A) + (GetBValue(B) - GetBValue(A)) * Amount));
end;

function Argb(C: TColor): Cardinal;
begin
  Result := MakeColor(255, GetRValue(C), GetGValue(C), GetBValue(C));
end;

procedure PaintPath(Canvas: TCanvas; Path: TGPGraphicsPath; Fill, Border: TColor;
  BorderWidth: Single);
var
  G: TGPGraphics;
  B: TGPSolidBrush;
  P: TGPPen;
begin
  G := TGPGraphics.Create(Canvas.Handle);
  try
    G.SetSmoothingMode(SmoothingModeAntiAlias);
    if Fill <> clNone then
    begin
      B := TGPSolidBrush.Create(Argb(Fill));
      G.FillPath(B, Path);
      B.Free;
    end;
    if Border <> clNone then
    begin
      P := TGPPen.Create(Argb(Border), BorderWidth);
      G.DrawPath(P, Path);
      P.Free;
    end;
  finally
    G.Free;
  end;
end;

procedure FillRound(Canvas: TCanvas; const R: TRect; Radius: Integer; Fill, Border: TColor;
  BorderWidth: Single);
var
  Path: TGPGraphicsPath;
  X, Y, W, H, D: Single;
begin
  if R.IsEmpty then
    Exit;
  X := R.Left + BorderWidth / 2;
  Y := R.Top + BorderWidth / 2;
  W := R.Width - BorderWidth;
  H := R.Height - BorderWidth;
  D := Max(1, Min(Radius * 2, Min(W, H)));
  Path := TGPGraphicsPath.Create;
  try
    Path.AddArc(X, Y, D, D, 180, 90);
    Path.AddArc(X + W - D, Y, D, D, 270, 90);
    Path.AddArc(X + W - D, Y + H - D, D, D, 0, 90);
    Path.AddArc(X, Y + H - D, D, D, 90, 90);
    Path.CloseFigure;
    PaintPath(Canvas, Path, Fill, Border, BorderWidth);
  finally
    Path.Free;
  end;
end;

procedure FillCircle(Canvas: TCanvas; const R: TRect; Fill, Border: TColor; BorderWidth: Single);
var
  Path: TGPGraphicsPath;
begin
  Path := TGPGraphicsPath.Create;
  try
    Path.AddEllipse(R.Left + BorderWidth / 2, R.Top + BorderWidth / 2, R.Width - BorderWidth,
      R.Height - BorderWidth);
    PaintPath(Canvas, Path, Fill, Border, BorderWidth);
  finally
    Path.Free;
  end;
end;

function DrawImage(Canvas: TCanvas; const R: TRect; const FileName: string): Boolean;
var
  Img: TGPImage;
  G: TGPGraphics;
  Scale, W, H: Single;
begin
  Result := False;
  if FileName = '' then
    Exit;
  if not Images.TryGetValue(FileName, Img) then
  begin
    Img := TGPImage.Create(FileName);
    Images.Add(FileName, Img);
  end;
  if (Img.GetWidth = 0) or (Img.GetHeight = 0) then
    Exit;
  Scale := Min(R.Width / Img.GetWidth, R.Height / Img.GetHeight);
  W := Img.GetWidth * Scale;
  H := Img.GetHeight * Scale;
  G := TGPGraphics.Create(Canvas.Handle);
  try
    G.SetInterpolationMode(InterpolationModeHighQualityBicubic);
    G.DrawImage(Img, R.Left + (R.Width - W) / 2, R.Top + (R.Height - H) / 2, W, H);
  finally
    G.Free;
  end;
  Result := True;
end;

procedure DrawLogo(Canvas: TCanvas; const R: TRect; IconOnly: Boolean);
const
  Key = '*logo';
var
  Img: TGPImage;
  G: TGPGraphics;
  Stream: IStream;
  Scale: Single;
  W, H: Integer;
begin
  if not Images.TryGetValue(Key, Img) then
  begin
    if FindResource(HInstance, 'LOGO', RT_RCDATA) = 0 then
      Exit; // Testprogramme ohne Oberfläche
    Stream := TStreamAdapter.Create(TResourceStream.Create(HInstance, 'LOGO', RT_RCDATA), soOwned);
    Img := TGPImage.Create(Stream);
    Images.Add(Key, Img);
  end;
  H := Img.GetHeight;
  W := Img.GetWidth;
  if IconOnly then
    W := H; // das Bildzeichen ist quadratisch und steht links
  if (W = 0) or (H = 0) then
    Exit;
  Scale := Min(R.Width / W, R.Height / H);
  G := TGPGraphics.Create(Canvas.Handle);
  try
    G.SetInterpolationMode(InterpolationModeHighQualityBicubic);
    G.SetPixelOffsetMode(PixelOffsetModeHighQuality);
    G.DrawImage(Img, MakeRect(R.Left, R.Top + (R.Height - H * Scale) / 2, W * Scale, H * Scale), 0, 0, W, H, UnitPixel);
  finally
    G.Free;
  end;
end;

function FindAsset(const RelativeName: string): string;
var
  Folder: string;
  I: Integer;
begin
  if Assets.TryGetValue(RelativeName, Result) then
    Exit;
  Folder := ExtractFilePath(ParamStr(0));
  for I := 0 to 3 do
  begin
    Result := TPath.Combine(Folder, RelativeName);
    if FileExists(Result) or DirectoryExists(Result) then
    begin
      Assets.Add(RelativeName, Result);
      Exit;
    end;
    Folder := ExpandFileName(TPath.Combine(Folder, '..\'));
  end;
  Result := '';
  Assets.Add(RelativeName, Result);
end;

function SafeAsset(const Folder, Image: string): string;
begin
  Result := '';
  // Bildnamen stammen aus Dateien, deshalb keine Pfade nach außen zulassen
  if (Image <> '') and not Image.Contains('..') and not Image.Contains(':') and
    TPath.HasValidPathChars(Image, False) then
    Result := FindAsset(Folder + Image);
end;

function FixtureImageFile(const Image: string): string;
begin
  Result := SafeAsset('Devicepictures\', ImageName(Image));
  if Result = '' then
    Result := FindAsset('Devicepictures\ledpar64.png');
end;

function GoboImageFile(const Image: string): string;
begin
  Result := SafeAsset('Devicepictures\Gobos\', Image);
end;

function UserFolder: string;
begin
  // Anderer Ordner für Einstellungen und eigene Geräte, zum Beispiel für Tests
  Result := GetEnvironmentVariable('PC_DIMMER_DATA');
  if Result = '' then
    Result := TPath.Combine(TPath.GetHomePath, 'PC_DIMMER6');
  ForceDirectories(Result);
end;

initialization
  Images := TObjectDictionary<string, TGPImage>.Create([doOwnsValues]);
  Assets := TDictionary<string, string>.Create;

finalization
  Assets.Free;
  Images.Free;

end.
