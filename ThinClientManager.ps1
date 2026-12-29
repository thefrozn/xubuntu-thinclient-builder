<#
.SYNOPSIS
    ThinClientManager: portables Verwaltungstool fuer Thin-Client-Sticks und Thin Clients (ab v0.5.0).
.DESCRIPTION
    Start per Doppelklick auf ThinClientManager\Start.cmd. Keine Installation, keine Registry, keine
    Adminrechte; nur das Schreiben auf einen Stick fordert sie an (Build-ThinClientStick.ps1).
    Ordner:
      ThinClientManager\Start.cmd      Start
      ThinClientManager\app\           dieses Skript, Build-ThinClientStick.ps1, src\, docs\
      ThinClientManager\tools\         zur Laufzeit geladene Werkzeuge (Pruefsumme fest hinterlegt)
      ThinClientManager\data\          lokale Daten: connections.json, clients\ (Inventar), tresor.kdbx, logs\
      ThinClientManager\settings.json  Einstellungen (u. a. zentraler Ordner)
    Reiter: Sticks, Thin Clients, Verbindungen, Backup, Einstellungen.
    Benutzt dieselben Funktionen wie "Stick verwalten" und die Thin-Clients-Uebersicht auf dem Stick.
.PARAMETER Root
    Ordner des ThinClientManager (Standard: der Ordner ueber app\). Nur fuer Tests/Entwicklung noetig.
.PARAMETER Library
    Nur Funktionen laden (Tests): . .\ThinClientManager.ps1 -Library -Root <ordner>
#>
param(
    [string]$Root,
    [switch]$Library
)
Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
# Eigene Parameter sichern: das Dot-Sourcing unten legt die Parameter der geladenen Skripte (u. a. -Library)
# in diesen Bereich und wuerde sie ueberschreiben.
$script:TcmArgs = @{ Root = $Root; Library = [bool]$Library }

# Gemeinsame Funktionen: Stick-Bau/-Verwaltung und Thin-Clients-Uebersicht (nichts doppelt)
. (Join-Path $PSScriptRoot 'Build-ThinClientStick.ps1') -Library
. (Join-Path $PSScriptRoot 'src\windows\Thin-Clients-Uebersicht.ps1')

# -----------------------------------------------------------------------------
#  Ordner und Dateien
# -----------------------------------------------------------------------------
function Get-TcmPaths {
    <# Pfade des ThinClientManager. Ohne -Root: portabler Ordner (ueber app\), sonst - nur beim Entwickeln
       aus dem Git-Ordner - %LOCALAPPDATA%\xubuntu-thinclient-builder\manager. #>
    param([string]$Root)
    $portable = $false
    if (-not $Root) {
        $Root = Get-TcPortableRoot $PSScriptRoot
        if ($Root) { $portable = $true } else { $Root = Join-Path $env:LOCALAPPDATA 'xubuntu-thinclient-builder\manager' }
    } else { $portable = [bool](Test-Path -LiteralPath (Join-Path $Root 'Start.cmd') -PathType Leaf) }
    $data = Join-Path $Root 'data'
    [pscustomobject]@{
        Root = $Root; Portable = $portable; App = $PSScriptRoot; Data = $data; Tools = (Join-Path $Root 'tools')
        Logs = (Join-Path $data 'logs'); Cisco = (Join-Path $data 'cisco')
        Settings = (Join-Path $Root 'settings.json'); Connections = (Join-Path $data 'connections.json')
    }
}

function Write-TcmFile {
    <# Schreibt Text erst in eine Temp-Datei daneben und benennt dann um: nie eine halbe Datei. #>
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $tmp = "$Path.tmp-$PID"
    [IO.File]::WriteAllText($tmp, $Text, (New-Object Text.UTF8Encoding($false)))
    # Backup-Pfad [NullString]::Value: $null wuerde in PS 5.1 zu "" (ungueltiger Pfad)
    if (Test-Path -LiteralPath $Path) { [IO.File]::Replace($tmp, $Path, [NullString]::Value) } else { [IO.File]::Move($tmp, $Path) }
}

function Read-TcmJson {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    $t = [IO.File]::ReadAllText($Path, [Text.Encoding]::UTF8)
    if (-not $t.Trim()) { return $null }
    try { return ($t | ConvertFrom-Json) } catch { throw "Datei ist kein gueltiges JSON: $Path" }
}

function Read-TcmSettings {
    param([Parameter(Mandatory)]$Paths)
    $s = Read-TcmJson $Paths.Settings
    $o = [pscustomobject]@{ SyncPath = ''; CheckUpdatesOnStart = $true; SyncAsk = $true; Tailnet = [pscustomobject]@{ Server = ''; Tags = 'tag:thinclient'; ClientId = ''; Admins = '' } }
    if ($s) {
        if ($s.PSObject.Properties['SyncPath']) { $o.SyncPath = [string]$s.SyncPath }
        if ($s.PSObject.Properties['CheckUpdatesOnStart']) { $o.CheckUpdatesOnStart = [bool]$s.CheckUpdatesOnStart }
        if ($s.PSObject.Properties['SyncAsk']) { $o.SyncAsk = [bool]$s.SyncAsk }
        if ($s.PSObject.Properties['Tailnet'] -and $s.Tailnet) { foreach ($k in 'Server', 'Tags', 'ClientId', 'Admins') { if ($s.Tailnet.PSObject.Properties[$k]) { $o.Tailnet.$k = [string]$s.Tailnet.$k } } }
    }
    return $o
}

function Save-TcmSettings {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)]$Settings)
    if ($Settings.SyncPath -and $Settings.SyncPath -notmatch '^(\\\\[^\\]+\\[^\\]+|[A-Za-z]:\\)') { throw 'Zentraler Ordner: bitte einen vollstaendigen Pfad angeben (z. B. \\server\freigabe\thinclients).' }
    if ($Settings.PSObject.Properties['Tailnet'] -and $Settings.Tailnet -and $Settings.Tailnet.Server -and $Settings.Tailnet.Server -notmatch '^https://[A-Za-z0-9.-]+(:[0-9]+)?/?$') { throw 'Tailnet-Server: bitte als https://name angeben (leer = tailscale.com).' }
    Write-TcmFile $Paths.Settings ($Settings | ConvertTo-Json)
}

# -----------------------------------------------------------------------------
#  Verbindungen (data\connections.json, OHNE Passwoerter)
# -----------------------------------------------------------------------------
$script:TcmConnFields = 'Name', 'Server', 'Domain', 'Login', 'User', 'CertIgnore', 'CiscoEnabled', 'VpnAddress', 'CiscoPackage', 'CiscoProfile'

function New-TcmConnection {
    param([string]$Name = '', [string]$Server = '', [string]$Domain = '', [string]$Login = 'remember', [string]$User = '',
          [bool]$CertIgnore = $false, [bool]$CiscoEnabled = $false, [string]$VpnAddress = '', [string]$CiscoPackage = '', [string]$CiscoProfile = '')
    [pscustomobject]@{ Name = $Name; Server = $Server; Domain = $Domain; Login = $Login; User = $User; CertIgnore = $CertIgnore
        CiscoEnabled = $CiscoEnabled; VpnAddress = $VpnAddress; CiscoPackage = $CiscoPackage; CiscoProfile = $CiscoProfile }
}

function Read-TcmConnections {
    param([Parameter(Mandatory)]$Paths)
    $j = Read-TcmJson $Paths.Connections
    $list = New-Object System.Collections.ArrayList
    if ($j -and $j.PSObject.Properties['Connections']) {
        foreach ($c in @($j.Connections)) {
            $n = New-TcmConnection
            foreach ($f in $script:TcmConnFields) {
                if ($c.PSObject.Properties[$f] -and $null -ne $c.$f) { $n.$f = $(if ($f -in 'CertIgnore', 'CiscoEnabled') { [bool]$c.$f } else { [string]$c.$f }) }
            }
            [void]$list.Add($n)
        }
    }
    return , $list
}

function Save-TcmConnections {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][AllowEmptyCollection()]$Connections)
    foreach ($c in $Connections) {
        foreach ($p in $c.PSObject.Properties.Name) { if ($p -match 'Password') { throw 'Verbindungen werden ohne Passwoerter gespeichert.' } }
    }
    $o = [pscustomobject]@{ Format = 1; Connections = @($Connections | ForEach-Object { $_ }) }
    Write-TcmFile $Paths.Connections ($o | ConvertTo-Json -Depth 5)
    Write-TcmAudit 'Verbindungen gespeichert' (@($Connections | ForEach-Object { $_.Name }) -join ', ') $Paths
}

function Resolve-TcmFile {
    <# Cisco-Dateien liegen in data\cisco und werden relativ gespeichert (Ordner bleibt verschiebbar). #>
    param([Parameter(Mandatory)]$Paths, [string]$Path)
    if (-not $Path) { return '' }
    if ([IO.Path]::IsPathRooted($Path)) { return $Path }
    return (Join-Path $Paths.Data $Path)
}

function Import-TcmCiscoFile {
    <# Kopiert eine Cisco-Datei nach data\cisco\ (gleicher Name mit anderem Inhalt -> Zahl anhaengen) und
       gibt den relativen Pfad (cisco\datei) zurueck. Liegt sie schon dort, bleibt sie. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$File)
    $full = Resolve-TcmFile $Paths $File
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "Datei nicht gefunden: $full" }
    $item = Get-Item -LiteralPath $full
    if ($item.DirectoryName.TrimEnd('\') -eq $Paths.Cisco.TrimEnd('\')) { return "cisco\$($item.Name)" }
    New-Item -ItemType Directory -Path $Paths.Cisco -Force | Out-Null
    $base = [IO.Path]::GetFileNameWithoutExtension($item.Name); $ext = $item.Extension
    if ($item.Name -match '^(.+?)(\.tar\.gz)$') { $base = $Matches[1]; $ext = $Matches[2] }
    $hash = (Get-FileHash -LiteralPath $full -Algorithm SHA256).Hash
    for ($i = 0; $i -lt 100; $i++) {
        $name = $(if ($i) { "$base-$i$ext" } else { $item.Name })
        $dst = Join-Path $Paths.Cisco $name
        if (-not (Test-Path -LiteralPath $dst)) { Copy-Item -LiteralPath $full -Destination $dst; return "cisco\$name" }
        if ((Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash -eq $hash) { return "cisco\$name" }
    }
    throw "Zu viele Dateien mit dem Namen $($item.Name) in $($Paths.Cisco)."
}

function ConvertTo-TcmPreset {
    <# Gewaehlte Verbindungen -> Konfiguration fuer das Stick-Fenster (Show-TcGui -Preset). Die erste ist die
       Hauptverbindung. Cisco gilt fuer das ganze Geraet: alle gewaehlten Verbindungen mit Cisco muessen
       dieselben Cisco-Einstellungen haben. Passwoerter: -PasswordsB64 (Name -> Base64, aus dem Tresor) fuer die
       automatische Anmeldung, sonst leer (werden im Fenster eingegeben). #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Connections, [string]$RdpClient = 'freerdp', [hashtable]$PasswordsB64 = @{})
    $Connections = @($Connections)
    if ($Connections.Count -eq 0) { throw 'Bitte mindestens eine Verbindung waehlen.' }
    if ($Connections.Count -gt 9) { throw 'Hoechstens 9 Verbindungen pro Stick.' }
    $cis = @($Connections | Where-Object { $_.CiscoEnabled })
    $keys = @($cis | ForEach-Object { '{0}|{1}|{2}' -f $_.VpnAddress, $_.CiscoPackage, $_.CiscoProfile } | Sort-Object -Unique)
    if ($keys.Count -gt 1) { throw 'Die gewaehlten Verbindungen haben unterschiedliche Cisco-Einstellungen. Auf einem Thin Client gibt es nur eine VPN-Einstellung.' }
    $mk = {
        param($c)
        [pscustomobject]@{ RdpName = $c.Name; RdpServer = $c.Server; RdpDomain = $c.Domain; RdpLogin = $c.Login; RdpUser = $c.User
            RdpPassword = ''; RdpPasswordB64 = $(if ($c.Login -eq 'auto' -and $PasswordsB64.ContainsKey($c.Name)) { [string]$PasswordsB64[$c.Name] } else { '' }); RdpCertIgnore = [bool]$c.CertIgnore }
    }
    $main = & $mk $Connections[0]
    $extra = @($Connections | Select-Object -Skip 1 | ForEach-Object { & $mk $_ })
    $ci = $(if ($cis.Count) { $cis[0] } else { $null })
    $cfg = [pscustomobject]@{
        RdpName = $main.RdpName; RdpExtra = $extra; DiskNumber = $null; DiskSizeBytes = $null
        RdpServer = $main.RdpServer; RdpDomain = $main.RdpDomain; RdpClient = $RdpClient
        RdpLogin = $main.RdpLogin; RdpUser = $main.RdpUser; RdpPassword = ''; RdpPasswordB64 = $main.RdpPasswordB64; RdpCertIgnore = $main.RdpCertIgnore
        AdminPassword = $null; UserPassword = $null; AdminPasswordHash = ''; UserPasswordHash = ''
        CiscoEnabled = [bool]$ci; VpnAddress = $(if ($ci) { $ci.VpnAddress } else { '' })
        CiscoPackage = $(if ($ci) { Resolve-TcmFile $Paths $ci.CiscoPackage } else { '' })
        CiscoProfile = $(if ($ci) { Resolve-TcmFile $Paths $ci.CiscoProfile } else { '' })
        # Voreinstellungen wie bei einem neuen Stick im Fenster
        ProtectInstalled = $true; WipeConfirm = $true; LockTerminal = $true; ReadOnlyMode = $false; InstallUpdates = $false
        VncEnabled = $true; VncConsent = $true
    }
    return $cfg
}

function Test-TcmConnection {
    <# Prueft eine Verbindung mit denselben Regeln wie der Stick-Bau (Test-TcConfig). Gibt Fehlertexte zurueck. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)]$Connection, [object[]]$Others = @())
    $e = New-Object System.Collections.Generic.List[string]
    if (-not $Connection.Name.Trim()) { $e.Add('Bitte einen Namen angeben (so erscheint die Verbindung im Menue des Thin Clients).') }
    elseif (@($Others | Where-Object { $_.Name -eq $Connection.Name }).Count) { $e.Add("Es gibt schon eine Verbindung mit dem Namen ""$($Connection.Name)"".") }
    $cfg = ConvertTo-TcmPreset -Paths $Paths -Connections @($Connection)
    $cfg.DiskNumber = 0; $cfg.AdminPasswordHash = 'x'; $cfg.UserPasswordHash = 'x'
    if ($Connection.Login -eq 'auto') { $cfg.RdpPasswordB64 = 'eA==' }   # Passwort kommt erst beim Stick-Bau
    foreach ($m in (Test-TcConfig $cfg)) { $e.Add($m) }
    return , $e
}

function Import-TcmStickConnections {
    <# Verbindungen eines vorhandenen Sticks uebernehmen. Cisco-Dateien werden nach data\cisco kopiert.
       Gleiche Verbindungen (Server, Domaene, Anmeldeart, Benutzer) werden uebersprungen. Ohne Passwoerter. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)]$Settings, [Parameter(Mandatory)][AllowEmptyCollection()]$Existing)
    $added = New-Object System.Collections.ArrayList; $skipped = 0
    $pkg = ''; $prof = ''
    if ((Test-TcCiscoEnabled $Settings) -and $Settings.CiscoPackage -and $Settings.CiscoProfile) {
        $pkg = Import-TcmCiscoFile $Paths $Settings.CiscoPackage; $prof = Import-TcmCiscoFile $Paths $Settings.CiscoProfile
    }
    $all = @($Existing)
    foreach ($c in @(Get-TcRdpConnections $Settings)) {
        $key = ('{0}|{1}|{2}|{3}' -f $c.Server, $c.Domain, $c.Login, $c.User).ToLower()
        if (@($all | Where-Object { ('{0}|{1}|{2}|{3}' -f $_.Server, $_.Domain, $_.Login, $_.User).ToLower() -eq $key }).Count) { $skipped++; continue }
        $name = $(if ($c.Name) { $c.Name } else { Get-TcRdpConnLabel $c })
        $base = $name; $i = 2
        while (@($all | Where-Object { $_.Name -eq $name }).Count) { $name = "$base ($i)"; $i++ }
        $n = New-TcmConnection -Name $name -Server $c.Server -Domain $c.Domain -Login $c.Login -User $c.User -CertIgnore ([bool]$c.CertIgnore) `
            -CiscoEnabled ([bool]$pkg) -VpnAddress $(if ($pkg) { [string]$Settings.VpnAddress } else { '' }) -CiscoPackage $pkg -CiscoProfile $prof
        [void]$added.Add($n); $all += $n
    }
    return [pscustomobject]@{ Added = $added; Skipped = $skipped }
}

# -----------------------------------------------------------------------------
#  Selbstaktualisierung: zentraler Ordner bzw. GitHub-Release (Pruefsumme wie bei "Nach Updates suchen")
# -----------------------------------------------------------------------------
function Get-TcmAppVersion {
    param([Parameter(Mandatory)][string]$AppDir)
    $f = Join-Path $AppDir 'Build-ThinClientStick.ps1'
    if (-not (Test-Path -LiteralPath $f)) { return $null }
    $m = [regex]::Match([IO.File]::ReadAllText($f), "function Get-TcVersion \{ '([0-9.]+)' \}")
    if (-not $m.Success) { return $null }
    return $m.Groups[1].Value
}

function Find-TcmUpdate {
    <# Neuere Version im zentralen Ordner (<Sync>\ThinClientManager\app) oder auf GitHub? $null = aktuell.
       Zuerst der zentrale Ordner (Firmenstand), GitHub nur ohne zentralen Ordner oder mit -Github. #>
    param([Parameter(Mandatory)]$Settings, [switch]$Github, [int]$TimeoutSec = 10)
    $cur = ConvertTo-TcVersion (Get-TcVersion)
    if ($Settings.SyncPath) {
        $app = Join-Path $Settings.SyncPath 'ThinClientManager\app'
        $v = $null
        if (Test-Path -LiteralPath $app) { $v = Get-TcmAppVersion $app }
        if ($v -and (ConvertTo-TcVersion $v) -gt $cur) { return [pscustomobject]@{ Source = 'zentral'; Version = $v; Path = $app; Release = $null } }
        if (-not $Github) { return $null }
    }
    $r = Get-TcLatestRelease -TimeoutSec $TimeoutSec
    if ($r.Version -gt $cur) { return [pscustomobject]@{ Source = 'GitHub'; Version = $r.Tag.TrimStart('v'); Path = $null; Release = $r } }
    return $null
}

function Install-TcmApp {
    <# Ersetzt app\ durch eine neue Fassung: erst nach app.neu kopieren und pruefen, dann umbenennen.
       data\, tools\ und settings.json bleiben unberuehrt. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$From)
    if (-not $Paths.Portable) { throw 'Selbstaktualisierung nur im portablen Ordner ThinClientManager (mit Start.cmd).' }
    $v = Get-TcmAppVersion $From
    if (-not $v -or -not (Test-Path -LiteralPath (Join-Path $From 'ThinClientManager.ps1'))) { throw "Keine gueltige ThinClientManager-Fassung in $From." }
    $app = Join-Path $Paths.Root 'app'; $new = Join-Path $Paths.Root 'app.neu'; $old = Join-Path $Paths.Root 'app.alt'
    foreach ($d in $new, $old) { if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force } }
    Copy-Item -LiteralPath $From -Destination $new -Recurse
    if ((Get-TcmAppVersion $new) -ne $v) { throw 'Kopie unvollstaendig - nichts geaendert.' }
    Get-ChildItem -LiteralPath $new -Recurse -File | Unblock-File
    Rename-Item -LiteralPath $app -NewName 'app.alt'
    try { Rename-Item -LiteralPath $new -NewName 'app' }
    catch { Rename-Item -LiteralPath $old -NewName 'app'; throw "Umbenennen fehlgeschlagen, alte Fassung bleibt: $($_.Exception.Message)" }
    $sc = Join-Path (Split-Path -Parent $From) 'Start.cmd'
    if (Test-Path -LiteralPath $sc) { Copy-Item -LiteralPath $sc -Destination (Join-Path $Paths.Root 'Start.cmd') -Force }
    Remove-Item -LiteralPath $old -Recurse -Force -ErrorAction SilentlyContinue
    Write-TcLog "ThinClientManager auf v$v aktualisiert." 'OK'
    return $v
}

function Update-TcmSelf {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)]$Update)
    if ($Update.Source -eq 'zentral') { return Install-TcmApp -Paths $Paths -From $Update.Path }
    $dir = New-TcPrivateTempDir 'tc-selbst'
    try {
        $x = Save-TcRelease -Release $Update.Release -Dir $dir
        $app = @(Get-ChildItem -LiteralPath $x -Recurse -Directory -Filter 'app' | Where-Object {
                (Test-Path -LiteralPath (Join-Path $_.FullName 'ThinClientManager.ps1')) -and (Test-Path -LiteralPath (Join-Path $_.Parent.FullName 'Start.cmd')) } | Select-Object -First 1)
        if (-not $app) { throw "Die Download-Datei $($Update.Release.Name) enthaelt keinen ThinClientManager." }
        return Install-TcmApp -Paths $Paths -From $app[0].FullName
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

# -----------------------------------------------------------------------------
#  Thin Clients (Phase 1: Reports der angeschlossenen Sticks, wie die Uebersicht)
# -----------------------------------------------------------------------------
function Get-TcmClients {
    # TC_MANAGER_DEMO_STICK=<ordner mit reports\>: nur fuer Bilder der Doku (Beispieldaten statt echter Sticks)
    param([object[]]$Sticks = $(if ($env:TC_MANAGER_DEMO_STICK) { @([pscustomobject]@{ DataRoot = $env:TC_MANAGER_DEMO_STICK }) } else { @(Get-TcSticks) }))
    $list = @()
    foreach ($s in $Sticks) {
        $rep = Join-Path $s.DataRoot 'reports'
        if (-not (Test-Path -LiteralPath $rep)) { continue }
        foreach ($c in (Get-TcClients -Root $rep)) { $c | Add-Member -NotePropertyName Stick -NotePropertyValue $s.DataRoot -Force; $list += $c }
    }
    return , $list
}

# -----------------------------------------------------------------------------
#  Fremde Werkzeuge (ab v0.6.0): nur zur Laufzeit von der offiziellen Quelle, feste SHA-256, nach tools\.
#  Eigenstaendige Programme, nur aufgerufen (Lizenzen: THIRD_PARTY_NOTICES.md).
# -----------------------------------------------------------------------------
$script:TcmTools = @{
    KeePassXC = [pscustomobject]@{ Name = 'KeePassXC'; Version = '2.8.0'; File = 'KeePassXC-2.8.0-x64.zip'; SizeMB = 70
        Url = 'https://github.com/keepassxreboot/keepassxc/releases/download/2.8.0/KeePassXC-2.8.0-x64.zip'
        Sha256 = '48FF4F088E9CE70E241DA1270E5081528DBA77C38B17DAE4AA6690FFC50FC828'
        Dir = 'keepassxc-2.8.0'; Exe = 'KeePassXC-2.8.0-x64\keepassxc-cli.exe' }
    OpenSSH   = [pscustomobject]@{ Name = 'OpenSSH (Win32-OpenSSH)'; Version = '10.4.0.0p1'; File = 'OpenSSH-Win64.zip'; SizeMB = 6
        Url = 'https://github.com/PowerShell/Win32-OpenSSH/releases/download/10.4.0.0p1-Preview/OpenSSH-Win64.zip'
        Sha256 = 'B67FF8BECD203502190EC42AC7787C24C2CD3325ED7700485FE7A1C83D2A7957'
        Dir = 'openssh-10.4.0.0p1'; Exe = 'OpenSSH-Win64\ssh.exe' }
}

function Get-TcmTool {
    <# Pfad zum Werkzeug in tools\; laedt es beim ersten Mal (Pruefsumme Pflicht, sonst nichts entpackt).
       -Tool nur fuer Tests (andere Quelle/Pruefsumme). #>
    param([Parameter(Mandatory)][string]$Name, [Parameter(Mandatory)][string]$ToolsDir, $Tool = $script:TcmTools[$Name])
    if (-not $Tool) { throw "Unbekanntes Werkzeug: $Name" }
    $dir = Join-Path $ToolsDir $Tool.Dir; $exe = Join-Path $dir $Tool.Exe
    if (Test-Path -LiteralPath $exe -PathType Leaf) { return $exe }
    New-Item -ItemType Directory -Path $ToolsDir -Force | Out-Null
    $tmp = Join-Path $ToolsDir ('{0}.neu-{1}' -f $Tool.Dir, [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        Write-TcLog "Lade $($Tool.Name) $($Tool.Version) (einmalig, ca. $($Tool.SizeMB) MB) ..."
        $x = Save-TcRelease -Release ([pscustomobject]@{ Name = $Tool.File; Url = $Tool.Url; Digest = 'sha256:' + $Tool.Sha256 }) -Dir $tmp
        if (-not (Test-Path -LiteralPath (Join-Path $x $Tool.Exe) -PathType Leaf)) { throw "$($Tool.File) enthaelt $($Tool.Exe) nicht." }
        if ($Name -eq 'KeePassXC') { Add-TcmVcRuntime -Dir (Split-Path -Parent (Join-Path $x $Tool.Exe)) }
        if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
        Move-Item -LiteralPath $x -Destination $dir
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
    Write-TcLog "$($Tool.Name) $($Tool.Version) liegt in $dir." 'OK'
    return $exe
}

function Add-TcmVcRuntime {
    <# keepassxc-cli braucht die Visual-C++-Laufzeit. Installieren geht ohne Adminrechte nicht - deshalb die DLLs
       aus vc_redist.x64.exe (liegt KeePassXC bei, kam mit derselben Pruefsumme) OHNE Ausfuehren herausziehen
       (eingebettete CAB-Archive, expand.exe) und neben keepassxc-cli.exe legen. Nur gueltig von Microsoft
       signierte DLLs. Windows nimmt sie dann statt einer fehlenden oder aelteren installierten Laufzeit. #>
    param([Parameter(Mandatory)][string]$Dir)
    $redist = Join-Path $Dir 'vc_redist.x64.exe'
    if (-not (Test-Path -LiteralPath $redist)) { throw 'vc_redist.x64.exe fehlt im KeePassXC-Paket.' }
    $work = Join-Path $Dir ('vc-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $work | Out-Null
    try {
        $queue = New-Object System.Collections.Queue; $queue.Enqueue($redist); $n = 0; $dlls = @{}
        while ($queue.Count -and $n -lt 40) {
            $b = [IO.File]::ReadAllBytes($queue.Dequeue()); $i = 0
            while (($i = [Array]::IndexOf($b, [byte]0x4D, $i)) -ge 0 -and $i -lt $b.Length - 16) {
                if ($b[$i + 1] -eq 0x53 -and $b[$i + 2] -eq 0x43 -and $b[$i + 3] -eq 0x46 -and [BitConverter]::ToUInt32($b, $i + 4) -eq 0) {
                    $size = [BitConverter]::ToUInt32($b, $i + 8)
                    if ($size -gt 36 -and $i + $size -le $b.Length) {
                        $n++; $cab = Join-Path $work "c$n.cab"; $out = Join-Path $work "e$n"
                        $fs = [IO.File]::Create($cab); $fs.Write($b, $i, [int]$size); $fs.Close()
                        New-Item -ItemType Directory -Path $out | Out-Null
                        & expand.exe $cab "-F:*" $out | Out-Null
                        foreach ($f in Get-ChildItem -LiteralPath $out -File) {
                            if ($f.Name -match '^(.+\.dll)_amd64$') { $dlls[$Matches[1]] = $f.FullName }
                            elseif ($f.Length -gt 36) {
                                $h = New-Object byte[] 4; $s = [IO.File]::OpenRead($f.FullName); [void]$s.Read($h, 0, 4); $s.Close()
                                if ([Text.Encoding]::ASCII.GetString($h) -eq 'MSCF') { $queue.Enqueue($f.FullName) }
                            }
                        }
                        $i += [int]$size; continue
                    }
                }
                $i++
            }
            if ($dlls.ContainsKey('vcruntime140.dll') -and $dlls.ContainsKey('msvcp140.dll') -and $dlls.ContainsKey('vcruntime140_1.dll')) { break }
        }
        foreach ($k in 'vcruntime140.dll', 'vcruntime140_1.dll', 'msvcp140.dll') { if (-not $dlls.ContainsKey($k)) { throw "Visual-C++-Laufzeit: $k nicht in vc_redist.x64.exe gefunden." } }
        foreach ($k in $dlls.Keys) {
            $sig = Get-AuthenticodeSignature -LiteralPath $dlls[$k]
            if ($sig.Status -ne 'Valid' -or [string]$sig.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') { throw "Visual-C++-Laufzeit: $k ist nicht gueltig von Microsoft signiert - nicht verwendet." }
            Copy-Item -LiteralPath $dlls[$k] -Destination (Join-Path $Dir $k) -Force
        }
    } finally { Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
}

function Get-TcmSshDir {
    <# Ordner mit ssh.exe/ssh-keygen.exe: das in Windows eingebaute OpenSSH, sonst Win32-OpenSSH portable in tools\. #>
    param([Parameter(Mandatory)][string]$ToolsDir)
    $s = Get-Command ssh.exe -ErrorAction SilentlyContinue
    if ($s -and (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $s.Source) 'ssh-keygen.exe'))) { return (Split-Path -Parent $s.Source) }
    return (Split-Path -Parent (Get-TcmTool -Name OpenSSH -ToolsDir $ToolsDir))
}

# -----------------------------------------------------------------------------
#  Tresor (ab v0.6.0): KeePassXC-Datei data\tresor.kdbx, nur Master-Passwort.
#  Das Master-Passwort liegt nur im Speicher (SecureString) und geht nur ueber stdin an keepassxc-cli -
#  nie auf Platte, in Logs oder auf die Kommandozeile.
#  Aufbau: ThinClients/<geraet> (Benutzer admin, Passwort = admin-Passwort falls bekannt, Notizen =
#  Fingerprints, Anhaenge admin_ed25519 und known_hosts), ThinClients/<geraet> (user) (nur falls bekannt),
#  Verbindungen/<name> (Windows-Passwort der automatischen Anmeldung).
# -----------------------------------------------------------------------------
$script:TcmVault = $null

function ConvertTo-TcmSecure {
    param([AllowEmptyString()][string]$Plain)
    $s = New-Object Security.SecureString
    foreach ($ch in $Plain.ToCharArray()) { $s.AppendChar($ch) }
    $s.MakeReadOnly(); return $s
}

function ConvertFrom-TcmSecure {
    param([Parameter(Mandatory)][Security.SecureString]$Secure)
    $p = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($p) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($p) }
}

function ConvertTo-TcmArg {
    <# Ein Argument fuer die Windows-Kommandozeile quoten (Regeln von CommandLineToArgvW). #>
    param([AllowEmptyString()][string]$Value)
    if ($Value -eq '') { return '""' }
    if ($Value -notmatch '[\s"]') { return $Value }
    $sb = New-Object Text.StringBuilder; [void]$sb.Append('"'); $bs = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ($ch -eq '\') { $bs++; continue }
        if ($ch -eq '"') { [void]$sb.Append('\', 2 * $bs + 1); [void]$sb.Append('"') }
        else { if ($bs) { [void]$sb.Append('\', $bs) }; [void]$sb.Append($ch) }
        $bs = 0
    }
    if ($bs) { [void]$sb.Append('\', 2 * $bs) }
    [void]$sb.Append('"'); return $sb.ToString()
}

function Invoke-TcmKpx {
    <# Ruft keepassxc-cli auf. Geheimnisse (SecureString oder Text) gehen zeilenweise per stdin (UTF-8), nie
       auf die Kommandozeile. Gibt Rc, Bytes (stdout roh), Out (stdout Text) und Err zurueck. #>
    param([Parameter(Mandatory)][string]$Cli, [Parameter(Mandatory)][string[]]$Arguments, [object[]]$Secrets = @(), [int]$TimeoutSec = 120)
    $psi = New-Object Diagnostics.ProcessStartInfo
    $psi.FileName = $Cli; $psi.Arguments = (@($Arguments | ForEach-Object { ConvertTo-TcmArg $_ }) -join ' ')
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    $psi.WorkingDirectory = Split-Path -Parent $Cli
    $script:TcmKpxArgs = $psi.Arguments      # nur fuer Tests: enthaelt nie ein Geheimnis
    $p = [Diagnostics.Process]::Start($psi)
    try {
        $ms = New-Object IO.MemoryStream
        $outTask = $p.StandardOutput.BaseStream.CopyToAsync($ms); $errTask = $p.StandardError.ReadToEndAsync()
        $enc = New-Object Text.UTF8Encoding($false)
        try {
            foreach ($s in $Secrets) {
                $plain = $(if ($s -is [Security.SecureString]) { ConvertFrom-TcmSecure $s } else { [string]$s })
                $b = $enc.GetBytes($plain + "`n"); $plain = $null
                $p.StandardInput.BaseStream.Write($b, 0, $b.Length); [Array]::Clear($b, 0, $b.Length)
            }
            $p.StandardInput.BaseStream.Flush()
        } catch [IO.IOException] { }      # Programm hat schon beendet (z. B. Fehler) - Ergebnis unten
        finally { try { $p.StandardInput.Close() } catch { } }
        if (-not $p.WaitForExit($TimeoutSec * 1000)) { try { $p.Kill() } catch { }; throw 'keepassxc-cli antwortet nicht (Zeitlimit).' }
        [void]$outTask.Wait(10000); $err = $errTask.Result
        $bytes = $ms.ToArray()
        $err = (@(($err -split "`r?`n") | Where-Object { $_ -and $_ -notmatch '^(Passwort eingeben|Passwort wiederholen|Enter password|Repeat password)' }) -join "`n")
        return [pscustomobject]@{ Rc = $p.ExitCode; Bytes = $bytes; Out = $enc.GetString($bytes); Err = $err }
    } finally { $p.Dispose() }
}

function Get-TcmVaultPath { param([Parameter(Mandatory)]$Paths) Join-Path $Paths.Data 'tresor.kdbx' }

function Test-TcmVaultOpen { return [bool]($script:TcmVault -and $script:TcmVault.Pw) }

function Assert-TcmVaultOpen { if (-not (Test-TcmVaultOpen)) { throw 'Der Tresor ist gesperrt. Bitte zuerst entsperren (Reiter Einstellungen).' } }

function Invoke-TcmVault {
    <# keepassxc-cli <Befehl> -q <Optionen> <tresor> <rest> mit dem Master-Passwort (+ weitere Geheimnisse). #>
    param([Parameter(Mandatory)][string]$Command, [string[]]$Options = @(), [string[]]$Rest = @(), [object[]]$Secrets = @(), [switch]$NoThrow)
    Assert-TcmVaultOpen
    $v = $script:TcmVault
    $r = Invoke-TcmKpx -Cli $v.Cli -Arguments (@($Command, '-q') + $Options + @($v.Path) + $Rest) -Secrets (@($v.Pw) + $Secrets)
    if ($r.Rc -and -not $NoThrow) { throw "Tresor ($Command): $(if ($r.Err) { $r.Err } else { "Fehler $($r.Rc)" })" }
    return $r
}

function Open-TcmVault {
    <# Entsperrt den Tresor (prueft das Master-Passwort). Falsches Passwort -> Fehler, Tresor bleibt gesperrt. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][Security.SecureString]$Password, [Parameter(Mandatory)][string]$Cli)
    $path = Get-TcmVaultPath $Paths
    if (-not (Test-Path -LiteralPath $path)) { throw "Kein Tresor vorhanden ($path)." }
    $r = Invoke-TcmKpx -Cli $Cli -Arguments @('ls', '-q', $path) -Secrets @($Password)
    if ($r.Rc) { throw 'Master-Passwort falsch (oder die Tresor-Datei ist beschaedigt).' }
    $script:TcmVault = [pscustomobject]@{ Path = $path; Cli = $Cli; Pw = $Password }
    Write-TcLog 'Tresor entsperrt.'
}

function Close-TcmVault { $script:TcmVault = $null }

function New-TcmVault {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][Security.SecureString]$Password, [Parameter(Mandatory)][string]$Cli)
    $path = Get-TcmVaultPath $Paths
    if (Test-Path -LiteralPath $path) { throw "Es gibt schon einen Tresor ($path)." }
    if ((ConvertFrom-TcmSecure $Password).Length -lt 12) { throw 'Master-Passwort: mindestens 12 Zeichen.' }
    New-Item -ItemType Directory -Path $Paths.Data -Force | Out-Null
    $r = Invoke-TcmKpx -Cli $Cli -Arguments @('db-create', '-q', '-p', $path) -Secrets @($Password, $Password)
    if ($r.Rc -or -not (Test-Path -LiteralPath $path)) { throw "Tresor konnte nicht angelegt werden: $($r.Err)" }
    Open-TcmVault -Paths $Paths -Password $Password -Cli $Cli
    foreach ($g in 'ThinClients', 'Verbindungen') { [void](Invoke-TcmVault -Command 'mkdir' -Rest @($g)) }
    Write-TcLog "Tresor angelegt: $path" 'OK'
}

function Set-TcmVaultMaster {
    <# Master-Passwort aendern: das aktuelle muss stimmen. Danach gilt nur noch das neue. #>
    param([Parameter(Mandatory)][Security.SecureString]$Current, [Parameter(Mandatory)][Security.SecureString]$New)
    Assert-TcmVaultOpen
    $v = $script:TcmVault
    if ((ConvertFrom-TcmSecure $New).Length -lt 12) { throw 'Neues Master-Passwort: mindestens 12 Zeichen.' }
    $t = Invoke-TcmKpx -Cli $v.Cli -Arguments @('ls', '-q', $v.Path) -Secrets @($Current)
    if ($t.Rc) { throw 'Das aktuelle Master-Passwort stimmt nicht.' }
    $r = Invoke-TcmKpx -Cli $v.Cli -Arguments @('db-edit', '-q', '-p', $v.Path) -Secrets @($Current, $New, $New)
    if ($r.Rc) { throw "Master-Passwort nicht geaendert: $($r.Err)" }
    $t = Invoke-TcmKpx -Cli $v.Cli -Arguments @('ls', '-q', $v.Path) -Secrets @($New)
    if ($t.Rc) { throw 'Master-Passwort geaendert, aber der Tresor oeffnet sich mit dem neuen nicht - bitte pruefen!' }
    $v.Pw = $New
    Write-TcLog 'Master-Passwort des Tresors geaendert.' 'OK'
    Write-TcmAudit 'Master-Passwort geaendert'
    # Merker (ohne Geheimnis): beim naechsten Abgleich gilt das NEUE Passwort auch zentral
    if ($script:TcmVault.Path) { [IO.File]::WriteAllText((Join-Path (Split-Path -Parent $script:TcmVault.Path) 'tresor-master-geaendert.txt'), "Master-Passwort hier geaendert am $(Get-Date -Format 'yyyy-MM-dd HH:mm') von $env:USERNAME.
") }
}

function Test-TcmVaultEntry { param([Parameter(Mandatory)][string]$Entry) return ((Invoke-TcmVault -Command 'show' -Rest @($Entry) -NoThrow).Rc -eq 0) }

function Get-TcmVaultEntries {
    param([Parameter(Mandatory)][string]$Group)
    $r = Invoke-TcmVault -Command 'ls' -Rest @($Group) -NoThrow
    if ($r.Rc) { return @() }
    return @(($r.Out -split "`r?`n") | Where-Object { $_ -and $_ -notmatch '/$' })
}

function Get-TcmConnEntry { param([Parameter(Mandatory)][string]$Name) 'Verbindungen/' + ($Name -replace '[/\\]', '_') }

function Set-TcmVaultSecret {
    <# Eintrag anlegen oder aendern: Benutzer und Passwort (per stdin). Leeres Passwort = nur Benutzer/Notizen. #>
    param([Parameter(Mandatory)][string]$Entry, [string]$UserName = '', [Security.SecureString]$Password, [string]$Notes)
    $opt = @()
    if ($UserName) { $opt += @('-u', $UserName) }
    if ($PSBoundParameters.ContainsKey('Notes')) { $opt += @('--notes', $Notes) }
    $sec = @()
    if ($Password -and $Password.Length) { $opt += '-p'; $sec = @($Password) }
    $cmd = $(if (Test-TcmVaultEntry $Entry) { 'edit' } else { 'add' })
    if ($cmd -eq 'edit' -and -not $opt.Count) { return }
    # Gruppe fehlt in aelteren Tresoren (z. B. Tailnet ab v0.8.1): anlegen, 'gibt es schon' ignorieren
    if ($cmd -eq 'add' -and $Entry.Contains('/')) { [void](Invoke-TcmVault -Command 'mkdir' -Rest @($Entry.Substring(0, $Entry.LastIndexOf('/'))) -NoThrow) }
    [void](Invoke-TcmVault -Command $cmd -Options $opt -Rest @($Entry) -Secrets $sec)
    Write-TcmAudit 'Tresor-Eintrag gespeichert' $Entry
}

function Get-TcmVaultSecret {
    <# Passwort eines Eintrags als SecureString ($null = kein Eintrag oder leer). #>
    param([Parameter(Mandatory)][string]$Entry)
    $r = Invoke-TcmVault -Command 'show' -Options @('-s', '-a', 'Password') -Rest @($Entry) -NoThrow
    if ($r.Rc) { return $null }
    $t = $r.Out
    if ($t.EndsWith("`n")) { $t = $t.Substring(0, $t.Length - 1) }
    if ($t.EndsWith("`r")) { $t = $t.Substring(0, $t.Length - 1) }
    if (-not $t) { return $null }
    $s = ConvertTo-TcmSecure $t; $t = $null; return $s
}

function Remove-TcmVaultEntry { param([Parameter(Mandatory)][string]$Entry) if (Test-TcmVaultEntry $Entry) { [void](Invoke-TcmVault -Command 'rm' -Rest @($Entry)) } }

function Rename-TcmVaultEntry {
    param([Parameter(Mandatory)][string]$Entry, [Parameter(Mandatory)][string]$NewTitle)
    if (Test-TcmVaultEntry $Entry) { [void](Invoke-TcmVault -Command 'edit' -Options @('-t', $NewTitle) -Rest @($Entry)) }
}

function Get-TcmVaultAttachment {
    <# Anhang als Bytes ($null = fehlt). Export in eine Datei in einem nur fuer den Benutzer lesbaren Temp-Ordner,
       sofort gelesen und geloescht (ueber stdout wuerde Windows LF in CRLF aendern). #>
    param([Parameter(Mandatory)][string]$Entry, [Parameter(Mandatory)][string]$Name)
    $d = New-TcPrivateTempDir 'tc-key'
    try {
        $f = Join-Path $d 'export'
        $r = Invoke-TcmVault -Command 'attachment-export' -Rest @($Entry, $Name, $f) -NoThrow
        if ($r.Rc -or -not (Test-Path -LiteralPath $f)) { return $null }
        $b = [IO.File]::ReadAllBytes($f)
        if (-not $b.Length) { return $null }
        if ($env:TC_MANAGER_TEST_CORRUPT_EXPORT) { $b[0] = $b[0] -bxor 1 }    # nur Tests: Pruefung muss scheitern
        return , $b
    } finally { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue }
}
function Get-TcmKeyFingerprint {
    <# SHA256-Fingerprint (wie ssh-keygen -l) aus einem privaten OpenSSH-Schluessel ohne Passphrase. #>
    param([Parameter(Mandatory)][byte[]]$PrivateKey)
    $txt = [Text.Encoding]::ASCII.GetString($PrivateKey)
    $m = [regex]::Match($txt, '-----BEGIN OPENSSH PRIVATE KEY-----(.+?)-----END OPENSSH PRIVATE KEY-----', 'Singleline')
    if (-not $m.Success) { throw 'Kein privater OpenSSH-Schluessel.' }
    $b = [Convert]::FromBase64String(($m.Groups[1].Value -replace '\s', ''))
    $magic = [Text.Encoding]::ASCII.GetBytes("openssh-key-v1`0")
    for ($i = 0; $i -lt $magic.Length; $i++) { if ($b[$i] -ne $magic[$i]) { throw 'Unbekanntes Schluesselformat.' } }
    $pos = $magic.Length
    $readLen = { param($at) ([int]$b[$at] -shl 24) -bor ([int]$b[$at + 1] -shl 16) -bor ([int]$b[$at + 2] -shl 8) -bor [int]$b[$at + 3] }
    for ($k = 0; $k -lt 3; $k++) { $pos += 4 + (& $readLen $pos) }       # ciphername, kdfname, kdfoptions
    $pos += 4                                                               # Anzahl Schluessel
    $len = & $readLen $pos; $pos += 4
    $blob = New-Object byte[] $len; [Array]::Copy($b, $pos, $blob, 0, $len)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return 'SHA256:' + ([Convert]::ToBase64String($sha.ComputeHash($blob)).TrimEnd('=')) } finally { $sha.Dispose() }
}

# -----------------------------------------------------------------------------
#  Inventar (ab v0.6.0): data\clients\<geraet>.json + data\clients\<geraet>\ (Report, Logs, known_hosts).
#  Keine Datenbank. Private Schluessel liegen NIE im Inventar, nur im Tresor.
# -----------------------------------------------------------------------------
function Get-TcmClientDir { param([Parameter(Mandatory)]$Paths) Join-Path $Paths.Data 'clients' }

function ConvertFrom-TcmReport {
    <# report.txt -> Felder fuer das Inventar. #>
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $f = Get-TcFields $Text
    $lines = $Text -split "`r?`n"
    $hk = @()
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^SSH-Host-Key\s*:\s*(.+?)\s*$') {
            $hk += $Matches[1]
            for ($j = $i + 1; $j -lt $lines.Count -and $lines[$j] -match '^\s{10,}(\S.*?)\s*$'; $j++) { $hk += $Matches[1] }
        }
    }
    $date = [string]$f['Datum']
    $iso = ''; $dm = [regex]::Match($date, '^(\d{4}-\d{2}-\d{2})\s+(\d{2}:\d{2}:\d{2})')
    if ($dm.Success) { $iso = "$($dm.Groups[1].Value) $($dm.Groups[2].Value)" }
    $ip = ([string]$f['IP-Adresse (LAN)']) -replace '\s.*$', ''
    if ($ip -notmatch '^[0-9]{1,3}(\.[0-9]{1,3}){3}$') { $ip = '' }
    $mac = ''; $nic = ''
    $mm = [regex]::Match(([string]$f['MAC-Adresse']), '^([0-9A-Fa-f:]{17})\s*\((.*)\)')
    if ($mm.Success) { $mac = $mm.Groups[1].Value.ToLower(); $nic = $mm.Groups[2].Value }
    $ver = ''; $vm = [regex]::Match(([string]$f['Stick-Build']), 'Builder v([0-9][0-9.]*)')
    if ($vm.Success) { $ver = $vm.Groups[1].Value }
    $akfp = ''; $am = [regex]::Match(([string]$f['Admin-Schluessel']), 'SHA256:[A-Za-z0-9+/]+')
    if ($am.Success) { $akfp = $am.Value }
    $cisco = @($lines | Where-Object { $_ -match '^Cisco' } | ForEach-Object { $_.Trim() }) -join '; '
    $ts = $null                                     # Fernzugang ueber Tailscale (ab v0.8.0)
    if ([string]$f['Tailscale']) {
        $tsIp = [string]$f['Tailnet-IP']; if (-not (Test-TcmTailnetIp $tsIp)) { $tsIp = '' }
        $nk = [string]$f['Tailnet-Geraet']; if ($nk -notmatch '^nodekey:[0-9a-f]+$') { $nk = '' }
        $ts = [pscustomobject]@{ Text = [string]$f['Tailscale']; Server = [string]$f['Tailnet-Server']; NodeKey = $nk; Ip = $tsIp }
    }
    [pscustomobject]@{
        Hostname = [string]$f['Hostname']; Ip = $ip; Mac = $mac; Nic = $nic; InstalledAt = $iso; DateText = $date
        Hardware = [pscustomobject]@{ Vendor = [string]$f['Hersteller']; Model = [string]$f['Modell']; Serial = [string]$f['Seriennummer']; Cpu = [string]$f['CPU']; Ram = [string]$f['RAM']; Disk = [string]$f['Platte'] }
        Os = [string]$f['Betriebssystem']; BootMode = [string]$f['Bootmodus']; Version = $ver; Build = [string]$f['Stick-Build']
        Options = [pscustomobject]@{ Rdp = [string]$f['RDP-Server']; RdpLogin = [string]$f['RDP-Anmeldung']; RdpCert = [string]$f['RDP-Zertifikat']; Terminal = [string]$f['Terminal (user)']
            ReadOnly = [string]$f['Nur-Lesen-Modus']; Vnc = [string]$f['Fernwartung (VNC)']; Updates = [string]$f['Updates']; Cisco = $cisco }
        Fingerprints = [pscustomobject]@{ HostKeys = @($hk); AdminKey = $akfp }
        Tailnet = $ts
    }
}

function Read-TcmInventory {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$Hostname)
    return (Read-TcmJson (Join-Path (Get-TcmClientDir $Paths) "$Hostname.json"))
}

function Save-TcmInventory {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)]$Record)
    if ($Record.Hostname -notmatch '^[A-Za-z0-9][A-Za-z0-9.-]*$') { throw "Ungueltiger Geraetename: $($Record.Hostname)" }
    foreach ($p in $Record.PSObject.Properties.Name) { if ($p -match 'Password|PrivateKey') { throw 'Das Inventar enthaelt keine Passwoerter oder privaten Schluessel.' } }
    Write-TcmFile (Join-Path (Get-TcmClientDir $Paths) "$($Record.Hostname).json") ($Record | ConvertTo-Json -Depth 6)
}

function Get-TcmInventory {
    <# Alle Geraete des Inventars (Report-Felder wie die Uebersicht + JSON). #>
    param([Parameter(Mandatory)]$Paths)
    $root = Get-TcmClientDir $Paths
    $list = @()
    foreach ($c in (Get-TcClients -Root $root)) {
        $j = Read-TcmJson (Join-Path $root "$($c.Id).json")
        if (-not $j) { continue }
        $c | Add-Member -NotePropertyName Source -NotePropertyValue 'Inventar' -Force
        $c | Add-Member -NotePropertyName Inv -NotePropertyValue $j -Force
        $c.Login = [bool]($j.PSObject.Properties['KeyInVault'] -and $j.KeyInVault)
        if ((-not $c.Ip) -and $j.Ip) { $c.Ip = [string]$j.Ip }
        if ($j.PSObject.Properties['Tailnet'] -and $j.Tailnet -and $j.Tailnet.PSObject.Properties['Ip'] -and $j.Tailnet.Ip) { $c.TailnetIp = [string]$j.Tailnet.Ip }
        $list += $c
    }
    return , $list
}

function Remove-TcmSecretFile {
    <# Datei vor dem Loeschen mit Zufallsdaten ueberschreiben. Auf Flash-Speicher (USB-Stick, SSD) garantiert
       das NICHT, dass die alten Daten physisch weg sind (Wear-Leveling) - siehe SICHERHEIT.md. #>
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
    $len = (Get-Item -LiteralPath $Path).Length
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $buf = New-Object byte[] ([Math]::Max(1, [Math]::Min($len, 1MB)))
        $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Write, [IO.FileShare]::None, 4096, [IO.FileOptions]::WriteThrough)
        try { $done = 0L; while ($done -lt $len) { $rng.GetBytes($buf); $n = [int][Math]::Min($buf.Length, $len - $done); $fs.Write($buf, 0, $n); $done += $n }; $fs.Flush($true) }
        finally { $fs.Dispose() }
    } finally { $rng.Dispose() }
    Remove-Item -LiteralPath $Path -Force
    if (Test-Path -LiteralPath $Path) { throw "Konnte $Path nicht loeschen." }
}

function Find-TcmNewReports {
    <# Report-Ordner auf den Sticks, die noch zu uebernehmen sind: mit privatem Schluessel (noch nicht im Tresor)
       oder noch nicht (bzw. in neuerer Fassung) im Inventar. #>
    param([Parameter(Mandatory)]$Paths, [object[]]$Sticks = @(Get-TcSticks))
    $out = @()
    foreach ($s in $Sticks) {
        $rep = Join-Path $s.DataRoot 'reports'
        if (-not (Test-Path -LiteralPath $rep)) { continue }
        foreach ($d in Get-ChildItem -LiteralPath $rep -Directory) {
            $rf = Join-Path $d.FullName 'report.txt'
            if (-not (Test-Path -LiteralPath $rf)) { continue }
            $hasKey = Test-Path -LiteralPath (Join-Path $d.FullName 'admin_ed25519')
            $info = ConvertFrom-TcmReport ([IO.File]::ReadAllText($rf, [Text.Encoding]::UTF8))
            $hn = $(if ($info.Hostname -match '^[A-Za-z0-9][A-Za-z0-9.-]*$') { $info.Hostname } else { $d.Name })
            $inv = Read-TcmInventory $Paths $hn
            $newer = (-not $inv) -or ([string]$inv.InstalledAt -lt [string]$info.InstalledAt)
            if ($hasKey -or $newer) { $out += [pscustomobject]@{ Dir = $d.FullName; Hostname = $hn; HasKey = $hasKey; Stick = $s.DataRoot } }
        }
    }
    return , $out
}

function Import-TcmReport {
    <# Ein Report-Ordner vom Stick: Inventar + Tresor -> Pruefung (Fingerprint und Inhalt aus dem Tresor
       zurueckgelesen) -> ERST DANN privaten Schluessel und connect.cmd auf dem Stick ueberschreiben und loeschen.
       Schlaegt etwas fehl, wird auf dem Stick nichts geloescht. Gibt ein Ergebnis-Objekt zurueck. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$Dir)
    $res = [pscustomobject]@{ Dir = $Dir; Hostname = (Split-Path -Leaf $Dir); Ok = $false; KeyDeleted = $false; Message = '' }
    try {
        $rf = Join-Path $Dir 'report.txt'
        if (-not (Test-Path -LiteralPath $rf)) { throw 'Kein report.txt (Installation nicht fertig?).' }
        $info = ConvertFrom-TcmReport ([IO.File]::ReadAllText($rf, [Text.Encoding]::UTF8))
        $hn = $(if ($info.Hostname -match '^[A-Za-z0-9][A-Za-z0-9.-]*$') { $info.Hostname } else { Split-Path -Leaf $Dir })
        $res.Hostname = $hn
        $keyFile = Join-Path $Dir 'admin_ed25519'; $hasKey = Test-Path -LiteralPath $keyFile -PathType Leaf
        if ($hasKey) { Assert-TcmVaultOpen }
        $inv = Read-TcmInventory $Paths $hn
        if ($inv -and $inv.Mac -and $info.Mac -and $inv.Mac -ne $info.Mac) {
            throw "Im Inventar gibt es schon ein Geraet $hn mit anderer MAC-Adresse ($($inv.Mac)). Nichts uebernommen - bitte pruefen."
        }
        if ($inv -and [string]$inv.InstalledAt -gt [string]$info.InstalledAt) {
            throw "Dieser Report ($($info.InstalledAt)) ist aelter als der im Inventar ($($inv.InstalledAt)) - das Geraet wurde seitdem neu installiert. Nichts uebernommen, auf dem Stick nichts geloescht."
        }
        $sameInstall = $inv -and [string]$inv.InstalledAt -eq [string]$info.InstalledAt
        $root = Get-TcmClientDir $Paths; $cdir = Join-Path $root $hn
        # Bei Neuinstallation: alten Stand ins Archiv (data\clients-archiv\<geraet>-<datum>)
        if ($inv -and -not $sameInstall -and (Test-Path -LiteralPath $cdir)) {
            $arch = Join-Path $Paths.Data ('clients-archiv\{0}-{1}' -f $hn, ([string]$inv.InstalledAt -replace '[^0-9]', ''))
            New-Item -ItemType Directory -Path (Split-Path -Parent $arch) -Force | Out-Null
            if (-not (Test-Path -LiteralPath $arch)) { Move-Item -LiteralPath $cdir -Destination $arch; Copy-Item -LiteralPath (Join-Path $root "$hn.json") -Destination "$arch\inventar.json" }
        }
        # Dateien ins Inventar: alles ausser privatem Schluessel und connect.cmd
        New-Item -ItemType Directory -Path $cdir -Force | Out-Null
        foreach ($i in Get-ChildItem -LiteralPath $Dir) {
            if ($i.Name -in 'admin_ed25519', 'connect.cmd') { continue }
            Copy-Item -LiteralPath $i.FullName -Destination $cdir -Recurse -Force
        }
        $rec = [pscustomobject]@{
            Format = 1; Hostname = $hn; Ip = $info.Ip; Mac = $info.Mac; Nic = $info.Nic; Hardware = $info.Hardware; Os = $info.Os
            BootMode = $info.BootMode; Version = $info.Version; Build = $info.Build; InstalledAt = $info.InstalledAt
            Result = ((Get-Content -LiteralPath (Join-Path $Dir 'status.txt') -TotalCount 1 -ErrorAction SilentlyContinue) -join '').Trim()
            Options = $info.Options; Fingerprints = $info.Fingerprints; TailnetReport = $info.Tailnet
            Tailnet = $(if ($sameInstall -and $inv.PSObject.Properties['Tailnet']) { $inv.Tailnet } else { $null })
            KeyInVault = $(if ($sameInstall) { [bool]$inv.KeyInVault } else { $false })
            Imported = [pscustomobject]@{ At = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); By = $env:USERNAME; From = $Dir }
            Status = $(if ($sameInstall -and $inv.PSObject.Properties['Status']) { $inv.Status } else { $null })
            LastCheck = $(if ($sameInstall -and $inv.PSObject.Properties['LastCheck']) { $inv.LastCheck } else { $null })
        }
        Save-TcmInventory $Paths $rec
        if (-not $hasKey) {
            $res.Ok = $true
            $res.Message = $(if ($rec.KeyInVault) { 'Inventar aktualisiert (Schluessel ist schon im Tresor).' } else { 'Nur ins Inventar: kein privater Schluessel auf dem Stick.' })
            return $res
        }
        # Tresor: Eintrag, Schluessel, known_hosts
        $keyBytes = [IO.File]::ReadAllBytes($keyFile)
        $fp = Get-TcmKeyFingerprint $keyBytes
        if ($info.Fingerprints.AdminKey -and $fp -ne $info.Fingerprints.AdminKey) { throw "Der Schluessel auf dem Stick passt nicht zum Report ($fp statt $($info.Fingerprints.AdminKey)). Nichts geloescht." }
        $notes = @("Thin Client $hn", "Installiert: $($info.InstalledAt)", "MAC: $($info.Mac)", "Admin-Schluessel: $fp") + @($info.Fingerprints.HostKeys | ForEach-Object { "SSH-Host-Key: $_" })
        $entry = "ThinClients/$hn"
        Set-TcmVaultSecret -Entry $entry -UserName 'admin' -Notes ($notes -join "`n")
        [void](Invoke-TcmVault -Command 'attachment-import' -Options @('-f') -Rest @($entry, 'admin_ed25519', $keyFile))
        $kh = Join-Path $Dir 'known_hosts'
        if (Test-Path -LiteralPath $kh) { [void](Invoke-TcmVault -Command 'attachment-import' -Options @('-f') -Rest @($entry, 'known_hosts', $kh)) }
        # Pruefung: aus dem Tresor zuruecklesen, Inhalt und Fingerprint vergleichen
        $back = Get-TcmVaultAttachment -Entry $entry -Name 'admin_ed25519'
        if (-not $back) { throw 'Pruefung fehlgeschlagen: Schluessel nicht im Tresor gefunden. Nichts geloescht.' }
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $same = [Convert]::ToBase64String($sha.ComputeHash($back)) -eq [Convert]::ToBase64String($sha.ComputeHash($keyBytes)) } finally { $sha.Dispose() }
        $fpBack = $null; try { $fpBack = Get-TcmKeyFingerprint $back } catch { }
        if (-not $same -or $fpBack -ne $fp) { throw 'Pruefung fehlgeschlagen: Der Schluessel im Tresor weicht vom Stick ab. Nichts geloescht.' }
        $rec.KeyInVault = $true
        $rec | Add-Member -NotePropertyName KeyFingerprint -NotePropertyValue $fp -Force
        Save-TcmInventory $Paths $rec
        Write-TcLog "Import $($hn): Schluessel im Tresor gespeichert und geprueft ($fp)." 'OK'
        # Erst jetzt: vom Stick loeschen (vorher ueberschreiben)
        Remove-TcmSecretFile $keyFile
        Remove-TcmSecretFile (Join-Path $Dir 'connect.cmd')
        $res.KeyDeleted = $true
        $note = @("Uebernommen in den ThinClientManager am $(Get-Date -Format 'yyyy-MM-dd HH:mm') (Windows-Benutzer $env:USERNAME).",
            "Der private SSH-Schluessel liegt jetzt nur noch im Tresor. admin_ed25519 und connect.cmd wurden",
            "auf diesem Stick ueberschrieben und geloescht. Verbinden: ThinClientManager, Reiter Thin Clients.")
        [IO.File]::WriteAllText((Join-Path $Dir 'UEBERNOMMEN.txt'), ($note -join "`r`n") + "`r`n", (New-Object Text.UTF8Encoding($false)))
        Write-TcLog "Import $($hn): privater Schluessel und connect.cmd auf dem Stick geloescht." 'OK'
        $res.Ok = $true; $res.Message = 'Uebernommen, Schluessel geprueft, vom Stick geloescht.'
        Write-TcmAudit 'Import vom Stick' $hn $Paths
    } catch {
        $res.Message = $_.Exception.Message
        Write-TcLog "Import $($res.Hostname): $($res.Message)" 'WARN'
    }
    return $res
}

# -----------------------------------------------------------------------------
#  SSH mit Schluessel aus dem Tresor (ab v0.6.0). Schluessel in einen eindeutigen, nur fuer den Benutzer
#  lesbaren Temp-Ordner (tc-key-<guid>\<geraet>), danach IMMER loeschen.
# -----------------------------------------------------------------------------
function New-TcmKeyDir {
    param([Parameter(Mandatory)][string]$Hostname)
    if ($Hostname -notmatch '^[A-Za-z0-9][A-Za-z0-9.-]*$') { throw 'Geraetename ungueltig.' }
    $entry = "ThinClients/$Hostname"
    $key = Get-TcmVaultAttachment -Entry $entry -Name 'admin_ed25519'
    if (-not $key) { throw "Im Tresor liegt kein SSH-Schluessel fuer $Hostname." }
    $kh = Get-TcmVaultAttachment -Entry $entry -Name 'known_hosts'
    $base = New-TcPrivateTempDir 'tc-key'
    $d = Join-Path $base $Hostname
    New-Item -ItemType Directory -Path $d | Out-Null
    [IO.File]::WriteAllBytes((Join-Path $d 'admin_ed25519'), $key); [Array]::Clear($key, 0, $key.Length)
    if ($kh) { [IO.File]::WriteAllBytes((Join-Path $d 'known_hosts'), $kh) }
    return $d
}

function Remove-TcmKeyDir {
    param([string]$Dir)
    if (-not $Dir) { return }
    $base = Split-Path -Parent $Dir
    if ((Split-Path -Leaf $base) -notmatch '^tc-key-[0-9a-f]{32}$') { return }
    Remove-Item -LiteralPath $base -Recurse -Force -ErrorAction SilentlyContinue
}

function Clear-TcmStaleTemp {
    <# Reste abgebrochener Sitzungen (Fenster per X geschlossen, Absturz): Schluessel-Ordner aelter als 12 Stunden. #>
    foreach ($d in Get-ChildItem -LiteralPath (Get-Item -LiteralPath $env:TEMP).FullName -Directory -ErrorAction SilentlyContinue) {
        if ($d.Name -match '^(tc-key-[0-9a-f]{32}|tc-ssh-[0-9a-f]{32})$' -and $d.LastWriteTime -lt (Get-Date).AddHours(-12)) {
            Remove-Item -LiteralPath $d.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

# Laeuft auf dem Thin Client als admin, ohne sudo. Ausgabe: "TCSTAT name=wert".
$script:TcmStatusScript = @'
#!/bin/bash
v() { printf 'TCSTAT %s=%s\n' "$1" "$(printf '%s' "$2" | tr '\n' ';' | sed 's/;*$//')"; }
v host "$(hostname)"
v uptime "$(uptime -p 2>/dev/null)"
v boot "$(uptime -s 2>/dev/null)"
v os "$(. /etc/os-release 2>/dev/null; echo "$PRETTY_NAME") / Kernel $(uname -r)"
v build "$(sed -n 's/^build=//p' /etc/thinclient-builder.installed 2>/dev/null)"
U="$(apt-get -s -o Debug::NoLocking=1 dist-upgrade 2>/dev/null | grep '^Inst ')"
v updates "$(printf '%s' "$U" | grep -c '^Inst ') (davon Sicherheit: $(printf '%s' "$U" | grep -ci securit); Paketlisten vom $(stat -c %y /var/lib/apt/lists 2>/dev/null | cut -d. -f1))"
v reboot "$([ -f /var/run/reboot-required ] && echo 'ja, Neustart noetig' || echo nein)"
v disk "$(df -h --output=used,size,pcent / 2>/dev/null | tail -n1 | awk '{print $1" von "$2" belegt ("$3")"}')"
v readonly "$(/usr/local/sbin/thinclient-readonly status 2>&1)"
v terminal "$(/usr/local/sbin/thinclient-terminal status 2>&1)"
if [ -x /opt/cisco/secureclient/bin/vpn ]; then
    v cisco "installiert, Dienst $(systemctl is-active vpnagentd 2>/dev/null); $(timeout 10 /opt/cisco/secureclient/bin/vpn -s state 2>/dev/null | grep -m1 -i 'state:' | sed 's/.*[Ss]tate: *//')"
else v cisco "nicht installiert"; fi
v vnc "$(. /etc/thinclient/thinclient.conf 2>/dev/null; echo "an: ${TC_VNC:-?}, Zustimmung: ${TC_VNC_CONSENT:-?}")"
if [ -x /usr/local/sbin/thinclient-tailscale ]; then v tailscale "$(/usr/local/sbin/thinclient-tailscale status 2>/dev/null | sed -n 's/^Fernzugang *: //p;s/^Zustand *: //p;s/^Tailnet-IP *: //p' | paste -sd',' | sed 's/,/, /g')"; else v tailscale "nicht eingerichtet"; fi
'@

$script:TcmLogsScript = @'
#!/bin/bash
s() { echo; echo "===== $1 ====="; }
echo "Logs von $(hostname), geholt $(date '+%Y-%m-%d %H:%M:%S %Z')"
s "uptime"; uptime
s "Platte"; df -h 2>&1
s "Journal: dieser Start, Warnungen und Fehler"; journalctl -b -p warning --no-pager -n 500 2>&1
s "Journal: vorheriger Start, Fehler"; journalctl -b -1 -p err --no-pager -n 300 2>&1
s "Journal: dieser Start, letzte 1500 Zeilen"; journalctl -b --no-pager -n 1500 2>&1
s "apt (Verlauf)"; tail -n 200 /var/log/apt/history.log 2>&1
s "unattended-upgrades"; tail -n 200 /var/log/unattended-upgrades/unattended-upgrades.log 2>&1
'@

function Invoke-TcmSsh {
    <# Nicht-interaktiver SSH-Befehl als admin (Schluessel aus dem Tresor, Host-Key gegen known_hosts aus dem
       Tresor). Kurze Zeitlimits, keine Wiederholung. Gibt Rc, Out, Err zurueck. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$Hostname, [Parameter(Mandatory)][string]$Address,
          [Parameter(Mandatory)][string]$Script, [int]$TimeoutSec = 40)
    if ($Address -notmatch '^[A-Za-z0-9.-]+$') { throw 'Adresse ungueltig.' }
    $sshDir = Get-TcmSshDir -ToolsDir $Paths.Tools
    $d = New-TcmKeyDir -Hostname $Hostname
    try {
        $key = Join-Path $d 'admin_ed25519'; $kh = Join-Path $d 'known_hosts'
        if (-not (Test-Path -LiteralPath $kh)) { [IO.File]::WriteAllText($kh, '') }
        $argList = @('-i', $key, '-o', 'IdentitiesOnly=yes', '-o', "UserKnownHostsFile=$kh", '-o', "HostKeyAlias=$Hostname", '-o', 'StrictHostKeyChecking=yes',
            '-o', 'BatchMode=yes', '-o', 'ConnectTimeout=5', '-o', 'ServerAliveInterval=5', '-o', 'ServerAliveCountMax=2', '-o', 'LogLevel=ERROR',
            "admin@$Address", (New-TcRemoteCommand $Script))
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = Join-Path $sshDir 'ssh.exe'; $psi.Arguments = (@($argList | ForEach-Object { ConvertTo-TcmArg $_ }) -join ' ')
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.RedirectStandardInput = $true
        $psi.StandardOutputEncoding = [Text.Encoding]::UTF8; $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
        $p = [Diagnostics.Process]::Start($psi)
        try {
            $p.StandardInput.Close()
            $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
            if (-not $p.WaitForExit($TimeoutSec * 1000)) { try { $p.Kill() } catch { }; return [pscustomobject]@{ Rc = -1; Out = ''; Err = "Keine Antwort innerhalb von $TimeoutSec s." } }
            [void]$o.Wait(5000); [void]$e.Wait(5000)
            return [pscustomobject]@{ Rc = $p.ExitCode; Out = $o.Result; Err = $e.Result.Trim() }
        } finally { $p.Dispose() }
    } finally { Remove-TcmKeyDir $d }
}

function Get-TcmSshError {
    param($R)
    if ($R.Rc -eq 255 -and $R.Err -match 'REMOTE HOST IDENTIFICATION|Host key verification failed') { return 'Der Host-Schluessel stimmt nicht: ein anderes Geraet unter dieser Adresse oder das Geraet wurde neu installiert. Nicht verbunden.' }
    if ($R.Rc -eq 255 -and $R.Err -match 'Permission denied') { return 'Anmeldung abgelehnt: Der Schluessel im Tresor passt nicht (Geraet neu installiert?).' }
    if ($R.Rc -eq 255 -or $R.Rc -eq -1) { return "Keine Verbindung: $($R.Err)" }
    return "Fehler $($R.Rc): $($R.Err)"
}

function Update-TcmClientStatus {
    <# Status abfragen und mit Zeitstempel im Inventar speichern. Nicht erreichbar: nur der Versuch wird vermerkt,
       der letzte bekannte Stand bleibt. Gibt das Inventar-Objekt und ggf. die Fehlermeldung zurueck. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$Hostname, [Parameter(Mandatory)][string]$Address)
    $inv = Read-TcmInventory $Paths $Hostname
    if (-not $inv) { throw "$Hostname ist nicht im Inventar." }
    $now = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $r = Invoke-TcmSsh -Paths $Paths -Hostname $Hostname -Address $Address -Script $script:TcmStatusScript -TimeoutSec 40
    $err = $null
    if ($r.Rc -eq 0) {
        $st = [ordered]@{ At = $now; Address = $Address }
        foreach ($l in ($r.Out -split "`r?`n")) { if ($l -match '^TCSTAT ([a-z]+)=(.*)$') { $st[$Matches[1]] = $Matches[2] } }
        $inv | Add-Member -NotePropertyName Status -NotePropertyValue ([pscustomobject]$st) -Force
        if ($Address -match '^[0-9.]+$' -and -not (Test-TcmTailnetIp $Address)) { $inv.Ip = $Address }
    } else { $err = Get-TcmSshError $r }
    $inv | Add-Member -NotePropertyName LastCheck -NotePropertyValue ([pscustomobject]@{ At = $now; Ok = ($r.Rc -eq 0); Address = $Address; Message = $(if ($err) { $err } else { '' }) }) -Force
    Save-TcmInventory $Paths $inv
    Write-TcLog "Status $($Hostname): $(if ($err) { $err } else { 'OK' })" $(if ($err) { 'WARN' } else { 'OK' })
    Write-TcmAudit 'Status abgefragt' "$Hostname ($(if ($err) { 'nicht erreichbar' } else { 'OK' }))" $Paths
    return [pscustomobject]@{ Inventory = $inv; Error = $err }
}

function Save-TcmClientLogs {
    <# Logs vom Geraet holen -> data\clients\<geraet>\logs-<zeit>.txt. Gibt den Pfad zurueck. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$Hostname, [Parameter(Mandatory)][string]$Address)
    $r = Invoke-TcmSsh -Paths $Paths -Hostname $Hostname -Address $Address -Script $script:TcmLogsScript -TimeoutSec 90
    if ($r.Rc -ne 0 -and -not $r.Out) { throw (Get-TcmSshError $r) }
    $dir = Join-Path (Get-TcmClientDir $Paths) $Hostname
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $f = Join-Path $dir ('logs-{0}.txt' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    [IO.File]::WriteAllText($f, ($r.Out -replace "(?<!`r)`n", "`r`n"), (New-Object Text.UTF8Encoding($true)))
    $inv = Read-TcmInventory $Paths $Hostname
    if ($inv) { $inv | Add-Member -NotePropertyName LastLogs -NotePropertyValue ([pscustomobject]@{ At = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); File = (Split-Path -Leaf $f) }) -Force; Save-TcmInventory $Paths $inv }
    Write-TcLog "Logs von $Hostname gespeichert: $f" 'OK'
    Write-TcmAudit 'Logs geholt' $Hostname $Paths
    return $f
}

# -----------------------------------------------------------------------------
#  Tailnet (ab v0.8.1): Geraete im Tailnet anzeigen, freigeben und entfernen, Regeln erzeugen.
#  Tailscale: OAuth-Client (Client-ID in settings.json, Secret im Tresor), Recht devices:core.
#  Headscale: API-Key (im Tresor; volle Admin-Rechte - siehe SICHERHEIT.md). Kein Freigabe-Schritt:
#  mit Auth-Key angemeldete Geraete sind dort sofort drin.
#  Sicherheitsregel: Freigeben/Entfernen nur fuer Geraete mit einem der eingestellten Tags.
# -----------------------------------------------------------------------------
$script:TcmTailnetEntry = 'Tailnet/API-Zugang'
$script:TcmTailnetScope = ''     # Rechte des OAuth-Clients aus der letzten Token-Antwort (nur Tailscale)

function Get-TcmTailnetConfig {
    param([Parameter(Mandatory)]$Settings)
    $t = $Settings.Tailnet
    $server = ([string]$t.Server).Trim().TrimEnd('/')
    $hs = [bool]($server -and $server -notmatch '^https://(login|controlplane)\.tailscale\.com$')
    $tags = @(([string]$t.Tags) -split '[,\s]+' | Where-Object { $_ -match '^tag:[A-Za-z0-9-]+$' })
    if (-not $tags.Count) { $tags = @('tag:thinclient') }
    [pscustomobject]@{
        Headscale = $hs; Server = $server; ClientId = ([string]$t.ClientId).Trim(); Tags = $tags
        Api = $(if ($hs) { "$server/api/v1" } else { 'https://api.tailscale.com/api/v2' })
        Console = $(if ($hs) { '' } else { 'https://login.tailscale.com/admin/machines' })
        PolicyConsole = $(if ($hs) { '' } else { 'https://login.tailscale.com/admin/acls/file' })
    }
}

function Test-TcmTailnetIp { param([string]$Ip) return ($Ip -match '^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]{1,3}\.[0-9]{1,3}$') }

function Invoke-TcmTailnetApi {
    <# Einziger Weg zur API (Tests ersetzen diese Funktion). Kurzes Zeitlimit, keine Wiederholung. #>
    param([Parameter(Mandatory)][string]$Method, [Parameter(Mandatory)][string]$Url, [string]$Token, $Body, [string]$ContentType = 'application/json')
    $a = @{ Method = $Method; Uri = $Url; TimeoutSec = 20; UseBasicParsing = $true; Headers = @{ 'User-Agent' = 'ThinClientManager' } }
    if ($Token) { $a.Headers['Authorization'] = "Bearer $Token" }
    if ($null -ne $Body) { $a.Body = $Body; $a.ContentType = $ContentType }
    try { return (Invoke-RestMethod @a) }
    catch {
        $code = $null; try { $code = [int]$_.Exception.Response.StatusCode } catch { }
        $msg = switch ($code) {
            401 { 'Zugang abgelehnt (401): Client-ID/Secret bzw. API-Key falsch oder abgelaufen.' }
            403 { 'Keine Berechtigung (403): Der Zugang braucht das Recht "Devices: Core" (Lesen und Schreiben) mit den Tags der Thin Clients.' }
            404 { 'Nicht gefunden (404): Gerät schon entfernt oder Server-Adresse falsch.' }
            default { "Tailnet nicht erreichbar: $($_.Exception.Message)" }
        }
        throw $msg
    }
}

function Get-TcmTailnetToken {
    <# Zugangs-Token. Tailscale: OAuth-Client gegen ein Token (1 Stunde gueltig) tauschen. Headscale: API-Key. #>
    param([Parameter(Mandatory)]$Config)
    Assert-TcmVaultOpen
    $sec = Get-TcmVaultSecret $script:TcmTailnetEntry
    if (-not $sec) { throw 'Kein Tailnet-Zugang im Tresor. Bitte unter Einstellungen > Tailnet eintragen.' }
    if ($Config.Headscale) { return (ConvertFrom-TcmSecure $sec) }
    if (-not $Config.ClientId) { throw 'Keine OAuth-Client-ID eingetragen (Einstellungen > Tailnet).' }
    $r = Invoke-TcmTailnetApi -Method POST -Url "$($Config.Api)/oauth/token" -ContentType 'application/x-www-form-urlencoded' `
        -Body @{ client_id = $Config.ClientId; client_secret = (ConvertFrom-TcmSecure $sec); grant_type = 'client_credentials' }
    if (-not $r -or -not $r.access_token) { throw 'Tailscale hat kein Zugangs-Token geliefert.' }
    $script:TcmTailnetScope = [string](Get-TcmProp $r 'scope')
    $w = Get-TcmTailnetScopeWarning $script:TcmTailnetScope
    if ($w) { Write-TcLog "Tailnet: $w" 'WARN' }
    return [string]$r.access_token
}

function Get-TcmTailnetScopeWarning {
    <# Rechte des OAuth-Clients (Feld scope der Token-Antwort, durch Leerzeichen getrennt). Noetig und genug:
       devices:core (Schreiben). Leer = unbekannt, keine Warnung. #>
    param([string]$Scope)
    $sc = @(([string]$Scope) -split '[\s,]+' | Where-Object { $_ })
    if (-not $sc.Count) { return '' }
    $extra = @($sc | Where-Object { $_ -ne 'devices:core' -and $_ -ne 'devices:core:read' })
    if ($extra.Count) { return "Der OAuth-Client hat mehr Rechte als nötig (Scope: $($sc -join ' ')). Wer das Secret hat, kann damit mehr als Geräte verwalten. Empfohlen: neuen Client nur mit Devices: Core (Write) und dem Thin-Client-Tag anlegen, den alten löschen." }
    if ($sc -notcontains 'devices:core') { return "Der OAuth-Client darf Geräte nur lesen (Scope: $($sc -join ' ')). Freigeben und Entfernen schlagen fehl. Nötig: Devices: Core (Write)." }
    return ''
}

function Get-TcmProp {
    <# Feld einer API-Antwort oder $null (die APIs lassen leere Felder weg; StrictMode). #>
    param($Object, [Parameter(Mandatory)][string]$Name)
    if ($null -ne $Object -and $Object.PSObject.Properties[$Name]) { return $Object.$Name }
    return $null
}

function Get-TcmTailnetDevices {
    <# Alle Geraete im Tailnet, einheitlich fuer Tailscale und Headscale. #>
    param([Parameter(Mandatory)]$Config, [Parameter(Mandatory)][string]$Token)
    $out = @()
    if ($Config.Headscale) {
        $r = Invoke-TcmTailnetApi -Method GET -Url "$($Config.Api)/node" -Token $Token
        foreach ($n in @(Get-TcmProp $r 'nodes')) {
            if (-not $n) { continue }
            $tags = @()
            foreach ($p in 'tags', 'forcedTags', 'validTags') { $tags += @(Get-TcmProp $n $p) }
            $out += [pscustomobject]@{ Id = [string](Get-TcmProp $n 'id'); Name = [string](Get-TcmProp $n 'givenName'); Host = [string](Get-TcmProp $n 'name'); Ips = @(Get-TcmProp $n 'ipAddresses')
                NodeKey = [string](Get-TcmProp $n 'nodeKey'); Authorized = $true; Online = [bool](Get-TcmProp $n 'online'); LastSeen = [string](Get-TcmProp $n 'lastSeen'); Tags = @($tags | Where-Object { $_ } | Select-Object -Unique) }
        }
    } else {
        $r = Invoke-TcmTailnetApi -Method GET -Url "$($Config.Api)/tailnet/-/devices" -Token $Token
        foreach ($d in @(Get-TcmProp $r 'devices')) {
            if (-not $d) { continue }
            $out += [pscustomobject]@{ Id = [string](Get-TcmProp $d 'nodeId'); Name = [string](Get-TcmProp $d 'name'); Host = [string](Get-TcmProp $d 'hostname'); Ips = @(Get-TcmProp $d 'addresses')
                NodeKey = [string](Get-TcmProp $d 'nodeKey'); Authorized = [bool](Get-TcmProp $d 'authorized'); Online = [bool](Get-TcmProp $d 'connectedToControl')
                LastSeen = [string](Get-TcmProp $d 'lastSeen'); Tags = @(@(Get-TcmProp $d 'tags') | Where-Object { $_ }) }
        }
    }
    return , $out
}

function Find-TcmTailnetDevice {
    <# Geraet zum Inventar-Eintrag: zuerst ueber den Geraeteschluessel aus dem Report (eindeutig), sonst ueber
       Tailnet-IP oder Geraetenamen (dann nur, wenn genau ein Treffer). Match = nodekey | ip | name. #>
    param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Devices, [Parameter(Mandatory)][string]$Hostname, [string]$NodeKey, [string]$Ip)
    if ($NodeKey) { foreach ($d in $Devices) { if ($d.NodeKey -and $d.NodeKey -ieq $NodeKey) { return [pscustomobject]@{ Device = $d; Match = 'nodekey' } } } }
    if ($Ip) { $m = @($Devices | Where-Object { @($_.Ips) -contains $Ip }); if ($m.Count -eq 1) { return [pscustomobject]@{ Device = $m[0]; Match = 'ip' } } }
    $m = @($Devices | Where-Object { $_.Host -ieq $Hostname -or (($_.Name -split '\.')[0]) -ieq $Hostname })
    if ($m.Count -eq 1) { return [pscustomobject]@{ Device = $m[0]; Match = 'name' } }
    return $null
}

function Test-TcmTailnetTagged {
    param([Parameter(Mandatory)]$Device, [Parameter(Mandatory)]$Config)
    foreach ($t in @($Device.Tags)) { if ($Config.Tags -contains $t) { return $true } }
    return $false
}

function Save-TcmTailnetInfo {
    <# Ergebnis der Abfrage mit Zeitstempel ins Inventar (ohne Geheimnisse). #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$Hostname, $Found, [string]$Note = '')
    $inv = Read-TcmInventory $Paths $Hostname
    if (-not $inv) { throw "$Hostname ist nicht im Inventar." }
    $now = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $o = [ordered]@{ At = $now; Found = [bool]$Found; Note = $Note }
    if ($Found) {
        $d = $Found.Device
        $o.Match = $Found.Match; $o.Id = $d.Id; $o.Name = $d.Name; $o.Ip = [string](@($d.Ips | Where-Object { $_ -match '^[0-9.]+$' }) | Select-Object -First 1)
        $o.NodeKey = $d.NodeKey; $o.Authorized = $d.Authorized; $o.Online = $d.Online; $o.LastSeen = $d.LastSeen; $o.Tags = @($d.Tags)
    }
    $inv | Add-Member -NotePropertyName Tailnet -NotePropertyValue ([pscustomobject]$o) -Force
    Save-TcmInventory $Paths $inv
    return $inv
}

function Get-TcmTailnetState {
    <# Geraet im Tailnet suchen und den Stand im Inventar speichern. Gibt Config, Token, Found und Inventar zurueck. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)]$Settings, [Parameter(Mandatory)][string]$Hostname)
    $cfg = Get-TcmTailnetConfig $Settings
    $inv = Read-TcmInventory $Paths $Hostname
    if (-not $inv) { throw "$Hostname ist nicht im Inventar." }
    $nk = ''; $ip = ''
    if ($inv.PSObject.Properties['Tailnet'] -and $inv.Tailnet -and $inv.Tailnet.PSObject.Properties['NodeKey']) { $nk = [string]$inv.Tailnet.NodeKey; $ip = [string]$inv.Tailnet.Ip }
    if ($inv.PSObject.Properties['TailnetReport'] -and $inv.TailnetReport) {
        if ($inv.TailnetReport.NodeKey) { $nk = [string]$inv.TailnetReport.NodeKey }
        if (-not $ip) { $ip = [string]$inv.TailnetReport.Ip }
    }
    $tok = Get-TcmTailnetToken $cfg
    $found = Find-TcmTailnetDevice -Devices (Get-TcmTailnetDevices $cfg $tok) -Hostname $Hostname -NodeKey $nk -Ip $ip
    $inv = Save-TcmTailnetInfo $Paths $Hostname $found $(if ($found) { '' } else { 'nicht im Tailnet gefunden' })
    Write-TcmAudit 'Tailnet abgefragt' "$Hostname ($(if ($found) { 'gefunden' } else { 'nicht gefunden' }))" $Paths
    return [pscustomobject]@{ Config = $cfg; Token = $tok; Found = $found; Inventory = $inv }
}

function Approve-TcmTailnetDevice {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$Hostname, [Parameter(Mandatory)]$State)
    $cfg = $State.Config; $d = $State.Found.Device
    if ($cfg.Headscale) { throw 'Headscale kennt keine Freigabe: Mit Auth-Key angemeldete Geräte sind sofort im Tailnet.' }
    if (-not (Test-TcmTailnetTagged $d $cfg)) { throw "Das Gerät im Tailnet trägt keinen der Tags $($cfg.Tags -join ', ') - aus Sicherheitsgründen nicht freigegeben." }
    [void](Invoke-TcmTailnetApi -Method POST -Url "$($cfg.Api)/device/$([Uri]::EscapeDataString($d.Id))/authorized" -Token $State.Token -Body '{"authorized":true}')
    $d.Authorized = $true
    [void](Save-TcmTailnetInfo $Paths $Hostname $State.Found)
    Write-TcLog "Tailnet: $Hostname freigegeben ($($d.Name))" 'OK'
    Write-TcmAudit 'Tailnet: freigegeben' "$Hostname ($($d.Name))" $Paths
}

function Remove-TcmTailnetDevice {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$Hostname, [Parameter(Mandatory)]$State)
    $cfg = $State.Config; $d = $State.Found.Device
    if (-not (Test-TcmTailnetTagged $d $cfg)) { throw "Das Gerät im Tailnet trägt keinen der Tags $($cfg.Tags -join ', ') - aus Sicherheitsgründen nicht entfernt." }
    $url = $(if ($cfg.Headscale) { "$($cfg.Api)/node/$([Uri]::EscapeDataString($d.Id))" } else { "$($cfg.Api)/device/$([Uri]::EscapeDataString($d.Id))" })
    [void](Invoke-TcmTailnetApi -Method DELETE -Url $url -Token $State.Token)
    [void](Save-TcmTailnetInfo $Paths $Hostname $null "entfernt am $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
    Write-TcLog "Tailnet: $Hostname entfernt ($($d.Name))" 'OK'
    Write-TcmAudit 'Tailnet: entfernt' "$Hostname ($($d.Name))" $Paths
}

function New-TcmTailnetPolicy {
    <# Tailnet-Regeln (HuJSON) zum Einfuegen in die Admin-Konsole bzw. die Headscale-Policy-Datei:
       Admins -> Thin Clients nur TCP 22; Thin Clients duerfen nichts im Tailnet erreichen. #>
    param([Parameter(Mandatory)]$Config, [string]$Admins)
    if (-not $Admins) { $Admins = $(if ($Config.Headscale) { 'autogroup:member' } else { 'autogroup:admin' }) }
    $src = @($Admins -split '[,\s]+' | Where-Object { $_ })
    foreach ($s in $src) { if ($s -notmatch '^(autogroup:[a-z]+|group:[A-Za-z0-9._-]+|[A-Za-z0-9._%+-]*@[A-Za-z0-9.-]*)$') { throw "Ungültiger Eintrag bei ""Zugriff für"": $s" } }
    $q = { param($a) '[' + ((@($a) | ForEach-Object { '"' + $_ + '"' }) -join ', ') + ']' }
    $owners = (@($Config.Tags | ForEach-Object { "        ""$_"": $(& $q $src)," }) -join "`n")
    $denyAll = (@($Config.Tags | ForEach-Object { '"' + $_ + ':22"' }) -join ', ')
    $tests = (@($Config.Tags | ForEach-Object { '        {"src": "' + $_ + '", "deny": [' + $denyAll + ']},' }) -join "`n")
    $where = $(if ($Config.Headscale) { 'in die Policy-Datei von Headscale (policy.path) und Headscale neu laden' } else { 'in der Tailscale-Admin-Konsole unter "Access controls" (den GANZEN bisherigen Inhalt ersetzen)' })
    $t = @"
// Tailnet-Regeln fuer Thin Clients (xubuntu-thinclient-builder), erzeugt vom ThinClientManager v$(Get-TcVersion)
// Einfuegen $where.
// Erlaubt: $($src -join ', ') -> Thin Clients nur TCP 22 (SSH; Fernwartung laeuft durch den SSH-Tunnel).
//          Jeder Benutzer -> seine eigenen Geraete: alles.
// Verboten: Thin Clients -> irgendwohin im Tailnet, andere Ports auf den Thin Clients.
// Die Firewall auf dem Thin Client laesst aus dem Tailnet ohnehin nur TCP 22 herein.
{
    "tagOwners": {
$owners
    },

    "grants": [
        {"src": $(& $q $src), "dst": $(& $q $Config.Tags), "ip": ["tcp:22"]},
        {"src": ["autogroup:member"], "dst": ["autogroup:self"], "ip": ["*"]},
    ],
"@
    if (-not $Config.Headscale) {
        $t += @"


    // Tailscale SSH nur auf eigenen Geraeten; Thin Clients nutzen ihr eigenes SSH mit Schluessel aus dem Tresor.
    "ssh": [
        {"action": "check", "src": ["autogroup:member"], "dst": ["autogroup:self"], "users": ["autogroup:nonroot", "root"]},
    ],

    // Prueft die Regeln beim Speichern: Thin Clients erreichen einander nicht.
    "tests": [
$tests
    ],
"@
    }
    return ($t + "`n}`n")
}

# -----------------------------------------------------------------------------
#  Zentraler Ordner (ab v0.7.0): Sperre, Abgleich, Tresor zusammenfuehren, Protokoll, Sicherungen
#  Aufbau des zentralen Ordners:
#    <zentral>\data\connections.json, data\clients\..., data\cisco\..., data\tresor.kdbx
#    <zentral>\sync.lock           Sperre (Benutzer, Rechner, Zeit) waehrend jemand schreibt
#    <zentral>\audit.log           Protokoll: wer hat wann was gemacht (ohne Geheimnisse)
#    <zentral>\sicherungen\        automatische Sicherungen nach jedem Abgleich mit Aenderungen (letzte 30)
#  Lokal: data\sync-state.json (Stand beim letzten Abgleich), data\sync-konflikte.json, data\konflikte\,
#         data\audit-pending.log (Protokollzeilen, die noch nicht im zentralen Ordner stehen)
# -----------------------------------------------------------------------------
$script:TcmLockStaleMinutes = 10
$script:TcmBackupKeep = 30

function Get-TcmCentral {
    param([Parameter(Mandatory)][string]$SyncPath)
    [pscustomobject]@{ Root = $SyncPath; Data = (Join-Path $SyncPath 'data'); Lock = (Join-Path $SyncPath 'sync.lock')
        Audit = (Join-Path $SyncPath 'audit.log'); Backups = (Join-Path $SyncPath 'sicherungen') }
}

function Test-TcmPathReachable {
    <# Prueft einen (Netz-)Pfad mit kurzem Zeitlimit: ein nicht erreichbares Netzlaufwerk haengt sonst lange. #>
    param([Parameter(Mandatory)][string]$Path, [int]$TimeoutSec = 5)
    $ps = [powershell]::Create()
    try {
        [void]$ps.AddScript({ param($p) Test-Path -LiteralPath $p -PathType Container }).AddArgument($Path)
        $h = $ps.BeginInvoke()
        if (-not $h.AsyncWaitHandle.WaitOne($TimeoutSec * 1000)) { return $false }
        return [bool](@($ps.EndInvoke($h))[0])
    } catch { return $false } finally { $ps.Dispose() }
}

function Get-TcmFileHash {
    param([Parameter(Mandatory)][string]$Path)
    $s = [IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($s)).Replace('-', '').ToLowerInvariant() } finally { $sha.Dispose(); $s.Dispose() }
}

function Copy-TcmFileAtomic {
    <# Kopiert erst in eine Temp-Datei neben dem Ziel und benennt dann um: andere sehen nie eine halbe Datei. #>
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Destination)
    $dir = Split-Path -Parent $Destination
    [void][IO.Directory]::CreateDirectory($dir)      # .NET statt Cmdlets: laeuft beim Abgleich je Datei
    $tmp = "$Destination.tmp-" + [guid]::NewGuid().ToString('N').Substring(0, 12)
    try {
        [IO.File]::Copy($Source, $tmp, $true)
        if ([IO.File]::Exists($Destination)) { [IO.File]::Replace($tmp, $Destination, [NullString]::Value) } else { [IO.File]::Move($tmp, $Destination) }
    } finally { if ([IO.File]::Exists($tmp)) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } }
}

function Get-TcmLockInfo {
    param([Parameter(Mandatory)][string]$Path)
    $fi = New-Object IO.FileInfo $Path
    if (-not $fi.Exists) { return $null }
    $o = [pscustomobject]@{ User = '?'; Computer = '?'; Time = $fi.LastWriteTime; Token = ''; Age = [TimeSpan]::Zero }
    try {
        $j = [IO.File]::ReadAllText($Path) | ConvertFrom-Json
        $o.User = [string]$j.User; $o.Computer = [string]$j.Computer; $o.Token = [string]$j.Token
        $o.Time = [datetime]::Parse([string]$j.Time, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind).ToLocalTime()
    } catch { }      # gerade im Entstehen oder beschaedigt: Dateizeit zaehlt
    $o.Age = (Get-Date) - $o.Time
    return $o
}

function Enter-TcmLock {
    <# Sperre im zentralen Ordner setzen (Datei exklusiv neu anlegen). Belegt: bis -WaitSec warten, dann klare
       Meldung. Aelter als $script:TcmLockStaleMinutes: gilt als verwaist (Absturz, Netz weg) und wird entfernt. #>
    param([Parameter(Mandatory)][string]$Path, [int]$WaitSec = 15, [double]$StaleMinutes = $script:TcmLockStaleMinutes)
    $token = [guid]::NewGuid().ToString('N')
    $json = [pscustomobject]@{ User = $env:USERNAME; Computer = $env:COMPUTERNAME; Time = (Get-Date).ToUniversalTime().ToString('o'); Token = $token; Pid = $PID } | ConvertTo-Json -Compress
    $bytes = (New-Object Text.UTF8Encoding($false)).GetBytes($json)
    $until = (Get-Date).AddSeconds($WaitSec)
    while ($true) {
        $fs = $null
        try { $fs = New-Object IO.FileStream($Path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None) } catch [IO.IOException] { }
        if ($fs) {
            try { $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
            return [pscustomobject]@{ Path = $Path; Token = $token }
        }
        $other = Get-TcmLockInfo $Path
        if ($other -and $other.Age.TotalMinutes -gt $StaleMinutes) {
            $old = "$Path.verwaist-" + $token.Substring(0, 8)
            try {
                [IO.File]::Move($Path, $old)      # atomar: nur einer gewinnt, falls zwei gleichzeitig aufraeumen
                Remove-Item -LiteralPath $old -Force -ErrorAction SilentlyContinue
                Write-TcLog ("Verwaiste Sperre entfernt (von {0} auf {1}, {2:yyyy-MM-dd HH:mm})." -f $other.User, $other.Computer, $other.Time) 'WARN'
                continue
            } catch { }
        }
        if ((Get-Date) -ge $until) {
            if ($other) { throw ("Der zentrale Ordner ist gerade gesperrt: {0} auf {1} seit {2:HH:mm} Uhr. Bitte gleich noch einmal versuchen." -f $other.User, $other.Computer, $other.Time) }
            throw 'Der zentrale Ordner ist gerade gesperrt. Bitte gleich noch einmal versuchen.'
        }
        Start-Sleep -Milliseconds 400
    }
}

function Exit-TcmLock {
    param($Lock)
    if (-not $Lock) { return }
    $i = Get-TcmLockInfo $Lock.Path
    if ($i -and $i.Token -eq $Lock.Token) { Remove-Item -LiteralPath $Lock.Path -Force -ErrorAction SilentlyContinue }
    elseif ($i) { Write-TcLog 'Sperre gehoert inzwischen jemand anderem (war verwaist) - nicht entfernt.' 'WARN' }
}

function Write-TcmAudit {
    <# Protokollzeile (ohne Geheimnisse) - erst lokal, beim naechsten Abgleich in <zentral>\audit.log. #>
    param([Parameter(Mandatory)][string]$Action, [string]$Object = '', $Paths = $script:TcmPaths)
    if (-not $Paths) { return }
    $line = [pscustomobject]@{ Time = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); User = $env:USERNAME; Computer = $env:COMPUTERNAME; Action = $Action; Object = $Object } | ConvertTo-Json -Compress
    try {
        New-Item -ItemType Directory -Path $Paths.Data -Force | Out-Null
        [IO.File]::AppendAllText((Join-Path $Paths.Data 'audit-pending.log'), $line + "`r`n", (New-Object Text.UTF8Encoding($false)))
    } catch { Write-TcLog "Protokoll: $($_.Exception.Message)" 'WARN' }
}

function Send-TcmAudit {
    <# Ausstehende Protokollzeilen an <zentral>\audit.log anhaengen (nur unter der Sperre aufrufen). #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)]$Central)
    $p = Join-Path $Paths.Data 'audit-pending.log'
    if (-not (Test-Path -LiteralPath $p)) { return 0 }
    $t = [IO.File]::ReadAllText($p)
    if ($t) { [IO.File]::AppendAllText($Central.Audit, $t, (New-Object Text.UTF8Encoding($false))) }
    Remove-Item -LiteralPath $p -Force
    return @($t -split "`r?`n" | Where-Object { $_ }).Count
}

function Get-TcmSyncFiles {
    <# Abzugleichende Dateien unter einem data-Ordner: relativer Pfad (mit /) -> voller Pfad.
       Nicht dabei: Tresor (wird zusammengefuehrt), Einstellungen, Logs, Temp- und Konfliktdateien. #>
    param([Parameter(Mandatory)][string]$Base)
    $h = @{}
    if (-not (Test-Path -LiteralPath $Base)) { return $h }
    $p = Join-Path $Base 'connections.json'
    if (Test-Path -LiteralPath $p -PathType Leaf) { $h['connections.json'] = $p }
    foreach ($sub in 'clients', 'cisco') {
        $d = Join-Path $Base $sub
        if (-not (Test-Path -LiteralPath $d)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $d -Recurse -File -Force)) {
            if ($f.Name -match '\.tmp-[0-9a-f]+$|\.tmp-\d+$') { continue }
            $h[($sub + $f.FullName.Substring($d.Length)).Replace('\', '/')] = $f.FullName
        }
    }
    return $h
}

function Read-TcmSyncState {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$SyncPath)
    $j = Read-TcmJson (Join-Path $Paths.Data 'sync-state.json')
    $files = @{}
    # Anderer zentraler Ordner als beim letzten Mal: kein gemeinsamer Stand -> alles Abweichende ist ein Konflikt
    if ($j -and [string]$j.Central -eq $SyncPath -and $j.PSObject.Properties['Files']) { foreach ($p in $j.Files.PSObject.Properties) { $files[$p.Name] = [string]$p.Value } }
    return $files
}

function Save-TcmSyncState {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$SyncPath, [Parameter(Mandatory)][hashtable]$Files)
    $o = [ordered]@{ Central = $SyncPath; Last = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); Files = [pscustomobject]$Files }
    Write-TcmFile (Join-Path $Paths.Data 'sync-state.json') ([pscustomobject]$o | ConvertTo-Json -Depth 4)
}

function Get-TcmConflicts {
    param([Parameter(Mandatory)]$Paths)
    $j = Read-TcmJson (Join-Path $Paths.Data 'sync-konflikte.json')
    # Ohne Komma-Trick: Aufrufer nehmen @(...); ein leeres Feld kaeme sonst als ein Element an
    if ($j -and $j.PSObject.Properties['Conflicts']) { return @($j.Conflicts | Where-Object { $_ }) }
}

function Save-TcmConflicts {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Conflicts)
    Write-TcmFile (Join-Path $Paths.Data 'sync-konflikte.json') ([pscustomobject]@{ Conflicts = @($Conflicts) } | ConvertTo-Json -Depth 4)
}

function Invoke-TcmVaultSync {
    <# Tresor lokal <-> zentral. Nur einer vorhanden: kopieren. Beide: keepassxc-cli merge (zentral -> lokal),
       Ergebnis pruefen, dann lokal -> zentral. Hat der zentrale Tresor ein anderes Master-Passwort (geaendert),
       wird mit -CentralPassword in den zentralen zusammengefuehrt und dessen Passwort gilt danach. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)]$Central, [Security.SecureString]$CentralPassword)
    $lv = Get-TcmVaultPath $Paths; $cv = Join-Path $Central.Data 'tresor.kdbx'
    $hl = Test-Path -LiteralPath $lv; $hc = Test-Path -LiteralPath $cv
    if (-not $hl -and -not $hc) { return 'kein Tresor' }
    if ($hl -and -not $hc) { Copy-TcmFileAtomic $lv $cv; Remove-Item -LiteralPath (Join-Path $Paths.Data 'tresor-master-geaendert.txt') -Force -ErrorAction SilentlyContinue; return 'lokal -> zentral kopiert' }
    if ($hc -and -not $hl) {
        Copy-TcmFileAtomic $cv $lv
        if (Test-TcmVaultOpen) { Close-TcmVault }
        return 'zentral -> lokal kopiert (bitte entsperren)'
    }
    if ((Get-TcmFileHash $lv) -eq (Get-TcmFileHash $cv)) { return 'gleich' }
    if (-not (Test-TcmVaultOpen)) { return 'NICHT abgeglichen: Tresor gesperrt' }
    $v = $script:TcmVault
    $tmp = Join-Path $Paths.Data ('tresor-zentral.tmp-' + [guid]::NewGuid().ToString('N').Substring(0, 12) + '.kdbx')
    try {
        [IO.File]::Copy($cv, $tmp, $true)
        $same = ((Invoke-TcmKpx -Cli $v.Cli -Arguments @('ls', '-q', $tmp) -Secrets @($v.Pw)).Rc -eq 0)
        $flag = Join-Path $Paths.Data 'tresor-master-geaendert.txt'
        if ($same) {
            $r = Invoke-TcmKpx -Cli $v.Cli -Arguments @('merge', '-q', '-s', $lv, $tmp) -Secrets @($v.Pw)
            if ($r.Rc) { throw "Tresor zusammenfuehren fehlgeschlagen: $($r.Err)" }
            if ((Invoke-TcmKpx -Cli $v.Cli -Arguments @('ls', '-q', $lv) -Secrets @($v.Pw)).Rc) { throw 'Tresor nach dem Zusammenfuehren nicht lesbar - zentral nichts geaendert.' }
            Copy-TcmFileAtomic $lv $cv
            Remove-Item -LiteralPath $flag -Force -ErrorAction SilentlyContinue
            Write-TcmAudit 'Tresor zusammengefuehrt' '' $Paths
            return 'zusammengefuehrt'
        }
        # Verschiedene Master-Passwoerter: Wurde es HIER geaendert (Merker), gilt das lokale (neue), sonst das zentrale.
        $localNew = Test-Path -LiteralPath $flag
        if (-not $CentralPassword) {
            if ($localNew) { throw 'TCM-OTHER-MASTER-ALT: Der zentrale Tresor hat noch das alte Master-Passwort.' }
            throw 'TCM-OTHER-MASTER-NEU: Der zentrale Tresor hat ein anderes Master-Passwort (wurde geaendert).'
        }
        if ((Invoke-TcmKpx -Cli $v.Cli -Arguments @('ls', '-q', $tmp) -Secrets @($CentralPassword)).Rc) { throw 'Das Master-Passwort des zentralen Tresors stimmt nicht.' }
        if ($localNew) {
            # Zentrale Eintraege in den lokalen Tresor (neues Passwort bleibt), dann nach zentral
            $r = Invoke-TcmKpx -Cli $v.Cli -Arguments @('merge', '-q', $lv, $tmp) -Secrets @($v.Pw, $CentralPassword)
            if ($r.Rc) { throw "Tresor zusammenfuehren fehlgeschlagen: $($r.Err)" }
            if ((Invoke-TcmKpx -Cli $v.Cli -Arguments @('ls', '-q', $lv) -Secrets @($v.Pw)).Rc) { throw 'Tresor nach dem Zusammenfuehren nicht lesbar - zentral nichts geaendert.' }
            Copy-TcmFileAtomic $lv $cv
            Remove-Item -LiteralPath $flag -Force -ErrorAction SilentlyContinue
            Write-TcmAudit 'Tresor zusammengefuehrt (neues Master-Passwort zentral gesetzt)' '' $Paths
            return 'zusammengefuehrt, das neue Master-Passwort gilt jetzt auch zentral'
        }
        # In die Kopie des zentralen Tresors zusammenfuehren (dessen neues Passwort bleibt), dann lokal ersetzen
        $r = Invoke-TcmKpx -Cli $v.Cli -Arguments @('merge', '-q', $tmp, $lv) -Secrets @($CentralPassword, $v.Pw)
        if ($r.Rc) { throw "Tresor zusammenfuehren fehlgeschlagen: $($r.Err)" }
        if ((Invoke-TcmKpx -Cli $v.Cli -Arguments @('ls', '-q', $tmp) -Secrets @($CentralPassword)).Rc) { throw 'Tresor nach dem Zusammenfuehren nicht lesbar - nichts geaendert.' }
        Copy-TcmFileAtomic $tmp $lv
        $v.Pw = $CentralPassword
        Copy-TcmFileAtomic $lv $cv
        Write-TcmAudit 'Tresor zusammengefuehrt (neues Master-Passwort uebernommen)' '' $Paths
        return 'zusammengefuehrt, das neue Master-Passwort gilt jetzt auch hier'
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
}

function New-TcmCentralSnapshot {
    <# Automatische Sicherung des zentralen Stands: <zentral>\sicherungen\tcm-<zeit>-<benutzer>.zip, die letzten
       $script:TcmBackupKeep bleiben. Unverschluesselt wie der zentrale Ordner selbst; der Tresor darin ist verschluesselt. #>
    param([Parameter(Mandatory)]$Central)
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    New-Item -ItemType Directory -Path $Central.Backups -Force | Out-Null
    $name = 'tcm-{0}-{1}.zip' -f (Get-Date -Format 'yyyyMMdd-HHmmss-fff'), ($env:USERNAME -replace '[^A-Za-z0-9._-]', '_')
    $dst = Join-Path $Central.Backups $name
    $tmp = "$dst.tmp-" + [guid]::NewGuid().ToString('N').Substring(0, 12)
    $fs = [IO.File]::Open($tmp, 'CreateNew')
    try {
        $zip = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
        try {
            $files = Get-TcmSyncFiles $Central.Data
            $kv = Join-Path $Central.Data 'tresor.kdbx'; if (Test-Path -LiteralPath $kv) { $files['tresor.kdbx'] = $kv }
            foreach ($k in $files.Keys) { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $files[$k], "data/$k", [IO.Compression.CompressionLevel]::Optimal) }
        } finally { $zip.Dispose() }
    } finally { $fs.Dispose() }
    [IO.File]::Move($tmp, $dst)
    $all = @(Get-ChildItem -LiteralPath $Central.Backups -Filter 'tcm-*.zip' -File | Sort-Object Name -Descending)
    foreach ($o in ($all | Select-Object -Skip $script:TcmBackupKeep)) { Remove-Item -LiteralPath $o.FullName -Force -ErrorAction SilentlyContinue }
    return $dst
}

function Invoke-TcmSync {
    <# Abgleich lokal <-> zentral unter der Sperre. Je Datei mit dem Stand beim letzten Abgleich (sync-state.json):
       nur eine Seite geaendert -> diese gewinnt (auch Loeschen); beide geaendert -> KONFLIKT: lokale Datei bleibt,
       die zentrale Version wird nach data\konflikte\ kopiert und im Tool angezeigt; nichts wird still ueberschrieben.
       Danach Tresor zusammenfuehren, Protokoll schreiben, bei Aenderungen automatische Sicherung. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$SyncPath, [Security.SecureString]$CentralPassword, [int]$WaitSec = 15)
    if (-not (Test-TcmPathReachable $SyncPath)) { throw "Zentraler Ordner nicht erreichbar: $SyncPath (Netzlaufwerk verbunden?). Es wurde nichts geaendert." }
    $C = Get-TcmCentral $SyncPath
    New-Item -ItemType Directory -Path $C.Data, $Paths.Data -Force | Out-Null
    $lock = Enter-TcmLock -Path $C.Lock -WaitSec $WaitSec
    $res = [pscustomobject]@{ Pushed = 0; Pulled = 0; DeletedCentral = 0; DeletedLocal = 0; Conflicts = @(); Vault = ''; Snapshot = ''; Audit = 0 }
    try {
        $base = Read-TcmSyncState $Paths $SyncPath
        $L = Get-TcmSyncFiles $Paths.Data; $Z = Get-TcmSyncFiles $C.Data
        $known = @(Get-TcmConflicts $Paths)
        $keep = @($known | Where-Object { $_ -and [string]$_.Central -ne $SyncPath })     # Konflikte anderer zentraler Ordner bleiben
        $conf = @()
        $all = @($L.Keys) + @($Z.Keys) + @($base.Keys) | Sort-Object -Unique
        foreach ($rel in $all) {
            $lh = $(if ($L.ContainsKey($rel)) { Get-TcmFileHash $L[$rel] } else { $null })
            $ch = $(if ($Z.ContainsKey($rel)) { Get-TcmFileHash $Z[$rel] } else { $null })
            $bh = $(if ($base.ContainsKey($rel)) { $base[$rel] } else { $null })
            if ($lh -eq $ch) { if ($lh) { $base[$rel] = $lh } else { $base.Remove($rel) }; continue }
            $lChanged = ($lh -ne $bh); $cChanged = ($ch -ne $bh)
            $localPath = Join-Path $Paths.Data $rel.Replace('/', '\'); $centralPath = Join-Path $C.Data $rel.Replace('/', '\')
            if ($lChanged -and $cChanged -and $lh -and $ch) {
                # Konflikt: beide Versionen behalten
                $cdir = Join-Path $Paths.Data 'konflikte'
                $copy = Join-Path $cdir (($rel -replace '[/\\]', '__') + '.zentral')
                Copy-TcmFileAtomic $centralPath $copy
                $conf += [pscustomobject]@{ Central = $SyncPath; Path = $rel; Local = $lh; CentralHash = $ch; Copy = $copy
                    LocalTime = (Get-Item -LiteralPath $localPath).LastWriteTime.ToString('yyyy-MM-dd HH:mm'); CentralTime = (Get-Item -LiteralPath $centralPath).LastWriteTime.ToString('yyyy-MM-dd HH:mm'); Found = (Get-Date).ToString('yyyy-MM-dd HH:mm') }
                continue
            }
            # Eine Seite geaendert (oder: geloescht gegen geaendert -> die geaenderte bleibt, nichts geht verloren)
            $takeLocal = $(if ($lChanged -and $cChanged) { [bool]$lh } else { $lChanged })
            if ($takeLocal) {
                if ($lh) { Copy-TcmFileAtomic $localPath $centralPath; $res.Pushed++; $base[$rel] = $lh }
                else { Remove-Item -LiteralPath $centralPath -Force; $res.DeletedCentral++; $base.Remove($rel) }
            } else {
                if ($ch) { Copy-TcmFileAtomic $centralPath $localPath; $res.Pulled++; $base[$rel] = $ch }
                else { Remove-Item -LiteralPath $localPath -Force; $res.DeletedLocal++; $base.Remove($rel) }
            }
        }
        Save-TcmSyncState $Paths $SyncPath $base
        Save-TcmConflicts $Paths (@($keep) + @($conf))
        $res.Conflicts = $conf
        $res.Vault = Invoke-TcmVaultSync -Paths $Paths -Central $C -CentralPassword $CentralPassword
        $changed = ($res.Pushed + $res.Pulled + $res.DeletedCentral + $res.DeletedLocal) -gt 0 -or $res.Vault -match 'kopiert|zusammengefuehrt'
        Write-TcmAudit 'Abgleich' ("hoch {0}, runter {1}, geloescht {2}/{3}, Konflikte {4}, Tresor: {5}" -f $res.Pushed, $res.Pulled, $res.DeletedCentral, $res.DeletedLocal, $conf.Count, $res.Vault) $Paths
        $res.Audit = Send-TcmAudit $Paths $C
        if ($changed -or -not @(Get-ChildItem -LiteralPath $C.Backups -Filter 'tcm-*.zip' -ErrorAction SilentlyContinue).Count) { $res.Snapshot = New-TcmCentralSnapshot $C }
    } finally { Exit-TcmLock $lock }
    Write-TcLog ("Abgleich mit {0}: hoch {1}, runter {2}, Konflikte {3}, Tresor: {4}" -f $SyncPath, $res.Pushed, $res.Pulled, $res.Conflicts.Count, $res.Vault) $(if ($res.Conflicts.Count) { 'WARN' } else { 'OK' })
    return $res
}

function Resolve-TcmConflict {
    <# Konflikt aufloesen: -Keep Lokal (lokale Version gilt, geht beim Abgleich nach zentral) oder Zentral (zentrale
       Version ersetzt die lokale). Setzt den Abgleich-Stand so, dass der naechste Abgleich in diese Richtung geht. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][ValidateSet('Lokal', 'Zentral')][string]$Keep)
    $all = @(Get-TcmConflicts $Paths)
    $c = @($all | Where-Object { $_.Path -eq $Path })[0]
    if (-not $c) { throw "Kein Konflikt fuer $Path." }
    $local = Join-Path $Paths.Data $Path.Replace('/', '\')
    $base = Read-TcmSyncState $Paths $c.Central
    if ($Keep -eq 'Zentral') {
        Copy-TcmFileAtomic $c.Copy $local
        $base[$Path] = Get-TcmFileHash $local
    } else { $base[$Path] = [string]$c.CentralHash }
    Save-TcmSyncState $Paths $c.Central $base
    Save-TcmConflicts $Paths @($all | Where-Object { $_.Path -ne $Path })
    Remove-Item -LiteralPath $c.Copy -Force -ErrorAction SilentlyContinue
    Write-TcmAudit "Konflikt aufgeloest ($Keep behalten)" $Path $Paths
}

# -----------------------------------------------------------------------------
#  Sicherung der Daten des ThinClientManager (.tcbak, gleiches Format und Verschluesselung wie die Stick-Sicherung)
# -----------------------------------------------------------------------------
function Test-TcmBackupEntryName {
    param([string]$Name)
    if ($Name -match '(^|/)\.\.?(/|$)' -or $Name -match '[\\:*?"<>|\x00-\x1f]') { return $false }
    return $Name -match '^(manager\.txt|settings\.json|data/(connections\.json|tresor\.kdbx|clients/[^/]+(/[^/]+)*|cisco/[^/]+))$'
}

function Get-TcmBackupFiles {
    <# Was in die Sicherung gehoert: Eintragsname -> voller Pfad. #>
    param([Parameter(Mandatory)]$Paths)
    $h = [ordered]@{}
    if (Test-Path -LiteralPath $Paths.Settings) { $h['settings.json'] = $Paths.Settings }
    $files = Get-TcmSyncFiles $Paths.Data
    foreach ($k in ($files.Keys | Sort-Object)) { $h["data/$k"] = $files[$k] }
    $kv = Get-TcmVaultPath $Paths; if (Test-Path -LiteralPath $kv) { $h['data/tresor.kdbx'] = $kv }
    return $h
}

function Save-TcmBackup {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Password)
    if ($Password.Length -lt 12) { throw 'Passwort fuer die Sicherung: mindestens 12 Zeichen.' }
    Add-Type -AssemblyName System.IO.Compression
    $files = Get-TcmBackupFiles $Paths
    $n = @($files.Keys | Where-Object { $_ -match '^data/clients/[^/]+\.json$' }).Count
    $info = "Sicherung des ThinClientManager`nErstellt: $(Get-Date -Format 'yyyy-MM-dd HH:mm') von $env:USERNAME`nVersion: v$(Get-TcVersion)`nGeraete im Inventar: $n`nTresor: $(if ($files.Contains('data/tresor.kdbx')) { 'ja (mit eigenem Master-Passwort verschluesselt)' } else { 'nein' })`n"
    $ms = New-Object IO.MemoryStream
    $zip = New-Object IO.Compression.ZipArchive($ms, [IO.Compression.ZipArchiveMode]::Create, $true)
    try {
        $e = $zip.CreateEntry('manager.txt'); $st = $e.Open(); $b = [Text.Encoding]::UTF8.GetBytes($info); $st.Write($b, 0, $b.Length); $st.Dispose()
        foreach ($k in $files.Keys) {
            if (-not (Test-TcmBackupEntryName $k)) { throw "Unerwarteter Dateiname: $k" }
            $b = [IO.File]::ReadAllBytes($files[$k])
            $e = $zip.CreateEntry($k, [IO.Compression.CompressionLevel]::Optimal); $st = $e.Open(); $st.Write($b, 0, $b.Length); $st.Dispose()
        }
    } finally { $zip.Dispose() }
    $plain = $ms.ToArray()
    $blob = Protect-TcBytes -Data $plain -Password $Password
    $tmp = "$Path.tmp-" + [guid]::NewGuid().ToString('N').Substring(0, 12)
    [IO.File]::WriteAllBytes($tmp, $blob)
    if ((Unprotect-TcBytes -Blob ([IO.File]::ReadAllBytes($tmp)) -Password $Password).Length -ne $plain.Length) { Remove-Item -LiteralPath $tmp -Force; throw 'Kontrolle der Sicherung fehlgeschlagen.' }
    if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
    [IO.File]::Move($tmp, $Path)
    Write-TcLog ("Sicherung des ThinClientManager: $Path ({0:N0} KB, {1} Dateien)" -f ($blob.Length / 1KB), $files.Count) 'OK'
    Write-TcmAudit 'Sicherung erstellt' (Split-Path -Leaf $Path) $Paths
    return [pscustomobject]@{ Path = $Path; Files = $files.Count; Devices = $n }
}

function Read-TcmBackup {
    <# Entschluesselt eine Sicherung im Speicher: Eintragsname -> Bytes (nur erlaubte Namen). #>
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Password)
    Add-Type -AssemblyName System.IO.Compression
    $plain = Unprotect-TcBytes -Blob ([IO.File]::ReadAllBytes($Path)) -Password $Password
    $zip = New-Object IO.Compression.ZipArchive((New-Object IO.MemoryStream(, $plain)), [IO.Compression.ZipArchiveMode]::Read)
    $h = [ordered]@{}
    try {
        foreach ($e in $zip.Entries) {
            if ($e.FullName.EndsWith('/')) { continue }
            if (-not (Test-TcmBackupEntryName $e.FullName)) { throw "Keine Sicherung des ThinClientManager (unerwarteter Pfad: $($e.FullName))." }
            $st = $e.Open(); $m = New-Object IO.MemoryStream; $st.CopyTo($m); $st.Dispose(); $h[$e.FullName] = $m.ToArray()
        }
    } finally { $zip.Dispose() }
    if (-not $h.Contains('manager.txt')) { throw 'Keine Sicherung des ThinClientManager (Stick-Sicherungen bitte im Reiter Sticks zurueckspielen).' }
    return $h
}

function Get-TcmRestorePreview {
    <# Was eine Wiederherstellung aendern wuerde: je Datei neu / ersetzt / gleich; lokale Dateien, die nicht in der
       Sicherung sind, bleiben unveraendert (es wird nichts geloescht). #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Password)
    $h = Read-TcmBackup -Path $Path -Password $Password
    $sha = [Security.Cryptography.SHA256]::Create()
    $items = @()
    foreach ($k in $h.Keys) {
        if ($k -eq 'manager.txt') { continue }
        $t = Get-TcmRestoreTarget $Paths $k
        $st = $(if (-not (Test-Path -LiteralPath $t)) { 'neu' } elseif ([BitConverter]::ToString($sha.ComputeHash([IO.File]::ReadAllBytes($t))) -eq [BitConverter]::ToString($sha.ComputeHash($h[$k]))) { 'gleich' } else { 'ersetzt' })
        $items += [pscustomobject]@{ Name = $k; Status = $st }
    }
    return [pscustomobject]@{ Info = [Text.Encoding]::UTF8.GetString($h['manager.txt']); Items = $items }
}

function Get-TcmRestoreTarget {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$Name)
    $t = $(if ($Name -eq 'settings.json') { $Paths.Settings } else { Join-Path $Paths.Root $Name.Replace('/', '\') })
    if (-not ([IO.Path]::GetFullPath($t)).StartsWith(([IO.Path]::GetFullPath($Paths.Root).TrimEnd('\') + '\'), [StringComparison]::OrdinalIgnoreCase)) { throw "Pfad ausserhalb: $Name" }
    return $t
}

function Restore-TcmBackup {
    <# Sicherung zurueckspielen. Vorher wird der aktuelle Stand nach data\vor-wiederherstellung-<zeit>.zip gesichert. #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Password)
    $h = Read-TcmBackup -Path $Path -Password $Password
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    New-Item -ItemType Directory -Path $Paths.Data -Force | Out-Null
    $safe = Join-Path $Paths.Data ('vor-wiederherstellung-{0}.zip' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $fs = [IO.File]::Open($safe, 'CreateNew')
    try {
        $zip = New-Object IO.Compression.ZipArchive($fs, [IO.Compression.ZipArchiveMode]::Create)
        try { $cur = Get-TcmBackupFiles $Paths; foreach ($k in $cur.Keys) { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $cur[$k], $k) } } finally { $zip.Dispose() }
    } finally { $fs.Dispose() }
    $n = 0
    foreach ($k in $h.Keys) {
        if ($k -eq 'manager.txt') { continue }
        $t = Get-TcmRestoreTarget $Paths $k
        $d = Split-Path -Parent $t; if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
        $tmp = "$t.tmp-" + [guid]::NewGuid().ToString('N').Substring(0, 12)
        [IO.File]::WriteAllBytes($tmp, $h[$k])
        if (Test-Path -LiteralPath $t) { [IO.File]::Replace($tmp, $t, [NullString]::Value) } else { [IO.File]::Move($tmp, $t) }
        $n++
    }
    if ($h.Contains('data/tresor.kdbx')) { Close-TcmVault }
    Write-TcLog "Sicherung zurueckgespielt: $Path ($n Dateien). Vorheriger Stand: $safe" 'OK'
    Write-TcmAudit 'Sicherung wiederhergestellt' (Split-Path -Leaf $Path) $Paths
    return [pscustomobject]@{ Files = $n; Before = $safe }
}

# =============================================================================
#  Oberflaeche
# =============================================================================
$script:TcmLoginText = @('Benutzername und Passwort eingeben', 'Benutzername merken, nur Passwort eingeben (empfohlen)',
    'Benutzername fest vorgeben, nur Passwort eingeben', 'Automatisch anmelden - Windows-Passwort wird gespeichert (UNSICHER)')
$script:TcmLoginKey = @('manual', 'remember', 'fixed', 'auto')

function New-TcmControl {
    param([Parameter(Mandatory)][string]$Type, $Parent, [int]$X, [int]$Y, [int]$W, [int]$H = 24, [string]$Text = '')
    $c = New-Object "Windows.Forms.$Type"
    $c.Location = New-Object Drawing.Point($X, $Y); $c.Size = New-Object Drawing.Size($W, $H)
    if ($Text) { $c.Text = $Text }
    if ($Parent) { $Parent.Controls.Add($c) }
    return $c
}

function Select-TcmConnections {
    <# Dialog "Welche Verbindungen sollen auf den Stick?" - gibt die gewaehlten Verbindungen zurueck ($null = Abbruch). #>
    param([Parameter(Mandatory)]$Connections)
    $f = New-Object Windows.Forms.Form
    $f.Text = 'Neuer Stick: Verbindungen wählen'; $f.Size = New-Object Drawing.Size(620, 470); $f.StartPosition = 'CenterParent'
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.Font = New-Object Drawing.Font('Segoe UI', 9)
    [void](New-TcmControl Label $f 12 12 580 40 'Welche Verbindungen sollen auf den Stick? Höchstens 9. Die erste gewählte ist die Hauptverbindung, die übrigen erscheinen im Menü des Thin Clients.')
    $lb = New-TcmControl CheckedListBox $f 12 56 580 290
    $lb.CheckOnClick = $true
    foreach ($c in $Connections) {
        $t = '{0}  -  {1}{2}' -f $c.Name, $c.Server, $(if ($c.Login -eq 'auto') { '  (AUTOMATISCHE ANMELDUNG)' } else { '' })
        if ($c.CiscoEnabled) { $t += '  [Cisco VPN]' }
        [void]$lb.Items.Add($t, ($Connections.Count -le 9))
    }
    $lbl = New-TcmControl Label $f 12 352 580 36 ''
    $lbl.ForeColor = [Drawing.Color]::DarkRed
    $ok = New-TcmControl Button $f 382 392 100 30 'Weiter ...'; $cancel = New-TcmControl Button $f 492 392 100 30 'Abbrechen'
    $f.AcceptButton = $ok; $f.CancelButton = $cancel
    $script:TcmSel = $null
    $ok.Add_Click({
            $idx = @($lb.CheckedIndices | ForEach-Object { [int]$_ })
            if ($idx.Count -eq 0) { $lbl.Text = 'Bitte mindestens eine Verbindung anhaken.'; return }
            if ($idx.Count -gt 9) { $lbl.Text = "Höchstens 9 Verbindungen ($($idx.Count) gewählt)."; return }
            $script:TcmSel = @($idx | ForEach-Object { $Connections[$_] })
            $f.DialogResult = 'OK'; $f.Close()
        })
    $cancel.Add_Click({ $f.DialogResult = 'Cancel'; $f.Close() })
    [void]$f.ShowDialog()
    $f.Dispose()
    return $script:TcmSel
}

function Show-TcmClientPasswords {
    <# admin- und user-Passwort eines Geraets im Tresor setzen; admin-Passwort fuer 30 s in die Zwischenablage. #>
    param([Parameter(Mandatory)][string]$Hostname)
    $eA = "ThinClients/$Hostname"; $eU = "ThinClients/$Hostname (user)"
    $f = New-Object Windows.Forms.Form
    $f.Text = "Passwörter: $Hostname"; $f.Size = New-Object Drawing.Size(560, 330); $f.StartPosition = 'CenterParent'
    $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false; $f.Font = New-Object Drawing.Font('Segoe UI', 9)
    [void](New-TcmControl Label $f 12 12 520 50 ("Die Passwörter liegen nur im Tresor. Der Thin Client selbst ändert sich dadurch NICHT - hier nur eintragen, was beim Stick-Bau " +
            "gesetzt wurde (oder später am Gerät). Leeres Feld = bleibt wie es ist."))
    $st = New-TcmControl Label $f 12 64 520 36 ''
    [void](New-TcmControl Label $f 12 108 160 20 'admin-Passwort:'); $tA = New-TcmControl TextBox $f 180 105 350 24; $tA.UseSystemPasswordChar = $true
    [void](New-TcmControl Label $f 12 142 160 20 'user-Passwort:'); $tU = New-TcmControl TextBox $f 180 139 350 24; $tU.UseSystemPasswordChar = $true
    $bSave = New-TcmControl Button $f 180 178 160 30 'Speichern'
    $bCopy = New-TcmControl Button $f 350 178 180 30 'admin-Passwort kopieren'
    $msg = New-TcmControl Label $f 12 218 520 40 ''
    $bClose = New-TcmControl Button $f 430 256 100 30 'Schließen'; $f.CancelButton = $bClose
    $refresh = {
        $a = [bool](Get-TcmVaultSecret $eA); $u = [bool](Get-TcmVaultSecret $eU)
        $st.Text = "Im Tresor: admin-Passwort $(if ($a) { 'gespeichert' } else { 'nicht gespeichert' }), user-Passwort $(if ($u) { 'gespeichert' } else { 'nicht gespeichert' })."
        $bCopy.Enabled = $a
    }
    $bSave.Add_Click({
            try {
                if ($tA.Text) { Set-TcmVaultSecret -Entry $eA -UserName 'admin' -Password (ConvertTo-TcmSecure $tA.Text) }
                if ($tU.Text) { Set-TcmVaultSecret -Entry $eU -UserName 'user' -Password (ConvertTo-TcmSecure $tU.Text) }
                $tA.Text = ''; $tU.Text = ''; $msg.Text = 'Gespeichert.'; & $refresh
            } catch { $msg.Text = $_.Exception.Message }
        })
    $bCopy.Add_Click({
            $s = Get-TcmVaultSecret $eA
            if (-not $s) { return }
            [Windows.Forms.Clipboard]::SetText((ConvertFrom-TcmSecure $s))
            $msg.Text = 'admin-Passwort in der Zwischenablage - wird in 30 Sekunden geleert.'
            $tm = New-Object Windows.Forms.Timer; $tm.Interval = 30000
            $tm.Add_Tick({ param($sender) try { [Windows.Forms.Clipboard]::Clear() } catch { }; $sender.Stop(); $sender.Dispose() })
            $tm.Start()
        })
    $bClose.Add_Click({ $f.Close() })
    & $refresh
    [void]$f.ShowDialog(); $f.Dispose()
}

function Show-TcmMain {
    param([Parameter(Mandatory)]$Paths)
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()
    $script:Tcm = @{ Paths = $Paths; Settings = (Read-TcmSettings $Paths); Conns = (Read-TcmConnections $Paths); ConnIdx = -1; Clients = @() }
    $form = New-Object Windows.Forms.Form
    $form.Text = "ThinClientManager v$(Get-TcVersion)"
    $form.Size = New-Object Drawing.Size(860, 860); $form.StartPosition = 'CenterScreen'; $form.MinimumSize = New-Object Drawing.Size(860, 600)
    $form.Font = New-Object Drawing.Font('Segoe UI', 9)
    $script:Tcm.Form = $form
    $status = New-Object Windows.Forms.StatusStrip; $script:Tcm.Status = New-Object Windows.Forms.ToolStripStatusLabel
    [void]$status.Items.Add($script:Tcm.Status); $form.Controls.Add($status)
    $tabs = New-Object Windows.Forms.TabControl; $tabs.Dock = 'Fill'; $form.Controls.Add($tabs); $tabs.BringToFront()
    $script:Tcm.Tabs = $tabs
    $mkTab = { param($t) $p = New-Object Windows.Forms.TabPage; $p.Text = $t; $p.AutoScroll = $true; $tabs.TabPages.Add($p); $p }
    $tSticks = & $mkTab 'Sticks'; $tClients = & $mkTab 'Thin Clients'; $tConns = & $mkTab 'Verbindungen'; $tBak = & $mkTab 'Backup'; $tSet = & $mkTab 'Einstellungen'

    # ---------------- Reiter Sticks: "Stick verwalten" eingebettet + Neuer Stick ----------------
    $bNewStick = New-TcmControl Button $tSticks 20 10 200 30 'Neuen Stick bauen ...'
    [void](New-TcmControl Label $tSticks 232 17 560 20 'Verbindungen aus dem Reiter "Verbindungen" wählen, dann wie gewohnt bauen.')
    $mg = New-Object Windows.Forms.Panel; $mg.Location = New-Object Drawing.Point(0, 46); $mg.Size = New-Object Drawing.Size(810, 730); $tSticks.Controls.Add($mg)
    Show-TcManageGui -Container $mg
    $bNewStick.Add_Click({
            if ($script:TcBusy) { return }
            $conns = @($script:Tcm.Conns)
            if ($conns.Count -eq 0) {
                if ([Windows.Forms.MessageBox]::Show("Es sind noch keine Verbindungen angelegt (Reiter ""Verbindungen"").`n`nTrotzdem mit leerem Fenster weiter?", 'Neuer Stick', 'YesNo', 'Question') -ne 'Yes') { return }
                Show-TcGui
            } else {
                $sel = Select-TcmConnections $conns
                if (-not $sel) { return }
                $auto = @($sel | Where-Object { $_.Login -eq 'auto' })
                $pwB64 = @{}
                if ($auto.Count) {
                    # Passwoerter aus dem Tresor (falls entsperrt bzw. jetzt entsperrt); fehlende werden im Fenster abgefragt
                    if ((Test-Path -LiteralPath (Get-TcmVaultPath $script:Tcm.Paths)) -and (& $script:Tcm.Unlock)) {
                        foreach ($a in $auto) { $s = Get-TcmVaultSecret (Get-TcmConnEntry $a.Name); if ($s) { $pwB64[$a.Name] = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((ConvertFrom-TcmSecure $s))) } }
                    }
                    $missing = @($auto | Where-Object { -not $pwB64.ContainsKey($_.Name) })
                    $msg = ("Für diese Verbindung(en) ist AUTOMATISCHE ANMELDUNG gewählt:`n  " + (($auto | ForEach-Object { $_.Name }) -join "`n  ") + "`n`n" +
                        $(if ($missing.Count) { "Im nächsten Fenster wird das Windows-Passwort abgefragt für: $(($missing | ForEach-Object { $_.Name }) -join ', ').`n" } else { "Das Windows-Passwort kommt aus dem Tresor.`n" }) +
                        "Es wird gespeichert:`n" +
                        "- auf dem Stick (lesbar, nur Base64) und`n- auf jedem damit installierten Thin Client.`n`n" +
                        "Wer den Stick oder ein Gerät mitnimmt, kann sich damit am Firmen-PC anmelden.`n`nTrotzdem weiter?")
                    if ([Windows.Forms.MessageBox]::Show($msg, 'Achtung: Passwort kommt auf den Stick', 'YesNo', 'Warning', 'Button2') -ne 'Yes') { return }
                }
                try { $preset = ConvertTo-TcmPreset -Paths $script:Tcm.Paths -Connections $sel -PasswordsB64 $pwB64 }
                catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Neuer Stick', 'OK', 'Warning'); return }
                Show-TcGui -Preset $preset; $preset = $null; $pwB64 = $null
            }
            & $script:TcMg.load
        })

    # ---------------- Tresor: entsperren / anlegen (bei Bedarf) ----------------
    $script:Tcm.KeyDirs = New-Object System.Collections.ArrayList
    $script:Tcm.GetCli = {
        $P = $script:Tcm.Paths; $t = $script:TcmTools.KeePassXC
        if (-not (Test-Path -LiteralPath (Join-Path (Join-Path $P.Tools $t.Dir) $t.Exe))) {
            $script:Tcm.Status.Text = "Lade KeePassXC $($t.Version) (einmalig, ca. $($t.SizeMB) MB) - bitte warten ..."; $script:Tcm.Form.Refresh()
        }
        $script:Tcm.Form.Cursor = 'WaitCursor'
        try { return (Get-TcmTool -Name KeePassXC -ToolsDir $P.Tools) } finally { $script:Tcm.Form.Cursor = 'Default'; $script:Tcm.Status.Text = '' }
    }
    $script:Tcm.Unlock = {
        if (Test-TcmVaultOpen) { return $true }
        $P = $script:Tcm.Paths; $vp = Get-TcmVaultPath $P
        try { $cli = & $script:Tcm.GetCli }
        catch { [void][Windows.Forms.MessageBox]::Show("KeePassXC konnte nicht geladen werden:`n$($_.Exception.Message)", 'Tresor', 'OK', 'Error'); return $false }
        if (Test-Path -LiteralPath $vp) {
            while ($true) {
                $pw = Read-TcPasswordDialog -Title 'Tresor entsperren' -Text 'Master-Passwort des Tresors (SSH-Schlüssel und Passwörter der Thin Clients):'
                if ($null -eq $pw) { return $false }
                $ss = ConvertTo-TcmSecure $pw; $pw = $null
                $script:Tcm.Form.Cursor = 'WaitCursor'
                try { Open-TcmVault -Paths $P -Password $ss -Cli $cli; & $script:Tcm.VaultUi; return $true }
                catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Tresor', 'OK', 'Warning') }
                finally { $script:Tcm.Form.Cursor = 'Default' }
            }
        }
        $q = ("Es gibt noch keinen Tresor. Er nimmt die SSH-Schlüssel der Thin Clients (vom Stick übernommen) und Passwörter auf " +
            "und ist mit einem Master-Passwort verschlüsselt (KeePassXC-Datei data\tresor.kdbx).`n`nJetzt anlegen?")
        if ([Windows.Forms.MessageBox]::Show($q, 'Tresor anlegen', 'YesNo', 'Question') -ne 'Yes') { return $false }
        $pw = Read-TcPasswordDialog -Title 'Tresor anlegen' -Text 'Neues Master-Passwort für den Tresor:' -Confirm -Hint 'Mindestens 12 Zeichen. Ohne dieses Passwort sind Schlüssel und Passwörter verloren - sicher aufbewahren.'
        if ($null -eq $pw) { return $false }
        $ss = ConvertTo-TcmSecure $pw; $pw = $null
        $script:Tcm.Form.Cursor = 'WaitCursor'
        try { New-TcmVault -Paths $P -Password $ss -Cli $cli; & $script:Tcm.VaultUi; return $true }
        catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Tresor', 'OK', 'Error'); return $false }
        finally { $script:Tcm.Form.Cursor = 'Default' }
    }

    # ---------------- Reiter Thin Clients ----------------
    [void](New-TcmControl Label $tClients 20 12 790 34 'Geräte aus dem Inventar und von angeschlossenen Sticks. Nichts wird im Hintergrund abgefragt: Erreichbarkeit, Status und Aktionen nur auf Knopfdruck.')
    $lv = New-TcmControl ListView $tClients 20 50 790 400
    $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.MultiSelect = $false; $lv.HideSelection = $false
    foreach ($col in @(@('Gerät', 190), @('Installation', 105), @('IP', 100), @('Version', 55), @('Installiert', 105), @('Letzter Status', 115), @('Quelle', 110))) { [void]$lv.Columns.Add($col[0], $col[1]) }
    $script:Tcm.Lv = $lv
    [void](New-TcmControl Label $tClients 20 463 60 20 'Suche:')
    $tbSearch = New-TcmControl TextBox $tClients 80 460 170 24
    $bReload = New-TcmControl Button $tClients 260 458 130 28 'Liste neu laden'
    $bReach = New-TcmControl Button $tClients 396 458 160 28 'Erreichbarkeit prüfen'
    $bImport = New-TcmControl Button $tClients 562 458 248 28 'Vom Stick übernehmen ...'
    $acts = @(@('connect', 'SSH als admin'), @('update', 'Updates'), @('readonly', 'Nur-Lesen-Modus'), @('rdp', 'RDP-Einstellungen'), @('screen', 'Bildschirm (Fernwartung)'))
    $x = 20; $script:Tcm.ActBtns = @()
    foreach ($a in $acts) {
        $b = New-TcmControl Button $tClients $x 494 154 30 $a[1]; $b.Tag = $a[0]; $x += 159
        $script:Tcm.ActBtns += $b
    }
    $bStat = New-TcmControl Button $tClients 20 528 154 30 'Status abfragen'
    $bLogs = New-TcmControl Button $tClients 179 528 154 30 'Logs holen'
    $bReport = New-TcmControl Button $tClients 338 528 154 30 'Report öffnen'
    $bFolder = New-TcmControl Button $tClients 497 528 154 30 'Ordner öffnen'
    $bPw = New-TcmControl Button $tClients 656 528 154 30 'Passwörter ...'
    $bTsState = New-TcmControl Button $tClients 20 562 154 30 'Tailnet: Status'
    $bTsOk = New-TcmControl Button $tClients 179 562 154 30 'Im Tailnet freigeben'
    $bTsDel = New-TcmControl Button $tClients 338 562 154 30 'Aus Tailnet entfernen'
    [void](New-TcmControl Label $tClients 497 569 313 20 'Fernzugang: Zugang unter Einstellungen > Tailnet.')
    $tbDetail = New-TcmControl TextBox $tClients 20 600 790 160
    $tbDetail.Multiline = $true; $tbDetail.ReadOnly = $true; $tbDetail.ScrollBars = 'Vertical'; $tbDetail.Font = New-Object Drawing.Font('Consolas', 8.5)
    $script:Tcm.Detail = $tbDetail; $script:Tcm.Search = $tbSearch
    $script:Tcm.Fill = {
        $lv = $script:Tcm.Lv; $q = $script:Tcm.Search.Text.Trim()
        $lv.BeginUpdate(); $lv.Items.Clear()
        foreach ($c in $script:Tcm.Clients) {
            if ($q -and ("$($c.Id) $($c.Ip) $($c.Model) $($c.Source)" -notlike "*$q*")) { continue }
            $st = @{ ok = 'erfolgreich'; warnung = 'mit Warnungen'; fehler = 'FEHLGESCHLAGEN'; abgebrochen = 'abgebrochen' }[$c.State]
            if (-not $st) { $st = 'unbekannt' }
            $last = ''
            if ($c.PSObject.Properties['Inv'] -and $c.Inv.PSObject.Properties['LastCheck'] -and $c.Inv.LastCheck) {
                $at = [string]$c.Inv.LastCheck.At
                $last = '{0}.{1}. {2} {3}' -f $at.Substring(8, 2), $at.Substring(5, 2), $at.Substring(11, 5), $(if ($c.Inv.LastCheck.Ok) { 'ok' } else { 'nicht erreicht' })
            }
            if ($c.PSObject.Properties['Reach']) { $last = $c.Reach }
            $it = New-Object Windows.Forms.ListViewItem($c.Id)
            foreach ($v in $st, $c.Ip, $c.Version, $c.Date, $last, $c.Source) { [void]$it.SubItems.Add([string]$v) }
            $it.Tag = $c; [void]$lv.Items.Add($it)
        }
        $lv.EndUpdate()
        $script:Tcm.Status.Text = "$($lv.Items.Count) Gerät(e)$(if (Test-TcmVaultOpen) { ' - Tresor entsperrt' } else { ' - Tresor gesperrt' })"
    }
    $script:Tcm.LoadClients = {
        $script:Tcm.Form.Cursor = 'WaitCursor'
        try {
            $inv = Get-TcmInventory $script:Tcm.Paths; $onStick = Get-TcmClients     # beide geben eine Liste zurueck (nicht in @() packen)
            $ids = @($inv | ForEach-Object { $_.Id })
            $stick = @($onStick | Where-Object { $_.Login -or ($ids -notcontains $_.Id) })
            foreach ($s in $stick) { $s | Add-Member -NotePropertyName Source -NotePropertyValue $(if ($s.Login) { 'Stick (neu)' } else { 'Stick' }) -Force }
            $script:Tcm.Clients = @($inv) + @($stick)
        } finally { $script:Tcm.Form.Cursor = 'Default' }
        & $script:Tcm.Fill
        if (-not $script:Tcm.Clients.Count) { $script:Tcm.Detail.Text = 'Noch keine Geräte. Stick mit Reports einstecken und "Vom Stick übernehmen ...".' }
    }
    $script:Tcm.Cur = { if ($script:Tcm.Lv.SelectedItems.Count) { $script:Tcm.Lv.SelectedItems[0].Tag } else { $null } }
    $script:Tcm.ShowDetail = {
        $c = & $script:Tcm.Cur
        if (-not $c) { return }
        $isInv = $c.Source -eq 'Inventar'
        $t = @("Gerät:          $($c.Id)   (Quelle: $($c.Source))", "Installation:   $($c.StateText)", "Report vom:     $($c.Date)", "IP:             $($c.Ip)", "Modell:         $($c.Model)",
            "Builder:        v$($c.Version)", "Nur-Lesen:      $(if ($c.ReadOnly) { 'EIN' } else { 'aus' }) (laut Report)",
            "SSH-Schlüssel:  $(if ($isInv) { if ($c.Login) { 'im Tresor' } else { 'FEHLT im Tresor' } } elseif ($c.Login) { 'auf dem Stick - noch nicht übernommen' } else { 'nicht auf dem Stick' })",
            "Fehler-Log:     $(if ($c.HasErrorLog) { 'ja (logs\FEHLER.txt)' } else { 'nein' })", "Ordner:         $($c.Path)")
        if ($isInv) {
            $j = $c.Inv
            if ($j.Mac) { $t += "MAC:            $($j.Mac) ($($j.Nic))" }
            if ($j.PSObject.Properties['LastCheck'] -and $j.LastCheck -and -not $j.LastCheck.Ok) { $t += "Letzter Versuch: $($j.LastCheck.At) - $($j.LastCheck.Message)" }
            if ($j.PSObject.Properties['Status'] -and $j.Status) {
                $s = $j.Status
                $t += '', "--- Letzter bekannter Status ($($s.At), über $($s.Address)) ---"
                foreach ($k in @(@('uptime', 'Läuft seit'), @('boot', 'Letzter Start'), @('os', 'System'), @('build', 'Stick-Build'), @('updates', 'Updates offen'), @('reboot', 'Neustart nötig'),
                        @('disk', 'Platte'), @('readonly', 'Nur-Lesen'), @('terminal', 'Terminal'), @('cisco', 'Cisco VPN'), @('vnc', 'Fernwartung'), @('tailscale', 'Tailscale'))) {
                    if ($s.PSObject.Properties[$k[0]]) { $t += ('{0,-15} {1}' -f ($k[1] + ':'), $s.($k[0])) }
                }
            } else { $t += '', 'Status: noch nie abgefragt (Knopf "Status abfragen").' }
            if ($j.PSObject.Properties['TailnetReport'] -and $j.TailnetReport) { $t += '', "Tailscale:      $($j.TailnetReport.Text) (laut Report)"; if ($j.TailnetReport.Server) { $t += "Tailnet:        $($j.TailnetReport.Server)" } }
            if ($j.PSObject.Properties['Tailnet'] -and $j.Tailnet) {
                $n = $j.Tailnet
                if ($n.Found) { $t += "Im Tailnet:     $($n.Name), $($n.Ip), $(if ($n.Authorized) { 'freigegeben' } else { 'WARTET AUF FREIGABE' }), $(if ($n.Online) { 'online' } else { "offline (zuletzt $($n.LastSeen))" }) - Stand $($n.At)" }
                else { $t += "Im Tailnet:     $($n.Note) - Stand $($n.At)" }
            }
            if ($j.PSObject.Properties['LastLogs'] -and $j.LastLogs) { $t += "Logs geholt:    $($j.LastLogs.At) ($($j.LastLogs.File))" }
        }
        $script:Tcm.Detail.Text = $t -join "`r`n"
    }
    $lv.Add_SelectedIndexChanged({ & $script:Tcm.ShowDetail })
    $tbSearch.Add_TextChanged({ & $script:Tcm.Fill })
    $bReload.Add_Click({ & $script:Tcm.LoadClients })
    $bReach.Add_Click({
            if (-not $script:Tcm.Clients.Count) { return }
            $script:Tcm.Form.Cursor = 'WaitCursor'
            try { $r = Test-TcReach -Clients $script:Tcm.Clients } finally { $script:Tcm.Form.Cursor = 'Default' }
            $now = Get-Date -Format 'HH:mm'
            foreach ($c in $script:Tcm.Clients) { $c | Add-Member -NotePropertyName Reach -NotePropertyValue $(if ($r[$c.Id].ok) { "erreichbar ($now)" } else { "nicht erreichbar ($now)" }) -Force }
            & $script:Tcm.Fill
        })
    $bReport.Add_Click({
            $c = & $script:Tcm.Cur; if (-not $c) { return }
            $f = Join-Path $c.Path 'report.txt'
            if (Test-Path -LiteralPath $f) { Start-Process -FilePath 'notepad.exe' -ArgumentList "`"$f`"" } else { Start-Process -FilePath $c.Path }
        })
    $bFolder.Add_Click({ $c = & $script:Tcm.Cur; if ($c) { Start-Process -FilePath $c.Path } })
    # Gemeinsam fuer alle Aktionen: Geraet gewaehlt? Schluessel da? Erreichbar (kurz, ohne Wiederholung)?
    $script:Tcm.Prepare = {
        param([switch]$InventoryOnly)
        $c = & $script:Tcm.Cur
        if (-not $c) { [void][Windows.Forms.MessageBox]::Show('Bitte zuerst ein Gerät in der Liste wählen.', 'Thin Clients', 'OK', 'Information'); return $null }
        if ($c.Source -ne 'Inventar') {
            if ($InventoryOnly) { [void][Windows.Forms.MessageBox]::Show("$($c.Id) ist noch nicht im Inventar. Bitte zuerst ""Vom Stick übernehmen ..."".", 'Thin Clients', 'OK', 'Information'); return $null }
            if (-not $c.Login) { [void][Windows.Forms.MessageBox]::Show("Für $($c.Id) liegt kein SSH-Schlüssel im Report-Ordner.", 'Thin Clients', 'OK', 'Warning'); return $null }
        } else {
            if (-not $c.Login) { [void][Windows.Forms.MessageBox]::Show("Für $($c.Id) liegt kein SSH-Schlüssel im Tresor.", 'Thin Clients', 'OK', 'Warning'); return $null }
            if (-not (& $script:Tcm.Unlock)) { return $null }
        }
        $script:Tcm.Form.Cursor = 'WaitCursor'
        try { $r = (Test-TcReach -Clients @($c))[$c.Id] } finally { $script:Tcm.Form.Cursor = 'Default' }
        if (-not $r.ok) {
            $last = "Report vom $($c.Date)"
            if ($c.PSObject.Properties['Inv'] -and $c.Inv.PSObject.Properties['Status'] -and $c.Inv.Status) { $last = "Status vom $($c.Inv.Status.At)" }
            if ($c.Source -eq 'Inventar') {
                $inv = Read-TcmInventory $script:Tcm.Paths $c.Id
                $inv | Add-Member -NotePropertyName LastCheck -NotePropertyValue ([pscustomobject]@{ At = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); Ok = $false; Address = $c.Ip; Message = 'nicht erreichbar (SSH-Port)' }) -Force
                Save-TcmInventory $script:Tcm.Paths $inv; $c.Inv = $inv; & $script:Tcm.Fill
            }
            [void][Windows.Forms.MessageBox]::Show(("$($c.Id) ist gerade nicht erreichbar (SSH, kurz geprüft unter $(if ($c.Ip) { $c.Ip + ', ' })dem Gerätenamen$(if ($c.PSObject.Properties['TailnetIp'] -and $c.TailnetIp) { ' und der Tailnet-IP ' + $c.TailnetIp })).`n`n" +
                    "Ist das Gerät an und im selben Netz? Aus einem anderen Netz (z. B. VPN) geht es oft nicht.`n`nLetzter bekannter Stand: $last."), 'Nicht erreichbar', 'OK', 'Information')
            return $null
        }
        return [pscustomobject]@{ C = $c; Addr = $r.addr }
    }
    foreach ($b in $script:Tcm.ActBtns) {
        $b.Add_Click({
                param($sender)
                $x = & $script:Tcm.Prepare
                if (-not $x) { return }
                if ($x.C.Source -ne 'Inventar') { [void](Start-TcRunner -Action $sender.Tag -Client $x.C -Address $x.Addr); return }
                $d = $null
                try {
                    $d = New-TcmKeyDir -Hostname $x.C.Id
                    $proc = Start-TcRunner -Action $sender.Tag -Client ([pscustomobject]@{ Path = $d }) -Address $x.Addr -RemoveDir
                    [void]$script:Tcm.KeyDirs.Add([pscustomobject]@{ Proc = $proc; Dir = $d; Since = Get-Date })
                    Write-TcmAudit "Verbindung ($($sender.Text -replace '&|\.\.\.', '' -replace '\s+$', ''))" $x.C.Id
                } catch { Remove-TcmKeyDir $d; [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Thin Clients', 'OK', 'Warning') }
            })
    }
    $bStat.Add_Click({
            $x = & $script:Tcm.Prepare -InventoryOnly
            if (-not $x) { return }
            $script:Tcm.Form.Cursor = 'WaitCursor'; $script:Tcm.Status.Text = "Frage Status von $($x.C.Id) ab ..."; $script:Tcm.Form.Refresh()
            try { $r = Update-TcmClientStatus -Paths $script:Tcm.Paths -Hostname $x.C.Id -Address $x.Addr }
            catch { $r = [pscustomobject]@{ Inventory = $null; Error = $_.Exception.Message } }
            finally { $script:Tcm.Form.Cursor = 'Default' }
            if ($r.Inventory) { $x.C.Inv = $r.Inventory; if ($r.Inventory.Ip) { $x.C.Ip = $r.Inventory.Ip } }
            & $script:Tcm.Fill
            foreach ($it in $script:Tcm.Lv.Items) { if ($it.Tag -eq $x.C) { $it.Selected = $true } }
            & $script:Tcm.ShowDetail
            if ($r.Error) { [void][Windows.Forms.MessageBox]::Show("$($x.C.Id): $($r.Error)`n`nDer letzte bekannte Stand bleibt im Inventar.", 'Status', 'OK', 'Warning') }
            else { $script:Tcm.Status.Text = "Status von $($x.C.Id) gespeichert." }
        })
    $bLogs.Add_Click({
            $x = & $script:Tcm.Prepare -InventoryOnly
            if (-not $x) { return }
            $script:Tcm.Form.Cursor = 'WaitCursor'; $script:Tcm.Status.Text = "Hole Logs von $($x.C.Id) ..."; $script:Tcm.Form.Refresh()
            try { $f = Save-TcmClientLogs -Paths $script:Tcm.Paths -Hostname $x.C.Id -Address $x.Addr }
            catch { $script:Tcm.Form.Cursor = 'Default'; [void][Windows.Forms.MessageBox]::Show("$($x.C.Id): $($_.Exception.Message)", 'Logs', 'OK', 'Warning'); return }
            $script:Tcm.Form.Cursor = 'Default'; $script:Tcm.Status.Text = "Logs gespeichert: $f"
            $x.C.Inv = Read-TcmInventory $script:Tcm.Paths $x.C.Id; & $script:Tcm.ShowDetail
            Start-Process -FilePath 'notepad.exe' -ArgumentList "`"$f`""
        })
    $bPw.Add_Click({
            $c = & $script:Tcm.Cur
            if (-not $c -or $c.Source -ne 'Inventar') { [void][Windows.Forms.MessageBox]::Show('Bitte ein Gerät aus dem Inventar wählen.', 'Passwörter', 'OK', 'Information'); return }
            if (-not (& $script:Tcm.Unlock)) { return }
            Show-TcmClientPasswords -Hostname $c.Id
        })
    # Tailnet (ab v0.8.1): Geraet im Tailnet suchen, freigeben, entfernen - nur auf Knopfdruck
    $script:Tcm.TsRun = {
        param([string]$Do)
        $c = & $script:Tcm.Cur
        if (-not $c -or $c.Source -ne 'Inventar') { [void][Windows.Forms.MessageBox]::Show('Bitte ein Gerät aus dem Inventar wählen.', 'Tailnet', 'OK', 'Information'); return }
        if (-not (& $script:Tcm.Unlock)) { return }
        $script:Tcm.Form.Cursor = 'WaitCursor'; $script:Tcm.Status.Text = "Frage das Tailnet nach $($c.Id) ..."; $script:Tcm.Form.Refresh()
        try { $st = Get-TcmTailnetState -Paths $script:Tcm.Paths -Settings $script:Tcm.Settings -Hostname $c.Id }
        catch { $script:Tcm.Form.Cursor = 'Default'; $script:Tcm.Status.Text = ''; [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Tailnet', 'OK', 'Warning'); return }
        $script:Tcm.Form.Cursor = 'Default'; $script:Tcm.Status.Text = ''
        $c.Inv = $st.Inventory; if ($st.Inventory.Tailnet.Found) { $c | Add-Member -NotePropertyName TailnetIp -NotePropertyValue ([string]$st.Inventory.Tailnet.Ip) -Force }
        & $script:Tcm.ShowDetail
        if (-not $st.Found) { [void][Windows.Forms.MessageBox]::Show("$($c.Id) wurde im Tailnet nicht gefunden (weder über den Geräteschlüssel aus dem Report noch eindeutig über Name oder IP).", 'Tailnet', 'OK', 'Information'); return }
        $d = $st.Found.Device
        $how = @{ nodekey = 'Geräteschlüssel aus dem Report (eindeutig)'; ip = 'Tailnet-IP aus dem Report'; name = 'nur über den Namen - bitte genau prüfen' }[$st.Found.Match]
        $info = "Gerät im Tailnet: $($d.Name)`nIP: $(@($d.Ips) -join ', ')`nTags: $(@($d.Tags) -join ', ')`nZugeordnet über: $how`nFreigegeben: $(if ($d.Authorized) { 'ja' } else { 'NEIN' })   Online: $(if ($d.Online) { 'ja' } else { 'nein' })"
        $w = $(if ($st.Config.Headscale) { '' } else { Get-TcmTailnetScopeWarning $script:TcmTailnetScope })
        if ($w) { $info += "`n`nACHTUNG: $w" }
        if ($Do -eq 'state') { [void][Windows.Forms.MessageBox]::Show($info, "Tailnet: $($c.Id)", 'OK', 'Information'); return }
        if ($Do -eq 'approve' -and $d.Authorized) { [void][Windows.Forms.MessageBox]::Show("$info`n`nDas Gerät ist schon freigegeben.", 'Tailnet', 'OK', 'Information'); return }
        $q = $(if ($Do -eq 'approve') { "$info`n`nDieses Gerät im Tailnet freigeben? Danach ist es per SSH über das Tailnet erreichbar." }
            else { "$info`n`nDieses Gerät aus dem Tailnet ENTFERNEN? Es ist danach nicht mehr über das Tailnet erreichbar. Wieder hinein nur mit neuem Auth-Key (am Gerät: sudo thinclient-tailscale join <datei>) oder Neuinstallation." })
        if ([Windows.Forms.MessageBox]::Show($q, "Tailnet: $($c.Id)", 'YesNo', $(if ($Do -eq 'approve') { 'Question' } else { 'Warning' }), 'Button2') -ne 'Yes') { return }
        $script:Tcm.Form.Cursor = 'WaitCursor'
        try { if ($Do -eq 'approve') { Approve-TcmTailnetDevice -Paths $script:Tcm.Paths -Hostname $c.Id -State $st } else { Remove-TcmTailnetDevice -Paths $script:Tcm.Paths -Hostname $c.Id -State $st } }
        catch { $script:Tcm.Form.Cursor = 'Default'; [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Tailnet', 'OK', 'Warning'); return }
        $script:Tcm.Form.Cursor = 'Default'
        $c.Inv = Read-TcmInventory $script:Tcm.Paths $c.Id; & $script:Tcm.ShowDetail
        $script:Tcm.Status.Text = "$($c.Id): $(if ($Do -eq 'approve') { 'im Tailnet freigegeben' } else { 'aus dem Tailnet entfernt' })."
    }
    $bTsState.Add_Click({ & $script:Tcm.TsRun 'state' })
    $bTsOk.Add_Click({ & $script:Tcm.TsRun 'approve' })
    $bTsDel.Add_Click({ & $script:Tcm.TsRun 'remove' })
    $script:Tcm.ImportRun = {
        param([object[]]$Items)
        $Items = @($Items)
        if (-not $Items.Count) { [void][Windows.Forms.MessageBox]::Show('Auf den angeschlossenen Sticks gibt es nichts Neues zu übernehmen.', 'Vom Stick übernehmen', 'OK', 'Information'); return }
        if (@($Items | Where-Object { $_.HasKey }).Count -and -not (& $script:Tcm.Unlock)) {
            [void][Windows.Forms.MessageBox]::Show('Ohne entsperrten Tresor werden keine Schlüssel übernommen. Auf dem Stick wurde nichts geändert.', 'Vom Stick übernehmen', 'OK', 'Information'); return
        }
        $script:Tcm.Form.Cursor = 'WaitCursor'; $res = @()
        try {
            foreach ($i in $Items) {
                $script:Tcm.Status.Text = "Übernehme $($i.Hostname) ..."; $script:Tcm.Form.Refresh()
                $res += Import-TcmReport -Paths $script:Tcm.Paths -Dir $i.Dir
            }
        } finally { $script:Tcm.Form.Cursor = 'Default'; $script:Tcm.Status.Text = '' }
        & $script:Tcm.LoadClients
        $ok = @($res | Where-Object { $_.Ok }); $bad = @($res | Where-Object { -not $_.Ok })
        $msg = "$($ok.Count) von $($res.Count) übernommen."
        if ($ok.Count) { $msg += "`n`n" + (($ok | ForEach-Object { "OK  $($_.Hostname): $($_.Message)" }) -join "`n") }
        if ($bad.Count) { $msg += "`n`nNICHT übernommen (auf dem Stick nichts gelöscht):`n" + (($bad | ForEach-Object { "- $($_.Hostname): $($_.Message)" }) -join "`n") }
        if (@($ok | Where-Object { $_.KeyDeleted }).Count) { $msg += "`n`nHinweis: Die Schlüssel wurden vor dem Löschen überschrieben. Auf USB-Sticks garantiert das nicht, dass sie physisch weg sind (siehe SICHERHEIT.md)." }
        [void][Windows.Forms.MessageBox]::Show($msg, 'Vom Stick übernehmen', 'OK', $(if ($bad.Count) { 'Warning' } else { 'Information' }))
    }
    $script:Tcm.CheckNew = {
        param([switch]$Manual)
        $script:Tcm.Form.Cursor = 'WaitCursor'
        try { $items = Find-TcmNewReports -Paths $script:Tcm.Paths } catch { $items = @() } finally { $script:Tcm.Form.Cursor = 'Default' }
        if ($Manual) { & $script:Tcm.ImportRun $items; return }
        if (-not $items.Count) { return }
        $sig = (@($items | ForEach-Object { $_.Dir }) | Sort-Object) -join '|'
        if ($script:Tcm.Declined -eq $sig) { return }
        $keys = @($items | Where-Object { $_.HasKey }).Count
        $q = "Auf dem Stick liegen $($items.Count) neue Report(s)$(if ($keys) { ", davon $keys mit privatem SSH-Schlüssel" }):`n  " + ((@($items | Select-Object -First 12) | ForEach-Object { $_.Hostname }) -join "`n  ") +
            "`n`nJetzt ins Inventar übernehmen? Schlüssel kommen in den Tresor und werden erst nach erfolgreicher Prüfung vom Stick gelöscht."
        if ([Windows.Forms.MessageBox]::Show($q, 'Neue Reports', 'YesNo', 'Question') -ne 'Yes') { $script:Tcm.Declined = $sig; return }
        & $script:Tcm.ImportRun $items
    }
    $bImport.Add_Click({ & $script:Tcm.CheckNew -Manual })

    # ---------------- Reiter Verbindungen ----------------
    [void](New-TcmControl Label $tConns 20 12 790 34 'RDP-Verbindungen für neue Sticks. Gespeichert in data\connections.json - OHNE Passwörter. Das Windows-Passwort der automatischen Anmeldung liegt nur im Tresor.')
    $lbC = New-TcmControl ListBox $tConns 20 52 250 520
    $script:Tcm.LbC = $lbC
    $y = 52; $lx = 290; $fx = 420; $fw = 390
    $mkRow = { param($label, $type, $h) [void](New-TcmControl Label $tConns $lx ($script:Tcm.Y + 3) 125 20 $label); $c = New-TcmControl $type $tConns $fx $script:Tcm.Y $fw $h; $script:Tcm.Y += $h + 8; $c }
    $script:Tcm.Y = $y
    $cName = & $mkRow 'Name' TextBox 24; $cServer = & $mkRow 'RDP-Server' TextBox 24; $cDom = & $mkRow 'Windows-Domäne' TextBox 24
    $cLogin = & $mkRow 'Anmeldung' ComboBox 24; $cLogin.DropDownStyle = 'DropDownList'; [void]$cLogin.Items.AddRange($script:TcmLoginText)
    $cUser = & $mkRow 'Benutzername' TextBox 24
    $cPw = & $mkRow 'Windows-Passwort' TextBox 24; $cPw.UseSystemPasswordChar = $true
    $cPwInfo = New-TcmControl Label $tConns $fx ($script:Tcm.Y - 6) $fw 20 ''; $cPwInfo.ForeColor = [Drawing.Color]::DimGray; $script:Tcm.Y += 18
    $cCert = New-TcmControl CheckBox $tConns $fx $script:Tcm.Y $fw 24 'Zertifikat des Servers nicht prüfen (unsicher)'; $script:Tcm.Y += 34
    $cCisco = New-TcmControl CheckBox $tConns $fx $script:Tcm.Y $fw 24 'Vorher Cisco Secure Client VPN verbinden'; $script:Tcm.Y += 32
    $cVpn = & $mkRow 'VPN-Adresse' TextBox 24
    $cPkg = & $mkRow 'Cisco-Paket' TextBox 24; $cProf = & $mkRow 'VPN-Profil (.xml)' TextBox 24
    $bPkg = New-TcmControl Button $tConns $fx $script:Tcm.Y 190 26 'Paket wählen ...'; $bProf = New-TcmControl Button $tConns ($fx + 200) $script:Tcm.Y 190 26 'Profil wählen ...'; $script:Tcm.Y += 40
    $cMsg = New-TcmControl Label $tConns $lx $script:Tcm.Y 520 80 ''; $cMsg.ForeColor = [Drawing.Color]::DarkRed
    $by = 580
    $bCNew = New-TcmControl Button $tConns 20 $by 120 30 'Neu'; $bCDel = New-TcmControl Button $tConns 150 $by 120 30 'Löschen'
    $bCSave = New-TcmControl Button $tConns 290 $by 160 30 'Speichern'; $bCImp = New-TcmControl Button $tConns 460 $by 220 30 'Vom Stick übernehmen ...'
    $script:Tcm.C = @{ Name = $cName; Server = $cServer; Domain = $cDom; Login = $cLogin; User = $cUser; Pw = $cPw; PwInfo = $cPwInfo; Cert = $cCert; Cisco = $cCisco; Vpn = $cVpn; Pkg = $cPkg; Prof = $cProf; Msg = $cMsg; BPkg = $bPkg; BProf = $bProf }
    $script:Tcm.ConnList = {
        $lb = $script:Tcm.LbC; $sel = $script:Tcm.ConnIdx
        $lb.BeginUpdate(); $lb.Items.Clear()
        foreach ($c in $script:Tcm.Conns) { [void]$lb.Items.Add($(if ($c.Name) { $c.Name } else { '(ohne Namen)' })) }
        $lb.EndUpdate()
        if ($sel -ge 0 -and $sel -lt $lb.Items.Count) { $lb.SelectedIndex = $sel }
    }
    $script:Tcm.ConnToggle = {
        $U = $script:Tcm.C
        $U.User.Enabled = $U.Login.SelectedIndex -in 2, 3
        $U.Pw.Enabled = $U.Login.SelectedIndex -eq 3
        foreach ($k in 'Vpn', 'Pkg', 'Prof', 'BPkg', 'BProf') { $U[$k].Enabled = $U.Cisco.Checked }
    }
    $script:Tcm.ConnShow = {
        param($c)
        $U = $script:Tcm.C
        $U.Name.Text = $c.Name; $U.Server.Text = $c.Server; $U.Domain.Text = $c.Domain
        $i = [Array]::IndexOf($script:TcmLoginKey, $c.Login); $U.Login.SelectedIndex = $(if ($i -ge 0) { $i } else { 1 })
        $U.User.Text = $c.User; $script:Tcm.Quiet = $true; $U.Cert.Checked = [bool]$c.CertIgnore; $script:Tcm.Quiet = $false
        $U.Cisco.Checked = [bool]$c.CiscoEnabled; $U.Vpn.Text = $c.VpnAddress; $U.Pkg.Text = $c.CiscoPackage; $U.Prof.Text = $c.CiscoProfile
        $U.Msg.Text = ''; $U.Pw.Text = ''
        $U.PwInfo.Text = $(if ($c.Login -ne 'auto') { '' } elseif (-not (Test-TcmVaultOpen)) { 'Tresor gesperrt - Passwort nicht prüfbar.' }
            elseif ($c.Name -and (Get-TcmVaultSecret (Get-TcmConnEntry $c.Name))) { 'Im Tresor gespeichert. Leer lassen = bleibt.' } else { 'Noch nicht im Tresor - dann beim Stick-Bau eingeben.' })
        & $script:Tcm.ConnToggle
    }
    $script:Tcm.ConnRead = {
        $U = $script:Tcm.C
        New-TcmConnection -Name $U.Name.Text.Trim() -Server $U.Server.Text.Trim() -Domain $U.Domain.Text.Trim() -Login $script:TcmLoginKey[[Math]::Max(0, $U.Login.SelectedIndex)] `
            -User $(if ($U.Login.SelectedIndex -in 2, 3) { $U.User.Text.Trim() } else { '' }) -CertIgnore $U.Cert.Checked -CiscoEnabled $U.Cisco.Checked `
            -VpnAddress $(if ($U.Cisco.Checked) { $U.Vpn.Text.Trim() } else { '' }) -CiscoPackage $(if ($U.Cisco.Checked) { $U.Pkg.Text.Trim() } else { '' }) -CiscoProfile $(if ($U.Cisco.Checked) { $U.Prof.Text.Trim() } else { '' })
    }
    $lbC.Add_SelectedIndexChanged({
            $i = $script:Tcm.LbC.SelectedIndex
            if ($i -lt 0) { return }
            $script:Tcm.ConnIdx = $i; & $script:Tcm.ConnShow $script:Tcm.Conns[$i]
        })
    $cLogin.Add_SelectedIndexChanged({
            & $script:Tcm.ConnToggle
            if ($script:Tcm.C.Login.SelectedIndex -eq 3 -and -not $script:Tcm.Quiet -and $script:Tcm.C.Login.Focused) {
                [void][Windows.Forms.MessageBox]::Show(("Automatische Anmeldung: Das Windows-Passwort kommt beim Stick-Bau auf den Stick (lesbar, nur Base64) und auf jeden damit installierten Thin Client.`n`n" +
                        "Hier im ThinClientManager liegt es nur im Tresor (verschlüsselt). Ohne Eintrag hier wird es beim Stick-Bau abgefragt."), 'Achtung: automatische Anmeldung', 'OK', 'Warning')
            }
        })
    $cCisco.Add_CheckedChanged({ & $script:Tcm.ConnToggle })
    $cCert.Add_CheckedChanged({
            if ($script:Tcm.C.Cert.Checked -and -not $script:Tcm.Quiet) {
                [void][Windows.Forms.MessageBox]::Show(("Ohne Zertifikatsprüfung merkt der Thin Client nicht, wenn sich jemand dazwischenschaltet (Man-in-the-Middle) und Anmeldedaten mitliest.`n`n" +
                        "Besser: dem Server ein gültiges Zertifikat geben."), 'Achtung: Zertifikat nicht prüfen', 'OK', 'Warning')
            }
        })
    $script:Tcm.Pick = {
        param($tb, $filter)
        $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = $filter
        if ($d.ShowDialog() -eq 'OK') { $tb.Text = $d.FileName }
    }
    $bPkg.Add_Click({ & $script:Tcm.Pick $script:Tcm.C.Pkg 'Cisco-Paket (*.tar.gz;*.tgz;*.deb)|*.tar.gz;*.tgz;*.deb' })
    $bProf.Add_Click({ & $script:Tcm.Pick $script:Tcm.C.Prof 'VPN-Profil (*.xml)|*.xml' })
    $bCNew.Add_Click({
            $script:Tcm.ConnIdx = -1; $script:Tcm.LbC.ClearSelected()
            & $script:Tcm.ConnShow (New-TcmConnection); $script:Tcm.C.Name.Focus()
        })
    $bCSave.Add_Click({
            $P = $script:Tcm.Paths; $n = & $script:Tcm.ConnRead; $i = $script:Tcm.ConnIdx
            $others = @(for ($k = 0; $k -lt $script:Tcm.Conns.Count; $k++) { if ($k -ne $i) { $script:Tcm.Conns[$k] } })
            try {
                if ($n.CiscoEnabled) {
                    if ($n.CiscoPackage) { $n.CiscoPackage = Import-TcmCiscoFile $P $n.CiscoPackage }
                    if ($n.CiscoProfile) { $n.CiscoProfile = Import-TcmCiscoFile $P $n.CiscoProfile }
                }
            } catch { $script:Tcm.C.Msg.Text = $_.Exception.Message; return }
            $errs = Test-TcmConnection -Paths $P -Connection $n -Others $others
            if ($errs.Count) { $script:Tcm.C.Msg.Text = ($errs -join "`n"); return }
            $pwText = $script:Tcm.C.Pw.Text; $oldName = $(if ($i -ge 0) { $script:Tcm.Conns[$i].Name } else { '' })
            if ($n.Login -eq 'auto' -and $pwText -and -not (& $script:Tcm.Unlock)) { $script:Tcm.C.Msg.Text = 'Das Passwort wird nur im Tresor gespeichert - bitte Tresor entsperren (oder Feld leer lassen).'; return }
            try {
                if (Test-TcmVaultOpen) {
                    if ($oldName -and $oldName -ne $n.Name) { Rename-TcmVaultEntry (Get-TcmConnEntry $oldName) (Get-TcmConnEntry $n.Name).Substring(13) }
                    if ($n.Login -ne 'auto') { Remove-TcmVaultEntry (Get-TcmConnEntry $n.Name) }
                    elseif ($pwText) { Set-TcmVaultSecret -Entry (Get-TcmConnEntry $n.Name) -UserName $n.User -Password (ConvertTo-TcmSecure $pwText) }
                }
            } catch { $script:Tcm.C.Msg.Text = "Tresor: $($_.Exception.Message)"; return }
            $pwText = $null; $script:Tcm.C.Pw.Text = ''
            if ($i -ge 0) { $script:Tcm.Conns[$i] = $n } else { [void]$script:Tcm.Conns.Add($n); $script:Tcm.ConnIdx = $script:Tcm.Conns.Count - 1 }
            try { Save-TcmConnections $P $script:Tcm.Conns } catch { $script:Tcm.C.Msg.Text = "Speichern fehlgeschlagen: $($_.Exception.Message)"; return }
            & $script:Tcm.ConnList; & $script:Tcm.ConnShow $n
            $script:Tcm.Status.Text = "Verbindung ""$($n.Name)"" gespeichert."
        })
    $bCDel.Add_Click({
            $i = $script:Tcm.ConnIdx
            if ($i -lt 0) { return }
            $c = $script:Tcm.Conns[$i]
            if ([Windows.Forms.MessageBox]::Show("Verbindung ""$($c.Name)"" löschen?`n`nBereits gebaute Sticks und Thin Clients ändern sich dadurch nicht.", 'Löschen', 'YesNo', 'Question') -ne 'Yes') { return }
            if (Test-TcmVaultOpen) { try { Remove-TcmVaultEntry (Get-TcmConnEntry $c.Name) } catch { } }
            $script:Tcm.Conns.RemoveAt($i); $script:Tcm.ConnIdx = -1
            Save-TcmConnections $script:Tcm.Paths $script:Tcm.Conns
            & $script:Tcm.ConnList; & $script:Tcm.ConnShow (New-TcmConnection)
        })
    $bCImp.Add_Click({
            $sticks = @(Get-TcSticks)
            if (-not $sticks.Count) { [void][Windows.Forms.MessageBox]::Show('Kein Thin-Client-Stick angeschlossen.', 'Vom Stick übernehmen', 'OK', 'Information'); return }
            $n = 0; $skip = 0
            foreach ($s in $sticks) {
                try { $r = Import-TcmStickConnections -Paths $script:Tcm.Paths -Settings $s.Settings -Existing $script:Tcm.Conns }
                catch { [void][Windows.Forms.MessageBox]::Show("$($s.DataRoot): $($_.Exception.Message)", 'Vom Stick übernehmen', 'OK', 'Warning'); continue }
                foreach ($c in $r.Added) { [void]$script:Tcm.Conns.Add($c) }
                $n += $r.Added.Count; $skip += $r.Skipped
            }
            Save-TcmConnections $script:Tcm.Paths $script:Tcm.Conns
            & $script:Tcm.ConnList
            [void][Windows.Forms.MessageBox]::Show("$n Verbindung(en) übernommen, $skip schon vorhanden. Passwörter werden nicht übernommen.", 'Vom Stick übernehmen', 'OK', 'Information')
        })

    # ---------------- Reiter Backup ----------------
    [void](New-TcmControl Label $tBak 20 12 790 20 'Stick: verschlüsselte .tcbak-Datei mit Einstellungen, Reports (inkl. SSH-Schlüsseln) und Cisco-Dateien (wie im Reiter "Sticks").')
    $bB1 = New-TcmControl Button $tBak 20 36 240 28 'Stick sichern ...'
    $bB2 = New-TcmControl Button $tBak 270 36 280 28 'Sicherung auf Stick zurückspielen ...'
    $bB1.Add_Click({ $script:Tcm.Tabs.SelectedIndex = 0; $script:TcMg.bBak.PerformClick() })
    $bB2.Add_Click({ $script:Tcm.Tabs.SelectedIndex = 0; $script:TcMg.bRes.PerformClick() })

    [void](New-TcmControl Label $tBak 20 84 790 34 'ThinClientManager: verschlüsselte .tcbak-Datei mit Verbindungen, Inventar, Tresor (bleibt zusätzlich mit dem Master-Passwort geschützt) und Einstellungen.')
    $bM1 = New-TcmControl Button $tBak 20 120 240 28 'Daten sichern ...'
    $bM2 = New-TcmControl Button $tBak 270 120 280 28 'Daten wiederherstellen ...'
    $bB3 = New-TcmControl Button $tBak 560 120 250 28 'Ordner data öffnen'
    $bB3.Add_Click({ New-Item -ItemType Directory -Path $script:Tcm.Paths.Data -Force | Out-Null; Start-Process -FilePath $script:Tcm.Paths.Data })
    $bM1.Add_Click({
            $d = New-Object Windows.Forms.SaveFileDialog; $d.Filter = 'Thin-Client-Sicherung (*.tcbak)|*.tcbak'
            $d.FileName = 'thinclientmanager-' + (Get-Date -Format 'yyyyMMdd-HHmm') + '.tcbak'
            if ($d.ShowDialog() -ne 'OK') { return }
            $pw = Read-TcPasswordDialog -Title 'Daten sichern' -Text 'Passwort für die Sicherung:' -Confirm
            if ($null -eq $pw) { return }
            $script:Tcm.Form.Cursor = 'WaitCursor'
            try { $r = Save-TcmBackup -Paths $script:Tcm.Paths -Path $d.FileName -Password $pw; $pw = $null
                [void][Windows.Forms.MessageBox]::Show("Sicherung erstellt und geprüft:`n$($r.Path)`n`n$($r.Files) Dateien, $($r.Devices) Gerät(e) im Inventar.`nOhne das Passwort ist sie nicht lesbar; es wird nirgends gespeichert.", 'Daten sichern', 'OK', 'Information') }
            catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Daten sichern', 'OK', 'Warning') }
            finally { $script:Tcm.Form.Cursor = 'Default' }
        })
    $bM2.Add_Click({
            if ($script:TcBusy) { return }
            $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = 'Thin-Client-Sicherung (*.tcbak)|*.tcbak|Alle Dateien (*.*)|*.*'
            if ($d.ShowDialog() -ne 'OK') { return }
            $pw = Read-TcPasswordDialog -Title 'Daten wiederherstellen' -Text 'Passwort der Sicherung:'
            if ($null -eq $pw) { return }
            $script:Tcm.Form.Cursor = 'WaitCursor'
            try { $pv = Get-TcmRestorePreview -Paths $script:Tcm.Paths -Path $d.FileName -Password $pw }
            catch { $script:Tcm.Form.Cursor = 'Default'; [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Daten wiederherstellen', 'OK', 'Warning'); return }
            $script:Tcm.Form.Cursor = 'Default'
            $rep = @($pv.Items | Where-Object { $_.Status -eq 'ersetzt' }); $neu = @($pv.Items | Where-Object { $_.Status -eq 'neu' }); $eq = @($pv.Items | Where-Object { $_.Status -eq 'gleich' })
            $list = (@($rep | ForEach-Object { "  ERSETZT  $($_.Name)" }) + @($neu | ForEach-Object { "  neu      $($_.Name)" }) | Select-Object -First 25) -join "`n"
            if (($rep.Count + $neu.Count) -gt 25) { $list += "`n  ... und $($rep.Count + $neu.Count - 25) weitere" }
            $q = "$($pv.Info.Trim())`n`nVorschau:`n$(if ($list) { $list } else { '  (nichts zu ändern)' })`n`n$($rep.Count) Datei(en) werden ersetzt, $($neu.Count) neu, $($eq.Count) gleich. Dateien, die nicht in der Sicherung sind, bleiben.`n" +
                "Der aktuelle Stand wird vorher nach data\vor-wiederherstellung-<zeit>.zip gesichert.$(if (@($pv.Items | Where-Object { $_.Name -eq 'data/tresor.kdbx' -and $_.Status -ne 'gleich' }).Count) { "`nDer Tresor wird ersetzt: danach mit dem Master-Passwort der Sicherung entsperren." })`n`nJetzt wiederherstellen?"
            if ([Windows.Forms.MessageBox]::Show($q, 'Daten wiederherstellen', 'YesNo', 'Warning') -ne 'Yes') { return }
            $script:Tcm.Form.Cursor = 'WaitCursor'
            try { $r = Restore-TcmBackup -Paths $script:Tcm.Paths -Path $d.FileName -Password $pw; $pw = $null }
            catch { $script:Tcm.Form.Cursor = 'Default'; [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Daten wiederherstellen', 'OK', 'Warning'); return }
            $script:Tcm.Form.Cursor = 'Default'
            & $script:Tcm.Reload
            [void][Windows.Forms.MessageBox]::Show("$($r.Files) Datei(en) wiederhergestellt.`nVorheriger Stand: $($r.Before)", 'Daten wiederherstellen', 'OK', 'Information')
        })

    # Zentraler Ordner: Abgleich, Konflikte
    [void](New-TcmControl Label $tBak 20 168 790 20 'Zentraler Ordner (mehrere Mitarbeiter): Pfad im Reiter "Einstellungen".')
    $bSync = New-TcmControl Button $tBak 20 192 240 30 'Jetzt synchronisieren'
    $lSync = New-TcmControl Label $tBak 270 192 540 40 ''
    $cAsk = New-TcmControl CheckBox $tBak 20 232 600 24 'Beim Start und beim Beenden fragen, ob synchronisiert werden soll'
    $cAsk.Checked = $script:Tcm.Settings.SyncAsk
    [void](New-TcmControl Label $tBak 20 264 790 20 'Konflikte (dieselbe Datei wurde lokal und zentral geändert - beide Versionen sind noch da):')
    $lbK = New-TcmControl ListBox $tBak 20 286 790 120
    $bKL = New-TcmControl Button $tBak 20 412 200 28 'Lokale Version behalten'
    $bKZ = New-TcmControl Button $tBak 230 412 220 28 'Zentrale Version übernehmen'
    $bKO = New-TcmControl Button $tBak 460 412 200 28 'Beide Dateien zeigen'
    [void](New-TcmControl Label $tBak 20 448 790 64 ("Abgleich: Eine Datei, die nur auf einer Seite geändert wurde, wird übernommen (auch Löschen). Wurde sie auf beiden Seiten geändert, bleibt die lokale Version aktiv und die zentrale liegt in data\konflikte - nichts wird still überschrieben. " +
            "Der Tresor wird zusammengeführt (keepassxc-cli merge), dazu muss er entsperrt sein. Nach jedem Abgleich mit Änderungen legt das Tool im zentralen Ordner eine Sicherung an (sicherungen\, die letzten 30), und audit.log zeigt, wer wann was gemacht hat."))
    $script:Tcm.K = @{ List = $lbK; Label = $lSync; Ask = $cAsk; Items = @() }
    $script:Tcm.KFill = {
        $KS = $script:Tcm.K; $KS.List.Items.Clear()
        $KS.Items = @(Get-TcmConflicts $script:Tcm.Paths | Where-Object { $_ })
        foreach ($kc in $KS.Items) { [void]$KS.List.Items.Add(("{0}   (lokal {1}, zentral {2})" -f $kc.Path, $kc.LocalTime, $kc.CentralTime)) }
        if (-not $KS.Items.Count) { [void]$KS.List.Items.Add('Keine Konflikte.') }
        $st = Read-TcmJson (Join-Path $script:Tcm.Paths.Data 'sync-state.json')
        $KS.Label.Text = $(if (-not $script:Tcm.Settings.SyncPath) { 'Kein zentraler Ordner eingestellt.' } elseif ($st -and $st.PSObject.Properties['Last']) { "Letzter Abgleich: $($st.Last)`r`n$($script:Tcm.Settings.SyncPath)" } else { "Noch nie abgeglichen.`r`n$($script:Tcm.Settings.SyncPath)" })
    }
    $script:Tcm.Reload = {
        $script:Tcm.Settings = Read-TcmSettings $script:Tcm.Paths
        $script:Tcm.Conns = Read-TcmConnections $script:Tcm.Paths
        & $script:Tcm.ConnList; & $script:Tcm.LoadClients; & $script:Tcm.VaultUi; & $script:Tcm.KFill
    }
    $script:Tcm.Sync = {
        # Gibt $true zurueck, wenn abgeglichen wurde
        if (-not $script:Tcm.Settings.SyncPath) { [void][Windows.Forms.MessageBox]::Show('Bitte zuerst im Reiter "Einstellungen" den zentralen Ordner eintragen.', 'Synchronisieren', 'OK', 'Information'); return $false }
        if ($script:TcBusy) { return $false }
        $C = Get-TcmCentral $script:Tcm.Settings.SyncPath
        # Tresor zusammenfuehren geht nur entsperrt: anbieten, wenn beide Seiten einen haben
        if (-not (Test-TcmVaultOpen) -and (Test-Path -LiteralPath (Get-TcmVaultPath $script:Tcm.Paths)) -and (Test-TcmPathReachable $C.Root 3) -and (Test-Path -LiteralPath (Join-Path $C.Data 'tresor.kdbx'))) { [void](& $script:Tcm.Unlock) }
        $script:Tcm.Form.Cursor = 'WaitCursor'; $script:Tcm.Status.Text = 'Synchronisiere ...'; $script:Tcm.Form.Refresh()
        $cpw = $null
        try {
            while ($true) {
                try { $r = Invoke-TcmSync -Paths $script:Tcm.Paths -SyncPath $script:Tcm.Settings.SyncPath -CentralPassword $cpw; break }
                catch {
                    if ($_.Exception.Message -notlike 'TCM-OTHER-MASTER*' -or $cpw) { throw }
                    $alt = ($_.Exception.Message -like 'TCM-OTHER-MASTER-ALT*')
                    $script:Tcm.Form.Cursor = 'Default'
                    $t = $(if ($alt) { Read-TcPasswordDialog -Title 'Altes Master-Passwort' -Text 'Du hast das Master-Passwort geändert; der zentrale Tresor hat noch das ALTE. Bitte das ALTE eingeben - danach gilt überall das neue:' } else { Read-TcPasswordDialog -Title 'Neues Master-Passwort' -Text 'Der zentrale Tresor hat ein neues Master-Passwort (jemand hat es geändert). Bitte das NEUE Master-Passwort eingeben:' })
                    if ($null -eq $t) { throw 'Abgebrochen: Tresor nicht abgeglichen. Die anderen Daten bitte erneut synchronisieren.' }
                    $cpw = ConvertTo-TcmSecure $t; $t = $null
                    $script:Tcm.Form.Cursor = 'WaitCursor'
                }
            }
        } catch {
            $script:Tcm.Form.Cursor = 'Default'; $script:Tcm.Status.Text = ''
            [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Synchronisieren', 'OK', 'Warning'); return $false
        } finally { $cpw = $null }
        $script:Tcm.Form.Cursor = 'Default'; $script:Tcm.Status.Text = ''
        & $script:Tcm.Reload
        $msg = "Hochgeladen: $($r.Pushed), heruntergeladen: $($r.Pulled), gelöscht zentral/lokal: $($r.DeletedCentral)/$($r.DeletedLocal)`nTresor: $($r.Vault)"
        if ($r.Conflicts.Count) { $msg += "`n`nKONFLIKTE: $($r.Conflicts.Count) Datei(en) wurden lokal und zentral geändert:`n  " + (($r.Conflicts | ForEach-Object { $_.Path }) -join "`n  ") + "`nBitte im Reiter ""Backup"" entscheiden." }
        [void][Windows.Forms.MessageBox]::Show($msg, 'Synchronisieren', 'OK', $(if ($r.Conflicts.Count -or $r.Vault -match 'NICHT') { 'Warning' } else { 'Information' }))
        return $true
    }
    $bSync.Add_Click({ [void](& $script:Tcm.Sync) })
    $cAsk.Add_CheckedChanged({
            $s = $script:Tcm.Settings; $s.SyncAsk = $script:Tcm.K.Ask.Checked
            try { Save-TcmSettings $script:Tcm.Paths $s } catch { }
        })
    $script:Tcm.KResolve = {
        param([string]$Keep)
        $KS = $script:Tcm.K; $i = $KS.List.SelectedIndex
        if ($i -lt 0 -or $i -ge $KS.Items.Count) { [void][Windows.Forms.MessageBox]::Show('Bitte einen Konflikt auswählen.', 'Konflikt', 'OK', 'Information'); return }
        $k = $KS.Items[$i]
        $q = $(if ($Keep -eq 'Lokal') { "Lokale Version von $($k.Path) behalten? Sie ersetzt beim nächsten Abgleich die zentrale." } else { "Zentrale Version von $($k.Path) übernehmen? Sie ersetzt die lokale." })
        if ([Windows.Forms.MessageBox]::Show($q, 'Konflikt', 'YesNo', 'Question') -ne 'Yes') { return }
        try { Resolve-TcmConflict -Paths $script:Tcm.Paths -Path $k.Path -Keep $Keep }
        catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Konflikt', 'OK', 'Warning'); return }
        & $script:Tcm.Reload
        if ([Windows.Forms.MessageBox]::Show('Entschieden. Jetzt synchronisieren?', 'Konflikt', 'YesNo', 'Question') -eq 'Yes') { [void](& $script:Tcm.Sync) }
    }
    $bKL.Add_Click({ & $script:Tcm.KResolve 'Lokal' })
    $bKZ.Add_Click({ & $script:Tcm.KResolve 'Zentral' })
    $bKO.Add_Click({
            $KS = $script:Tcm.K; $i = $KS.List.SelectedIndex
            if ($i -lt 0 -or $i -ge $KS.Items.Count) { return }
            $k = $KS.Items[$i]
            foreach ($f in (Join-Path $script:Tcm.Paths.Data $k.Path.Replace('/', '\')), $k.Copy) { if (Test-Path -LiteralPath $f) { Start-Process -FilePath notepad.exe -ArgumentList "`"$f`"" } }
        })

    # ---------------- Reiter Einstellungen ----------------
    [void](New-TcmControl Label $tSet 20 18 160 20 'Zentraler Ordner')
    $sSync = New-TcmControl TextBox $tSet 180 15 470 24; $sSync.Text = $script:Tcm.Settings.SyncPath
    $sBrowse = New-TcmControl Button $tSet 660 14 150 26 'Durchsuchen ...'
    [void](New-TcmControl Label $tSet 180 44 630 34 'Netzlaufwerk für alle Mitarbeiter, z. B. \\server\freigabe\thinclients. Dorthin werden Verbindungen, Inventar und Tresor abgeglichen (Reiter "Backup"). Liegt dort ThinClientManager\app in neuerer Version, bietet das Tool die Aktualisierung an.')
    $sCheck = New-TcmControl CheckBox $tSet 180 84 630 24 'Beim Start nach neuer Version suchen (zentraler Ordner, sonst GitHub)'; $sCheck.Checked = $script:Tcm.Settings.CheckUpdatesOnStart
    $sSave = New-TcmControl Button $tSet 180 116 150 30 'Speichern'
    $sMsg = New-TcmControl Label $tSet 340 122 470 20 ''
    [void](New-TcmControl Label $tSet 20 176 790 66 ("ThinClientManager v$(Get-TcVersion)`r`nOrdner: $($Paths.Root)$(if (-not $Paths.Portable) { '  (Entwicklung, nicht portabel)' })`r`nDaten: $($Paths.Data)"))
    $sUpd = New-TcmControl Button $tSet 20 248 240 30 'Nach neuer Version suchen'
    $script:Tcm.S = @{ Sync = $sSync; Check = $sCheck; Msg = $sMsg }
    $sBrowse.Add_Click({
            $d = New-Object Windows.Forms.FolderBrowserDialog; $d.Description = 'Zentraler Ordner (Netzlaufwerk)'
            if ($d.ShowDialog() -eq 'OK') { $script:Tcm.S.Sync.Text = (ConvertTo-TcUncPath $d.SelectedPath) }
        })
    $sSave.Add_Click({
            $s = [pscustomobject]@{ SyncPath = $script:Tcm.S.Sync.Text.Trim(); CheckUpdatesOnStart = $script:Tcm.S.Check.Checked; SyncAsk = $script:Tcm.Settings.SyncAsk; Tailnet = $script:Tcm.Settings.Tailnet }
            if ($s.SyncPath) { $s.SyncPath = ConvertTo-TcUncPath $s.SyncPath }
            try { Save-TcmSettings $script:Tcm.Paths $s; $script:Tcm.Settings = $s; $script:Tcm.S.Msg.Text = 'Gespeichert.'; & $script:Tcm.KFill }
            catch { $script:Tcm.S.Msg.Text = $_.Exception.Message }
        })
    $script:Tcm.OfferUpdate = {
        param($u)
        $q = "Neue Version v$($u.Version) verfügbar ($($u.Source)). Diese Kopie: v$(Get-TcVersion).`n`nJetzt aktualisieren? Danach startet der ThinClientManager neu. Daten und Einstellungen bleiben."
        if ([Windows.Forms.MessageBox]::Show($q, 'Neue Version', 'YesNo', 'Question') -ne 'Yes') { return }
        if ($script:TcBusy) { [void][Windows.Forms.MessageBox]::Show('Bitte warten, bis der laufende Vorgang fertig ist.', 'Neue Version', 'OK', 'Information'); return }
        $script:Tcm.Form.Cursor = 'WaitCursor'
        try { $v = Update-TcmSelf -Paths $script:Tcm.Paths -Update $u }
        catch { $script:Tcm.Form.Cursor = 'Default'; [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Aktualisierung fehlgeschlagen', 'OK', 'Error'); return }
        $script:Tcm.Form.Cursor = 'Default'
        $script:Tcm.Restart = $true; $script:Tcm.Form.Close()
    }
    $sUpd.Add_Click({
            $script:Tcm.Form.Cursor = 'WaitCursor'
            try { $u = Find-TcmUpdate -Settings $script:Tcm.Settings -Github -TimeoutSec 20 }
            catch { $script:Tcm.Form.Cursor = 'Default'; [void][Windows.Forms.MessageBox]::Show("Prüfung nicht möglich: $($_.Exception.Message)", 'Neue Version', 'OK', 'Warning'); return }
            $script:Tcm.Form.Cursor = 'Default'
            if (-not $u) { [void][Windows.Forms.MessageBox]::Show("v$(Get-TcVersion) ist aktuell.", 'Neue Version', 'OK', 'Information'); return }
            & $script:Tcm.OfferUpdate $u
        })

    # Tresor
    [void](New-TcmControl Label $tSet 20 300 160 20 'Tresor')
    $vInfo = New-TcmControl Label $tSet 180 300 630 40 ''
    $vOpen = New-TcmControl Button $tSet 180 344 200 30 'Entsperren / anlegen ...'
    $vLock = New-TcmControl Button $tSet 390 344 120 30 'Sperren'
    $vChg = New-TcmControl Button $tSet 520 344 220 30 'Master-Passwort ändern ...'
    [void](New-TcmControl Label $tSet 180 382 630 64 ('Das Master-Passwort wird nirgends gespeichert. Ändern, wenn jemand, der es kennt, das Team verlässt oder es weitergegeben wurde - ' +
            'und dann auch die admin-Passwörter der Geräte und die SSH-Schlüssel (Neuinstallation) bedenken: Wer den Tresor einmal geöffnet hatte, kann sich Kopien gemacht haben.'))
    $script:Tcm.V = @{ Info = $vInfo; Lock = $vLock; Chg = $vChg; Open = $vOpen }
    $script:Tcm.VaultUi = {
        $V = $script:Tcm.V; $vp = Get-TcmVaultPath $script:Tcm.Paths
        $has = Test-Path -LiteralPath $vp; $open = Test-TcmVaultOpen
        $V.Info.Text = $(if ($open) { "Entsperrt: $vp" } elseif ($has) { "Gesperrt: $vp" } else { 'Noch kein Tresor angelegt (data\tresor.kdbx).' }) + "`r`nKeePassXC $($script:TcmTools.KeePassXC.Version) (keepassxc-cli) wird bei Bedarf nach tools\ geladen."
        $V.Lock.Enabled = $open; $V.Chg.Enabled = $open; $V.Open.Enabled = -not $open
        if ($script:Tcm.Lv) { & $script:Tcm.Fill }
    }
    $vOpen.Add_Click({ [void](& $script:Tcm.Unlock) })
    $vLock.Add_Click({ Close-TcmVault; & $script:Tcm.VaultUi })
    $vChg.Add_Click({
            $old = Read-TcPasswordDialog -Title 'Master-Passwort ändern' -Text 'Aktuelles Master-Passwort:'
            if ($null -eq $old) { return }
            $new = Read-TcPasswordDialog -Title 'Master-Passwort ändern' -Text 'Neues Master-Passwort:' -Confirm -Hint 'Mindestens 12 Zeichen. Danach gilt nur noch das neue - allen Berechtigten mitteilen.'
            if ($null -eq $new) { return }
            $script:Tcm.Form.Cursor = 'WaitCursor'
            try { Set-TcmVaultMaster -Current (ConvertTo-TcmSecure $old) -New (ConvertTo-TcmSecure $new); $old = $null; $new = $null; [void][Windows.Forms.MessageBox]::Show('Master-Passwort geändert.', 'Tresor', 'OK', 'Information') }
            catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Tresor', 'OK', 'Warning') }
            finally { $script:Tcm.Form.Cursor = 'Default' }
        })
    # Tailnet (ab v0.8.1): Zugang zur Tailscale-/Headscale-API und Regeln erzeugen
    [void](New-TcmControl Label $tSet 20 462 160 20 'Tailnet (Fernzugang)')
    $tn = $script:Tcm.Settings.Tailnet
    [void](New-TcmControl Label $tSet 180 462 120 20 'Server')
    $nServer = New-TcmControl TextBox $tSet 300 459 360 24; $nServer.Text = $tn.Server
    [void](New-TcmControl Label $tSet 670 462 140 20 'leer = Tailscale')
    [void](New-TcmControl Label $tSet 180 492 120 20 'Tags')
    $nTags = New-TcmControl TextBox $tSet 300 489 360 24; $nTags.Text = $tn.Tags
    [void](New-TcmControl Label $tSet 180 522 120 20 'OAuth-Client-ID')
    $nId = New-TcmControl TextBox $tSet 300 519 360 24; $nId.Text = $tn.ClientId
    [void](New-TcmControl Label $tSet 670 522 140 20 '(nur Tailscale)')
    [void](New-TcmControl Label $tSet 180 552 120 20 'Secret / API-Key')
    $nSec = New-TcmControl TextBox $tSet 300 549 360 24; $nSec.UseSystemPasswordChar = $true
    [void](New-TcmControl Label $tSet 670 552 140 20 'leer = unverändert')
    $nSave = New-TcmControl Button $tSet 300 582 120 30 'Speichern'
    $nTest = New-TcmControl Button $tSet 426 582 120 30 'Testen'
    $nPol = New-TcmControl Button $tSet 552 582 200 30 'Tailnet-Regeln erzeugen ...'
    $nMsg = New-TcmControl Label $tSet 300 618 510 20 ''
    [void](New-TcmControl Label $tSet 180 642 630 80 ('Tailscale: in der Admin-Konsole unter Settings > Trust credentials einen OAuth-Client mit dem Recht "Devices: Core" (Lesen und Schreiben) und den Tags der Thin Clients anlegen. ' +
            'Headscale: "headscale apikeys create" - ein API-Key hat volle Admin-Rechte über Headscale. Secret bzw. Key liegen nur im Tresor. ' +
            'Freigeben und Entfernen gehen nur bei Geräten mit einem der Tags.'))
    $script:Tcm.N = @{ Server = $nServer; Tags = $nTags; Id = $nId; Sec = $nSec; Msg = $nMsg }
    $script:Tcm.NRead = {
        $N = $script:Tcm.N; $s = $script:Tcm.Settings
        $s.Tailnet = [pscustomobject]@{ Server = $N.Server.Text.Trim().TrimEnd('/'); Tags = $N.Tags.Text.Trim(); ClientId = $N.Id.Text.Trim(); Admins = [string]$s.Tailnet.Admins }
        $s
    }
    $nSave.Add_Click({
            $N = $script:Tcm.N
            try { $s = & $script:Tcm.NRead; Save-TcmSettings $script:Tcm.Paths $s; $script:Tcm.Settings = $s }
            catch { $N.Msg.Text = $_.Exception.Message; return }
            if ($N.Sec.Text) {
                if (-not (& $script:Tcm.Unlock)) { $N.Msg.Text = 'Einstellungen gespeichert, Secret NICHT (Tresor gesperrt).'; return }
                try { Set-TcmVaultSecret -Entry $script:TcmTailnetEntry -UserName $(if ($s.Tailnet.ClientId) { $s.Tailnet.ClientId } else { 'headscale' }) -Password (ConvertTo-TcmSecure $N.Sec.Text) }
                catch { $N.Msg.Text = $_.Exception.Message; return }
                $N.Sec.Text = ''
            }
            $N.Msg.Text = 'Gespeichert.'
        })
    $nTest.Add_Click({
            $N = $script:Tcm.N
            if (-not (& $script:Tcm.Unlock)) { return }
            $script:Tcm.Form.Cursor = 'WaitCursor'
            try {
                $cfg = Get-TcmTailnetConfig $script:Tcm.Settings
                $all = Get-TcmTailnetDevices $cfg (Get-TcmTailnetToken $cfg)
                $mine = @($all | Where-Object { Test-TcmTailnetTagged $_ $cfg })
                $N.Msg.Text = "OK: $($all.Count) Gerät(e) im Tailnet, davon $($mine.Count) mit $($cfg.Tags -join '/')$(if (@($mine | Where-Object { -not $_.Authorized }).Count) { ", $(@($mine | Where-Object { -not $_.Authorized }).Count) warten auf Freigabe" })."
                $w = $(if ($cfg.Headscale) { '' } else { Get-TcmTailnetScopeWarning $script:TcmTailnetScope })
                if ($w) { $N.Msg.Text += " ACHTUNG: $w"; [void][Windows.Forms.MessageBox]::Show($w, 'Tailnet: Rechte des OAuth-Clients', 'OK', 'Warning') }
                Write-TcmAudit 'Tailnet-Zugang getestet' $(if ($cfg.Headscale) { 'Headscale' } else { 'Tailscale' })
            } catch { $N.Msg.Text = $_.Exception.Message }
            finally { $script:Tcm.Form.Cursor = 'Default' }
        })
    $nPol.Add_Click({
            $s = & $script:Tcm.NRead
            try { $cfg = Get-TcmTailnetConfig $s } catch { $script:Tcm.N.Msg.Text = $_.Exception.Message; return }
            $f = New-Object Windows.Forms.Form; $f.Text = 'Tailnet-Regeln'; $f.Size = New-Object Drawing.Size(760, 640); $f.StartPosition = 'CenterParent'; $f.Font = $script:Tcm.Form.Font
            [void](New-TcmControl Label $f 12 12 110 20 'Zugriff für')
            $tA = New-TcmControl TextBox $f 122 9 380 24; $tA.Text = $(if ($s.Tailnet.Admins) { $s.Tailnet.Admins } elseif ($cfg.Headscale) { 'autogroup:member' } else { 'autogroup:admin' })
            $bGen = New-TcmControl Button $f 512 8 110 26 'Neu erzeugen'
            [void](New-TcmControl Label $f 122 36 610 34 'Wer per SSH auf die Thin Clients darf: autogroup:admin (Tailscale), autogroup:member, group:name oder Anmeldung (max@example.com). Mehrere mit Komma.')
            $tx = New-TcmControl TextBox $f 12 74 720 470; $tx.Multiline = $true; $tx.ScrollBars = 'Both'; $tx.WordWrap = $false; $tx.ReadOnly = $true; $tx.Font = New-Object Drawing.Font('Consolas', 9)
            $bCopy = New-TcmControl Button $f 12 556 200 30 'In die Zwischenablage'
            $bCon = New-TcmControl Button $f 218 556 220 30 'Admin-Konsole öffnen'; $bCon.Enabled = [bool]$cfg.PolicyConsole
            $lM = New-TcmControl Label $f 446 562 290 20 ''
            $gen = { try { $tx.Text = (New-TcmTailnetPolicy -Config $cfg -Admins $tA.Text) -replace "`r?`n", "`r`n"; $lM.Text = '' } catch { $lM.Text = $_.Exception.Message } }.GetNewClosure()
            & $gen
            $bGen.Add_Click($gen)
            $bCopy.Add_Click({ [Windows.Forms.Clipboard]::SetText($tx.Text); $lM.Text = 'Kopiert. In der Konsole den ganzen Inhalt ersetzen.' }.GetNewClosure())
            $bCon.Add_Click({ Start-Process $cfg.PolicyConsole }.GetNewClosure())
            [void]$f.ShowDialog($script:Tcm.Form)
            if ($tA.Text.Trim() -ne [string]$s.Tailnet.Admins) { $s.Tailnet.Admins = $tA.Text.Trim(); try { Save-TcmSettings $script:Tcm.Paths $s; $script:Tcm.Settings = $s } catch { } }
            $f.Dispose()
        })
    # ---------------- Start ----------------
    # Timer: Schluessel-Ordner beendeter Fenster loeschen; neuer Stick eingesteckt -> neue Reports anbieten
    $script:Tcm.CleanKeys = {
        param([switch]$All)
        foreach ($k in @($script:Tcm.KeyDirs)) {
            $done = $true; try { $done = $k.Proc.HasExited } catch { }
            if ($done -or ($All -and ((Get-Date) - $k.Since).TotalSeconds -gt 20)) { Remove-TcmKeyDir $k.Dir; $script:Tcm.KeyDirs.Remove($k) }
        }
    }
    $script:Tcm.Drives = ''
    $timer = New-Object Windows.Forms.Timer; $timer.Interval = 3000
    $timer.Add_Tick({
            & $script:Tcm.CleanKeys
            if ($script:TcBusy -or $script:Tcm.InTick -or [Windows.Forms.Form]::ActiveForm -ne $script:Tcm.Form) { return }
            # Netzlaufwerke auslassen: IsReady haengt bei nicht erreichbarem Server und friert sonst das Fenster ein
            $sig = (@([IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -ne 'Network' } | ForEach-Object { "$($_.Name)$($_.IsReady)" }) -join ',')
            if ($sig -eq $script:Tcm.Drives) { return }
            $first = -not $script:Tcm.Drives; $script:Tcm.Drives = $sig
            if ($first) { return }
            $script:Tcm.InTick = $true
            try { & $script:Tcm.LoadClients; & $script:Tcm.CheckNew } finally { $script:Tcm.InTick = $false }
        })
    $script:Tcm.Timer = $timer
    $form.Add_FormClosed({
            $script:Tcm.Timer.Stop()
            $until = (Get-Date).AddSeconds(20)
            while ($script:Tcm.KeyDirs.Count -and (Get-Date) -lt $until) { & $script:Tcm.CleanKeys -All; if ($script:Tcm.KeyDirs.Count) { Start-Sleep -Milliseconds 500 } }
            foreach ($k in @($script:Tcm.KeyDirs)) { Remove-TcmKeyDir $k.Dir }
            Close-TcmVault
        })
    $form.Add_FormClosing({
            param($s, $e)
            if ($script:TcBusy) { [void][Windows.Forms.MessageBox]::Show('Bitte warten, bis der Vorgang abgeschlossen ist.', 'Läuft noch', 'OK', 'Warning'); $e.Cancel = $true; return }
            if ($env:TC_MANAGER_AUTOCLOSE -or $script:Tcm.Restart -or -not $script:Tcm.Settings.SyncPath -or -not $script:Tcm.Settings.SyncAsk) { return }
            $a = [Windows.Forms.MessageBox]::Show("Vor dem Beenden mit dem zentralen Ordner abgleichen?`n$($script:Tcm.Settings.SyncPath)", 'Synchronisieren', 'YesNoCancel', 'Question')
            if ($a -eq 'Cancel') { $e.Cancel = $true; return }
            if ($a -eq 'Yes') { [void](& $script:Tcm.Sync) }
        })
    if ($env:TC_MANAGER_AUTOCLOSE) { $form.StartPosition = 'Manual'; $form.Location = New-Object Drawing.Point(-3000, -3000); $form.ShowInTaskbar = $false }
    $form.Add_Shown({
            & $script:Tcm.ConnList; & $script:Tcm.ConnShow (New-TcmConnection); & $script:Tcm.LoadClients; & $script:Tcm.VaultUi; & $script:Tcm.KFill
            if ($env:TC_MANAGER_AUTOCLOSE) {
                # Nur Tests/Doku: jeden Reiter als Bild speichern (TC_MANAGER_AUTOCLOSE=<ordner>), dann schliessen
                $f = $script:Tcm.Form
                for ($i = 0; $i -lt $script:Tcm.Tabs.TabPages.Count; $i++) {
                    $script:Tcm.Tabs.SelectedIndex = $i; [Windows.Forms.Application]::DoEvents()
                    if ($i -eq 2 -and $script:Tcm.Conns.Count) { $script:Tcm.LbC.SelectedIndex = 0; [Windows.Forms.Application]::DoEvents() }
                    if ($i -eq 1 -and $script:Tcm.Lv.Items.Count) { $script:Tcm.Lv.Items[0].Selected = $true; [Windows.Forms.Application]::DoEvents() }
                    $bmp = New-Object Drawing.Bitmap($f.Width, $f.Height)
                    $f.DrawToBitmap($bmp, (New-Object Drawing.Rectangle(0, 0, $f.Width, $f.Height)))
                    $bmp.Save((Join-Path $env:TC_MANAGER_AUTOCLOSE ("tab{0}.png" -f $i)), [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
                }
                $f.Close(); return
            }
            if (Test-Path -LiteralPath (Get-TcmVaultPath $script:Tcm.Paths)) { [void](& $script:Tcm.Unlock) }
            & $script:Tcm.Fill
            $script:Tcm.InTick = $true; try { & $script:Tcm.CheckNew } finally { $script:Tcm.InTick = $false }
            $script:Tcm.Timer.Start()
            if ($script:Tcm.Settings.CheckUpdatesOnStart -and -not $env:TC_MANAGER_NO_UPDATECHECK) {
                $script:Tcm.Status.Text = 'Suche nach neuer Version ...'; $script:Tcm.Form.Refresh()
                try { $u = Find-TcmUpdate -Settings $script:Tcm.Settings -TimeoutSec 5 } catch { $u = $null }
                $script:Tcm.Status.Text = ''
                if ($u) { & $script:Tcm.OfferUpdate $u }
            }
            if ($script:Tcm.Settings.SyncPath -and $script:Tcm.Settings.SyncAsk -and -not $script:Tcm.Restart) {
                if ([Windows.Forms.MessageBox]::Show("Jetzt mit dem zentralen Ordner abgleichen?`n$($script:Tcm.Settings.SyncPath)", 'Synchronisieren', 'YesNo', 'Question') -eq 'Yes') { [void](& $script:Tcm.Sync) }
            }
        })
    $script:Tcm.Restart = $false
    [void]$form.ShowDialog()
    $form.Dispose()
    return $script:Tcm.Restart
}

# =============================================================================
#  Einstieg
# =============================================================================
$script:TcmPaths = Get-TcmPaths -Root $script:TcmArgs.Root
if ($script:TcmArgs.Library) { return }
foreach ($d in $script:TcmPaths.Data, $script:TcmPaths.Logs) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
$script:TcLogDir = $script:TcmPaths.Logs
# Nachgeladene Werkzeuge (VNC-Viewer der Fernwartung, ISO-Cache) in tools\ - gilt auch fuer die Fenster der Aktionen
if ($script:TcmPaths.Portable) { $env:TC_VNC_VIEWER_DIR = $script:TcmPaths.Tools; $script:TcCacheDir = $script:TcmPaths.Tools }
$script:TcLogFile = Join-Path $script:TcLogDir ('manager-{0}.log' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
Write-TcLog "ThinClientManager v$(Get-TcVersion) gestartet ($($script:TcmPaths.Root))."
Clear-TcmStaleTemp
try {
    $restart = Show-TcmMain -Paths $script:TcmPaths
} catch {
    Write-TcLog "ABBRUCH: $($_.Exception.Message)" 'ERROR'
    Add-Type -AssemblyName System.Windows.Forms
    [void][Windows.Forms.MessageBox]::Show("Unerwarteter Fehler: $($_.Exception.Message)`n`nLog: $($script:TcLogFile)", 'ThinClientManager', 'OK', 'Error')
    exit 1
}
if ($restart) {
    $self = Join-Path (Join-Path $script:TcmPaths.Root 'app') 'ThinClientManager.ps1'
    Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$self`""
}
exit 0
