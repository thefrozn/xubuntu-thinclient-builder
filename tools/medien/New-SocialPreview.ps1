# Erzeugt das Social-Preview-Bild (1280x640, Regel 1 in docs/GITHUB-RULES.md): links Name und Nutzensatz,
# rechts ein echter Screenshot des Produkts. Ohne Versionsbezug, ohne fremde Logos. Nicht Teil des Produkts.
# Hochladen von Hand: GitHub -> Settings -> General -> Social preview.
param([string]$Root = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
      [string]$Out = (Join-Path $PSScriptRoot 'social-preview.png'))
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$readme = [IO.File]::ReadAllText((Join-Path $Root 'README.md'), (New-Object Text.UTF8Encoding($false)))
$satz = @($readme -split '\r?\n' | Where-Object { $_.Trim() -ne '' })[1]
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
    $g.DrawString('xubuntu-thinclient-builder', $fTitle, $grey, 40, 150)
    $g.DrawString($satz, $fText, $white, (New-Object Drawing.RectangleF 40, 205, ($x - 80), 300))
    $b.Save($Out, [Drawing.Imaging.ImageFormat]::Png)
} finally { $g.Dispose(); $b.Dispose(); $shot.Dispose() }
"Social Preview: $Out"
