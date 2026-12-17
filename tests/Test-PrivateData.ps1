<#
.SYNOPSIS
    Sucht private Daten, bevor sie auf GitHub landen: Woerter aus einer festen, LOKALEN Liste,
    E-Mail-Adressen und private Schluessel.
    Die Liste liegt bewusst nicht im Repository (sonst stuenden die Woerter selbst auf GitHub):
        .git\info\verbotene-woerter.txt   (ein Wort/Begriff je Zeile, # = Kommentar, Gross-/Kleinschreibung egal)
    Aufruf:
        tests\Test-PrivateData.ps1                 eingecheckte Dateien (Arbeitsstand)
        tests\Test-PrivateData.ps1 -Staged         Inhalt des naechsten Commits (pre-commit-Hook)
        tests\Test-PrivateData.ps1 -MessageFile f  Commit-Nachricht (commit-msg-Hook)
        tests\Test-PrivateData.ps1 -History        zusaetzlich alle Commits: Nachrichten, Autoren, Tags
        tests\Test-PrivateData.ps1 -Online         zusaetzlich alle Release-Texte auf GitHub (braucht gh)
#>
param([switch]$Staged, [string]$MessageFile, [switch]$History, [switch]$Online)
$ErrorActionPreference = 'Continue'   # git schreibt Hinweise auf stderr; unter PS 5.1 waere das sonst ein Abbruch
$root = Split-Path -Parent $PSScriptRoot
Push-Location $root
$fail = 0
function Check($name, [bool]$cond, $detail = '') {
    if ($cond) { Write-Host "OK   $name" -ForegroundColor Green } else { Write-Host "FAIL $name" -ForegroundColor Red; if ($detail) { Write-Host $detail }; $script:fail++ }
}

# Erlaubte Adressen: Platzhalter und noreply-Adressen
$mailRx = '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
$mailOk = '(@users\.noreply\.github\.com|^noreply@anthropic\.com|@example\.(com|org|net)|\.invalid)$'
$keyRx = 'BEGIN [A-Z ]*PRIVATE KEY'

$gitDir = (git rev-parse --git-common-dir).Trim()
$listFile = Join-Path $gitDir 'info\verbotene-woerter.txt'
$words = @()
if (Test-Path -LiteralPath $listFile) {
    $words = @(Get-Content -LiteralPath $listFile -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^#' })
}
Check "Liste verbotener Woerter vorhanden ($($words.Count) Eintraege)" ($words.Count -gt 0) "Fehlt: $listFile"

function Find-InText([string]$what, [string]$text) {
    $hits = @()
    foreach ($w in $words) { if ($text.IndexOf($w, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $hits += "verbotenes Wort (Listeneintrag $([array]::IndexOf($words, $w) + 1))" } }
    foreach ($mm in [regex]::Matches($text, $mailRx)) { if ($mm.Value -notmatch $mailOk) { $hits += "E-Mail-Adresse $($mm.Value)" } }
    if ($text -match $keyRx) { $hits += 'privater Schluessel' }
    Check "$what ohne private Daten" ($hits.Count -eq 0) (($hits | Select-Object -Unique) -join "`n")
}

# 1. Dateien (Arbeitsstand oder Index)
$scope = @(); if ($Staged) { $scope = @('--cached') }
$self = ':!tests/Test-PrivateData.ps1'
$hits = @()
$tmp = [IO.Path]::GetTempFileName()
[IO.File]::WriteAllLines($tmp, [string[]]$words, (New-Object Text.UTF8Encoding $false))
if ($words.Count) {
    # Ausnahme: Zeilen, die woertlich in der lokalen Liste .git\info\erlaubte-zeilen.txt stehen
    # (z. B. die bewusst veroeffentlichte, unkenntlich geschriebene Kontaktadresse in LICENSING.md)
    [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)   # git-Ausgabe als UTF-8 lesen (sonst Vergleich je nach Konsole falsch)
    $allowFile = Join-Path $gitDir 'info\erlaubte-zeilen.txt'
    $allowed = @(); if (Test-Path -LiteralPath $allowFile) { $allowed = @(Get-Content -LiteralPath $allowFile -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^#' }) }
    $hits += @(git -c core.quotepath=off grep @scope -I -n -i -F -f $tmp -- . $self 2>$null | Where-Object { $allowed -notcontains (($_ -split ':', 3)[2]).Trim() } | ForEach-Object { ($_ -split ':', 3)[0..1] -join ':' })
}
$hits += @(git grep @scope -I -n -o -E $mailRx -- . $self 2>$null | Where-Object { ($_ -split ':', 3)[2] -notmatch $mailOk })
# Schluessel nur, wenn nach der Kopfzeile echter Inhalt (Base64) folgt - Testattrappen nutzen Platzhalter
$hits += @(git grep @scope -I -n -A1 -E $keyRx -- . $self 2>$null | Where-Object { $_ -match '^(.+?)-([0-9]+)-[A-Za-z0-9+/=]{40,}\s*$' } | ForEach-Object { "$($Matches[1]):$($Matches[2]) (privater Schluessel)" })
Check "Dateien ohne verbotene Woerter, E-Mail-Adressen und Schluessel$(if ($Staged) { ' (naechster Commit)' })" ($hits.Count -eq 0) (($hits | Select-Object -Unique) -join "`n")

# 2. Commit-Nachricht
if ($MessageFile) { Find-InText 'Commit-Nachricht' ([IO.File]::ReadAllText($MessageFile)) }

# 3. Historie: Nachrichten, Autoren, Tags
if ($History) {
    Find-InText 'Commit-Nachrichten und Autoren' ((git log --all --format='%an <%ae> %cn <%ce>%n%B') -join "`n")
    Find-InText 'Tags' ((git for-each-ref refs/tags --format='%(refname) %(taggername) %(taggeremail) %(contents)') -join "`n")
    $old = @()
    if ($words.Count) {
        foreach ($c in @(git rev-list --all)) {
            # Ausgabe: <commit>:<datei>:<zeile>:<text>; woertlich erlaubte Zeilen (lokale Liste) zaehlen nicht
            $found = @(git -c core.quotepath=off grep -I -n -i -F -f $tmp $c -- . $self 2>$null | Where-Object { $allowed -notcontains (($_ -split ':', 4)[3]).Trim() })
            if ($found.Count) { $old += $c.Substring(0, 7) }
        }
    }
    Check 'Alle Commits ohne verbotene Woerter' ($old.Count -eq 0) (($old | Select-Object -Unique) -join ', ')
}

# 4. Release-Texte auf GitHub
if ($Online) {
    $gh = (Get-Command gh -ErrorAction SilentlyContinue).Source
    if (-not $gh) { $gh = 'C:\Program Files\GitHub CLI\gh.exe' }
    $rel = (& $gh api repos/thefrozn/xubuntu-thinclient-builder/releases) -join "`n" | ConvertFrom-Json
    $body = ($rel | ForEach-Object { $_.name; $_.body }) -join "`n"
    Check "Release-Texte geladen ($(@($rel).Count))" (@($rel).Count -gt 0)
    Find-InText 'Release-Texte' $body
}

Remove-Item $tmp -ErrorAction SilentlyContinue
Pop-Location
if ($fail) { Write-Host "`n$fail Pruefung(en) fehlgeschlagen" -ForegroundColor Red; exit 1 }
Write-Host "`nAlle Tests bestanden" -ForegroundColor Green
