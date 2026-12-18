# Erzeugt Varianten des README-Hauptbilds (Regel 4 in docs/GITHUB-RULES.md): echter Screenshot des
# Thin Clients perspektivisch in ein freies Raumfoto (CC0, Quelle in docs/bilder/LIZENZEN.md).
# Marken-Logos im Foto werden immer überdeckt (Auftraggeber 2026-12-18).
# Nur Werkzeug fürs Repo, nicht Teil des Produkts. Fotos werden zur Laufzeit geladen (feste SHA-256).
# Aufruf: powershell -NoProfile -ExecutionPolicy Bypass -File tools\medien\New-Hauptbild.ps1 [-Ziel <Ordner>]
param([string]$Ziel = (Join-Path $env:TEMP 'tc-hauptbild'))
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$cache = Join-Path $env:TEMP 'tc-medien-fotos'
New-Item -ItemType Directory -Force $cache, $Ziel | Out-Null

$fotos = @{
    winter = @{ url = 'https://upload.wikimedia.org/wikipedia/commons/d/d6/Winter_Workspace_%28Unsplash%29.jpg'
                sha = 'B3C21E13062B997B705049453EE7573731D8CF67F00BAD78D716C8849F41D31C'; datei = 'winter-workspace.jpg' }
    buero  = @{ url = 'https://upload.wikimedia.org/wikipedia/commons/6/60/Clean_minimalist_office_%28Unsplash%29.jpg'
                sha = '6176A837548DF41474E4286FCE22BF3D0B891D6A9D1E2B83574FC6C8A612262F'; datei = 'clean-office.jpg' }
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

# Screenshot: Windows-Anmeldung über den Thin Client (docs/bilder/anmeldung.png ohne Untertitel, 16:9-Ausschnitt)
$shotPfad = Join-Path $root 'docs\bilder\anmeldung.png'
$roh = New-Object Drawing.Bitmap $shotPfad
# VM-Bild (800x500, 16:10) mittig auf schwarzem 16:9-Grund, damit nichts verzerrt wird
$shot = New-Object Drawing.Bitmap 889, 500, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
$gs = [Drawing.Graphics]::FromImage($shot); $gs.Clear([Drawing.Color]::Black)
$gs.DrawImage($roh, (New-Object Drawing.Rectangle 44, 0, 800, 500), (New-Object Drawing.Rectangle 80, 0, 800, 500), 'Pixel'); $gs.Dispose(); $roh.Dispose()
$sr = New-Object Drawing.Rectangle 0, 0, 889, 500
$schriftQuelle = 15   # kleinste Schrift im Screenshot („Willkommen“), Pixel bei 500 px Höhe

$varianten = @(
    @{ name = 'v1-winter'; foto = 'winter'; quad = @(2668, 512, 4015, 832, 3830, 2465, 2540, 1745)
       crop = @(1290, 352, 3825, 2152); logos = @(, @(3045, 2285, 115, 230, 131)); hell = 0.92 }
    @{ name = 'v2-buero'; foto = 'buero'; quad = @(5740, 2662, 7690, 2662, 7690, 3759, 5740, 3759)
       crop = @(4380, 2480, 3420, 1924); logos = @(, @(6687, 3884, 95, -230, 0)); hell = 0.95 }
    @{ name = 'v3-buero-nah'; foto = 'buero'; quad = @(5740, 2662, 7690, 2662, 7690, 3759, 5740, 3759)
       crop = @(4900, 2490, 2900, 1631); logos = @(, @(6687, 3884, 95, -230, 0)); hell = 0.95 }
)

$ergebnis = @()
foreach ($v in $varianten) {
    $foto = New-Object Drawing.Bitmap (Get-Foto $fotos[$v.foto])
    $bild = $foto.Clone((New-Object Drawing.Rectangle 0, 0, $foto.Width, $foto.Height), [Drawing.Imaging.PixelFormat]::Format24bppRgb); $foto.Dispose()
    foreach ($l in $v.logos) { [TcWarp]::Cover($bild, $l[0], $l[1], $l[2], $l[3], $l[4]) }
    $q = [double[]]$v.quad
    [TcWarp]::Warp($bild, $shot, $sr, $q, $v.hell)
    $c = $v.crop
    $out = New-Object Drawing.Bitmap 1600, 900
    $g = [Drawing.Graphics]::FromImage($out); $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'
    $g.DrawImage($bild, (New-Object Drawing.Rectangle 0, 0, 1600, 900), (New-Object Drawing.Rectangle $c[0], $c[1], $c[2], $c[3]), 'Pixel'); $g.Dispose()
    $skal = 1600 / $c[2]
    $jpg = Join-Path $Ziel "$($v.name).jpg"
    $qual = 88; do { Save-Jpg $out $jpg $qual; $qual -= 4 } while ((Get-Item $jpg).Length -gt 400KB -and $qual -gt 50)
    # Prüfwerte
    $xs = @($q[0], $q[2], $q[4], $q[6]); $breite = (($xs | Measure-Object -Maximum).Maximum - ($xs | Measure-Object -Minimum).Minimum) * $skal
    $links = Get-Len $q 0 3; $rechts = Get-Len $q 1 2
    $hoeheMax = [math]::Max($links, $rechts); $schrift = $schriftQuelle * ($hoeheMax / 500) * $skal
    $oben = Get-Len $q 0 1; $unten = Get-Len $q 3 2
    $verzerr = if ($v.foto -eq 'buero') { [math]::Abs(($oben / $links) / (889 / 500) - 1) } else { $null }
    $ergebnis += [ordered]@{
        variante = $v.name; foto = $fotos[$v.foto].url; groesse = '1600x900'; seitenverhaeltnis = '16:9'
        jpg_kb = [math]::Round((Get-Item $jpg).Length / 1KB); jpg_qualitaet = $qual + 4
        produkt_anteil_breite = [math]::Round($breite / 1600, 3); foto_vergroesserung = [math]::Round($skal, 3)
        kleinste_schrift_anteil_hoehe = [math]::Round($schrift / 900, 4); helligkeit_mittel = Get-Luma $out
        verzerrung = if ($null -ne $verzerr) { [math]::Round($verzerr, 4) } else { 'perspektivisch, Ecken von Hand gesetzt' }
        logos_ueberdeckt = $v.logos.Count
    }
    $out.Dispose(); $bild.Dispose()
    Write-Host "$($v.name): $jpg"
}
$shot.Dispose()
$json = Join-Path $Ziel 'pruefung.json'
[IO.File]::WriteAllText($json, ($ergebnis | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding($false)))
Write-Host "Prüfwerte: $json"
