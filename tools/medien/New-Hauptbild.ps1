# Erzeugt Varianten des README-Hauptbilds (Regel 4 in docs/GITHUB-RULES.md): echter Screenshot des
# Thin Clients perspektivisch in ein freies Raumfoto (CC0, Quelle in docs/bilder/LIZENZEN.md).
# Marken-Logos im Foto werden immer überdeckt (Auftraggeber 2026-12-18).
# Nur Werkzeug fürs Repo, nicht Teil des Produkts. Fotos werden zur Laufzeit geladen (feste SHA-256).
# Grundregel (Auftraggeber 2026-12-18): Das Hauptbild ist animiert; im Monitor läuft der Ablauf vom Einschalten bis
# zum Desktop (docs/bilder/anmeldung.gif). Windows- und Xubuntu-Logos darin werden verpixelt.
# Ergebnis: hauptbild-<Version>.webp (Animation), hauptbild-<Version>.jpg (Standbild), <Version>-pruefung.json.
# Aufruf: powershell -NoProfile -ExecutionPolicy Bypass -File tools\medien\New-Hauptbild.ps1 [-Version v0.6.0] [-Ziel <Ordner>]
param([string]$Version = 'v0.6.0', [string]$Ziel = '')
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$cache = Join-Path $env:TEMP 'tc-medien-fotos'
if (-not $Ziel) { $Ziel = Join-Path $root 'docs\bilder' }
New-Item -ItemType Directory -Force $cache, $Ziel | Out-Null

$fotos = @{
    thinclient = @{ url = 'https://upload.wikimedia.org/wikipedia/commons/1/11/NComputingThinClient.jpg'
                sha = 'C2FA1CD57F96C1262E8B9F5313C4681F895F19BA5791F9BD464107D21A7E2DCC'; datei = 'ncomputing-thinclient.jpg' }
}

function Get-Sha256([string]$p) {
    $s = [Security.Cryptography.SHA256]::Create(); $f = [IO.File]::OpenRead($p)
    try { ([BitConverter]::ToString($s.ComputeHash($f)) -replace '-', '') } finally { $f.Dispose() }
}
function Get-Foto($f) {
    $p = Join-Path $cache $f.datei
    if (-not (Test-Path $p) -or (Get-Sha256 $p) -ne $f.sha) {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest $f.url -OutFile "$p.part" -UseBasicParsing -Headers @{ 'User-Agent' = 'tc-builder-medien/1.0' }
        if ((Get-Sha256 "$p.part") -ne $f.sha) { Remove-Item "$p.part"; throw "Prüfsumme falsch: $($f.url)" }
        Move-Item -Force "$p.part" $p
    }
    $p
}

Add-Type -ReferencedAssemblies System.Drawing -TypeDefinition @'
using System; using System.Drawing; using System.Drawing.Imaging;
public static class TcWarp {
    // Homographie: bildet Einheitsquadrat-Ecken (0,0),(1,0),(1,1),(0,1) auf das Viereck q ab.
    static double[] Sq2Quad(double[] q) {
        double x0=q[0],y0=q[1],x1=q[2],y1=q[3],x2=q[4],y2=q[5],x3=q[6],y3=q[7];
        double sx=x0-x1+x2-x3, sy=y0-y1+y2-y3, dx1=x1-x2, dx2=x3-x2, dy1=y1-y2, dy2=y3-y2;
        double den=dx1*dy2-dx2*dy1, g=(sx*dy2-dx2*sy)/den, h=(dx1*sy-sx*dy1)/den;
        return new double[]{x1-x0+g*x1, x3-x0+h*x3, x0, y1-y0+g*y1, y3-y0+h*y3, y0, g, h, 1};
    }
    static double[] Inv(double[] m) {
        double a=m[0],b=m[1],c=m[2],d=m[3],e=m[4],f=m[5],g=m[6],h=m[7],i=m[8];
        double A=e*i-f*h, B=-(d*i-f*g), C=d*h-e*g, det=a*A+b*B+c*C;
        return new double[]{A/det, -(b*i-c*h)/det, (b*f-c*e)/det, B/det, (a*i-c*g)/det, -(a*f-c*d)/det, C/det, -(a*h-b*g)/det, (a*e-b*d)/det};
    }
    // Setzt src (Ausschnitt sr) perspektivisch in dst, Ecken q = TL,TR,BR,BL; 3x3-Überabtastung an den Kanten.
    public static void Warp(Bitmap dst, Bitmap src, Rectangle sr, double[] q, double helligkeit) {
        double[] inv = Inv(Sq2Quad(q));
        int minX=(int)Math.Floor(Math.Min(Math.Min(q[0],q[2]),Math.Min(q[4],q[6]))), maxX=(int)Math.Ceiling(Math.Max(Math.Max(q[0],q[2]),Math.Max(q[4],q[6])));
        int minY=(int)Math.Floor(Math.Min(Math.Min(q[1],q[3]),Math.Min(q[5],q[7]))), maxY=(int)Math.Ceiling(Math.Max(Math.Max(q[1],q[3]),Math.Max(q[5],q[7])));
        BitmapData dd = dst.LockBits(new Rectangle(0,0,dst.Width,dst.Height), ImageLockMode.ReadWrite, PixelFormat.Format24bppRgb);
        BitmapData sd = src.LockBits(new Rectangle(0,0,src.Width,src.Height), ImageLockMode.ReadOnly, PixelFormat.Format24bppRgb);
        byte[] db = new byte[dd.Stride*dst.Height], sb = new byte[sd.Stride*src.Height];
        System.Runtime.InteropServices.Marshal.Copy(dd.Scan0, db, 0, db.Length);
        System.Runtime.InteropServices.Marshal.Copy(sd.Scan0, sb, 0, sb.Length);
        for (int y=Math.Max(0,minY); y<=Math.Min(dst.Height-1,maxY); y++)
        for (int x=Math.Max(0,minX); x<=Math.Min(dst.Width-1,maxX); x++) {
            double r=0,gc=0,bc=0; int n=0;
            for (int sy=0; sy<3; sy++) for (int sx=0; sx<3; sx++) {
                double px=x+(sx+0.5)/3, py=y+(sy+0.5)/3;
                double w=inv[6]*px+inv[7]*py+inv[8], u=(inv[0]*px+inv[1]*py+inv[2])/w, v=(inv[3]*px+inv[4]*py+inv[5])/w;
                if (u<0||u>=1||v<0||v>=1) continue;
                double fx=sr.X+u*(sr.Width-1), fy=sr.Y+v*(sr.Height-1);
                int ix=(int)fx, iy=(int)fy; double ax=fx-ix, ay=fy-iy;
                int ix1=Math.Min(ix+1,src.Width-1), iy1=Math.Min(iy+1,src.Height-1);
                for (int k=0;k<3;k++) {
                    double val=(sb[iy*sd.Stride+ix*3+k]*(1-ax)+sb[iy*sd.Stride+ix1*3+k]*ax)*(1-ay)+(sb[iy1*sd.Stride+ix*3+k]*(1-ax)+sb[iy1*sd.Stride+ix1*3+k]*ax)*ay;
                    if (k==0) bc+=val; else if (k==1) gc+=val; else r+=val;
                }
                n++;
            }
            if (n==0) continue;
            double a=n/9.0; int o=y*dd.Stride+x*3;
            db[o]  =(byte)Math.Min(255, db[o]*(1-a)+bc/n*helligkeit*a);
            db[o+1]=(byte)Math.Min(255, db[o+1]*(1-a)+gc/n*helligkeit*a);
            db[o+2]=(byte)Math.Min(255, db[o+2]*(1-a)+r/n*helligkeit*a);
        }
        System.Runtime.InteropServices.Marshal.Copy(db, 0, dd.Scan0, db.Length);
        dst.UnlockBits(dd); src.UnlockBits(sd);
    }
    // Deckt einen Bereich mit einer festen Farbe ab, weich ausgeblendet (für Logos auf glatten Flächen).
    public static void Fill(Bitmap b, int cx, int cy, int rad, int r, int g, int bl) {
        for (int y=cy-rad; y<=cy+rad; y++) for (int x=cx-rad; x<=cx+rad; x++) {
            double dist=Math.Sqrt((x-cx)*(x-cx)+(y-cy)*(y-cy))/rad; if (dist>=1) continue;
            double w = dist<0.6 ? 1 : (1-dist)/0.4; Color o=b.GetPixel(x,y);
            b.SetPixel(x,y,Color.FromArgb((int)(o.R*(1-w)+r*w),(int)(o.G*(1-w)+g*w),(int)(o.B*(1-w)+bl*w)));
        }
    }
    // Überdeckt einen Bereich (Logo) mit dem Inhalt eines Nachbarbereichs, weich ausgeblendet (Stempel).
    public static void Cover(Bitmap b, int cx, int cy, int rad, int ox, int oy) {
        BitmapData d = b.LockBits(new Rectangle(0,0,b.Width,b.Height), ImageLockMode.ReadWrite, PixelFormat.Format24bppRgb);
        byte[] a = new byte[d.Stride*b.Height]; System.Runtime.InteropServices.Marshal.Copy(d.Scan0, a, 0, a.Length);
        byte[] c = (byte[])a.Clone();
        for (int y=cy-rad; y<=cy+rad; y++) for (int x=cx-rad; x<=cx+rad; x++) {
            double dist=Math.Sqrt((x-cx)*(x-cx)+(y-cy)*(y-cy))/rad; if (dist>=1) continue;
            double w = dist<0.6 ? 1 : (1-dist)/0.4;
            for (int k=0;k<3;k++) { int o=y*d.Stride+x*3+k; a[o]=(byte)(c[o]*(1-w)+c[(y+oy)*d.Stride+(x+ox)*3+k]*w); }
        }
        System.Runtime.InteropServices.Marshal.Copy(a, 0, d.Scan0, a.Length); b.UnlockBits(d);
    }
}
'@

function Save-Jpg([Drawing.Bitmap]$b, [string]$p, [long]$q) {
    $codec = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'
    $ep = New-Object Drawing.Imaging.EncoderParameters 1
    $ep.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), $q
    $b.Save($p, $codec, $ep)
}
function Get-Luma([Drawing.Bitmap]$b) {
    $sum = 0.0; $n = 0
    for ($y = 0; $y -lt $b.Height; $y += 8) { for ($x = 0; $x -lt $b.Width; $x += 8) { $c = $b.GetPixel($x, $y); $sum += 0.2126 * $c.R + 0.7152 * $c.G + 0.0722 * $c.B; $n++ } }
    [math]::Round($sum / $n / 255, 3)
}
function Get-Len($q, $i, $j) { [math]::Sqrt([math]::Pow($q[2 * $j] - $q[2 * $i], 2) + [math]::Pow($q[2 * $j + 1] - $q[2 * $i + 1], 2)) }

# libwebp (BSD, Google) für die WebP-Animation; gleiche Quelle und Prüfsumme wie New-Galerie.ps1
function Get-Libwebp {
    $dir = Join-Path ([IO.Path]::GetTempPath()) 'tc-medien-libwebp-1.6.0'
    $exe = Join-Path $dir 'libwebp-1.6.0-windows-x64\bin\img2webp.exe'
    if (Test-Path $exe) { return Split-Path $exe }
    New-Item -ItemType Directory -Force $dir | Out-Null
    $zip = Join-Path $dir 'libwebp.zip'
    [Net.ServicePointManager]::SecurityProtocol = 'Tls12'
    Invoke-WebRequest 'https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.6.0-windows-x64.zip' -OutFile $zip -UseBasicParsing
    if ((Get-Sha256 $zip) -ne '48886F506B21F62E4661F0F4CBFCA19800897C385128E8902542D29A950C93F1') { Remove-Item $zip -Force; throw 'libwebp: Prüfsumme falsch' }
    Expand-Archive $zip $dir -Force
    Split-Path $exe
}

# Verpixelt ein Rechteck (Logos im Bildschirminhalt), Blockgröße in Pixeln
function Set-Pixelated([Drawing.Bitmap]$b, [int]$x0, [int]$y0, [int]$w, [int]$h, [int]$blk) {
    for ($by = $y0; $by -lt $y0 + $h; $by += $blk) { for ($bx = $x0; $bx -lt $x0 + $w; $bx += $blk) {
        $r = 0; $g = 0; $bl = 0; $n = 0
        for ($y = $by; $y -lt [math]::Min($by + $blk, $y0 + $h); $y++) { for ($x = $bx; $x -lt [math]::Min($bx + $blk, $x0 + $w); $x++) { $c = $b.GetPixel($x, $y); $r += $c.R; $g += $c.G; $bl += $c.B; $n++ } }
        $col = [Drawing.Color]::FromArgb([int]($r / $n), [int]($g / $n), [int]($bl / $n))
        for ($y = $by; $y -lt [math]::Min($by + $blk, $y0 + $h); $y++) { for ($x = $bx; $x -lt [math]::Min($bx + $blk, $x0 + $w); $x++) { $b.SetPixel($x, $y, $col) } }
    } }
}

# Bildschirminhalt: Einzelbilder aus docs/bilder/anmeldung.gif (960x540, VM-Bild 800x500 bei x=80, darunter Untertitel)
$gif = [Drawing.Image]::FromFile((Join-Path $root 'docs\bilder\anmeldung.gif'))
$fd = New-Object Drawing.Imaging.FrameDimension $gif.FrameDimensionsList[0]
$anzahl = $gif.GetFrameCount($fd); $delays = $gif.GetPropertyItem(0x5100).Value
# Logos im VM-Bild (Koordinaten im 960x540-Bild): Xubuntu-Schriftzug beim Start, Windows-Taskleiste (Start, Edge, Store, Outlook), Widget
$pixel = @(@(400, 226, 160, 48, 8), @(322, 471, 318, 28, 28), @(86, 471, 32, 28, 28))   # x, y, Breite, Höhe, Blockgröße
$frames = @()
for ($i = 0; $i -lt $anzahl; $i++) {
    $gif.SelectActiveFrame($fd, $i) | Out-Null
    $f = New-Object Drawing.Bitmap 960, 540, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $gg = [Drawing.Graphics]::FromImage($f); $gg.DrawImage($gif, 0, 0, 960, 540); $gg.Dispose()
    foreach ($r in $pixel) { Set-Pixelated $f $r[0] $r[1] $r[2] $r[3] $r[4] }
    # VM-Bild (16:10) mittig auf schwarzem 16:9-Grund, damit nichts verzerrt wird
    $s = New-Object Drawing.Bitmap 889, 500, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $gs = [Drawing.Graphics]::FromImage($s); $gs.Clear([Drawing.Color]::Black)
    $gs.DrawImage($f, (New-Object Drawing.Rectangle 44, 0, 800, 500), (New-Object Drawing.Rectangle 80, 0, 800, 500), 'Pixel'); $gs.Dispose(); $f.Dispose()
    $frames += @{ bild = $s; ms = [math]::Max(40, [BitConverter]::ToInt32($delays, 4 * $i) * 10) }
}
$gif.Dispose()
$standbildIndex = 4      # „Willkommen, Max Muster“: größte Schrift, für reduzierte Bewegung und als JPG
$schriftQuelle = 15      # kleinste Schrift im Standbild („Willkommen“), Pixel bei 500 px Höhe

# Raumfoto: Thin-Client-Arbeitsplatz (CC0), Ausschnitt nah am Monitor; Logos von Monitor, Tastatur, Maus und Gerät überdeckt
$tx = 0..8 | ForEach-Object { , @((905 + 30 * $_), 1941, 30, 300, 0) }
$v = @{ foto = 'thinclient'; quad = @(865, 311, 3581, 311, 3559, 1841, 886, 1841); crop = @(360, 150, 3800, 2138); hell = 0.95
    logos = @(, @(2219, 1915, 100, -270, 0)) + $tx + @(, @(2305, 2400, 42, 150, 0)) + @(, @(4630, 2685, 45, 0, 55))
    fuell = @(0..5 | ForEach-Object { , @((3620 + 44 * $_), 2165, 58, 8, 5, 3) }) + @(0..9 | ForEach-Object { , @((3625 + 28 * $_), 2244, 26, 8, 5, 3) }) + @(0..4 | ForEach-Object { , @((4025 + 33 * $_), (2322 - 14 * $_), 36, 10, 8, 6) }) }
$foto = New-Object Drawing.Bitmap (Get-Foto $fotos[$v.foto])
$basis = $foto.Clone((New-Object Drawing.Rectangle 0, 0, $foto.Width, $foto.Height), [Drawing.Imaging.PixelFormat]::Format24bppRgb); $foto.Dispose()
foreach ($l in $v.logos) { [TcWarp]::Cover($basis, $l[0], $l[1], $l[2], $l[3], $l[4]) }
foreach ($l in $v.fuell) { [TcWarp]::Fill($basis, $l[0], $l[1], $l[2], $l[3], $l[4], $l[5]) }
# Nur den Ausschnitt weiterverarbeiten (schneller); Viereck in Ausschnitt-Koordinaten
$c = $v.crop
$aus = $basis.Clone((New-Object Drawing.Rectangle $c[0], $c[1], $c[2], $c[3]), [Drawing.Imaging.PixelFormat]::Format24bppRgb); $basis.Dispose()
$q = [double[]]@(for ($k = 0; $k -lt 8; $k++) { $v.quad[$k] - $(if ($k % 2) { $c[1] } else { $c[0] }) })
$sr = New-Object Drawing.Rectangle 0, 0, 889, 500
$tmp = Join-Path $env:TEMP ('tc-hauptbild-' + [guid]::NewGuid().ToString('N')); New-Item -ItemType Directory $tmp | Out-Null
$skal = 1600 / $c[2]; $webpArgs = @('-loop', '0', '-lossy', '-q', '80', '-m', '6')
try {
    for ($i = 0; $i -lt $frames.Count; $i++) {
        $b = $aus.Clone((New-Object Drawing.Rectangle 0, 0, $aus.Width, $aus.Height), [Drawing.Imaging.PixelFormat]::Format24bppRgb)
        [TcWarp]::Warp($b, $frames[$i].bild, $sr, $q, $v.hell)
        $out = New-Object Drawing.Bitmap 1600, 900
        $g = [Drawing.Graphics]::FromImage($out); $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'
        $g.DrawImage($b, 0, 0, 1600, 900); $g.Dispose(); $b.Dispose()
        $png = Join-Path $tmp ('f{0:D2}.png' -f $i); $out.Save($png, [Drawing.Imaging.ImageFormat]::Png)
        $webpArgs += @('-d', "$($frames[$i].ms)", $png)
        if ($i -eq $standbildIndex) {
            $jpg = Join-Path $Ziel "hauptbild-$Version.jpg"
            $qual = 88; do { Save-Jpg $out $jpg $qual; $qual -= 4 } while ((Get-Item $jpg).Length -gt 400KB -and $qual -gt 50)
            $hell = Get-Luma $out
        }
        $out.Dispose()
    }
    $webp = Join-Path $Ziel "hauptbild-$Version.webp"
    # img2webp schreibt seine Meldungen nach stderr; das ist kein Fehler (PS 5.1 würde es sonst als Fehler werten)
    $alt = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    & (Join-Path (Get-Libwebp) 'img2webp.exe') @webpArgs -o $webp 2>$null
    $ErrorActionPreference = $alt
    if ($LASTEXITCODE) { throw 'img2webp fehlgeschlagen' }
} finally { Remove-Item -Recurse -Force $tmp; $aus.Dispose(); foreach ($f in $frames) { $f.bild.Dispose() } }

# Prüfwerte
$xs = @($v.quad[0], $v.quad[2], $v.quad[4], $v.quad[6]); $breite = (($xs | Measure-Object -Maximum).Maximum - ($xs | Measure-Object -Minimum).Minimum) * $skal
$links = Get-Len $v.quad 0 3; $oben = Get-Len $v.quad 0 1
$ergebnis = [ordered]@{
    version = $Version; erzeugt = (Get-Date -Format 'yyyy-MM-dd'); foto = $fotos[$v.foto].url
    bildschirminhalt = 'docs/bilder/anmeldung.gif (Einschalten bis Desktop), Windows- und Xubuntu-Logos verpixelt'
    groesse = '1600x900'; seitenverhaeltnis = '16:9'
    jpg_kb = [math]::Round((Get-Item $jpg).Length / 1KB); webp_kb = [math]::Round((Get-Item $webp).Length / 1KB)
    loop_sekunden = [math]::Round((($frames | ForEach-Object { $_.ms }) | Measure-Object -Sum).Sum / 1000, 2)
    loop_nahtlos = 'Ende (Desktop) und Anfang (Start) sind eigene Szenen, kein Sprung innerhalb einer Szene'
    produkt_anteil_breite = [math]::Round($breite / 1600, 3); foto_vergroesserung = [math]::Round($skal, 3)
    kleinste_schrift_anteil_hoehe = [math]::Round($schriftQuelle * ($links / 500) * $skal / 900, 4); helligkeit_mittel_standbild = $hell
    verzerrung = [math]::Round([math]::Abs(($oben / $links) / (889 / 500) - 1), 4)
    logos_ueberdeckt = $v.logos.Count + $v.fuell.Count; logos_verpixelt = $pixel.Count
}
$json = Join-Path $Ziel "$Version-pruefung.json"
[IO.File]::WriteAllText($json, ($ergebnis | ConvertTo-Json) + "`n", (New-Object Text.UTF8Encoding($false)))
Write-Host "Hauptbild: $webp, Standbild: $jpg, Prüfwerte: $json"
