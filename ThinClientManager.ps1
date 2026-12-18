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
      ThinClientManager\data\          lokale Daten (Verbindungen, Logs; ab v0.6.0 Inventar und Tresor)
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
    if (Test-Path -LiteralPath $Path) { [IO.File]::Replace($tmp, $Path, $null) } else { [IO.File]::Move($tmp, $Path) }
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
    $o = [pscustomobject]@{ SyncPath = ''; CheckUpdatesOnStart = $true }
    if ($s) {
        if ($s.PSObject.Properties['SyncPath']) { $o.SyncPath = [string]$s.SyncPath }
        if ($s.PSObject.Properties['CheckUpdatesOnStart']) { $o.CheckUpdatesOnStart = [bool]$s.CheckUpdatesOnStart }
    }
    return $o
}

function Save-TcmSettings {
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)]$Settings)
    if ($Settings.SyncPath -and $Settings.SyncPath -notmatch '^(\\\\[^\\]+\\[^\\]+|[A-Za-z]:\\)') { throw 'Zentraler Ordner: bitte einen vollstaendigen Pfad angeben (z. B. \\server\freigabe\thinclients).' }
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
       dieselben Cisco-Einstellungen haben. Passwoerter sind leer (werden im Fenster eingegeben). #>
    param([Parameter(Mandatory)]$Paths, [Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Connections, [string]$RdpClient = 'freerdp')
    $Connections = @($Connections)
    if ($Connections.Count -eq 0) { throw 'Bitte mindestens eine Verbindung waehlen.' }
    if ($Connections.Count -gt 9) { throw 'Hoechstens 9 Verbindungen pro Stick.' }
    $cis = @($Connections | Where-Object { $_.CiscoEnabled })
    $keys = @($cis | ForEach-Object { '{0}|{1}|{2}' -f $_.VpnAddress, $_.CiscoPackage, $_.CiscoProfile } | Sort-Object -Unique)
    if ($keys.Count -gt 1) { throw 'Die gewaehlten Verbindungen haben unterschiedliche Cisco-Einstellungen. Auf einem Thin Client gibt es nur eine VPN-Einstellung.' }
    $mk = {
        param($c)
        [pscustomobject]@{ RdpName = $c.Name; RdpServer = $c.Server; RdpDomain = $c.Domain; RdpLogin = $c.Login; RdpUser = $c.User
            RdpPassword = ''; RdpPasswordB64 = ''; RdpCertIgnore = [bool]$c.CertIgnore }
    }
    $main = & $mk $Connections[0]
    $extra = @($Connections | Select-Object -Skip 1 | ForEach-Object { & $mk $_ })
    $ci = $(if ($cis.Count) { $cis[0] } else { $null })
    $cfg = [pscustomobject]@{
        RdpName = $main.RdpName; RdpExtra = $extra; DiskNumber = $null; DiskSizeBytes = $null
        RdpServer = $main.RdpServer; RdpDomain = $main.RdpDomain; RdpClient = $RdpClient
        RdpLogin = $main.RdpLogin; RdpUser = $main.RdpUser; RdpPassword = ''; RdpPasswordB64 = ''; RdpCertIgnore = $main.RdpCertIgnore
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
                if ($auto.Count) {
                    $msg = ("Für diese Verbindung(en) ist AUTOMATISCHE ANMELDUNG gewählt:`n  " + (($auto | ForEach-Object { $_.Name }) -join "`n  ") + "`n`n" +
                        "Im nächsten Fenster wird dafür das Windows-Passwort abgefragt. Es wird gespeichert:`n" +
                        "- auf dem Stick (lesbar, nur Base64) und`n- auf jedem damit installierten Thin Client.`n`n" +
                        "Wer den Stick oder ein Gerät mitnimmt, kann sich damit am Firmen-PC anmelden.`n`nTrotzdem weiter?")
                    if ([Windows.Forms.MessageBox]::Show($msg, 'Achtung: Passwort kommt auf den Stick', 'YesNo', 'Warning', 'Button2') -ne 'Yes') { return }
                }
                try { $preset = ConvertTo-TcmPreset -Paths $script:Tcm.Paths -Connections $sel }
                catch { [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Neuer Stick', 'OK', 'Warning'); return }
                Show-TcGui -Preset $preset
            }
            & $script:TcMg.load
        })

    # ---------------- Reiter Thin Clients ----------------
    [void](New-TcmControl Label $tClients 20 12 790 34 'Geräte aus den Reports der angeschlossenen Sticks. Nichts wird im Hintergrund abgefragt: Erreichbarkeit und Aktionen nur auf Knopfdruck.')
    $lv = New-TcmControl ListView $tClients 20 50 790 420
    $lv.View = 'Details'; $lv.FullRowSelect = $true; $lv.MultiSelect = $false; $lv.HideSelection = $false
    foreach ($col in @(@('Gerät', 200), @('Installation', 120), @('IP (Report)', 110), @('Version', 60), @('Datum', 110), @('Erreichbar', 80), @('Stick', 50))) { [void]$lv.Columns.Add($col[0], $col[1]) }
    $script:Tcm.Lv = $lv
    $tbSearch = New-TcmControl TextBox $tClients 80 480 200 24
    [void](New-TcmControl Label $tClients 20 483 60 20 'Suche:')
    $bReload = New-TcmControl Button $tClients 290 478 140 28 'Liste neu laden'
    $bReach = New-TcmControl Button $tClients 440 478 170 28 'Erreichbarkeit prüfen'
    $acts = @(@('connect', 'SSH als admin'), @('update', 'Updates'), @('readonly', 'Nur-Lesen-Modus'), @('rdp', 'RDP-Einstellungen'), @('screen', 'Bildschirm (Fernwartung)'))
    $x = 20; $script:Tcm.ActBtns = @()
    foreach ($a in $acts) {
        $b = New-TcmControl Button $tClients $x 516 150 30 $a[1]; $b.Tag = $a[0]; $x += 156
        $script:Tcm.ActBtns += $b
    }
    $bReport = New-TcmControl Button $tClients 20 552 150 30 'Report öffnen'
    $tbDetail = New-TcmControl TextBox $tClients 20 590 790 150
    $tbDetail.Multiline = $true; $tbDetail.ReadOnly = $true; $tbDetail.ScrollBars = 'Vertical'; $tbDetail.Font = New-Object Drawing.Font('Consolas', 8.5)
    $script:Tcm.Detail = $tbDetail; $script:Tcm.Search = $tbSearch
    $script:Tcm.Fill = {
        $lv = $script:Tcm.Lv; $q = $script:Tcm.Search.Text.Trim()
        $lv.BeginUpdate(); $lv.Items.Clear()
        foreach ($c in $script:Tcm.Clients) {
            if ($q -and ("$($c.Id) $($c.Ip) $($c.Model)" -notlike "*$q*")) { continue }
            $st = @{ ok = 'erfolgreich'; warnung = 'mit Warnungen'; fehler = 'FEHLGESCHLAGEN'; abgebrochen = 'abgebrochen' }[$c.State]
            if (-not $st) { $st = 'unbekannt' }
            $reach = ''
            if ($c.PSObject.Properties['Reach']) { $reach = $c.Reach }
            $it = New-Object Windows.Forms.ListViewItem($c.Id)
            foreach ($v in $st, $c.Ip, $c.Version, $c.Date, $reach, $c.Stick) { [void]$it.SubItems.Add([string]$v) }
            $it.Tag = $c; [void]$lv.Items.Add($it)
        }
        $lv.EndUpdate()
        $script:Tcm.Status.Text = "$($lv.Items.Count) Gerät(e)"
    }
    $script:Tcm.LoadClients = {
        $script:Tcm.Form.Cursor = 'WaitCursor'
        try { $script:Tcm.Clients = Get-TcmClients } finally { $script:Tcm.Form.Cursor = 'Default' }
        & $script:Tcm.Fill
        if (-not $script:Tcm.Clients.Count) { $script:Tcm.Detail.Text = 'Kein Stick mit Reports angeschlossen. Stick einstecken und "Liste neu laden".' }
    }
    $script:Tcm.Cur = { if ($script:Tcm.Lv.SelectedItems.Count) { $script:Tcm.Lv.SelectedItems[0].Tag } else { $null } }
    $lv.Add_SelectedIndexChanged({
            $c = & $script:Tcm.Cur
            if (-not $c) { return }
            $t = @("Gerät:        $($c.Id)", "Installation: $($c.StateText)", "Report vom:   $($c.Date)", "IP (Report):  $($c.Ip)", "Modell:       $($c.Model)",
                "Builder:      v$($c.Version)", "Nur-Lesen:    $(if ($c.ReadOnly) { 'EIN' } else { 'aus' })", "SSH-Schlüssel: $(if ($c.Login) { 'vorhanden' } else { 'FEHLT - keine Verbindung möglich' })",
                "Fehler-Log:   $(if ($c.HasErrorLog) { 'ja (logs\FEHLER.txt)' } else { 'nein' })", "Ordner:       $($c.Path)")
            $script:Tcm.Detail.Text = $t -join "`r`n"
        })
    $tbSearch.Add_TextChanged({ & $script:Tcm.Fill })
    $bReload.Add_Click({ & $script:Tcm.LoadClients })
    $bReach.Add_Click({
            if (-not $script:Tcm.Clients.Count) { return }
            $script:Tcm.Form.Cursor = 'WaitCursor'
            try { $r = Test-TcReach -Clients $script:Tcm.Clients } finally { $script:Tcm.Form.Cursor = 'Default' }
            $now = Get-Date -Format 'HH:mm'
            foreach ($c in $script:Tcm.Clients) { $c | Add-Member -NotePropertyName Reach -NotePropertyValue $(if ($r[$c.Id].ok) { "ja ($now)" } else { "nein ($now)" }) -Force }
            & $script:Tcm.Fill
        })
    $bReport.Add_Click({
            $c = & $script:Tcm.Cur; if (-not $c) { return }
            $f = Join-Path $c.Path 'report.txt'
            if (Test-Path -LiteralPath $f) { Start-Process -FilePath 'notepad.exe' -ArgumentList "`"$f`"" } else { Start-Process -FilePath $c.Path }
        })
    foreach ($b in $script:Tcm.ActBtns) {
        $b.Add_Click({
                param($sender)
                $c = & $script:Tcm.Cur
                if (-not $c) { [void][Windows.Forms.MessageBox]::Show('Bitte zuerst ein Gerät in der Liste wählen.', 'Thin Clients', 'OK', 'Information'); return }
                if (-not $c.Login) { [void][Windows.Forms.MessageBox]::Show("Für $($c.Id) liegt kein SSH-Schlüssel im Report-Ordner.", 'Thin Clients', 'OK', 'Warning'); return }
                $script:Tcm.Form.Cursor = 'WaitCursor'
                try { $r = (Test-TcReach -Clients @($c))[$c.Id] } finally { $script:Tcm.Form.Cursor = 'Default' }
                if (-not $r.ok) {
                    [void][Windows.Forms.MessageBox]::Show(("$($c.Id) ist gerade nicht erreichbar (SSH, kurz geprüft unter $(if ($c.Ip) { $c.Ip + ' und ' })dem Gerätenamen).`n`n" +
                            "Ist das Gerät an und im selben Netz? Aus einem anderen Netz (z. B. VPN) geht es oft nicht.`n`nLetzter bekannter Stand: Report vom $($c.Date)."), 'Nicht erreichbar', 'OK', 'Information')
                    return
                }
                Start-TcRunner -Action $sender.Tag -Client $c -Address $r.addr
            })
    }

    # ---------------- Reiter Verbindungen ----------------
    [void](New-TcmControl Label $tConns 20 12 790 34 'RDP-Verbindungen für neue Sticks. Gespeichert in data\connections.json - OHNE Passwörter (bei automatischer Anmeldung wird das Passwort erst beim Stick-Bau abgefragt).')
    $lbC = New-TcmControl ListBox $tConns 20 52 250 520
    $script:Tcm.LbC = $lbC
    $y = 52; $lx = 290; $fx = 420; $fw = 390
    $mkRow = { param($label, $type, $h) [void](New-TcmControl Label $tConns $lx ($script:Tcm.Y + 3) 125 20 $label); $c = New-TcmControl $type $tConns $fx $script:Tcm.Y $fw $h; $script:Tcm.Y += $h + 8; $c }
    $script:Tcm.Y = $y
    $cName = & $mkRow 'Name' TextBox 24; $cServer = & $mkRow 'RDP-Server' TextBox 24; $cDom = & $mkRow 'Windows-Domäne' TextBox 24
    $cLogin = & $mkRow 'Anmeldung' ComboBox 24; $cLogin.DropDownStyle = 'DropDownList'; [void]$cLogin.Items.AddRange($script:TcmLoginText)
    $cUser = & $mkRow 'Benutzername' TextBox 24
    $cCert = New-TcmControl CheckBox $tConns $fx $script:Tcm.Y $fw 24 'Zertifikat des Servers nicht prüfen (unsicher)'; $script:Tcm.Y += 34
    $cCisco = New-TcmControl CheckBox $tConns $fx $script:Tcm.Y $fw 24 'Vorher Cisco Secure Client VPN verbinden'; $script:Tcm.Y += 32
    $cVpn = & $mkRow 'VPN-Adresse' TextBox 24
    $cPkg = & $mkRow 'Cisco-Paket' TextBox 24; $cProf = & $mkRow 'VPN-Profil (.xml)' TextBox 24
    $bPkg = New-TcmControl Button $tConns $fx $script:Tcm.Y 190 26 'Paket wählen ...'; $bProf = New-TcmControl Button $tConns ($fx + 200) $script:Tcm.Y 190 26 'Profil wählen ...'; $script:Tcm.Y += 40
    $cMsg = New-TcmControl Label $tConns $lx $script:Tcm.Y 520 80 ''; $cMsg.ForeColor = [Drawing.Color]::DarkRed
    $by = 580
    $bCNew = New-TcmControl Button $tConns 20 $by 120 30 'Neu'; $bCDel = New-TcmControl Button $tConns 150 $by 120 30 'Löschen'
    $bCSave = New-TcmControl Button $tConns 290 $by 160 30 'Speichern'; $bCImp = New-TcmControl Button $tConns 460 $by 220 30 'Vom Stick übernehmen ...'
    $script:Tcm.C = @{ Name = $cName; Server = $cServer; Domain = $cDom; Login = $cLogin; User = $cUser; Cert = $cCert; Cisco = $cCisco; Vpn = $cVpn; Pkg = $cPkg; Prof = $cProf; Msg = $cMsg; BPkg = $bPkg; BProf = $bProf }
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
        foreach ($k in 'Vpn', 'Pkg', 'Prof', 'BPkg', 'BProf') { $U[$k].Enabled = $U.Cisco.Checked }
    }
    $script:Tcm.ConnShow = {
        param($c)
        $U = $script:Tcm.C
        $U.Name.Text = $c.Name; $U.Server.Text = $c.Server; $U.Domain.Text = $c.Domain
        $i = [Array]::IndexOf($script:TcmLoginKey, $c.Login); $U.Login.SelectedIndex = $(if ($i -ge 0) { $i } else { 1 })
        $U.User.Text = $c.User; $script:Tcm.Quiet = $true; $U.Cert.Checked = [bool]$c.CertIgnore; $script:Tcm.Quiet = $false
        $U.Cisco.Checked = [bool]$c.CiscoEnabled; $U.Vpn.Text = $c.VpnAddress; $U.Pkg.Text = $c.CiscoPackage; $U.Prof.Text = $c.CiscoProfile
        $U.Msg.Text = ''; & $script:Tcm.ConnToggle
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
                [void][Windows.Forms.MessageBox]::Show(("Automatische Anmeldung: Beim Stick-Bau wird das Windows-Passwort abgefragt und gespeichert - auf dem Stick (lesbar) und auf jedem installierten Thin Client.`n`n" +
                        "Hier im ThinClientManager wird es NICHT gespeichert."), 'Achtung: automatische Anmeldung', 'OK', 'Warning')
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
    [void](New-TcmControl Label $tBak 20 16 790 40 'Sicherung eines Sticks: verschlüsselte .tcbak-Datei mit Einstellungen, Reports (inkl. SSH-Schlüsseln) und Cisco-Dateien. Gleiche Funktion wie im Reiter "Sticks".')
    $bB1 = New-TcmControl Button $tBak 20 64 240 30 'Stick sichern ...'
    $bB2 = New-TcmControl Button $tBak 20 102 240 30 'Sicherung auf Stick zurückspielen ...'
    [void](New-TcmControl Label $tBak 272 70 540 20 'Stick im Reiter "Sticks" auswählen.')
    [void](New-TcmControl Label $tBak 272 108 540 20 'Neuer Stick aus einer Sicherung: "Neuen Stick bauen" > "Aus Sicherung ...".')
    [void](New-TcmControl Label $tBak 20 152 790 40 'Die Daten des ThinClientManager (Verbindungen; später Inventar und Tresor) liegen im Ordner data. Eine eigene Sicherung dafür kommt mit v0.7.0; bis dahin den Ordner data mitsichern.')
    $bB3 = New-TcmControl Button $tBak 20 196 240 30 'Ordner data öffnen'
    $bB1.Add_Click({ $script:Tcm.Tabs.SelectedIndex = 0; $script:TcMg.bBak.PerformClick() })
    $bB2.Add_Click({ $script:Tcm.Tabs.SelectedIndex = 0; $script:TcMg.bRes.PerformClick() })
    $bB3.Add_Click({ New-Item -ItemType Directory -Path $script:Tcm.Paths.Data -Force | Out-Null; Start-Process -FilePath $script:Tcm.Paths.Data })

    # ---------------- Reiter Einstellungen ----------------
    [void](New-TcmControl Label $tSet 20 18 160 20 'Zentraler Ordner')
    $sSync = New-TcmControl TextBox $tSet 180 15 470 24; $sSync.Text = $script:Tcm.Settings.SyncPath
    $sBrowse = New-TcmControl Button $tSet 660 14 150 26 'Durchsuchen ...'
    [void](New-TcmControl Label $tSet 180 44 630 34 'Netzlaufwerk für alle Mitarbeiter, z. B. \\server\freigabe\thinclients. Liegt dort ThinClientManager\app in neuerer Version, bietet das Tool die Aktualisierung an. (Abgleich der Daten folgt mit v0.7.0.)')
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
            $s = [pscustomobject]@{ SyncPath = $script:Tcm.S.Sync.Text.Trim(); CheckUpdatesOnStart = $script:Tcm.S.Check.Checked }
            if ($s.SyncPath) { $s.SyncPath = ConvertTo-TcUncPath $s.SyncPath }
            try { Save-TcmSettings $script:Tcm.Paths $s; $script:Tcm.Settings = $s; $script:Tcm.S.Msg.Text = 'Gespeichert.' }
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

    # ---------------- Start ----------------
    $form.Add_FormClosing({ param($s, $e) if ($script:TcBusy) { [void][Windows.Forms.MessageBox]::Show('Bitte warten, bis der Vorgang abgeschlossen ist.', 'Läuft noch', 'OK', 'Warning'); $e.Cancel = $true } })
    if ($env:TC_MANAGER_AUTOCLOSE) { $form.StartPosition = 'Manual'; $form.Location = New-Object Drawing.Point(-3000, -3000); $form.ShowInTaskbar = $false }
    $form.Add_Shown({
            & $script:Tcm.ConnList; & $script:Tcm.ConnShow (New-TcmConnection); & $script:Tcm.LoadClients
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
            if ($script:Tcm.Settings.CheckUpdatesOnStart -and -not $env:TC_MANAGER_NO_UPDATECHECK) {
                $script:Tcm.Status.Text = 'Suche nach neuer Version ...'; $script:Tcm.Form.Refresh()
                try { $u = Find-TcmUpdate -Settings $script:Tcm.Settings -TimeoutSec 5 } catch { $u = $null }
                $script:Tcm.Status.Text = ''
                if ($u) { & $script:Tcm.OfferUpdate $u }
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
