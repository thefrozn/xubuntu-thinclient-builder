<#
.SYNOPSIS
    Prueft README.md (Deutsch) und README.en.md (Englisch) gegen docs/GITHUB-RULES.md (Regel 2, 3, 6, 12):
    Wortzahl, Ueberschriften, Badges, Reihenfolge, Linkzeile, Hauptbild, "Neu in vX.Y", Galerie,
    Links und Bilder vorhanden, beide Sprachen gleich aufgebaut, VERSION passt zum Code.
    Aufruf:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Readme.ps1 [-Online]
    -Online: zusaetzlich GitHub-Beschreibung == deutscher Nutzensatz (braucht gh).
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
function Get-U24($b, $o) { $b[$o] + $b[$o + 1] * 256 + $b[$o + 2] * 65536 }

# Bildgroesse fuer GIF, PNG, JPG und WebP; bei WebP auch Laenge der Animation in s
function Get-ImageInfo($p) {
    $b = [IO.File]::ReadAllBytes($p)
    if ($b[0] -eq 0x47 -and $b[1] -eq 0x49) {
        $cs = 0
        for ($k = 13; $k -lt $b.Length - 8; $k++) { if ($b[$k] -eq 0x21 -and $b[$k + 1] -eq 0xF9 -and $b[$k + 2] -eq 4 -and $b[$k + 7] -eq 0) { $cs += [BitConverter]::ToUInt16($b, $k + 4); $k += 7 } }
        return @{ W = [BitConverter]::ToUInt16($b, 6); H = [BitConverter]::ToUInt16($b, 8); Sec = $cs / 100; Anim = $true }
    }
    if ($b[0] -eq 0x89 -and $b[1] -eq 0x50) {
        return @{ W = ($b[16] * 16777216 + $b[17] * 65536 + $b[18] * 256 + $b[19]); H = ($b[20] * 16777216 + $b[21] * 65536 + $b[22] * 256 + $b[23]); Sec = 0; Anim = $false }
    }
    if ($b[0] -eq 0xFF -and $b[1] -eq 0xD8) {
        $k = 2
        while ($k -lt $b.Length - 9) {
            if ($b[$k] -ne 0xFF) { $k++; continue }
            $mk = $b[$k + 1]; $len = $b[$k + 2] * 256 + $b[$k + 3]
            if ($mk -ge 0xC0 -and $mk -le 0xCF -and $mk -ne 0xC4 -and $mk -ne 0xC8 -and $mk -ne 0xCC) {
                return @{ W = $b[$k + 7] * 256 + $b[$k + 8]; H = $b[$k + 5] * 256 + $b[$k + 6]; Sec = 0; Anim = $false }
            }
            $k += 2 + $len
        }
        return $null
    }
    if ([Text.Encoding]::ASCII.GetString($b, 0, 4) -eq 'RIFF' -and [Text.Encoding]::ASCII.GetString($b, 8, 4) -eq 'WEBP') {
        $o = 12; $w = 0; $h = 0; $ms = 0; $anim = $false
        while ($o + 8 -le $b.Length) {
            $id = [Text.Encoding]::ASCII.GetString($b, $o, 4); $sz = [BitConverter]::ToUInt32($b, $o + 4); $d = $o + 8
            if ($id -eq 'VP8X') { $w = (Get-U24 $b ($d + 4)) + 1; $h = (Get-U24 $b ($d + 7)) + 1 }
            elseif ($id -eq 'ANMF') { $anim = $true; $ms += Get-U24 $b ($d + 12) }
            elseif ($id -eq 'VP8L' -and -not $w) { $v = [BitConverter]::ToUInt32($b, $d + 1); $w = ($v -band 0x3FFF) + 1; $h = (($v -shr 14) -band 0x3FFF) + 1 }
            elseif ($id -eq 'VP8 ' -and -not $w) { $w = [BitConverter]::ToUInt16($b, $d + 6) -band 0x3FFF; $h = [BitConverter]::ToUInt16($b, $d + 8) -band 0x3FFF }
            $o = $d + $sz + ($sz % 2)
        }
        return @{ W = $w; H = $h; Sec = $ms / 1000; Anim = $anim }
    }
    return $null
}

# Version: Code, VERSION-Datei
$m = Select-String -Path (Join-Path $root 'Build-ThinClientStick.ps1') -Pattern "function Get-TcVersion \{ '(([0-9]+\.[0-9]+)\.[0-9]+)' \}"
Check 'Version aus Build-ThinClientStick.ps1 lesbar' ($null -ne $m)
$full = $m.Matches[0].Groups[1].Value; $mm = $m.Matches[0].Groups[2].Value
$vf = Join-Path $root 'VERSION'
Check "VERSION == Get-TcVersion ($full)" ((Test-Path $vf) -and (Read-Utf8 $vf).Trim() -eq $full)
Check "CHANGELOG.md hat einen Eintrag fuer v$mm" ((Read-Utf8 (Join-Path $root 'CHANGELOG.md')) -match "(?m)^## v$([regex]::Escape($mm))\.")

# Sprachabhaengige Texte (docs/GITHUB-RULES.md, Abschnitt B)
$langs = @(
    @{ File = 'README.md'; Other = 'README.en.md'; OtherLabel = 'English'; Badges = '^(Release|Tests|Lizenz)'; Neu = 'Neu in'
       Sections = @('Ausprobieren', 'Was es kann', 'Galerie', 'Mehr erfahren', 'Mitmachen, Unterstützen, Lizenz')
       Weitere = '(?m)^Weitere Wege: siehe \[Installation\]\([^)]+\)'; Ende = @('^- Mitmachen: ', '^- Unterstützen: ', '^- Lizenz: ') },
    @{ File = 'README.en.md'; Other = 'README.md'; OtherLabel = 'Deutsch'; Badges = '^(Release|Tests|License)'; Neu = 'New in'
       Sections = @('Try it', 'What it does', 'Gallery', 'Learn more', 'Contributing, support, license')
       Weitere = '(?m)^Other ways: see \[Installation\]\([^)]+\)'; Ende = @('^- Contributing: ', '^- Support: ', '^- License: ') }
)
$shape = @{}

foreach ($L in $langs) {
    $f = $L.File
    Write-Host "`n== $f" -ForegroundColor Cyan
    $p = Join-Path $root $f
    Check "$($f): vorhanden" (Test-Path $p)
    if (-not (Test-Path $p)) { continue }
    $text = Read-Utf8 $p
    $noCode = Remove-Code $text
    $lines = @($noCode -split '\r?\n' | Where-Object { $_.Trim() -ne '' })

    # 1. Grenzen (Alt-Texte zaehlen nicht, HTML-Tags werden entfernt)
    $words = Get-Words $noCode
    Check "$($f): hoechstens 800 Woerter ($words)" ($words -le 800)
    $heads = @($lines | Where-Object { $_ -match '^#{1,6}\s' })
    Check "$($f): hoechstens 10 Ueberschriften ($($heads.Count))" ($heads.Count -le 10)
    Check "$($f): hoechstens 2 Ebenen" (@($heads | Where-Object { $_ -match '^#{3,}' }).Count -eq 0)
    Check "$($f): genau eine Ueberschrift der Ebene 1" (@($heads | Where-Object { $_ -match '^#\s' }).Count -eq 1)
    Check "$($f): keine Markdown-Tabellen" (@($lines | Where-Object { $_ -match '^\s*\|' }).Count -eq 0)

    # 2. Kopf: Titel, Nutzensatz, Badges, Linkzeile (ohne Demo: Installation · Doku · andere Sprache)
    # Logo ganz oben: <picture> mit Fassung fuer dunkles Farbschema, Bild mit Alternativtext
    $k = 0; $logo = ''
    if ($lines[0] -match '^<picture>') { while ($k -lt $lines.Count) { $logo += $lines[$k] + "`n"; $k++; if ($lines[$k - 1] -match '</picture>') { break } } }
    $logoDark = [regex]::Match($logo, '<source media="\(prefers-color-scheme: dark\)" srcset="([^"]+)"').Groups[1].Value
    $logoLight = [regex]::Match($logo, '<img src="([^"]+)"').Groups[1].Value
    Check "$($f): Logo oben (hell und dunkel)" ($logoDark -and $logoLight -and (Test-Path (Join-Path $root $logoDark)) -and (Test-Path (Join-Path $root $logoLight)))
    Check "$($f): Logo mit Alternativtext" ($logo -match 'alt="[^"]{10,}"')
    Check "$($f): danach der Titel" ($lines[$k] -match '^# ')
    $satz = $lines[$k + 1]; $satzWords = Get-Words $satz
    Check "$($f): Nutzensatz mit hoechstens 15 Woertern ($satzWords) und RDP" ($satz -notmatch '^[#\[!<]' -and $satzWords -le 15 -and $satz -match '\.$' -and $satz -match '\bRDP\b')
    $i = $k + 2; $badges = @()
    while ($i -lt $lines.Count -and $lines[$i] -match '^\[!\[([^\]]*)\]') { $badges += $Matches[1]; $i++ }
    Check "$($f): 1 bis 3 Badges ($($badges.Count))" ($badges.Count -ge 1 -and $badges.Count -le 3)
    Check "$($f): nur Badges fuer Release, Tests, Lizenz" (@($badges | Where-Object { $_ -notmatch $L.Badges }).Count -eq 0) ($badges -join ', ')
    $linkLine = $lines[$i]; $i++
    $links = @([regex]::Matches($linkLine, '\[([^\]]+)\]\(([^)]+)\)'))
    Check "$($f): Linkzeile mit 3 Links, zuletzt die andere Sprache" ($links.Count -eq 3 -and ($linkLine -split ' · ').Count -eq 3 -and $links[2].Groups[1].Value -eq $L.OtherLabel -and $links[2].Groups[2].Value -eq $L.Other) $linkLine

    # Hauptbild: <picture> mit Standbild und Bild, 16:9; Animation < 5 MB und hoechstens 10 s
    $hasPic = $i -lt $lines.Count -and $lines[$i] -match '^<picture>'
    Check "$($f): Hauptbild unter der Linkzeile (<picture>)" $hasPic
    $hero = @()
    if ($hasPic) {
        $pic = ''
        while ($i -lt $lines.Count) { $pic += $lines[$i] + "`n"; if ($lines[$i] -match '</picture>') { $i++; break }; $i++ }
        $still = [regex]::Match($pic, '<source media="\(prefers-reduced-motion: reduce\)" srcset="([^"]+)"').Groups[1].Value
        $img = [regex]::Match($pic, '<img src="([^"]+)"').Groups[1].Value
        $alt = [regex]::Match($pic, 'alt="([^"]*)"').Groups[1].Value
        Check "$($f): Hauptbild mit Bild" ([bool]$img)
        Check "$($f): Hauptbild mit Alternativtext" ($alt.Trim().Length -ge 20) $alt
        $hero = @($still, $img) | Where-Object { $_ }
        # Grundregel (Auftraggeber 2026-12-18): Hauptbild ist animiert, kein starres Bild
        $imgInfo = if ($img -and (Test-Path -LiteralPath (Join-Path $root $img))) { Get-ImageInfo (Join-Path $root $img) } else { $null }
        Check "$($f): Hauptbild ist animiert" ($null -ne $imgInfo -and [bool]$imgInfo.Anim) $img
        foreach ($b in $hero) {
            $bp = Join-Path $root $b
            if (-not (Test-Path -LiteralPath $bp)) { Check "$($f): Hauptbild vorhanden: $b" $false; continue }
            $inf = Get-ImageInfo $bp
            Check "$($f): Hauptbild 16:9 ($($inf.W)x$($inf.H)): $b" ($null -ne $inf -and $inf.H -gt 0 -and [Math]::Abs($inf.W / $inf.H - 16 / 9) -lt 0.01)
            if ($inf -and $inf.Anim) {
                $mb = (Get-Item -LiteralPath $bp).Length / 1MB
                Check ("{0}: Animation kleiner als 5 MB ({1:N2} MB)" -f $f, $mb) ($mb -lt 5)
                Check ("{0}: Animation hoechstens 10 s ({1:N1} s)" -f $f, $inf.Sec) ($inf.Sec -gt 0 -and $inf.Sec -le 10)
                Check "$($f): Animation mit Standbild fuer reduzierte Bewegung" ([bool]$still)
            }
        }
    }
    $neu = $lines[$i]; $i++
    Check "$($f): Zeile '$($L.Neu) v$mm' mit Changelog-Link" ($neu -match "^$($L.Neu) v$([regex]::Escape($mm))(\.[0-9]+)?: .+\[[^\]]+\]\(CHANGELOG\.md\)$") $neu
    Check "$($f): genau eine Zeile '$($L.Neu)'" (@($lines | Where-Object { $_ -match "^$($L.Neu) v" }).Count -eq 1)
    Check "$($f): nach dem Kopf folgt ein Abschnitt" ($lines[$i] -match '^## ')

    # 3. Abschnitte in fester Reihenfolge
    $h2 = @($heads | Where-Object { $_ -match '^## ' } | ForEach-Object { $_.Substring(3).Trim() })
    Check "$($f): Abschnitte in fester Reihenfolge" (($h2 -join '|') -eq ($L.Sections -join '|')) ($h2 -join ' | ')
    function Get-Section($name) {
        $mt = [regex]::Match($text, "(?ms)^## $([regex]::Escape($name))[ \t]*\r?\n(.*?)(?=^## |\z)")
        if ($mt.Success) { return $mt.Groups[1].Value } else { return '' }
    }
    $aus = Get-Section $L.Sections[0]
    Check "$($f): Ausprobieren mit genau einem Codeblock" (([regex]::Matches($aus, '(?m)^\s*```')).Count -eq 2)
    Check "$($f): Zeile 'Weitere Wege' zur Installation" ($aus -match $L.Weitere)
    $kann = @((Get-Section $L.Sections[1]) -split '\r?\n' | Where-Object { $_.Trim() -ne '' })
    Check "$($f): Was es kann 1 bis 8 Punkte, je eine Zeile ($($kann.Count))" ($kann.Count -ge 1 -and $kann.Count -le 8 -and @($kann | Where-Object { $_ -notmatch '^- ' }).Count -eq 0)
    $ende = @((Get-Section $L.Sections[4]) -split '\r?\n' | Where-Object { $_.Trim() -ne '' })
    Check "$($f): letzter Abschnitt je eine Zeile mit Link" ($ende.Count -eq 3 -and $ende[0] -match "$($L.Ende[0]).*\]\(" -and $ende[1] -match "$($L.Ende[1]).*\]\(" -and $ende[2] -match "$($L.Ende[2]).*\]\(")

    # 4. Galerie: hoechstens 4 Bilder, alle gleich gross und 16:9, jedes mit Alternativtext
    $gal = Get-Section $L.Sections[2]
    $gimgs = @([regex]::Matches($gal, '<img [^>]*src="([^"]+)"[^>]*>') | ForEach-Object { $_ })
    Check "$($f): Galerie mit 1 bis 4 Bildern ($($gimgs.Count))" ($gimgs.Count -ge 1 -and $gimgs.Count -le 4)
    Check "$($f): Galerie-Bilder mit Alternativtext" (@($gimgs | Where-Object { $_.Value -notmatch 'alt="[^"]{20,}"' }).Count -eq 0)
    $sizes = @()
    foreach ($g in $gimgs) {
        $gp = Join-Path $root $g.Groups[1].Value
        if (Test-Path -LiteralPath $gp) {
            $inf = Get-ImageInfo $gp; $sizes += "$($inf.W)x$($inf.H)"
            if ($inf.Anim) { Check ("{0}: Galerie-Animation hoechstens 10 s und < 5 MB ({1:N1} s): {2}" -f $f, $inf.Sec, $g.Groups[1].Value) ($inf.Sec -le 10 -and (Get-Item -LiteralPath $gp).Length -lt 5MB) }
        }
    }
    $one = @($sizes | Select-Object -Unique)
    Check "$($f): Galerie-Bilder gleich gross und 16:9 ($($one -join ', '))" ($one.Count -eq 1 -and [Math]::Abs([double]($one[0] -split 'x')[0] / [double]($one[0] -split 'x')[1] - 16 / 9) -lt 0.01)

    $shape[$f] = @{ Kann = $kann.Count; Bilder = (@($hero) + @($gimgs | ForEach-Object { $_.Groups[1].Value })) -join '|'; Ende = $ende.Count }
}

# 5. Beide Sprachen gleich aufgebaut (gleiche Punkte, gleiche Bilder in gleicher Reihenfolge)
if ($shape.Count -eq 2) {
    Write-Host "`n== Deutsch / Englisch" -ForegroundColor Cyan
    Check 'Gleiche Zahl an Punkten unter "Was es kann"' ($shape['README.md'].Kann -eq $shape['README.en.md'].Kann)
    Check 'Gleiche Bilder in gleicher Reihenfolge' ($shape['README.md'].Bilder -eq $shape['README.en.md'].Bilder) "$($shape['README.md'].Bilder) <> $($shape['README.en.md'].Bilder)"
}

# 6. Links und Bilder existieren (READMEs und Doku-Startseiten; externe Links nicht geprueft)
Write-Host "`n== Links" -ForegroundColor Cyan
foreach ($md in @('README.md', 'README.en.md', 'docs\README.md', 'docs\en\README.md')) {
    $p = Join-Path $root $md; $dir = Split-Path -Parent $p
    if (-not (Test-Path $p)) { Check "$($md): vorhanden" $false; continue }
    $miss = @()
    foreach ($l in [regex]::Matches((Remove-Code (Read-Utf8 $p)), '!?\[[^\]]*\]\(([^)\s]+)\)|(?:src|srcset|href)="([^"]+)"')) {
        $u = if ($l.Groups[1].Success) { $l.Groups[1].Value } else { $l.Groups[2].Value }
        if ($u -match '^(https?:|mailto:|#)') { continue }
        $t = [uri]::UnescapeDataString(($u -split '#')[0])
        if (-not (Test-Path -LiteralPath (Join-Path $dir $t))) { $miss += $u }
    }
    Check "$($md): alle lokalen Links und Bilder vorhanden" ($miss.Count -eq 0) ($miss -join ', ')
}

# 7. Optional: GitHub-Beschreibung == deutscher Nutzensatz (Hauptsprache Deutsch)
if ($Online) {
    $gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
    if (-not $gh) { $gh = 'C:\Program Files\GitHub CLI\gh.exe' }
    $de = @((Remove-Code (Read-Utf8 (Join-Path $root 'README.md'))) -split '\r?\n' | Where-Object { $_.Trim() -ne '' })
    $satzDe = $de[[array]::IndexOf(@($de | ForEach-Object { $_ -match '^# ' }), $true) + 1]
    $desc = (& $gh repo view thefrozn/xubuntu-thinclient-builder --json description -q .description) -join ''
    Check 'GitHub-Beschreibung == Nutzensatz' ($desc.Trim() -eq $satzDe.Trim()) "About: $desc"
}

if ($fail) { Write-Host "`n$fail Test(s) fehlgeschlagen" -ForegroundColor Red; exit 1 }
Write-Host "`nAlle Tests bestanden" -ForegroundColor Green
