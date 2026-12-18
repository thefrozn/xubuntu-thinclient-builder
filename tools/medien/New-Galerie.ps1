# Erzeugt die README-Bilder aus vorhandenen echten Aufnahmen in docs/bilder/ (Regel 3 in docs/GITHUB-RULES.md):
#   - Animationen (GIF) -> animiertes WebP, Standbild bleibt das vorhandene PNG
#   - Standbilder -> 960x540 PNG fuer die Galerie (nur verkleinert, nichts veraendert)
#   - prueft 16:9, Groesse < 5 MB, Laenge <= 10 s
# Nur fuer Doku-Bilder, nicht Teil des Produkts. Laedt libwebp (BSD-Lizenz, Google) zur Laufzeit nach %TEMP%
# und prueft die fest hinterlegte SHA-256 (Datei zusaetzlich mit dem WebP-Signaturschluessel geprueft am 2026-12-18).
param([string]$Root = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)))
$ErrorActionPreference = 'Stop'
$LibwebpUrl = 'https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-1.6.0-windows-x64.zip'
$LibwebpSha = '48886F506B21F62E4661F0F4CBFCA19800897C385128E8902542D29A950C93F1'
$bilder = Join-Path $Root 'docs\bilder'
Add-Type -AssemblyName System.Drawing

function Get-Libwebp {
    $dir = Join-Path ([IO.Path]::GetTempPath()) 'tc-medien-libwebp-1.6.0'
    $exe = Join-Path $dir 'libwebp-1.6.0-windows-x64\bin\gif2webp.exe'
    if (Test-Path $exe) { return Split-Path $exe }
    New-Item -ItemType Directory -Force $dir | Out-Null
    $zip = Join-Path $dir 'libwebp.zip'
    [Net.ServicePointManager]::SecurityProtocol = 'Tls12'
    Invoke-WebRequest $LibwebpUrl -OutFile $zip -UseBasicParsing
    # .NET statt Get-FileHash: funktioniert auch, wenn PowerShell 7 den Modulpfad vererbt
    $s = [IO.File]::OpenRead($zip)
    try { $h = -join ([Security.Cryptography.SHA256]::Create().ComputeHash($s) | ForEach-Object { $_.ToString('X2') }) } finally { $s.Dispose() }
    if ($h -ne $LibwebpSha) { Remove-Item $zip -Force; throw "libwebp: Pruefsumme falsch ($h)" }
    Expand-Archive $zip $dir -Force
    Split-Path $exe
}

function Get-GifSeconds($p) {
    $i = [Drawing.Image]::FromFile($p)
    try { $d = $i.GetPropertyItem(0x5100).Value; $s = 0; for ($k = 0; $k -lt $d.Length / 4; $k++) { $s += [BitConverter]::ToInt32($d, $k * 4) }; $s / 100 }
    finally { $i.Dispose() }
}

function Save-Scaled($src, $dst, $w, $h) {
    $i = [Drawing.Image]::FromFile($src)
    try {
        if ([Math]::Abs($i.Width / $i.Height - 16 / 9) -gt 0.01) { throw "$src ist nicht 16:9" }
        $b = New-Object Drawing.Bitmap $w, $h
        $g = [Drawing.Graphics]::FromImage($b); $g.InterpolationMode = 'HighQualityBicubic'; $g.PixelOffsetMode = 'HighQuality'
        $g.DrawImage($i, 0, 0, $w, $h); $g.Dispose()
        $b.Save($dst, [Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
    } finally { $i.Dispose() }
}

$bin = Get-Libwebp
foreach ($n in 'anmeldung', 'anmeldung-remmina') {
    $gif = Join-Path $bilder "$n.gif"; $webp = Join-Path $bilder "$n.webp"
    $sec = Get-GifSeconds $gif
    if ($sec -gt 10) { throw "$n.gif ist $sec s lang (hoechstens 10 s)" }
    & (Join-Path $bin 'gif2webp.exe') -quiet -lossy -q 85 -m 6 $gif -o $webp
    if ($LASTEXITCODE) { throw "gif2webp fehlgeschlagen: $n" }
    $mb = (Get-Item $webp).Length / 1MB
    if ($mb -ge 5) { throw "$n.webp ist $mb MB" }
    '{0}.webp: {1:N1} s, {2:N2} MB' -f $n, $sec, $mb
}
# Galerie: alle Bilder 960x540
foreach ($p in @(@('manager.png', 'galerie-manager.png'), @('test-auswahlliste.png', 'galerie-auswahlliste.png'))) {
    Save-Scaled (Join-Path $bilder $p[0]) (Join-Path $bilder $p[1]) 960 540
    '{0}: 960x540, {1:N0} KB' -f $p[1], ((Get-Item (Join-Path $bilder $p[1])).Length / 1KB)
}
