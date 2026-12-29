<#
.SYNOPSIS
    Tests fuer den ThinClientManager (v0.5.0/v0.6.0) ohne Adminrechte und ohne Stick:
    Verbindungen (Speichern ohne Passwoerter, Pruefregeln, Auswahl fuer den Stick, Uebernahme vom Stick),
    Adminrechte nur fuers Schreiben (Hilfsprozess, keine Klartext-Passwoerter im Auftrag), Selbstaktualisierung
    (zentraler Ordner, GitHub mit Pruefsumme, falsche Pruefsumme abgelehnt), Start.cmd, Start ohne Adminrechte,
    Pfade vom Netzlaufwerk (UNC). Ab v0.6.0: Werkzeug-Download mit Pruefsumme, Tresor (echtes keepassxc-cli, einmal
    geladen nach %LOCALAPPDATA%\xubuntu-thinclient-builder\test-tools), Import vom Stick (Loeschen nur nach Pruefung),
    Master-Passwort nie auf Platte/Log/Prozessliste, SSH-Status mit kurzem Zeitlimit. Ab v0.7.0: Abgleich mit dem zentralen
    Ordner (Konflikte, Loeschen, Sperre mit zwei echten Instanzen, verwaiste Sperre, Protokoll, 30 Sicherungen), Sicherung/
    Wiederherstellung mit Vorschau, Tresor zusammenfuehren (auch nach Wechsel des Master-Passworts).
    Aufruf:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Manager.ps1
#>
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$fail = 0
function Check($name, [bool]$cond, $detail = '') {
    if ($cond) { Write-Host "OK   $name" -ForegroundColor Green } else { Write-Host "FAIL $name $detail" -ForegroundColor Red; $script:fail++ }
}
function Throws([scriptblock]$sb, [string]$like = '*') {
    try { & $sb; return $false } catch { return ($_.Exception.Message -like $like) }
}
$work = Join-Path $env:TEMP ('tc-manager-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $work -Force | Out-Null
$root = Join-Path $work 'dev'
. (Join-Path $repo 'ThinClientManager.ps1') -Library -Root $root
$P = $script:TcmPaths
$script:TcLogFile = $null; $script:TcSync = $null

# ------------------------------------------------------------------ 1. Pfade
Write-Host "`n== 1. Pfade und Start ohne Adminrechte"
Check 'Ohne Start.cmd: nicht portabel' (-not $P.Portable)
Check 'Daten unter <Root>\data' ($P.Data -eq (Join-Path $root 'data'))
$tcmDir = Join-Path $work 'TCM'; New-Item -ItemType Directory -Path (Join-Path $tcmDir 'app') -Force | Out-Null
Set-Content -LiteralPath (Join-Path $tcmDir 'Start.cmd') -Value '@echo off'
Check 'Get-TcPortableRoot: app\ neben Start.cmd' ((Get-TcPortableRoot (Join-Path $tcmDir 'app')) -eq $tcmDir)
Check 'Get-TcPortableRoot: anderer Ordnername -> nicht portabel' ($null -eq (Get-TcPortableRoot $tcmDir))
Check 'Get-TcPortableRoot: Git-Ordner -> nicht portabel' ($null -eq (Get-TcPortableRoot $repo))
Check 'Get-TcmPaths -Root mit Start.cmd -> portabel' ((Get-TcmPaths -Root $tcmDir).Portable)
Check 'ConvertTo-TcUncPath: lokaler Pfad bleibt' ((ConvertTo-TcUncPath 'C:\Daten\x') -eq 'C:\Daten\x')
Check 'ConvertTo-TcUncPath: UNC bleibt' ((ConvertTo-TcUncPath '\\server\freigabe\tcm\app') -eq '\\server\freigabe\tcm\app')
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Check 'Test-TcAdmin entspricht dem Token' ((Test-TcAdmin) -eq $isAdmin)
if ($isAdmin) { Write-Host 'HINWEIS: Test laeuft mit Adminrechten - der Start-ohne-Admin-Fall gilt hier nicht als geprueft.' -ForegroundColor Yellow }
$bt = [IO.File]::ReadAllText((Join-Path $repo 'Build-ThinClientStick.ps1'))
Check 'Fenster fordern keine Adminrechte mehr an (nur -NoGui/-ApplyTo)' ($bt -match '\$needAdminNow = \[bool\]\(\$NoGui -or \$ApplyTo\)' -and $bt -match 'if \(-not \$isAdmin -and \$needAdminNow\)')
# Echter Start des Fensters (unsichtbar ausserhalb des Bildschirms), alle Reiter als Bild
$snap = Join-Path $work 'snap'; New-Item -ItemType Directory -Path $snap -Force | Out-Null
$env:TC_MANAGER_AUTOCLOSE = $snap; $env:TC_MANAGER_NO_UPDATECHECK = '1'
$pr = Start-Process -FilePath powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -File `"$(Join-Path $repo 'ThinClientManager.ps1')`" -Root `"$root`"" -PassThru -WindowStyle Hidden
$ended = $pr.WaitForExit(90000); if (-not $ended) { Stop-Process -Id $pr.Id -Force }
$env:TC_MANAGER_AUTOCLOSE = $null; $env:TC_MANAGER_NO_UPDATECHECK = $null
Check "Fenster startet ohne Adminrechte und schliesst (Code $(if ($ended) { $pr.ExitCode }))" ($ended -and $pr.ExitCode -eq 0)
Check 'Alle 5 Reiter gezeichnet' (@(Get-ChildItem -LiteralPath $snap -Filter 'tab*.png').Count -eq 5)
Check 'Log in data\logs' (@(Get-ChildItem -LiteralPath (Join-Path $root 'data\logs') -Filter 'manager-*.log' -ErrorAction SilentlyContinue).Count -ge 1)
Check 'Keine Registry-Zugriffe im Code (portabel)' (([IO.File]::ReadAllText((Join-Path $repo 'ThinClientManager.ps1'))) -notmatch 'HKCU:|HKLM:|Registry::|New-ItemProperty|Set-ItemProperty')

# ------------------------------------------------------------------ 2. Verbindungen
Write-Host "`n== 2. Verbindungen"
$c1 = New-TcmConnection -Name 'Firmen-PC' -Server 'firmen-pc.local' -Domain 'FIRMA' -Login 'remember'
$c2 = New-TcmConnection -Name 'Auto' -Server '192.0.2.10' -Login 'auto' -User 'max'
Check 'Gueltige Verbindung: keine Fehler' ((Test-TcmConnection -Paths $P -Connection $c1).Count -eq 0)
Check 'Automatische Anmeldung ohne Passwort hier gueltig (kommt beim Stick-Bau)' ((Test-TcmConnection -Paths $P -Connection $c2).Count -eq 0)
$e = Test-TcmConnection -Paths $P -Connection (New-TcmConnection -Name '' -Server 'bad host' -Login 'fixed')
Check 'Ohne Name / falscher Server / fehlender Benutzer -> 3 Fehler' ($e.Count -eq 3) ($e -join ' | ')
Check 'Doppelter Name abgelehnt' (@(Test-TcmConnection -Paths $P -Connection $c1 -Others @($c1)) -match 'schon eine Verbindung').Count
Check 'Cisco ohne Dateien abgelehnt' (@(Test-TcmConnection -Paths $P -Connection (New-TcmConnection -Name 'V' -Server 'a.b' -CiscoEnabled $true -VpnAddress 'vpn.example.com')) -match 'Cisco').Count
$l = New-Object Collections.ArrayList; [void]$l.Add($c1); [void]$l.Add($c2)
Save-TcmConnections $P $l
$raw = [IO.File]::ReadAllText($P.Connections)
Check 'connections.json geschrieben, ohne Passwort-Felder' ($raw -match 'firmen-pc.local' -and $raw -notmatch '(?i)passw')
Check 'Keine Temp-Datei uebrig (erst Temp, dann umbenennen)' (@(Get-ChildItem -LiteralPath $P.Data -Filter '*.tmp-*').Count -eq 0)
$back = Read-TcmConnections $P
Check 'Lesen: 2 Verbindungen, Felder erhalten' ($back.Count -eq 2 -and $back[1].Login -eq 'auto' -and $back[1].User -eq 'max' -and $back[0].Domain -eq 'FIRMA')
$bad = New-TcmConnection -Name 'X' -Server 'a.b'; $bad | Add-Member -NotePropertyName RdpPassword -NotePropertyValue 'geheim'
Check 'Speichern mit Passwort-Feld wird verweigert' (Throws { Save-TcmConnections $P @($bad) } '*ohne Passwoerter*')
Check 'connections.json unveraendert nach Verweigerung' ([IO.File]::ReadAllText($P.Connections) -eq $raw)
Save-TcmSettings $P ([pscustomobject]@{ SyncPath = '\\server\freigabe\tc'; CheckUpdatesOnStart = $false })
$s = Read-TcmSettings $P
Check 'settings.json: Roundtrip' ($s.SyncPath -eq '\\server\freigabe\tc' -and -not $s.CheckUpdatesOnStart)
Check 'settings.json: relativer Pfad abgelehnt' (Throws { Save-TcmSettings $P ([pscustomobject]@{ SyncPath = 'tc'; CheckUpdatesOnStart = $true }) } '*vollstaendigen Pfad*')
[IO.File]::WriteAllText($P.Settings, '{ kaputt')
Check 'settings.json kaputt -> klare Meldung' (Throws { Read-TcmSettings $P } '*kein gueltiges JSON*')
[IO.File]::Delete($P.Settings)
Check 'settings.json fehlt -> Standard' ((Read-TcmSettings $P).CheckUpdatesOnStart -and -not (Read-TcmSettings $P).SyncPath)

# ------------------------------------------------------------------ 3. Auswahl fuer den Stick (Preset)
Write-Host "`n== 3. Verbindungen auf den Stick"
$pre = ConvertTo-TcmPreset -Paths $P -Connections @($back)
Check 'Preset: erste = Hauptverbindung, zweite = RdpExtra' ($pre.RdpServer -eq 'firmen-pc.local' -and @($pre.RdpExtra).Count -eq 1 -and $pre.RdpExtra[0].RdpLogin -eq 'auto')
Check 'Preset: Passwoerter leer, Voreinstellungen wie neuer Stick' ($pre.RdpPassword -eq '' -and $pre.RdpExtra[0].RdpPassword -eq '' -and $pre.WipeConfirm -and $pre.ProtectInstalled -and -not $pre.InstallUpdates -and $pre.VncConsent)
Check 'Preset: Mehr als 9 abgelehnt' (Throws { ConvertTo-TcmPreset -Paths $P -Connections @(1..10 | ForEach-Object { $c1 }) } '*9*')
Check 'Preset: keine Auswahl abgelehnt' (Throws { ConvertTo-TcmPreset -Paths $P -Connections @() } '*mindestens*')
# Cisco-Dateien nach data\cisco (relativ gespeichert, gleicher Name + anderer Inhalt -> neuer Name)
$ext = Join-Path $work 'ext'; New-Item -ItemType Directory -Path $ext -Force | Out-Null
$pkgF = Join-Path $ext 'cisco-secure-client-linux64-5.1.tar.gz'; [IO.File]::WriteAllText($pkgF, 'paket1')
$profF = Join-Path $ext 'profil.xml'; [IO.File]::WriteAllText($profF, '<AnyConnectProfile/>')
$rp = Import-TcmCiscoFile $P $pkgF
Check 'Cisco-Paket nach data\cisco kopiert (relativ)' ($rp -eq 'cisco\cisco-secure-client-linux64-5.1.tar.gz' -and (Test-Path (Join-Path $P.Data $rp)))
Check 'Gleiche Datei erneut -> derselbe Eintrag' ((Import-TcmCiscoFile $P $pkgF) -eq $rp)
[IO.File]::WriteAllText($pkgF, 'paket2')
Check 'Anderer Inhalt -> -1 angehaengt (.tar.gz bleibt)' ((Import-TcmCiscoFile $P $pkgF) -eq 'cisco\cisco-secure-client-linux64-5.1-1.tar.gz')
$rprof = Import-TcmCiscoFile $P $profF
$v1 = New-TcmConnection -Name 'VPN-A' -Server 'a.example.com' -CiscoEnabled $true -VpnAddress 'vpn.example.com' -CiscoPackage $rp -CiscoProfile $rprof
$v2 = New-TcmConnection -Name 'VPN-B' -Server 'b.example.com' -CiscoEnabled $true -VpnAddress 'vpn2.example.com' -CiscoPackage $rp -CiscoProfile $rprof
Check 'Cisco-Verbindung mit Dateien gueltig' ((Test-TcmConnection -Paths $P -Connection $v1).Count -eq 0) ((Test-TcmConnection -Paths $P -Connection $v1) -join ' | ')
$pv = ConvertTo-TcmPreset -Paths $P -Connections @($c1, $v1)
Check 'Preset: Cisco aus der Verbindung, Pfad aufgeloest' ($pv.CiscoEnabled -and $pv.VpnAddress -eq 'vpn.example.com' -and (Test-Path -LiteralPath $pv.CiscoPackage))
Check 'Preset: unterschiedliche Cisco-Einstellungen abgelehnt' (Throws { ConvertTo-TcmPreset -Paths $P -Connections @($v1, $v2) } '*Cisco*')

# ------------------------------------------------------------------ 4. Vom Stick uebernehmen
Write-Host "`n== 4. Verbindungen vom Stick uebernehmen"
$stickCisco = Join-Path $work 'stick\payload\cisco'; New-Item -ItemType Directory -Path $stickCisco -Force | Out-Null
Copy-Item -LiteralPath $profF -Destination $stickCisco; [IO.File]::WriteAllText((Join-Path $stickCisco 'paket.deb'), 'deb')
$stick = [pscustomobject]@{ RdpName = ''; RdpServer = 'firmen-pc.local'; RdpDomain = 'FIRMA'; RdpClient = 'freerdp'; RdpLogin = 'remember'; RdpUser = ''
    RdpPassword = ''; RdpPasswordB64 = ''; RdpCertIgnore = $false; CiscoEnabled = $true; VpnAddress = 'vpn.example.com'
    CiscoPackage = (Join-Path $stickCisco 'paket.deb'); CiscoProfile = (Join-Path $stickCisco 'profil.xml')
    RdpExtra = @([pscustomobject]@{ RdpName = 'Labor'; RdpServer = '192.0.2.20'; RdpDomain = ''; RdpLogin = 'auto'; RdpUser = 'lab'; RdpPassword = ''; RdpPasswordB64 = 'Z2VoZWlt'; RdpCertIgnore = $true }) }
$imp = Import-TcmStickConnections -Paths $P -Settings $stick -Existing $back
Check 'Gleiche Verbindung (Server/Domaene/Anmeldung) uebersprungen' ($imp.Skipped -eq 1 -and $imp.Added.Count -eq 1)
$lab = $imp.Added[0]
Check 'Uebernommen: Name, Anmeldung, Zertifikat, Cisco' ($lab.Name -eq 'Labor' -and $lab.Login -eq 'auto' -and $lab.CertIgnore -and $lab.CiscoEnabled -and $lab.CiscoPackage -eq 'cisco\paket.deb')
Check 'Uebernommen: KEIN Passwort' (-not ($lab.PSObject.Properties.Name -match '(?i)passw'))
$imp2 = Import-TcmStickConnections -Paths $P -Settings $stick -Existing @()
Check 'Ohne Namen auf dem Stick -> Name wie im Kiosk-Menue' ($imp2.Added[0].Name -eq (Get-TcRdpConnLabel ([pscustomobject]@{ Nr = 1; Name = '' })))

# ------------------------------------------------------------------ 5. Adminrechte nur fuers Schreiben
Write-Host "`n== 5. Adminrechte nur fuer das Schreiben auf den Stick"
$cfgPlain = ConvertTo-TcmPreset -Paths $P -Connections @($c1, $c2)
$cfgPlain.DiskNumber = 3; $cfgPlain.AdminPassword = 'Admin-Klartext-1'; $cfgPlain.UserPassword = 'User-Klartext-2'; $cfgPlain.RdpExtra[0].RdpPassword = 'Win-Klartext-3'
$w = ConvertTo-TcWorkerCfg $cfgPlain
$wj = $w | ConvertTo-Json -Depth 8
Check 'Auftrag an den Hilfsprozess: kein Klartext-Passwort' ($wj -notmatch 'Klartext')
Check 'Auftrag: Hashes und Base64 statt Klartext' ($w.AdminPasswordHash -like '$6$*' -and $w.UserPasswordHash -like '$6$*' -and $w.RdpExtra[0].RdpPasswordB64 -eq [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('Win-Klartext-3')))
Check 'Original bleibt unveraendert (Fenster)' ($cfgPlain.AdminPassword -eq 'Admin-Klartext-1')
# Ohne Adminrechte leiten alle schreibenden Funktionen an Invoke-TcElevated weiter - mit bereinigter Konfiguration
$env:TC_TEST_ADMIN = '0'
$origElev = ${function:Invoke-TcElevated}; $origRoot = ${function:ConvertTo-TcDataRoot}; $script:Captured = @()
function Invoke-TcElevated { param([string]$Call, [object[]]$Arguments = @()) $script:Captured += [pscustomobject]@{ Call = $Call; Json = ($Arguments | ConvertTo-Json -Depth 8) }; 'ERHOEHT' }
$dr = Join-Path $work 'data'; New-Item -ItemType Directory -Path $dr -Force | Out-Null
function ConvertTo-TcDataRoot { param($DataRoot) $DataRoot }
$rd = New-TcPrivateTempDir 'tc-test-restore' -AllowAdmins
$r1 = Invoke-TcBuild -Cfg $cfgPlain
$r2 = Invoke-TcStickUpdate -DataRoot $dr -Cfg $cfgPlain
$r3 = Invoke-TcRebuild -DataRoot $dr
$r4 = Invoke-TcBuildFromBackup -Cfg $cfgPlain -RestoreDir $rd
Check 'Invoke-TcBuild ohne Admin -> Hilfsprozess' ($r1 -eq 'ERHOEHT' -and $script:Captured[0].Call -like 'Invoke-TcBuild *')
Check 'Invoke-TcStickUpdate ohne Admin -> Hilfsprozess' ($r2 -eq 'ERHOEHT' -and $script:Captured[1].Call -like 'Invoke-TcStickUpdate *')
Check 'Invoke-TcRebuild ohne Admin -> ganz im Hilfsprozess' ($r3 -eq 'ERHOEHT' -and $script:Captured[2].Call -like 'Invoke-TcRebuild *')
Check 'Invoke-TcBuildFromBackup ohne Admin -> Hilfsprozess, Ordner danach geloescht' ($r4 -eq 'ERHOEHT' -and $script:Captured[3].Call -like 'Invoke-TcBuildFromBackup *' -and -not (Test-Path -LiteralPath $rd))
Check 'Kein Klartext-Passwort in irgendeinem Auftrag' (-not (@($script:Captured | Where-Object { $_.Json -match 'Klartext' }).Count))
Set-Item Function:\Invoke-TcElevated $origElev; Set-Item Function:\ConvertTo-TcDataRoot $origRoot
$env:TC_TEST_ADMIN = $null
Check 'Invoke-TcElevated wieder das Original' ((Get-Command Invoke-TcElevated).ScriptBlock.ToString() -match 'Start-Process')
# Privater Auftragsordner: nur Benutzer (+ Administratoren), keine Vererbung
$pd = New-TcPrivateTempDir 'tc-test-acl' -AllowAdmins
$acl = Get-Acl -LiteralPath $pd
$ids = @($acl.Access | ForEach-Object { $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value })
$me = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
Check 'Auftragsordner: nur ich und Administratoren, nicht vererbt' ($acl.AreAccessRulesProtected -and ($ids | Sort-Object -Unique).Count -le 2 -and $ids -contains $me -and $ids -contains 'S-1-5-32-544' -and $ids -notcontains 'S-1-5-32-545' -and $ids -notcontains 'S-1-1-0') ($ids -join ',')
Remove-Item -LiteralPath $pd -Recurse -Force
# Echter Hilfsprozess (ohne UAC: TC_ELEVATE_TEST=1): Log, Fortschritt, Ergebnis, Fehler, Aufraeumen
$env:TC_ELEVATE_TEST = '1'
$before = @(Get-ChildItem $env:TEMP -Directory -Filter 'tc-admin-*').Count
$script:TcSync = [hashtable]::Synchronized(@{ Log = New-Object System.Collections.Concurrent.ConcurrentQueue[string]; Percent = 0; Status = '' })
$res = Invoke-TcElevated -Call 'Write-TcLog ("Server " + $args[0].RdpServer); Set-TcProgress 42 "halb"; Start-Sleep -Milliseconds 800; "Fertig-OK"' -Arguments @(, $w)
$logs = @(); $x = $null; while ($script:TcSync.Log.TryDequeue([ref]$x)) { $logs += $x }
Check 'Hilfsprozess: Ergebnis zurueck' ($res -eq 'Fertig-OK') "$res"
Check 'Hilfsprozess: Log kommt im Fenster an' (@($logs -match 'Server firmen-pc.local').Count -eq 1 -and @($logs -match 'Fordere Adminrechte an').Count -eq 1) ($logs -join ' | ')
Check 'Hilfsprozess: Fortschritt kommt an' ($script:TcSync.Percent -eq 42 -and $script:TcSync.Status -eq 'halb')
$script:TcSync = $null
Check 'Hilfsprozess: Fehler wird als Ausnahme gemeldet' (Throws { Invoke-TcElevated -Call 'throw "kaputt im Hilfsprozess"' } '*kaputt im Hilfsprozess*')
Check 'Hilfsprozess: als Admin geltend (keine Schleife)' ((Invoke-TcElevated -Call 'Test-TcAdmin') -eq $true)
Check 'Auftragsordner danach geloescht' (@(Get-ChildItem $env:TEMP -Directory -Filter 'tc-admin-*').Count -eq $before)
$env:TC_ELEVATE_TEST = $null; $env:TC_TEST_ADMIN = $null

# ------------------------------------------------------------------ 6. Selbstaktualisierung
Write-Host "`n== 6. Selbstaktualisierung"
function New-FakeApp([string]$Dir, [string]$Ver) {
    New-Item -ItemType Directory -Path $Dir -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $Dir 'Build-ThinClientStick.ps1'), "function Get-TcVersion { '$Ver' }")
    [IO.File]::WriteAllText((Join-Path $Dir 'ThinClientManager.ps1'), "# $Ver")
}
$PP = Get-TcmPaths -Root $tcmDir
New-FakeApp (Join-Path $tcmDir 'app') '0.6.0'
New-Item -ItemType Directory -Path (Join-Path $tcmDir 'data') -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $tcmDir 'data\connections.json'), '{"x":1}')
$central = Join-Path $work 'zentral'
New-FakeApp (Join-Path $central 'ThinClientManager\app') '9.1.0'
Set-Content -LiteralPath (Join-Path $central 'ThinClientManager\Start.cmd') -Value 'rem neu'
$u = Find-TcmUpdate -Settings ([pscustomobject]@{ SyncPath = $central })
Check 'Zentraler Ordner neuer -> Angebot' ($u -and $u.Source -eq 'zentral' -and $u.Version -eq '9.1.0')
Check 'Zentraler Ordner gleich/aelter -> nichts' ($null -eq (Find-TcmUpdate -Settings ([pscustomobject]@{ SyncPath = (Join-Path $work 'gibtsnicht') })))
Check 'Nicht portabel -> Selbstaktualisierung verweigert' (Throws { Install-TcmApp -Paths $P -From $u.Path } '*portablen*')
$v = Install-TcmApp -Paths $PP -From $u.Path
Check 'Aus dem zentralen Ordner aktualisiert' ($v -eq '9.1.0' -and (Get-TcmAppVersion (Join-Path $tcmDir 'app')) -eq '9.1.0')
Check 'data\ bleibt unberuehrt' ([IO.File]::ReadAllText((Join-Path $tcmDir 'data\connections.json')) -eq '{"x":1}')
Check 'Start.cmd mit aktualisiert, keine Reste app.neu/app.alt' ((Get-Content (Join-Path $tcmDir 'Start.cmd') -Raw) -match 'neu' -and -not (Test-Path (Join-Path $tcmDir 'app.neu')) -and -not (Test-Path (Join-Path $tcmDir 'app.alt')))
Check 'Ungueltige Quelle -> nichts geaendert' ((Throws { Install-TcmApp -Paths $PP -From $ext } '*Keine gueltige*') -and (Get-TcmAppVersion (Join-Path $tcmDir 'app')) -eq '9.1.0')
# GitHub-Weg: ZIP mit ThinClientManager\app, Pruefsumme Pflicht
$zsrc = Join-Path $work 'zsrc'
New-FakeApp (Join-Path $zsrc 'ThinClientManager\app') '9.2.0'; Set-Content -LiteralPath (Join-Path $zsrc 'ThinClientManager\Start.cmd') -Value 'rem 920'
$zip = Join-Path $work 'xubuntu-thinclient-builder-v9.2.0.zip'
Compress-Archive -Path (Join-Path $zsrc 'ThinClientManager') -DestinationPath $zip
$sha = (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash.ToLower()
$relBad = [pscustomobject]@{ Tag = 'v9.2.0'; Name = 'xubuntu-thinclient-builder-v9.2.0.zip'; Url = $zip; Digest = 'sha256:' + ('0' * 64) }
Check 'Falsche Pruefsumme -> abgelehnt' (Throws { Update-TcmSelf -Paths $PP -Update ([pscustomobject]@{ Source = 'GitHub'; Version = '9.2.0'; Release = $relBad }) } '*Pruefsumme*stimmt nicht*')
Check 'Falsche Pruefsumme -> app unveraendert' ((Get-TcmAppVersion (Join-Path $tcmDir 'app')) -eq '9.1.0')
$relNone = [pscustomobject]@{ Tag = 'v9.2.0'; Name = 'x.zip'; Url = $zip; Digest = '' }
Check 'Ohne Pruefsumme -> abgelehnt' (Throws { Update-TcmSelf -Paths $PP -Update ([pscustomobject]@{ Source = 'GitHub'; Version = '9.2.0'; Release = $relNone }) } '*keine Pruefsumme*')
$relOk = [pscustomobject]@{ Tag = 'v9.2.0'; Name = 'xubuntu-thinclient-builder-v9.2.0.zip'; Url = $zip; Digest = "sha256:$sha" }
$v = Update-TcmSelf -Paths $PP -Update ([pscustomobject]@{ Source = 'GitHub'; Version = '9.2.0'; Release = $relOk })
Check 'Richtige Pruefsumme -> aktualisiert' ($v -eq '9.2.0' -and (Get-TcmAppVersion (Join-Path $tcmDir 'app')) -eq '9.2.0')

# ------------------------------------------------------------------ 7. Start.cmd
Write-Host "`n== 7. Start.cmd"
$sc = Join-Path $repo 'src\manager\Start.cmd'
$b = [IO.File]::ReadAllBytes($sc)
Check 'Start.cmd: nur ASCII' (@($b | Where-Object { $_ -gt 127 }).Count -eq 0)
$st = [Text.Encoding]::ASCII.GetString($b)
Check 'Start.cmd: CRLF' (($st -split "`r`n").Count -eq ($st -split "`n").Count)
foreach ($case in 'ok', 'allsigned', 'missing') {
    $d = Join-Path $work "start $case"; New-Item -ItemType Directory -Path $d -Force | Out-Null
    Copy-Item -LiteralPath $sc -Destination $d
    if ($case -ne 'missing') {
        New-Item -ItemType Directory -Path (Join-Path $d 'app\src') -Force | Out-Null
        Set-Content -LiteralPath (Join-Path $d 'app\ThinClientManager.ps1') -Value '#'; Set-Content -LiteralPath (Join-Path $d 'app\src\x.ps1') -Value '#'
        foreach ($f in Get-ChildItem -LiteralPath (Join-Path $d 'app') -Recurse -File) { Set-Content -LiteralPath $f.FullName -Stream Zone.Identifier -Value "[ZoneTransfer]`r`nZoneId=3" }
    }
    $env:TCSTART_TEST_DRYRUN = '1'; if ($case -eq 'allsigned') { $env:TCSTART_TEST_POLICY = 'AllSigned' }
    $out = cmd.exe /c "echo.| `"$d\Start.cmd`"" 2>&1 | Out-String; $rc = $LASTEXITCODE
    $env:TCSTART_TEST_DRYRUN = $null; $env:TCSTART_TEST_POLICY = $null
    $blocked = @(Get-ChildItem -LiteralPath $d -Recurse -File | Where-Object { Get-Item -LiteralPath $_.FullName -Stream Zone.Identifier -ErrorAction SilentlyContinue })
    switch ($case) {
        'ok' { Check 'Start.cmd: app entsperrt und gestartet (Ordner mit Leerzeichen)' ($rc -eq 0 -and $blocked.Count -eq 0 -and $out -match 'START ".*app\\ThinClientManager.ps1"') $out }
        'ok' { Check 'Start.cmd: Richtlinienpruefung ohne Fehler, auch aus PowerShell 7 gestartet (PSModulePath)' ($out -notmatch 'Get-ExecutionPolicy') $out }
        'allsigned' { Check 'Start.cmd: AllSigned -> Meldung, Code 3, nichts entsperrt' ($rc -eq 3 -and $out -match 'DIGITAL SIGNIERTE' -and $blocked.Count -gt 0) $out }
        'missing' { Check 'Start.cmd: app fehlt -> Meldung, Code 2' ($rc -eq 2 -and $out -match 'vollstaendig entpacken') $out }
    }
}
# Vom Netzlaufwerk: \\localhost\<Laufwerk>$ (Admin-Freigabe) - nur wenn erreichbar
$unc = '\\localhost\' + $work.Substring(0, 1) + '$' + $work.Substring(2)
if (Test-Path -LiteralPath $unc) {
    $env:TCSTART_TEST_DRYRUN = '1'
    $out = cmd.exe /c "echo.| `"$unc\start ok\Start.cmd`"" 2>&1 | Out-String; $rc = $LASTEXITCODE
    $env:TCSTART_TEST_DRYRUN = $null
    Check 'Start.cmd vom UNC-Pfad' ($rc -eq 0 -and $out -match [regex]::Escape("START `"$unc\start ok\app\ThinClientManager.ps1`"")) $out
    $pu = Get-TcmPaths -Root "$unc\TCM"
    Check 'Pfade vom UNC-Pfad: portabel, Daten auf der Freigabe' ($pu.Portable -and $pu.Data -eq "$unc\TCM\data")
} else { Write-Host "SKIP Start vom UNC-Pfad: $unc nicht erreichbar (Admin-Freigabe braucht Adminrechte) - nur Pfadlogik geprueft" -ForegroundColor Yellow
    Check 'Pfade mit UNC-Schreibweise' ((Get-TcmPaths -Root '\\server\freigabe\TCM').Data -eq '\\server\freigabe\TCM\data') }

# ------------------------------------------------------------------ 8. Werkzeuge, Tresor, Inventar, Import (v0.6.0)
Write-Host "`n== 8. Werkzeuge mit Pruefsumme"
Check 'Write-TcmFile: zweites Speichern derselben Datei (PS 5.1: Replace mit Backup-Pfad null)' $(try { $wf = Join-Path $work 'w.json'; Write-TcmFile $wf 'a'; Write-TcmFile $wf 'b'; ([IO.File]::ReadAllText($wf) -eq 'b') -and -not @(Get-ChildItem -LiteralPath $work -Filter 'w.json.tmp*').Count } catch { $false })
$fakeSrc = Join-Path $work 'fake-tool'; New-Item -ItemType Directory -Path (Join-Path $fakeSrc 'Tool') -Force | Out-Null
Set-Content -LiteralPath (Join-Path $fakeSrc 'Tool\tool.exe') -Value 'x'
$fakeZip = Join-Path $work 'tool.zip'; Compress-Archive -Path (Join-Path $fakeSrc 'Tool') -DestinationPath $fakeZip
$tdir = Join-Path $work 'tools'
$bad = [pscustomobject]@{ Name = 'Test'; Version = '1'; File = 'tool.zip'; SizeMB = 1; Url = $fakeZip; Sha256 = ('0' * 64); Dir = 'tool-1'; Exe = 'Tool\tool.exe' }
Check 'Werkzeug mit falscher Pruefsumme wird abgelehnt' (Throws { Get-TcmTool -Name OpenSSH -ToolsDir $tdir -Tool $bad } '*Pruefsumme*')
Check 'Falsche Pruefsumme: nichts entpackt, keine Reste in tools\' (-not (Test-Path -LiteralPath (Join-Path $tdir 'tool-1')) -and -not @(Get-ChildItem -LiteralPath $tdir -ErrorAction SilentlyContinue).Count)
$good = $bad.PSObject.Copy(); $good.Sha256 = (Get-FileHash -LiteralPath $fakeZip -Algorithm SHA256).Hash
$exe = Get-TcmTool -Name OpenSSH -ToolsDir $tdir -Tool $good
Check 'Werkzeug mit richtiger Pruefsumme: entpackt nach tools\<name>' ($exe -eq (Join-Path $tdir 'tool-1\Tool\tool.exe') -and (Test-Path -LiteralPath $exe))
Check 'Werkzeug-Tabelle: KeePassXC und OpenSSH mit fester SHA-256 von GitHub' (($script:TcmTools.Values | Where-Object { $_.Sha256 -match '^[0-9A-F]{64}$' -and $_.Url -match '^https://github\.com/(keepassxreboot|PowerShell)/' }).Count -eq 2)

Write-Host "`n== 9. Tresor (keepassxc-cli)"
$kpxTools = Join-Path $env:LOCALAPPDATA 'xubuntu-thinclient-builder\test-tools'     # bleibt zwischen Testlaeufen (ca. 70 MB)
$cli = $null
try { $cli = Get-TcmTool -Name KeePassXC -ToolsDir $kpxTools } catch { Write-Host "SKIP Tresor-Tests: KeePassXC nicht verfuegbar ($($_.Exception.Message))" -ForegroundColor Yellow }
if ($cli) {
    $vroot = Join-Path $work 'mit Leerzeichen'          # Pfade mit Leerzeichen -> Quoting der Kommandozeile
    $VP = Get-TcmPaths -Root $vroot
    $marker = 'Mst-' + [guid]::NewGuid().ToString('N').Substring(0, 12) + '-Ünï'
    $script:TcLogFile = Join-Path $work 'manager-test.log'
    # Prozessliste waehrend der Tresor-Aufrufe mitschreiben (eigener Runspace)
    $watch = [powershell]::Create()
    [void]$watch.AddScript({ param($stopFile) $seen = @(); while (-not (Test-Path $stopFile)) { foreach ($q in @(Get-CimInstance Win32_Process -Filter "Name='keepassxc-cli.exe'" -ErrorAction SilentlyContinue)) { $seen += [string]$q.CommandLine }; Start-Sleep -Milliseconds 40 }; , $seen }).AddArgument((Join-Path $work 'stop-watch'))
    $wh = $watch.BeginInvoke()
    $allArgs = @()
    New-TcmVault -Paths $VP -Password (ConvertTo-TcmSecure $marker) -Cli $cli; $allArgs += $script:TcmKpxArgs
    Check 'Tresor angelegt (data\tresor.kdbx) und entsperrt' ((Test-Path -LiteralPath (Get-TcmVaultPath $VP)) -and (Test-TcmVaultOpen))
    Check 'Tresor: Gruppen ThinClients und Verbindungen' ((Invoke-TcmVault -Command 'ls').Out -match 'ThinClients/' -and (Invoke-TcmVault -Command 'ls').Out -match 'Verbindungen/')
    Close-TcmVault
    Check 'Falsches Master-Passwort: Fehler, bleibt gesperrt' ((Throws { Open-TcmVault -Paths $VP -Password (ConvertTo-TcmSecure 'falsch-falsch-falsch') -Cli $cli } '*Master-Passwort falsch*') -and -not (Test-TcmVaultOpen))
    Open-TcmVault -Paths $VP -Password (ConvertTo-TcmSecure $marker) -Cli $cli; $allArgs += $script:TcmKpxArgs
    $cpw = 'Wïndows Pässwort "mit" Zeichen \ 1'
    Set-TcmVaultSecret -Entry (Get-TcmConnEntry 'Lager/Halle 2') -UserName 'max' -Password (ConvertTo-TcmSecure $cpw); $allArgs += $script:TcmKpxArgs
    Check 'Verbindungs-Passwort: Eintrag Verbindungen/<name>, "/" ersetzt' ((Get-TcmConnEntry 'Lager/Halle 2') -eq 'Verbindungen/Lager_Halle 2')
    Check 'Verbindungs-Passwort: zurueckgelesen wie gespeichert (Umlaute, Anfuehrungszeichen)' ((ConvertFrom-TcmSecure (Get-TcmVaultSecret (Get-TcmConnEntry 'Lager/Halle 2'))) -eq $cpw)
    Rename-TcmVaultEntry (Get-TcmConnEntry 'Lager/Halle 2') 'Lager'
    Check 'Verbindungs-Passwort: Umbenennen' ((Test-TcmVaultEntry 'Verbindungen/Lager') -and -not (Test-TcmVaultEntry 'Verbindungen/Lager_Halle 2'))
    Remove-TcmVaultEntry 'Verbindungen/Lager'
    Check 'Verbindungs-Passwort: Loeschen' (-not (Test-TcmVaultEntry 'Verbindungen/Lager'))
    $pre = ConvertTo-TcmPreset -Paths $VP -Connections @((New-TcmConnection -Name 'A' -Server 'a.example.com' -Login 'auto' -User 'u'), (New-TcmConnection -Name 'B' -Server 'b.example.com' -Login 'auto' -User 'v')) -PasswordsB64 @{ A = 'QUE='; B = 'QkI=' }
    Check 'Neuer Stick: Passwoerter aus dem Tresor als Base64 vorbelegt (Haupt- und weitere Verbindung)' ($pre.RdpPasswordB64 -eq 'QUE=' -and $pre.RdpExtra[0].RdpPasswordB64 -eq 'QkI=' -and -not $pre.RdpPassword)

    Write-Host "`n== 10. Import vom Stick (Inventar + Tresor, Loeschen erst nach Pruefung)"
    $kg = Join-Path $env:SystemRoot 'System32\OpenSSH\ssh-keygen.exe'
    if (-not (Test-Path -LiteralPath $kg)) { $kg = Join-Path (Get-TcmSshDir -ToolsDir $kpxTools) 'ssh-keygen.exe' }
    $stick = Join-Path $work 'stick'
    $mkReport = {
        param([string]$Name, [string]$Date = '2026-12-01 10:00:00', [string]$Mac = 'aa:bb:cc:dd:ee:01', [switch]$WrongFp)
        $d = Join-Path $stick "reports\$Name"; New-Item -ItemType Directory -Path (Join-Path $d 'logs') -Force | Out-Null
        $k = Join-Path $d 'admin_ed25519'
        & $kg -q -t ed25519 -N '""' -C "admin@$Name" -f $k | Out-Null
        if (-not (Test-Path -LiteralPath $k)) { & $kg -q -t ed25519 -N '' -C "admin@$Name" -f $k | Out-Null }
        $fp = ((& $kg -l -f "$k.pub") -split ' ')[1]
        if ($WrongFp) { $fp = 'SHA256:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' }
        $rep = @("=================== THIN-CLIENT-INSTALLATIONSREPORT ===================", "Datum             : $Date CET", "Hostname          : $Name",
            "IP-Adresse (LAN)  : 192.0.2.50   (per DHCP - kann sich aendern)", "MAC-Adresse       : $Mac (enp1s0)", "Hersteller        : Beispiel", "Modell            : TC 1",
            "Seriennummer      : ", "CPU               : Test-CPU (4 Threads)", "Bootmodus         : UEFI (Secure Boot an)",
            "SSH-Host-Key      : 256 SHA256:hostkeyED25519 root@xubuntu (ED25519)", "                    256 SHA256:hostkeyECDSA root@xubuntu (ECDSA)",
            "Admin-Schluessel  : 256 $fp admin@$Name (ED25519)", "Nur-Lesen-Modus   : aus", "Stick-Build       : 1 vom 2026-12-01 (Builder v0.6.0)", "=====")
        [IO.File]::WriteAllText((Join-Path $d 'report.txt'), ($rep -join "`r`n") + "`r`n")
        Set-Content -LiteralPath (Join-Path $d 'status.txt') -Value 'ERFOLGREICH (test)'
        Set-Content -LiteralPath (Join-Path $d 'known_hosts') -Value "$Name ssh-ed25519 AAAAtest"
        Set-Content -LiteralPath (Join-Path $d 'connect.cmd') -Value '@echo off'
        Set-Content -LiteralPath (Join-Path $d 'logs\install.log') -Value 'log'
        return $d
    }
    $sticks = @([pscustomobject]@{ DataRoot = $stick })
    $d1 = & $mkReport 'tc-test-01'
    $orig = [IO.File]::ReadAllBytes((Join-Path $d1 'admin_ed25519'))
    $fpKg = ((& $kg -l -f (Join-Path $d1 'admin_ed25519.pub')) -split ' ')[1]
    Check 'Fingerprint aus dem privaten Schluessel = ssh-keygen -l' ((Get-TcmKeyFingerprint $orig) -eq $fpKg) "$(Get-TcmKeyFingerprint $orig) / $fpKg"
    $inf = ConvertFrom-TcmReport ([IO.File]::ReadAllText((Join-Path $d1 'report.txt')))
    Check 'Report: leeres Feld greift nicht in die naechste Zeile (Seriennummer)' ($inf.Hardware.Serial -eq '' -and $inf.Hardware.Cpu -eq 'Test-CPU (4 Threads)')
    Check 'Report: Host-Keys (Folgezeilen), MAC, Datum' ($inf.Fingerprints.HostKeys.Count -eq 2 -and $inf.Mac -eq 'aa:bb:cc:dd:ee:01' -and $inf.InstalledAt -eq '2026-12-01 10:00:00')
    $n = Find-TcmNewReports -Paths $VP -Sticks $sticks
    Check 'Neuer Report wird erkannt (mit Schluessel)' (@($n).Count -eq 1 -and $n[0].HasKey -and $n[0].Hostname -eq 'tc-test-01')
    # a) Tresor gesperrt -> nichts geloescht
    Close-TcmVault
    $r = Import-TcmReport -Paths $VP -Dir $d1
    Check 'Import bei gesperrtem Tresor: Fehler, Schluessel und connect.cmd bleiben' (-not $r.Ok -and (Test-Path (Join-Path $d1 'admin_ed25519')) -and (Test-Path (Join-Path $d1 'connect.cmd'))) $r.Message
    Open-TcmVault -Paths $VP -Password (ConvertTo-TcmSecure $marker) -Cli $cli
    # b) Pruefung scheitert (Inhalt aus dem Tresor weicht ab) -> nichts geloescht
    $env:TC_MANAGER_TEST_CORRUPT_EXPORT = '1'
    $r = Import-TcmReport -Paths $VP -Dir $d1
    $env:TC_MANAGER_TEST_CORRUPT_EXPORT = $null
    Check 'Import: Pruefung scheitert -> Meldung, Schluessel und connect.cmd bleiben auf dem Stick' (-not $r.Ok -and $r.Message -match 'Pruefung fehlgeschlagen' -and ([Convert]::ToBase64String([IO.File]::ReadAllBytes((Join-Path $d1 'admin_ed25519'))) -eq [Convert]::ToBase64String($orig)) -and (Test-Path (Join-Path $d1 'connect.cmd'))) $r.Message
    # c) Schluessel passt nicht zum Report
    $d2 = & $mkReport 'tc-test-02' -WrongFp
    $r = Import-TcmReport -Paths $VP -Dir $d2
    Check 'Import: Schluessel passt nicht zum Report -> nichts geloescht' (-not $r.Ok -and $r.Message -match 'passt nicht' -and (Test-Path (Join-Path $d2 'admin_ed25519'))) $r.Message
    # d) Erfolg
    $r = Import-TcmReport -Paths $VP -Dir $d1
    Check 'Import: erfolgreich' ($r.Ok -and $r.KeyDeleted) $r.Message
    Check 'Import: privater Schluessel und connect.cmd auf dem Stick geloescht, Hinweisdatei da' (-not (Test-Path (Join-Path $d1 'admin_ed25519')) -and -not (Test-Path (Join-Path $d1 'connect.cmd')) -and (Test-Path (Join-Path $d1 'UEBERNOMMEN.txt')))
    $back = Get-TcmVaultAttachment -Entry 'ThinClients/tc-test-01' -Name 'admin_ed25519'
    Check 'Import: Schluessel im Tresor byte-genau wie vom Stick' ($back -and [Convert]::ToBase64String($back) -eq [Convert]::ToBase64String($orig))
    Check 'Import: known_hosts im Tresor' ([bool](Get-TcmVaultAttachment -Entry 'ThinClients/tc-test-01' -Name 'known_hosts'))
    $inv = Read-TcmInventory $VP 'tc-test-01'
    Check 'Inventar: data\clients\<geraet>.json mit Hardware, Version, Bootmodus, KeyInVault' ($inv.KeyInVault -and $inv.Version -eq '0.6.0' -and $inv.BootMode -match 'UEFI' -and $inv.Hardware.Model -eq 'TC 1' -and $inv.KeyFingerprint -eq $fpKg)
    Check 'Inventar: Report und Logs als Dateien daneben, OHNE privaten Schluessel' ((Test-Path (Join-Path $VP.Data 'clients\tc-test-01\report.txt')) -and (Test-Path (Join-Path $VP.Data 'clients\tc-test-01\logs\install.log')) -and -not (Test-Path (Join-Path $VP.Data 'clients\tc-test-01\admin_ed25519')))
    $privInData = @(Get-ChildItem -LiteralPath $VP.Data -Recurse -File | Where-Object { $_.Extension -ne '.kdbx' -and [IO.File]::ReadAllText($_.FullName) -match 'PRIVATE KEY' })
    Check 'Kein privater Schluessel im Klartext unter data\' ($privInData.Count -eq 0) (@($privInData | ForEach-Object { $_.FullName }) -join ', ')
    $list = Get-TcmInventory $VP
    Check 'Inventarliste: Geraet mit Schluessel im Tresor' (@($list | Where-Object { $_.Id -eq 'tc-test-01' -and $_.Login -and $_.Source -eq 'Inventar' }).Count -eq 1)
    $n = Find-TcmNewReports -Paths $VP -Sticks $sticks
    Check 'Nach dem Import: nur noch der fehlerhafte Report gilt als neu' (@($n | Where-Object { $_.Hostname -eq 'tc-test-01' }).Count -eq 0 -and @($n | Where-Object { $_.Hostname -eq 'tc-test-02' }).Count -eq 1)
    # e) gleicher Name, andere MAC / aelterer Report
    $d3 = & $mkReport 'tc-test-03' -Date '2026-12-05 10:00:00'
    [void](Import-TcmReport -Paths $VP -Dir $d3)
    Remove-Item -LiteralPath $d3 -Recurse -Force
    $d3 = & $mkReport 'tc-test-03' -Date '2026-12-06 10:00:00' -Mac 'aa:bb:cc:dd:ee:99'
    $r = Import-TcmReport -Paths $VP -Dir $d3
    Check 'Import: gleicher Name mit anderer MAC -> abgelehnt, nichts geloescht' (-not $r.Ok -and $r.Message -match 'anderer MAC' -and (Test-Path (Join-Path $d3 'admin_ed25519'))) $r.Message
    Remove-Item -LiteralPath $d3 -Recurse -Force
    $d3 = & $mkReport 'tc-test-03' -Date '2026-12-01 09:00:00'
    $r = Import-TcmReport -Paths $VP -Dir $d3
    Check 'Import: aelterer Report als im Inventar -> abgelehnt, nichts geloescht' (-not $r.Ok -and $r.Message -match 'aelter' -and (Test-Path (Join-Path $d3 'admin_ed25519'))) $r.Message
    Remove-Item -LiteralPath $d3 -Recurse -Force
    $d3 = & $mkReport 'tc-test-03' -Date '2026-12-07 10:00:00'
    $r = Import-TcmReport -Paths $VP -Dir $d3
    Check 'Import: Neuinstallation (neuerer Report, gleiche MAC) -> alter Stand im Archiv' ($r.Ok -and @(Get-ChildItem -LiteralPath (Join-Path $VP.Data 'clients-archiv') -Directory -Filter 'tc-test-03-*').Count -eq 1) $r.Message

    Write-Host "`n== 10b. Tailnet (v0.8.1): Report, Erreichbarkeit, Freigeben/Entfernen (API ersetzt), Regeln"
    Check 'Test-TcmTailnetIp: 100.64.0.1 und 100.127.255.254 ja, 100.63.x/100.128.x/192.0.2.1 nein' ((Test-TcmTailnetIp '100.64.0.1') -and (Test-TcmTailnetIp '100.127.255.254') -and -not (Test-TcmTailnetIp '100.63.1.1') -and -not (Test-TcmTailnetIp '100.128.0.1') -and -not (Test-TcmTailnetIp '192.0.2.1'))
    $dT = & $mkReport 'tc-tail-01' -Date '2026-12-08 10:00:00' -Mac 'aa:bb:cc:dd:ee:51'
    $nkT = 'nodekey:' + ('ab' * 32)
    Add-Content -LiteralPath (Join-Path $dT 'report.txt') -Value @('Tailscale         : an, verbunden - 100.101.102.103 (tc-tail-01)', 'Tailnet-Server    : tailscale.com (Tags: tag:thinclient)', "Tailnet-Geraet    : $nkT", 'Tailnet-IP        : 100.101.102.103')
    $infT = ConvertFrom-TcmReport ([IO.File]::ReadAllText((Join-Path $dT 'report.txt')))
    Check 'Report: Tailscale-Zeilen (Text, Server, Geraeteschluessel, Tailnet-IP)' ($infT.Tailnet.NodeKey -eq $nkT -and $infT.Tailnet.Ip -eq '100.101.102.103' -and $infT.Tailnet.Text -like 'an, verbunden*' -and $infT.Tailnet.Server -like 'tailscale.com*')
    Check 'Report ohne Tailscale: kein Tailnet-Eintrag' ($null -eq $inf.Tailnet)
    $r = Import-TcmReport -Paths $VP -Dir $dT
    $invT = Read-TcmInventory $VP 'tc-tail-01'
    Check 'Import: Tailnet-Angaben aus dem Report im Inventar (TailnetReport)' ($r.Ok -and $invT.TailnetReport.NodeKey -eq $nkT) $r.Message
    $cT = @((Get-TcmInventory $VP) | Where-Object { $_.Id -eq 'tc-tail-01' })[0]
    Check 'Geraeteliste (Uebersicht und Manager): Tailnet-IP aus dem Report' ($cT.TailnetIp -eq '100.101.102.103')
    $lst = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $lst.Start(); $port = $lst.LocalEndpoint.Port
    try { $re = Test-TcReach -Clients @([pscustomobject]@{ Id = 'tc-gibt-es-nicht-x9'; Ip = '192.0.2.1'; TailnetIp = '127.0.0.1' }) -TimeoutMs 800 -SshPort $port }
    finally { $lst.Stop() }
    Check 'Erreichbarkeit: LAN und Name nicht erreichbar -> Tailnet-IP wird versucht und genommen' ($re['tc-gibt-es-nicht-x9'].ok -and $re['tc-gibt-es-nicht-x9'].addr -eq '127.0.0.1') ($re['tc-gibt-es-nicht-x9'] | Out-String)

    # API ersetzen: jeder Aufruf wird mitgeschrieben, Antworten wie Tailscale/Headscale
    $script:Api = New-Object System.Collections.ArrayList
    $script:ApiDevices = @(
        [pscustomobject]@{ nodeId = 'nT1'; name = 'tc-tail-01.example.ts.net'; hostname = 'tc-tail-01'; addresses = @('100.101.102.103', 'fd7a::1'); nodeKey = $nkT; authorized = $false; connectedToControl = $true; lastSeen = $null; tags = @('tag:thinclient') },
        [pscustomobject]@{ nodeId = 'nX'; name = 'notebook.example.ts.net'; hostname = 'notebook'; addresses = @('100.64.0.5'); nodeKey = 'nodekey:' + ('cd' * 32); authorized = $true; connectedToControl = $true; lastSeen = $null; tags = @() },
        [pscustomobject]@{ nodeId = 'nU'; name = 'tc-ohne-tag.example.ts.net'; hostname = 'tc-ohne-tag'; addresses = @('100.64.0.9'); nodeKey = 'nodekey:' + ('ef' * 32); authorized = $false; connectedToControl = $false; lastSeen = '2026-12-01T10:00:00Z'; tags = @() },
        [pscustomobject]@{ nodeId = 'nL'; name = 'ohne-felder.example.ts.net'; hostname = 'ohne-felder'; addresses = @('100.64.0.10'); nodeKey = 'nodekey:' + ('01' * 32); authorized = $true; connectedToControl = $true })   # lastSeen/tags fehlen wie bei der echten API
    function Invoke-TcmTailnetApi {
        param([string]$Method, [string]$Url, [string]$Token, $Body, [string]$ContentType = 'application/json')
        [void]$script:Api.Add([pscustomobject]@{ Method = $Method; Url = $Url; Token = $Token; Body = $Body })
        if ($Url -like '*/oauth/token') { return [pscustomobject]@{ access_token = 'tok-123'; expires_in = 3600; scope = $script:ApiScope } }
        if ($Url -like '*/tailnet/-/devices') { return [pscustomobject]@{ devices = $script:ApiDevices } }
        if ($Url -like '*/api/v1/node') { return [pscustomobject]@{ nodes = @([pscustomobject]@{ id = '7'; name = 'tc-tail-01'; givenName = 'tc-tail-01'; ipAddresses = @('100.101.102.103'); nodeKey = $nkT; online = $true; tags = @('tag:thinclient') }) } }
        return $null
    }
    $script:ApiScope = 'devices:core'
    $secT = 'tskey-client-TESTSECRET-' + [guid]::NewGuid().ToString('N')
    $sT = Read-TcmSettings $VP
    Check 'Einstellungen: Tailnet-Standard (Tailscale, tag:thinclient)' ($sT.Tailnet.Server -eq '' -and $sT.Tailnet.Tags -eq 'tag:thinclient')
    $sT.Tailnet.ClientId = 'kXYZ123'; $sT.Tailnet.Tags = 'tag:thinclient, tag:tc-kunde-a'
    Save-TcmSettings $VP $sT
    $sT = Read-TcmSettings $VP
    Check 'Einstellungen: Client-ID und Tags gespeichert' ($sT.Tailnet.ClientId -eq 'kXYZ123' -and (Get-TcmTailnetConfig $sT).Tags.Count -eq 2)
    $sBad = Read-TcmSettings $VP; $sBad.Tailnet.Server = 'http://headscale.example.com'
    Check 'Einstellungen: Server ohne https abgelehnt' (Throws { Save-TcmSettings $VP $sBad } '*https://*')
    Check 'Ohne Secret im Tresor: klare Meldung' (Throws { Get-TcmTailnetToken (Get-TcmTailnetConfig $sT) } '*Kein Tailnet-Zugang*')
    Set-TcmVaultSecret -Entry $script:TcmTailnetEntry -UserName 'kXYZ123' -Password (ConvertTo-TcmSecure $secT)
    $stTs = Get-TcmTailnetState -Paths $VP -Settings $sT -Hostname 'tc-tail-01'
    $tokCall = @($script:Api | Where-Object { $_.Url -like '*/oauth/token' })[0]
    Check 'Tailscale: OAuth-Token per POST mit Client-ID, Secret aus dem Tresor, client_credentials' ($tokCall.Method -eq 'POST' -and $tokCall.Url -eq 'https://api.tailscale.com/api/v2/oauth/token' -and $tokCall.Body.client_id -eq 'kXYZ123' -and $tokCall.Body.client_secret -eq $secT -and $tokCall.Body.grant_type -eq 'client_credentials')
    Check 'Scope devices:core: gemerkt, keine Warnung' ($script:TcmTailnetScope -eq 'devices:core' -and -not (Get-TcmTailnetScopeWarning $script:TcmTailnetScope))
    Check 'Scope-Warnung: all und zusaetzliche Rechte -> zu viele Rechte' ((Get-TcmTailnetScopeWarning 'all') -like '*mehr Rechte als nötig*' -and (Get-TcmTailnetScopeWarning 'devices:core policy_file') -like '*mehr Rechte*')
    Check 'Scope-Warnung: nur lesen -> Freigeben/Entfernen gehen nicht; leer -> keine Warnung' ((Get-TcmTailnetScopeWarning 'devices:core:read') -like '*nur lesen*' -and -not (Get-TcmTailnetScopeWarning '') -and -not (Get-TcmTailnetScopeWarning 'devices:core:read devices:core'))
    $script:ApiScope = 'all'
    [void](Get-TcmTailnetToken (Get-TcmTailnetConfig $sT))
    Check 'Token mit Scope all: Warnung im Log, Secret nicht' ($script:TcmTailnetScope -eq 'all' -and ([IO.File]::ReadAllText($script:TcLogFile)) -match 'Tailnet: Der OAuth-Client hat mehr Rechte')
    $script:ApiScope = 'devices:core'
    Check 'Tailscale: Geraeteliste mit dem Token'(@($script:Api | Where-Object { $_.Url -eq 'https://api.tailscale.com/api/v2/tailnet/-/devices' -and $_.Token -eq 'tok-123' }).Count -eq 1)
    Check 'Zuordnung ueber den Geraeteschluessel aus dem Report' ($stTs.Found.Match -eq 'nodekey' -and $stTs.Found.Device.Id -eq 'nT1')
    $invT = Read-TcmInventory $VP 'tc-tail-01'
    Check 'Inventar: Stand im Tailnet mit Zeitstempel (wartet auf Freigabe)' ($invT.Tailnet.Found -and -not $invT.Tailnet.Authorized -and $invT.Tailnet.Ip -eq '100.101.102.103' -and $invT.Tailnet.At)
    $script:Api.Clear()
    Approve-TcmTailnetDevice -Paths $VP -Hostname 'tc-tail-01' -State $stTs
    $ap = @($script:Api)
    Check 'Freigeben: POST /device/<nodeId>/authorized {"authorized":true}' ($ap.Count -eq 1 -and $ap[0].Method -eq 'POST' -and $ap[0].Url -eq 'https://api.tailscale.com/api/v2/device/nT1/authorized' -and $ap[0].Body -eq '{"authorized":true}' -and $ap[0].Token -eq 'tok-123')
    Check 'Freigeben: im Inventar vermerkt' ((Read-TcmInventory $VP 'tc-tail-01').Tailnet.Authorized)
    $cfgT = Get-TcmTailnetConfig $sT
    $fU = Find-TcmTailnetDevice -Devices (Get-TcmTailnetDevices $cfgT 'tok-123') -Hostname 'tc-ohne-tag'
    Check 'Zuordnung nur ueber den Namen wird als solche gekennzeichnet' ($fU.Match -eq 'name')
    $stU = [pscustomobject]@{ Config = $cfgT; Token = 'tok-123'; Found = $fU }
    $script:Api.Clear()
    Check 'Geraet ohne Thin-Client-Tag: Freigeben verweigert, kein API-Aufruf' ((Throws { Approve-TcmTailnetDevice -Paths $VP -Hostname 'tc-tail-01' -State $stU } '*Tags*') -and $script:Api.Count -eq 0)
    Check 'Geraet ohne Thin-Client-Tag: Entfernen verweigert, kein API-Aufruf' ((Throws { Remove-TcmTailnetDevice -Paths $VP -Hostname 'tc-tail-01' -State $stU } '*Tags*') -and $script:Api.Count -eq 0)
    $dupA = [pscustomobject]@{ Id = 'a'; Name = 'tc-zwei.x'; Host = 'tc-zwei'; Ips = @('100.64.1.1'); NodeKey = ''; Tags = @('tag:thinclient') }; $dupB = [pscustomobject]@{ Id = 'b'; Name = 'tc-zwei-1.x'; Host = 'tc-zwei'; Ips = @('100.64.1.2'); NodeKey = ''; Tags = @('tag:thinclient') }
    Check 'Zwei Geraete mit gleichem Namen und ohne Schluessel/IP: keine Zuordnung' ($null -eq (Find-TcmTailnetDevice -Devices @($dupA, $dupB) -Hostname 'tc-zwei'))
    Remove-TcmTailnetDevice -Paths $VP -Hostname 'tc-tail-01' -State $stTs
    Check 'Entfernen: DELETE /device/<nodeId>, Inventar vermerkt' ($script:Api[-1].Method -eq 'DELETE' -and $script:Api[-1].Url -eq 'https://api.tailscale.com/api/v2/device/nT1' -and -not (Read-TcmInventory $VP 'tc-tail-01').Tailnet.Found)
    # Headscale
    $sH = Read-TcmSettings $VP; $sH.Tailnet.Server = 'https://headscale.example.com'; $sH.Tailnet.ClientId = ''
    $cfgH = Get-TcmTailnetConfig $sH
    $script:Api.Clear()
    $stH = Get-TcmTailnetState -Paths $VP -Settings $sH -Hostname 'tc-tail-01'
    Check 'Headscale: kein OAuth, API-Key als Token, GET /api/v1/node' ($cfgH.Headscale -and -not @($script:Api | Where-Object { $_.Url -like '*oauth*' }).Count -and $script:Api[0].Url -eq 'https://headscale.example.com/api/v1/node' -and $script:Api[0].Token -eq $secT)
    Check 'Headscale: Geraet gefunden, gilt als freigegeben' ($stH.Found.Match -eq 'nodekey' -and $stH.Found.Device.Id -eq '7' -and $stH.Found.Device.Authorized)
    Check 'Headscale: Freigeben gibt es nicht (klare Meldung)' (Throws { Approve-TcmTailnetDevice -Paths $VP -Hostname 'tc-tail-01' -State $stH } '*Headscale*')
    Remove-TcmTailnetDevice -Paths $VP -Hostname 'tc-tail-01' -State $stH
    Check 'Headscale: Entfernen = DELETE /api/v1/node/<id>' ($script:Api[-1].Method -eq 'DELETE' -and $script:Api[-1].Url -eq 'https://headscale.example.com/api/v1/node/7')
    # Regeln
    $strip = { param($x) (($x -split "`n" | ForEach-Object { $_ -replace '^\s*//.*$', '' }) -join "`n") -replace ',(\s*[\]}])', '$1' }
    $polT = New-TcmTailnetPolicy -Config $cfgT
    $jT = (& $strip $polT) | ConvertFrom-Json
    Check 'Regeln Tailscale: gueltiges HuJSON, beide Tags mit autogroup:admin, nur tcp:22, Tests' ($jT.tagOwners.'tag:thinclient'[0] -eq 'autogroup:admin' -and $jT.tagOwners.'tag:tc-kunde-a' -and $jT.grants[0].ip[0] -eq 'tcp:22' -and @($jT.grants[0].dst).Count -eq 2 -and @($jT.tests).Count -eq 2 -and $jT.ssh)
    $jH = (& $strip (New-TcmTailnetPolicy -Config $cfgH)) | ConvertFrom-Json
    Check 'Regeln Headscale: autogroup:member, ohne tests/ssh' ($jH.grants[0].src[0] -eq 'autogroup:member' -and -not $jH.PSObject.Properties['tests'] -and -not $jH.PSObject.Properties['ssh'])
    Check 'Regeln: eigene Admins (group/Anmeldung) moeglich, Unsinn abgelehnt' ((((& $strip (New-TcmTailnetPolicy -Config $cfgT -Admins 'group:it, max@example.com')) | ConvertFrom-Json).grants[0].src.Count -eq 2) -and (Throws { New-TcmTailnetPolicy -Config $cfgT -Admins '"; drop' } '*Ungültig*'))
    $leak = @(Get-ChildItem -LiteralPath $VP.Data, (Split-Path -Parent $VP.Settings) -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -ne '.kdbx' -and [IO.File]::ReadAllText($_.FullName).Contains($secT) })
    Check 'Tailnet-Secret nur im Tresor (nicht in settings.json, Inventar, Protokoll, Log)' ($leak.Count -eq 0 -and -not ([IO.File]::ReadAllText($script:TcLogFile).Contains($secT))) (($leak | ForEach-Object FullName) -join ', ')

    Write-Host "`n== 11. Verbinden, Status, Master-Passwort"
    $kd = New-TcmKeyDir -Hostname 'tc-test-01'
    $acl = @((Get-Acl -LiteralPath (Split-Path -Parent $kd)).Access | ForEach-Object { [string]$_.IdentityReference })
    Check 'Schluessel aus dem Tresor: eigener Temp-Ordner tc-key-<guid>\<geraet>, nur fuer den Benutzer' ((Split-Path -Leaf (Split-Path -Parent $kd)) -match '^tc-key-[0-9a-f]{32}$' -and (Test-Path (Join-Path $kd 'admin_ed25519')) -and $acl.Count -eq 1 -and $acl[0] -like "*$env:USERNAME")
    $dry = Join-Path $work 'dry.txt'; $env:TC_UEBERSICHT_DRYRUN = $dry
    $o = powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $repo 'src\windows\Thin-Clients-Uebersicht.ps1') -Run connect -Dir $kd -Addr 192.0.2.50 -RemoveDir 2>&1 | Out-String
    $env:TC_UEBERSICHT_DRYRUN = $null
    Check 'SSH-Fenster mit -RemoveDir: HostKeyAlias = Geraetename, Schluessel-Ordner danach geloescht' ((Get-Content -LiteralPath $dry -Raw) -match 'HostKeyAlias=tc-test-01' -and -not (Test-Path -LiteralPath (Split-Path -Parent $kd))) $o
    Check 'Remove-TcKeyDir loescht nur tc-key-Ordner' $(New-Item -ItemType Directory -Path (Join-Path $work 'andere\x') -Force | Out-Null; Remove-TcKeyDir (Join-Path $work 'andere\x'); Test-Path (Join-Path $work 'andere\x'))
    $inv = Read-TcmInventory $VP 'tc-test-01'
    $inv | Add-Member -NotePropertyName Status -NotePropertyValue ([pscustomobject]@{ At = '2026-12-02 08:00:00'; uptime = 'up 1 day' }) -Force; Save-TcmInventory $VP $inv
    $t0 = Get-Date
    $u = Update-TcmClientStatus -Paths $VP -Hostname 'tc-test-01' -Address '192.0.2.1'
    $sec = ((Get-Date) - $t0).TotalSeconds
    Check "Status, Geraet nicht erreichbar: kurze Meldung nach $([int]$sec) s (keine Wiederholung)" ($u.Error -and $sec -lt 25) $u.Error
    $inv = Read-TcmInventory $VP 'tc-test-01'
    Check 'Status nicht erreichbar: Versuch mit Zeitstempel vermerkt, letzter bekannter Stand bleibt' (-not $inv.LastCheck.Ok -and $inv.LastCheck.At -and $inv.Status.At -eq '2026-12-02 08:00:00')
    Check 'Kein Schluessel-Ordner bleibt liegen' (@(Get-ChildItem -LiteralPath $env:TEMP -Directory | Where-Object { $_.Name -match '^tc-key-' -and $_.LastWriteTime -gt $t0.AddMinutes(-10) }).Count -eq 0)
    $new = 'Neu-' + [guid]::NewGuid().ToString('N').Substring(0, 10) + '-ä'
    Check 'Master-Passwort aendern: falsches aktuelles wird abgelehnt' (Throws { Set-TcmVaultMaster -Current (ConvertTo-TcmSecure 'falsch-falsch-falsch') -New (ConvertTo-TcmSecure $new) } '*stimmt nicht*')
    Set-TcmVaultMaster -Current (ConvertTo-TcmSecure $marker) -New (ConvertTo-TcmSecure $new); $allArgs += $script:TcmKpxArgs
    Close-TcmVault
    Check 'Master-Passwort geaendert: altes geht nicht mehr, neues schon' ((Throws { Open-TcmVault -Paths $VP -Password (ConvertTo-TcmSecure $marker) -Cli $cli }) -and -not (Throws { Open-TcmVault -Paths $VP -Password (ConvertTo-TcmSecure $new) -Cli $cli }))
    Check 'Nach dem Wechsel: Schluessel weiter lesbar' ([bool](Get-TcmVaultAttachment -Entry 'ThinClients/tc-test-01' -Name 'admin_ed25519'))
    Close-TcmVault
    Set-Content -LiteralPath (Join-Path $work 'stop-watch') -Value 'x'
    $seen = @($watch.EndInvoke($wh)); $watch.Dispose()
    $seen = @($seen | ForEach-Object { $_ } | Where-Object { $_ })

    Write-Host "`n== 12. Master-Passwort nirgends auf Platte, im Log oder in der Prozessliste"
    Check "Prozessliste: keepassxc-cli gesehen ($($seen.Count)x), nie mit Master-Passwort" ($seen.Count -gt 0 -and -not @($seen | Where-Object { $_ -like "*$marker*" -or $_ -like "*$new*" }).Count)
    Check 'Kommandozeilen aller Tresor-Aufrufe ohne Master-Passwort' (-not @($allArgs | Where-Object { $_ -like "*$marker*" -or $_ -like "*$new*" -or $_ -like "*$cpw*" }).Count)
    $hits = @()
    $scan = @(Get-ChildItem -LiteralPath $work -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -ne '.zip' }) + @(Get-ChildItem -LiteralPath $env:TEMP -Directory -Filter 'tc-*' -ErrorAction SilentlyContinue | Get-ChildItem -Recurse -File -ErrorAction SilentlyContinue)
    foreach ($f in $scan) {
        try { $b = [IO.File]::ReadAllBytes($f.FullName) } catch { continue }
        foreach ($enc in [Text.Encoding]::UTF8, [Text.Encoding]::Unicode) {
            $s = $enc.GetString($b)
            foreach ($m in $marker, $new, $cpw) { if ($s.Contains($m)) { $hits += $f.FullName } }
        }
    }
    Check "Keine Datei (Daten, Log, Temp; $($scan.Count) geprueft) enthaelt ein Passwort im Klartext" ($hits.Count -eq 0) (($hits | Sort-Object -Unique) -join ', ')
    Check 'Log enthaelt Tresor-Aktionen (aber keine Geheimnisse)' ((Test-Path -LiteralPath $script:TcLogFile) -and ([IO.File]::ReadAllText($script:TcLogFile) -match 'Tresor angelegt'))
    $script:TcLogFile = $null
}


# ------------------------------------------------------------------ 13. Zentraler Ordner: Abgleich und Konflikte (v0.7.0)
Write-Host "`n== 13. Abgleich mit dem zentralen Ordner"
$central = Join-Path $work 'zentral'; New-Item -ItemType Directory -Path $central -Force | Out-Null
$A = Get-TcmPaths -Root (Join-Path $work 'mitarbeiter-a'); $B = Get-TcmPaths -Root (Join-Path $work 'mitarbeiter-b')
function Set-TestClient($Paths, $Name, $Text) { $d = Get-TcmClientDir $Paths; New-Item -ItemType Directory -Path $d -Force | Out-Null; [IO.File]::WriteAllText((Join-Path $d "$Name.json"), $Text) }
function Get-TestClient($Paths, $Name) { $f = Join-Path (Get-TcmClientDir $Paths) "$Name.json"; if (Test-Path -LiteralPath $f) { [IO.File]::ReadAllText($f) } }
Save-TcmConnections $A @((New-TcmConnection -Name 'Firmen-PC' -Server 'firmen-pc.local' -Login 'remember'))
Set-TestClient $A 'tc-a' '{"Hostname":"tc-a","Version":"1"}'
Set-TestClient $A 'tc-b' '{"Hostname":"tc-b","Version":"1"}'
Check 'Nicht erreichbarer zentraler Ordner: klare Meldung, nichts geaendert' (Throws { Invoke-TcmSync -Paths $A -SyncPath (Join-Path $work 'gibt-es-nicht') } '*nicht erreichbar*')
$r = Invoke-TcmSync -Paths $A -SyncPath $central
Check "A: erster Abgleich laedt hoch ($($r.Pushed))" ($r.Pushed -eq 3 -and $r.Pulled -eq 0 -and -not $r.Conflicts.Count)
$r = Invoke-TcmSync -Paths $B -SyncPath $central
Check "B: holt alles ($($r.Pulled))" ($r.Pulled -eq 3 -and (Get-TestClient $B 'tc-a') -eq '{"Hostname":"tc-a","Version":"1"}' -and @(Read-TcmConnections $B).Count -eq 1)
$r = Invoke-TcmSync -Paths $B -SyncPath $central
Check 'Nochmal abgleichen: nichts zu tun' (($r.Pushed + $r.Pulled + $r.DeletedCentral + $r.DeletedLocal) -eq 0)
Set-TestClient $A 'tc-a' '{"Hostname":"tc-a","Version":"2"}'
$r = Invoke-TcmSync -Paths $A -SyncPath $central; $r2 = Invoke-TcmSync -Paths $B -SyncPath $central
Check 'Nur eine Seite geaendert: Aenderung kommt beim anderen an' ($r.Pushed -eq 1 -and $r2.Pulled -eq 1 -and (Get-TestClient $B 'tc-a') -like '*"2"*')
# Konflikt: beide aendern dieselbe Datei
Set-TestClient $A 'tc-a' '{"Hostname":"tc-a","Version":"3-von-A"}'
Set-TestClient $B 'tc-a' '{"Hostname":"tc-a","Version":"3-von-B"}'
[void](Invoke-TcmSync -Paths $A -SyncPath $central)
$r = Invoke-TcmSync -Paths $B -SyncPath $central
$k = @(Get-TcmConflicts $B)
Check 'Konflikt erkannt (beide Seiten geaendert)' ($r.Conflicts.Count -eq 1 -and $k.Count -eq 1 -and $k[0].Path -eq 'clients/tc-a.json')
Check 'Konflikt: nichts still ueberschrieben (lokal B, zentral A, beide Versionen vorhanden)' ((Get-TestClient $B 'tc-a') -like '*von-B*' -and [IO.File]::ReadAllText((Join-Path $central 'data\clients\tc-a.json')) -like '*von-A*' -and [IO.File]::ReadAllText($k[0].Copy) -like '*von-A*')
$r = Invoke-TcmSync -Paths $B -SyncPath $central
Check 'Erneuter Abgleich: Konflikt bleibt, weiter nichts ueberschrieben' ($r.Conflicts.Count -eq 1 -and @(Get-TcmConflicts $B).Count -eq 1 -and [IO.File]::ReadAllText((Join-Path $central 'data\clients\tc-a.json')) -like '*von-A*')
Resolve-TcmConflict -Paths $B -Path 'clients/tc-a.json' -Keep Lokal
$r = Invoke-TcmSync -Paths $B -SyncPath $central; $r2 = Invoke-TcmSync -Paths $A -SyncPath $central
Check 'Konflikt geloest (lokal behalten): B gewinnt ueberall' (-not @(Get-TcmConflicts $B).Count -and $r.Pushed -eq 1 -and (Get-TestClient $A 'tc-a') -like '*von-B*' -and -not (Test-Path -LiteralPath $k[0].Copy))
Set-TestClient $A 'tc-a' '{"Hostname":"tc-a","Version":"4-A"}'; Set-TestClient $B 'tc-a' '{"Hostname":"tc-a","Version":"4-B"}'
[void](Invoke-TcmSync -Paths $A -SyncPath $central); [void](Invoke-TcmSync -Paths $B -SyncPath $central)
Resolve-TcmConflict -Paths $B -Path 'clients/tc-a.json' -Keep Zentral
$r = Invoke-TcmSync -Paths $B -SyncPath $central
Check 'Konflikt geloest (zentral uebernommen): A gilt, kein neuer Konflikt' ((Get-TestClient $B 'tc-a') -like '*4-A*' -and -not $r.Conflicts.Count -and -not @(Get-TcmConflicts $B).Count)
Remove-Item -LiteralPath (Join-Path (Get-TcmClientDir $B) 'tc-b.json')
$r = Invoke-TcmSync -Paths $B -SyncPath $central; $r2 = Invoke-TcmSync -Paths $A -SyncPath $central
Check 'Loeschen kommt beim anderen an' ($r.DeletedCentral -eq 1 -and $r2.DeletedLocal -eq 1 -and -not (Get-TestClient $A 'tc-b'))
Set-TestClient $A 'tc-c' '{"Hostname":"tc-c"}'; Set-TestClient $B 'tc-c' '{"Hostname":"tc-c","anders":1}'
[void](Invoke-TcmSync -Paths $A -SyncPath $central); $r = Invoke-TcmSync -Paths $B -SyncPath $central
Check 'Gleicher Name auf beiden Seiten neu angelegt: Konflikt statt Ueberschreiben' ($r.Conflicts.Count -eq 1 -and (Get-TestClient $B 'tc-c') -like '*anders*')
$uncC = '\\localhost\' + $central.Substring(0, 1) + '$' + $central.Substring(2)
if (Test-Path -LiteralPath $uncC) {
    $U = Get-TcmPaths -Root (Join-Path $work 'mitarbeiter-unc')
    $r = Invoke-TcmSync -Paths $U -SyncPath $uncC
    Check "Abgleich ueber einen UNC-Pfad (Netzfreigabe): $($r.Pulled) Dateien geholt" ($r.Pulled -ge 3 -and (Get-TestClient $U 'tc-a'))
} else { Write-Host "SKIP Abgleich ueber UNC: $uncC nicht erreichbar" -ForegroundColor Yellow }
# Fenster mit offenem Konflikt (Reiter Backup listet ihn) - startet und schliesst ohne Fehlerdialog
$snapB = Join-Path $work 'snap-konflikt'; New-Item -ItemType Directory -Path $snapB -Force | Out-Null
$env:TC_MANAGER_AUTOCLOSE = $snapB; $env:TC_MANAGER_NO_UPDATECHECK = '1'
$prB = Start-Process -FilePath powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -File `"$(Join-Path $repo 'ThinClientManager.ps1')`" -Root `"$(Join-Path $work 'mitarbeiter-b')`"" -PassThru -WindowStyle Hidden
$endB = $prB.WaitForExit(60000); if (-not $endB) { Stop-Process -Id $prB.Id -Force }
$env:TC_MANAGER_AUTOCLOSE = $null; $env:TC_MANAGER_NO_UPDATECHECK = $null
Check 'Fenster mit offenem Konflikt: startet, zeigt alle Reiter, schliesst' ($endB -and $prB.ExitCode -eq 0 -and @(Get-ChildItem -LiteralPath $snapB -Filter 'tab*.png').Count -eq 5)
Check 'Keine Temp-Dateien im zentralen Ordner' (-not @(Get-ChildItem -LiteralPath $central -Recurse -File | Where-Object { $_.Name -match '\.tmp-' }).Count)
$audit = [IO.File]::ReadAllText((Join-Path $central 'audit.log'))
Check 'Protokoll: Windows-Benutzer, Rechner, Aktionen (Abgleich, Verbindungen, Konflikt)' ($audit -match [regex]::Escape("`"User`":`"$env:USERNAME`"") -and $audit -match 'Abgleich' -and $audit -match 'Verbindungen gespeichert' -and $audit -match 'Konflikt aufgeloest')
Check 'Protokoll: lokal nichts mehr ausstehend' (-not (Test-Path -LiteralPath (Join-Path $A.Data 'audit-pending.log')))
$snaps = @(Get-ChildItem -LiteralPath (Join-Path $central 'sicherungen') -Filter 'tcm-*.zip')
Check "Automatische Sicherungen im zentralen Ordner ($($snaps.Count))" ($snaps.Count -ge 3)
for ($i = 0; $i -lt 35; $i++) { [IO.File]::WriteAllText((Join-Path $central ('sicherungen\tcm-2020{0:D4}-000000-000-alt.zip' -f $i)), 'x') }
[void](New-TcmCentralSnapshot (Get-TcmCentral $central))
$snaps = @(Get-ChildItem -LiteralPath (Join-Path $central 'sicherungen') -Filter 'tcm-*.zip' | Sort-Object Name)
Check "Nur die letzten 30 Sicherungen bleiben ($($snaps.Count)), die neueste ist dabei" ($snaps.Count -eq 30 -and $snaps[-1].Name -notlike '*-alt.zip' -and $snaps[0].Name -like 'tcm-2020*')

# ------------------------------------------------------------------ 14. Sperre
Write-Host "`n== 14. Sperre im zentralen Ordner"
$lp = Join-Path $central 'sync.lock'
$l1 = Enter-TcmLock -Path $lp -WaitSec 1
Check 'Sperre: Datei mit Benutzer und Zeit' ((Get-TcmLockInfo $lp).User -eq $env:USERNAME)
Check 'Zweiter Versuch: gesperrt, Meldung nennt Benutzer' (Throws { Enter-TcmLock -Path $lp -WaitSec 1 } "*gesperrt: $env:USERNAME*")
Check 'Abgleich waehrend der Sperre: klare Meldung' (Throws { Invoke-TcmSync -Paths $A -SyncPath $central -WaitSec 1 } '*gesperrt*')
Exit-TcmLock ([pscustomobject]@{ Path = $lp; Token = 'falsch' })
Check 'Fremde Sperre wird nicht entfernt' (Test-Path -LiteralPath $lp)
Exit-TcmLock $l1
Check 'Eigene Sperre wird entfernt' (-not (Test-Path -LiteralPath $lp))
[IO.File]::WriteAllText($lp, (@{ User = 'jemand'; Computer = 'PC1'; Time = (Get-Date).AddMinutes(-30).ToUniversalTime().ToString('o'); Token = 'alt' } | ConvertTo-Json -Compress))
$l2 = Enter-TcmLock -Path $lp -WaitSec 1
Check 'Verwaiste Sperre (30 min alt) wird erkannt und uebernommen' ((Get-TcmLockInfo $lp).Token -eq $l2.Token); Exit-TcmLock $l2
# Zwei echte Instanzen gleichzeitig: Zaehler unter der Sperre hochzaehlen - ohne Sperre gingen Schritte verloren
$cnt = Join-Path $central 'zaehler.txt'; [IO.File]::WriteAllText($cnt, '0')
$child = Join-Path $work 'lock-child.ps1'
[IO.File]::WriteAllText($child, @"
. '$(Join-Path $repo 'ThinClientManager.ps1')' -Library -Root '$(Join-Path $work 'kind')'
`$script:TcLogFile = `$null
for (`$i = 0; `$i -lt 25; `$i++) {
    `$l = Enter-TcmLock -Path '$lp' -WaitSec 60
    try { `$n = [int][IO.File]::ReadAllText('$cnt'); Start-Sleep -Milliseconds 15; [IO.File]::WriteAllText('$cnt', [string](`$n + 1)) } finally { Exit-TcmLock `$l }
}
"@, (New-Object Text.UTF8Encoding($true)))
$procs = 1..2 | ForEach-Object { Start-Process -FilePath powershell.exe -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$child`"" -PassThru -WindowStyle Hidden }
$okEnd = $true; foreach ($q in $procs) { if (-not $q.WaitForExit(180000)) { Stop-Process -Id $q.Id -Force; $okEnd = $false } }
Check "Zwei Instanzen gleichzeitig: Sperre schuetzt (Zaehler $([IO.File]::ReadAllText($cnt)) von 50)" ($okEnd -and [IO.File]::ReadAllText($cnt) -eq '50' -and -not (Test-Path -LiteralPath $lp))

# ------------------------------------------------------------------ 15. Sicherung und Wiederherstellung
Write-Host "`n== 15. Sicherung des ThinClientManager (.tcbak)"
Save-TcmSettings $A ([pscustomobject]@{ SyncPath = $central; CheckUpdatesOnStart = $false; SyncAsk = $true })
$bak = Join-Path $work 'manager.tcbak'; $bpw = 'Sicherung-' + [guid]::NewGuid().ToString('N').Substring(0, 10)
Check 'Sicherung: Passwort unter 12 Zeichen abgelehnt' (Throws { Save-TcmBackup -Paths $A -Path $bak -Password 'kurz' } '*12 Zeichen*')
$sb = Save-TcmBackup -Paths $A -Path $bak -Password $bpw
Check "Sicherung erstellt ($($sb.Files) Dateien, $($sb.Devices) Geraete)" ((Test-Path -LiteralPath $bak) -and $sb.Devices -ge 2)
Check 'Sicherung ist verschluesselt (kein Klartext)' (-not ([IO.File]::ReadAllText($bak) -match 'Hostname|firmen-pc'))
Check 'Falsches Passwort: Fehler' (Throws { Get-TcmRestorePreview -Paths $A -Path $bak -Password 'falsch-falsch-falsch' })
Set-TestClient $A 'tc-a' '{"geaendert":true}'
Remove-Item -LiteralPath (Join-Path (Get-TcmClientDir $A) 'tc-c.json')
Set-TestClient $A 'tc-neu' '{"nach":"sicherung"}'
$pv = Get-TcmRestorePreview -Paths $A -Path $bak -Password $bpw
$st = @{}; foreach ($i in $pv.Items) { $st[$i.Name] = $i.Status }
Check 'Vorschau: geaendert -> ersetzt, geloescht -> neu, unveraendert -> gleich' ($st['data/clients/tc-a.json'] -eq 'ersetzt' -and $st['data/clients/tc-c.json'] -eq 'neu' -and $st['data/connections.json'] -eq 'gleich' -and $st['settings.json'] -eq 'gleich' -and $pv.Info -match 'Sicherung des ThinClientManager')
$rr = Restore-TcmBackup -Paths $A -Path $bak -Password $bpw
Check 'Wiederhergestellt: alter Inhalt zurueck, spaetere Datei bleibt' ((Get-TestClient $A 'tc-a') -like '*4-*' -and (Get-TestClient $A 'tc-c') -and (Get-TestClient $A 'tc-neu'))
Check 'Vorheriger Stand gesichert (vor-wiederherstellung-*.zip)' (Test-Path -LiteralPath $rr.Before)
Check 'Stick-Sicherung wird nicht als Manager-Sicherung angenommen' (-not (Test-TcmBackupEntryName 'autoinstall/user-data') -and -not (Test-TcmBackupEntryName 'data/../x') -and -not (Test-TcmBackupEntryName 'data/clients/../../x') -and (Test-TcmBackupEntryName 'data/clients/tc-a/report.txt'))
$fake = Join-Path $work 'fremd.tcbak'
Add-Type -AssemblyName System.IO.Compression
$ms = New-Object IO.MemoryStream; $z = New-Object IO.Compression.ZipArchive($ms, [IO.Compression.ZipArchiveMode]::Create, $true); $e = $z.CreateEntry('data/../../boese.txt'); $s = $e.Open(); $s.WriteByte(65); $s.Dispose(); $z.Dispose()
[IO.File]::WriteAllBytes($fake, (Protect-TcBytes -Data $ms.ToArray() -Password $bpw))
Check 'Sicherung mit fremdem Pfad (../) wird abgelehnt' ((Throws { Restore-TcmBackup -Paths $A -Path $fake -Password $bpw } '*unerwarteter Pfad*') -and -not (Test-Path -LiteralPath (Join-Path $work 'boese.txt')))

# ------------------------------------------------------------------ 16. Tresor zusammenfuehren
if ($cli) {
    Write-Host "`n== 16. Tresor lokal <-> zentral zusammenfuehren"
    $vc = Join-Path $work 'zentral-tresor'; New-Item -ItemType Directory -Path $vc -Force | Out-Null
    $VA = Get-TcmPaths -Root (Join-Path $work 'tresor-a'); $VB = Get-TcmPaths -Root (Join-Path $work 'tresor-b')
    $m1 = 'Alt-' + [guid]::NewGuid().ToString('N').Substring(0, 12); $m2 = 'Neu-' + [guid]::NewGuid().ToString('N').Substring(0, 12)
    New-TcmVault -Paths $VA -Password (ConvertTo-TcmSecure $m1) -Cli $cli
    Set-TcmVaultSecret -Entry 'ThinClients/e1' -UserName 'admin' -Password (ConvertTo-TcmSecure 'geheim-1')
    $r = Invoke-TcmSync -Paths $VA -SyncPath $vc
    Check "Nur lokal ein Tresor: nach zentral kopiert ($($r.Vault))" ($r.Vault -like '*lokal -> zentral*' -and (Test-Path -LiteralPath (Join-Path $vc 'data\tresor.kdbx')))
    Close-TcmVault
    $r = Invoke-TcmSync -Paths $VB -SyncPath $vc
    Check "Nur zentral ein Tresor: nach lokal kopiert ($($r.Vault))" ($r.Vault -like '*zentral -> lokal*')
    Open-TcmVault -Paths $VB -Password (ConvertTo-TcmSecure $m1) -Cli $cli
    Set-TcmVaultSecret -Entry 'ThinClients/e2' -UserName 'admin' -Password (ConvertTo-TcmSecure 'geheim-2')
    $r = Invoke-TcmSync -Paths $VB -SyncPath $vc; Close-TcmVault
    Check "B: zusammengefuehrt ($($r.Vault))" ($r.Vault -eq 'zusammengefuehrt')
    Open-TcmVault -Paths $VA -Password (ConvertTo-TcmSecure $m1) -Cli $cli
    Set-TcmVaultSecret -Entry 'ThinClients/e3' -UserName 'admin' -Password (ConvertTo-TcmSecure 'geheim-3')
    $r = Invoke-TcmSync -Paths $VA -SyncPath $vc
    Check 'A hat danach e1, e2 und e3' ($r.Vault -eq 'zusammengefuehrt' -and (ConvertFrom-TcmSecure (Get-TcmVaultSecret 'ThinClients/e2')) -eq 'geheim-2' -and (Get-TcmVaultSecret 'ThinClients/e3'))
    Close-TcmVault
    Open-TcmVault -Paths $VB -Password (ConvertTo-TcmSecure $m1) -Cli $cli
    [void](Invoke-TcmSync -Paths $VB -SyncPath $vc)
    Check 'B hat danach e3 (von A)' ((ConvertFrom-TcmSecure (Get-TcmVaultSecret 'ThinClients/e3')) -eq 'geheim-3')
    Close-TcmVault
    Open-TcmVault -Paths $VA -Password (ConvertTo-TcmSecure $m1) -Cli $cli
    Set-TcmVaultSecret -Entry 'ThinClients/e3b' -UserName 'admin' -Password (ConvertTo-TcmSecure 'geheim-3b')
    [void](Invoke-TcmSync -Paths $VA -SyncPath $vc); Close-TcmVault
    $r = Invoke-TcmSync -Paths $VB -SyncPath $vc
    Check "Gesperrter Tresor: nicht abgeglichen, klare Angabe ($($r.Vault))" ($r.Vault -like 'NICHT abgeglichen*')
    # A aendert das Master-Passwort
    Open-TcmVault -Paths $VA -Password (ConvertTo-TcmSecure $m1) -Cli $cli
    Set-TcmVaultMaster -Current (ConvertTo-TcmSecure $m1) -New (ConvertTo-TcmSecure $m2)
    Set-TcmVaultSecret -Entry 'ThinClients/e4' -UserName 'admin' -Password (ConvertTo-TcmSecure 'geheim-4')
    Check 'A nach Wechsel ohne altes Passwort: Abfrage des ALTEN' (Throws { Invoke-TcmSync -Paths $VA -SyncPath $vc } 'TCM-OTHER-MASTER-ALT*')
    $r = Invoke-TcmSync -Paths $VA -SyncPath $vc -CentralPassword (ConvertTo-TcmSecure $m1)
    Close-TcmVault
    Check "A: neues Master-Passwort gilt jetzt zentral ($($r.Vault))" ($r.Vault -like '*neue Master-Passwort gilt jetzt auch zentral*' -and -not (Throws { Open-TcmVault -Paths ([pscustomobject]@{ Data = (Join-Path $vc 'data') }) -Password (ConvertTo-TcmSecure $m2) -Cli $cli }))
    Close-TcmVault
    Open-TcmVault -Paths $VB -Password (ConvertTo-TcmSecure $m1) -Cli $cli
    Set-TcmVaultSecret -Entry 'ThinClients/e5' -UserName 'admin' -Password (ConvertTo-TcmSecure 'geheim-5')
    Check 'B mit altem Passwort: Abfrage des NEUEN' (Throws { Invoke-TcmSync -Paths $VB -SyncPath $vc } 'TCM-OTHER-MASTER-NEU*')
    Check 'B: falsches neues Passwort abgelehnt' (Throws { Invoke-TcmSync -Paths $VB -SyncPath $vc -CentralPassword (ConvertTo-TcmSecure 'falsch-falsch-falsch') } '*stimmt nicht*')
    $r = Invoke-TcmSync -Paths $VB -SyncPath $vc -CentralPassword (ConvertTo-TcmSecure $m2)
    Check "B: zusammengefuehrt, neues Passwort uebernommen, e4 und e5 da ($($r.Vault))" ($r.Vault -like '*gilt jetzt auch hier*' -and (Get-TcmVaultSecret 'ThinClients/e4') -and (Get-TcmVaultSecret 'ThinClients/e5'))
    Close-TcmVault
    Check 'B: lokaler Tresor jetzt mit neuem Passwort' (-not (Throws { Open-TcmVault -Paths $VB -Password (ConvertTo-TcmSecure $m2) -Cli $cli }))
    Close-TcmVault
    Open-TcmVault -Paths ([pscustomobject]@{ Data = (Join-Path $vc 'data') }) -Password (ConvertTo-TcmSecure $m2) -Cli $cli
    Check 'Zentral: e3b, e4 und e5 angekommen' ((Get-TcmVaultSecret 'ThinClients/e3b') -and (Get-TcmVaultSecret 'ThinClients/e4') -and (ConvertFrom-TcmSecure (Get-TcmVaultSecret 'ThinClients/e5')) -eq 'geheim-5')
    Close-TcmVault
    $hits = @(Get-ChildItem -LiteralPath $vc, $VA.Data, $VB.Data -Recurse -File | Where-Object { $_.Extension -ne '.kdbx' -and $_.Extension -ne '.zip' } | Where-Object { $t = [IO.File]::ReadAllText($_.FullName); $t.Contains($m1) -or $t.Contains($m2) -or $t.Contains('geheim-') })
    Check 'Keine Passwoerter im Klartext in zentralem Ordner, Protokoll und Abgleich-Dateien' (-not $hits.Count) (($hits | ForEach-Object FullName) -join ', ')
    Check 'Tresor im zentralen Ordner: kein Klartext' (-not ([Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes((Join-Path $vc 'data\tresor.kdbx'))) -match 'geheim-|admin'))
}

# ------------------------------------------------------------------ Erreichbarkeit und Report-Felder (Tempo, gleiche Ergebnisse)
Write-Host "`n== Erreichbarkeit parallel, Report-Felder"
$ls = [Net.Sockets.TcpListener]::Create(0); $ls.Start(); $lp = $ls.LocalEndpoint.Port
try {
    $mk = { param($id, $ip, $ts) [pscustomobject]@{ Id = $id; Ip = $ip; TailnetIp = $ts } }
    $re = Test-TcReach -SshPort $lp -TimeoutMs 1000 -Clients @((& $mk 'localhost' '127.0.0.1' '127.0.0.2'), (& $mk 'tc-gibt-es-nicht-x9' '192.0.2.1' '127.0.0.3'), (& $mk 'tc-gibt-es-nicht-x8' '127.0.0.1' ''))
    Check 'Alle Adressen offen: die LAN-IP hat Vorrang' ($re['localhost'].ok -and $re['localhost'].addr -eq '127.0.0.1')
    Check 'LAN-IP und Name tot: Tailnet-IP' ($re['tc-gibt-es-nicht-x9'].ok -and $re['tc-gibt-es-nicht-x9'].addr -eq '127.0.0.3')
    $re = Test-TcReach -SshPort $lp -TimeoutMs 1000 -Clients @((& $mk 'localhost' '192.0.2.1' '127.0.0.2'))
    Check 'LAN-IP tot, Name und Tailnet-IP offen: der Name hat Vorrang' ($re['localhost'].ok -and $re['localhost'].addr -eq 'localhost') $re['localhost'].addr
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $re = Test-TcReach -SshPort $lp -TimeoutMs 1000 -Clients @((& $mk 'tc-gibt-es-nicht-x9' '192.0.2.1' '192.0.2.2'))
    Check "Geraet aus: ein Zeitlimit fuer alle Adressen, nicht drei ($($sw.ElapsedMilliseconds) ms)" (-not $re['tc-gibt-es-nicht-x9'].ok -and $sw.ElapsedMilliseconds -lt 1900)
} finally { $ls.Stop() }
$ft = Get-TcFields "Datum   : 2026-12-01 10:00:00`r`nSeriennummer      : `r`nCPU : X`r`nCPU : Y`r`ncpu : z`r`nTerminal (user) : an: ja  `r`n   Eingerueckt : 1"
Check 'Report-Felder: Wert mit Doppelpunkt, leeres Feld, erster Treffer, Gross/klein' ($ft['Datum'] -eq '2026-12-01 10:00:00' -and $ft['Seriennummer'] -eq '' -and $ft['CPU'] -ceq 'X' -and $ft['cpu'] -ceq 'z' -and $ft['Terminal (user)'] -eq 'an: ja' -and $null -eq $ft['Eingerueckt'])
Check 'Timer fragt keine Netzlaufwerke ab' ([IO.File]::ReadAllText((Join-Path $repo 'ThinClientManager.ps1')) -match "GetDrives\(\) \| Where-Object \{ \`$_\.DriveType -ne 'Network' \}")
Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
if ($fail) { Write-Host "`n$fail Test(s) fehlgeschlagen" -ForegroundColor Red; exit 1 }
Write-Host "`nAlle Tests bestanden" -ForegroundColor Green
