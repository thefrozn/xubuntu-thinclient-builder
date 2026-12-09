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
    CiscoEnabled = $true; CiscoPackage = $pkg; CiscoProfile = $prof; ProtectInstalled = $true }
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
# Cisco optional: ohne Haken werden VPN/Paket/Profil NICHT geprueft, mit Haken sind sie Pflicht
$noCisco = $good.PSObject.Copy(); $noCisco.CiscoEnabled = $false; $noCisco.VpnAddress = ''; $noCisco.CiscoPackage = ''; $noCisco.CiscoProfile = ''
Check 'Ohne Cisco: leere VPN/Paket/Profil erlaubt' ((Test-TcConfig $noCisco).Count -eq 0) ((Test-TcConfig $noCisco) -join '; ')
$noProp = $noCisco.PSObject.Copy(); $noProp.PSObject.Properties.Remove('CiscoEnabled')
Check 'Ohne Cisco: Eigenschaft fehlt -> Standard aus' ((Test-TcConfig $noProp).Count -eq 0 -and -not (Test-TcCiscoEnabled $noProp))
$garbage = $noCisco.PSObject.Copy(); $garbage.VpnAddress = 'x; rm -rf /'; $garbage.CiscoPackage = 'C:\gibtsnicht.tgz'
Check 'Ohne Cisco: Cisco-Felder werden ignoriert' ((Test-TcConfig $garbage).Count -eq 0)
$cOn = $noCisco.PSObject.Copy(); $cOn.CiscoEnabled = $true
Check 'Mit Cisco: leere Felder -> 3 Fehler' ((Test-TcConfig $cOn).Count -eq 3) ((Test-TcConfig $cOn) -join '; ')
foreach ($v in @(@('true', $true), @('false', $false), @('1', $true), @($null, $false))) {
    $o = $noCisco.PSObject.Copy(); $o.CiscoEnabled = $v[0]
    Check "CiscoEnabled='$($v[0])' -> $($v[1])" ((Test-TcCiscoEnabled $o) -eq $v[1])
}
# Nur-Lesen-Modus: Standard aus, nur ausdruecklich ein
foreach ($v in @(@($true, 'true'), @('true', 'true'), @($false, 'false'), @($null, 'false'))) {
    $o = $noCisco.PSObject.Copy(); $o | Add-Member -NotePropertyName ReadOnlyMode -NotePropertyValue $v[0] -Force
    Check "ReadOnlyMode='$($v[0])' -> TC_READONLY=$($v[1])" ((New-TcConfText -Cfg $o -BuildId b -XubuntuVersion 1 -UserHash h -AdminHash h) -match "(?m)^TC_READONLY='$($v[1])'`$")
}
foreach ($v in @(@($true, 'true'), @($false, 'false'))) {
    $o = $noCisco.PSObject.Copy(); $o | Add-Member -NotePropertyName LockTerminal -NotePropertyValue $v[0] -Force
    Check "LockTerminal='$($v[0])' -> TC_LOCK_TERMINAL=$($v[1])" ((New-TcConfText -Cfg $o -BuildId b -XubuntuVersion 1 -UserHash h -AdminHash h) -match "(?m)^TC_LOCK_TERMINAL='$($v[1])'`$")
}
Check 'ReadOnlyMode fehlt -> aus' ((New-TcConfText -Cfg $noCisco -BuildId b -XubuntuVersion 1 -UserHash h -AdminHash h) -match "(?m)^TC_READONLY='false'`$")
# Ende-zu-Ende: GUI-Werte -> thinclient.conf (PowerShell) -> Bash -> cisco_plan (wie late.sh)
if (Test-Path $bash) {
    $tmpd = Join-Path $env:TEMP ('tc-conf-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
    New-Item -ItemType Directory -Path (Join-Path $tmpd 'payload\cisco') -Force | Out-Null
    $common = (Join-Path $root 'src\payload\scripts\common.sh').Replace('\', '/')
    $sh = 'export TC_RUN="$1/run" TC_DATA="$1"; . "$2"; . "$3"; cisco_plan "$1/payload/cisco"; printf "%s|%s|%s|%s|%s" "$TC_CISCO_ENABLED" "$TC_VPN_ADDRESS" "$TC_CISCO_FILE" "$TC_CISCO_PROFILE" "$CISCO_ACTION"'
    # Als Datei (PS 5.1 zerlegt Anfuehrungszeichen in Argumenten fuer externe Programme)
    $shFile = Join-Path $tmpd 'check.sh'; Write-TcLfFile -Path $shFile -Text $sh
    $cases = @(
        @{ Name = 'mit Cisco, Dateien auf dem Stick'; Cfg = $good; Copy = $true
           Expect = "true|vpn.firma.de|$(Split-Path -Leaf $pkg)|$(Split-Path -Leaf $prof)|install" },
        @{ Name = 'mit Cisco, Dateien fehlen auf dem Stick'; Cfg = $good; Copy = $false
           Expect = "true|vpn.firma.de|$(Split-Path -Leaf $pkg)|$(Split-Path -Leaf $prof)|missing" },
        @{ Name = 'ohne Cisco (Felder ausgefuellt, aber Haken aus)'; Cfg = $(($x = $good.PSObject.Copy()).CiscoEnabled = $false; $x); Copy = $false
           Expect = 'false||||skip' })
    foreach ($c in $cases) {
        Get-ChildItem (Join-Path $tmpd 'payload\cisco') | Remove-Item
        if ($c.Copy) { Copy-Item $pkg, $prof (Join-Path $tmpd 'payload\cisco') }
        $cf = Join-Path $tmpd 'thinclient.conf'
        Write-TcLfFile -Path $cf -Text ((New-TcConfText -Cfg $c.Cfg -BuildId 'b1' -XubuntuVersion '26.04.1' -UserHash $h -AdminHash $h) + "`n")
        $res = & $bash $shFile.Replace('\', '/') $tmpd.Replace('\', '/') $common $cf.Replace('\', '/')
        Check "thinclient.conf $($c.Name) -> $($c.Expect)" ($res -eq $c.Expect) "erhalten: $res"
        if ($c.Expect -like 'false*') { Check 'thinclient.conf ohne Cisco: keine VPN-Adresse im Text' (-not ((Get-Content $cf -Raw) -match 'vpn\.firma')) }
    }
    Remove-Item $tmpd -Recurse -Force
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
Check 'grub.cfg: autoinstall vor ---' ($g -match 'vmlinuz autoinstall noprompt fsck\.mode=skip consoleblank=0 --- quiet splash')

# 4b. Benutzername mit Umlaut: %TEMP% ist dann ein 8.3-Kurzpfad (C:\Users\GNTER~1\...), an dem
#     Remove-Item scheitert ("Objekt nicht vorhanden"). Das Skript muss Temp-Dateien ueber den
#     langen Pfad anlegen und per .NET loeschen.
$src = Get-Content (Join-Path $root 'Build-ThinClientStick.ps1') -Raw
Check 'Kein Remove-Item auf diskpart-Temp-Dateien' ($src -notmatch 'Remove-Item \$dp')
Check 'Temp-Dateien ueber langen Pfad' (([regex]::Matches($src, 'Join-Path \$env:TEMP')).Count -eq 0)
$kt = Join-Path $env:TEMP "tc-kurztest-$PID"
New-Item -ItemType Directory -Force (Join-Path $kt 'Günter') | Out-Null
$short = (New-Object -ComObject Scripting.FileSystemObject).GetFolder((Join-Path $kt 'Günter')).ShortPath
if ($short -match '~\d') {
    $saveTemp = $env:TEMP; $env:TEMP = $short
    try {
        $dp = Join-Path (Get-Item -LiteralPath $env:TEMP).FullName 'tc-part-test.txt'
        Set-Content -LiteralPath $dp -Encoding ASCII -Value 'rem test'
        [IO.File]::Delete($dp)
        Check 'Kurzpfad-TEMP (Umlaut): anlegen + loeschen' (-not (Test-Path -LiteralPath $dp)) $dp
    } catch { Check 'Kurzpfad-TEMP (Umlaut): anlegen + loeschen' $false $_.Exception.Message }
    finally { $env:TEMP = $saveTemp }
} else { Write-Host 'SKIP Kurzpfad-Test: 8.3-Namen auf diesem Laufwerk abgeschaltet' }
Remove-Item -LiteralPath $kt -Recurse -Force

# 5. Online: neueste LTS + Cache
if ($Online) {
    $rel = Get-TcLatestLts
    Check "Neueste LTS ermittelt: $($rel.Version)" ($rel.Version -match '^\d\d\.04(\.\d+)?$' -and [int]$rel.Version.Substring(0, 2) % 2 -eq 0)
    $iso = Get-TcIso
    Check "ISO aus Cache/Download geprueft: $($iso.Path)" (Test-Path $iso.Path)
}

Write-Host ''
if ($fail) { Write-Host "$fail Test(s) fehlgeschlagen" -ForegroundColor Red; exit 1 } else { Write-Host 'Alle Tests bestanden' -ForegroundColor Green; exit 0 }
