<#
.SYNOPSIS
    Nicht-destruktive Tests der Funktionen aus Build-ThinClientStick.ps1 (ohne Adminrechte).
    Laedt nur die Funktionsdefinitionen (per AST), fuehrt NICHTS am Datentraeger aus.
    Aufruf:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-BuildFunctions.ps1 [-Online]
#>
param([switch]$Online)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$script = Join-Path $root 'Build-ThinClientStick.ps1'

# Funktionen + Add-Type aus dem Skript laden, ohne den Einstiegsteil auszufuehren
$ast = [Management.Automation.Language.Parser]::ParseFile($script, [ref]$null, [ref]$null)
$typeBlock = $ast.EndBlock.Statements | Where-Object { $_.Extent.Text -match "^if \(-not \('TcSha512Crypt'" }
. ([scriptblock]::Create($typeBlock.Extent.Text))
foreach ($fn in $ast.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Name -match '-Tc' }, $false)) {
    if ($fn.Name -ne 'Show-TcGui') { . ([scriptblock]::Create($fn.Extent.Text)) }
}
$script:TcRoot = $root; $script:TcSync = $null; $script:TcLogFile = $null
$script:TcCacheDir = Join-Path $env:LOCALAPPDATA 'xubuntu-thinclient-builder\cache'
$VhdxPath = $null

$fail = 0
function Check($name, [bool]$cond, $detail = '') {
    if ($cond) { Write-Host "OK   $name" -ForegroundColor Green } else { Write-Host "FAIL $name $detail" -ForegroundColor Red; $script:fail++ }
}

# 1. SHA-512-crypt
Check 'SHA-512-crypt Testvektoren' (Test-TcSha512Crypt)
$h = New-TcPasswordHash 'Geheim123!'
Check 'Hash-Format $6$rounds=100000$' ($h -match '^\$6\$rounds=100000\$[./0-9A-Za-z]{16}\$[./0-9A-Za-z]{86}$') $h
Check 'Hash reproduzierbar' ([TcSha512Crypt]::Crypt('Geheim123!', $h) -eq $h)

# 2. Shell-Quoting: Werte muessen in Bash exakt wieder herauskommen
$bash = 'C:\Program Files\Git\bin\bash.exe'
if (Test-Path $bash) {
    $tricky = "a'b`"c`$(rm -rf /)`$HOME\x;|&"
    $tmp = Join-Path $env:TEMP 'tc-quote-test.sh'
    Write-TcLfFile -Path $tmp -Text ("X=" + (ConvertTo-TcShellQuoted $tricky) + "`nprintf '%s' `"`$X`"`n")
    $out = & $bash $tmp.Replace('\', '/')
    Check 'Shell-Quoting (Injection-sicher)' ($out -eq $tricky) "erhalten: $out"
    Remove-Item $tmp
} else { Write-Host 'SKIP Shell-Quoting (Git Bash fehlt)' }

# 3. Eingabepruefung
$pkg = Join-Path $env:TEMP 'cisco-secure-client-linux64-5.1.8.105-predeploy-k9.tar.gz'; Set-Content $pkg 'x'
$prof = Join-Path $env:TEMP 'Firma_VPN.xml'; Set-Content $prof '<AnyConnectProfile/>'
$good = [pscustomobject]@{ DiskNumber = 3; VpnAddress = 'vpn.firma.de'; RdpServer = 'rds01.firma.local'; RdpDomain = 'FIRMA'
    RdpClient = 'freerdp'; AdminPassword = 'Admin-Pass1'; UserPassword = 'User-Pass1'; AdminPasswordHash = $null; UserPasswordHash = $null
    CiscoPackage = $pkg; CiscoProfile = $prof; ProtectInstalled = $true }
Check 'Gueltige Konfiguration' ((Test-TcConfig $good).Count -eq 0) ((Test-TcConfig $good) -join '; ')
foreach ($case in @(
        @{ VpnAddress = 'vpn.firma.de; rm -rf /' }, @{ RdpServer = 'srv`$(id)' }, @{ RdpDomain = "FIR'MA" },
        @{ AdminPassword = 'kurz' }, @{ RdpClient = 'vnc' }, @{ CiscoProfile = 'C:\gibtsnicht.xml' })) {
    $bad = $good.PSObject.Copy(); foreach ($k in $case.Keys) { $bad.$k = $case[$k] }
    Check "Ungueltig erkannt: $($case.Keys) = $($case.Values)" ((Test-TcConfig $bad).Count -gt 0)
}
foreach ($v in 'vpn.firma.de/gruppe', 'https://vpn.firma.de', 'vpn.firma.de:8443', '10.1.2.3') {
    $ok = $good.PSObject.Copy(); $ok.VpnAddress = $v
    Check "VPN-Adresse erlaubt: $v" ((Test-TcConfig $ok).Count -eq 0)
}
Remove-Item $pkg, $prof

# 4. Vorlagen: alle Platzhalter ersetzbar, keine CR im Ergebnis
$ai = (Get-Content (Join-Path $root 'src\autoinstall\autoinstall.yaml') -Raw).Replace('@@SOURCE_ID@@', 'xubuntu-desktop').Replace('@@ADMIN_HASH@@', $h).Replace('@@PACKAGES@@', "    - zenity")
Check 'autoinstall.yaml: keine Restplatzhalter' ($ai -notmatch '@@')
$out = Join-Path $env:TEMP 'tc-autoinstall-test.yaml'; Write-TcLfFile -Path $out -Text $ai
Check 'autoinstall.yaml: LF-Zeilenenden' (-not ([IO.File]::ReadAllText($out).Contains("`r")))
# Echtes Python mit PyYAML? (Der Microsoft-Store-Platzhalter "python.exe" zaehlt nicht.)
$py = $null
foreach ($c in Get-Command python, python3 -ErrorAction SilentlyContinue) {
    $null = cmd /c "`"$($c.Source)`" -c `"import yaml`" >nul 2>&1"
    if ($LASTEXITCODE -eq 0) { $py = $c; break }
}
if ($py) {
    $res = & $py.Source -c "import sys,yaml; d=yaml.safe_load(open(sys.argv[1],encoding='utf-8')); a=d['autoinstall']; print(a['version'], a['identity']['username'], a['source']['id'], a['storage']['layout']['match']['path'], len(a['early-commands']))" $out 2>&1
    Check 'autoinstall.yaml: gueltiges YAML' ($LASTEXITCODE -eq 0 -and $res -match '^1 tcsetup xubuntu-desktop /dev/tc-placeholder-disk 2$') "$res"
} else { Write-Host 'SKIP YAML-Parser (Python mit PyYAML fehlt)' -ForegroundColor Yellow }
Remove-Item $out
$g = (Get-Content (Join-Path $root 'src\grub\grub.cfg') -Raw).Replace('@@BUILD_ID@@', 'x').Replace('@@PROTECT_INSTALLED@@', '1')
Check 'grub.cfg: keine Restplatzhalter' ($g -notmatch '@@')
Check 'grub.cfg: autoinstall vor ---' ($g -match 'vmlinuz autoinstall noprompt fsck\.mode=skip --- quiet splash')

# 5. Online: neueste LTS + Cache
if ($Online) {
    $rel = Get-TcLatestLts
    Check "Neueste LTS ermittelt: $($rel.Version)" ($rel.Version -match '^\d\d\.04(\.\d+)?$' -and [int]$rel.Version.Substring(0, 2) % 2 -eq 0)
    $iso = Get-TcIso
    Check "ISO aus Cache/Download geprueft: $($iso.Path)" (Test-Path $iso.Path)
}

Write-Host ''
if ($fail) { Write-Host "$fail Test(s) fehlgeschlagen" -ForegroundColor Red; exit 1 } else { Write-Host 'Alle Tests bestanden' -ForegroundColor Green; exit 0 }
