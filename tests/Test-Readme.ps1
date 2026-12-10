<#
.SYNOPSIS
    Prueft README.md gegen die Projektregeln (Schaufenster, nicht Handbuch):
    Wortzahl, Ueberschriften, Badges, Reihenfolge, Zeile "Neu in vX.Y", Links und Bilder.
    Aufruf:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Readme.ps1 [-Online]
    -Online: zusaetzlich GitHub-About-Beschreibung == Nutzensatz (braucht gh).
#>
param([switch]$Online)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$fail = 0
function Check($name, [bool]$cond, $detail = '') {
    if ($cond) { Write-Host "OK   $name" -ForegroundColor Green } else { Write-Host "FAIL $name $detail" -ForegroundColor Red; $script:fail++ }
}
function Read-Utf8($p) { [IO.File]::ReadAllText($p, (New-Object Text.UTF8Encoding $false)) }
function Remove-Code($t) { [regex]::Replace($t, '(?ms)^\s*```.*?^\s*```[ \t]*$', '') }
function Get-Words($t) {
    $t = $t -replace '<[^>]+>', '' -replace '!\[[^\]]*\]\([^)]*\)', '' -replace '\[([^\]]*)\]\([^)]*\)', '$1' -replace '`[^`]*`', ''
    return @([regex]::Matches($t, '[\p{L}\p{N}][\p{L}\p{N}\-]*')).Count
}

# Version aus dem Skript (eine Quelle der Wahrheit)
$m = Select-String -Path (Join-Path $root 'Build-ThinClientStick.ps1') -Pattern "function Get-TcVersion \{ '([0-9]+\.[0-9]+)\.[0-9]+' \}"
Check 'Version aus Build-ThinClientStick.ps1 lesbar' ($null -ne $m)
$mm = $m.Matches[0].Groups[1].Value

$readme = Join-Path $root 'README.md'
$text = Read-Utf8 $readme
$noCode = Remove-Code $text
$lines = @($noCode -split '\r?\n' | Where-Object { $_.Trim() -ne '' })

# 1. Grenzen
$words = Get-Words $noCode
Check "Hoechstens 800 Woerter ($words)" ($words -le 800)
$heads = @($lines | Where-Object { $_ -match '^#{1,6}\s' })
Check "Hoechstens 10 Ueberschriften ($($heads.Count))" ($heads.Count -le 10)
Check 'Hoechstens 2 Ebenen (# und ##)' (@($heads | Where-Object { $_ -match '^#{3,}' }).Count -eq 0)
Check 'Genau eine Ueberschrift der Ebene 1' (@($heads | Where-Object { $_ -match '^#\s' }).Count -eq 1)
Check 'Keine Tabellen' (@($lines | Where-Object { $_ -match '^\s*\|' }).Count -eq 0)

# 2. Kopf: Titel, Nutzensatz, Badges, 4 Links, "Neu in"
Check 'Zeile 1: Titel' ($lines[0] -match '^# ')
$satz = $lines[1]
$satzWords = Get-Words $satz
Check "Zeile 2: Nutzensatz mit hoechstens 15 Woertern ($satzWords)" ($satz -notmatch '^[#\[!]' -and $satzWords -le 15 -and $satz -match '\.$')
$i = 2; $badges = @()
while ($i -lt $lines.Count -and $lines[$i] -match '^\[!\[([^\]]*)\]') { $badges += $Matches[1]; $i++ }
Check "Hoechstens 3 Badges ($($badges.Count))" ($badges.Count -ge 1 -and $badges.Count -le 3)
Check 'Nur Badges fuer Release, Tests, Lizenz' (@($badges | Where-Object { $_ -notmatch '^(Release|Tests|Lizenz)' }).Count -eq 0) ($badges -join ', ')
$linkLine = $lines[$i]; $i++
$nLinks = [regex]::Matches($linkLine, '\[[^\]]+\]\([^)]+\)').Count
Check "Genau 4 Links in der Linkzeile ($nLinks)" ($nLinks -eq 4 -and ($linkLine -split ' · ').Count -eq 4) $linkLine

# Hauptbild: <picture> mit Standbild (reduzierte Bewegung) und Animation; alle Bilder 16:9
function Get-ImageSize($p) {
    $b = [IO.File]::ReadAllBytes($p)
    if ($b[0] -eq 0x47 -and $b[1] -eq 0x49) { return @([BitConverter]::ToUInt16($b, 6), [BitConverter]::ToUInt16($b, 8)) }   # GIF
    if ($b[0] -eq 0x89 -and $b[1] -eq 0x50) { return @(($b[16] * 16777216 + $b[17] * 65536 + $b[18] * 256 + $b[19]), ($b[20] * 16777216 + $b[21] * 65536 + $b[22] * 256 + $b[23])) }   # PNG
    return $null
}
function Get-GifSeconds($p) {
    # Summe der Verzoegerungen aller Graphic-Control-Extensions (21 F9 04 .. Delay in 1/100 s)
    $b = [IO.File]::ReadAllBytes($p); $cs = 0
    for ($k = 13; $k -lt $b.Length - 8; $k++) { if ($b[$k] -eq 0x21 -and $b[$k + 1] -eq 0xF9 -and $b[$k + 2] -eq 4 -and $b[$k + 7] -eq 0) { $cs += [BitConverter]::ToUInt16($b, $k + 4); $k += 7 } }
    return $cs / 100
}
$hasPic = $i -lt $lines.Count -and $lines[$i] -match '^<picture>'
if ($hasPic) { Check 'Hauptbild unter der Linkzeile (<picture>)' $true } else { Write-Host 'HINW Noch kein Hauptbild unter der Linkzeile (<picture>)' -ForegroundColor Yellow }
if ($hasPic) {
    $pic = ''
    while ($i -lt $lines.Count) { $pic += $lines[$i] + "`n"; if ($lines[$i] -match '</picture>') { $i++; break }; $i++ }
    $still = [regex]::Match($pic, '<source media="\(prefers-reduced-motion: reduce\)" srcset="([^"]+)"').Groups[1].Value
    $img = [regex]::Match($pic, '<img src="([^"]+)"').Groups[1].Value
    $alt = [regex]::Match($pic, 'alt="([^"]*)"').Groups[1].Value
    Check 'Hauptbild: Standbild fuer reduzierte Bewegung' ([bool]$still)
    Check 'Hauptbild: Alternativtext' ($alt.Trim().Length -ge 20) $alt
    foreach ($f in @($still, $img) | Where-Object { $_ }) {
        $p = Join-Path $root $f
        $ok = Test-Path -LiteralPath $p
        Check "Hauptbild vorhanden: $f" $ok
        if (-not $ok) { continue }
        $sz = Get-ImageSize $p
        Check "16:9 ($($sz -join 'x')): $f" ($null -ne $sz -and [Math]::Abs($sz[0] / $sz[1] - 16 / 9) -lt 0.01)
        if ($f -match '\.gif$') {
            $mb = (Get-Item -LiteralPath $p).Length / 1MB; $sec = Get-GifSeconds $p
            Check ("Animation kleiner als 5 MB ({0:N2} MB)" -f $mb) ($mb -lt 5)
            Check ("Animation hoechstens 10 s ({0:N1} s)" -f $sec) ($sec -gt 0 -and $sec -le 10)
        }
    }
}
$neu = $lines[$i]; $i++
Check "Zeile 'Neu in v$mm' mit Changelog-Link" ($neu -match "^Neu in v$([regex]::Escape($mm))(\.[0-9]+)?: .+\[[^\]]+\]\(CHANGELOG\.md\)$") $neu
Check "Genau eine Zeile 'Neu in'" (@($lines | Where-Object { $_ -match '^Neu in v' }).Count -eq 1)
Check "CHANGELOG.md hat einen Eintrag fuer v$mm" ((Read-Utf8 (Join-Path $root 'CHANGELOG.md')) -match "(?m)^## v$([regex]::Escape($mm))\.")
Check 'Nach dem Kopf folgt ein Abschnitt' ($lines[$i] -match '^## ')

# 3. Abschnitte in fester Reihenfolge (Galerie optional)
$h2 = @($heads | Where-Object { $_ -match '^## ' } | ForEach-Object { $_.Substring(3).Trim() })
$soll = @('Ausprobieren', 'Was es kann', 'Mehr erfahren', 'Mitmachen, Unterstützen, Lizenz')
$ist = @($h2 | Where-Object { $_ -ne 'Galerie' })
Check 'Abschnitte in fester Reihenfolge' (($ist -join '|') -eq ($soll -join '|')) ($h2 -join ' | ')
if ($h2 -contains 'Galerie') { Check 'Galerie zwischen "Was es kann" und "Mehr erfahren"' ([array]::IndexOf($h2, 'Galerie') -eq [array]::IndexOf($h2, 'Was es kann') + 1) }

function Get-Section($name) {
    $mt = [regex]::Match($text, "(?ms)^## $([regex]::Escape($name))[ \t]*\r?\n(.*?)(?=^## |\z)")
    if ($mt.Success) { return $mt.Groups[1].Value } else { return '' }
}
$aus = Get-Section 'Ausprobieren'
Check 'Ausprobieren: genau ein Codeblock' (([regex]::Matches($aus, '(?m)^\s*```')).Count -eq 2)
Check 'Ausprobieren: Zeile "Weitere Wege: siehe Installation"' ($aus -match '(?m)^Weitere Wege: siehe \[Installation\]\([^)]+\)')
$kann = @((Get-Section 'Was es kann') -split '\r?\n' | Where-Object { $_.Trim() -ne '' })
Check "Was es kann: 1 bis 8 Punkte, je eine Zeile ($($kann.Count))" ($kann.Count -ge 1 -and $kann.Count -le 8 -and @($kann | Where-Object { $_ -notmatch '^- ' }).Count -eq 0)
$ende = @((Get-Section 'Mitmachen, Unterstützen, Lizenz') -split '\r?\n' | Where-Object { $_.Trim() -ne '' })
Check 'Letzter Abschnitt: je eine Zeile Mitmachen, Unterstuetzen, Lizenz mit Link' ($ende.Count -eq 3 -and $ende[0] -match '^- Mitmachen: .*\]\(' -and $ende[1] -match '^- Unterstützen: .*\]\(' -and $ende[2] -match '^- Lizenz: .*\]\(')

# 4. Links und Bilder existieren (README und Doku-Startseite; externe Links nur offline nicht geprueft)
foreach ($md in @('README.md', 'docs\README.md')) {
    $p = Join-Path $root $md; $dir = Split-Path -Parent $p
    $miss = @()
    foreach ($l in [regex]::Matches((Remove-Code (Read-Utf8 $p)), '!?\[[^\]]*\]\(([^)\s]+)\)|(?:src|srcset)="([^"]+)"')) {
        $u = if ($l.Groups[1].Success) { $l.Groups[1].Value } else { $l.Groups[2].Value }
        if ($u -match '^(https?:|mailto:|#)') { continue }
        $f = [uri]::UnescapeDataString(($u -split '#')[0])
        if (-not (Test-Path -LiteralPath (Join-Path $dir $f))) { $miss += $u }
    }
    Check "$($md): alle lokalen Links und Bilder vorhanden" ($miss.Count -eq 0) ($miss -join ', ')
}

# 5. Optional: GitHub-About == Nutzensatz
if ($Online) {
    $gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
    if (-not $gh) { $gh = 'C:\Program Files\GitHub CLI\gh.exe' }
    $desc = (& $gh repo view thefrozn/xubuntu-thinclient-builder --json description -q .description) -join ''
    Check 'GitHub-About == Nutzensatz' ($desc.Trim() -eq $satz.Trim()) "About: $desc"
}

if ($fail) { Write-Host "`n$fail Test(s) fehlgeschlagen" -ForegroundColor Red; exit 1 }
Write-Host "`nAlle Tests bestanden" -ForegroundColor Green
