# Erzeugt das Social-Preview-Bild (1280x640, Regel 1 in docs/GITHUB-RULES.md): links Logo, Name und Nutzensatz,
# rechts ein echter Screenshot des Produkts. Ohne Versionsbezug, ohne fremde Logos. Nicht Teil des Produkts.
# Hochladen von Hand: GitHub -> Settings -> General -> Social preview.
param([string]$Root = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
      [string]$Out = (Join-Path $PSScriptRoot 'social-preview.png'))
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$readme = [IO.File]::ReadAllText((Join-Path $Root 'README.md'), (New-Object Text.UTF8Encoding($false)))
$zeilen = @($readme -split '\r?\n' | Where-Object { $_.Trim() -ne '' })
$satz = $zeilen[[array]::IndexOf(@($zeilen | ForEach-Object { $_ -match '^# ' }), $true) + 1]

# Logo (Entwurf C, wie docs/bilder/logo-dunkel.svg) mit GDI+ zeichnen: Stick, Punkte, Bildschirm; Einheiten wie viewBox 0 0 64 64
function Draw-Logo($g, [float]$x, [float]$y, [float]$s) {
    $u = $s / 64
    $pen = New-Object Drawing.Pen ([Drawing.Color]::FromArgb(244, 245, 247)), (3.5 * $u)
    $pen.StartCap = 'Round'; $pen.EndCap = 'Round'; $pen.LineJoin = 'Round'
    $acc = [Drawing.Color]::FromArgb(63, 208, 191)
    function RRect($rx, $ry, $rw, $rh, $r) {
        $p = New-Object Drawing.Drawing2D.GraphicsPath; $d = 2 * $r
        $p.AddArc($rx, $ry, $d, $d, 180, 90); $p.AddArc($rx + $rw - $d, $ry, $d, $d, 270, 90)
        $p.AddArc($rx + $rw - $d, $ry + $rh - $d, $d, $d, 0, 90); $p.AddArc($rx, $ry + $rh - $d, $d, $d, 90, 90); $p.CloseFigure(); $p
    }
    $stick = RRect ($x + 4 * $u) ($y + 27 * $u) (14 * $u) (10 * $u) (2 * $u)
    $g.FillPath((New-Object Drawing.SolidBrush $acc), $stick)
    $g.DrawLines($pen, [Drawing.PointF[]]@((New-Object Drawing.PointF ($x + 18 * $u), ($y + 29.5 * $u)), (New-Object Drawing.PointF ($x + 22 * $u), ($y + 29.5 * $u)), (New-Object Drawing.PointF ($x + 22 * $u), ($y + 34.5 * $u)), (New-Object Drawing.PointF ($x + 18 * $u), ($y + 34.5 * $u))))
    $dot = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(244, 245, 247))
    foreach ($dx in 27, 33) { $g.FillEllipse($dot, $x + ($dx - 1.75) * $u, $y + (32 - 1.75) * $u, 3.5 * $u, 3.5 * $u) }
    $g.DrawPath($pen, (RRect ($x + 34 * $u) ($y + 16 * $u) (26 * $u) (21 * $u) (3.5 * $u)))
    $g.DrawLine($pen, $x + 42 * $u, $y + 46 * $u, $x + 52 * $u, $y + 46 * $u)
    $g.DrawLine($pen, $x + 47 * $u, $y + 37 * $u, $x + 47 * $u, $y + 46 * $u)
}
$shot = [Drawing.Image]::FromFile((Join-Path $Root 'docs\bilder\test-auswahlliste.png'))
$b = New-Object Drawing.Bitmap 1280, 640
$g = [Drawing.Graphics]::FromImage($b)
try {
    $g.SmoothingMode = 'AntiAlias'; $g.InterpolationMode = 'HighQualityBicubic'; $g.TextRenderingHint = 'AntiAliasGridFit'
    $g.Clear([Drawing.Color]::FromArgb(24, 28, 40))
    # rechts: Screenshot 16:9 mit duennem Rahmen
    $w = 700; $h = [int]($w * 9 / 16); $x = 1280 - $w - 40; $y = [int]((640 - $h) / 2)
    $g.FillRectangle((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(60, 66, 84))), $x - 4, $y - 4, $w + 8, $h + 8)
    $g.DrawImage($shot, $x, $y, $w, $h)
    # links: Name und Nutzensatz
    $white = New-Object Drawing.SolidBrush ([Drawing.Color]::White)
    $grey = New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(200, 206, 220))
    $fTitle = New-Object Drawing.Font('Segoe UI', 30, [Drawing.FontStyle]::Bold, [Drawing.GraphicsUnit]::Pixel)
    $fText = New-Object Drawing.Font('Segoe UI', 34, [Drawing.FontStyle]::Regular, [Drawing.GraphicsUnit]::Pixel)
    Draw-Logo $g 32 70 112
    $g.DrawString('xubuntu-thinclient-builder', $fTitle, $grey, 40, 190)
    $g.DrawString($satz, $fText, $white, (New-Object Drawing.RectangleF 40, 245, ($x - 80), 300))
    $b.Save($Out, [Drawing.Imaging.ImageFormat]::Png)
} finally { $g.Dispose(); $b.Dispose(); $shot.Dispose() }
"Social Preview: $Out"
