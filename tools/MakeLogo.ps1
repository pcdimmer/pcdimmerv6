# Erzeugt aus logo\ das Programmsymbol und die Bilder für Programm, Webseite und Setup.
# Nur nach einer Änderung am Logo nötig:  .\tools\MakeLogo.ps1
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Add-Type -AssemblyName System.Drawing
Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Drawing.Drawing2D; using System.Drawing.Imaging;
public static class Logo {
  // Helligkeit wird zu Deckkraft: weiße Zeichnung auf durchsichtigem Grund, mit weichen Kanten
  public static Bitmap White(Bitmap src) {
    var r = new Bitmap(src.Width, src.Height, PixelFormat.Format32bppArgb);
    for (int y = 0; y < src.Height; y++) for (int x = 0; x < src.Width; x++) {
      double a = (src.GetPixel(x, y).G - 0x18) / (double)(0xF0 - 0x18);
      r.SetPixel(x, y, Color.FromArgb((int)(255 * Math.Max(0, Math.Min(1, a))), 255, 255, 255));
    }
    return r;
  }
  public static Rectangle Content(Bitmap b) {
    int l = b.Width, t = b.Height, r = 0, o = 0;
    for (int y = 0; y < b.Height; y++) for (int x = 0; x < b.Width; x++) if (b.GetPixel(x, y).A > 40) {
      l = Math.Min(l, x); r = Math.Max(r, x); t = Math.Min(t, y); o = Math.Max(o, y); }
    return Rectangle.FromLTRB(l, t, r + 1, o + 1);
  }
  public static GraphicsPath Round(float x, float y, float w, float h, float d) {
    var p = new GraphicsPath();
    p.AddArc(x, y, d, d, 180, 90); p.AddArc(x + w - d, y, d, d, 270, 90);
    p.AddArc(x + w - d, y + h - d, d, d, 0, 90); p.AddArc(x, y + h - d, d, d, 90, 90);
    p.CloseFigure(); return p;
  }
  // Dunkle Kachel mit runden Ecken, darauf die Zeichnung
  public static Bitmap Tile(Bitmap white, Rectangle part, int size, float corner) {
    var r = new Bitmap(size, size, PixelFormat.Format32bppArgb);
    using (var g = Graphics.FromImage(r)) {
      g.SmoothingMode = SmoothingMode.AntiAlias; g.PixelOffsetMode = PixelOffsetMode.HighQuality;
      g.InterpolationMode = InterpolationMode.HighQualityBicubic;
      using (var p = Round(0, 0, size, size, size * corner)) {
        using (var b = new SolidBrush(Color.FromArgb(0x13, 0x13, 0x13))) g.FillPath(b, p);
        // Die Zeichnung selbst mit denselben runden Ecken beschneiden
        using (var img = new Bitmap(size, size, PixelFormat.Format32bppArgb)) {
          using (var h = Graphics.FromImage(img)) {
            h.InterpolationMode = InterpolationMode.HighQualityBicubic; h.PixelOffsetMode = PixelOffsetMode.HighQuality;
            h.DrawImage(white, new Rectangle(0, 0, size, size), part, GraphicsUnit.Pixel);
          }
          using (var t = new TextureBrush(img)) g.FillPath(t, p);
        }
      }
    }
    return r;
  }
}
'@
function Save-Png($Bitmap) { $s = New-Object IO.MemoryStream; $Bitmap.Save($s, [Drawing.Imaging.ImageFormat]::Png); , $s.ToArray() }

$logo = [Logo]::White([Drawing.Bitmap]::FromFile("$root\logo\PCDIMMER_Logo_darkgray.png"))
$area = [Logo]::Content($logo)
$logo.Clone($area, $logo.PixelFormat).Save("$root\src\app\Logo.png")
$icon = [Logo]::White([Drawing.Bitmap]::FromFile("$root\logo\PCDIMMER_icon_large.png"))
$frame = [Logo]::Content($icon)
# Kleine Größen zeigen wie das alternative Symbol einen Ausschnitt ohne Rahmen, sonst verschwimmt alles
$i = [int]($frame.Width * 0.06)
$inner = New-Object Drawing.Rectangle ($frame.X + $i), ($frame.Y + $i), ($frame.Width - 2 * $i), ($frame.Height - 2 * $i)

$sizes = 16, 20, 24, 32, 40, 48, 64, 128, 256
$images = foreach ($n in $sizes) {
  $part = if ($n -lt 40) { $inner } else { $frame }
  , (Save-Png ([Logo]::Tile($icon, $part, $n, 0.13)))
}
$ico = New-Object IO.MemoryStream
$w = New-Object IO.BinaryWriter $ico
$w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($k = 0; $k -lt $sizes.Count; $k++) {
  $n = $sizes[$k] % 256
  $w.Write([byte]$n); $w.Write([byte]$n); $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]32)
  $w.Write([uint32]$images[$k].Length); $w.Write([uint32]$offset); $offset += $images[$k].Length
}
foreach ($p in $images) { $w.Write([byte[]]$p) }
[IO.File]::WriteAllBytes("$root\setup\PC_DIMMER.ico", $ico.ToArray())
[Logo]::Tile($icon, $frame, 180, 0.13).Save("$root\src\web\icon.png")
# Symbol der Erweiterung für Claude Desktop
[Logo]::Tile($icon, $frame, 512, 0.13).Save("$root\setup\Erweiterung.png")

# Setup: Seitenbild der ersten und letzten Seite, kleines Bild auf allen anderen
function New-Picture($Width, $Height, $Size, $File) {
  $b = New-Object Drawing.Bitmap $Width, $Height, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
  $g = [Drawing.Graphics]::FromImage($b)
  $g.Clear([Drawing.Color]::FromArgb(0x13, 0x13, 0x13))
  $g.DrawImage([Logo]::Tile($icon, $frame, $Size, 0.13), [int](($Width - $Size) / 2), [int](($Height - $Size) / 2), $Size, $Size)
  $g.Dispose(); $b.Save("$root\setup\$File", [Drawing.Imaging.ImageFormat]::Bmp)
}
New-Picture 328 628 250 'Seite.bmp'
New-Picture 138 138 126 'Klein.bmp'
'Fertig'
