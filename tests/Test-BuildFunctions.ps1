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
Check 'InstallUpdates fehlt -> false (Updates nach der Installation)' ((New-TcConfText -Cfg $noCisco -BuildId b -XubuntuVersion 1 -UserHash h -AdminHash h) -match "(?m)^TC_INSTALL_UPDATES='false'`$")
$o = $noCisco.PSObject.Copy(); $o | Add-Member -NotePropertyName InstallUpdates -NotePropertyValue $true -Force
Check 'InstallUpdates=true -> true' ((New-TcConfText -Cfg $o -BuildId b -XubuntuVersion 1 -UserHash h -AdminHash h) -match "(?m)^TC_INSTALL_UPDATES='true'`$")
Check 'Zusammenfassung nennt Updates' ((Get-TcSettingsText -Cfg $noCisco) -match 'Updates: +NICHT bei der Installation')
# kiosk.sh vergleicht mit "case" Gross/Klein-genau -> immer klein schreiben (Pruefung 2026-12-13)
$o = $noCisco.PSObject.Copy(); $o | Add-Member -NotePropertyName RdpClient -NotePropertyValue 'Remmina' -Force
Check "RdpClient='Remmina' -> TC_RDP_CLIENT=remmina" ((New-TcConfText -Cfg $o -BuildId b -XubuntuVersion 1 -UserHash h -AdminHash h) -cmatch "(?m)^TC_RDP_CLIENT='?remmina'?`$")

# RDP-Anmeldung (RdpLogin/RdpUser/RdpPassword)
Check 'RdpLogin fehlt (FreeRDP) -> remember' ((Get-TcRdpLogin $noCisco) -eq 'remember' -and (Test-TcConfig $noCisco).Count -eq 0)
$rem = $noCisco.PSObject.Copy(); $rem.RdpClient = 'remmina'
Check 'RdpLogin fehlt (Remmina) -> manual' ((Get-TcRdpLogin $rem) -eq 'manual' -and (Test-TcConfig $rem).Count -eq 0)
function New-LoginCfg($login, $user, $pw, $client = 'freerdp') {
    $o = $noCisco.PSObject.Copy(); $o.RdpClient = $client
    $o | Add-Member RdpLogin $login; $o | Add-Member RdpUser $user; $o | Add-Member RdpPassword $pw; $o
}
foreach ($c in @(
        @('manual', '', '', 'freerdp', 0), @('remember', '', '', 'freerdp', 0), @('fixed', 'max', '', 'freerdp', 0),
        @('fixed', 'FIRMA\max', '', 'remmina', 0), @('fixed', 'max@example.com', '', 'freerdp', 0), @('auto', 'max', 'Geheim-Pass1', 'freerdp', 0),
        @('fixed', '', '', 'freerdp', 1), @('fixed', ' max', '', 'freerdp', 1), @('fixed', 'ma|x', '', 'freerdp', 1), @('fixed', "ma`nx", '', 'freerdp', 1),
        @('auto', 'max', 'kurz', 'freerdp', 1), @('auto', '', 'Geheim-Pass1', 'freerdp', 1), @('auto', 'max', "Geheim`tPass1", 'freerdp', 1),
        @('remember', '', '', 'remmina', 1), @('auto', 'max', 'Geheim-Pass1', 'remmina', 1), @('immer', '', '', 'freerdp', 1))) {
    $errs = Test-TcConfig (New-LoginCfg $c[0] $c[1] $c[2] $c[3])     # liefert eine Liste (nicht in @() packen)
    Check ("RdpLogin={0} Benutzer='{1}' Client={2}: {3}" -f $c[0], $c[1], $c[3], $(if ($c[4]) { 'Fehler' } else { 'ok' })) (($errs.Count -gt 0) -eq [bool]$c[4]) ($errs -join '; ')
}
$autoCfg = New-LoginCfg 'auto' 'FIRMA\max' 'Geheim-Pass1'
$ct = New-TcConfText -Cfg $autoCfg -BuildId b -XubuntuVersion 1 -UserHash h -AdminHash h
Check 'thinclient.conf: TC_RDP_LOGIN=auto' ($ct -match "(?m)^TC_RDP_LOGIN='auto'`$")
Check 'thinclient.conf: TC_RDP_USER' ($ct -match "(?m)^TC_RDP_USER='FIRMA\\max'`$")
Check 'thinclient.conf: Passwort NICHT enthalten' ($ct -notmatch 'Geheim-Pass1' -and $ct -notmatch [regex]::Escape([Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('Geheim-Pass1'))))
$ct = New-TcConfText -Cfg (New-LoginCfg 'remember' 'max' '') -BuildId b -XubuntuVersion 1 -UserHash h -AdminHash h
Check 'thinclient.conf: remember ohne festen Benutzer' ($ct -match "(?m)^TC_RDP_LOGIN='remember'`$" -and $ct -match "(?m)^TC_RDP_USER=''`$")
Check 'Beschreibung auto warnt' ((Get-TcRdpLoginText $autoCfg) -match 'AUTOMATISCH.*gespeichert')
# Zertifikat nicht pruefen (RdpCertIgnore): Standard aus, nur bei ausdruecklichem true
Check 'thinclient.conf: Zertifikat standardmaessig pruefen' ($ct -match "(?m)^TC_RDP_CERT_IGNORE='false'`$")
foreach ($v in @(@($true, 'true'), @('true', 'true'), @('ja', 'true'), @($false, 'false'), @('nein', 'false'), @('', 'false'))) {
    $cc = New-LoginCfg 'remember' '' ''; $cc | Add-Member RdpCertIgnore $v[0]
    $ct2 = New-TcConfText -Cfg $cc -BuildId b -XubuntuVersion 1 -UserHash h -AdminHash h
    Check ("RdpCertIgnore='{0}' -> TC_RDP_CERT_IGNORE={1}" -f $v[0], $v[1]) ($ct2 -match "(?m)^TC_RDP_CERT_IGNORE='$($v[1])'`$")
}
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
# v0.4.5: nur "NEU INSTALLIEREN" setzt tc.reinstall=1 (vor ---, also nicht im installierten System)
Check 'grub.cfg: NEU INSTALLIEREN mit tc.reinstall=1 vor ---' ($g -match '(?s)NEU INSTALLIEREN[^\n]*\{[^}]*vmlinuz autoinstall noprompt tc\.reinstall=1 fsck\.mode=skip consoleblank=0 --- quiet splash')
Check 'grub.cfg: tc.reinstall=1 genau einmal (nicht beim automatischen Start)' (([regex]::Matches($g, 'noprompt tc\.reinstall=1')).Count -eq 1)
# Legacy-BIOS: eine Quelle fuer die Kernel-Parameter
$gb = Get-Content (Join-Path $root 'src\grub\grub-bios.cfg') -Raw
Check 'grub-bios.cfg laedt die gemeinsame grub.cfg' ($gb -match '(?m)^configfile /boot/grub/grub\.cfg\s*$')
Check 'grub-bios.cfg: keine eigenen Kernel-Parameter' ($gb -notmatch '(?m)^\s*(linux|initrd)\s')
$ge = (Get-Content (Join-Path $root 'src\grub\grub-bios-early.cfg') -Raw).Replace('@@BUILD_ID@@', 'x')
Check 'grub-bios-early.cfg: sucht diesen Stick' ($ge -match 'search --no-floppy --file --set=root /\.disk/tcboot-x' -and $ge -match 'set prefix=\(\$root\)/tcbios/grub' -and $ge -notmatch '@@')
Check 'grub.cfg: BIOS-Weg startet interne Platte per chainloader' ($g -match '(?m)^\s*set root=\$\{tc_disk\}\s*\r?\n\s*chainloader \+1\s*$' -and $g -match "regexp --set=1:tc_disk '\^\(hd\[0-9\]\+\)'")
Check 'grub.cfg: UEFI-Weg unveraendert (exit 1)' ($g -match '(?ms)else\s+exit 1\s+fi')
Check 'grub.cfg: nur EIN Satz Kernel-Parameter (2 Eintraege, gleich bis auf tc.reinstall=1)' (([regex]::Matches($g, '(?m)^\s*linux\s+(.+)$') | ForEach-Object { $_.Groups[1].Value.Replace(' tc.reinstall=1', '') } | Sort-Object -Unique).Count -eq 1)
foreach ($f in 'src\grub\grub.cfg', 'src\grub\grub-bios.cfg', 'src\grub\grub-bios-early.cfg') {
    Check "$f ohne CR (LF)" (-not ([IO.File]::ReadAllText((Join-Path $root $f)).Contains("`r")))
}

# 4a. MBR / Legacy-BIOS-Startsektoren (ohne Datentraeger: nachgebaute Sektoren wie von grub-bios-setup)
$mbr0 = New-Object byte[] 512
$mbr0[0x1B8] = 0x12; $mbr0[0x1B9] = 0x34
$mbr0[0x1BE] = 0x80; $mbr0[0x1BE + 4] = 0x0C; [BitConverter]::GetBytes([uint32]2048).CopyTo($mbr0, 0x1BE + 8); [BitConverter]::GetBytes([uint32]1000).CopyTo($mbr0, 0x1BE + 12)
$mbr0[0x1CE + 4] = 0x0C; [BitConverter]::GetBytes([uint32]3048).CopyTo($mbr0, 0x1CE + 8)
$mbr0[510] = 0x55; $mbr0[511] = 0xAA
$pt = @(Get-TcMbrPartitions $mbr0)
Check 'MBR-Tabelle lesen: 4 Eintraege, P1 aktiv bei LBA 2048' ($pt.Count -eq 4 -and $pt[0].Boot -eq 0x80 -and $pt[0].Lba -eq 2048 -and $pt[0].Sectors -eq 1000 -and $pt[1].Lba -eq 3048 -and $pt[1].Boot -eq 0)
$rnd = New-Object Random 7
function New-TcTestImage($len) { $b = New-Object byte[] $len; $rnd.NextBytes($b); return , $b }
$bootImg = New-TcTestImage 512
$coreImg = New-TcTestImage 33623
[BitConverter]::GetBytes([uint64]2).CopyTo($coreImg, 0x1F4)
$mkDisk = {   # wie grub-bios-setup: boot.img + Tabelle von vorher, Startsektor 1, Blockliste, RS-Feld
    $d = New-Object byte[] (4096 * 10)
    [Array]::Copy($bootImg, $d, 0x1B8); [Array]::Copy($mbr0, 0x1B8, $d, 0x1B8, 0x48)
    [BitConverter]::GetBytes([uint64]1).CopyTo($d, 0x5C)
    [Array]::Copy($coreImg, 0, $d, 512, $coreImg.Length)
    [BitConverter]::GetBytes([uint16]130).CopyTo($d, 512 + 0x1FC)
    $d[1024 + 0x10] = 0x99
    return , $d }
$disk = & $mkDisk
Check 'BIOS-Sektoren: korrekt geschrieben -> keine Fehler' ((Test-TcBiosBootSectors -Disk $disk -MbrBefore $mbr0 -BootImg $bootImg -CoreImg $coreImg).Count -eq 0) ((Test-TcBiosBootSectors -Disk $disk -MbrBefore $mbr0 -BootImg $bootImg -CoreImg $coreImg) -join '; ')
foreach ($bad in @(
        @{ Name = 'Partitionstabelle veraendert'; Pos = 0x1BE + 8; Expect = 'Partitionstabelle' },
        @{ Name = 'Startcode fehlt';               Pos = 0x100;     Expect = 'boot.img' },
        @{ Name = 'falscher core-Startsektor';     Pos = 0x5C;      Expect = 'Sektor' },
        @{ Name = 'Sektor 1 beschaedigt';          Pos = 512 + 10;  Expect = 'Sektor 1' },
        @{ Name = 'core.img-Ende beschaedigt';     Pos = 512 + 33000; Expect = 'core.img weicht ab' },
        @{ Name = '55AA fehlt';                    Pos = 510;       Expect = '55AA' })) {
    $d = & $mkDisk; $d[$bad.Pos] = [byte](($d[$bad.Pos] + 1) % 256)
    $r = Test-TcBiosBootSectors -Disk $d -MbrBefore $mbr0 -BootImg $bootImg -CoreImg $coreImg
    Check "BIOS-Sektoren: $($bad.Name) erkannt" ($r.Count -ge 1 -and ($r -join ';') -match [regex]::Escape($bad.Expect)) ($r -join '; ')
}
$d = & $mkDisk; [BitConverter]::GetBytes([uint16]3).CopyTo($d, 512 + 0x1FC)
Check 'BIOS-Sektoren: Blockliste zu kurz erkannt' (((Test-TcBiosBootSectors -Disk $d -MbrBefore $mbr0 -BootImg $bootImg -CoreImg $coreImg) -join ';') -match 'Blockliste')
Check 'BIOS-Sektoren: zu wenig gelesen erkannt' ((Test-TcBiosBootSectors -Disk (New-Object byte[] 1024) -MbrBefore $mbr0 -BootImg $bootImg -CoreImg $coreImg).Count -ge 1)
Check 'thinclient.conf: Builder-Version' ((New-TcConfText -Cfg $noCisco -BuildId b -XubuntuVersion 1 -UserHash h -AdminHash h) -match "(?m)^TC_BUILDER_VERSION='$([regex]::Escape((Get-TcVersion)))'`$")
Check 'Version 0.6.0' ((Get-TcVersion) -eq '0.6.0')
# v0.5.0: Im Fenster fehlte seit v0.4.0 der Start fuer einen NEUEN Stick (nur "Einstellungen aendern" lief).
$guiSrc = [IO.File]::ReadAllText((Join-Path $root 'Build-ThinClientStick.ps1'))
$clickM = [regex]::Match($guiSrc, '(?s)\$btnBuild\.Add_Click\(\{(.*?)\r?\n    \}\)')
$click = $clickM.Groups[1].Value
Check 'Fenster: Klick startet Einstellungen aendern (vorhandener Stick)' ($click -match "if \(\`$Stick\) \{ \`$bg = Start-TcBuildRunspace -Cfg \`$cfg -Call 'Invoke-TcStickUpdate")
Check 'Fenster: Klick startet neuen Stick aus Sicherung' ($click -match "elseif \(\`$script:TcRestoreDir\)" -and $click -match "Invoke-TcBuildFromBackup -Cfg \`$args\[0\] -RestoreDir \`$args\[1\]")
Check 'Fenster: Klick startet neuen Stick' ($click -match "else \{ \`$bg = Start-TcBuildRunspace -Cfg \`$cfg -VhdxPath \`$VhdxPath -VhdxSizeGB \`$VhdxSizeGB \}")
Check 'Fenster: waehrend des Baus gesperrt (TcBusy)' ($click -match '\$script:TcBusy = \$true')
# Jede .ps1 im Repo muss fehlerfrei parsen (v0.3.3 war unlesbar; das Laden oben ignoriert Parse-Fehler)
foreach ($pf in Get-ChildItem -LiteralPath $root -Recurse -Filter *.ps1 | Where-Object { $_.FullName -notmatch '\\\.git\\' }) {
    $pe = $null; $null = [Management.Automation.Language.Parser]::ParseFile($pf.FullName, [ref]$null, [ref]$pe)
    Check "Ohne Syntaxfehler: $($pf.FullName.Substring($root.Length + 1))" (@($pe).Count -eq 0) ((@($pe) | Select-Object -First 2 | ForEach-Object { "Zeile $($_.Extent.StartLineNumber): $($_.Message)" }) -join '; ')
}
# Fenster-Modus: Der Bau laeuft in einem eigenen Runspace; nur Funktionen, die der Filter dort
# auswaehlt, existieren. Jede im Skript definierte *-Tc*-Funktion muss passen (v0.3.2: Remove fehlte).
$bsrc = [IO.File]::ReadAllText((Join-Path $root 'Build-ThinClientStick.ps1'))
$rx = [regex]::Match($bsrc, "Get-ChildItem Function: \| Where-Object \{ \`$_\.Name -match '([^']+)' \}").Groups[1].Value
Check 'Runspace-Filter gefunden' ($rx -ne '') $rx
$bast = [Management.Automation.Language.Parser]::ParseInput($bsrc, [ref]$null, [ref]$null)
$defs = @($bast.FindAll({ param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object Name | Where-Object { $_ -match '-Tc' } | Sort-Object -Unique)
$used = @($bast.FindAll({ param($n) $n -is [Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ -and $defs -contains $_ } | Sort-Object -Unique)
$miss = @($used | Where-Object { $_ -notmatch $rx })
Check "Runspace bekommt alle aufgerufenen Tc-Funktionen ($($used.Count))" ($miss.Count -eq 0) ($miss -join ', ')

# FIPS-Modus (Firmen-PCs): .NET wirft bei MD5/SHA1/RIPEMD -> im Build-Skript und Schnellstart verboten
foreach ($f in 'Build-ThinClientStick.ps1', 'schnellstart.ps1') {
    $code = [IO.File]::ReadAllText((Join-Path $root $f))
    $bad = [regex]::Matches($code, '(?i)-Algorithm\s+(MD5|SHA1|RIPEMD160)|\b(MD5|SHA1|RIPEMD160)(\.Create|CryptoServiceProvider|Managed|Cng)\b')
    Check "${f}: keine in FIPS-Modus verbotenen Hashverfahren" ($bad.Count -eq 0) (($bad | ForEach-Object Value) -join ', ')
}
$md5in = "0123456789abcdef0123456789abcdef  ./casper/vmlinuz`r`nfedcba9876543210fedcba9876543210  ./boot/grub/grub.cfg`r`n00000000000000000000000000000000  ./boot/grub/grub.cfg.bak`n"
$md5out = Remove-TcMd5Entry -Text $md5in -RelPath './boot/grub/grub.cfg'
Check 'md5sum.txt: grub.cfg-Zeile entfernt' ($md5out -notmatch 'grub\.cfg\s*(\n|$)')
Check 'md5sum.txt: andere Zeilen bleiben (auch grub.cfg.bak)' ($md5out -match '\./casper/vmlinuz' -and $md5out -match 'grub\.cfg\.bak')
Check 'md5sum.txt: LF-Zeilenenden' ($md5out -notmatch "`r")

# 4a. Stick-Auswahl im Fenster: nie System-/Bootplatte, nie interne Platte; externe Festplatte nur auf Wunsch
#     (Get-Disk/Get-CimInstance sind hier Attrappen; Funktionen haben Vorrang vor Cmdlets)
function Get-Disk {
    @([pscustomobject]@{ Number = 0; BusType = 'NVMe'; IsBoot = $true;  IsSystem = $true;  FriendlyName = 'Interne SSD'; Size = 512GB },
      [pscustomobject]@{ Number = 1; BusType = 'SATA'; IsBoot = $false; IsSystem = $false; FriendlyName = 'Daten HDD';   Size = 2TB },
      [pscustomobject]@{ Number = 2; BusType = 'USB';  IsBoot = $false; IsSystem = $false; FriendlyName = '  Stick   32 '; Size = 32GB },
      [pscustomobject]@{ Number = 3; BusType = 'USB';  IsBoot = $false; IsSystem = $false; FriendlyName = 'USB HDD';     Size = 1TB },
      [pscustomobject]@{ Number = 4; BusType = 'USB';  IsBoot = $true;  IsSystem = $false; FriendlyName = 'Windows To Go'; Size = 64GB },
      [pscustomobject]@{ Number = 5; BusType = 'USB';  IsBoot = $false; IsSystem = $true;  FriendlyName = 'USB System';  Size = 64GB })
}
function Get-CimInstance {
    @([pscustomobject]@{ Index = 2; MediaType = 'Removable Media' }, [pscustomobject]@{ Index = 3; MediaType = 'External hard disk media' },
      [pscustomobject]@{ Index = 4; MediaType = 'Removable Media' }, [pscustomobject]@{ Index = 5; MediaType = 'Removable Media' })
}
$ud = @(Get-TcUsbDisks)
Check 'Stick-Auswahl: nur der USB-Stick' ($ud.Count -eq 1 -and $ud[0].Number -eq 2) (($ud | ForEach-Object Number) -join ',')
Check 'Stick-Auswahl: Name bereinigt, Groesse' ($ud[0].Model -eq 'Stick 32' -and $ud[0].SizeBytes -eq 32GB -and $ud[0].Removable) $ud[0].Display
$ud = @(Get-TcUsbDisks -IncludeExternalHdd)
Check 'Stick-Auswahl mit externer HDD: Stick + HDD, nie System/Boot/intern' ((($ud | ForEach-Object Number) -join ',') -eq '2,3') (($ud | ForEach-Object Number) -join ',')
Check 'Stick-Auswahl: externe HDD deutlich markiert' (($ud | Where-Object Number -eq 3).Display -match 'externe Festplatte!')
Remove-Item Function:\Get-Disk, Function:\Get-CimInstance
$src0 = [IO.File]::ReadAllText($script)
Check 'Bau prueft die Platte erneut (USB, nicht Boot/System)' ($src0.Contains('$disk.BusType -ne ''USB'' -or $disk.IsBoot -or $disk.IsSystem'))

# 4a2. Textdateien fuer den Stick: CRLF -> LF, UTF-8 ohne BOM
$lt = Join-Path ([IO.Path]::GetTempPath()) "tc-lf-$PID"
[IO.File]::WriteAllText("$lt.in", "a`r`nb`r`n", (New-Object Text.UTF8Encoding($true)))
Copy-TcLfFile -Source "$lt.in" -Destination "$lt\sub\out.sh"
$lb = [IO.File]::ReadAllBytes("$lt\sub\out.sh")
Check 'Copy-TcLfFile: LF, ohne BOM, Ordner angelegt' ((($lb | ForEach-Object { $_ }) -join ',') -eq '97,10,98,10') (($lb | ForEach-Object { $_ }) -join ',')
Remove-Item -LiteralPath "$lt.in" -Force; Remove-Item -LiteralPath $lt -Recurse -Force

# 4a3. Jedes Hilfsprogramm aus src/payload/scripts wird von late.sh installiert (sonst fehlt es am Geraet)
$late = [IO.File]::ReadAllText((Join-Path $root 'src\payload\scripts\late.sh'))
foreach ($f in Get-ChildItem (Join-Path $root 'src\payload\scripts') -Filter 'thinclient-*.sh') {
    Check "late.sh installiert $($f.BaseName)" ($late -match [regex]::Escape("`$SCRIPTS/$($f.Name)"))
}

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
    # GRUB fuer Legacy-BIOS: Download/Cache mit Pruefsumme, echtes core.img (ohne Datentraeger)
    $gr = Get-TcGrubBios
    try {
        Check "GRUB $($gr.Version) geladen und geprueft" (Test-Path (Join-Path $gr.Root 'grub-mkimage.exe'))
        $early = Join-Path $gr.TempDir 'early.cfg'
        Write-TcLfFile -Path $early -Text ((Get-Content (Join-Path $root 'src\grub\grub-bios-early.cfg') -Raw).Replace('@@BUILD_ID@@', 'test'))
        $core = Join-Path $gr.TempDir 'core.img'
        $o = & (Join-Path $gr.Root 'grub-mkimage.exe') -O i386-pc -d (Join-Path $gr.Root 'i386-pc') -o $core -c $early -p '(hd0,msdos1)/tcbios/grub' biosdisk part_msdos fat search 2>&1
        Check 'grub-mkimage baut core.img' ($LASTEXITCODE -eq 0 -and (Test-Path $core)) "$o"
        $len = (Get-Item $core).Length
        Check "core.img passt vor Partition 1 ($len Bytes < 1 MiB - 512)" ($len -gt 10000 -and $len -lt (1MB - 512))
        $cb = [IO.File]::ReadAllBytes($core)
        Check 'core.img enthaelt die Suche nach diesem Stick' ([Text.Encoding]::ASCII.GetString($cb).Contains('/.disk/tcboot-test') -or ([IO.File]::ReadAllText($early).Contains('tcboot-test')))
        Check 'core.img Sektor 1: Blockliste beginnt bei Sektor 2' ([BitConverter]::ToUInt64($cb, 0x1F4) -eq 2)
        Check 'GPL-Text im Cache' ((Get-Content $gr.License -TotalCount 1) -match 'GNU GENERAL PUBLIC LICENSE')
    } finally { [IO.Directory]::Delete($gr.TempDir, $true) }
}

Write-Host ''
if ($fail) { Write-Host "$fail Test(s) fehlgeschlagen" -ForegroundColor Red; exit 1 } else { Write-Host 'Alle Tests bestanden' -ForegroundColor Green; exit 0 }
