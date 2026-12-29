# Baut die Download-Datei fuer ein Release: xubuntu-thinclient-builder-v<Version>.zip
# Ab v0.5.0 als portabler Ordner:
#   ThinClientManager/Start.cmd     Start per Doppelklick
#   ThinClientManager/app/...       Programm (Build-ThinClientStick.ps1, ThinClientManager.ps1, Stick-erstellen.cmd, src, docs)
#   ThinClientManager/tools/        leer (nachgeladene Werkzeuge), ThinClientManager/data/ leer (lokale Daten)
# Inhalt aus dem letzten Commit (git archive), Zeilenenden nach .gitattributes (ps1/cmd CRLF, src LF).
# Ohne Tests und interne Projektdateien. Prueft das Ergebnis.
param([string]$OutDir = (Join-Path ([IO.Path]::GetTempPath()) 'tc-release'))
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$ver = ([regex]::Match([IO.File]::ReadAllText((Join-Path $root 'Build-ThinClientStick.ps1')), "function Get-TcVersion \{ '([0-9.]+)' \}")).Groups[1].Value
if (-not $ver) { throw 'Version nicht gefunden' }
if (git -C $root status --porcelain) { throw 'Arbeitsverzeichnis nicht sauber - erst committen' }
$name = "xubuntu-thinclient-builder-v$ver"
$top = 'ThinClientManager'
New-Item -ItemType Directory -Force $OutDir | Out-Null
$zip = Join-Path $OutDir "$name.zip"
$parts = @('Build-ThinClientStick.ps1', 'ThinClientManager.ps1', 'Stick-erstellen.cmd', 'src', 'docs', 'README.md', 'CHANGELOG.md', 'LICENSE', 'LICENSING.md', 'THIRD_PARTY_NOTICES.md', 'CLA.md', 'CONTRIBUTING.md')
$excl = @(':(exclude)docs/STATUS.md', ':(exclude)docs/RECHERCHE.md', ':(exclude)docs/ANFORDERUNGEN.md',
    # Beleg-Screenshots der Tests und Hauptbilder alter Versionen: mehr als die Haelfte der Downloadgroesse, stehen auf GitHub
    ':(exclude)docs/bilder/test-[!l]*', ':(exclude)docs/bilder/v*-pruefung.json')
$excl += @(git -C $root ls-files 'docs/bilder/hauptbild-v*' | Where-Object { $_ -notlike "*hauptbild-v$ver.*" } | ForEach-Object { ":(exclude)$_" })
git -C $root archive --format=zip --prefix="$top/app/" -o $zip HEAD -- @parts @excl
if ($LASTEXITCODE) { throw 'git archive fehlgeschlagen' }

# Start.cmd (aus dem Commit, CRLF) und die leeren Ordner tools\ und data\ mit Hinweis ergaenzen
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$startCmd = git -C $root show HEAD:src/manager/Start.cmd | Out-String
$startCmd = ($startCmd.TrimEnd() -replace "`r?`n", "`r`n") + "`r`n"
$extra = [ordered]@{
    "$top/Start.cmd"           = $startCmd
    "$top/tools/LIESMICH.txt"  = "Hier legt der ThinClientManager zur Laufzeit geladene Werkzeuge ab (z. B. VNC-Viewer, Xubuntu-ISO).`r`nJede Datei wird gegen eine fest hinterlegte SHA-256-Pruefsumme geprueft. Der Ordner darf geleert werden.`r`n"
    "$top/data/LIESMICH.txt"   = "Lokale Daten des ThinClientManager (Verbindungen, Logs; ab v0.6.0 Inventar und Tresor; ab v0.7.0 Stand des Abgleichs).`r`nBei einer neuen Version bleibt dieser Ordner erhalten. Bitte mitsichern.`r`n"
}
$a = [IO.Compression.ZipFile]::Open($zip, 'Update')
try {
    foreach ($k in $extra.Keys) {
        $e = $a.CreateEntry($k); $w = New-Object IO.StreamWriter($e.Open(), (New-Object Text.UTF8Encoding($false)))
        try { $w.Write($extra[$k]) } finally { $w.Dispose() }
    }
} finally { $a.Dispose() }

# Pruefen: Pflichtdateien da, Zeilenenden richtig
$a = [IO.Compression.ZipFile]::OpenRead($zip); $fail = @()
try {
    $names = $a.Entries | ForEach-Object FullName
    foreach ($p in 'Start.cmd', 'tools/LIESMICH.txt', 'data/LIESMICH.txt', 'app/Build-ThinClientStick.ps1', 'app/ThinClientManager.ps1', 'app/Stick-erstellen.cmd', 'app/src/autoinstall/autoinstall.yaml',
        'app/src/windows/Thin-Clients-Uebersicht.ps1', 'app/src/windows/Thin-Clients-Uebersicht.cmd', 'app/src/windows/Stick-verwalten.cmd', 'app/src/manager/Start.cmd', 'app/LICENSE') {
        if ($names -notcontains "$top/$p") { $fail += "fehlt: $p" }
    }
    foreach ($e in $a.Entries | Where-Object { $_.Length -gt 0 }) {
        $s = $e.Open(); $m = New-Object IO.MemoryStream; $s.CopyTo($m); $s.Close(); $b = $m.ToArray()
        $crlf = 0; $lf = 0
        for ($i = 0; $i -lt $b.Length; $i++) { if ($b[$i] -eq 10) { if ($i -gt 0 -and $b[$i - 1] -eq 13) { $crlf++ } else { $lf++ } } }
        $rel = $e.FullName.Substring($top.Length + 1)
        if ($rel -match '\.(ps1|cmd)$' -and $lf) { $fail += "LF in Windows-Datei: $rel" }
        if ($rel -match '^app/src/' -and $rel -notmatch '\.(ps1|cmd)$' -and $crlf) { $fail += "CRLF in Linux-Datei: $rel" }
    }
} finally { $a.Dispose() }
if ($fail) { $fail | ForEach-Object { Write-Host "FAIL $_" -ForegroundColor Red }; exit 1 }
'{0}  {1:N0} KB, {2} Dateien' -f $zip, ((Get-Item $zip).Length / 1KB), $names.Count