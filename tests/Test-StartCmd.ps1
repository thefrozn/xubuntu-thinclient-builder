# Prueft "Stick-erstellen.cmd" echt: Kopie in einem Testordner mit einem Ersatz-Build-Skript.
# - Dateien mit Vermerk "aus dem Internet" (Zone.Identifier) werden entsperrt
# - das Build-Skript wird gestartet; bei Exit-Code 0 kein Hinweis, bei Fehler Hinweis auf die Doku
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$script:fail = 0
function Check($name, $ok, $info = '') {
    if ($ok) { Write-Host "OK   $name" } else { Write-Host "FAIL $name $info" -ForegroundColor Red; $script:fail++ }
}
$src = Join-Path $root 'Stick-erstellen.cmd'
$bytes = [IO.File]::ReadAllBytes($src)
Check 'Nur ASCII (cmd liest sonst Umlaute falsch)' (@($bytes | Where-Object { $_ -gt 127 }).Count -eq 0)
$txt = [Text.Encoding]::ASCII.GetString($bytes)
Check 'CRLF-Zeilenenden' (($txt -split "`r`n").Count -eq ($txt -split "`n").Count)

foreach ($case in @(@{ Name = 'Erfolg'; Rc = 0 }, @{ Name = 'Fehler'; Rc = 1 }, @{ Name = 'AllSigned'; Rc = 0; Policy = 'AllSigned' }, @{ Name = 'RemoteSigned'; Rc = 0; Policy = 'RemoteSigned' })) {
    $dir = Join-Path ([IO.Path]::GetTempPath()) ("tc-startcmd " + [guid]::NewGuid().ToString('N').Substring(0, 6))
    New-Item -ItemType Directory -Path (Join-Path $dir 'src') -Force | Out-Null
    Copy-Item -LiteralPath $src -Destination $dir
    $marker = Join-Path $dir 'gestartet.txt'
    Set-Content -LiteralPath (Join-Path $dir 'Build-ThinClientStick.ps1') -Value "Set-Content -LiteralPath '$marker' -Value ok; exit $($case.Rc)"
    Set-Content -LiteralPath (Join-Path $dir 'src\x.sh') -Value 'echo'
    foreach ($f in Get-ChildItem -LiteralPath $dir -Recurse -File) { Set-Content -LiteralPath $f.FullName -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3" }
    $env:TCSTART_TEST_POLICY = $case.Policy
    $out = cmd.exe /c "echo.| `"$dir\Stick-erstellen.cmd`"" 2>&1 | Out-String; $rc = $LASTEXITCODE
    $env:TCSTART_TEST_POLICY = $null
    $blocked = @(Get-ChildItem -LiteralPath $dir -Recurse -File | Where-Object { Get-Item -LiteralPath $_.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue })
    if ($case.Policy -eq 'AllSigned') {
        Check 'AllSigned: Build-Skript NICHT gestartet' (-not (Test-Path -LiteralPath $marker))
        Check 'AllSigned: verstaendliche Meldung' ($out -match 'DIGITAL SIGNIERTE' -and $out -match 'anderen Windows-PC') $out
        Check 'AllSigned: Exit-Code 3' ($rc -eq 3) "rc=$rc"
        Check 'AllSigned: nichts entsperrt (Richtlinie nicht umgangen)' ($blocked.Count -gt 0)
        Remove-Item -LiteralPath $dir -Recurse -Force; continue
    }
    Check "$($case.Name): alle Dateien entsperrt (Ordnername mit Leerzeichen)" ($blocked.Count -eq 0) (($blocked | ForEach-Object Name) -join ', ')
    Check "$($case.Name): Build-Skript gestartet" (Test-Path -LiteralPath $marker)
    $hint = $out -match 'Windows blockiert das Skript'
    if ($case.Rc -eq 0) { Check 'Erfolg: kein Hinweis' (-not $hint) $out } else { Check 'Fehler: Hinweis auf die Doku' $hint $out }
    Check "$($case.Name): Richtlinienpruefung ohne Fehler (auch aus PowerShell 7 gestartet)" ($out -notmatch 'Get-ExecutionPolicy') $out
    Remove-Item -LiteralPath $dir -Recurse -Force
}
# Der Hinweis nennt einen Abschnitt, den es geben muss
$inst = [IO.File]::ReadAllText((Join-Path $root 'docs\INSTALLATION.md'))
Check 'INSTALLATION.md hat den Abschnitt aus dem Hinweis' ($inst -match '(?m)^## Windows blockiert das Skript')
# Schnellstart: Datei vorhanden, nur ASCII (wird per iex ausgefuehrt), Zeile in README/INSTALLATION gleich
$qs = Join-Path $root 'schnellstart.ps1'
$qb = [IO.File]::ReadAllBytes($qs)
$qnon = @($qb | Where-Object { $_ -gt 127 }).Count
Check 'schnellstart.ps1: nur ASCII, ohne BOM (BOM bricht irm | iex)' ($qnon -eq 0) "$qnon Bytes > 127"
# Wie irm es liefert (UTF-8 dekodiert, ein BOM bliebe als U+FEFF stehen) ausfuehren, ohne den Download-Teil
$sim = [Text.Encoding]::UTF8.GetString($qb)
$sim = $sim.Substring(0, $sim.IndexOf('& {')) + "'IEX-OK'"
$simOut = try { Invoke-Expression $sim } catch { $_.Exception.Message }
Check 'schnellstart.ps1 laeuft per Invoke-Expression an (Kopfzeilen)' ($simOut -eq 'IEX-OK') "$simOut"
$line = 'powershell -c "[Net.ServicePointManager]::SecurityProtocol=''Tls12''; irm https://raw.githubusercontent.com/thefrozn/xubuntu-thinclient-builder/main/schnellstart.ps1 | iex"'
foreach ($f in 'README.md', 'docs\INSTALLATION.md', 'schnellstart.ps1') {
    Check "Schnellstart-Zeile in $f" ([IO.File]::ReadAllText((Join-Path $root $f)).Contains($line))
}
$qt = [IO.File]::ReadAllText($qs)
Check 'schnellstart.ps1 sucht die Startdatei' ($qt -match "Stick\*erstellen\.cmd")
Check 'schnellstart.ps1 startet den ThinClientManager (ab v0.5.0)' ($qt -match [regex]::Escape("'ThinClientManager\Start.cmd'"))
Check 'schnellstart.ps1 entpackt in einen eigenen Ordner je Version (vorhandene Daten bleiben)' ($qt -match 'Expand-Archive -LiteralPath \$zip -DestinationPath \$dir')
Check 'schnellstart.ps1 prueft SHA-256 (ohne Get-FileHash, das unter geerbtem PowerShell-7-Modulpfad fehlen kann)' ($qt -match 'SHA256\]::Create\(\)\.ComputeHash' -and $qt -match 'sha256' -and $qt -notmatch 'Get-FileHash')
Check 'schnellstart.ps1 setzt den Modulpfad von Windows PowerShell 5.1 (Start aus PowerShell 7)' ($qt -match '\$env:PSModulePath = ' -and $qt -match 'WindowsPowerShell\\Modules')
$perr = $null; $null = [Management.Automation.Language.Parser]::ParseInput($qt, [ref]$null, [ref]$perr)
Check 'schnellstart.ps1 ohne Syntaxfehler' (@($perr).Count -eq 0)
if ($script:fail) { Write-Host "`n$($script:fail) Test(s) fehlgeschlagen" -ForegroundColor Red; exit 1 }
Write-Host "`nAlle Tests bestanden"