# Baut die Download-Datei fuer ein Release: xubuntu-thinclient-builder-v<Version>.zip
# Inhalt aus dem letzten Commit (git archive), Zeilenenden nach .gitattributes (ps1/cmd CRLF, src LF).
# Ohne Tests und interne Projektdateien. Prueft das Ergebnis.
param([string]$OutDir = (Join-Path ([IO.Path]::GetTempPath()) 'tc-release'))
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$ver = ([regex]::Match([IO.File]::ReadAllText((Join-Path $root 'Build-ThinClientStick.ps1')), "function Get-TcVersion \{ '([0-9.]+)' \}")).Groups[1].Value
if (-not $ver) { throw 'Version nicht gefunden' }
if (git -C $root status --porcelain) { throw 'Arbeitsverzeichnis nicht sauber - erst committen' }
$name = "xubuntu-thinclient-builder-v$ver"
New-Item -ItemType Directory -Force $OutDir | Out-Null
$zip = Join-Path $OutDir "$name.zip"
$parts = @('Build-ThinClientStick.ps1', 'Stick-erstellen.cmd', 'src', 'docs', 'README.md', 'CHANGELOG.md', 'LICENSE', 'LICENSING.md', 'THIRD_PARTY_NOTICES.md', 'CLA.md', 'CONTRIBUTING.md')
$excl = @(':(exclude)docs/STATUS.md', ':(exclude)docs/RECHERCHE.md', ':(exclude)docs/ANFORDERUNGEN.md')
git -C $root archive --format=zip --prefix="$name/" -o $zip HEAD -- @parts @excl
if ($LASTEXITCODE) { throw 'git archive fehlgeschlagen' }

# Pruefen: Pflichtdateien da, Zeilenenden richtig
Add-Type -AssemblyName System.IO.Compression.FileSystem
$a = [IO.Compression.ZipFile]::OpenRead($zip); $fail = @()
try {
    $names = $a.Entries | ForEach-Object FullName
    foreach ($p in 'Build-ThinClientStick.ps1', 'Stick-erstellen.cmd', 'src/autoinstall/autoinstall.yaml', 'src/windows/Thin-Clients-Uebersicht.ps1', 'src/windows/Thin-Clients-Uebersicht.cmd', 'src/windows/Stick-verwalten.cmd', 'LICENSE') {
        if ($names -notcontains "$name/$p") { $fail += "fehlt: $p" }
    }
    foreach ($e in $a.Entries | Where-Object { $_.Length -gt 0 }) {
        $s = $e.Open(); $m = New-Object IO.MemoryStream; $s.CopyTo($m); $s.Close(); $b = $m.ToArray()
        $crlf = 0; $lf = 0
        for ($i = 0; $i -lt $b.Length; $i++) { if ($b[$i] -eq 10) { if ($i -gt 0 -and $b[$i - 1] -eq 13) { $crlf++ } else { $lf++ } } }
        $rel = $e.FullName.Substring($name.Length + 1)
        if ($rel -match '\.(ps1|cmd)$' -and $lf) { $fail += "LF in Windows-Datei: $rel" }
        if ($rel -match '^src/' -and $rel -notmatch '\.(ps1|cmd)$' -and $crlf) { $fail += "CRLF in Linux-Datei: $rel" }
    }
} finally { $a.Dispose() }
if ($fail) { $fail | ForEach-Object { Write-Host "FAIL $_" -ForegroundColor Red }; exit 1 }
'{0}  {1:N0} KB, {2} Dateien' -f $zip, ((Get-Item $zip).Length / 1KB), $names.Count