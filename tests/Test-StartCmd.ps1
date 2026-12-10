# Prueft "Stick erstellen.cmd" echt: Kopie in einem Testordner mit einem Ersatz-Build-Skript.
# - Dateien mit Vermerk "aus dem Internet" (Zone.Identifier) werden entsperrt
# - das Build-Skript wird gestartet; bei Exit-Code 0 kein Hinweis, bei Fehler Hinweis auf die Doku
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$script:fail = 0
function Check($name, $ok, $info = '') {
    if ($ok) { Write-Host "OK   $name" } else { Write-Host "FAIL $name $info" -ForegroundColor Red; $script:fail++ }
}
$src = Join-Path $root 'Stick erstellen.cmd'
$bytes = [IO.File]::ReadAllBytes($src)
Check 'Nur ASCII (cmd liest sonst Umlaute falsch)' (@($bytes | Where-Object { $_ -gt 127 }).Count -eq 0)
$txt = [Text.Encoding]::ASCII.GetString($bytes)
Check 'CRLF-Zeilenenden' (($txt -split "`r`n").Count -eq ($txt -split "`n").Count)

foreach ($case in @(@{ Name = 'Erfolg'; Rc = 0 }, @{ Name = 'Fehler'; Rc = 1 })) {
    $dir = Join-Path ([IO.Path]::GetTempPath()) ("tc-startcmd " + [guid]::NewGuid().ToString('N').Substring(0, 6))
    New-Item -ItemType Directory -Path (Join-Path $dir 'src') -Force | Out-Null
    Copy-Item -LiteralPath $src -Destination $dir
    $marker = Join-Path $dir 'gestartet.txt'
    Set-Content -LiteralPath (Join-Path $dir 'Build-ThinClientStick.ps1') -Value "Set-Content -LiteralPath '$marker' -Value ok; exit $($case.Rc)"
    Set-Content -LiteralPath (Join-Path $dir 'src\x.sh') -Value 'echo'
    foreach ($f in Get-ChildItem -LiteralPath $dir -Recurse -File) { Set-Content -LiteralPath $f.FullName -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3" }
    $out = cmd.exe /c "echo.| `"$dir\Stick erstellen.cmd`"" 2>&1 | Out-String
    $blocked = @(Get-ChildItem -LiteralPath $dir -Recurse -File | Where-Object { Get-Item -LiteralPath $_.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue })
    Check "$($case.Name): alle Dateien entsperrt (Ordnername mit Leerzeichen)" ($blocked.Count -eq 0) (($blocked | ForEach-Object Name) -join ', ')
    Check "$($case.Name): Build-Skript gestartet" (Test-Path -LiteralPath $marker)
    $hint = $out -match 'Windows blockiert das Skript'
    if ($case.Rc -eq 0) { Check 'Erfolg: kein Hinweis' (-not $hint) $out } else { Check 'Fehler: Hinweis auf die Doku' $hint $out }
    Remove-Item -LiteralPath $dir -Recurse -Force
}
# Der Hinweis nennt einen Abschnitt, den es geben muss
$inst = [IO.File]::ReadAllText((Join-Path $root 'docs\INSTALLATION.md'))
Check 'INSTALLATION.md hat den Abschnitt aus dem Hinweis' ($inst -match '(?m)^## Windows blockiert das Skript')
if ($script:fail) { Write-Host "`n$($script:fail) Test(s) fehlgeschlagen" -ForegroundColor Red; exit 1 }
Write-Host "`nAlle Tests bestanden"