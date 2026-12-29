<#
.SYNOPSIS
    Misst die zeitkritischen Wege des ThinClientManager mit erzeugten Beispieldaten (kein Stick, kein Netz noetig).
    Kein Bestanden/Durchgefallen: Zeiten haengen vom Rechner ab. Zum Vergleich zweier Fassungen:
      powershell -NoProfile -ExecutionPolicy Bypass -File tests\Bench-Manager.ps1 -Repo <alter Stand>
      powershell -NoProfile -ExecutionPolicy Bypass -File tests\Bench-Manager.ps1
    -Vault misst zusaetzlich den Tresor (braucht das von Test-Manager.ps1 geladene KeePassXC).
#>
param([string]$Repo = (Split-Path -Parent $PSScriptRoot), [int]$Devices = 200, [int]$Runs = 5, [switch]$Vault)
$ErrorActionPreference = 'Stop'
$benchArgs = @{ Repo = $Repo; Devices = $Devices; Runs = $Runs; Vault = [bool]$Vault }   # Dot-Sourcing ueberschreibt Parameter
$work = Join-Path $env:TEMP ('tc-bench-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $work | Out-Null
. (Join-Path $benchArgs.Repo 'ThinClientManager.ps1') -Library -Root (Join-Path $work 'dev')
$P = $script:TcmPaths; $script:TcLogFile = $null
$script:TcSync = [hashtable]::Synchronized(@{ Log = (New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]') })   # Log nicht auf die Konsole

function Measure-Median([string]$Name, [scriptblock]$Code, [int]$N = $benchArgs.Runs, [scriptblock]$Before = { }) {
    $t = @(for ($i = 0; $i -lt $N; $i++) { . $Before; $w = [Diagnostics.Stopwatch]::StartNew(); [void](. $Code); $w.Elapsed.TotalMilliseconds })
    '{0,-62} {1,9:N1} ms' -f $Name, (@($t | Sort-Object)[[int][Math]::Floor($N / 2)])
}

try {
    $n = $benchArgs.Devices; $stick = Join-Path $work 'stick'
    foreach ($i in 1..$n) {
        $name = 'tc-bench-{0:d4}' -f $i
        $rep = @('=== REPORT ===', 'Datum             : 2026-12-01 10:00:00 CET', "Hostname          : $name", 'IP-Adresse (LAN)  : 192.0.2.50', ('MAC-Adresse       : aa:bb:cc:dd:{0:x2}:{1:x2} (enp1s0)' -f [int][Math]::Floor($i / 256), ($i % 256)),
            'Hersteller        : Beispiel', 'Modell            : TC 1', 'SSH-Host-Key      : 256 SHA256:abc root (ED25519)', 'Nur-Lesen-Modus   : aus', 'Stick-Build       : 1 vom 2026-12-01 (Builder v0.8.0)') -join "`r`n"
        foreach ($d in (Join-Path $stick "reports\$name"), (Join-Path $P.Data "clients\$name")) {
            New-Item -ItemType Directory -Path $d -Force | Out-Null
            [IO.File]::WriteAllText("$d\report.txt", $rep); [IO.File]::WriteAllText("$d\status.txt", 'ERFOLGREICH'); [IO.File]::WriteAllText("$d\known_hosts", 'x')
        }
        $inf = ConvertFrom-TcmReport $rep
        Save-TcmInventory $P ([pscustomobject]@{ Format = 1; Hostname = $name; Ip = $inf.Ip; Mac = $inf.Mac; Nic = 'enp1s0'; Hardware = $inf.Hardware; InstalledAt = $inf.InstalledAt; KeyInVault = $true; Status = $null; LastCheck = $null })
    }
    "Stand: $($benchArgs.Repo), $n Geraete, Median aus $($benchArgs.Runs), PowerShell $($PSVersionTable.PSVersion)"
    $sticks = @([pscustomobject]@{ DataRoot = $stick })
    Measure-Median 'Inventar laden (Get-TcmInventory)' { Get-TcmInventory $P }
    Measure-Median 'Reports auf dem Stick lesen (Get-TcmClients)' { Get-TcmClients -Sticks $sticks }
    Measure-Median 'Neue Reports suchen (Find-TcmNewReports)' { Find-TcmNewReports -Paths $P -Sticks $sticks }
    Measure-Median 'Sticks suchen (Get-TcSticks)' { Get-TcSticks }
    $files = Get-TcmSyncFiles $P.Data
    Measure-Median "Pruefsummen ($($files.Count) Dateien, Get-TcmFileHash)" { foreach ($f in $files.Values) { Get-TcmFileHash $f } }
    $z = Join-Path $work 'zentral'; New-Item -ItemType Directory -Path $z | Out-Null
    Measure-Median 'Abgleich, erster (alles hochladen)' { Invoke-TcmSync -Paths $P -SyncPath $z } 1
    Measure-Median 'Abgleich, nichts geaendert' { Invoke-TcmSync -Paths $P -SyncPath $z }
    Measure-Median 'Erreichbarkeit: 1 Geraet aus (Test-TcReach)' { Test-TcReach -Clients @([pscustomobject]@{ Id = 'tc-gibt-es-nicht-x9'; Ip = '192.0.2.1'; TailnetIp = '192.0.2.2' }) } 3
    Measure-Median 'Erreichbarkeit: 50 Geraete aus' { Test-TcReach -Clients @(1..50 | ForEach-Object { [pscustomobject]@{ Id = "tc-gibt-es-nicht-$_"; Ip = "192.0.2.$_"; TailnetIp = "198.51.100.$_" } }) } 1
    $l = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $l.Start()
    try { Measure-Median 'Erreichbarkeit: 1 Geraet an' { Test-TcReach -Clients @([pscustomobject]@{ Id = 'tc-gibt-es-nicht-x9'; Ip = '127.0.0.1'; TailnetIp = '' }) -SshPort $l.LocalEndpoint.Port } } finally { $l.Stop() }
    Measure-Median 'Netzlaufwerk weg: Zeitlimit 1 s (Test-TcmPathReachable)' { Test-TcmPathReachable '\\192.0.2.1\weg' 1 } 1
    if ($benchArgs.Vault) {
        $tools = Join-Path $env:LOCALAPPDATA 'xubuntu-thinclient-builder\test-tools'
        New-TcmVault -Paths $P -Password (ConvertTo-TcmSecure ([guid]::NewGuid().ToString())) -Cli (Get-TcmTool -Name KeePassXC -ToolsDir $tools)
        $kd = Join-Path $work 'k'; New-Item -ItemType Directory -Path $kd | Out-Null
        [IO.File]::WriteAllText("$kd\key", ('x' * 400)); [IO.File]::WriteAllText("$kd\kh", 'known')
        Set-TcmVaultSecret -Entry 'ThinClients/tc-a' -UserName 'admin'
        foreach ($a in @('admin_ed25519', "$kd\key"), @('known_hosts', "$kd\kh")) { [void](Invoke-TcmVault -Command 'attachment-import' -Rest @('ThinClients/tc-a', $a[0], $a[1])) }
        Measure-Median 'Tresor: ein Aufruf (show)' { Test-TcmVaultEntry 'ThinClients/tc-a' }
        Measure-Median 'Tresor: Schluessel fuer eine Verbindung (New-TcmKeyDir)' { $script:bd = New-TcmKeyDir 'tc-a'; Remove-TcmKeyDir $script:bd }
        Measure-Median 'Tresor: neuen Eintrag anlegen (Set-TcmVaultSecret)' { Set-TcmVaultSecret -Entry "ThinClients/$([guid]::NewGuid())" -UserName 'admin' -Notes 'x' }
    }
} finally { if (Get-Command Close-TcmVault -ErrorAction SilentlyContinue) { Close-TcmVault }; Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue }
