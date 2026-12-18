<#
.SYNOPSIS
    Tests fuer den ThinClientManager (v0.5.0) ohne Adminrechte und ohne Stick:
    Verbindungen (Speichern ohne Passwoerter, Pruefregeln, Auswahl fuer den Stick, Uebernahme vom Stick),
    Adminrechte nur fuers Schreiben (Hilfsprozess, keine Klartext-Passwoerter im Auftrag), Selbstaktualisierung
    (zentraler Ordner, GitHub mit Pruefsumme, falsche Pruefsumme abgelehnt), Start.cmd, Start ohne Adminrechte,
    Pfade vom Netzlaufwerk (UNC).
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
New-FakeApp (Join-Path $tcmDir 'app') '0.5.0'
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

Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
if ($fail) { Write-Host "`n$fail Test(s) fehlgeschlagen" -ForegroundColor Red; exit 1 }
Write-Host "`nAlle Tests bestanden" -ForegroundColor Green
