<#
.SYNOPSIS
    Tests fuer "Stick verwalten" (v0.4.0) ohne Adminrechte und ohne Stick: Einstellungen lesen,
    Stick-Dateien schreiben (in Temp-Ordner), Sicherung (Verschluesselung, Manipulation, Pfadschutz),
    Wiederherstellen, Update-Pruefung (GitHub nachgebildet), Hintergrund-Runspace, Startdatei.
    Einbinden der Boot-Partition und Neubau prueft der VM-Test.
    Aufruf:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-StickVerwalten.ps1
#>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$script = Join-Path $root 'Build-ThinClientStick.ps1'
$ast = [Management.Automation.Language.Parser]::ParseFile($script, [ref]$null, [ref]$null)
$typeBlock = $ast.EndBlock.Statements | Where-Object { $_.Extent.Text -match "^if \(-not \('TcSha512Crypt'" }
. ([scriptblock]::Create($typeBlock.Extent.Text))
foreach ($fn in $ast.FindAll({ $args[0] -is [Management.Automation.Language.FunctionDefinitionAst] -and $args[0].Name -match '-Tc' }, $false)) {
    . ([scriptblock]::Create($fn.Extent.Text))
}
$script:TcRoot = $root; $script:TcSync = $null; $script:TcLogFile = $null
$script:TcCacheDir = Join-Path $env:TEMP 'tc-test-cache'; $script:TcLogDir = Join-Path $env:TEMP 'tc-test-logs'
$VhdxPath = $null

$fail = 0
function Check($name, [bool]$cond, $detail = '') {
    if ($cond) { Write-Host "OK   $name" -ForegroundColor Green } else { Write-Host "FAIL $name $detail" -ForegroundColor Red; $script:fail++ }
}
function Throws([scriptblock]$sb, [string]$like = '*') {
    try { & $sb; return $false } catch { return ($_.Exception.Message -like $like) }
}
$work = Join-Path $env:TEMP ('tc-verwalten-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $work -Force | Out-Null
$h1 = New-TcPasswordHash 'Admin-Test-123'; $h2 = New-TcPasswordHash 'User-Test-1234'

function New-Cfg([hashtable]$o) {
    $c = [ordered]@{ DiskNumber = 7; DiskSizeBytes = $null; RdpServer = 'firmen-pc.local'; RdpDomain = 'FIRMA'; RdpClient = 'freerdp'
        RdpLogin = 'remember'; RdpUser = ''; RdpPassword = ''; RdpPasswordB64 = ''; RdpCertIgnore = $false
        AdminPassword = $null; UserPassword = $null; AdminPasswordHash = $h1; UserPasswordHash = $h2
        CiscoEnabled = $false; VpnAddress = ''; CiscoPackage = ''; CiscoProfile = ''
        ProtectInstalled = $true; LockTerminal = $true; ReadOnlyMode = $false; InstallUpdates = $false }
    foreach ($k in $o.Keys) { $c[$k] = $o[$k] }
    [pscustomobject]$c
}

try {
    # --- 1. Laufwerkspfade ---------------------------------------------------------------
    Check 'DataRoot: E: / E:\ / e:\. -> E:\' ((ConvertTo-TcDataRoot 'E:') -eq 'E:\' -and (ConvertTo-TcDataRoot 'E:\') -eq 'E:\' -and (ConvertTo-TcDataRoot 'e:\.') -eq 'E:\')
    Check 'DataRoot: Ordner -> voller Pfad mit \' ((ConvertTo-TcDataRoot $work) -eq ($work.TrimEnd('\') + '\'))
    Check 'Versionen: 26.04 < 26.04.1, v0.4.0 > 0.3.9, Unsinn = 0.0.0' ((ConvertTo-TcVersion '26.04') -lt (ConvertTo-TcVersion '26.04.1') -and (ConvertTo-TcVersion 'v0.4.0') -gt (ConvertTo-TcVersion '0.3.9') -and (ConvertTo-TcVersion 'xyz') -eq [version]'0.0.0')

    # --- 2. thinclient.conf -> Einstellungen (Hin und zurueck) -----------------------------
    $cases = @(
        @{ Name = 'Standard'; Cfg = (New-Cfg @{}) },
        @{ Name = 'Remmina, fest, Nur-Lesen, Schutz aus'; Cfg = (New-Cfg @{ RdpClient = 'remmina'; RdpLogin = 'fixed'; RdpUser = "FIRMA\O'Brien"; ReadOnlyMode = $true; ProtectInstalled = $false; LockTerminal = $false; InstallUpdates = $true }) },
        @{ Name = 'Auto-Anmeldung, Zertifikat aus'; Cfg = (New-Cfg @{ RdpLogin = 'auto'; RdpUser = 'max@example.com'; RdpCertIgnore = $true }) },
        @{ Name = 'Cisco'; Cfg = (New-Cfg @{ CiscoEnabled = $true; VpnAddress = 'vpn.example.com/gruppe'; CiscoPackage = 'C:\x\cisco-secure-client-linux64-5.1.tar.gz'; CiscoProfile = 'C:\x\profil.xml' }) }
    )
    foreach ($c in $cases) {
        $txt = New-TcConfText -Cfg $c.Cfg -BuildId '20261217-101010-abcdef' -XubuntuVersion '26.04' -UserHash $h2 -AdminHash $h1
        $s = Read-TcStickSettings -DataRoot $work -ConfText $txt -RdpB64 'QUJD'
        $same = $true; $diff = @()
        foreach ($k in 'RdpServer', 'RdpDomain', 'RdpClient', 'RdpLogin', 'RdpCertIgnore', 'ProtectInstalled', 'LockTerminal', 'ReadOnlyMode', 'InstallUpdates', 'CiscoEnabled') {
            if ([string]$s.$k -ne [string]$c.Cfg.$k) { $same = $false; $diff += "$k=$($s.$k)/$($c.Cfg.$k)" }
        }
        if ((Get-TcRdpLogin $c.Cfg) -in 'fixed', 'auto' -and $s.RdpUser -ne $c.Cfg.RdpUser) { $same = $false; $diff += 'RdpUser' }
        if ($s.AdminPasswordHash -ne $h1 -or $s.UserPasswordHash -ne $h2) { $same = $false; $diff += 'Hash' }
        if ($c.Cfg.CiscoEnabled -and ($s.CiscoPackage -ne (Join-Path $work 'payload\cisco\cisco-secure-client-linux64-5.1.tar.gz') -or $s.VpnAddress -ne $c.Cfg.VpnAddress)) { $same = $false; $diff += 'Cisco' }
        if ($s.BuildId -ne '20261217-101010-abcdef' -or $s.XubuntuVersion -ne '26.04' -or $s.BuilderVersion -ne (Get-TcVersion) -or $s.RdpPasswordB64 -ne 'QUJD') { $same = $false; $diff += 'Meta' }
        Check "Einstellungen hin und zurueck: $($c.Name)" $same ($diff -join ', ')
        Check "Einstellungen gueltig: $($c.Name)" ((Test-TcConfig (New-Cfg @{ RdpClient = $s.RdpClient; RdpLogin = $s.RdpLogin; RdpUser = $s.RdpUser; RdpPasswordB64 = 'QUJD' })).Count -eq 0)
    }
    $old = "TC_BUILD_ID='20261201-000000-aaaaaa'`nTC_BUILDER_VERSION='0.3.2'`nTC_XUBUNTU_VERSION='26.04'`nTC_RDP_SERVER='192.0.2.5'`nTC_RDP_CLIENT='remmina'`nTC_USER_HASH='$h2'`nTC_ADMIN_HASH='$h1'`nTC_PROTECT_INSTALLED='0'`n"
    $s = Read-TcStickSettings -DataRoot $work -ConfText $old -RdpB64 ''
    Check 'Alte thinclient.conf: Standardwerte (Remmina -> manual, Terminal gesperrt, Zertifikat pruefen, Schutz aus, Updates bei der Installation wie frueher)' ($s.RdpLogin -eq 'manual' -and $s.LockTerminal -and -not $s.RdpCertIgnore -and -not $s.ProtectInstalled -and -not $s.CiscoEnabled -and -not $s.ReadOnlyMode -and $s.InstallUpdates)
    Check 'Unvollstaendige thinclient.conf wird abgelehnt' (Throws { Read-TcStickSettings -DataRoot $work -ConfText "TC_RDP_SERVER='x'" -RdpB64 '' } '*unvollstaendig*')
    Check 'Kein Stick -> klare Meldung' (Throws { Read-TcStickSettings -DataRoot $work } '*Keine Stick-Konfiguration*')

    # --- 3. Passwoerter: behalten oder neu ------------------------------------------------
    $c = New-Cfg @{}; $r = Get-TcCfgHashes $c
    Check 'Leere Passwortfelder -> bisherige Hashes' ($r.Admin -eq $h1 -and $r.User -eq $h2 -and $null -eq $r.RdpB64)
    $c = New-Cfg @{ AdminPassword = 'Neu-Admin-999' }; $r = Get-TcCfgHashes $c
    Check 'Neues admin-Passwort -> neuer Hash, user bleibt, Klartext geleert' ($r.Admin -ne $h1 -and [TcSha512Crypt]::Crypt('Neu-Admin-999', $r.Admin) -eq $r.Admin -and $r.User -eq $h2 -and $null -eq $c.AdminPassword)
    $c = New-Cfg @{ RdpLogin = 'auto'; RdpUser = 'max'; RdpPasswordB64 = 'QUJD' }; $r = Get-TcCfgHashes $c
    Check 'Auto-Anmeldung ohne neues Passwort -> bisheriges Base64' ($r.RdpB64 -eq 'QUJD')
    $c = New-Cfg @{ RdpLogin = 'auto'; RdpUser = 'max'; RdpPassword = 'Neu-Win-123'; RdpPasswordB64 = 'QUJD' }; $r = Get-TcCfgHashes $c
    Check 'Auto-Anmeldung mit neuem Passwort -> neues Base64, Klartext geleert' ($r.RdpB64 -eq [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('Neu-Win-123')) -and $null -eq $c.RdpPassword)
    Check 'Auto-Anmeldung ohne jedes Passwort -> Fehler' (Throws { Get-TcCfgHashes (New-Cfg @{ RdpLogin = 'auto'; RdpUser = 'max' }) } '*Passwort fehlt*')
    Check 'Test-TcConfig: Auto ohne Passwort und ohne bisheriges -> Meldung' ((Test-TcConfig (New-Cfg @{ RdpLogin = 'auto'; RdpUser = 'max' })).Count -eq 1)
    Check 'Test-TcConfig: Auto mit kurzem neuem Passwort -> Meldung, auch wenn bisheriges da' ((Test-TcConfig (New-Cfg @{ RdpLogin = 'auto'; RdpUser = 'max'; RdpPassword = 'kurz'; RdpPasswordB64 = 'QUJD' })).Count -eq 1)
    Check 'Ungueltiger Hash wird abgelehnt' (Throws { Get-TcCfgHashes (New-Cfg @{ AdminPasswordHash = 'kaputt' }) } '*Ungueltiger*')

    # --- 3b. Mehrere RDP-Verbindungen (ab v0.4.1) -------------------------------------------
    $x2 = [pscustomobject]@{ RdpName = 'Lager Halle 3'; RdpServer = '192.0.2.20:3390'; RdpDomain = 'LAGER'; RdpLogin = 'auto'; RdpUser = 'LAGER\max2'; RdpPassword = 'Lager-Win-77'; RdpPasswordB64 = ''; RdpCertIgnore = $true }
    $x3 = [pscustomobject]@{ RdpName = ''; RdpServer = '192.0.2.30'; RdpDomain = ''; RdpLogin = 'remember'; RdpUser = 'wird-nicht-gespeichert'; RdpPassword = ''; RdpPasswordB64 = ''; RdpCertIgnore = $false }
    $c = New-Cfg @{ RdpName = 'Buero'; RdpExtra = @($x2, $x3) }
    Check 'Mehrere: gueltig' ((Test-TcConfig $c).Count -eq 0) ((Test-TcConfig $c) -join '; ')
    $txt = New-TcConfText -Cfg $c -BuildId 'b' -XubuntuVersion '26.04' -UserHash $h2 -AdminHash $h1
    Check 'Mehrere: conf mit Name 1 und Anzahl 3' ($txt -match "(?m)^TC_RDP_NAME='Buero'$" -and $txt -match "(?m)^TC_RDP_COUNT='3'$")
    Check 'Mehrere: conf Verbindung 2' ($txt -match "(?m)^TC_RDP2_NAME='Lager Halle 3'$" -and $txt -match "(?m)^TC_RDP2_SERVER='192\.0\.2\.20:3390'$" -and $txt -match "(?m)^TC_RDP2_USER='LAGER\\max2'$" -and $txt -match "(?m)^TC_RDP2_CERT_IGNORE='true'$")
    Check 'Mehrere: conf Verbindung 3 ohne Benutzer (remember)' ($txt -match "(?m)^TC_RDP3_USER=''$" -and $txt -match "(?m)^TC_RDP3_LOGIN='remember'$")
    Check 'Mehrere: kein Passwort in der conf' (-not $txt.Contains('Lager-Win-77'))
    Check 'Eine Verbindung: Anzahl 1, keine TC_RDP2-Zeilen' ((New-TcConfText -Cfg (New-Cfg @{}) -BuildId 'b' -XubuntuVersion '1' -UserHash $h2 -AdminHash $h1) -match "(?m)^TC_RDP_COUNT='1'$" -and (New-TcConfText -Cfg (New-Cfg @{}) -BuildId 'b' -XubuntuVersion '1' -UserHash $h2 -AdminHash $h1) -notmatch 'TC_RDP2_')
    $r = Get-TcCfgHashes $c
    Check 'Mehrere: Passwort 2 -> Base64 am Objekt, Klartext geleert' ($x2.RdpPasswordB64 -eq [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('Lager-Win-77')) -and $null -eq $x2.RdpPassword)
    Check 'Mehrere: Verbindung 3 ohne Base64' ($x3.RdpPasswordB64 -eq '')
    $s = Read-TcStickSettings -DataRoot $work -ConfText $txt -RdpB64 '' -ExtraB64 @{ 2 = $x2.RdpPasswordB64 }
    $e = @(Get-TcRdpExtra $s)
    Check 'Mehrere: hin und zurueck (Name 1, Anzahl)' ($s.RdpName -eq 'Buero' -and $e.Count -eq 2)
    Check 'Mehrere: hin und zurueck (Verbindung 2)' ($e[0].RdpName -eq 'Lager Halle 3' -and $e[0].RdpServer -eq '192.0.2.20:3390' -and $e[0].RdpDomain -eq 'LAGER' -and $e[0].RdpLogin -eq 'auto' -and $e[0].RdpUser -eq 'LAGER\max2' -and $e[0].RdpCertIgnore -eq $true -and $e[0].RdpPasswordB64 -eq $x2.RdpPasswordB64)
    Check 'Mehrere: hin und zurueck (Verbindung 3)' ($e[1].RdpServer -eq '192.0.2.30' -and $e[1].RdpLogin -eq 'remember' -and $e[1].RdpPasswordB64 -eq '' -and -not $e[1].RdpCertIgnore)
    Check 'Mehrere: gelesene Einstellungen wieder gueltig' ((Test-TcConfig (New-Cfg @{ RdpName = $s.RdpName; RdpExtra = $s.RdpExtra })).Count -eq 0)
    $md = Join-Path $work 'multi'; New-Item -ItemType Directory -Path (Join-Path $md 'autoinstall') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $md 'autoinstall\thinclient.conf'), $txt); [IO.File]::WriteAllText((Join-Path $md 'autoinstall\rdp-autologin-2'), "QUJD`n")
    Check 'Mehrere: vom Stick gelesen (rdp-autologin-2)' ((@(Get-TcRdpExtra (Read-TcStickSettings $md)))[0].RdpPasswordB64 -eq 'QUJD')
    Check 'Mehrere: Zusammenfassung nennt 3 Verbindungen und Verbindung 2' ((Get-TcSettingsText $c) -match 'Verbindungen:  3' -and (Get-TcSettingsText $c) -match '2 Lager Halle 3: 192\.0\.2\.20:3390')
    Check 'Eine Verbindung: Zusammenfassung ohne Zeile Verbindungen' ((Get-TcSettingsText (New-Cfg @{})) -notmatch 'Verbindungen:')

    # --- 3c. Fernwartung (VNC, ab v0.4.3): Standard an, mit Zustimmung; alles umschaltbar ---------
    $vt = { param($o) New-TcConfText -Cfg (New-Cfg $o) -BuildId 'b' -XubuntuVersion '26.04' -UserHash $h2 -AdminHash $h1 }
    $v0 = & $vt @{}
    Check 'VNC: ohne Angabe an, mit Zustimmung (conf)' ($v0 -match "(?m)^TC_VNC='true'$" -and $v0 -match "(?m)^TC_VNC_CONSENT='true'$")
    $v1 = & $vt @{ VncEnabled = $false; VncConsent = $false }
    Check 'VNC: aus und ohne Zustimmung (conf)' ($v1 -match "(?m)^TC_VNC='false'$" -and $v1 -match "(?m)^TC_VNC_CONSENT='false'$")
    Check 'VNC: Text "false" aus JSON gilt als aus' ((& $vt @{ VncEnabled = 'false' }) -match "(?m)^TC_VNC='false'$")
    $sv = Read-TcStickSettings -DataRoot $work -ConfText $v1 -RdpB64 ''
    Check 'VNC: Einstellungen hin und zurueck (aus/ohne Zustimmung)' ((-not $sv.VncEnabled) -and (-not $sv.VncConsent))
    $so = Read-TcStickSettings -DataRoot $work -ConfText $old -RdpB64 ''
    Check 'VNC: alter Stick ohne Schluessel -> an, mit Zustimmung' ($so.VncEnabled -and $so.VncConsent)
    Check 'VNC: Zusammenfassung Standard' ((Get-TcSettingsText (New-Cfg @{})) -match 'Fernwartung:   an - .*jedes Mal zustimmen')
    Check 'VNC: Zusammenfassung aus' ((Get-TcSettingsText (New-Cfg @{ VncEnabled = $false })) -match 'Fernwartung:   AUS')
    Check 'VNC: Zusammenfassung ohne Zustimmung warnt' ((Get-TcSettingsText (New-Cfg @{ VncConsent = $false })) -match 'OHNE Rueckfrage')
    Check 'VNC: Test-TcFlagOn leer/fehlend -> an' ((Test-TcFlagOn ([pscustomobject]@{ X = '' }) 'X') -and (Test-TcFlagOn ([pscustomobject]@{}) 'VncEnabled') -and -not (Test-TcFlagOn ([pscustomobject]@{ X = $false }) 'X'))
    # --- 3c2. Fernzugang ueber Tailscale (ab v0.8.0): Standard aus, Key nie in thinclient.conf ---
    $tsKey = 'tskey-auth-kTEST123CNTRL-TESTabcdefGHIJ'
    $f0 = & $vt @{}
    Check 'Tailscale: ohne Angabe aus (conf)' ($f0 -match "(?m)^TC_TAILSCALE='false'$" -and $f0 -match "(?m)^TC_TAILSCALE_SERVER=''$" -and $f0 -match "(?m)^TC_TAILSCALE_TAGS='tag:thinclient'$")
    $f1 = & $vt @{ TailscaleEnabled = $true; TailscaleServer = 'https://hs.example.com/'; TailscaleTags = ' tag:thinclient, TAG:tc-kunde-a '; TailscaleAuthKey = $tsKey }
    Check 'Tailscale: an, Server ohne / am Ende, Tags bereinigt (conf)' ($f1 -match "(?m)^TC_TAILSCALE='true'$" -and $f1 -match "(?m)^TC_TAILSCALE_SERVER='https://hs\.example\.com'$" -and $f1 -match "(?m)^TC_TAILSCALE_TAGS='tag:thinclient,tag:tc-kunde-a'$")
    Check 'Tailscale: Auth-Key NIE in thinclient.conf' ($f1 -notmatch 'tskey')
    $sf = Read-TcStickSettings -DataRoot $work -ConfText $f1 -RdpB64 '' -TsKey $tsKey
    Check 'Tailscale: Einstellungen hin und zurueck' ($sf.TailscaleEnabled -and $sf.TailscaleServer -eq 'https://hs.example.com' -and $sf.TailscaleTags -eq 'tag:thinclient,tag:tc-kunde-a' -and $sf.TailscaleAuthKey -eq $tsKey)
    $so2 = Read-TcStickSettings -DataRoot $work -ConfText $old -RdpB64 ''
    Check 'Tailscale: alter Stick -> aus, Standard-Tag, kein Key' ((-not $so2.TailscaleEnabled) -and $so2.TailscaleTags -eq 'tag:thinclient' -and $so2.TailscaleAuthKey -eq '')
    $tsOk = @{ TailscaleEnabled = $true; TailscaleAuthKey = $tsKey }
    Check 'Tailscale: gueltig ohne Fehler' (@(Get-TcTailscaleErrors (New-Cfg $tsOk)).Count -eq 0 -and (Test-TcConfig (New-Cfg $tsOk)).Count -eq 0)
    Check 'Tailscale: aus -> keine Pruefung' (@(Get-TcTailscaleErrors (New-Cfg @{ TailscaleEnabled = $false; TailscaleServer = 'quatsch' })).Count -eq 0)
    foreach ($bad in @(@{ TailscaleAuthKey = '' }, @{ TailscaleAuthKey = 'tskey auth mit leer' }, @{ TailscaleAuthKey = 'kurz' }, @{ TailscaleServer = 'http://hs.example.com' },
                       @{ TailscaleServer = 'https://hs.example.com;reboot' }, @{ TailscaleTags = 'thinclient' }, @{ TailscaleTags = 'tag:ok;reboot' })) {
        $o = @{ TailscaleEnabled = $true; TailscaleAuthKey = $tsKey }; foreach ($k in $bad.Keys) { $o[$k] = $bad[$k] }
        Check "Tailscale: abgelehnt $(($bad.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ' ')" ((@(Get-TcTailscaleErrors (New-Cfg $o)).Count -ge 1) -and (@((Test-TcConfig (New-Cfg $o)) | Where-Object { $_ -match 'Tailscale|Fernzugang' }).Count -ge 1))
    }
    $txt = Get-TcSettingsText (New-Cfg @{ TailscaleEnabled = $true; TailscaleAuthKey = $tsKey })
    Check 'Tailscale: Zusammenfassung nennt Fernzugang, nicht den Key' ($txt -match 'Fernzugang:    an - Tailscale ueber tailscale\.com, Tags tag:thinclient' -and $txt -notmatch 'tskey')
    Check 'Tailscale: Zusammenfassung aus' ((Get-TcSettingsText (New-Cfg @{})) -match 'Fernzugang:    AUS')
    $kc = New-Cfg @{ TailscaleEnabled = $true; TailscaleAuthKey = '' }; Merge-TcKeptSecrets -Cfg $kc -Keep ([pscustomobject]@{ AdminPasswordHash = $h1; UserPasswordHash = $h2; TailscaleAuthKey = $tsKey })
    Check 'Tailscale: leeres Feld behaelt bisherigen Key' ($kc.TailscaleAuthKey -eq $tsKey)
    # --- 3d. Rueckfrage vor dem Loeschen (ab v0.4.5): Standard an, abwaehlbar, alter Stick -> an ---
    Check 'Loeschen: ohne Angabe Rueckfrage an (conf)' ((& $vt @{}) -match "(?m)^TC_WIPE_CONFIRM='true'$")
    $w1 = & $vt @{ WipeConfirm = $false }
    Check 'Loeschen: abgewaehlt (conf)' ($w1 -match "(?m)^TC_WIPE_CONFIRM='false'$")
    Check 'Loeschen: Text "false" aus JSON gilt als aus' ((& $vt @{ WipeConfirm = 'false' }) -match "(?m)^TC_WIPE_CONFIRM='false'$")
    Check 'Loeschen: Einstellungen hin und zurueck (aus)' (-not (Read-TcStickSettings -DataRoot $work -ConfText $w1 -RdpB64 '').WipeConfirm)
    Check 'Loeschen: Einstellungen hin und zurueck (an)' ((Read-TcStickSettings -DataRoot $work -ConfText (& $vt @{}) -RdpB64 '').WipeConfirm)
    Check 'Loeschen: alter Stick ohne Schluessel -> an' ($so.WipeConfirm -eq $true)
    Check 'Loeschen: Zusammenfassung Standard' ((Get-TcSettingsText (New-Cfg @{})) -match 'Rueckfrage:    ist die Platte nicht leer')
    Check 'Loeschen: Zusammenfassung aus warnt' ((Get-TcSettingsText (New-Cfg @{ WipeConfirm = $false })) -match 'Rueckfrage:    AUS - .*OHNE Eingabe')
    $bad = { param($o) $x = [pscustomobject]@{ RdpName = ''; RdpServer = '192.0.2.20'; RdpDomain = ''; RdpLogin = 'manual'; RdpUser = ''; RdpPassword = ''; RdpPasswordB64 = ''; RdpCertIgnore = $false }; foreach ($k in $o.Keys) { $x.$k = $o[$k] }; (Test-TcConfig (New-Cfg @{ RdpExtra = @($x) })) -join '; ' }
    Check 'Mehrere: Server 2 ungueltig -> Meldung mit Nummer' ((& $bad @{ RdpServer = 'x;y' }) -like '*Verbindung 2: RDP-Server ungueltig*')
    Check 'Mehrere: Name mit | -> Meldung' ((& $bad @{ RdpName = 'a|b' }) -like '*Verbindung 2: Name ungueltig*')
    Check 'Mehrere: Name zu lang -> Meldung' ((& $bad @{ RdpName = ('x' * 41) }) -like '*Name ungueltig*')
    Check 'Mehrere: auto ohne Passwort -> Meldung' ((& $bad @{ RdpLogin = 'auto'; RdpUser = 'max' }) -like '*Verbindung 2: RDP-Passwort*')
    Check 'Mehrere: fixed ohne Benutzer -> Meldung' ((& $bad @{ RdpLogin = 'fixed' }) -like '*Verbindung 2: RDP-Benutzername*')
    $rem = New-Cfg @{ RdpClient = 'remmina'; RdpLogin = 'manual'; RdpExtra = @([pscustomobject]@{ RdpServer = '192.0.2.20'; RdpLogin = 'remember' }) }
    Check 'Mehrere: Remmina + Verbindung 2 merken -> Meldung' (((Test-TcConfig $rem) -join ';') -like '*Verbindung 2: Mit Remmina*')
    $rem2 = New-Cfg @{ RdpClient = 'remmina'; RdpLogin = 'manual'; RdpExtra = @([pscustomobject]@{ RdpServer = '192.0.2.20' }) }
    Check 'Mehrere: Remmina + Verbindung 2 ohne Anmeldeart -> manual, gueltig' ((Test-TcConfig $rem2).Count -eq 0)
    $ten = New-Cfg @{ RdpExtra = @(2..10 | ForEach-Object { [pscustomobject]@{ RdpServer = "192.0.2.$_" } }) }
    Check 'Mehrere: 10 Verbindungen -> Meldung' (((Test-TcConfig $ten) -join ';') -like '*Hoechstens 9*')
    Check 'Eine Verbindung: Meldung ohne Nummer (wie bisher)' (((Test-TcConfig (New-Cfg @{ RdpServer = 'x;y' })) -join ';') -like 'RDP-Server ungueltig*')
    Check 'Sicherung: rdp-autologin-2 erlaubt, -1/-10 nicht' ((Test-TcBackupEntryName 'autoinstall/rdp-autologin-2') -and -not (Test-TcBackupEntryName 'autoinstall/rdp-autologin-1') -and -not (Test-TcBackupEntryName 'autoinstall/rdp-autologin-10'))
    # Fenster "Einstellungen aendern": leere Passwortfelder behalten die Hashes (Fehler bis v0.4.0)
    $k = New-Cfg @{}; $g = New-Cfg @{ AdminPasswordHash = $null; UserPasswordHash = $null; AdminPassword = ''; UserPassword = '' }
    Merge-TcKeptSecrets -Cfg $g -Keep $k
    Check 'Behalten: leere Felder -> bisherige Hashes, Pruefung ok' ($g.AdminPasswordHash -eq $h1 -and $g.UserPasswordHash -eq $h2 -and (Test-TcConfig $g).Count -eq 0)
    $g = New-Cfg @{ AdminPasswordHash = $null; UserPasswordHash = $null; AdminPassword = 'Neu-Admin-999'; UserPassword = '' }
    Merge-TcKeptSecrets -Cfg $g -Keep $k
    Check 'Behalten: neues admin-Passwort gewinnt, user bleibt' ([string]$g.AdminPasswordHash -eq '' -and $g.UserPasswordHash -eq $h2)
    $g = New-Cfg @{ AdminPasswordHash = $null; UserPasswordHash = $null }; Merge-TcKeptSecrets -Cfg $g -Keep $null
    Check 'Behalten: neuer Stick (nichts zu behalten) -> Hashes leer' ([string]$g.AdminPasswordHash -eq '')

    # --- 4. Boot-Partition schreiben -----------------------------------------------------
    $boot = Join-Path $work 'boot'; New-Item -ItemType Directory -Path (Join-Path $boot 'tcbios\grub'), (Join-Path $boot 'boot\grub') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $boot 'md5sum.txt'), "0123456789abcdef0123456789abcdef  ./boot/grub/grub.cfg`n0123456789abcdef0123456789abcdee  ./casper/vmlinuz`n")
    $ai = Write-TcBootFiles -BootRoot $boot -SrcDir (Join-Path $root 'src') -Cfg (New-Cfg @{ RdpClient = 'remmina'; RdpLogin = 'manual'; ProtectInstalled = $false }) -BuildId '20261217-101010-abcdef' -SourceId 'xubuntu-desktop' -AdminHash $h1
    $g = [IO.File]::ReadAllText((Join-Path $boot 'boot\grub\grub.cfg'))
    Check 'Boot: grub.cfg mit Build-ID, Schutz 0, LF' ($g -match 'tcboot-20261217-101010-abcdef' -and $g -match 'set tc_protect=0' -and $g -notmatch "`r" -and $g -notmatch '@@')
    Check 'Boot: autoinstall.yaml mit Remmina und admin-Hash' ($ai -match 'remmina-plugin-rdp' -and $ai -notmatch 'freerdp3' -and $ai.Contains($h1) -and [IO.File]::ReadAllText((Join-Path $boot 'autoinstall.yaml')) -eq $ai)
    $md5 = [IO.File]::ReadAllText((Join-Path $boot 'md5sum.txt'))
    Check 'Boot: md5sum.txt ohne grub.cfg, Rest bleibt' ($md5 -notmatch 'grub\.cfg' -and $md5 -match 'casper/vmlinuz')
    Check 'Boot: tcbios\grub\grub.cfg neu geschrieben' ([IO.File]::ReadAllText((Join-Path $boot 'tcbios\grub\grub.cfg')) -eq ([IO.File]::ReadAllText((Join-Path $root 'src\grub\grub-bios.cfg')) -replace "`r`n", "`n"))
    $null = Write-TcBootFiles -BootRoot $boot -SrcDir (Join-Path $root 'src') -Cfg (New-Cfg @{}) -BuildId '20261217-101010-abcdef' -SourceId 'xubuntu-desktop' -AdminHash $h1
    Check 'Boot: VNC-Server immer in der Paketliste (auch mit Remmina)' ($ai -match '(?m)^\s+- tigervnc-scraping-server$')
    Check 'Boot: zweiter Lauf FreeRDP + Schutz 1' ([IO.File]::ReadAllText((Join-Path $boot 'autoinstall.yaml')) -match 'freerdp3-x11' -and [IO.File]::ReadAllText((Join-Path $boot 'boot\grub\grub.cfg')) -match 'set tc_protect=1')

    # --- 5. Daten-Partition schreiben (alter Stick mit Altlasten) ----------------------------
    $data = Join-Path $work 'data'
    foreach ($d in 'payload\scripts', 'payload\cisco', 'reports\geraet-1\logs', 'autoinstall') { New-Item -ItemType Directory -Path (Join-Path $data $d) -Force | Out-Null }
    Set-Content -LiteralPath (Join-Path $data 'payload\scripts\thinclient-veraltet.sh') -Value 'alt'
    Set-Content -LiteralPath (Join-Path $data 'reports\geraet-1\admin_ed25519') -Value 'SCHLUESSEL'
    Set-Content -LiteralPath (Join-Path $data 'reports\geraet-1\logs\install.log') -Value 'log'
    Set-Content -LiteralPath (Join-Path $data 'autoinstall\rdp-autologin') -Value 'QUJD'
    $ext = Join-Path $work 'extern'; New-Item -ItemType Directory -Path $ext -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $ext 'paket-1.tar.gz') -Value 'P1'; Set-Content -LiteralPath (Join-Path $ext 'profil.xml') -Value '<a/>'
    $cfgC = New-Cfg @{ CiscoEnabled = $true; VpnAddress = 'vpn.example.com'; CiscoPackage = (Join-Path $ext 'paket-1.tar.gz'); CiscoProfile = (Join-Path $ext 'profil.xml') }
    Write-TcDataFiles -DataRoot $data -SrcDir (Join-Path $root 'src') -Cfg $cfgC -BuildId '20261217-101010-abcdef' -XubuntuVersion '26.04' -UserHash $h2 -AdminHash $h1 -RdpPwB64 $null -AutoinstallText $ai
    Check 'Daten: veraltetes Skript entfernt, late.sh da (LF)' (-not (Test-Path (Join-Path $data 'payload\scripts\thinclient-veraltet.sh')) -and (Test-Path (Join-Path $data 'payload\scripts\late.sh')) -and [IO.File]::ReadAllText((Join-Path $data 'payload\scripts\late.sh')) -notmatch "`r")
    Check 'Daten: thinclient-vnc.sh neben der Uebersicht (LF, fuer den Knopf Bildschirm)' ((Test-Path (Join-Path $data 'payload\windows\thinclient-vnc.sh')) -and [IO.File]::ReadAllText((Join-Path $data 'payload\windows\thinclient-vnc.sh')) -notmatch "`r")
    Check 'Daten: reports\ unberuehrt (Schluessel + Log)' ((Get-Content (Join-Path $data 'reports\geraet-1\admin_ed25519')) -eq 'SCHLUESSEL' -and (Test-Path (Join-Path $data 'reports\geraet-1\logs\install.log')))
    Check 'Daten: rdp-autologin geloescht (keine Auto-Anmeldung mehr)' (-not (Test-Path (Join-Path $data 'autoinstall\rdp-autologin')))
    Check 'Daten: Cisco-Dateien kopiert' ((Test-Path (Join-Path $data 'payload\cisco\paket-1.tar.gz')) -and (Test-Path (Join-Path $data 'payload\cisco\profil.xml')))
    foreach ($f in 'Stick-verwalten.cmd', 'Thin-Clients-Uebersicht.cmd') {
        $b = [IO.File]::ReadAllBytes((Join-Path $data $f)); $src = [IO.File]::ReadAllBytes((Join-Path $root "src\windows\$f"))
        Check "Daten: $f byte-gleich (CRLF)" ([Convert]::ToBase64String($b) -eq [Convert]::ToBase64String($src))
    }
    Check 'Daten: Builder-Kopie mit Skript und src\' ((Test-Path (Join-Path $data 'builder\Build-ThinClientStick.ps1')) -and (Test-Path (Join-Path $data 'builder\src\payload\scripts\late.sh')) -and (Test-Path (Join-Path $data 'builder\src\windows\Stick-verwalten.cmd')) -and -not (Test-Path (Join-Path $data 'builder.neu')))
    Check 'Daten: Builder-Kopie byte-gleich' ((Get-FileHash (Join-Path $data 'builder\Build-ThinClientStick.ps1')).Hash -eq (Get-FileHash $script).Hash)
    $lm = [IO.File]::ReadAllBytes((Join-Path $data 'LIESMICH.txt'))
    Check 'Daten: LIESMICH mit BOM, Build-ID, Stick-verwalten' ($lm[0] -eq 0xEF -and [Text.Encoding]::UTF8.GetString($lm) -match '20261217-101010-abcdef' -and [Text.Encoding]::UTF8.GetString($lm) -match 'Stick-verwalten\.cmd')
    $st = Read-TcStickSettings -DataRoot $data
    Check 'Daten: Einstellungen vom geschriebenen Stick lesbar' ($st.CiscoEnabled -and $st.CiscoPackage -eq (Join-Path $data 'payload\cisco\paket-1.tar.gz') -and $st.BuildId -eq '20261217-101010-abcdef')
    # Zweiter Lauf mit den Einstellungen VOM Stick (Cisco-Dateien liegen dort schon) + Auto-Anmeldung
    $st.RdpLogin = 'auto'; $st.RdpUser = 'max'
    Write-TcDataFiles -DataRoot $data -SrcDir (Join-Path $root 'src') -Cfg $st -BuildId $st.BuildId -XubuntuVersion '26.04' -UserHash $h2 -AdminHash $h1 -RdpPwB64 'WFla' -AutoinstallText $ai
    Check 'Daten: Cisco-Dateien vom Stick bleiben' ((Get-Content (Join-Path $data 'payload\cisco\paket-1.tar.gz')) -eq 'P1' -and @(Get-ChildItem (Join-Path $data 'payload\cisco')).Count -eq 2)
    Check 'Daten: rdp-autologin geschrieben, nicht in thinclient.conf' ((Get-Content (Join-Path $data 'autoinstall\rdp-autologin')) -eq 'WFla' -and [IO.File]::ReadAllText((Join-Path $data 'autoinstall\thinclient.conf')) -notmatch 'WFla')
    Set-Content -LiteralPath (Join-Path $ext 'paket-2.tar.gz') -Value 'P2'
    $st2 = Read-TcStickSettings -DataRoot $data; $st2.CiscoPackage = Join-Path $ext 'paket-2.tar.gz'
    Write-TcDataFiles -DataRoot $data -SrcDir (Join-Path $root 'src') -Cfg $st2 -BuildId $st2.BuildId -XubuntuVersion '26.04' -UserHash $h2 -AdminHash $h1 -RdpPwB64 'WFla' -AutoinstallText $ai
    Check 'Daten: neues Cisco-Paket ersetzt altes, Profil bleibt' (-not (Test-Path (Join-Path $data 'payload\cisco\paket-1.tar.gz')) -and (Test-Path (Join-Path $data 'payload\cisco\paket-2.tar.gz')) -and (Test-Path (Join-Path $data 'payload\cisco\profil.xml')))
    $st3 = Read-TcStickSettings -DataRoot $data; $st3.CiscoEnabled = $false
    Write-TcDataFiles -DataRoot $data -SrcDir (Join-Path $root 'src') -Cfg $st3 -BuildId $st3.BuildId -XubuntuVersion '26.04' -UserHash $h2 -AdminHash $h1 -RdpPwB64 'WFla' -AutoinstallText $ai
    Check 'Daten: Cisco abgewaehlt -> payload\cisco entfernt' (-not (Test-Path (Join-Path $data 'payload\cisco')) -and [IO.File]::ReadAllText((Join-Path $data 'autoinstall\thinclient.conf')) -match "TC_CISCO_ENABLED='false'")
    Check 'Daten: Auto-Anmeldung ohne Passwort -> Fehler' (Throws { Write-TcDataFiles -DataRoot $data -SrcDir (Join-Path $root 'src') -Cfg $st3 -BuildId 'x' -XubuntuVersion '26.04' -UserHash $h2 -AdminHash $h1 -RdpPwB64 '' -AutoinstallText $ai } '*ohne Passwort*')
    # Fernzugang: Key als eigene Datei auf dem Stick, Warnung im LIESMICH, vom Stick wieder lesbar
    $st4 = Read-TcStickSettings -DataRoot $data; $st4.TailscaleEnabled = $true; $st4.TailscaleAuthKey = $tsKey; $st4.TailscaleTags = 'tag:thinclient,tag:tc-kunde-a'
    Write-TcDataFiles -DataRoot $data -SrcDir (Join-Path $root 'src') -Cfg $st4 -BuildId $st4.BuildId -XubuntuVersion '26.04' -UserHash $h2 -AdminHash $h1 -RdpPwB64 'WFla' -AutoinstallText $ai
    Check 'Daten: tailscale-authkey geschrieben (LF), nicht in thinclient.conf' ([IO.File]::ReadAllText((Join-Path $data 'autoinstall\tailscale-authkey')) -eq "$tsKey`n" -and [IO.File]::ReadAllText((Join-Path $data 'autoinstall\thinclient.conf')) -notmatch 'tskey')
    Check 'Daten: LIESMICH warnt vor dem Auth-Key' ([IO.File]::ReadAllText((Join-Path $data 'LIESMICH.txt')) -match 'TAILSCALE-AUTH-KEY')
    Check 'Daten: thinclient-tailscale.sh auf dem Stick (LF)' ((Test-Path (Join-Path $data 'payload\scripts\thinclient-tailscale.sh')) -and [IO.File]::ReadAllText((Join-Path $data 'payload\scripts\thinclient-tailscale.sh')) -notmatch "`r")
    $st5 = Read-TcStickSettings -DataRoot $data
    Check 'Daten: Fernzugang vom Stick gelesen (Key, Tags)' ($st5.TailscaleEnabled -and $st5.TailscaleAuthKey -eq $tsKey -and $st5.TailscaleTags -eq 'tag:thinclient,tag:tc-kunde-a')
    Check 'Daten: Fernzugang ohne Key -> Fehler' (Throws { $x = Read-TcStickSettings -DataRoot $data; $x.TailscaleAuthKey = ''; Write-TcDataFiles -DataRoot $data -SrcDir (Join-Path $root 'src') -Cfg $x -BuildId 'x' -XubuntuVersion '26.04' -UserHash $h2 -AdminHash $h1 -RdpPwB64 'WFla' -AutoinstallText $ai } '*ohne Auth-Key*')
    # Builder laeuft von der Kopie auf dem Stick -> Kopie bleibt
    $marker = Join-Path $data 'builder\marker.txt'; Set-Content -LiteralPath $marker -Value 'x'
    Copy-TcBuilder -From (Join-Path $data 'builder') -DataRoot $data
    Check 'Builder-Kopie: Start von der Kopie aendert nichts' (Test-Path $marker)

    # --- 6. Sicherung ---------------------------------------------------------------------
    $iter = 100000
    $plain = [Text.Encoding]::UTF8.GetBytes('GEHEIMER-SCHLUESSEL-INHALT')
    $blob = Protect-TcBytes -Data $plain -Password 'Sicherung-Test-1' -Iterations $iter
    Check 'Verschluesselt: Dateianfang TCBAK1, Klartext nicht enthalten' ([Text.Encoding]::ASCII.GetString($blob, 0, 6) -eq 'TCBAK1' -and [Text.Encoding]::ASCII.GetString($blob) -notmatch 'GEHEIMER')
    Check 'Entschluesseln mit richtigem Passwort' ([Text.Encoding]::UTF8.GetString((Unprotect-TcBytes -Blob $blob -Password 'Sicherung-Test-1')) -eq 'GEHEIMER-SCHLUESSEL-INHALT')
    Check 'Falsches Passwort -> Fehler' (Throws { Unprotect-TcBytes -Blob $blob -Password 'Sicherung-Test-2' } '*Falsches Passwort*')
    foreach ($pos in 50, ($blob.Length - 1), 12) {
        $bad = [byte[]]$blob.Clone(); $bad[$pos] = $bad[$pos] -bxor 1
        Check "Manipuliertes Byte $pos -> Fehler" (Throws { Unprotect-TcBytes -Blob $bad -Password 'Sicherung-Test-1' })
    }
    Check 'Andere Datei -> Fehler' (Throws { Unprotect-TcBytes -Blob ([Text.Encoding]::ASCII.GetBytes(('x' * 200))) -Password 'a' } '*Dateianfang*')
    Check 'Zwei Sicherungen gleichen Inhalts unterscheiden sich (Salt/IV)' ([Convert]::ToBase64String($blob) -ne [Convert]::ToBase64String((Protect-TcBytes -Data $plain -Password 'Sicherung-Test-1' -Iterations $iter)))
    foreach ($n in '../x', 'reports/../../x', 'C:/x', 'autoinstall/thinclient.conf.bak', 'payload/cisco/a/b', 'reports/a\b', 'payload/cisco/../x', '/reports/a', 'reports/./a') {
        Check "Pfadschutz lehnt ab: $n" (-not (Test-TcBackupEntryName $n))
    }
    foreach ($n in 'autoinstall/thinclient.conf', 'autoinstall/rdp-autologin', 'reports/geraet-1/admin_ed25519', 'reports/geraet-1/logs/skripte/late.log', 'payload/cisco/paket-2.tar.gz', 'sicherung.txt') {
        Check "Pfadschutz erlaubt: $n" (Test-TcBackupEntryName $n)
    }
    $bak = Join-Path $work 'test.tcbak'
    Check 'Sicherung: Passwort unter 12 Zeichen abgelehnt' (Throws { Save-TcBackup -DataRoot $data -Path $bak -Password 'kurz' } '*12 Zeichen*')
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $sum = Save-TcBackup -DataRoot $data -Path $bak -Password 'Sicherung-Test-1'
    Check "Sicherung geschrieben und geprueft ($([int]$sw.Elapsed.TotalSeconds) s, 600000 Runden)" ((Test-Path $bak) -and $sum -match '1 Geraet')
    Check 'Sicherung enthaelt keinen Klartext (Schluessel, Hash)' ([Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($bak)) -notmatch 'SCHLUESSEL|rounds=100000')
    $rd = Join-Path $work 'restore'; New-Item -ItemType Directory -Path $rd -Force | Out-Null
    $rc = Expand-TcBackup -Path $bak -Password 'Sicherung-Test-1' -Dir $rd
    Check 'Entpackt: Einstellungen gleich (Auto-Anmeldung, Base64, Hashes)' ($rc.RdpLogin -eq 'auto' -and $rc.RdpPasswordB64 -eq 'WFla' -and $rc.AdminPasswordHash -eq $h1 -and $rc.RdpServer -eq 'firmen-pc.local')
    Check 'Entpackt: Reports mit Schluessel und Unterordnern' ((Get-Content (Join-Path $rd 'reports\geraet-1\admin_ed25519')) -eq 'SCHLUESSEL' -and (Test-Path (Join-Path $rd 'reports\geraet-1\logs\install.log')))
    Check 'Entpackt: Konfiguration und Base64 nicht als Datei abgelegt' (-not (Test-Path (Join-Path $rd 'autoinstall')))
    Check 'Entpackt: Fernzugang mit Auth-Key aus der Sicherung' ($rc.TailscaleEnabled -and $rc.TailscaleAuthKey -eq $tsKey -and $rc.TailscaleTags -eq 'tag:thinclient,tag:tc-kunde-a')
    Check 'Sicherung enthaelt den Auth-Key nicht im Klartext' ([Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($bak)) -notmatch 'tskey')
    Check 'Pfadschutz erlaubt: autoinstall/tailscale-authkey' (Test-TcBackupEntryName 'autoinstall/tailscale-authkey')
    $st6 = Read-TcStickSettings -DataRoot $data; $st6.TailscaleEnabled = $false
    Write-TcDataFiles -DataRoot $data -SrcDir (Join-Path $root 'src') -Cfg $st6 -BuildId $st6.BuildId -XubuntuVersion '26.04' -UserHash $h2 -AdminHash $h1 -RdpPwB64 'WFla' -AutoinstallText $ai
    Check 'Daten: Fernzugang abgewaehlt -> Auth-Key vom Stick geloescht' (-not (Test-Path (Join-Path $data 'autoinstall\tailscale-authkey')) -and [IO.File]::ReadAllText((Join-Path $data 'LIESMICH.txt')) -notmatch 'TAILSCALE-AUTH-KEY')
    Check 'Entpacken mit falschem Passwort -> Fehler' (Throws { Expand-TcBackup -Path $bak -Password 'Falsch-Falsch-1' -Dir $rd } '*Falsches Passwort*')
    # Gueltig verschluesselt, aber boeser Pfad in der ZIP
    Add-Type -AssemblyName System.IO.Compression
    $ms = New-Object IO.MemoryStream; $z = New-Object IO.Compression.ZipArchive($ms, [IO.Compression.ZipArchiveMode]::Create, $true)
    foreach ($e in 'autoinstall/thinclient.conf', '../../boese.txt') { $en = $z.CreateEntry($e); $w = $en.Open(); $b = [Text.Encoding]::UTF8.GetBytes([IO.File]::ReadAllText((Join-Path $data 'autoinstall\thinclient.conf'))); $w.Write($b, 0, $b.Length); $w.Dispose() }
    $z.Dispose()
    [IO.File]::WriteAllBytes((Join-Path $work 'boese.tcbak'), (Protect-TcBytes -Data $ms.ToArray() -Password 'Sicherung-Test-1' -Iterations $iter))
    $rd2 = Join-Path $work 'restore2'; New-Item -ItemType Directory -Path $rd2 -Force | Out-Null
    Check 'Sicherung mit ../-Pfad wird abgelehnt, nichts ausserhalb geschrieben' ((Throws { Expand-TcBackup -Path (Join-Path $work 'boese.tcbak') -Password 'Sicherung-Test-1' -Dir $rd2 } '*unerwarteten Pfad*') -and -not (Test-Path (Join-Path $work 'boese.txt')) -and -not (Test-Path (Join-Path $env:TEMP 'boese.txt')))

    # --- 7. Reports zusammenfuehren --------------------------------------------------------
    $data2 = Join-Path $work 'data2'; New-Item -ItemType Directory -Path (Join-Path $data2 'reports\anderes-geraet') -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $data2 'reports\anderes-geraet\report.txt') -Value 'bleibt'
    $n = Copy-TcReports -From $rd -DataRoot $data2
    Check "Reports: $n Dateien ergaenzt, vorhandenes Geraet bleibt" ($n -eq 2 -and (Test-Path (Join-Path $data2 'reports\geraet-1\admin_ed25519')) -and (Get-Content (Join-Path $data2 'reports\anderes-geraet\report.txt')) -eq 'bleibt')
    Check 'Reports: ohne reports\ in der Quelle -> 0' ((Copy-TcReports -From $ext -DataRoot $data2) -eq 0)

    # --- 8. Privater Temp-Ordner ----------------------------------------------------------
    $pd = New-TcPrivateTempDir 'tc-test'
    $acl = Get-Acl -LiteralPath $pd
    Check 'Privater Ordner: keine Vererbung, nur ein Eintrag (aktueller Benutzer)' ($acl.AreAccessRulesProtected -and @($acl.Access).Count -eq 1 -and $acl.Access[0].IdentityReference.Value -like "*$env:USERNAME")
    Remove-Item -LiteralPath $pd -Recurse -Force

    # --- 9. Update-Pruefung mit nachgebildetem GitHub ---------------------------------------
    $script:FakeReleases = @(
        [pscustomobject]@{ draft = $true; tag_name = 'v9.9.9'; assets = @() },
        [pscustomobject]@{ draft = $false; tag_name = 'v0.4.1'; assets = @([pscustomobject]@{ name = 'xubuntu-thinclient-builder-v0.4.1.zip'; browser_download_url = 'https://example.com/a.zip'; digest = 'sha256:' + ('ab' * 32) }) }
    )
    function Invoke-RestMethod { param($Uri) , $script:FakeReleases }
    $r = Get-TcLatestRelease
    Check 'GitHub: Entwurf uebersprungen, v0.4.1 mit Pruefsumme' ($r.Tag -eq 'v0.4.1' -and $r.Version -eq [version]'0.4.1' -and $r.Digest -match '^sha256:' -and $r.Url -eq 'https://example.com/a.zip')
    $script:FakeReleases[1].assets[0].digest = ''
    Check 'Aktualisieren ohne Pruefsumme -> Abbruch vor dem Download' (Throws { Update-TcBuilder -DataRoot $data } '*keine Pruefsumme*')
    $script:FakeReleases[1].assets = @()
    Check 'Release ohne ZIP -> Fehler' (Throws { Get-TcLatestRelease } '*keine ZIP*')
    Remove-Item Function:\Invoke-RestMethod

    # --- 10. Hintergrund-Runspace mit eigenem Aufruf ----------------------------------------
    $bg = Start-TcBuildRunspace -Call 'ConvertTo-TcDataRoot $args[1]' -More @('f:\.')
    $t0 = Get-Date; while (-not $bg.Sync.Done -and ((Get-Date) - $t0).TotalSeconds -lt 60) { Start-Sleep -Milliseconds 200 }
    $bg.Ps.EndInvoke($bg.Handle) | Out-Null; $bg.Ps.Runspace.Close(); $bg.Ps.Dispose()
    Check 'Runspace: eigener Aufruf mit Argumenten' ($bg.Sync.Summary -eq 'F:\' -and -not $bg.Sync.Error) "$($bg.Sync.Summary) $($bg.Sync.Error)"
    $script:TcSync = $null
    $bg = Start-TcBuildRunspace -Call 'Read-TcStickSettings -DataRoot $args[1]' -More @($work)
    $t0 = Get-Date; while (-not $bg.Sync.Done -and ((Get-Date) - $t0).TotalSeconds -lt 60) { Start-Sleep -Milliseconds 200 }
    $bg.Ps.EndInvoke($bg.Handle) | Out-Null; $bg.Ps.Runspace.Close(); $bg.Ps.Dispose()
    Check 'Runspace: Fehler landet in Sync.Error' ($bg.Sync.Error -match 'Keine Stick-Konfiguration')
    $script:TcSync = $null

    # --- 11. Startdatei und Builder-Einstieg -----------------------------------------------
    $cmdB = [IO.File]::ReadAllBytes((Join-Path $root 'src\windows\Stick-verwalten.cmd'))
    $cmdT = [Text.Encoding]::ASCII.GetString($cmdB)
    Check 'Stick-verwalten.cmd: ASCII, CRLF, kein BOM' (-not ($cmdB | Where-Object { $_ -gt 127 }) -and ([regex]::Matches($cmdT, '(?<!\r)\n')).Count -eq 0 -and $cmdB[0] -ne 0xEF)
    Check 'Stick-verwalten.cmd: startet builder\ mit -Manage -DataRoot "%TCDIR%." (kein \" am Ende)' ($cmdT -match [regex]::Escape('"%TCDIR%builder\Build-ThinClientStick.ps1" -Manage -DataRoot "%TCDIR%."'))
    Check 'Stick-verwalten.cmd: AllSigned wird nicht umgangen' ($cmdT -match 'AllSigned' -and $cmdT -match 'goto allsigned')
    $pnames = $ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }
    Check 'Builder: Parameter -Manage, -DataRoot, -ApplyTo' (@('Manage', 'DataRoot', 'ApplyTo' | Where-Object { $pnames -notcontains $_ }).Count -eq 0)
    $src = [IO.File]::ReadAllText($script)
    Check 'Builder: -ApplyTo ohne Adminrechte bricht ab (keine stille Rechteanhebung)' ($src -match "if \(\`$ApplyTo -and -not \`$isAdmin\) \{[^\r\n]*exit 1 \}")
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Host ''
if ($fail) { Write-Host "$fail Test(s) fehlgeschlagen" -ForegroundColor Red; exit 1 }
Write-Host 'Alle Tests bestanden' -ForegroundColor Green; exit 0
