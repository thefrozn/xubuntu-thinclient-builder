#Requires -Version 5.1
<#
.SYNOPSIS
    Erstellt einen USB-Stick, der Thin Clients vollautomatisch mit Xubuntu LTS installiert
    (Kiosk: optional Cisco Secure Client VPN -> RDP).

.DESCRIPTION
    - Ermittelt die neueste Xubuntu-LTS-Version, laedt das ISO, prueft es per SHA256SUMS (Cache).
    - Richtet den Stick fuer UEFI (mit/ohne Secure Boot) UND Legacy-BIOS ein (MBR, 2x FAT32:
      TCBOOT aktiv + TCDATA). BIOS-Start: GNU GRUB 2.12 (offizielles Windows-Paket von ftp.gnu.org,
      SHA256 fest hinterlegt) in MBR und Luecke vor Partition 1; beide Wege lesen dieselbe grub.cfg.
    - Legt Autoinstall-Konfiguration, Skripte, /reports und (nur wenn gewaehlt) Cisco-Paket/Profil an.
    - Passwoerter werden ausschliesslich als SHA-512-crypt-Hash abgelegt.
    Sonst nur Windows-Bordmittel (Storage-Cmdlets, Mount-DiskImage, robocopy, diskpart, WinForms).

    !!! Der fertige Stick LOESCHT JEDEN RECHNER, von dem er bootet, ohne Rueckfrage. !!!

.PARAMETER NoGui
    Ohne Fenster bauen; Werte kommen aus -ConfigFile (JSON). Fuer Tests/Automatisierung.
.PARAMETER ConfigFile
    JSON mit DiskNumber, RdpServer, RdpDomain, RdpClient (freerdp|remmina),
    RdpLogin (manual|remember|fixed|auto; Standard remember, mit Remmina manual), RdpUser (bei
    fixed/auto), RdpPassword (nur auto - Klartext in der JSON-Datei!), RdpCertIgnore (true/false,
    Standard false: Server-Zertifikat NICHT pruefen - unsicher, nur im geschuetzten Netz),
    AdminPassword|AdminPasswordHash, UserPassword|UserPasswordHash, ProtectInstalled (true/false),
    LockTerminal (true/false, Standard true), ReadOnlyMode (true/false, Standard false),
    InstallUpdates (true/false, Standard false: Updates erst nach der Installation), CiscoEnabled (true/false, Standard false) und nur bei CiscoEnabled=true:
    VpnAddress, CiscoPackage, CiscoProfile.
    Mehrere RDP-Verbindungen (ab v0.4.1, Auswahlliste am Thin Client): RdpName (Name von Verbindung 1)
    und RdpExtra = Liste mit bis zu 8 weiteren Verbindungen, je RdpName, RdpServer, RdpDomain, RdpLogin,
    RdpUser, RdpPassword (nur auto), RdpCertIgnore. RdpClient gilt fuer alle.
    Fernwartung (ab v0.4.3): VncEnabled (true/false, Standard true: Bildschirm ueber die Uebersichtsseite
    per VNC, nur ueber SSH) und VncConsent (true/false, Standard true: Benutzer muss jedes Mal zustimmen).
    Rueckfrage vor dem Loeschen (ab v0.4.5): WipeConfirm (true/false, Standard true: ist die Zielplatte
    nicht leer, muss am Geraet ein Zufallscode eingetippt werden; nicht bei "NEU INSTALLIEREN" im Startmenue).
    Fernzugang (ab v0.8.0): TailscaleEnabled (true/false, Standard false), TailscaleServer (leer = tailscale.com,
    sonst https://... eines Headscale-Servers), TailscaleTags (Standard tag:thinclient, mehrere mit Komma) und
    TailscaleAuthKey (Klartext - liegt danach lesbar auf dem Stick!).
.PARAMETER VhdxPath
    Statt eines USB-Sticks eine virtuelle Platte (VHDX) erzeugen und beschreiben, z. B. fuer
    einen Hyper-V-Test. Es wird KEIN physischer Datentraeger angefasst.
.PARAMETER VhdxSizeGB
    Groesse der VHDX (Standard 16).
.PARAMETER SelfTest
    Prueft nur die SHA-512-crypt-Implementierung gegen offizielle Testvektoren.
.PARAMETER Manage
    Fenster "Stick verwalten": Einstellungen aendern, Updates, Sichern, Wiederherstellen, Neu bauen.
    Mit -DataRoot (z. B. E:\) wird dieser Stick vorgewaehlt. Startet Stick-verwalten.cmd auf dem Stick.
.PARAMETER ApplyTo
    Ohne Fenster: den vorhandenen Stick (Laufwerk der Partition TCDATA) mit DIESER Version und seinen
    eigenen Einstellungen neu schreiben. Schnittstelle fuer die Aktualisierung aus aelteren Versionen -
    muss in kuenftigen Versionen erhalten bleiben. Braucht Adminrechte (fordert sie nicht selbst an).

.EXAMPLE
    .\Build-ThinClientStick.ps1
.EXAMPLE
    .\Build-ThinClientStick.ps1 -VhdxPath C:\VMs\tc-stick.vhdx
#>
[CmdletBinding()]
param(
    [switch]$NoGui,
    [string]$ConfigFile,
    [string]$VhdxPath,
    [ValidateRange(8, 64)][int]$VhdxSizeGB = 16,
    [switch]$SelfTest,
    [switch]$Manage,
    [string]$DataRoot,
    [string]$ApplyTo,
    [switch]$Library,     # nur Funktionen laden (ThinClientManager, Tests): . .\Build-ThinClientStick.ps1 -Library
    [string]$Worker       # intern: erhoehter Hilfsprozess, fuehrt EINEN Auftrag aus <ordner>\job.xml aus
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
# Windows PowerShell 5.1 bietet je nach System kein TLS 1.2 an - cdimage.ubuntu.com verlangt es.
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
function Get-TcPortableRoot {
    <# Wurzel des portablen ThinClientManager (Ordner ueber app\ mit Start.cmd) oder $null. #>
    param([string]$AppDir)
    if (-not $AppDir -or (Split-Path -Leaf $AppDir) -ne 'app') { return $null }
    $r = Split-Path -Parent $AppDir
    if ($r -and (Test-Path -LiteralPath (Join-Path $r 'Start.cmd') -PathType Leaf)) { return $r }
    return $null
}
$script:TcRoot = $PSScriptRoot
$script:TcCacheDir = Join-Path $env:LOCALAPPDATA 'xubuntu-thinclient-builder\cache'
$script:TcLogDir = Join-Path $env:LOCALAPPDATA 'xubuntu-thinclient-builder\logs'
# Portabel (ab v0.5.0): liegt das Skript in ThinClientManager\app\ (daneben Start.cmd), kommen Downloads
# nach ThinClientManager\tools\ und Logs nach ThinClientManager\data\logs\ - nichts ins Benutzerprofil.
$script:TcPortableRoot = Get-TcPortableRoot $PSScriptRoot
if ($script:TcPortableRoot) {
    $script:TcCacheDir = Join-Path $script:TcPortableRoot 'tools'
    $script:TcLogDir = Join-Path $script:TcPortableRoot 'data\logs'
}
$script:TcSync = $null
$script:TcLogFile = $null

function Get-TcVersion { '0.8.1' }

# =============================================================================
#  SHA-512-crypt ($6$) - Implementierung nach Ulrich Drepper, "Unix crypt using SHA-256 and
#  SHA-512" (https://www.akkadia.org/drepper/SHA-crypt.txt). In .NET nicht enthalten.
# =============================================================================
if (-not ('TcSha512Crypt' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Security.Cryptography;

public static class TcSha512Crypt
{
    const string Itoa64 = "./0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz";

    static void Add(SHA512 h, byte[] b, int len) { h.TransformBlock(b, 0, len, null, 0); }
    static byte[] Finish(SHA512 h) { h.TransformFinalBlock(new byte[0], 0, 0); return h.Hash; }

    public static string GenerateSalt(int length)
    {
        var rng = RandomNumberGenerator.Create();
        var buf = new byte[length];
        rng.GetBytes(buf);
        var sb = new StringBuilder();
        foreach (var b in buf) sb.Append(Itoa64[b % 64]);
        return sb.ToString();
    }

    // setting: "$6$salt" oder "$6$rounds=N$salt"
    public static string Crypt(string password, string setting)
    {
        if (!setting.StartsWith("$6$")) throw new ArgumentException("Nur $6$ wird unterstuetzt");
        string rest = setting.Substring(3);
        int rounds = 5000; bool customRounds = false;
        if (rest.StartsWith("rounds="))
        {
            int end = rest.IndexOf('$');
            rounds = int.Parse(rest.Substring(7, end - 7));
            rounds = Math.Max(1000, Math.Min(999999999, rounds));
            customRounds = true;
            rest = rest.Substring(end + 1);
        }
        int dollar = rest.IndexOf('$');
        string saltStr = dollar >= 0 ? rest.Substring(0, dollar) : rest;
        if (saltStr.Length > 16) saltStr = saltStr.Substring(0, 16);

        byte[] key = Encoding.UTF8.GetBytes(password);
        byte[] salt = Encoding.ASCII.GetBytes(saltStr);

        byte[] B;
        using (var h = SHA512.Create()) { Add(h, key, key.Length); Add(h, salt, salt.Length); Add(h, key, key.Length); B = Finish(h); }

        byte[] A;
        using (var h = SHA512.Create())
        {
            Add(h, key, key.Length); Add(h, salt, salt.Length);
            int cnt;
            for (cnt = key.Length; cnt > 64; cnt -= 64) Add(h, B, 64);
            Add(h, B, cnt);
            for (cnt = key.Length; cnt > 0; cnt >>= 1) { if ((cnt & 1) != 0) Add(h, B, 64); else Add(h, key, key.Length); }
            A = Finish(h);
        }

        byte[] DP;
        using (var h = SHA512.Create()) { for (int i = 0; i < key.Length; i++) Add(h, key, key.Length); DP = Finish(h); }
        byte[] P = new byte[key.Length];
        for (int i = 0; i < key.Length; i++) P[i] = DP[i % 64];

        byte[] DS;
        using (var h = SHA512.Create()) { for (int i = 0; i < 16 + A[0]; i++) Add(h, salt, salt.Length); DS = Finish(h); }
        byte[] S = new byte[salt.Length];
        for (int i = 0; i < salt.Length; i++) S[i] = DS[i % 64];

        byte[] C = A;
        for (int r = 0; r < rounds; r++)
        {
            using (var h = SHA512.Create())
            {
                if ((r & 1) != 0) Add(h, P, P.Length); else Add(h, C, 64);
                if (r % 3 != 0) Add(h, S, S.Length);
                if (r % 7 != 0) Add(h, P, P.Length);
                if ((r & 1) != 0) Add(h, C, 64); else Add(h, P, P.Length);
                C = Finish(h);
            }
        }

        var sb = new StringBuilder("$6$");
        if (customRounds) sb.Append("rounds=").Append(rounds).Append('$');
        sb.Append(saltStr).Append('$');
        int[,] order = {
            {0,21,42},{22,43,1},{44,2,23},{3,24,45},{25,46,4},{47,5,26},{6,27,48},
            {28,49,7},{50,8,29},{9,30,51},{31,52,10},{53,11,32},{12,33,54},{34,55,13},
            {56,14,35},{15,36,57},{37,58,16},{59,17,38},{18,39,60},{40,61,19},{62,20,41} };
        for (int i = 0; i < 21; i++) B64(sb, C[order[i,0]], C[order[i,1]], C[order[i,2]], 4);
        B64(sb, 0, 0, C[63], 2);
        return sb.ToString();
    }

    static void B64(StringBuilder sb, int b2, int b1, int b0, int n)
    {
        int w = (b2 << 16) | (b1 << 8) | b0;
        while (n-- > 0) { sb.Append(Itoa64[w & 0x3f]); w >>= 6; }
    }
}
'@
}

function New-TcPasswordHash {
    <# Erzeugt einen SHA-512-crypt-Hash mit zufaelligem Salt und 100000 Runden. #>
    param([Parameter(Mandatory)][string]$Password)
    [TcSha512Crypt]::Crypt($Password, '$6$rounds=100000$' + [TcSha512Crypt]::GenerateSalt(16))
}

function Test-TcSha512Crypt {
    <# Offizielle Testvektoren aus Drepper, SHA-crypt.txt. Gibt $true zurueck, wenn alle passen. #>
    $vectors = @(
        @('$6$saltstring', 'Hello world!',
          '$6$saltstring$svn8UoSVapNtMuq1ukKS4tPQd8iKwSMHWjl/O817G3uBnIFNjnQJuesI68u4OTLiBFdcbYEdFCoEOfaS35inz1'),
        @('$6$rounds=10000$saltstringsaltstring', 'Hello world!',
          '$6$rounds=10000$saltstringsaltst$OW1/O6BYHV6BcXZu8QVeXbDWra3Oeqh0sbHbbMCVNSnCM/UrjmM0Dp8vOuZeHBy/YTBmSK6H9qs/y3RnOaw5v.'),
        @('$6$rounds=5000$toolongsaltstring', 'This is just a test',
          '$6$rounds=5000$toolongsaltstrin$lQ8jolhgVRVhY4b5pZKaysCLi0QBxGoNeKQzQ3glMhwllF7oGDZxUhx1yxdYcz/e1JSbq3y6JMxxl8audkUEm0'),
        @('$6$rounds=1400$anotherlongsaltstring', 'a very much longer text to encrypt.  This one even stretches over morethan one line.',
          '$6$rounds=1400$anotherlongsalts$POfYwTEok97VWcjxIiSOjiykti.o/pQs.wPvMxQ6Fm7I6IoYN3CmLs66x9t0oSwbtEW7o7UmJEiDwGqd8p4ur1'),
        @('$6$rounds=10$roundstoolow', 'the minimum number is still observed',
          '$6$rounds=1000$roundstoolow$kUMsbe306n21p9R.FRkW3IGn.S9NPN0x50YhH1xhLsPuWGsUSklZt58jaTfF4ZEQpyUNGc0dqbpBYYBaHHrsX.')
    )
    $ok = $true
    foreach ($v in $vectors) {
        $got = [TcSha512Crypt]::Crypt($v[1], $v[0])
        if ($got -ne $v[2]) { $ok = $false; Write-Host "FALSCH: $($v[0])`n  erwartet $($v[2])`n  erhalten $got" -ForegroundColor Red }
    }
    return $ok
}

# =============================================================================
#  Logging / Fortschritt (funktioniert im GUI-Hintergrund-Runspace und in der Konsole)
# =============================================================================
function Write-TcLog {
    param([string]$Message, [ValidateSet('INFO', 'WARN', 'ERROR', 'OK')][string]$Level = 'INFO')
    $line = '{0} [{1}] {2}' -f (Get-Date -Format 'HH:mm:ss'), $Level, $Message
    if ($script:TcLogFile) { try { Add-Content -LiteralPath $script:TcLogFile -Value $line -Encoding UTF8 } catch { } }
    if ($script:TcSync) { $script:TcSync.Log.Enqueue($line) }
    else {
        $color = @{ INFO = 'Gray'; WARN = 'Yellow'; ERROR = 'Red'; OK = 'Green' }[$Level]
        Write-Host $line -ForegroundColor $color
    }
}

function Set-TcProgress {
    param([int]$Percent, [string]$Status)
    if ($script:TcSync) { $script:TcSync.Percent = $Percent; if ($Status) { $script:TcSync.Status = $Status } }
    elseif ($Status) { Write-Progress -Activity 'Thin-Client-Stick' -Status $Status -PercentComplete $Percent }
}

# =============================================================================
#  Hilfsfunktionen
# =============================================================================
function Get-TcText {
    <# Laedt eine URL als Text (PS 5.1 liefert manche Dateien als Byte-Array -> selbst dekodieren). #>
    param([Parameter(Mandatory)][string]$Url)
    $r = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 60
    if ($r.Content -is [byte[]]) { return [Text.Encoding]::UTF8.GetString($r.Content) }
    return [string]$r.Content
}

function ConvertTo-TcShellQuoted {
    <# Sicheres Quoting fuer Bash: 'wert' mit ' -> '\'' #>
    param([AllowEmptyString()][string]$Value)
    return "'" + ($Value -replace "'", "'\''") + "'"
}

function Write-TcLfFile {
    <# Schreibt Text als UTF-8 ohne BOM mit LF-Zeilenenden (Pflicht fuer Linux-Dateien). #>
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $dir = Split-Path -Parent $Path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $Text = $Text -replace "`r`n", "`n"
    [IO.File]::WriteAllText($Path, $Text, (New-Object Text.UTF8Encoding($false)))
}

function Remove-TcMd5Entry {
    <# Entfernt die Zeile einer Datei aus md5sum.txt ("<32 hex>  ./pfad"); der Rest bleibt unveraendert. #>
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text, [Parameter(Mandatory)][string]$RelPath)
    $lines = $Text -split "`r?`n"
    $keep = @($lines | Where-Object { $_ -notmatch ('^[0-9a-fA-F]{32}\s+' + [regex]::Escape($RelPath) + '\s*$') })
    return ($keep -join "`n")
}

function Copy-TcLfFile {
    <# Kopiert eine Textdatei und normalisiert dabei CRLF -> LF. #>
    param([string]$Source, [string]$Destination)
    Write-TcLfFile -Path $Destination -Text ([IO.File]::ReadAllText($Source))
}

function Get-TcUsbDisks {
    <# Nur USB-Datentraeger, nie Boot-/Systemplatte. Standard: nur Wechseldatentraeger. #>
    param([switch]$IncludeExternalHdd)
    $wmi = @{}
    foreach ($d in (Get-CimInstance Win32_DiskDrive)) { $wmi[[int]$d.Index] = $d }
    Get-Disk | Where-Object { $_.BusType -eq 'USB' -and -not $_.IsBoot -and -not $_.IsSystem } | ForEach-Object {
        $w = $wmi[[int]$_.Number]
        $media = if ($w) { [string]$w.MediaType } else { '' }
        $removable = $media -match 'Removable'
        if ($removable -or $IncludeExternalHdd) {
            [pscustomobject]@{
                Number    = [int]$_.Number
                Model     = ($_.FriendlyName -replace '\s+', ' ').Trim()
                SizeBytes = [int64]$_.Size
                SizeGB    = [math]::Round($_.Size / 1GB, 1)
                Removable = $removable
                Display   = ('Datentraeger {0}: {1} ({2:N1} GB){3}' -f $_.Number, ($_.FriendlyName -replace '\s+', ' ').Trim(), ($_.Size / 1GB), $(if ($removable) { '' } else { '  [externe Festplatte!]' }))
            }
        }
    }
}

function Get-TcDiskVolumesText {
    param([int]$Number)
    $parts = @(Get-Partition -DiskNumber $Number -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter })
    if (-not $parts) { return '(keine Laufwerksbuchstaben)' }
    ($parts | ForEach-Object {
        $v = $_ | Get-Volume -ErrorAction SilentlyContinue
        '{0}: {1}' -f $_.DriveLetter, $(if ($v -and $v.FileSystemLabel) { $v.FileSystemLabel } else { '(ohne Namen)' })
    }) -join ', '
}

# =============================================================================
#  Schritt 1+2: neueste Xubuntu-LTS ermitteln, ISO laden/pruefen (Cache)
# =============================================================================
function Get-TcLatestLts {
    $base = 'https://cdimage.ubuntu.com/xubuntu/releases/'
    Write-TcLog "Ermittle neueste Xubuntu-LTS von $base"
    $index = Get-TcText $base
    $cands = [regex]::Matches($index, 'href="(\d{2})\.04(\.\d+)?/"') | ForEach-Object {
        $major = [int]$_.Groups[1].Value
        if ($major % 2 -eq 0) { $_.Groups[1].Value + '.04' + $_.Groups[2].Value }   # LTS: gerades Jahr, .04
    } | Sort-Object -Unique | Sort-Object { [version]($_ + $(if ($_ -match '^\d+\.\d+$') { '.0' } else { '' })) } -Descending
    foreach ($v in $cands) {
        $rel = "$base$v/release/"
        try {
            $sums = Get-TcText ($rel + 'SHA256SUMS')
            $iso = "xubuntu-$v-desktop-amd64.iso"
            $m = [regex]::Match($sums, '(?m)^([0-9a-f]{64}) \*?' + [regex]::Escape($iso) + '\s*$')
            if ($m.Success) {
                Write-TcLog "Neueste LTS: Xubuntu $v ($iso)" 'OK'
                return [pscustomobject]@{ Version = $v; IsoName = $iso; Url = $rel + $iso; Sha256 = $m.Groups[1].Value.ToUpperInvariant() }
            }
            Write-TcLog "Xubuntu $v`: kein Desktop-ISO in SHA256SUMS, naechste Version" 'WARN'
        } catch { Write-TcLog "Xubuntu $v`: nicht abrufbar ($($_.Exception.Message))" 'WARN' }
    }
    throw 'Keine Xubuntu-LTS-Version mit Desktop-ISO gefunden.'
}

function Save-TcDownload {
    <# Download mit Fortschritt und Wiederaufnahme (.part) - nur .NET-Bordmittel. #>
    param([string]$Url, [string]$Destination, [int]$ProgressFrom, [int]$ProgressTo)
    Add-Type -AssemblyName System.Net.Http
    $part = "$Destination.part"
    $client = New-Object System.Net.Http.HttpClient
    $client.Timeout = [TimeSpan]::FromHours(6)
    try {
        $existing = 0L
        if (Test-Path -LiteralPath $part) { $existing = (Get-Item -LiteralPath $part).Length }
        $req = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Get, $Url)
        if ($existing -gt 0) { $req.Headers.Range = New-Object System.Net.Http.Headers.RangeHeaderValue($existing, $null) }
        $resp = $client.SendAsync($req, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        if ($existing -gt 0 -and [int]$resp.StatusCode -eq 416) {
            # .part ist bereits vollstaendig oder ungueltig -> verwerfen und neu laden
            Write-TcLog 'Teil-Download nicht fortsetzbar (HTTP 416) - starte neu.' 'WARN'
            $resp.Dispose(); Remove-Item -LiteralPath $part -Force; $existing = 0L
            $req = New-Object System.Net.Http.HttpRequestMessage([System.Net.Http.HttpMethod]::Get, $Url)
            $resp = $client.SendAsync($req, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        }
        if ($existing -gt 0 -and $resp.StatusCode -ne [System.Net.HttpStatusCode]::PartialContent) {
            Write-TcLog 'Server unterstuetzt keine Wiederaufnahme - Download startet neu' 'WARN'
            $existing = 0L
        } elseif ($existing -gt 0) { Write-TcLog ('Setze Download fort ab {0:N0} MB' -f ($existing / 1MB)) }
        $resp.EnsureSuccessStatusCode() | Out-Null
        $total = $existing + [int64]$resp.Content.Headers.ContentLength
        $in = $resp.Content.ReadAsStreamAsync().GetAwaiter().GetResult()
        $mode = if ($existing -gt 0) { [IO.FileMode]::Append } else { [IO.FileMode]::Create }
        $out = New-Object IO.FileStream($part, $mode, [IO.FileAccess]::Write)
        try {
            $buf = New-Object byte[] (1MB); $done = $existing; $last = Get-Date
            while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                $out.Write($buf, 0, $n); $done += $n
                if (((Get-Date) - $last).TotalSeconds -ge 1) {
                    $last = Get-Date
                    $pct = if ($total -gt 0) { $done / $total } else { 0 }
                    Set-TcProgress ([int]($ProgressFrom + ($ProgressTo - $ProgressFrom) * $pct)) ('ISO-Download: {0:N0} / {1:N0} MB' -f ($done / 1MB), ($total / 1MB))
                }
            }
        } finally { $out.Dispose(); $in.Dispose() }
        Move-Item -LiteralPath $part -Destination $Destination -Force
    } finally { $client.Dispose() }
}

function Get-TcIso {
    <# Liefert den Pfad zu einem gepruefen ISO (Cache, sonst Download). #>
    New-Item -ItemType Directory -Path $script:TcCacheDir -Force | Out-Null
    $rel = $null
    try { $rel = Get-TcLatestLts } catch { Write-TcLog "Online-Pruefung fehlgeschlagen: $($_.Exception.Message)" 'WARN' }

    if (-not $rel) {
        # Offline: neuestes bereits GEPRUEFTES ISO aus dem Cache (Pruefsumme in .sha256 daneben)
        $cached = Get-ChildItem -LiteralPath $script:TcCacheDir -Filter 'xubuntu-*-desktop-amd64.iso' -ErrorAction SilentlyContinue |
            Where-Object { Test-Path -LiteralPath ($_.FullName + '.sha256') } | Sort-Object Name -Descending | Select-Object -First 1
        if (-not $cached) { throw 'Kein Internet und kein gepruefes ISO im Cache.' }
        Write-TcLog "Offline: verwende Cache $($cached.Name), pruefe Pruefsumme ..." 'WARN'
        $expected = (Get-Content -LiteralPath ($cached.FullName + '.sha256') -Raw).Trim().Split(' ')[0].ToUpperInvariant()
        Set-TcProgress 5 'Pruefe ISO im Cache (SHA256) ...'
        if ((Get-FileHash -LiteralPath $cached.FullName -Algorithm SHA256).Hash -ne $expected) { throw 'ISO im Cache ist beschaedigt.' }
        return [pscustomobject]@{ Path = $cached.FullName; Version = ($cached.Name -replace '^xubuntu-(.+)-desktop-amd64\.iso$', '$1') }
    }

    $isoPath = Join-Path $script:TcCacheDir $rel.IsoName
    if (Test-Path -LiteralPath $isoPath) {
        # Schnellpfad: Wurde genau diese Datei (Groesse + Aenderungszeit) bereits vollstaendig gegen
        # die offizielle Pruefsumme geprueft, muss sie nicht erneut gehasht werden (spart Minuten).
        $item = Get-Item -LiteralPath $isoPath
        $stamp = "$($item.Length) $($item.LastWriteTimeUtc.Ticks)"
        $side = "$isoPath.sha256"
        if ((Test-Path -LiteralPath $side) -and ((Get-Content -LiteralPath $side -Raw).Trim() -eq "$($rel.Sha256)  $($rel.IsoName)  $stamp")) {
            Write-TcLog 'Cache-ISO wurde bereits geprueft und ist unveraendert - kein Download noetig.' 'OK'
            return [pscustomobject]@{ Path = $isoPath; Version = $rel.Version }
        }
        Write-TcLog "ISO im Cache gefunden, pruefe SHA256 (kann einige Minuten dauern) ..."
        Set-TcProgress 5 'Pruefe ISO im Cache (SHA256) ...'
        if ((Get-FileHash -LiteralPath $isoPath -Algorithm SHA256).Hash -eq $rel.Sha256) {
            Write-TcLog 'Cache-ISO ist gueltig - kein Download noetig.' 'OK'
            Set-Content -LiteralPath $side -Value "$($rel.Sha256)  $($rel.IsoName)  $stamp" -Encoding ASCII
            return [pscustomobject]@{ Path = $isoPath; Version = $rel.Version }
        }
        Write-TcLog 'Cache-ISO passt nicht zur offiziellen Pruefsumme - lade neu.' 'WARN'
        Remove-Item -LiteralPath $isoPath -Force
    }
    Write-TcLog "Lade $($rel.Url)"
    Save-TcDownload -Url $rel.Url -Destination $isoPath -ProgressFrom 2 -ProgressTo 30
    Set-TcProgress 30 'Pruefe ISO (SHA256) ...'
    $hash = (Get-FileHash -LiteralPath $isoPath -Algorithm SHA256).Hash
    if ($hash -ne $rel.Sha256) {
        Remove-Item -LiteralPath $isoPath -Force
        throw "SHA256 stimmt nicht! erwartet $($rel.Sha256), erhalten $hash. Datei geloescht."
    }
    $item = Get-Item -LiteralPath $isoPath
    Set-Content -LiteralPath "$isoPath.sha256" -Value "$hash  $($rel.IsoName)  $($item.Length) $($item.LastWriteTimeUtc.Ticks)" -Encoding ASCII
    Write-TcLog "ISO heruntergeladen und geprueft (SHA256 $hash)." 'OK'
    return [pscustomobject]@{ Path = $isoPath; Version = $rel.Version }
}

# =============================================================================
#  Legacy-BIOS-Start: GNU GRUB (i386-pc) aus dem offiziellen Windows-Paket
# =============================================================================
function Get-TcGrubBios {
    <# Laedt (oder nimmt aus dem Cache) das offizielle GRUB-Windows-Paket und den GPL-Text, prueft
       beide gegen fest hinterlegte SHA256-Werte und entpackt das Paket in einen neuen Temp-Ordner.
       Die Werte wurden am 2026-12-09 ermittelt; die GPG-Signatur des Pakets (GRUB-Maintainer
       Daniel Kiper, Schluessel BE5C2320...988C2166 aus dem GNU-Keyring) war gueltig.
       NICHT 2.14: In grub-2.14-for-windows.zip lehnt grub-mkimage das i386-pc-kernel.img als
       "miscompiled" ab - damit ist kein BIOS-Start moeglich. #>
    $files = @(
        [pscustomobject]@{ Name = 'grub-2.12-for-windows.zip'; Url = 'https://ftp.gnu.org/gnu/grub/grub-2.12-for-windows.zip'
                           Sha256 = 'E98BF808FCB6836A7E50D0F9483900116B28C46C0B9743CC956E314A7FDEA9BD' },
        [pscustomobject]@{ Name = 'gpl-3.0.txt'; Url = 'https://www.gnu.org/licenses/gpl-3.0.txt'
                           Sha256 = '3972DC9744F6499F0F9B2DBF76696F2AE7AD8AF9B23DDE66D6AF86C9DFB36986' })
    New-Item -ItemType Directory -Path $script:TcCacheDir -Force | Out-Null
    foreach ($f in $files) {
        $p = Join-Path $script:TcCacheDir $f.Name
        if ((Test-Path -LiteralPath $p) -and (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash -ne $f.Sha256) {
            Write-TcLog "$($f.Name) im Cache passt nicht zur hinterlegten Pruefsumme - lade neu." 'WARN'
            Remove-Item -LiteralPath $p -Force
        }
        if (-not (Test-Path -LiteralPath $p)) {
            Write-TcLog "Lade $($f.Url)"
            $pp = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
            try { Invoke-WebRequest -Uri $f.Url -OutFile "$p.part" -UseBasicParsing -TimeoutSec 300 }
            catch { throw "Download von $($f.Url) fehlgeschlagen: $($_.Exception.Message). Ohne GRUB kein Legacy-BIOS-Start - Internet pruefen und erneut starten." }
            finally { $ProgressPreference = $pp }
            $h = (Get-FileHash -LiteralPath "$p.part" -Algorithm SHA256).Hash
            if ($h -ne $f.Sha256) { Remove-Item -LiteralPath "$p.part" -Force; throw "SHA256 von $($f.Name) stimmt nicht (erwartet $($f.Sha256), erhalten $h). Datei geloescht." }
            Move-Item -LiteralPath "$p.part" -Destination $p -Force
        }
    }
    $tmp = Join-Path (Get-Item -LiteralPath $env:TEMP).FullName ('tc-grub-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    Expand-Archive -LiteralPath (Join-Path $script:TcCacheDir $files[0].Name) -DestinationPath $tmp
    $root = Join-Path $tmp 'grub-2.12-for-windows'
    foreach ($need in 'grub-mkimage.exe', 'grub-bios-setup.exe', 'i386-pc\boot.img', 'i386-pc\kernel.img', 'i386-pc\normal.mod', 'i386-pc\linux.mod') {
        if (-not (Test-Path -LiteralPath (Join-Path $root $need))) { throw "GRUB-Paket unvollstaendig: $need fehlt." }
    }
    Write-TcLog 'GRUB 2.12 fuer Legacy-BIOS: Paket und GPL-Text geprueft (SHA256), entpackt.' 'OK'
    return [pscustomobject]@{ Version = '2.12'; Root = $root; TempDir = $tmp; Sha256 = $files[0].Sha256
                              License = (Join-Path $script:TcCacheDir $files[1].Name) }
}

function New-TcRawDiskType {
    <# Rohzugriff auf \\.\PhysicalDriveN (braucht Adminrechte). .NET Framework oeffnet Geraetepfade
       nicht per Dateipfad, daher CreateFile per P/Invoke. Offset und Laenge: Vielfache von 512. #>
    if ('TcRawDisk' -as [type]) { return }
    Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using Microsoft.Win32.SafeHandles;

public static class TcRawDisk
{
    [DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern SafeFileHandle CreateFile(string name, uint access, uint share, IntPtr sec, uint disposition, uint flags, IntPtr template);

    static FileStream Open(int disk, bool write)
    {
        // GENERIC_READ (|GENERIC_WRITE), FILE_SHARE_READ|FILE_SHARE_WRITE, OPEN_EXISTING
        SafeFileHandle h = CreateFile(@"\\.\PhysicalDrive" + disk, write ? 0xC0000000u : 0x80000000u, 3u, IntPtr.Zero, 3u, 0u, IntPtr.Zero);
        if (h.IsInvalid) throw new IOException("Datentraeger " + disk + " laesst sich nicht oeffnen (Win32-Fehler " + Marshal.GetLastWin32Error() + ")");
        return new FileStream(h, write ? FileAccess.ReadWrite : FileAccess.Read, 1, false);
    }

    public static byte[] Read(int disk, long offset, int count)
    {
        using (FileStream fs = Open(disk, false))
        {
            fs.Seek(offset, SeekOrigin.Begin);
            byte[] b = new byte[count];
            int n = 0;
            while (n < count) { int r = fs.Read(b, n, count - n); if (r <= 0) throw new IOException("Datentraeger " + disk + ": nur " + n + " von " + count + " Bytes gelesen"); n += r; }
            return b;
        }
    }

    public static void Write(int disk, long offset, byte[] data)
    {
        using (FileStream fs = Open(disk, true)) { fs.Seek(offset, SeekOrigin.Begin); fs.Write(data, 0, data.Length); fs.Flush(); }
    }
}
'@
}

function Get-TcDiskBytes {
    param([Parameter(Mandatory)][int]$DiskNumber, [long]$Offset = 0, [int]$Count = 512)
    New-TcRawDiskType
    return , [TcRawDisk]::Read($DiskNumber, $Offset, $Count)
}

function Set-TcDiskBytes {
    param([Parameter(Mandatory)][int]$DiskNumber, [long]$Offset = 0, [Parameter(Mandatory)][byte[]]$Data)
    New-TcRawDiskType
    [TcRawDisk]::Write($DiskNumber, $Offset, $Data)
}

function Get-TcMbrPartitions {
    <# Die 4 primaeren Eintraege der MBR-Partitionstabelle (Sektor 0 als Bytes). #>
    param([Parameter(Mandatory)][byte[]]$Mbr)
    for ($i = 0; $i -lt 4; $i++) {
        $o = 0x1BE + 16 * $i
        [pscustomobject]@{ Index = $i + 1; Boot = $Mbr[$o]; Type = $Mbr[$o + 4]
                           Lba = [BitConverter]::ToUInt32($Mbr, $o + 8); Sectors = [BitConverter]::ToUInt32($Mbr, $o + 12) }
    }
}

function Test-TcBiosBootSectors {
    <# Prueft, was grub-bios-setup geschrieben hat. Rueckgabe: Liste der Fehler (leer = in Ordnung).
       $Disk = Sektor 0 bis mindestens Ende von core.img (nach dem Schreiben gelesen),
       $MbrBefore = Sektor 0 vor grub-bios-setup.
       Offsets aus GRUB (include/grub/i386/pc/boot.h, grub-core/boot/i386/pc/diskboot.S,
       util/setup.c): boot.img-Code ab 0x68, Startsektor von core.img (64 Bit) bei 0x5C,
       Blockliste am Ende von Sektor 1 (Start 64 Bit bei 0x1F4, Laenge 16 Bit bei 0x1FC). #>
    param([Parameter(Mandatory)][byte[]]$Disk, [Parameter(Mandatory)][byte[]]$MbrBefore,
          [Parameter(Mandatory)][byte[]]$BootImg, [Parameter(Mandatory)][byte[]]$CoreImg)
    $e = New-Object System.Collections.Generic.List[string]
    # Erste abweichende Position oder -1
    $diff = { param([byte[]]$a, [int]$ao, [byte[]]$b, [int]$bo, [int]$n)
        for ($i = 0; $i -lt $n; $i++) { if ($a[$ao + $i] -ne $b[$bo + $i]) { return $ao + $i } }
        return -1 }
    if ($Disk.Length -lt 512 + $CoreImg.Length) { $e.Add("zu wenig gelesen ($($Disk.Length) Bytes)"); return , $e }
    if ($Disk[510] -ne 0x55 -or $Disk[511] -ne 0xAA) { $e.Add('MBR-Signatur 55AA fehlt') }
    if ((& $diff $Disk 0x1B8 $MbrBefore 0x1B8 (0x1FE - 0x1B8)) -ge 0) { $e.Add('Partitionstabelle oder Datentraeger-ID im MBR veraendert') }
    if ((& $diff $Disk 0x68 $BootImg 0x68 (0x1B8 - 0x68)) -ge 0) { $e.Add('GRUB-Startcode (boot.img) steht nicht im MBR') }
    $ks = [BitConverter]::ToUInt64($Disk, 0x5C)
    if ($ks -ne 1) { $e.Add("MBR zeigt auf Sektor $ks statt 1 fuer core.img") }
    # Sektor 1 = diskboot.img (Blockliste am Ende setzt grub-bios-setup -> nicht vergleichen)
    $p = & $diff $Disk 512 $CoreImg 0 0x1E8
    if ($p -ge 0) { $e.Add("core.img Sektor 1 weicht ab (Byte $($p - 512))") }
    $blStart = [BitConverter]::ToUInt64($Disk, 512 + 0x1F4); $blLen = [BitConverter]::ToUInt16($Disk, 512 + 0x1FC)
    $need = [int][math]::Ceiling($CoreImg.Length / 512) - 1
    if ($blStart -ne 2 -or $blLen -lt $need) { $e.Add("Blockliste in core.img falsch (Start $blStart, Laenge $blLen, noetig $need Sektoren ab 2)") }
    # Ab Sektor 2: Kopf (Groessen-/Reed-Solomon-Felder, von grub-bios-setup gesetzt) auslassen
    $n = $CoreImg.Length - 1024 - 0x20
    if ($n -gt 0) {
        $p = & $diff $Disk (1024 + 0x20) $CoreImg (512 + 0x20) $n
        if ($p -ge 0) { $e.Add("core.img weicht ab (Byte $($p - 512))") }
    }
    return , $e
}

function Invoke-TcBiosSetup {
    <# Legacy-BIOS-Start einrichten (Partition 1 muss noch einen Laufwerksbuchstaben haben):
       GRUB-Module nach TCBOOT\tcbios\grub\i386-pc, core.img mit eingebetteter Suche nach DIESEM
       Stick bauen (grub-mkimage), MBR-Startcode + core.img in die Luecke vor Partition 1 schreiben
       (grub-bios-setup, Partitionstabelle bleibt) und das Ergebnis von der Platte zuruecklesen. #>
    param([Parameter(Mandatory)]$Grub, [Parameter(Mandatory)][string]$BootRoot, [Parameter(Mandatory)][int]$DiskNumber,
          [Parameter(Mandatory)][string]$BuildId, [Parameter(Mandatory)][string]$SrcDir)
    $tcbios = Join-Path $BootRoot 'tcbios'
    $dst = Join-Path $tcbios 'grub\i386-pc'
    New-Item -ItemType Directory -Path $dst -Force | Out-Null
    $mods = @(Get-ChildItem -LiteralPath (Join-Path $Grub.Root 'i386-pc') -File | Where-Object { $_.Extension -in '.mod', '.lst' -or $_.Name -eq 'boot.img' })
    foreach ($m in $mods) { Copy-Item -LiteralPath $m.FullName -Destination $dst -Force }
    Write-TcLfFile -Path (Join-Path $tcbios 'grub\grub.cfg') -Text ([IO.File]::ReadAllText((Join-Path $SrcDir 'grub\grub-bios.cfg')))
    $early = Join-Path $Grub.TempDir 'early.cfg'
    Write-TcLfFile -Path $early -Text ([IO.File]::ReadAllText((Join-Path $SrcDir 'grub\grub-bios-early.cfg')).Replace('@@BUILD_ID@@', $BuildId))

    # GRUB-Programme schreiben Hinweise nach stderr; unter PS 5.1 wuerde das mit 'Stop' abbrechen
    $runTool = {
        param([string]$Exe, [string[]]$ToolArgs)
        $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
        try { $o = & (Join-Path $Grub.Root $Exe) @ToolArgs 2>&1 | ForEach-Object { "$_" }; $rc = $LASTEXITCODE }
        finally { $ErrorActionPreference = $eap }
        Write-TcLog ("{0}: Code {1} {2}" -f $Exe, $rc, (($o | Where-Object { $_ }) -join ' | '))
        if ($rc -ne 0) { throw "$Exe fehlgeschlagen (Code $rc): $(($o | Where-Object { $_ }) -join ' | ')" }
    }
    $core = Join-Path $dst 'core.img'
    & $runTool 'grub-mkimage.exe' @('-O', 'i386-pc', '-d', (Join-Path $Grub.Root 'i386-pc'), '-o', $core, '-c', $early,
        '-p', '(hd0,msdos1)/tcbios/grub', 'biosdisk', 'part_msdos', 'fat', 'search')
    $coreBytes = [IO.File]::ReadAllBytes($core)
    $first = Get-Partition -DiskNumber $DiskNumber | Sort-Object Offset | Select-Object -First 1
    if ($coreBytes.Length + 512 -gt $first.Offset) { throw "core.img ($($coreBytes.Length) Bytes) passt nicht vor Partition 1 (Start bei Byte $($first.Offset))." }

    $before = Get-TcDiskBytes -DiskNumber $DiskNumber -Offset 0 -Count 512
    & $runTool 'grub-bios-setup.exe' @('-d', $dst, "\\.\PhysicalDrive$DiskNumber")
    $len = [int]([math]::Ceiling(($coreBytes.Length + 512) / 4096) * 4096)
    $disk = Get-TcDiskBytes -DiskNumber $DiskNumber -Offset 0 -Count $len
    $errs = Test-TcBiosBootSectors -Disk $disk -MbrBefore $before -BootImg ([IO.File]::ReadAllBytes((Join-Path $dst 'boot.img'))) -CoreImg $coreBytes
    if ($errs.Count) { throw "Legacy-BIOS-Startsektoren fehlerhaft: $($errs -join '; ')" }
    Write-TcLog ('Legacy-BIOS: MBR-Startcode und core.img ({0} Bytes, ab Sektor 1) geschrieben und von der Platte zurueckgelesen - ok.' -f $coreBytes.Length) 'OK'

    Copy-Item -LiteralPath $Grub.License -Destination (Join-Path $tcbios 'COPYING-GRUB.txt') -Force
    Write-TcLfFile -Path (Join-Path $tcbios 'LIESMICH-GRUB.txt') -Text (@(
        "GNU GRUB $($Grub.Version) fuer den Legacy-BIOS-Start dieses Sticks (xubuntu-thinclient-builder).",
        '',
        "Herkunft:  grub-2.12-for-windows.zip von https://ftp.gnu.org/gnu/grub/ (SHA256 $($Grub.Sha256.ToLowerInvariant()))",
        '           Module in grub\i386-pc unveraendert; core.img mit grub-mkimage daraus erzeugt,',
        '           MBR-Startcode mit grub-bios-setup geschrieben.',
        'Lizenz:    GNU General Public License, Version 3 oder spaeter (COPYING-GRUB.txt).',
        'Quellcode: https://ftp.gnu.org/gnu/grub/grub-2.12.tar.xz',
        '') -join "`n")
    return [pscustomobject]@{ CoreBytes = $coreBytes.Length; Modules = $mods.Count; Mbr = [byte[]]$disk[0..511] }
}

function New-TcConfText {
    <# Inhalt von autoinstall\thinclient.conf (Bash-Syntax, sicher gequotet). Ohne Cisco bleiben
       VPN-Adresse, Paket und Profil leer. Passwoerter nur als Hash. #>
    param([Parameter(Mandatory)]$Cfg, [string]$BuildId, [string]$XubuntuVersion, [string]$UserHash, [string]$AdminHash)
    $cisco = Test-TcCiscoEnabled $Cfg
    $q = { param($v) ConvertTo-TcShellQuoted ([string]$v) }
    $lines = @(
        '# xubuntu-thinclient-builder - Konfiguration aus der GUI (wird von den Installationsskripten gelesen)',
        '# Passwoerter liegen NUR als SHA-512-crypt-Hash vor.',
        "TC_BUILD_ID=$(& $q $BuildId)",
        "TC_BUILD_DATE=$(& $q (Get-Date -Format 'yyyy-MM-dd HH:mm'))",
        "TC_BUILDER_VERSION=$(& $q (Get-TcVersion))",
        "TC_XUBUNTU_VERSION=$(& $q $XubuntuVersion)",
        "TC_CISCO_ENABLED=$(& $q $(if ($cisco) { 'true' } else { 'false' }))",
        "TC_VPN_ADDRESS=$(& $q $(if ($cisco) { $Cfg.VpnAddress } else { '' }))",
        "TC_RDP_SERVER=$(& $q $Cfg.RdpServer)",
        "TC_RDP_DOMAIN=$(& $q $Cfg.RdpDomain)",
        # Kleinschreibung: PowerShell vergleicht ohne Gross/Klein, kiosk.sh (case) nicht -> "Remmina" aus
        # einer JSON-Datei installierte Remmina, der Kiosk rief aber xfreerdp3 auf (Pruefung 2026-12-13)
        "TC_RDP_CLIENT=$(& $q ([string]$Cfg.RdpClient).ToLower())",
        "TC_RDP_LOGIN=$(& $q (Get-TcRdpLogin $Cfg))",
        "TC_RDP_USER=$(& $q $(if ((Get-TcRdpLogin $Cfg) -in 'fixed', 'auto') { Get-TcCfgValue $Cfg 'RdpUser' } else { '' }))",
        "TC_RDP_CERT_IGNORE=$(& $q $(if (Test-TcFlag $Cfg 'RdpCertIgnore') { 'true' } else { 'false' }))",
        "TC_USER_HASH=$(& $q $UserHash)",
        "TC_ADMIN_HASH=$(& $q $AdminHash)",
        "TC_CISCO_FILE=$(& $q $(if ($cisco) { Split-Path -Leaf $Cfg.CiscoPackage } else { '' }))",
        "TC_CISCO_PROFILE=$(& $q $(if ($cisco) { Split-Path -Leaf $Cfg.CiscoProfile } else { '' }))",
        "TC_PROTECT_INSTALLED=$(& $q ([string][int][bool]$Cfg.ProtectInstalled))",
        "TC_WIPE_CONFIRM=$(& $q $(if (Test-TcFlagOn $Cfg 'WipeConfirm') { 'true' } else { 'false' }))",
        "TC_LOCK_TERMINAL=$(& $q $(if (Test-TcFlag $Cfg 'LockTerminal') { 'true' } else { 'false' }))",
        "TC_READONLY=$(& $q $(if (Test-TcFlag $Cfg 'ReadOnlyMode') { 'true' } else { 'false' }))",
        "TC_INSTALL_UPDATES=$(& $q $(if (Test-TcFlag $Cfg 'InstallUpdates') { 'true' } else { 'false' }))",
        "TC_VNC=$(& $q $(if (Test-TcFlagOn $Cfg 'VncEnabled') { 'true' } else { 'false' }))",
        "TC_VNC_CONSENT=$(& $q $(if (Test-TcFlagOn $Cfg 'VncConsent') { 'true' } else { 'false' }))",
        # Fernzugang ueber Tailscale/Headscale (ab v0.8.0). Der Auth-Key steht NIE hier, nur in autoinstall\tailscale-authkey.
        "TC_TAILSCALE=$(& $q $(if (Test-TcFlag $Cfg 'TailscaleEnabled') { 'true' } else { 'false' }))",
        "TC_TAILSCALE_SERVER=$(& $q $(if (Test-TcFlag $Cfg 'TailscaleEnabled') { (Get-TcCfgValue $Cfg 'TailscaleServer').Trim().TrimEnd('/') } else { '' }))",
        "TC_TAILSCALE_TAGS=$(& $q (Get-TcTailscaleTags $Cfg))"
    )
    $lines = $lines + @(New-TcRdpConnLines $Cfg)
    $lines -join "`n"
}

function New-TcRdpConnLines {
    <# Mehrere RDP-Verbindungen (ab v0.4.1): Name von Verbindung 1, Anzahl, weitere als TC_RDP<n>_*.
       Benutzer nur bei fixed/auto (wie Verbindung 1). Passwoerter nie hier. #>
    param([Parameter(Mandatory)]$Cfg)
    $q = { param($v) ConvertTo-TcShellQuoted ([string]$v) }
    $conns = @(Get-TcRdpConnections $Cfg)
    "TC_RDP_NAME=$(& $q $conns[0].Name)"
    "TC_RDP_COUNT=$(& $q ([string]$conns.Count))"
    foreach ($c in @($conns | Where-Object { $_.Nr -gt 1 })) {
        $k = "TC_RDP$($c.Nr)_"
        "${k}NAME=$(& $q $c.Name)"
        "${k}SERVER=$(& $q $c.Server)"
        "${k}DOMAIN=$(& $q $c.Domain)"
        "${k}LOGIN=$(& $q $c.Login)"
        "${k}USER=$(& $q $(if ($c.Login -in 'fixed', 'auto') { $c.User } else { '' }))"
        "${k}CERT_IGNORE=$(& $q $(if ($c.CertIgnore) { 'true' } else { 'false' }))"
    }
}

# =============================================================================
#  Haupt-Build (laeuft in der GUI in einem Hintergrund-Runspace)
# =============================================================================
function Invoke-TcBuild {
    param([Parameter(Mandatory)]$Cfg)
    # Ohne Adminrechte (Fenster, ThinClientManager): nur dieser Schritt laeuft erhoeht, ohne Klartext-Passwoerter
    if (-not (Test-TcAdmin)) { return Invoke-TcElevated -Call 'Invoke-TcBuild -Cfg $args[0]' -Arguments @(, (ConvertTo-TcWorkerCfg $Cfg)) }

    $src = Join-Path $script:TcRoot 'src'
    foreach ($f in Get-TcRequiredSrc) {
        if (-not (Test-Path -LiteralPath (Join-Path $src $f))) { throw "Projektdatei fehlt: src\$f (Skript aus dem vollstaendigen Repository starten)" }
    }
    $buildId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + ([guid]::NewGuid().ToString('N').Substring(0, 6))
    Write-TcLog "xubuntu-thinclient-builder v$(Get-TcVersion), Build-ID $buildId"

    # --- Passwoerter hashen (Klartext wird danach verworfen) -----------------------------------
    Set-TcProgress 1 'Erzeuge Passwort-Hashes (SHA-512-crypt) ...'
    # Neues Passwort -> neuer Hash, sonst der mitgegebene (z. B. aus Sicherung oder vorhandenem Stick).
    # Automatische RDP-Anmeldung (ausdruecklich gewaehlt): Passwort Base64-kodiert in eine eigene Datei
    # auf dem Stick (NICHT in thinclient.conf - die Installationsskripte protokollieren sie im Trace).
    $h = Get-TcCfgHashes $Cfg
    $adminHash = $h.Admin; $userHash = $h.User; $rdpPwB64 = $h.RdpB64
    Write-TcLog ('RDP-Anmeldung: {0}' -f (Get-TcRdpLoginText $Cfg))
    if (Test-TcFlag $Cfg 'RdpCertIgnore') { Write-TcLog 'RDP-Server-Zertifikat wird NICHT geprueft (ausdruecklich gewaehlt) - nur im geschuetzten Netz verwenden.' 'WARN' }
    # Cisco optional: ohne Haken kommen weder Paket noch Profil noch VPN-Adresse auf den Stick
    $cisco = Test-TcCiscoEnabled $Cfg
    $vpnAddr = if ($cisco) { $Cfg.VpnAddress } else { '' }
    $ciscoFile = if ($cisco) { Split-Path -Leaf $Cfg.CiscoPackage } else { '' }
    $ciscoProf = if ($cisco) { Split-Path -Leaf $Cfg.CiscoProfile } else { '' }
    Write-TcLog ('Cisco Secure Client VPN: {0}' -f $(if ($cisco) { "JA ($ciscoFile, $ciscoProf, VPN $vpnAddr)" } else { 'nicht gewaehlt' }))
    Write-TcLog 'Passwort-Hashes erzeugt (Selbsttest der Implementierung bestanden).' 'OK'

    # --- ISO und GRUB fuer Legacy-BIOS (beides VOR dem Loeschen des Sticks) --------------------
    $iso = Get-TcIso
    Set-TcProgress 31 'Lade/pruefe GRUB fuer Legacy-BIOS ...'
    $grubBios = Get-TcGrubBios
    Set-TcProgress 32 'Binde ISO ein ...'
    # Bereits eingebunden (z. B. vom Benutzer)? Dann mitbenutzen und am Ende NICHT aushaengen.
    $img = Get-DiskImage -ImagePath $iso.Path
    $isoMountedByUs = -not $img.Attached
    if ($isoMountedByUs) { $img = Mount-DiskImage -ImagePath $iso.Path -StorageType ISO -PassThru }
    $vhdAttached = $false; $selfCopy = $null; $oldRoot = $null
    try {
        Start-Sleep -Seconds 2
        $isoLetter = ($img | Get-Volume).DriveLetter
        if (-not $isoLetter) { throw 'ISO eingebunden, aber kein Laufwerksbuchstabe.' }
        $isoRoot = "${isoLetter}:\"
        Write-TcLog "ISO eingebunden als $isoRoot"

        # FAT32 erlaubt max. 4 GiB - 1 Byte pro Datei. Vor dem Loeschen des Sticks pruefen!
        $files = Get-ChildItem -LiteralPath $isoRoot -Recurse -File -Force
        $big = @($files | Where-Object { $_.Length -ge 4GB })
        if ($big) {
            throw ("Das ISO enthaelt Dateien >= 4 GiB ({0}). Diese passen nicht auf FAT32, und nur FAT32 " +
                   "wird von jeder UEFI-Firmware mit Secure Boot gelesen. Squashfs-Dateien lassen sich nicht teilen. " +
                   "Loesung: aeltere Point-Release verwenden oder Projekt anpassen (siehe docs/ARCHITEKTUR.md).") -f (($big | ForEach-Object Name) -join ', ')
        }
        $isoBytes = ($files | Measure-Object Length -Sum).Sum
        $largest = $files | Sort-Object Length -Descending | Select-Object -First 1
        Write-TcLog ('ISO-Inhalt: {0} Dateien, {1:N0} MB; groesste Datei {2} ({3:N0} MB) < 4 GiB - FAT32 ok.' -f $files.Count, ($isoBytes / 1MB), $largest.Name, ($largest.Length / 1MB)) 'OK'

        # Source-ID aus casper/install-sources.yaml (keine Annahme!)
        $sourceId = Get-TcSourceId $isoRoot
        Write-TcLog "Autoinstall-Source-ID: $sourceId (aus casper/install-sources.yaml)"

        # --- Zieldatentraeger -------------------------------------------------------------
        if ($VhdxPath) {
            Set-TcProgress 34 'Erzeuge VHDX ...'
            if (Test-Path -LiteralPath $VhdxPath) { throw "VHDX existiert bereits: $VhdxPath" }
            $dp = Join-Path (Get-Item -LiteralPath $env:TEMP).FullName "tc-vhdx-$buildId.txt"
            Set-Content -LiteralPath $dp -Encoding ASCII -Value @(
                "create vdisk file=`"$VhdxPath`" maximum=$($VhdxSizeGB * 1024) type=expandable",
                "select vdisk file=`"$VhdxPath`"", 'attach vdisk')
            $out = & diskpart.exe /s $dp 2>&1; [IO.File]::Delete($dp)
            if ($LASTEXITCODE -ne 0) { throw "diskpart (VHDX) fehlgeschlagen: $out" }
            $vhdAttached = $true
            Start-Sleep -Seconds 2
            $disk = Get-DiskImage -ImagePath $VhdxPath | Get-Disk
            Write-TcLog "VHDX erzeugt und angehaengt: Datentraeger $($disk.Number)"
        } else {
            $disk = Get-Disk -Number $Cfg.DiskNumber
            # Erneut pruefen: immer noch USB, nicht Boot/System, gleiche Groesse wie ausgewaehlt
            if ($disk.BusType -ne 'USB' -or $disk.IsBoot -or $disk.IsSystem) { throw "Datentraeger $($Cfg.DiskNumber) ist kein zulaessiger USB-Datentraeger!" }
            if ($Cfg.DiskSizeBytes -and [int64]$disk.Size -ne [int64]$Cfg.DiskSizeBytes) { throw 'Der ausgewaehlte Stick hat sich geaendert (andere Groesse). Bitte neu auswaehlen.' }
        }
        $diskNo = [int]$disk.Number
        # Laeuft dieses Programm von genau dem Stick, der gleich geloescht wird (Kopie unter builder\, z. B.
        # "Neu bauen" aus Stick-verwalten.cmd)? Dann vorher in einen privaten Temp-Ordner kopieren und von
        # dort weiterarbeiten - sonst waeren die Vorlagen unter src\ nach dem Loeschen weg.
        if ($script:TcRoot -match '^[A-Za-z]:' -and -not $VhdxPath) {
            $rootPart = Get-Partition -DriveLetter $script:TcRoot[0] -ErrorAction SilentlyContinue
            if ($rootPart -and [int]$rootPart.DiskNumber -eq $diskNo) {
                $selfCopy = New-TcPrivateTempDir 'tc-builder'
                Copy-Item -LiteralPath (Join-Path $script:TcRoot 'src') -Destination $selfCopy -Recurse -Force
                foreach ($f in 'Build-ThinClientStick.ps1', 'LICENSE', 'LICENSING.md', 'THIRD_PARTY_NOTICES.md', 'CHANGELOG.md') {
                    $p = Join-Path $script:TcRoot $f; if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination $selfCopy -Force }
                }
                foreach ($f in Get-TcRequiredSrc) { if (-not (Test-Path -LiteralPath (Join-Path $selfCopy "src\$f"))) { throw "Kopie des Programms unvollstaendig (src\$f) - Abbruch, am Stick wurde nichts geaendert." } }
                $oldRoot = $script:TcRoot; $script:TcRoot = $selfCopy; $src = Join-Path $selfCopy 'src'
                Write-TcLog "Programm laeuft vom Ziel-Stick: Kopie nach $selfCopy, von dort geht es weiter."
            }
        }
        # GRUB-Startcode im MBR (boot.img) arbeitet nur mit 512-Byte-Sektoren
        if ([int]$disk.LogicalSectorSize -ne 512) { throw "Datentraeger $diskNo hat $($disk.LogicalSectorSize)-Byte-Sektoren. Fuer den Legacy-BIOS-Start sind 512 Byte noetig - anderen Stick verwenden." }
        $bootBytes = [int64]([math]::Ceiling(($isoBytes * 1.05 + 512MB) / 1MB)) * 1MB
        if ($disk.Size -lt ($bootBytes + 1GB)) { throw ('Stick zu klein: mindestens {0:N1} GB noetig.' -f (($bootBytes + 1GB) / 1GB)) }

        # --- Partitionieren --------------------------------------------------------------
        Set-TcProgress 35 "Loesche und partitioniere Datentraeger $diskNo ..."
        Write-TcLog "LOESCHE Datentraeger $diskNo ($($disk.FriendlyName), $([math]::Round($disk.Size / 1GB, 1)) GB)" 'WARN'
        # Komplett per diskpart: Wechselmedien (die meisten USB-Sticks) meldet Windows nach
        # Clear-Disk als MBR statt RAW, Initialize-Disk scheitert dort. Getrennte Laeufe:
        # leeren -> neu einlesen -> ggf. "convert mbr" (mit Wiederholung) -> partitionieren.
        # MBR statt GPT, weil Legacy-BIOS nur von MBR-Datentraegern startet; UEFI liest beides.
        # Partition 1 beginnt bei 1 MiB (align): davor liegt der GRUB-core.img fuer den BIOS-Start.
        $runDiskpart = {
            param([string]$What, [string[]]$Lines)
            $dp = Join-Path (Get-Item -LiteralPath $env:TEMP).FullName "tc-part-$buildId.txt"
            Set-Content -LiteralPath $dp -Encoding ASCII -Value $Lines
            $out = & diskpart.exe /s $dp 2>&1; $rc = $LASTEXITCODE; [IO.File]::Delete($dp)
            Write-TcLog "diskpart ($What): Code $rc"
            return [pscustomobject]@{ Rc = $rc; Text = (($out | Where-Object { $_ }) -join ' | ') }
        }
        $r = & $runDiskpart 'leeren' @("select disk $diskNo", 'clean')
        if ($r.Rc -ne 0) { throw "Leeren mit diskpart fehlgeschlagen (Code $($r.Rc)): $($r.Text)" }
        $r = $null
        for ($try = 1; $try -le 4; $try++) {
            Start-Sleep -Seconds 3
            Update-HostStorageCache
            if ((Get-Disk -Number $diskNo).PartitionStyle -eq 'MBR') { break }
            $r = & $runDiskpart "convert mbr, Versuch $try" @('rescan', "select disk $diskNo", 'convert mbr')
        }
        Update-HostStorageCache
        if ((Get-Disk -Number $diskNo).PartitionStyle -ne 'MBR') { throw "MBR-Initialisierung fehlgeschlagen (diskpart convert mbr): $(if ($r) { $r.Text })" }
        $bootMB = [int64]($bootBytes / 1MB)
        $dataMB = [math]::Min([int64]([math]::Floor($disk.Size / 1MB)) - $bootMB - 256, [int64]32000)
        $r = & $runDiskpart 'partitionieren' @("select disk $diskNo",
            "create partition primary size=$bootMB align=1024", 'format fs=fat32 quick label=TCBOOT', 'assign',
            "create partition primary size=$dataMB align=1024", 'format fs=fat32 quick label=TCDATA', 'assign')
        if ($r.Rc -ne 0) { throw "Partitionieren mit diskpart fehlgeschlagen (Code $($r.Rc)): $($r.Text)" }
        Start-Sleep -Seconds 3
        Update-HostStorageCache
        $parts = @(Get-Partition -DiskNumber $diskNo | Sort-Object Offset)
        if ($parts.Count -ne 2) { throw "Nach dem Partitionieren $($parts.Count) statt 2 Partitionen gefunden." }
        $p1 = $parts[0]; $p2 = $parts[1]
        if ($p1.Offset -lt 1MB) { throw "Partition 1 beginnt bei Byte $($p1.Offset) statt bei 1 MiB - kein Platz fuer den BIOS-Start." }
        # Partition 1 aktiv (bootfaehig) setzen: manche BIOS starten sonst nicht vom Stick.
        # diskpart "active" lehnt Wechselmedien ab; Set-Partition kann das je nach Windows auch.
        # Notfalls das Boot-Flag (0x80) direkt im MBR setzen - sonst nichts aendern.
        try { Set-Partition -DiskNumber $diskNo -PartitionNumber $p1.PartitionNumber -IsActive $true -ErrorAction Stop; $how = 'Set-Partition' }
        catch { Write-TcLog "Set-Partition -IsActive: $($_.Exception.Message)" 'WARN'; $how = $null }
        $mbr = Get-TcDiskBytes -DiskNumber $diskNo -Offset 0 -Count 512
        $e1 = Get-TcMbrPartitions $mbr | Where-Object { [int64]$_.Lba * 512 -eq $p1.Offset }
        if (-not $e1) { throw 'Partition 1 nicht in der MBR-Partitionstabelle gefunden.' }
        if ($e1.Boot -ne 0x80) {
            foreach ($e in Get-TcMbrPartitions $mbr) { $mbr[0x1BE + 16 * ($e.Index - 1)] = $(if ($e.Index -eq $e1.Index) { 0x80 } else { 0 }) }
            Set-TcDiskBytes -DiskNumber $diskNo -Offset 0 -Data $mbr
            $how = 'Boot-Flag direkt im MBR'
            if ((Get-TcMbrPartitions (Get-TcDiskBytes -DiskNumber $diskNo -Offset 0 -Count 512) | Where-Object Index -eq $e1.Index).Boot -ne 0x80) { throw 'Partition 1 liess sich nicht als aktiv markieren.' }
            Update-HostStorageCache
        }
        Write-TcLog "Partition 1 aktiv (bootfaehig), per $how." 'OK'
        # DriveLetter ist [char]0, wenn kein Buchstabe vergeben wurde
        if (-not [char]::IsLetter([char]$p1.DriveLetter) -or -not [char]::IsLetter([char]$p2.DriveLetter)) {
            throw 'Partitionen haben keinen Laufwerksbuchstaben erhalten (alle Buchstaben belegt oder Automount deaktiviert?).'
        }
        $boot = "$($p1.DriveLetter):\"; $data = "$($p2.DriveLetter):\"
        Write-TcLog ('Partitionen: TCBOOT {0} ({1:N0} MB), TCDATA {2} ({3:N0} MB), beide FAT32' -f $boot, ($p1.Size / 1MB), $data, ($p2.Size / 1MB)) 'OK'

        # --- ISO-Inhalt kopieren (robocopy, Fortschritt ueber Zielgroesse) ---------------------
        Set-TcProgress 38 'Kopiere ISO-Inhalt auf den Stick ...'
        $rcLog = Join-Path $script:TcLogDir "robocopy-$buildId.log"
        $proc = Start-Process -FilePath robocopy.exe -WindowStyle Hidden -PassThru -ArgumentList @(
            $isoRoot, $boot, '/E', '/COPY:D', '/DCOPY:D', '/A-:RSH', '/R:2', '/W:2', '/NP', "/UNILOG:`"$rcLog`"")
        $bootDrive = New-Object IO.DriveInfo($boot)
        while (-not $proc.HasExited) {
            Start-Sleep -Seconds 2
            $bootDrive = New-Object IO.DriveInfo($boot)
            $copied = $bootDrive.TotalSize - $bootDrive.AvailableFreeSpace
            Set-TcProgress ([int](38 + 50 * [math]::Min(1, $copied / $isoBytes))) ('Kopiere ISO-Inhalt: {0:N0} / {1:N0} MB' -f ($copied / 1MB), ($isoBytes / 1MB))
        }
        $proc.WaitForExit()
        if ($proc.ExitCode -ge 8) { throw "robocopy fehlgeschlagen (Code $($proc.ExitCode)), siehe $rcLog" }
        # Kontrolle: jede Datei mit gleicher Groesse vorhanden
        $missing = @($files | Where-Object {
            $t = Join-Path $boot $_.FullName.Substring($isoRoot.Length)
            -not (Test-Path -LiteralPath $t) -or (Get-Item -LiteralPath $t -Force).Length -ne $_.Length })
        if ($missing) { throw "Kopie unvollstaendig: $($missing.Count) Dateien fehlen/abweichend (z. B. $($missing[0].FullName))" }
        Write-TcLog "ISO-Inhalt vollstaendig kopiert ($($files.Count) Dateien)." 'OK'
        # robocopy uebernimmt das Schreibschutz-Attribut der ISO-Dateien trotz /A-:RSH (im Test
        # auf tc-test beobachtet). grub.cfg und md5sum.txt werden gleich ueberschrieben -> entfernen.
        $ro = @(Get-ChildItem -LiteralPath $boot -Recurse -Force -File -ErrorAction SilentlyContinue | Where-Object { $_.IsReadOnly })
        foreach ($f in $ro) { $f.IsReadOnly = $false }
        Write-TcLog "Schreibschutz-Attribut bei $($ro.Count) Dateien entfernt."

        # --- Boot-Partition anpassen -----------------------------------------------------
        Set-TcProgress 89 'Schreibe GRUB- und Autoinstall-Konfiguration ...'
        Write-TcLfFile -Path (Join-Path $boot ".disk\tcboot-$buildId") -Text "xubuntu-thinclient-builder $buildId`n"
        $ai = Write-TcBootFiles -BootRoot $boot -SrcDir $src -Cfg $Cfg -BuildId $buildId -SourceId $sourceId -AdminHash $adminHash

        # --- Legacy-BIOS-Start (MBR + core.img, gleiche grub.cfg) ---------------------------
        Set-TcProgress 90 'Richte Legacy-BIOS-Start ein (GRUB) ...'
        Write-VolumeCache -DriveLetter $p1.DriveLetter
        $bios = Invoke-TcBiosSetup -Grub $grubBios -BootRoot $boot -DiskNumber $diskNo -BuildId $buildId -SrcDir $src

        # --- Daten-Partition: /autoinstall, /payload, /reports ---------------------------
        Set-TcProgress 92 'Schreibe Konfiguration, Payload und Skripte ...'
        Write-TcDataFiles -DataRoot $data -SrcDir $src -Cfg $Cfg -BuildId $buildId -XubuntuVersion $iso.Version -UserHash $userHash -AdminHash $adminHash -RdpPwB64 $rdpPwB64 -AutoinstallText $ai
        $rdpPwB64 = $null
        Write-TcLog ('Daten-Partition: autoinstall\, payload\ (Skripte{0}), reports\, builder\ angelegt.' -f $(if ($cisco) { ', Cisco' } else { '' })) 'OK'

        # --- Abschluss: Cache leeren, Boot-Partition als ESP markieren -------------------
        Set-TcProgress 96 'Schreibe Puffer und schliesse ab ...'
        Write-VolumeCache -DriveLetter $p1.DriveLetter
        Write-VolumeCache -DriveLetter $p2.DriveLetter
        if ($script:TcLogFile) { Copy-Item -LiteralPath $script:TcLogFile -Destination (Join-Path $data 'autoinstall\build.log') -Force -ErrorAction SilentlyContinue }
        # Partition 1 als EFI-Systempartition kennzeichnen (MBR-Typ 0xEF, maximale Firmware-
        # Kompatibilitaet). Windows blendet sie danach aus; sichtbar bleibt nur TCDATA.
        $dp = Join-Path (Get-Item -LiteralPath $env:TEMP).FullName "tc-esp-$buildId.txt"
        Set-Content -LiteralPath $dp -Encoding ASCII -Value @("select disk $diskNo", "select partition $($p1.PartitionNumber)",
            "remove letter=$($p1.DriveLetter) noerr", 'set id=ef override noerr')
        $out = & diskpart.exe /s $dp 2>&1; [IO.File]::Delete($dp)
        if ($LASTEXITCODE -ne 0) { Write-TcLog "Konnte Partition 1 nicht als ESP markieren (bootet meist trotzdem): $out" 'WARN' }
        else { Write-TcLog 'Partition 1 als EFI-Systempartition markiert.' 'OK' }
        Write-VolumeCache -DriveLetter $p2.DriveLetter -ErrorAction SilentlyContinue
        # Nachpruefung: Windows schreibt beim Aendern des Typs die Partitionstabelle neu. GRUB-Startcode
        # und Boot-Flag muessen das ueberstanden haben.
        Start-Sleep -Seconds 2
        Assert-TcMbrIntact -DiskNumber $diskNo -Mbr $bios.Mbr

        Set-TcProgress 100 'Fertig.'
        $summary = @"
Stick erfolgreich erstellt.

Xubuntu:       $($iso.Version) (SHA256 geprueft, Source-ID $sourceId)
Datentraeger:  $(if ($VhdxPath) { "VHDX $VhdxPath" } else { "$diskNo - $($disk.FriendlyName)" })
Builder:       v$(Get-TcVersion)
Partitionen:   MBR: TCBOOT (FAT32, aktiv, ISO-Inhalt) + TCDATA ($($p2.DriveLetter):, FAT32, beschreibbar)
Start:         UEFI (mit und ohne Secure Boot) und Legacy-BIOS (GRUB $($grubBios.Version), Startsektoren geprueft)
$(Get-TcSettingsText $Cfg)
Build-ID:      $buildId

ACHTUNG:
 - Der Stick LOESCHT jeden Rechner, der von ihm bootet (nach 15 s Warnung).
 - reports\ enthaelt nach Installationen PRIVATE SSH-Schluessel (admin mit sudo).
"@
        Write-TcLog 'Build abgeschlossen.' 'OK'
        $script:TcLastDataRoot = $data
        return $summary
    } finally {
        if ($selfCopy) { $script:TcRoot = $oldRoot; Remove-Item -LiteralPath $selfCopy -Recurse -Force -ErrorAction SilentlyContinue }
        if ($grubBios) { try { [IO.Directory]::Delete($grubBios.TempDir, $true) } catch { } }
        if ($isoMountedByUs) { try { Dismount-DiskImage -ImagePath $iso.Path -ErrorAction SilentlyContinue | Out-Null } catch { } }
        if ($vhdAttached) {
            try { Dismount-DiskImage -ImagePath $VhdxPath -ErrorAction SilentlyContinue | Out-Null; Write-TcLog "VHDX abgehaengt: $VhdxPath" } catch { }
        }
    }
}

function Write-TcReadme {
    <# LIESMICH.txt auf TCDATA (Windows-Datei: UTF-8 mit BOM, CRLF). #>
    param([Parameter(Mandatory)][string]$DataRoot, [string]$BuildId, [string]$XubuntuVersion, [bool]$AutoLogin, [bool]$Tailscale)
    $readme = @"
XUBUNTU THIN-CLIENT-INSTALLATIONSSTICK  (Build $BuildId, Xubuntu $XubuntuVersion, Builder v$(Get-TcVersion))
=================================================================================

!!! WARNUNG: Dieser Stick LOESCHT OHNE RUECKFRAGE die interne Platte JEDES Rechners,
!!! der von ihm startet (nach 15 Sekunden Warnung). Sicher verwahren und beschriften!

!!! Unter reports\<hostname>\ liegt der PRIVATE SSH-SCHLUESSEL (admin_ed25519) fuer jeden
!!! installierten Thin Client. Wer den Stick hat, kann sich als admin (sudo) anmelden.
!!! Schluessel nach der Inbetriebnahme an einen sicheren Ort verschieben und hier loeschen.
$(if ($AutoLogin) { @"

!!! AUTOMATISCHE RDP-ANMELDUNG: autoinstall\rdp-autologin enthaelt das WINDOWS-PASSWORT
!!! (nur Base64, also lesbar). Es liegt auch auf jedem installierten Thin Client.
!!! Nach der LETZTEN Installation diese Datei loeschen; bei Verlust des Sticks Passwort aendern.
"@ })
$(if ($Tailscale) { @"

!!! FERNZUGANG: autoinstall\tailscale-authkey enthaelt den TAILSCALE-AUTH-KEY (lesbar).
!!! Damit lassen sich bis zum Ablauf des Keys Geraete im Tailnet anmelden (mit dem Tag des Keys).
!!! Nach der LETZTEN Installation Key in der Tailscale-Konsole widerrufen und diese Datei loeschen.
"@ })

Ordner:
  autoinstall\   Konfiguration (thinclient.conf, Passwoerter nur als SHA-512-Hash)
  payload\       Installations- und Kiosk-Skripte, ggf. Cisco-Paket und -Profil
  reports\       Pro installiertem Geraet: report.txt, install.log, connect.cmd, Schluessel
  builder\       Kopie des Builders fuer Stick-verwalten.cmd (funktioniert auch ohne Internet)

UEBERSICHT aller installierten Thin Clients: Thin-Clients-Uebersicht.cmd doppelklicken
  (Liste im Browser mit Verbinden, Log und Updates; laeuft nur auf diesem PC).
STICK VERWALTEN: Stick-verwalten.cmd doppelklicken (fragt nach Adminrechten).
  Einstellungen aendern, Builder aktualisieren, Sichern, Wiederherstellen, Neu bauen.
  Aenderungen gelten nur fuer kuenftige Installationen.
SSH-Zugriff auf ein Geraet: reports\<hostname>\connect.cmd doppelklicken.
"@
    [IO.File]::WriteAllText((Join-Path $DataRoot 'LIESMICH.txt'), ($readme -replace "`r?`n", "`r`n"), (New-Object Text.UTF8Encoding($true)))
}

function Assert-TcMbrIntact {
    <# Nach dem Aendern des Partitionstyps: GRUB-Startcode (Bytes 0..0x1B7) und Boot-Flag von Partition 1
       muessen wie vorher sein ($Mbr = Stand vorher). #>
    param([Parameter(Mandatory)][int]$DiskNumber, [Parameter(Mandatory)][byte[]]$Mbr)
    $mbrEnd = Get-TcDiskBytes -DiskNumber $DiskNumber -Offset 0 -Count 512
    $pt = @(Get-TcMbrPartitions $mbrEnd)
    for ($i = 0; $i -lt 0x1B8; $i++) {
        if ($mbrEnd[$i] -ne $Mbr[$i]) { throw 'GRUB-Startcode im MBR wurde nach dem Setzen des Partitionstyps ueberschrieben - Legacy-BIOS-Start waere nicht moeglich.' }
    }
    if ($pt[0].Boot -ne 0x80) { throw 'Partition 1 ist nach dem Setzen des Partitionstyps nicht mehr aktiv.' }
    Write-TcLog ('MBR geprueft: GRUB-Startcode vorhanden, Partition 1 aktiv (Typ 0x{0:X2}), Partition 2 Typ 0x{1:X2}.' -f $pt[0].Type, $pt[1].Type) 'OK'
}

function Get-TcSettingsText {
    <# Einstellungen fuer Zusammenfassungen (ohne Passwoerter). #>
    param([Parameter(Mandatory)]$Cfg)
    $cisco = Test-TcCiscoEnabled $Cfg
    (@(
        "Cisco VPN:     $(if ($cisco) { 'ja - ' + (Split-Path -Leaf $Cfg.CiscoPackage) + ' / ' + (Split-Path -Leaf $Cfg.CiscoProfile) } else { 'nicht gewaehlt (Kiosk verbindet direkt per RDP)' })",
        "VPN-Adresse:   $(if ($cisco) { $Cfg.VpnAddress } else { '-' })",
        "RDP:           $($Cfg.RdpServer)  Domaene: $(if ($Cfg.RdpDomain) { $Cfg.RdpDomain } else { '(keine)' })  Client: $($Cfg.RdpClient)",
        "RDP-Anmeldung: $(Get-TcRdpLoginText $Cfg)",
        "Zertifikat:    $(if (Test-TcFlag $Cfg 'RdpCertIgnore') { 'WIRD NICHT GEPRUEFT - ein fremdes Geraet koennte sich als Firmen-PC ausgeben' } else { 'beim ersten Verbinden gemerkt, Aenderung muss bestaetigt werden' })",
        (@(if (@(Get-TcRdpExtra $Cfg).Count) {
            "Verbindungen:  $(@(Get-TcRdpConnections $Cfg).Count) - Auswahlliste vor jeder Anmeldung (oben: Verbindung 1)"
            foreach ($c in @(Get-TcRdpConnections $Cfg | Where-Object { $_.Nr -gt 1 })) { "               $(Get-TcRdpConnText $c)" }
        }) -join "`n"),
        'Ende:          Report 10 Minuten am Bildschirm, danach schaltet sich das Geraet AUS',
        'Passwoerter:   admin + user nur als SHA-512-crypt (100000 Runden)',
        "Schutz:        $(if ($Cfg.ProtectInstalled) { 'bereits installierte Thin Clients werden NICHT automatisch neu installiert' } else { 'AUS - jeder Start vom Stick installiert neu' })",
        "Rueckfrage:    $(if (Test-TcFlagOn $Cfg 'WipeConfirm') { 'ist die Platte nicht leer, wird vor dem Loeschen ein Zufallscode verlangt' } else { 'AUS - auch eine nicht leere Platte wird nach 15 s Warnung OHNE Eingabe geloescht' })",
        "Terminal:      $(if (Test-TcFlag $Cfg 'LockTerminal') { 'fuer den Kiosk-Benutzer "user" gesperrt' } else { 'NICHT gesperrt - "user" kann ein Terminal oeffnen (Strg+Alt+T)' })",
        "Nur-Lesen:     $(if (Test-TcFlag $Cfg 'ReadOnlyMode') { 'EIN - Aenderungen am Thin Client sind nach jedem Neustart weg, KEINE automatischen Updates' } else { 'aus' })",
        "Updates:       $(if (Test-TcFlag $Cfg 'InstallUpdates') { 'bei der Installation einspielen (ca. 7 Minuten laenger)' } else { 'NICHT bei der Installation - spaeter ueber die Uebersichtsseite (Knopf Updates)' })",
        "Fernwartung:   $(Get-TcVncText $Cfg)",
        "Fernzugang:    $(Get-TcTailscaleText $Cfg)"
    ) | Where-Object { $_ }) -join "`n"
}

# =============================================================================
#  Stick-Dateien schreiben (gemeinsam fuer Neubau und "Stick verwalten")
# =============================================================================
function Get-TcSourceId {
    <# Autoinstall-Source-ID aus casper/install-sources.yaml der Boot-Partition (keine Annahme). #>
    param([Parameter(Mandatory)][string]$BootRoot)
    $srcYaml = Get-Content -LiteralPath (Join-Path $BootRoot 'casper\install-sources.yaml') -Raw
    $ids = [regex]::Matches($srcYaml, '(?m)^\s*id:\s*(\S+)\s*$') | ForEach-Object { $_.Groups[1].Value }
    if ($ids -contains 'xubuntu-desktop') { return 'xubuntu-desktop' }
    throw "Source-ID 'xubuntu-desktop' nicht im ISO gefunden (vorhanden: $($ids -join ', '))."
}

function Write-TcBootFiles {
    <# Boot-Partition: grub.cfg, autoinstall.yaml, md5sum.txt und (falls vorhanden) tcbios\grub\grub.cfg.
       Gibt den Text von autoinstall.yaml zurueck. #>
    param([Parameter(Mandatory)][string]$BootRoot, [Parameter(Mandatory)][string]$SrcDir, [Parameter(Mandatory)]$Cfg,
          [Parameter(Mandatory)][string]$BuildId, [Parameter(Mandatory)][string]$SourceId, [Parameter(Mandatory)][string]$AdminHash)
    $grub = (Get-Content -LiteralPath (Join-Path $SrcDir 'grub\grub.cfg') -Raw).Replace('@@BUILD_ID@@', $BuildId).Replace('@@PROTECT_INSTALLED@@', $(if ($Cfg.ProtectInstalled) { '1' } else { '0' }))
    Write-TcLfFile -Path (Join-Path $BootRoot 'boot\grub\grub.cfg') -Text $grub
    # md5sum.txt: Zeile fuer die geaenderte grub.cfg entfernen, damit die Medienpruefung nicht
    # anschlaegt. Kein MD5 berechnen: Mit FIPS-Modus (Firmen-PCs) wirft .NET bei MD5 eine
    # Ausnahme (Rueckmeldung 2026-12-10, "nicht Teil der FIPS-ueberprueften ... Algorithmen").
    $md5Path = Join-Path $BootRoot 'md5sum.txt'
    if (Test-Path -LiteralPath $md5Path) {
        Write-TcLfFile -Path $md5Path -Text (Remove-TcMd5Entry -Text ([IO.File]::ReadAllText($md5Path)) -RelPath './boot/grub/grub.cfg')
    }
    $pkgs = @('openssh-server', 'unattended-upgrades', 'zenity', 'x11-xserver-utils', 'tigervnc-scraping-server')   # VNC immer (spaeter einschaltbar)
    if ($Cfg.RdpClient -eq 'remmina') { $pkgs += 'remmina', 'remmina-plugin-rdp' } else { $pkgs += 'freerdp3-x11' }
    $ai = (Get-Content -LiteralPath (Join-Path $SrcDir 'autoinstall\autoinstall.yaml') -Raw).
        Replace('@@SOURCE_ID@@', $SourceId).
        Replace('@@ADMIN_HASH@@', $AdminHash).
        Replace('@@PACKAGES@@', (($pkgs | ForEach-Object { "    - $_" }) -join "`n"))
    if ($ai -match '@@') { throw 'Nicht ersetzte Platzhalter in autoinstall.yaml.' }
    Write-TcLfFile -Path (Join-Path $BootRoot 'autoinstall.yaml') -Text $ai
    if (Test-Path -LiteralPath (Join-Path $BootRoot 'tcbios\grub')) {
        Write-TcLfFile -Path (Join-Path $BootRoot 'tcbios\grub\grub.cfg') -Text ([IO.File]::ReadAllText((Join-Path $SrcDir 'grub\grub-bios.cfg')))
    }
    Write-TcLog 'Boot-Partition: grub.cfg (Timeout 0, autoinstall), autoinstall.yaml, md5sum.txt geschrieben.' 'OK'
    return $ai
}

function Copy-TcBuilder {
    <# Kopie des Builders nach TCDATA\builder (fuer Stick-verwalten.cmd, auch ohne Internet). Erst in
       builder.neu, dann austauschen. Laeuft der Builder schon von dort, bleibt die Kopie, wie sie ist. #>
    param([Parameter(Mandatory)][string]$From, [Parameter(Mandatory)][string]$DataRoot)
    $dst = Join-Path $DataRoot 'builder'
    if ([IO.Path]::GetFullPath($From).TrimEnd('\') -ieq [IO.Path]::GetFullPath($dst).TrimEnd('\')) { return }
    $tmp = Join-Path $DataRoot 'builder.neu'
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
    New-Item -ItemType Directory -Path $tmp -Force | Out-Null
    foreach ($f in 'Build-ThinClientStick.ps1', 'LICENSE', 'LICENSING.md', 'THIRD_PARTY_NOTICES.md', 'CHANGELOG.md') {
        $p = Join-Path $From $f
        if (Test-Path -LiteralPath $p) { Copy-Item -LiteralPath $p -Destination $tmp -Force }
    }
    Copy-Item -LiteralPath (Join-Path $From 'src') -Destination $tmp -Recurse -Force
    if (-not (Test-Path -LiteralPath (Join-Path $tmp 'Build-ThinClientStick.ps1'))) { throw 'Builder-Kopie unvollstaendig.' }
    if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
    Rename-Item -LiteralPath $tmp -NewName 'builder'
}

function Write-TcDataFiles {
    <# Daten-Partition: autoinstall\ (thinclient.conf, rdp-autologin, build-id), payload\, LIESMICH.txt,
       Thin-Clients-Uebersicht.cmd, Stick-verwalten.cmd, builder\. reports\ bleibt unberuehrt.
       Skript-Ordner werden vorher geleert: late.sh installiert jedes thinclient-*.sh, Dateien einer
       aelteren Version duerfen nicht liegen bleiben. #>
    param([Parameter(Mandatory)][string]$DataRoot, [Parameter(Mandatory)][string]$SrcDir, [Parameter(Mandatory)]$Cfg,
          [Parameter(Mandatory)][string]$BuildId, [Parameter(Mandatory)][string]$XubuntuVersion,
          [Parameter(Mandatory)][string]$UserHash, [Parameter(Mandatory)][string]$AdminHash,
          [AllowNull()][AllowEmptyString()][string]$RdpPwB64, [Parameter(Mandatory)][string]$AutoinstallText)
    $cisco = Test-TcCiscoEnabled $Cfg
    $auto = (Get-TcRdpLogin $Cfg) -eq 'auto'
    if ($auto -and -not $RdpPwB64) { throw 'Automatische RDP-Anmeldung ohne Passwort.' }
    $conf = New-TcConfText -Cfg $Cfg -BuildId $BuildId -XubuntuVersion $XubuntuVersion -UserHash $UserHash -AdminHash $AdminHash
    Write-TcLfFile -Path (Join-Path $DataRoot 'autoinstall\thinclient.conf') -Text ($conf + "`n")
    $rdpFile = Join-Path $DataRoot 'autoinstall\rdp-autologin'
    if ($auto) {
        Write-TcLfFile -Path $rdpFile -Text "$RdpPwB64`n"
        Write-TcLog 'Automatische RDP-Anmeldung: Windows-Passwort liegt auf dem Stick (autoinstall\rdp-autologin) und danach auf jedem Thin Client. Stick sicher verwahren!' 'WARN'
    } elseif (Test-Path -LiteralPath $rdpFile) {
        Remove-Item -LiteralPath $rdpFile -Force
        Write-TcLog 'Automatische RDP-Anmeldung aus: autoinstall\rdp-autologin vom Stick geloescht.' 'OK'
    }
    # Weitere Verbindungen (ab v0.4.1): rdp-autologin-<n>, Base64 von Get-TcCfgHashes. Dateien
    # nicht (mehr) gewaehlter Verbindungen loeschen.
    $conns = @(Get-TcRdpConnections $Cfg)
    for ($n = 2; $n -le 9; $n++) {
        $xf = Join-Path $DataRoot "autoinstall\rdp-autologin-$n"
        $c = $conns | Where-Object { $_.Nr -eq $n }
        if ($c -and $c.Login -eq 'auto') {
            if (-not $c.PasswordB64) { throw "Automatische RDP-Anmeldung (Verbindung $n) ohne Passwort." }
            Write-TcLfFile -Path $xf -Text "$($c.PasswordB64)`n"
            Write-TcLog "Automatische RDP-Anmeldung (Verbindung $n): Windows-Passwort liegt auf dem Stick (autoinstall\rdp-autologin-$n) und danach auf jedem Thin Client. Stick sicher verwahren!" 'WARN'
        } elseif (Test-Path -LiteralPath $xf) {
            Remove-Item -LiteralPath $xf -Force
            Write-TcLog "Automatische RDP-Anmeldung (Verbindung $n) aus: autoinstall\rdp-autologin-$n vom Stick geloescht." 'OK'
        }
    }
    # Fernzugang (ab v0.8.0): Auth-Key nur, wenn gewaehlt; sonst vom Stick loeschen
    $tsFile = Join-Path $DataRoot 'autoinstall\tailscale-authkey'
    $ts = Test-TcFlag $Cfg 'TailscaleEnabled'
    if ($ts) {
        $tk = (Get-TcCfgValue $Cfg 'TailscaleAuthKey').Trim()
        if (-not $tk) { throw 'Fernzugang ueber Tailscale ohne Auth-Key.' }
        Write-TcLfFile -Path $tsFile -Text "$tk`n"
        Write-TcLog 'Fernzugang: Tailscale-Auth-Key liegt auf dem Stick (autoinstall\tailscale-authkey). Wer ihn hat, kann bis zum Ablauf Geraete mit diesem Tag im Tailnet anmelden. Stick sicher verwahren!' 'WARN'
    } elseif (Test-Path -LiteralPath $tsFile) {
        Remove-Item -LiteralPath $tsFile -Force
        Write-TcLog 'Fernzugang aus: autoinstall\tailscale-authkey vom Stick geloescht.' 'OK'
    }
    Write-TcLfFile -Path (Join-Path $DataRoot 'autoinstall\build-id') -Text "$BuildId`n"
    Write-TcLfFile -Path (Join-Path $DataRoot 'autoinstall\autoinstall.yaml.INFO-KOPIE') -Text ("# INFO-KOPIE. Wirksam ist /autoinstall.yaml auf der Boot-Partition TCBOOT.`n" + $AutoinstallText)

    foreach ($sub in 'scripts', 'kiosk', 'xfconf') {
        $d = Join-Path $DataRoot "payload\$sub"
        if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force }
        Get-ChildItem -LiteralPath (Join-Path $SrcDir "payload\$sub") -File | ForEach-Object {
            Copy-TcLfFile -Source $_.FullName -Destination (Join-Path $d $_.Name)
        }
    }
    # Windows-Dateien (CRLF bleibt erhalten): Uebersicht und Verwalten
    $wd = Join-Path $DataRoot 'payload\windows'
    if (Test-Path -LiteralPath $wd) { Remove-Item -LiteralPath $wd -Recurse -Force }
    New-Item -ItemType Directory -Path $wd -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $SrcDir 'windows\Thin-Clients-Uebersicht.ps1') -Destination $wd -Force
    # Werkzeug fuer den Knopf RDP (die Uebersicht schickt es mit, auch an aeltere Geraete); LF wie alle Linux-Dateien
    Copy-TcLfFile -Source (Join-Path $SrcDir 'payload\scripts\thinclient-rdp.sh') -Destination (Join-Path $wd 'thinclient-rdp.sh')
    Copy-TcLfFile -Source (Join-Path $SrcDir 'payload\scripts\thinclient-vnc.sh') -Destination (Join-Path $wd 'thinclient-vnc.sh')   # Knopf Bildschirm
    Copy-Item -LiteralPath (Join-Path $SrcDir 'windows\Thin-Clients-Uebersicht.cmd') -Destination $DataRoot -Force
    Copy-Item -LiteralPath (Join-Path $SrcDir 'windows\Stick-verwalten.cmd') -Destination $DataRoot -Force
    New-Item -ItemType Directory -Path (Join-Path $DataRoot 'reports') -Force | Out-Null

    # Cisco: genau Paket + Profil der Einstellungen; liegen sie schon auf dem Stick, bleiben sie
    $cdir = Join-Path $DataRoot 'payload\cisco'
    if ($cisco) {
        $cfull = [IO.Path]::GetFullPath($cdir).TrimEnd('\')
        $files = @($Cfg.CiscoPackage, $Cfg.CiscoProfile)
        $keep = @($files | Where-Object { ([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($_))).TrimEnd('\') -ieq $cfull } | ForEach-Object { Split-Path -Leaf $_ })
        New-Item -ItemType Directory -Path $cdir -Force | Out-Null
        Get-ChildItem -LiteralPath $cdir -File | Where-Object { $keep -notcontains $_.Name } | Remove-Item -Force
        foreach ($f in $files) { if ($keep -notcontains (Split-Path -Leaf $f)) { Copy-Item -LiteralPath $f -Destination $cdir -Force } }
    } elseif (Test-Path -LiteralPath $cdir) {
        Remove-Item -LiteralPath $cdir -Recurse -Force
        Write-TcLog 'Cisco nicht mehr gewaehlt: payload\cisco vom Stick geloescht.' 'OK'
    }
    Copy-TcBuilder -From $script:TcRoot -DataRoot $DataRoot
    Write-TcReadme -DataRoot $DataRoot -BuildId $BuildId -XubuntuVersion $XubuntuVersion -AutoLogin $auto -Tailscale $ts
}

# =============================================================================
#  Stick verwalten: Einstellungen lesen, Boot-Partition einbinden, neu schreiben
# =============================================================================
function ConvertTo-TcDataRoot {
    <# "E:", "E:\", "E:\." -> "E:\"; andere Pfade (Tests) -> voller Pfad mit \ am Ende. #>
    param([Parameter(Mandatory)][string]$Path)
    if ($Path -match '^([A-Za-z]):(\\\.?)?$') { return "$($Matches[1].ToUpper()):\" }
    return ([IO.Path]::GetFullPath($Path).TrimEnd('\') + '\')
}

function ConvertFrom-TcConfText {
    <# thinclient.conf (KEY='wert', Bash-Quoting von New-TcConfText) -> Hashtable. #>
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    $h = @{}
    foreach ($line in ($Text -split "`r?`n")) {
        $m = [regex]::Match($line, '^(TC_[A-Z0-9_]+)=(.*)$')
        if (-not $m.Success) { continue }
        $v = $m.Groups[2].Value
        if ($v.Length -ge 2 -and $v.StartsWith("'") -and $v.EndsWith("'")) { $v = $v.Substring(1, $v.Length - 2).Replace("'\''", "'") }
        $h[$m.Groups[1].Value] = $v
    }
    return $h
}

function Read-TcStickSettings {
    <# Einstellungen eines vorhandenen Sticks (TCDATA) als Konfiguration wie aus der GUI. Passwoerter
       nur als Hash; das Windows-Passwort der automatischen Anmeldung bleibt Base64 (RdpPasswordB64).
       Mit -ConfText/-RdpB64 aus einer Sicherung statt vom Stick. #>
    param([Parameter(Mandatory)][string]$DataRoot, [string]$ConfText, [AllowNull()][AllowEmptyString()][string]$RdpB64,
          [hashtable]$ExtraB64, [AllowNull()][AllowEmptyString()][string]$TsKey)
    if (-not $ConfText) {
        $cf = Join-Path $DataRoot 'autoinstall\thinclient.conf'
        if (-not (Test-Path -LiteralPath $cf)) { throw "Keine Stick-Konfiguration gefunden: $cf" }
        $ConfText = [IO.File]::ReadAllText($cf)
    }
    if (-not $PSBoundParameters.ContainsKey('RdpB64')) {
        $rf = Join-Path $DataRoot 'autoinstall\rdp-autologin'
        $RdpB64 = if (Test-Path -LiteralPath $rf) { ([IO.File]::ReadAllText($rf)).Trim() } else { '' }
    }
    if (-not $PSBoundParameters.ContainsKey('TsKey')) {
        $tf = Join-Path $DataRoot 'autoinstall\tailscale-authkey'
        $TsKey = if (-not $PSBoundParameters.ContainsKey('ConfText') -and (Test-Path -LiteralPath $tf)) { ([IO.File]::ReadAllText($tf)).Trim() } else { '' }
    }
    $c = ConvertFrom-TcConfText $ConfText
    $get = { param($k, $d) if ($c.ContainsKey($k)) { [string]$c[$k] } else { [string]$d } }
    $bool = { param($k, $d) $v = & $get $k ''; if ($v -eq '') { [bool]$d } else { $v -match '^(true|1)$' } }
    foreach ($k in 'TC_ADMIN_HASH', 'TC_USER_HASH', 'TC_RDP_SERVER') { if (-not (& $get $k '')) { throw "thinclient.conf unvollstaendig: $k fehlt." } }
    $client = (& $get 'TC_RDP_CLIENT' 'freerdp').ToLower()
    $login = & $get 'TC_RDP_LOGIN' ''
    if (-not $login) { $login = if ($client -eq 'remmina') { 'manual' } else { 'remember' } }
    $cisco = & $bool 'TC_CISCO_ENABLED' ([bool](& $get 'TC_CISCO_FILE' ''))
    $cdir = Join-Path $DataRoot 'payload\cisco'
    $buildId = & $get 'TC_BUILD_ID' ''
    $bf = Join-Path $DataRoot 'autoinstall\build-id'
    if (-not $PSBoundParameters.ContainsKey('ConfText') -and (Test-Path -LiteralPath $bf)) { $buildId = ([IO.File]::ReadAllText($bf)).Trim() }
    # Weitere RDP-Verbindungen (ab v0.4.1). Passwoerter aus rdp-autologin-<n> (bzw. aus der Sicherung).
    $count = 1; if ((& $get 'TC_RDP_COUNT' '1') -match '^[1-9]$') { $count = [int](& $get 'TC_RDP_COUNT' '1') }
    $extra = @()
    for ($n = 2; $n -le $count; $n++) {
        $k = "TC_RDP${n}_"
        $xb = ''
        if ($ExtraB64) { if ($ExtraB64.ContainsKey($n)) { $xb = [string]$ExtraB64[$n] } }
        elseif (-not $PSBoundParameters.ContainsKey('ConfText')) {
            $xf = Join-Path $DataRoot "autoinstall\rdp-autologin-$n"
            if (Test-Path -LiteralPath $xf) { $xb = ([IO.File]::ReadAllText($xf)).Trim() }
        }
        $extra += [pscustomobject]@{
            RdpName = & $get "${k}NAME" ''; RdpServer = & $get "${k}SERVER" ''; RdpDomain = & $get "${k}DOMAIN" ''
            RdpLogin = & $get "${k}LOGIN" ''; RdpUser = & $get "${k}USER" ''; RdpPassword = ''; RdpPasswordB64 = $xb
            RdpCertIgnore = & $bool "${k}CERT_IGNORE" $false
        }
    }
    [pscustomobject]@{
        RdpName = & $get 'TC_RDP_NAME' ''; RdpExtra = $extra
        DiskNumber = $null; DiskSizeBytes = $null
        RdpServer = & $get 'TC_RDP_SERVER' ''; RdpDomain = & $get 'TC_RDP_DOMAIN' ''; RdpClient = $client
        RdpLogin = $login; RdpUser = & $get 'TC_RDP_USER' ''; RdpPassword = ''; RdpPasswordB64 = [string]$RdpB64
        RdpCertIgnore = & $bool 'TC_RDP_CERT_IGNORE' $false
        AdminPassword = $null; UserPassword = $null
        AdminPasswordHash = & $get 'TC_ADMIN_HASH' ''; UserPasswordHash = & $get 'TC_USER_HASH' ''
        CiscoEnabled = $cisco; VpnAddress = & $get 'TC_VPN_ADDRESS' ''
        CiscoPackage = $(if ($cisco -and (& $get 'TC_CISCO_FILE' '')) { Join-Path $cdir (& $get 'TC_CISCO_FILE' '') } else { '' })
        CiscoProfile = $(if ($cisco -and (& $get 'TC_CISCO_PROFILE' '')) { Join-Path $cdir (& $get 'TC_CISCO_PROFILE' '') } else { '' })
        ProtectInstalled = & $bool 'TC_PROTECT_INSTALLED' $true
        WipeConfirm = & $bool 'TC_WIPE_CONFIRM' $true   # fehlt (vor v0.4.5) -> an
        LockTerminal = & $bool 'TC_LOCK_TERMINAL' $true
        ReadOnlyMode = & $bool 'TC_READONLY' $false
        InstallUpdates = & $bool 'TC_INSTALL_UPDATES' $true   # Sticks vor v0.4.0 haben immer aktualisiert
        VncEnabled = & $bool 'TC_VNC' $true; VncConsent = & $bool 'TC_VNC_CONSENT' $true   # fehlt (vor v0.4.3) -> an
        TailscaleEnabled = & $bool 'TC_TAILSCALE' $false; TailscaleServer = & $get 'TC_TAILSCALE_SERVER' ''   # fehlt (vor v0.8.0) -> aus
        TailscaleTags = & $get 'TC_TAILSCALE_TAGS' 'tag:thinclient'; TailscaleAuthKey = [string]$TsKey
        BuildId = $buildId; BuildDate = & $get 'TC_BUILD_DATE' ''
        BuilderVersion = & $get 'TC_BUILDER_VERSION' '?'; XubuntuVersion = & $get 'TC_XUBUNTU_VERSION' '?'
    }
}

function Get-TcStickDisk {
    <# Datentraeger eines vorhandenen Sticks ueber die TCDATA-Partition. Nur USB oder virtuelle Test-Platte,
       nie Boot-/Systemplatte. #>
    param([Parameter(Mandatory)][string]$DataRoot)
    if ($DataRoot -notmatch '^[A-Za-z]:\\$') { throw "Kein Laufwerk: $DataRoot" }
    $p = Get-Partition -DriveLetter $DataRoot[0] -ErrorAction Stop
    $d = Get-Disk -Number $p.DiskNumber
    if ($d.IsBoot -or $d.IsSystem -or [string]$d.BusType -notin 'USB', 'File Backed Virtual') {
        throw "Laufwerk $DataRoot liegt nicht auf einem USB-Stick (Datentraeger $($d.Number), $($d.BusType)) - Abbruch."
    }
    return $d
}

function Get-TcSticks {
    <# Angeschlossene Thin-Client-Sticks: Volumes "TCDATA" mit autoinstall\thinclient.conf. #>
    @(Get-Volume -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter -and $_.FileSystemLabel -eq 'TCDATA' } | Sort-Object DriveLetter | ForEach-Object {
            $root = "$($_.DriveLetter):\"
            if (Test-Path -LiteralPath (Join-Path $root 'autoinstall\thinclient.conf')) {
                try {
                    $d = Get-TcStickDisk $root
                    $s = Read-TcStickSettings $root
                    $n = @(Get-ChildItem -LiteralPath (Join-Path $root 'reports') -Directory -ErrorAction SilentlyContinue).Count
                    [pscustomobject]@{
                        DataRoot = $root; DiskNumber = [int]$d.Number; Settings = $s; Reports = $n
                        Display = ('{0}  {1} ({2:N1} GB) - Xubuntu {3}, Builder v{4}, {5} Gerät(e) in reports' -f $root, ($d.FriendlyName -replace '\s+', ' ').Trim(), ($d.Size / 1GB), $s.XubuntuVersion, $s.BuilderVersion, $n)
                    }
                } catch { Write-TcLog "$root`: $($_.Exception.Message)" 'WARN' }
            }
        })
}

function Invoke-TcDiskpart {
    param([Parameter(Mandatory)][string[]]$Lines)
    $dp = Join-Path (Get-Item -LiteralPath $env:TEMP).FullName ('tc-dp-' + [guid]::NewGuid().ToString('N') + '.txt')
    Set-Content -LiteralPath $dp -Encoding ASCII -Value $Lines
    $out = & diskpart.exe /s $dp 2>&1; $rc = $LASTEXITCODE; [IO.File]::Delete($dp)
    return [pscustomobject]@{ Rc = $rc; Text = (($out | Where-Object { $_ }) -join ' | ') }
}

function Mount-TcBootPartition {
    <# Gibt der Boot-Partition (TCBOOT, als EFI-Systempartition ausgeblendet) voruebergehend einen
       Laufwerksbuchstaben und prueft, dass sie zu diesem Stick gehoert (.disk\tcboot-<Build-ID>).
       Erst Add-PartitionAccessPath; klappt das nicht, Typ kurz auf FAT32 (0x0C) wie beim Bau. #>
    param([Parameter(Mandatory)][int]$DiskNumber, [Parameter(Mandatory)][string]$BuildId)
    $p1 = Get-Partition -DiskNumber $DiskNumber | Sort-Object Offset | Select-Object -First 1
    $m = [pscustomobject]@{ DiskNumber = $DiskNumber; PartitionNumber = [int]$p1.PartitionNumber; Root = $null; Added = $false; TypeChanged = $false
        Mbr = (Get-TcDiskBytes -DiskNumber $DiskNumber -Offset 0 -Count 512) }
    if ([char]::IsLetter([char]$p1.DriveLetter)) { $m.Added = $true }   # war sichtbar -> am Ende trotzdem ausblenden
    else {
        try {
            Add-PartitionAccessPath -DiskNumber $DiskNumber -PartitionNumber $p1.PartitionNumber -AssignDriveLetter -ErrorAction Stop
            $m.Added = $true
        } catch { Write-TcLog "Add-PartitionAccessPath: $($_.Exception.Message)" }
        Start-Sleep -Seconds 2
        $p1 = Get-Partition -DiskNumber $DiskNumber -PartitionNumber $m.PartitionNumber
        if (-not [char]::IsLetter([char]$p1.DriveLetter)) {
            $r = Invoke-TcDiskpart @("select disk $DiskNumber", "select partition $($m.PartitionNumber)", 'set id=0c override', 'assign')
            Write-TcLog "diskpart (Boot-Partition einbinden): Code $($r.Rc)"
            $m.Added = $true; $m.TypeChanged = $true
            Start-Sleep -Seconds 3; Update-HostStorageCache
            $p1 = Get-Partition -DiskNumber $DiskNumber -PartitionNumber $m.PartitionNumber
        }
        if (-not [char]::IsLetter([char]$p1.DriveLetter)) { Dismount-TcBootPartition $m; throw 'Die Boot-Partition des Sticks hat keinen Laufwerksbuchstaben bekommen.' }
    }
    $m.Root = "$($p1.DriveLetter):\"
    Write-TcLog "Boot-Partition eingebunden als $($m.Root)$(if ($m.TypeChanged) { ' (Typ voruebergehend 0x0C)' })"
    if (-not (Test-Path -LiteralPath (Join-Path $m.Root ".disk\tcboot-$BuildId"))) {
        Dismount-TcBootPartition $m
        throw "Die Boot-Partition gehoert nicht zu diesem Stick (Markierung tcboot-$BuildId fehlt) - Abbruch."
    }
    return $m
}

function Dismount-TcBootPartition {
    <# Laufwerksbuchstaben wieder entfernen (TCBOOT ist immer versteckt), Typ zurueck auf EFI-
       Systempartition, MBR pruefen. Erst Remove-PartitionAccessPath, sonst diskpart (Text ins Log). #>
    param([Parameter(Mandatory)]$Mount)
    $p1 = Get-Partition -DiskNumber $Mount.DiskNumber -PartitionNumber $Mount.PartitionNumber
    if ([char]::IsLetter([char]$p1.DriveLetter)) {
        $L = [char]$p1.DriveLetter
        Write-VolumeCache -DriveLetter $L -ErrorAction SilentlyContinue
        try { Remove-PartitionAccessPath -DiskNumber $Mount.DiskNumber -PartitionNumber $Mount.PartitionNumber -AccessPath "${L}:\" -ErrorAction Stop }
        catch { Write-TcLog "Remove-PartitionAccessPath: $($_.Exception.Message)" }
        Start-Sleep -Seconds 2
        $p1 = Get-Partition -DiskNumber $Mount.DiskNumber -PartitionNumber $Mount.PartitionNumber
        if ([char]::IsLetter([char]$p1.DriveLetter)) {
            $r = Invoke-TcDiskpart @("select disk $($Mount.DiskNumber)", "select partition $($Mount.PartitionNumber)", "remove letter=$L")
            Write-TcLog "diskpart (Buchstabe entfernen): Code $($r.Rc) $($r.Text)"
            Start-Sleep -Seconds 2
            $p1 = Get-Partition -DiskNumber $Mount.DiskNumber -PartitionNumber $Mount.PartitionNumber
        }
        if ([char]::IsLetter([char]$p1.DriveLetter)) { Write-TcLog "Boot-Partition hat noch den Buchstaben $($p1.DriveLetter): - bitte den Stick auswerfen (Dateien sind geschrieben)." 'WARN' }
        else { Write-TcLog 'Boot-Partition wieder ausgeblendet.' 'OK' }
    }
    if ($Mount.TypeChanged) {
        $r = Invoke-TcDiskpart @("select disk $($Mount.DiskNumber)", "select partition $($Mount.PartitionNumber)", 'set id=ef override')
        Write-TcLog "diskpart (Typ zurueck auf 0xEF): Code $($r.Rc)"
        Start-Sleep -Seconds 2
    }
    Assert-TcMbrIntact -DiskNumber $Mount.DiskNumber -Mbr $Mount.Mbr
}

function Get-TcRequiredSrc {
    @('autoinstall\autoinstall.yaml', 'grub\grub.cfg', 'grub\grub-bios.cfg', 'grub\grub-bios-early.cfg', 'payload\scripts\early.sh', 'payload\scripts\late.sh', 'payload\scripts\progress.sh', 'payload\scripts\thinclient-rdp.sh', 'payload\scripts\thinclient-vnc.sh',
      'windows\Thin-Clients-Uebersicht.ps1', 'windows\Thin-Clients-Uebersicht.cmd', 'windows\Stick-verwalten.cmd')
}

function Get-TcCfgHashes {
    <# Hashes fuer admin/user (neues Passwort -> neuer Hash, sonst bisheriger) und das Base64-Passwort der
       automatischen RDP-Anmeldung. Leert die Klartext-Felder. #>
    param([Parameter(Mandatory)]$Cfg)
    if (-not (Test-TcSha512Crypt)) { throw 'SHA-512-crypt-Selbsttest fehlgeschlagen - Abbruch.' }
    $admin = if ($Cfg.AdminPassword) { New-TcPasswordHash $Cfg.AdminPassword } else { Get-TcCfgValue $Cfg 'AdminPasswordHash' }
    $user = if ($Cfg.UserPassword) { New-TcPasswordHash $Cfg.UserPassword } else { Get-TcCfgValue $Cfg 'UserPasswordHash' }
    $Cfg.AdminPassword = $null; $Cfg.UserPassword = $null
    foreach ($h in $admin, $user) { if ($h -notmatch '^\$6\$(rounds=\d+\$)?[./0-9A-Za-z]{1,16}\$[./0-9A-Za-z]{86}$') { throw 'Ungueltiger Passwort-Hash.' } }
    $b64 = $null
    if ((Get-TcRdpLogin $Cfg) -eq 'auto') {
        $pw = Get-TcCfgValue $Cfg 'RdpPassword'
        $b64 = if ($pw) { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($pw)) } else { Get-TcCfgValue $Cfg 'RdpPasswordB64' }
        if (-not $b64) { throw 'Automatische RDP-Anmeldung: Passwort fehlt.' }
    }
    if ($Cfg.PSObject.Properties['RdpPassword']) { $Cfg.RdpPassword = $null }
    # Weitere Verbindungen (ab v0.4.1): Base64 bleibt am Objekt (RdpPasswordB64), Klartext wird geleert
    foreach ($c in @(Get-TcRdpConnections $Cfg | Where-Object { $_.Nr -gt 1 })) {
        $x = $c.Source; $xb = ''
        if ($c.Login -eq 'auto') {
            $xb = if ($c.Password) { [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($c.Password)) } else { $c.PasswordB64 }
            if (-not $xb) { throw "Automatische RDP-Anmeldung (Verbindung $($c.Nr)): Passwort fehlt." }
        }
        $x | Add-Member -NotePropertyName RdpPasswordB64 -NotePropertyValue $xb -Force
        $x | Add-Member -NotePropertyName RdpPassword -NotePropertyValue $null -Force
    }
    return [pscustomobject]@{ Admin = $admin; User = $user; RdpB64 = $b64 }
}

function Invoke-TcStickUpdate {
    <# Schreibt Einstellungen, Skripte und Builder-Kopie auf einen VORHANDENEN Stick neu. ISO-Inhalt,
       Build-ID, Legacy-BIOS-Start und reports\ bleiben. Wirkt nur auf kuenftige Installationen. #>
    param([Parameter(Mandatory)][string]$DataRoot, [Parameter(Mandatory)]$Cfg)
    $DataRoot = ConvertTo-TcDataRoot $DataRoot
    if (-not (Test-TcAdmin)) { return Invoke-TcElevated -Call 'Invoke-TcStickUpdate -DataRoot $args[0] -Cfg $args[1]' -Arguments @($DataRoot, (ConvertTo-TcWorkerCfg $Cfg)) }
    $src = Join-Path $script:TcRoot 'src'
    foreach ($f in Get-TcRequiredSrc) { if (-not (Test-Path -LiteralPath (Join-Path $src $f))) { throw "Projektdatei fehlt: src\$f" } }
    $cur = Read-TcStickSettings $DataRoot
    if ($cur.BuildId -notmatch '^\d{8}-\d{6}-[0-9a-f]{6}$') { throw "Build-ID des Sticks ungueltig: '$($cur.BuildId)'" }
    Write-TcLog "Stick verwalten: $DataRoot, Build-ID $($cur.BuildId), Xubuntu $($cur.XubuntuVersion), Builder v$($cur.BuilderVersion) -> v$(Get-TcVersion)"
    Set-TcProgress 5 'Pruefe Einstellungen ...'
    $disk = Get-TcStickDisk $DataRoot
    if (-not $Cfg.PSObject.Properties['DiskNumber']) { $Cfg | Add-Member -NotePropertyName DiskNumber -NotePropertyValue $null }
    $Cfg.DiskNumber = [int]$disk.Number
    $errs = Test-TcConfig $Cfg      # gibt die Liste als EIN Objekt zurueck - nicht in @() packen
    if ($errs.Count) { throw ('Einstellungen ungueltig: ' + ($errs -join ' ')) }
    $h = Get-TcCfgHashes $Cfg
    Write-TcLog ('RDP-Anmeldung: {0}' -f (Get-TcRdpLoginText $Cfg))
    Set-TcProgress 20 'Binde Boot-Partition ein ...'
    $m = Mount-TcBootPartition -DiskNumber $disk.Number -BuildId $cur.BuildId
    try {
        $sourceId = Get-TcSourceId $m.Root
        Set-TcProgress 40 'Schreibe Boot-Partition ...'
        $ai = Write-TcBootFiles -BootRoot $m.Root -SrcDir $src -Cfg $Cfg -BuildId $cur.BuildId -SourceId $sourceId -AdminHash $h.Admin
        Set-TcProgress 60 'Schreibe Daten-Partition ...'
        Write-TcDataFiles -DataRoot $DataRoot -SrcDir $src -Cfg $Cfg -BuildId $cur.BuildId -XubuntuVersion $cur.XubuntuVersion -UserHash $h.User -AdminHash $h.Admin -RdpPwB64 $h.RdpB64 -AutoinstallText $ai
    } finally {
        Set-TcProgress 90 'Blende Boot-Partition aus ...'
        Dismount-TcBootPartition $m
    }
    Write-VolumeCache -DriveLetter $DataRoot[0] -ErrorAction SilentlyContinue
    Write-TcLog 'Stick aktualisiert.' 'OK'
    Set-TcProgress 100 'Fertig.'
    return @"
Stick aktualisiert ($DataRoot).

Builder:       v$($cur.BuilderVersion) -> v$(Get-TcVersion)
Xubuntu:       $($cur.XubuntuVersion) (unveraendert)
$(Get-TcSettingsText $Cfg)
Build-ID:      $($cur.BuildId) (unveraendert)

Gilt nur fuer kuenftige Installationen. Bereits installierte Thin Clients bleiben, wie sie sind.
"@
}

function New-TcPrivateTempDir {
    <# Ordner unter %TEMP%, den nur der aktuelle Benutzer lesen kann (fuer Schluessel und Sicherungen). #>
    param([string]$Prefix = 'tc', [switch]$AllowAdmins)
    $dir = Join-Path (Get-Item -LiteralPath $env:TEMP).FullName ($Prefix + '-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    & icacls.exe $dir /inheritance:r /grant:r "$($env:USERDOMAIN)\$($env:USERNAME):(OI)(CI)F" 2>$null | Out-Null
    if ($LASTEXITCODE) { & icacls.exe $dir /inheritance:r /grant:r "$($env:USERNAME):(OI)(CI)F" | Out-Null }
    # Erhoehter Hilfsprozess: Bestaetigt ein ANDERES Admin-Konto die UAC-Abfrage, muss es den Ordner lesen
    # koennen. Administratoren koennen ohnehin jeden Ordner uebernehmen - kein zusaetzliches Risiko.
    if ($AllowAdmins) { & icacls.exe $dir /grant '*S-1-5-32-544:(OI)(CI)F' 2>$null | Out-Null }
    return $dir
}

# =============================================================================
#  Adminrechte nur fuer das Schreiben auf den Stick (ab v0.5.0)
#  Fenster, Downloads und Einstellungen laufen ohne Adminrechte. Nur Invoke-TcBuild und
#  Invoke-TcStickUpdate (darueber auch Wiederherstellen, Neu bauen, neue Version anwenden) starten einen
#  erhoehten Hilfsprozess (-Worker). Uebergeben wird eine Kopie der Einstellungen OHNE Klartext-
#  Passwoerter (nur Hashes und Base64 wie auf dem Stick) in einem nur fuer den Benutzer lesbaren Ordner.
# =============================================================================
function Test-TcAdmin {
    if ($env:TC_TEST_ADMIN) { return $env:TC_TEST_ADMIN -eq '1' }       # nur fuer Tests
    return ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function ConvertTo-TcUncPath {
    <# Netzlaufwerk (z. B. Z:\...) -> \\server\freigabe\... Die erhoehte Sitzung kennt die Laufwerksbuchstaben
       des Benutzers nicht. Lokale Pfade und UNC-Pfade bleiben unveraendert. #>
    param([Parameter(Mandatory)][string]$Path)
    if ($Path -notmatch '^([A-Za-z]):(\\.*)?$') { return $Path }
    $letter = $Matches[1]; $rest = [string]$Matches[2]
    try { if (([IO.DriveInfo]"$($letter):\").DriveType -ne 'Network') { return $Path } } catch { return $Path }
    $d = Get-PSDrive -Name $letter -ErrorAction SilentlyContinue
    if ($d -and $d.DisplayRoot -match '^\\\\') { return ($d.DisplayRoot.TrimEnd('\') + $rest) }
    return $Path
}

function ConvertTo-TcWorkerCfg {
    <# Tiefe Kopie der Einstellungen fuer den Hilfsprozess: Klartext-Passwoerter durch Hashes ersetzt,
       Passwoerter der automatischen RDP-Anmeldung nur Base64 (wie sie ohnehin auf den Stick kommen). #>
    param([Parameter(Mandatory)]$Cfg)
    $c = $Cfg | ConvertTo-Json -Depth 8 | ConvertFrom-Json
    $h = Get-TcCfgHashes $c
    foreach ($p in @(@('AdminPasswordHash', $h.Admin), @('UserPasswordHash', $h.User), @('AdminPassword', $null), @('UserPassword', $null), @('RdpPassword', $null))) {
        $c | Add-Member -NotePropertyName $p[0] -NotePropertyValue $p[1] -Force
    }
    if ($h.RdpB64) { $c | Add-Member -NotePropertyName RdpPasswordB64 -NotePropertyValue $h.RdpB64 -Force }
    return $c
}

function Read-TcNewText {
    <# Liest neu angehaengten Text einer Datei ab Position $State.Pos (Datei darf gerade beschrieben werden). #>
    param([string]$Path, $State)
    if (-not (Test-Path -LiteralPath $Path)) { return '' }
    $fs = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try {
        if ($fs.Length -le $State.Pos) { return '' }
        [void]$fs.Seek($State.Pos, 'Begin')
        $buf = New-Object byte[] ($fs.Length - $State.Pos)
        $n = $fs.Read($buf, 0, $buf.Length)
        $text = [Text.Encoding]::UTF8.GetString($buf, 0, $n)
        $cut = $text.LastIndexOf("`n")              # nur ganze Zeilen weitergeben
        if ($cut -lt 0) { return '' }
        $State.Pos += [Text.Encoding]::UTF8.GetByteCount($text.Substring(0, $cut + 1))
        return $text.Substring(0, $cut + 1)
    } finally { $fs.Dispose() }
}

function Invoke-TcElevated {
    <# Fuehrt $Call ($args[0..] = $Arguments) in einem erhoehten Hilfsprozess aus und gibt dessen Ergebnis
       zurueck. Log und Fortschritt kommen laufend zurueck (Fenster bleibt aktuell). Fehler -> Ausnahme. #>
    param([Parameter(Mandatory)][string]$Call, [object[]]$Arguments = @())
    $dir = New-TcPrivateTempDir 'tc-admin' -AllowAdmins
    try {
        $vhdx = Get-Variable -Name VhdxPath -ValueOnly -ErrorAction SilentlyContinue
        $vsize = Get-Variable -Name VhdxSizeGB -ValueOnly -ErrorAction SilentlyContinue
        [pscustomobject]@{ Call = $Call; Args = $Arguments; TcRoot = (ConvertTo-TcUncPath $script:TcRoot)
            TcCacheDir = (ConvertTo-TcUncPath $script:TcCacheDir); TcLogDir = (ConvertTo-TcUncPath $script:TcLogDir)
            TcLogFile = $(if ($script:TcLogFile) { ConvertTo-TcUncPath $script:TcLogFile } else { $null })
            VhdxPath = $vhdx; VhdxSizeGB = $vsize } | Export-Clixml -LiteralPath (Join-Path $dir 'job.xml') -Depth 10
        $self = ConvertTo-TcUncPath (Join-Path $script:TcRoot 'Build-ThinClientStick.ps1')
        $argLine = "-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File `"$self`" -Worker `"$dir`""
        $exe = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
        Write-TcLog 'Fordere Adminrechte an (nur fuer das Schreiben auf den Stick) ...'
        try {
            if ($env:TC_ELEVATE_TEST -eq '1') { $p = Start-Process -FilePath $exe -ArgumentList $argLine -PassThru -WindowStyle Hidden }
            else { $p = Start-Process -FilePath $exe -ArgumentList $argLine -Verb RunAs -PassThru -WindowStyle Hidden }
        } catch { throw 'Adminrechte wurden nicht erteilt - am Stick wurde nichts geaendert.' }
        $logState = @{ Pos = 0L }; $logFile = Join-Path $dir 'log.txt'; $progFile = Join-Path $dir 'progress.txt'
        $relay = {
            foreach ($l in ((Read-TcNewText $logFile $logState) -split "`r?`n" | Where-Object { $_ })) {
                if ($script:TcSync) { $script:TcSync.Log.Enqueue($l) } else { Write-Host $l }
            }
            if (Test-Path -LiteralPath $progFile) {
                try { $pr = [IO.File]::ReadAllText($progFile) -split '\|', 2; if ($pr.Count -eq 2) { Set-TcProgress ([int]$pr[0]) $pr[1] } } catch { }
            }
        }
        while (-not $p.HasExited) { & $relay; Start-Sleep -Milliseconds 300 }
        & $relay
        $resFile = Join-Path $dir 'result.xml'
        if (-not (Test-Path -LiteralPath $resFile)) { throw "Der Vorgang mit Adminrechten endete ohne Ergebnis. Details siehe Log." }
        $res = Import-Clixml -LiteralPath $resFile
        if ($res.PSObject.Properties['LastDataRoot'] -and $res.LastDataRoot) { $script:TcLastDataRoot = [string]$res.LastDataRoot }
        if ($res.Error) { throw [string]$res.Error }
        return $res.Summary
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
}

function Invoke-TcWorker {
    <# Erhoehter Hilfsprozess: Auftrag lesen, ausfuehren, Log/Fortschritt/Ergebnis in den Auftragsordner. #>
    param([Parameter(Mandatory)][string]$Dir)
    if ($env:TC_ELEVATE_TEST -eq '1') { $env:TC_TEST_ADMIN = '1' }   # nur Tests: Hilfsprozess ohne UAC gilt als erhoeht
    $job = Import-Clixml -LiteralPath (Join-Path $Dir 'job.xml')
    $script:TcRoot = $job.TcRoot; $script:TcCacheDir = $job.TcCacheDir; $script:TcLogDir = $job.TcLogDir; $script:TcLogFile = $job.TcLogFile
    $logFile = Join-Path $Dir 'log.txt'; $progFile = Join-Path $Dir 'progress.txt'
    $a = @($job.Args)
    $first = $(if ($a.Count) { $a[0] } else { $null })
    $rest = $(if ($a.Count -gt 1) { @($a[1..($a.Count - 1)]) } else { @() })
    $vhdx = [string]$job.VhdxPath; $vsize = $(if ($job.VhdxSizeGB) { [int]$job.VhdxSizeGB } else { 16 })
    $bg = Start-TcBuildRunspace -Cfg $first -Call $job.Call -More $rest -VhdxPath $vhdx -VhdxSizeGB $vsize
    $s = $bg.Sync
    $flush = {
        $l = $null; $lines = New-Object Collections.Generic.List[string]
        while ($s.Log.TryDequeue([ref]$l)) { $lines.Add($l) }
        if ($lines.Count) { [IO.File]::AppendAllText($logFile, (($lines -join "`n") + "`n"), (New-Object Text.UTF8Encoding($false))) }
        [IO.File]::WriteAllText($progFile, ('{0}|{1}' -f [int]$s.Percent, $s.Status))
    }
    while (-not $s.Done) { & $flush; Start-Sleep -Milliseconds 300 }
    & $flush
    try { $bg.Ps.EndInvoke($bg.Handle) } catch { }
    $bg.Ps.Runspace.Close(); $bg.Ps.Dispose()
    [pscustomobject]@{ Error = $s.Error; Summary = $s.Summary; LastDataRoot = $s['LastDataRoot'] } | Export-Clixml -LiteralPath (Join-Path $Dir 'result.xml')
    if ($s.Error) { exit 1 } else { exit 0 }
}

# =============================================================================
#  Sicherung: ZIP im Speicher, AES-256-CBC + HMAC-SHA256, Schluessel per PBKDF2-SHA256
# =============================================================================
function Get-TcBackupKeys {
    param([string]$Password, [byte[]]$Salt, [int]$Iterations)
    $kdf = New-Object Security.Cryptography.Rfc2898DeriveBytes($Password, $Salt, $Iterations, [Security.Cryptography.HashAlgorithmName]::SHA256)
    try { $k = $kdf.GetBytes(64) } finally { $kdf.Dispose() }
    return @{ Enc = [byte[]]$k[0..31]; Mac = [byte[]]$k[32..63] }
}

function Protect-TcBytes {
    <# Format: "TCBAK1" | Runden (Int32 LE) | Salt 16 | IV 16 | AES-256-CBC-Daten | HMAC-SHA256 (32) ueber alles davor. #>
    param([Parameter(Mandatory)][byte[]]$Data, [Parameter(Mandatory)][string]$Password, [int]$Iterations = 600000)
    $rng = New-Object Security.Cryptography.RNGCryptoServiceProvider
    $salt = New-Object byte[] 16; $iv = New-Object byte[] 16
    $rng.GetBytes($salt); $rng.GetBytes($iv); $rng.Dispose()
    $k = Get-TcBackupKeys -Password $Password -Salt $salt -Iterations $Iterations
    $aes = New-Object Security.Cryptography.AesCryptoServiceProvider
    try {
        $aes.KeySize = 256; $aes.Mode = 'CBC'; $aes.Padding = 'PKCS7'; $aes.Key = $k.Enc; $aes.IV = $iv
        $enc = $aes.CreateEncryptor(); $ct = $enc.TransformFinalBlock($Data, 0, $Data.Length); $enc.Dispose()
    } finally { $aes.Dispose() }
    $ms = New-Object IO.MemoryStream
    $hdr = [Text.Encoding]::ASCII.GetBytes('TCBAK1')
    $ms.Write($hdr, 0, 6); $ms.Write([BitConverter]::GetBytes([int]$Iterations), 0, 4)
    $ms.Write($salt, 0, 16); $ms.Write($iv, 0, 16); $ms.Write($ct, 0, $ct.Length)
    $hmac = New-Object Security.Cryptography.HMACSHA256(, $k.Mac)
    $mac = $hmac.ComputeHash($ms.ToArray()); $hmac.Dispose()
    $ms.Write($mac, 0, 32)
    return , $ms.ToArray()
}

function Unprotect-TcBytes {
    param([Parameter(Mandatory)][byte[]]$Blob, [Parameter(Mandatory)][string]$Password)
    if ($Blob.Length -lt 6 + 4 + 16 + 16 + 16 + 32 -or [Text.Encoding]::ASCII.GetString($Blob, 0, 6) -ne 'TCBAK1') { throw 'Keine Sicherung dieses Programms (Dateianfang passt nicht).' }
    $it = [BitConverter]::ToInt32($Blob, 6)
    if ($it -lt 100000 -or $it -gt 10000000) { throw 'Sicherung beschaedigt (Rundenzahl).' }
    $salt = [byte[]]$Blob[10..25]; $iv = [byte[]]$Blob[26..41]
    $k = Get-TcBackupKeys -Password $Password -Salt $salt -Iterations $it
    $hmac = New-Object Security.Cryptography.HMACSHA256(, $k.Mac)
    $mac = $hmac.ComputeHash($Blob, 0, $Blob.Length - 32); $hmac.Dispose()
    $diff = 0; for ($i = 0; $i -lt 32; $i++) { $diff = $diff -bor ($mac[$i] -bxor $Blob[$Blob.Length - 32 + $i]) }
    if ($diff -ne 0) { throw 'Falsches Passwort oder Sicherung beschaedigt.' }
    $aes = New-Object Security.Cryptography.AesCryptoServiceProvider
    try {
        $aes.KeySize = 256; $aes.Mode = 'CBC'; $aes.Padding = 'PKCS7'; $aes.Key = $k.Enc; $aes.IV = $iv
        $dec = $aes.CreateDecryptor(); $plain = $dec.TransformFinalBlock($Blob, 42, $Blob.Length - 42 - 32); $dec.Dispose()
    } finally { $aes.Dispose() }
    return , $plain
}

function Test-TcBackupEntryName {
    <# Nur diese Pfade duerfen in einer Sicherung stehen (kein .., keine Laufwerke). #>
    param([string]$Name)
    if ($Name -match '(^|/)\.\.?(/|$)' -or $Name -match '[\\:*?"<>|\x00-\x1f]') { return $false }
    return $Name -match '^(sicherung\.txt|autoinstall/(thinclient\.conf|rdp-autologin(-[2-9])?|tailscale-authkey)|payload/cisco/[A-Za-z0-9._+-]+|reports/[^/]+(/[^/]+)*)$'
}

function New-TcBackupBytes {
    <# ZIP (im Speicher) mit Einstellungen, reports\ (mit Schluesseln) und Cisco-Dateien eines Sticks. #>
    param([Parameter(Mandatory)][string]$DataRoot)
    Add-Type -AssemblyName System.IO.Compression
    $files = New-Object System.Collections.Generic.List[object]
    foreach ($f in @('autoinstall\thinclient.conf', 'autoinstall\rdp-autologin', 'autoinstall\tailscale-authkey') + @(2..9 | ForEach-Object { "autoinstall\rdp-autologin-$_" })) {
        $p = Join-Path $DataRoot $f; if (Test-Path -LiteralPath $p) { $files.Add(@($p, $f.Replace('\', '/'))) }
    }
    foreach ($sub in 'reports', 'payload\cisco') {
        $base = Join-Path $DataRoot $sub
        if (Test-Path -LiteralPath $base) {
            Get-ChildItem -LiteralPath $base -Recurse -File -Force | ForEach-Object { $files.Add(@($_.FullName, ($sub + $_.FullName.Substring($base.Length)).Replace('\', '/'))) }
        }
    }
    if (-not ($files | Where-Object { $_[1] -eq 'autoinstall/thinclient.conf' })) { throw 'Keine Stick-Konfiguration gefunden.' }
    $s = Read-TcStickSettings $DataRoot
    $n = @(Get-ChildItem -LiteralPath (Join-Path $DataRoot 'reports') -Directory -ErrorAction SilentlyContinue).Count
    $info = "Sicherung eines Thin-Client-Sticks`nErstellt: $(Get-Date -Format 'yyyy-MM-dd HH:mm')`nBuilder: v$(Get-TcVersion)`nStick: Build $($s.BuildId), Xubuntu $($s.XubuntuVersion)`nGeraete in reports: $n`n"
    $ms = New-Object IO.MemoryStream
    $zip = New-Object IO.Compression.ZipArchive($ms, [IO.Compression.ZipArchiveMode]::Create, $true)
    try {
        $files.Insert(0, @($null, 'sicherung.txt'))
        foreach ($f in $files) {
            if (-not (Test-TcBackupEntryName $f[1])) { throw "Unerwarteter Dateiname: $($f[1])" }
            [byte[]]$b = if ($f[0]) { [IO.File]::ReadAllBytes($f[0]) } else { [Text.Encoding]::UTF8.GetBytes($info) }
            $e = $zip.CreateEntry($f[1], [IO.Compression.CompressionLevel]::Optimal)
            $st = $e.Open(); $st.Write($b, 0, $b.Length); $st.Dispose()
        }
    } finally { $zip.Dispose() }
    return [pscustomobject]@{ Bytes = $ms.ToArray(); Files = $files.Count; Devices = $n }
}

function Save-TcBackup {
    <# Verschluesselte Sicherung schreiben und zur Kontrolle wieder entschluesseln. #>
    param([Parameter(Mandatory)][string]$DataRoot, [Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Password)
    if ($Password.Length -lt 12) { throw 'Passwort fuer die Sicherung: mindestens 12 Zeichen.' }
    $DataRoot = ConvertTo-TcDataRoot $DataRoot
    Set-TcProgress 10 'Packe Einstellungen und Reports ...'
    $z = New-TcBackupBytes $DataRoot
    Set-TcProgress 40 'Verschluessele ...'
    $blob = Protect-TcBytes -Data $z.Bytes -Password $Password
    [IO.File]::WriteAllBytes($Path, $blob)
    Set-TcProgress 70 'Pruefe die Sicherung ...'
    $chk = Unprotect-TcBytes -Blob ([IO.File]::ReadAllBytes($Path)) -Password $Password
    if ($chk.Length -ne $z.Bytes.Length) { throw 'Kontrolle der Sicherung fehlgeschlagen.' }
    Set-TcProgress 100 'Fertig.'
    Write-TcLog ("Sicherung geschrieben: $Path ({0:N0} KB, {1} Dateien, {2} Geraet(e))" -f ($blob.Length / 1KB), $z.Files, $z.Devices) 'OK'
    return @"
Sicherung erstellt und geprueft:
$Path

Inhalt: Einstellungen, $($z.Devices) Geraet(e) aus reports\ (mit privaten SSH-Schluesseln)$(if (Test-Path -LiteralPath (Join-Path $DataRoot 'payload\cisco')) { ', Cisco-Paket und -Profil' }).
Verschluesselt mit AES-256; ohne das Passwort ist sie nicht lesbar.
Das Passwort wird nirgends gespeichert - ohne Passwort keine Wiederherstellung.
"@
}

function Expand-TcBackup {
    <# Entschluesselt eine Sicherung in einen Ordner (nur erlaubte Pfade) und gibt die Einstellungen
       daraus zurueck (Cisco-Pfade zeigen in diesen Ordner). #>
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Password, [Parameter(Mandatory)][string]$Dir)
    Add-Type -AssemblyName System.IO.Compression
    $plain = Unprotect-TcBytes -Blob ([IO.File]::ReadAllBytes($Path)) -Password $Password
    $zip = New-Object IO.Compression.ZipArchive((New-Object IO.MemoryStream(, $plain)), [IO.Compression.ZipArchiveMode]::Read)
    $conf = $null; $b64 = ''; $n = 0; $xb64 = @{}; $tsk = ''
    try {
        foreach ($e in $zip.Entries) {
            if ($e.FullName.EndsWith('/')) { continue }
            if (-not (Test-TcBackupEntryName $e.FullName)) { throw "Sicherung enthaelt unerwarteten Pfad: $($e.FullName)" }
            $st = $e.Open(); $m = New-Object IO.MemoryStream; $st.CopyTo($m); $st.Dispose(); $b = $m.ToArray()
            switch ($e.FullName) {
                'autoinstall/thinclient.conf' { $conf = [Text.Encoding]::UTF8.GetString($b) }
                'autoinstall/rdp-autologin' { $b64 = ([Text.Encoding]::UTF8.GetString($b)).Trim() }
                'autoinstall/tailscale-authkey' { $tsk = ([Text.Encoding]::UTF8.GetString($b)).Trim() }
                { $_ -match '^autoinstall/rdp-autologin-([2-9])$' } { $xb64[[int]$e.FullName.Substring($e.FullName.Length - 1)] = ([Text.Encoding]::UTF8.GetString($b)).Trim() }
                'sicherung.txt' { }
                default {
                    $t = Join-Path $Dir $e.FullName.Replace('/', '\')
                    if (-not ([IO.Path]::GetFullPath($t)).StartsWith(([IO.Path]::GetFullPath($Dir).TrimEnd('\') + '\'), [StringComparison]::OrdinalIgnoreCase)) { throw "Pfad ausserhalb: $($e.FullName)" }
                    New-Item -ItemType Directory -Path (Split-Path -Parent $t) -Force | Out-Null
                    [IO.File]::WriteAllBytes($t, $b); $n++
                }
            }
        }
    } finally { $zip.Dispose() }
    if (-not $conf) { throw 'Sicherung enthaelt keine Einstellungen.' }
    $cfg = Read-TcStickSettings -DataRoot $Dir -ConfText $conf -RdpB64 $b64 -ExtraB64 $xb64 -TsKey $tsk
    if ((Test-TcCiscoEnabled $cfg) -and -not ((Test-Path -LiteralPath $cfg.CiscoPackage) -and (Test-Path -LiteralPath $cfg.CiscoProfile))) {
        throw 'Sicherung: Cisco ist gewaehlt, aber Paket oder Profil fehlen.'
    }
    Write-TcLog "Sicherung entschluesselt: $n Dateien." 'OK'
    return $cfg
}

function Copy-TcReports {
    <# reports\ aus einem Ordner auf den Stick zusammenfuehren (gleichnamige Dateien werden ersetzt). #>
    param([Parameter(Mandatory)][string]$From, [Parameter(Mandatory)][string]$DataRoot)
    $src = Join-Path $From 'reports'
    if (-not (Test-Path -LiteralPath $src)) { return 0 }
    $dst = Join-Path $DataRoot 'reports'
    New-Item -ItemType Directory -Path $dst -Force | Out-Null
    $n = 0
    Get-ChildItem -LiteralPath $src -Recurse -File -Force | ForEach-Object {
        $t = Join-Path $dst $_.FullName.Substring($src.Length + 1)
        New-Item -ItemType Directory -Path (Split-Path -Parent $t) -Force | Out-Null
        Copy-Item -LiteralPath $_.FullName -Destination $t -Force; $n++
    }
    return $n
}

function Restore-TcBackup {
    <# Sicherung auf einen vorhandenen Stick: reports\ zusammenfuehren, Einstellungen und Cisco-Dateien
       uebernehmen. Build-ID und ISO des Sticks bleiben. #>
    param([Parameter(Mandatory)][string]$DataRoot, [Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Password)
    $DataRoot = ConvertTo-TcDataRoot $DataRoot
    $dir = New-TcPrivateTempDir 'tc-restore' -AllowAdmins
    try {
        Set-TcProgress 5 'Entschluessele die Sicherung ...'
        $cfg = Expand-TcBackup -Path $Path -Password $Password -Dir $dir
        $n = Copy-TcReports -From $dir -DataRoot $DataRoot
        Write-TcLog "reports\: $n Dateien aus der Sicherung zurueckgespielt." 'OK'
        $sum = Invoke-TcStickUpdate -DataRoot $DataRoot -Cfg $cfg
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
    return "Sicherung zurueckgespielt ($n Dateien in reports\).`n`n$sum"
}

# =============================================================================
#  Aktualisieren (neues Builder-Release) und Neubau (neues Xubuntu)
# =============================================================================
function ConvertTo-TcVersion {
    param([string]$Text)
    $t = ([string]$Text).Trim().TrimStart('v')
    if ($t -match '^\d+\.\d+$') { $t += '.0' }
    try { return [version]$t } catch { return [version]'0.0.0' }
}

function Get-TcLatestRelease {
    <# Neuestes Release auf GitHub (auch Vorabversionen) mit ZIP und SHA-256 aus der API. #>
    param([int]$TimeoutSec = 60)
    $all = Invoke-RestMethod 'https://api.github.com/repos/thefrozn/xubuntu-thinclient-builder/releases' -UseBasicParsing -TimeoutSec $TimeoutSec
    $rel = @($all | ForEach-Object { $_ } | Where-Object { -not $_.draft })
    if ($rel.Count -eq 0) { throw 'Keine Version auf GitHub gefunden.' }
    $r = $rel[0]
    $a = @($r.assets | Where-Object { $_.name -like 'xubuntu-thinclient-builder-*.zip' })
    if ($a.Count -eq 0) { throw "Version $($r.tag_name) hat keine ZIP-Datei." }
    $digest = if ($a[0].PSObject.Properties['digest']) { [string]$a[0].digest } else { '' }
    return [pscustomobject]@{ Tag = [string]$r.tag_name; Version = (ConvertTo-TcVersion $r.tag_name); Name = [string]$a[0].name; Url = [string]$a[0].browser_download_url; Digest = $digest }
}

function Get-TcUpdateInfo {
    <# Was gibt es Neues? Builder-Release auf GitHub und Xubuntu-LTS (ohne Download). #>
    param([Parameter(Mandatory)][string]$DataRoot)
    $s = Read-TcStickSettings (ConvertTo-TcDataRoot $DataRoot)
    $info = [pscustomobject]@{ BuilderNew = $false; StickOld = ((ConvertTo-TcVersion $s.BuilderVersion) -lt (ConvertTo-TcVersion (Get-TcVersion))); XubuntuNew = $false; Text = '' }
    $lines = @()
    Set-TcProgress 20 'Frage GitHub nach der neuesten Version ...'
    try {
        $r = Get-TcLatestRelease
        $info.BuilderNew = $r.Version -gt (ConvertTo-TcVersion (Get-TcVersion))
        $lines += "Builder:  dieses Programm v$(Get-TcVersion), auf GitHub $($r.Tag)$(if ($info.BuilderNew) { '  -> NEUER' } else { '  (aktuell)' })"
        if ((ConvertTo-TcVersion $s.BuilderVersion) -lt (ConvertTo-TcVersion (Get-TcVersion))) { $lines += "          Der Stick wurde mit v$($s.BuilderVersion) geschrieben." }
    } catch { $lines += "Builder:  GitHub nicht erreichbar ($($_.Exception.Message))" }
    Set-TcProgress 60 'Frage cdimage.ubuntu.com nach Xubuntu ...'
    try {
        $x = Get-TcLatestLts
        $info.XubuntuNew = (ConvertTo-TcVersion $x.Version) -gt (ConvertTo-TcVersion $s.XubuntuVersion)
        $lines += "Xubuntu:  auf dem Stick $($s.XubuntuVersion), neueste LTS $($x.Version)$(if ($info.XubuntuNew) { '  -> NEUER (dafuer Neu bauen)' } else { '  (aktuell)' })"
    } catch { $lines += "Xubuntu:  nicht pruefbar ($($_.Exception.Message))" }
    Set-TcProgress 100 'Fertig.'
    $info.Text = $lines -join "`n"
    Write-TcLog ($info.Text -replace "`n", ' | ')
    return $info
}

function Invoke-TcApplyNew {
    <# Laesst einen anderen (neuen) Builder den Stick neu schreiben (-ApplyTo, braucht Adminrechte). #>
    param([Parameter(Mandatory)][string]$Script, [Parameter(Mandatory)][string]$DataRoot, [string]$Tag = '')
    $eap = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    try {
        & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File $Script -ApplyTo $DataRoot.TrimEnd('\') 2>&1 |
            ForEach-Object { if ("$_" -match '^\d\d:\d\d:\d\d \[') { if ($script:TcSync) { $script:TcSync.Log.Enqueue("$_") } else { Write-Host "$_" } } }
        $rc = $LASTEXITCODE
    } finally { $ErrorActionPreference = $eap }
    if ($rc -ne 0) { throw "Der neue Builder ($Tag) meldet einen Fehler (Code $rc). Details siehe Log." }
    return 'ok'
}

function Save-TcRelease {
    <# Laedt die ZIP eines Releases nach $Dir, prueft die SHA-256-Pruefsumme aus der GitHub-API (Pflicht,
       sonst Abbruch) und entpackt sie nach $Dir\x. Gibt den entpackten Ordner zurueck.
       Gemeinsam fuer "Nach Updates suchen" (Stick) und die Selbstaktualisierung des ThinClientManager. #>
    param([Parameter(Mandatory)]$Release, [Parameter(Mandatory)][string]$Dir)
    $r = $Release
    if ([string]$r.Digest -notmatch '^sha256:([0-9a-fA-F]{64})$') { throw 'GitHub liefert fuer die Download-Datei keine Pruefsumme - Aktualisierung abgebrochen.' }
    $want = $Matches[1].ToUpperInvariant()
    $zip = Join-Path $Dir $r.Name
    Set-TcProgress 10 "Lade $($r.Name) ..."
    Write-TcLog "Lade $($r.Url)"
    $pp = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
    try {
        if ($r.Url -match '^https?://') { Invoke-WebRequest -Uri $r.Url -OutFile $zip -UseBasicParsing -TimeoutSec 600 }
        else { Copy-Item -LiteralPath $r.Url -Destination $zip }    # nur fuer Tests (lokale Datei)
    } finally { $ProgressPreference = $pp }
    if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $want) { throw 'Pruefsumme der Download-Datei stimmt nicht - Abbruch, es wurde nichts geaendert.' }
    Write-TcLog "Pruefsumme (SHA-256) stimmt: $($r.Name)" 'OK'
    $x = Join-Path $Dir 'x'
    Expand-Archive -LiteralPath $zip -DestinationPath $x -Force
    Get-ChildItem -LiteralPath $x -Recurse -File | Unblock-File
    return $x
}

function Update-TcBuilder {
    <# Laedt das neueste Release, prueft die SHA-256-Pruefsumme (Pflicht) und laesst den NEUEN Builder den
       Stick neu schreiben (-ApplyTo). Einstellungen, Reports und Schluessel bleiben. #>
    param([Parameter(Mandatory)][string]$DataRoot)
    $DataRoot = ConvertTo-TcDataRoot $DataRoot
    $r = Get-TcLatestRelease
    $dir = New-TcPrivateTempDir 'tc-update' -AllowAdmins
    try {
        $ps1 = @(Get-ChildItem -LiteralPath (Save-TcRelease -Release $r -Dir $dir) -Recurse -Filter 'Build-ThinClientStick.ps1' | Select-Object -First 1)
        if (-not $ps1) { throw 'Build-ThinClientStick.ps1 nicht in der Download-Datei.' }
        Set-TcProgress 40 "Schreibe den Stick mit $($r.Tag) neu ..."
        if (Test-TcAdmin) { Invoke-TcApplyNew -Script $ps1[0].FullName -DataRoot $DataRoot -Tag $r.Tag }
        else { [void](Invoke-TcElevated -Call 'Invoke-TcApplyNew -Script $args[0] -DataRoot $args[1] -Tag $args[2]' -Arguments @($ps1[0].FullName, $DataRoot, $r.Tag)) }
    } finally { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
    Set-TcProgress 100 'Fertig.'
    $s = Read-TcStickSettings $DataRoot
    return "Stick auf $($r.Tag) aktualisiert (Builder laut Stick: v$($s.BuilderVersion)).`nEinstellungen, Reports und Schluessel sind geblieben.`nGilt fuer kuenftige Installationen.`n`nStick-verwalten.cmd startet ab jetzt die neue Version."
}

function Invoke-TcRebuild {
    <# Neubau mit dem neuesten Xubuntu: Stick wird GELOESCHT und neu geschrieben, Einstellungen und
       reports\ bleiben. Reports und Cisco-Dateien liegen dafuer kurz in einem nur fuer den aktuellen
       Benutzer lesbaren Ordner unter %TEMP%; geht der Neubau schief, bleibt der Ordner und das Log nennt ihn. #>
    param([Parameter(Mandatory)][string]$DataRoot)
    $DataRoot = ConvertTo-TcDataRoot $DataRoot
    if (-not (Test-TcAdmin)) { return Invoke-TcElevated -Call 'Invoke-TcRebuild -DataRoot $args[0]' -Arguments @($DataRoot) }   # ganz erhoeht (Zwischenspeicher, Zurueckspielen)
    $cfg = Read-TcStickSettings $DataRoot
    $disk = Get-TcStickDisk $DataRoot
    if ([string]$disk.BusType -ne 'USB') { throw 'Neu bauen geht nur mit einem USB-Stick.' }
    $cfg.DiskNumber = [int]$disk.Number; $cfg.DiskSizeBytes = [int64]$disk.Size
    $errs = Test-TcConfig $cfg
    if ($errs.Count) { throw ('Einstellungen auf dem Stick ungueltig, kein Neubau: ' + ($errs -join ' ')) }
    $stash = New-TcPrivateTempDir 'tc-neubau' -AllowAdmins
    $ok = $false
    try {
        $rep = Join-Path $DataRoot 'reports'
        if (Test-Path -LiteralPath $rep) { Copy-Item -LiteralPath $rep -Destination $stash -Recurse -Force }
        if (Test-TcCiscoEnabled $cfg) {
            $cd = Join-Path $stash 'cisco'; New-Item -ItemType Directory -Path $cd -Force | Out-Null
            Copy-Item -LiteralPath $cfg.CiscoPackage, $cfg.CiscoProfile -Destination $cd -Force
            $cfg.CiscoPackage = Join-Path $cd (Split-Path -Leaf $cfg.CiscoPackage); $cfg.CiscoProfile = Join-Path $cd (Split-Path -Leaf $cfg.CiscoProfile)
        }
        $nBefore = @(Get-ChildItem -LiteralPath $stash -Recurse -File -Force | Where-Object { $_.FullName -notlike "$stash\cisco\*" }).Count
        Write-TcLog "Neubau: Einstellungen und $nBefore Report-Dateien zwischengespeichert ($stash)."
        $script:TcLastDataRoot = $null
        $sum = Invoke-TcBuild -Cfg $cfg
        $newRoot = $script:TcLastDataRoot
        if (-not $newRoot) { throw 'Neue Daten-Partition nicht gefunden.' }
        $n = Copy-TcReports -From $stash -DataRoot $newRoot
        if ($n -ne $nBefore) { throw "Reports unvollstaendig zurueckgespielt ($n von $nBefore)." }
        Write-VolumeCache -DriveLetter $newRoot[0] -ErrorAction SilentlyContinue
        Write-TcLog "Neubau: $n Report-Dateien zurueckgespielt." 'OK'
        $ok = $true
        return "$sum`nReports:       $n Dateien uebernommen"
    } finally {
        if ($ok) { Remove-Item -LiteralPath $stash -Recurse -Force -ErrorAction SilentlyContinue }
        else { Write-TcLog "Neubau nicht abgeschlossen. Reports und Schluessel liegen noch in $stash - sichern, dann den Ordner loeschen." 'WARN' }
    }
}

function Invoke-TcBuildFromBackup {
    <# Neuer Stick aus einer Sicherung: bauen, danach reports\ der Sicherung aufspielen. #>
    param([Parameter(Mandatory)]$Cfg, [Parameter(Mandatory)][string]$RestoreDir)
    if (-not (Test-TcAdmin)) {
        try { return Invoke-TcElevated -Call 'Invoke-TcBuildFromBackup -Cfg $args[0] -RestoreDir $args[1]' -Arguments @((ConvertTo-TcWorkerCfg $Cfg), $RestoreDir) }
        finally { Remove-Item -LiteralPath $RestoreDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
    try {
        $script:TcLastDataRoot = $null
        $sum = Invoke-TcBuild -Cfg $Cfg
        $n = Copy-TcReports -From $RestoreDir -DataRoot $script:TcLastDataRoot
        Write-VolumeCache -DriveLetter $script:TcLastDataRoot[0] -ErrorAction SilentlyContinue
        Write-TcLog "Aus der Sicherung: $n Report-Dateien aufgespielt." 'OK'
        return "$sum`nAus Sicherung: $n Report-Dateien uebernommen"
    } finally { Remove-Item -LiteralPath $RestoreDir -Recurse -Force -ErrorAction SilentlyContinue }
}

# =============================================================================
#  Eingabepruefung (gemeinsam fuer GUI und -NoGui)
# =============================================================================
function Test-TcCiscoEnabled { param($Cfg) Test-TcFlag $Cfg 'CiscoEnabled' }

function Get-TcCfgValue {
    <# Wert einer Eigenschaft als Text; '' wenn sie fehlt (StrictMode-sicher). #>
    param($Cfg, [string]$Name)
    $prop = $Cfg.PSObject.Properties[$Name]
    if (-not $prop -or $null -eq $prop.Value) { return '' }
    return [string]$prop.Value
}

function Get-TcRdpLogin {
    <# RDP-Anmeldung: manual (eingeben) | remember (Benutzername merken) | fixed (Benutzer fest) |
       auto (Benutzer fest, Passwort gespeichert). Fehlt der Wert: remember, mit Remmina manual. #>
    param($Cfg)
    $v = (Get-TcCfgValue $Cfg 'RdpLogin').Trim().ToLower()
    if ($v) { return $v }
    if ((Get-TcCfgValue $Cfg 'RdpClient') -eq 'remmina') { return 'manual' }
    return 'remember'
}

function Get-TcRdpLoginText {
    <# Beschreibung fuer Log und Zusammenfassung (ohne Passwort). #>
    param($Cfg)
    switch (Get-TcRdpLogin $Cfg) {
        'remember' { 'Benutzername wird gemerkt, Passwort eingeben' }
        'fixed'    { "Benutzer fest: $(Get-TcCfgValue $Cfg 'RdpUser'), Passwort eingeben" }
        'auto'     { "AUTOMATISCH als $(Get-TcCfgValue $Cfg 'RdpUser') - Passwort auf Stick und Thin Client gespeichert!" }
        default    { 'Benutzername und Passwort eingeben' }
    }
}

function Merge-TcKeptSecrets {
    <# "Einstellungen aendern" / "Aus Sicherung laden": leere Passwortfelder fuer admin/user behalten den
       bisherigen Hash. Bis v0.4.0 fehlte das im Fenster (Pruefung 2026-12-17: Meldung "mindestens 8 Zeichen"
       trotz Hinweis "leer lassen"). Das RDP-Passwort (Base64) haengt an der jeweiligen Verbindung im Fenster,
       nicht hier - sonst bekaeme nach dem Entfernen von Verbindung 1 die neue erste das alte Passwort. #>
    param([Parameter(Mandatory)]$Cfg, $Keep)
    if (-not $Keep) { return }
    if (-not $Cfg.AdminPassword) { $Cfg | Add-Member -NotePropertyName AdminPasswordHash -NotePropertyValue (Get-TcCfgValue $Keep 'AdminPasswordHash') -Force }
    if (-not $Cfg.UserPassword) { $Cfg | Add-Member -NotePropertyName UserPasswordHash -NotePropertyValue (Get-TcCfgValue $Keep 'UserPasswordHash') -Force }
    if ((Test-TcFlag $Cfg 'TailscaleEnabled') -and -not (Get-TcCfgValue $Cfg 'TailscaleAuthKey')) {
        $Cfg | Add-Member -NotePropertyName TailscaleAuthKey -NotePropertyValue (Get-TcCfgValue $Keep 'TailscaleAuthKey') -Force
    }
}

function Get-TcRdpExtra {
    <# Weitere RDP-Verbindungen (2 bis 9, ab v0.4.1). Jede hat dieselben Namen wie die Hauptfelder:
       RdpName, RdpServer, RdpDomain, RdpLogin, RdpUser, RdpPassword, RdpPasswordB64, RdpCertIgnore.
       Fehlt RdpExtra: keine. Aufruf immer als @(Get-TcRdpExtra $Cfg). #>
    param($Cfg)
    $p = $Cfg.PSObject.Properties['RdpExtra']
    if (-not $p -or $null -eq $p.Value) { return }
    @($p.Value) | Where-Object { $null -ne $_ }
}

function Get-TcRdpConnections {
    <# Alle RDP-Verbindungen einheitlich: 1 = Hauptfelder der Konfiguration, 2.. = RdpExtra.
       Source zeigt auf das Original (fuer Get-TcCfgHashes). Das Programm (FreeRDP/Remmina) gilt fuer alle. #>
    param($Cfg)
    $client = ([string](Get-TcCfgValue $Cfg 'RdpClient')).ToLower()
    $n = 0
    foreach ($c in @(@($Cfg) + @(Get-TcRdpExtra $Cfg))) {
        $n++
        $login = (Get-TcCfgValue $c 'RdpLogin').Trim().ToLower()
        if (-not $login) { $login = if ($client -eq 'remmina') { 'manual' } else { 'remember' } }
        [pscustomobject]@{
            Nr = $n; Source = $c; Name = (Get-TcCfgValue $c 'RdpName').Trim(); Server = Get-TcCfgValue $c 'RdpServer'
            Domain = Get-TcCfgValue $c 'RdpDomain'; Login = $login; User = Get-TcCfgValue $c 'RdpUser'
            Password = Get-TcCfgValue $c 'RdpPassword'; PasswordB64 = Get-TcCfgValue $c 'RdpPasswordB64'
            CertIgnore = Test-TcFlag $c 'RdpCertIgnore'
        }
    }
}

function Get-TcRdpConnLabel {
    <# Anzeigename einer Verbindung wie im Kiosk: Name, sonst "Firmen-PC" (1) bzw. "Verbindung n". #>
    param($Conn)
    if ($Conn.Name) { return $Conn.Name }
    if ($Conn.Nr -eq 1) { return 'Firmen-PC' }
    return "Verbindung $($Conn.Nr)"
}

function Get-TcRdpConnText {
    <# Eine Zeile je Verbindung fuer Zusammenfassungen (ohne Passwort). #>
    param($Conn)
    $l = switch ($Conn.Login) {
        'remember' { 'Benutzer gemerkt' } 'fixed' { "fest: $($Conn.User)" }
        'auto' { "AUTOMATISCH als $($Conn.User) - Passwort gespeichert!" } default { 'eingeben' }
    }
    "$($Conn.Nr) $(Get-TcRdpConnLabel $Conn): $($Conn.Server)  Domaene: $(if ($Conn.Domain) { $Conn.Domain } else { '(keine)' })  Anmeldung: $l  Zertifikat: $(if ($Conn.CertIgnore) { 'NICHT geprueft' } else { 'geprueft' })"
}

function Test-TcFlagOn {
    <# Wie Test-TcFlag, aber Standard AN: fehlt der Schalter oder ist er leer, gilt $true (Fernwartung, v0.4.3). #>
    param($Cfg, [string]$Name)
    $prop = $Cfg.PSObject.Properties[$Name]
    if (-not $prop -or $null -eq $prop.Value -or ($prop.Value -is [string] -and $prop.Value -eq '')) { return $true }
    return (Test-TcFlag $Cfg $Name)
}

function Get-TcVncText {
    param($Cfg)
    if (-not (Test-TcFlagOn $Cfg 'VncEnabled')) { return 'AUS' }
    if (Test-TcFlagOn $Cfg 'VncConsent') { return 'an - Bildschirm per VNC ueber SSH, Benutzer muss jedes Mal zustimmen' }
    return 'an - OHNE Rueckfrage beim Benutzer (nur ein Hinweis am Bildschirm)'
}

function Get-TcTailscaleTags {
    <# Tags fuer den Fernzugang (Standard tag:thinclient), Leerzeichen entfernt, klein geschrieben. #>
    param($Cfg)
    $v = ((Get-TcCfgValue $Cfg 'TailscaleTags') -replace '\s', '').ToLower().Trim(',')
    if (-not $v) { return 'tag:thinclient' }
    return $v
}

function Get-TcTailscaleText {
    <# Fernzugang fuer Zusammenfassungen (ohne Auth-Key). #>
    param($Cfg)
    if (-not (Test-TcFlag $Cfg 'TailscaleEnabled')) { return 'AUS' }
    $srv = (Get-TcCfgValue $Cfg 'TailscaleServer').Trim()
    return "an - Tailscale ueber $(if ($srv) { $srv } else { 'tailscale.com' }), Tags $(Get-TcTailscaleTags $Cfg), aus dem Tailnet nur SSH. Auth-Key liegt auf dem Stick!"
}

function Test-TcFlag {
    <# $true nur, wenn der Schalter $Name ausdruecklich gesetzt ist (Standard: aus). #>
    param($Cfg, [string]$Name)
    $prop = $Cfg.PSObject.Properties[$Name]
    if (-not $prop -or $null -eq $prop.Value) { return $false }
    if ($prop.Value -is [string]) { return $prop.Value -match '^(true|1|ja|yes)$' }
    return [bool]$prop.Value
}

function Get-TcTailscaleErrors {
    <# Pruefung der Fernzugang-Felder (auch fuer den Dialog, ohne die uebrigen Felder). #>
    param($Cfg)
    if (-not (Test-TcFlag $Cfg 'TailscaleEnabled')) { return }
    $srv = (Get-TcCfgValue $Cfg 'TailscaleServer').Trim()
    if ($srv -and $srv -notmatch '^https://[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:\d{1,5})?(/[A-Za-z0-9._/-]*)?$') { 'Tailscale-Server ungueltig: leer lassen fuer tailscale.com, sonst https://... (Headscale).' }
    if ((Get-TcTailscaleTags $Cfg) -notmatch '^tag:[a-z0-9-]+(,tag:[a-z0-9-]+)*$') { 'Tailscale-Tags ungueltig (z. B. tag:thinclient oder tag:thinclient,tag:tc-kunde-a).' }
    $tk = (Get-TcCfgValue $Cfg 'TailscaleAuthKey').Trim()
    if (-not $tk) { 'Fernzugang: Auth-Key fehlt (Tailscale-Konsole: Settings -> Keys -> Generate auth key).' }
    elseif ($tk -notmatch '^[A-Za-z0-9_:.-]{16,200}$') { 'Fernzugang: Auth-Key ungueltig (keine Leer- oder Sonderzeichen; z. B. tskey-auth-...).' }
}

function Test-TcConfig {
    param($Cfg)
    $e = New-Object System.Collections.Generic.List[string]
    $cisco = Test-TcCiscoEnabled $Cfg
    if (-not $VhdxPath -and ($null -eq $Cfg.DiskNumber)) { $e.Add('Bitte einen USB-Stick auswaehlen.') }
    if ($cisco -and $Cfg.VpnAddress -notmatch '^(https://)?[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:\d{1,5})?(/[A-Za-z0-9._~/-]*)?$') { $e.Add('VPN-Adresse ungueltig (z. B. vpn.firma.de oder vpn.firma.de/gruppe).') }
    if ($Cfg.RdpClient -notin 'freerdp', 'remmina') { $e.Add('RDP-Client muss FreeRDP oder Remmina sein.') }
    # Alle Verbindungen (ab v0.4.1 bis zu 9); bei mehreren steht "Verbindung n: " vor der Meldung
    $conns = @(Get-TcRdpConnections $Cfg)
    if ($conns.Count -gt 9) { $e.Add('Hoechstens 9 RDP-Verbindungen.') }
    foreach ($c in $conns) {
        $p = if ($conns.Count -gt 1) { "Verbindung $($c.Nr): " } else { '' }
        if ($c.Server -notmatch '^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:\d{1,5})?$') { $e.Add("${p}RDP-Server ungueltig (Hostname oder IP, optional :Port).") }
        if ($c.Name -and $c.Name -notmatch '^[^\x00-\x1f|"]{1,40}$') { $e.Add("${p}Name ungueltig (hoechstens 40 Zeichen, ohne | und Anfuehrungszeichen).") }
        if ($c.Domain -and $c.Domain -notmatch '^[A-Za-z0-9]([A-Za-z0-9._-]*[A-Za-z0-9])?$') { $e.Add("${p}Windows-Domaene ungueltig (z. B. FIRMA oder firma.local).") }
        $login = $c.Login
        if ($login -notin 'manual', 'remember', 'fixed', 'auto') { $e.Add("${p}RDP-Anmeldung muss manual, remember, fixed oder auto sein.") }
        elseif ($Cfg.RdpClient -eq 'remmina' -and $login -in 'remember', 'auto') { $e.Add("${p}Mit Remmina gibt es nur ""Benutzername und Passwort eingeben"" oder ""Benutzername fest vorgeben"". Merken und automatische Anmeldung gehen nur mit FreeRDP.") }
        if ($login -in 'fixed', 'auto') {
            $ru = $c.User
            if (-not $ru -or $ru.Trim() -ne $ru -or $ru -notmatch '^[^\x00-\x1f|"]{1,104}$') { $e.Add("${p}RDP-Benutzername fehlt oder ist ungueltig (z. B. max, FIRMA\max oder max@example.com).") }
        }
        if ($login -eq 'auto') {
            $rp = $c.Password
            if ($rp -eq '' -and $c.PasswordB64) { }   # bisheriges Passwort (Stick/Sicherung) bleibt
            elseif ($rp.Length -lt 8) { $e.Add("${p}RDP-Passwort fuer die automatische Anmeldung: mindestens 8 Zeichen.") }
            elseif ($rp -match '[\x00-\x1f]') { $e.Add("${p}RDP-Passwort enthaelt Steuerzeichen.") }
        }
    }
    foreach ($u in 'Admin', 'User') {
        $pw = $Cfg."${u}Password"; $hash = $null
        if ($Cfg.PSObject.Properties["${u}PasswordHash"]) { $hash = $Cfg."${u}PasswordHash" }
        if (-not $hash) {
            if (-not $pw -or $pw.Length -lt 8) { $e.Add("Passwort fuer $($u.ToLower()): mindestens 8 Zeichen.") }
            elseif ($pw -match '[\x00-\x1f]') { $e.Add("Passwort fuer $($u.ToLower()) enthaelt Steuerzeichen.") }
        }
    }
    foreach ($m in @(Get-TcTailscaleErrors $Cfg)) { $e.Add($m) }
    if (-not $cisco) { return , $e }     # Cisco nicht gewaehlt: Paket/Profil/VPN werden nicht geprueft
    if (-not $Cfg.CiscoPackage -or -not (Test-Path -LiteralPath $Cfg.CiscoPackage -PathType Leaf)) { $e.Add('Cisco-Paket nicht gefunden.') }
    elseif ($Cfg.CiscoPackage -notmatch '\.(tar\.gz|tgz|deb)$') { $e.Add('Cisco-Paket muss .tar.gz, .tgz oder .deb sein.') }
    elseif ((Split-Path -Leaf $Cfg.CiscoPackage) -notmatch '^[A-Za-z0-9._+-]+$') { $e.Add('Dateiname des Cisco-Pakets enthaelt unzulaessige Zeichen (nur A-Z a-z 0-9 . _ + -).') }
    if (-not $Cfg.CiscoProfile -or -not (Test-Path -LiteralPath $Cfg.CiscoProfile -PathType Leaf)) { $e.Add('Cisco-VPN-Profil nicht gefunden.') }
    elseif ($Cfg.CiscoProfile -notmatch '\.xml$') { $e.Add('Cisco-VPN-Profil muss eine .xml-Datei sein.') }
    elseif ((Split-Path -Leaf $Cfg.CiscoProfile) -notmatch '^[A-Za-z0-9._+-]+$') { $e.Add('Dateiname des VPN-Profils enthaelt unzulaessige Zeichen (nur A-Z a-z 0-9 . _ + -).') }
    else { try { [xml](Get-Content -LiteralPath $Cfg.CiscoProfile -Raw) | Out-Null } catch { $e.Add('VPN-Profil ist kein gueltiges XML.') } }
    return , $e
}

# =============================================================================
#  GUI (WinForms)
# =============================================================================
function Show-TcTailscaleDialog {
    <# Einstellungen fuer den Fernzugang (Server, Tags, Auth-Key). Gibt @{Server;Tags;Key} oder $null zurueck.
       Ein leeres Key-Feld behaelt den bisherigen Key. Der Key wird nie angezeigt. #>
    param($Current, $Owner)
    $d = New-Object Windows.Forms.Form; $d.Text = 'Fernzugang über Tailscale'; $d.StartPosition = 'CenterParent'
    $d.Size = New-Object Drawing.Size(640, 470); $d.FormBorderStyle = 'FixedDialog'; $d.MaximizeBox = $false; $d.MinimizeBox = $false
    $d.Font = New-Object Drawing.Font('Segoe UI', 9)
    $lbl = { param($txt, $x, $y, $w, $h) $l = New-Object Windows.Forms.Label; $l.Text = $txt; $l.Location = New-Object Drawing.Point($x, $y); $l.Size = New-Object Drawing.Size($w, $h); $d.Controls.Add($l); $l }
    & $lbl ("Der Thin Client meldet sich nach der Installation im Tailnet an. Admins im Tailnet erreichen ihn dann " +
        "von überall per SSH (Übersicht, Verbinden, Fernwartung), auch beim Kunden ohne Portfreigabe. " +
        "Aus dem Tailnet kommt nur SSH (Port 22) herein; der Thin Client selbst erreicht im Tailnet nichts, wenn die Regeln stimmen.") 15 12 600 64 | Out-Null
    & $lbl 'Server:' 15 86 120 20 | Out-Null
    $tbS = New-Object Windows.Forms.TextBox; $tbS.Location = New-Object Drawing.Point(140, 83); $tbS.Size = New-Object Drawing.Size(470, 23); $tbS.Text = [string]$Current.Server; $d.Controls.Add($tbS)
    (& $lbl 'leer = tailscale.com; eigener Headscale-Server: https://headscale.example.com' 140 108 470 18).ForeColor = [Drawing.Color]::DimGray
    & $lbl 'Tags:' 15 136 120 20 | Out-Null
    $tbT = New-Object Windows.Forms.TextBox; $tbT.Location = New-Object Drawing.Point(140, 133); $tbT.Size = New-Object Drawing.Size(470, 23); $tbT.Text = [string]$Current.Tags; $d.Controls.Add($tbT)
    (& $lbl 'Standard tag:thinclient; je Kunde z. B. tag:thinclient,tag:tc-kunde-a (müssen im Tailnet unter tagOwners stehen)' 140 158 470 32).ForeColor = [Drawing.Color]::DimGray
    & $lbl 'Auth-Key:' 15 196 120 20 | Out-Null
    $tbK = New-Object Windows.Forms.TextBox; $tbK.Location = New-Object Drawing.Point(140, 193); $tbK.Size = New-Object Drawing.Size(470, 23); $tbK.UseSystemPasswordChar = $true; $d.Controls.Add($tbK)
    (& $lbl $(if ($Current.Key) { 'Ein Key ist gespeichert - leer lassen, um ihn zu behalten.' } else { 'Tailscale-Konsole: Settings -> Keys -> Generate auth key' }) 140 218 470 18).ForeColor = [Drawing.Color]::DimGray
    $w = & $lbl ("Empfohlener Key: Reusable an, Pre-approved AUS (jedes Gerät gibst du in der Konsole frei), Tags wie oben, " +
        "Ablauf so kurz wie möglich (z. B. 7 Tage).`n`n" +
        "ACHTUNG: Der Key liegt lesbar auf dem Stick. Wer ihn hat, kann bis zum Ablauf Geräte mit diesem Tag im Tailnet anmelden. " +
        "Nach der letzten Installation den Key in der Konsole widerrufen. Den Kunden über den Fernzugang informieren.") 15 246 600 120
    $w.ForeColor = [Drawing.Color]::DarkRed
    $ok = New-Object Windows.Forms.Button; $ok.Text = 'Übernehmen'; $ok.Location = New-Object Drawing.Point(400, 380); $ok.Size = New-Object Drawing.Size(105, 30); $d.Controls.Add($ok)
    $cancel = New-Object Windows.Forms.Button; $cancel.Text = 'Abbrechen'; $cancel.Location = New-Object Drawing.Point(510, 380); $cancel.Size = New-Object Drawing.Size(100, 30); $cancel.DialogResult = 'Cancel'; $d.Controls.Add($cancel)
    $d.AcceptButton = $ok; $d.CancelButton = $cancel
    $script:TcTsResult = $null
    $ok.Add_Click({
        $r = [pscustomobject]@{ Server = $tbS.Text.Trim().TrimEnd('/'); Tags = $tbT.Text; Key = $(if ($tbK.Text.Trim()) { $tbK.Text.Trim() } else { [string]$Current.Key }) }
        $probe = [pscustomobject]@{ TailscaleEnabled = $true; TailscaleServer = $r.Server; TailscaleTags = $r.Tags; TailscaleAuthKey = $r.Key }
        $r.Tags = Get-TcTailscaleTags $probe
        $errs = @(Get-TcTailscaleErrors $probe)
        if ($errs.Count) { [void][Windows.Forms.MessageBox]::Show(($errs -join "`n"), 'Bitte prüfen', 'OK', 'Warning'); return }
        $script:TcTsResult = $r; $d.DialogResult = 'OK'; $d.Close()
    })
    try { [void]$d.ShowDialog($Owner) } finally { $tbK.Text = ''; $d.Dispose() }
    return $script:TcTsResult
}

function Start-TcBuildRunspace {
    <# Startet Invoke-TcBuild in einem eigenen Runspace (wie im Fenster, damit es reagiert).
       Gibt @{ Ps; Handle; Sync } zurueck. Auch fuer den Test des Fenster-Wegs (TC_BUILD_VIA_RUNSPACE=1). #>
    param($Cfg, [string]$VhdxPath, [int]$VhdxSizeGB = 16, [string]$Call = 'Invoke-TcBuild -Cfg $args[0]', [object[]]$More = @())
    $sync = [hashtable]::Synchronized(@{ Log = New-Object System.Collections.Concurrent.ConcurrentQueue[string]; Percent = 0; Status = ''; Done = $false; Error = $null; Summary = $null })
    $script:TcSync = $sync
    $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
    foreach ($v in 'TcRoot', 'TcCacheDir', 'TcLogDir', 'TcLogFile') { $rs.SessionStateProxy.SetVariable($v, (Get-Variable -Scope Script -Name $v).Value) }
    $rs.SessionStateProxy.SetVariable('TcSync', $sync)
    $rs.SessionStateProxy.SetVariable('VhdxPath', $VhdxPath)
    $rs.SessionStateProxy.SetVariable('VhdxSizeGB', $VhdxSizeGB)
    # Alle eigenen *-Tc*-Funktionen mitgeben (v0.3.2: Filter nach Verben, "Remove" fehlte)
    $fnDefs = (Get-ChildItem Function: | Where-Object { $_.Name -match '^[A-Za-z]+-Tc' } | ForEach-Object { "function $($_.Name) {`n$($_.Definition)`n}" }) -join "`n"
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($fnDefs + @'

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
# Die Funktionen verwenden $script:...; im Runspace liegen die Werte global -> in Skript-Scope holen
$script:TcSync = $TcSync; $script:TcRoot = $TcRoot; $script:TcCacheDir = $TcCacheDir
$script:TcLogDir = $TcLogDir; $script:TcLogFile = $TcLogFile
try { $TcSync.Summary = @(@@CALL@@)[-1] }
catch { $TcSync.Error = $_.Exception.Message; Write-TcLog ("ABBRUCH: " + $_.Exception.Message + " (" + $_.InvocationInfo.PositionMessage + ")") 'ERROR' }
finally { $TcSync.LastDataRoot = Get-Variable -Scope Script -Name TcLastDataRoot -ValueOnly -ErrorAction SilentlyContinue; $TcSync.Done = $true }
'@.Replace('@@CALL@@', $Call)).AddArgument($Cfg)
    foreach ($a in $More) { [void]$ps.AddArgument($a) }
    return @{ Ps = $ps; Handle = $ps.BeginInvoke(); Sync = $sync }
}

function Show-TcGui {
    <# Fenster zum Bauen. Mit -Stick (aus Get-TcSticks): Einstellungen eines vorhandenen Sticks aendern,
       vorbelegt, ohne Loeschen; leere Passwortfelder = bisheriges Passwort bleibt.
       Mit -Preset (ThinClientManager, ab v0.5.0): neuer Stick, vorbelegt mit den gewaehlten Verbindungen und
       Optionen; Passwoerter muessen eingegeben werden. #>
    param($Stick, $Preset)
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()
    $script:TcKeep = $null; $script:TcRestoreDir = $null
    if ($Stick) { $script:TcKeep = $Stick.Settings }

    $form = New-Object Windows.Forms.Form
    $form.Text = $(if ($Stick) { "Einstellungen des Sticks $($Stick.DataRoot) aendern (v$(Get-TcVersion))" } else { "Xubuntu Thin-Client-Stick erstellen (v$(Get-TcVersion))" })
    $form.Size = New-Object Drawing.Size(820, 990)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'; $form.MaximizeBox = $false
    $form.Font = New-Object Drawing.Font('Segoe UI', 9)

    $y = 12
    function Add-Label($text, $x, $yy, $w = 170) { $l = New-Object Windows.Forms.Label; $l.Text = $text; $l.Location = New-Object Drawing.Point($x, ($yy + 3)); $l.Size = New-Object Drawing.Size($w, 20); $form.Controls.Add($l); $l }
    function Add-TextBox($x, $yy, $w, [switch]$Password) { $t = New-Object Windows.Forms.TextBox; $t.Location = New-Object Drawing.Point($x, $yy); $t.Size = New-Object Drawing.Size($w, 24); if ($Password) { $t.UseSystemPasswordChar = $true }; $form.Controls.Add($t); $t }
    function Add-Header($text, $yy) { $l = New-Object Windows.Forms.Label; $l.Text = $text; $l.Font = New-Object Drawing.Font('Segoe UI', 10, [Drawing.FontStyle]::Bold); $l.Location = New-Object Drawing.Point(12, $yy); $l.Size = New-Object Drawing.Size(780, 22); $form.Controls.Add($l) }

    # --- USB-Stick ---
    Add-Header '1. USB-Stick' $y; $y += 26
    $cbDisk = New-Object Windows.Forms.ComboBox; $cbDisk.DropDownStyle = 'DropDownList'
    $cbDisk.Location = New-Object Drawing.Point(20, $y); $cbDisk.Size = New-Object Drawing.Size(640, 24); $form.Controls.Add($cbDisk)
    $btnRefresh = New-Object Windows.Forms.Button; $btnRefresh.Text = 'Aktualisieren'; $btnRefresh.Location = New-Object Drawing.Point(670, ($y - 1)); $btnRefresh.Size = New-Object Drawing.Size(115, 26); $form.Controls.Add($btnRefresh)
    $y += 30
    $chkExt = New-Object Windows.Forms.CheckBox; $chkExt.Text = 'Auch externe USB-Festplatten anzeigen (Vorsicht!)'; $chkExt.Location = New-Object Drawing.Point(20, $y); $chkExt.Size = New-Object Drawing.Size(370, 22); $form.Controls.Add($chkExt)
    $btnManage = New-Object Windows.Forms.Button; $btnManage.Text = 'Vorhandenen Stick verwalten ...'; $btnManage.Location = New-Object Drawing.Point(395, ($y - 2)); $btnManage.Size = New-Object Drawing.Size(195, 26); $form.Controls.Add($btnManage)
    $btnFromBak = New-Object Windows.Forms.Button; $btnFromBak.Text = 'Aus Sicherung laden ...'; $btnFromBak.Location = New-Object Drawing.Point(595, ($y - 2)); $btnFromBak.Size = New-Object Drawing.Size(190, 26); $form.Controls.Add($btnFromBak)
    $y += 24
    $chkConfirm = New-Object Windows.Forms.CheckBox; $chkConfirm.Text = 'Ich bestätige: ALLE DATEN auf dem gewählten Stick werden unwiderruflich GELÖSCHT.'
    $chkConfirm.ForeColor = [Drawing.Color]::DarkRed; $chkConfirm.Font = New-Object Drawing.Font('Segoe UI', 9, [Drawing.FontStyle]::Bold)
    $chkConfirm.Location = New-Object Drawing.Point(20, $y); $chkConfirm.Size = New-Object Drawing.Size(760, 22); $form.Controls.Add($chkConfirm)
    $y += 34

    # --- Verbindung ---
    Add-Header '2. Verbindung' $y; $y += 26
    # Mehrere Verbindungen (ab v0.4.1): Auswahl, die Felder darunter gelten fuer die gewaehlte Verbindung.
    # Bei mehr als einer erscheint am Thin Client vor jeder Anmeldung eine Auswahlliste.
    Add-Label 'Verbindung:' 20 $y | Out-Null
    $cbConn = New-Object Windows.Forms.ComboBox; $cbConn.DropDownStyle = 'DropDownList'
    $cbConn.Location = New-Object Drawing.Point(200, $y); $cbConn.Size = New-Object Drawing.Size(400, 24); $form.Controls.Add($cbConn)
    $btnConnAdd = New-Object Windows.Forms.Button; $btnConnAdd.Text = 'Neu'; $btnConnAdd.Location = New-Object Drawing.Point(610, ($y - 1)); $btnConnAdd.Size = New-Object Drawing.Size(70, 26); $form.Controls.Add($btnConnAdd)
    $btnConnDel = New-Object Windows.Forms.Button; $btnConnDel.Text = 'Entfernen'; $btnConnDel.Location = New-Object Drawing.Point(685, ($y - 1)); $btnConnDel.Size = New-Object Drawing.Size(100, 26); $form.Controls.Add($btnConnDel)
    $y += 30
    Add-Label 'RDP-Server:' 20 $y | Out-Null; $tbRdp = Add-TextBox 200 $y 400
    Add-Label 'Name:' 610 $y 45 | Out-Null; $tbConnName = Add-TextBox 655 $y 130; $y += 30
    Add-Label 'Windows-Domäne:' 20 $y | Out-Null; $tbDom = Add-TextBox 200 $y 400; $y += 30
    Add-Label 'RDP-Client (Autostart):' 20 $y | Out-Null
    $cbClient = New-Object Windows.Forms.ComboBox; $cbClient.DropDownStyle = 'DropDownList'; [void]$cbClient.Items.AddRange(@('FreeRDP', 'Remmina')); $cbClient.SelectedIndex = 0
    $cbClient.Location = New-Object Drawing.Point(200, $y); $cbClient.Size = New-Object Drawing.Size(200, 24); $form.Controls.Add($cbClient)
    $y += 30
    Add-Label 'RDP-Anmeldung:' 20 $y | Out-Null
    $cbLogin = New-Object Windows.Forms.ComboBox; $cbLogin.DropDownStyle = 'DropDownList'
    [void]$cbLogin.Items.AddRange(@('Benutzername und Passwort eingeben', 'Benutzername merken, nur Passwort eingeben (empfohlen)',
            'Benutzername fest vorgeben, nur Passwort eingeben', 'Automatisch anmelden - Windows-Passwort wird gespeichert (UNSICHER)'))
    $cbLogin.SelectedIndex = 1
    $cbLogin.Location = New-Object Drawing.Point(200, $y); $cbLogin.Size = New-Object Drawing.Size(555, 24); $form.Controls.Add($cbLogin)
    $y += 30
    Add-Label 'RDP-Benutzername:' 20 $y | Out-Null; $tbRdpUser = Add-TextBox 200 $y 220
    Add-Label 'Passwort:' 440 $y 90 | Out-Null; $tbRdpPw = Add-TextBox 535 $y 220 -Password
    $y += 28
    $chkCertIgnore = New-Object Windows.Forms.CheckBox; $chkCertIgnore.Checked = $false
    $chkCertIgnore.Text = 'Zertifikat des RDP-Servers nicht prüfen (UNSICHER, nur im geschützten Firmennetz)'
    $chkCertIgnore.Location = New-Object Drawing.Point(20, $y); $chkCertIgnore.Size = New-Object Drawing.Size(760, 22); $form.Controls.Add($chkCertIgnore)
    $y += 32

    # --- Passwoerter ---
    $lblPwHdr = New-Object Windows.Forms.Label; $lblPwHdr.Text = '3. Passwörter (mind. 8 Zeichen; werden nur als SHA-512-Hash gespeichert)'; $lblPwHdr.Font = New-Object Drawing.Font('Segoe UI', 10, [Drawing.FontStyle]::Bold); $lblPwHdr.Location = New-Object Drawing.Point(12, $y); $lblPwHdr.Size = New-Object Drawing.Size(780, 22); $form.Controls.Add($lblPwHdr); $y += 26
    Add-Label 'Passwort "admin":' 20 $y | Out-Null; $tbA1 = Add-TextBox 200 $y 220 -Password; Add-Label 'Wiederholen:' 440 $y 90 | Out-Null; $tbA2 = Add-TextBox 535 $y 220 -Password; $y += 30
    Add-Label 'Passwort "user":' 20 $y | Out-Null; $tbU1 = Add-TextBox 200 $y 220 -Password; Add-Label 'Wiederholen:' 440 $y 90 | Out-Null; $tbU2 = Add-TextBox 535 $y 220 -Password; $y += 28
    # Hinweis (Rueckmeldung 2026-12-18): Das admin-Passwort laesst sich nicht aus dem Stick zurueckholen
    $lblPwHint = Add-Label 'admin-Passwort gut aufbewahren: nicht aus dem Stick auslesbar; ein neues gilt nur für danach installierte Geräte.' 20 ($y - 4) 765
    $lblPwHint.ForeColor = [Drawing.Color]::DimGray; $y += 22

    # --- Cisco ---
    Add-Header '4. Cisco Secure Client (optional)' $y; $y += 26
    $chkCisco = New-Object Windows.Forms.CheckBox; $chkCisco.Text = 'Cisco Secure Client VPN installieren'; $chkCisco.Checked = $false
    $chkCisco.Location = New-Object Drawing.Point(20, $y); $chkCisco.Size = New-Object Drawing.Size(300, 22); $form.Controls.Add($chkCisco)
    $lblCiscoHint = Add-Label 'Ohne Haken: Kiosk verbindet direkt per RDP.' 330 ($y - 3) 450; $lblCiscoHint.ForeColor = [Drawing.Color]::DimGray
    $y += 28
    Add-Label 'VPN-Adresse:' 20 $y | Out-Null; $tbVpn = Add-TextBox 200 $y 470; $y += 30
    Add-Label 'Linux-Paket (.tar.gz/.deb):' 20 $y | Out-Null; $tbPkg = Add-TextBox 200 $y 470
    $btnPkg = New-Object Windows.Forms.Button; $btnPkg.Text = 'Auswählen ...'; $btnPkg.Location = New-Object Drawing.Point(680, ($y - 1)); $btnPkg.Size = New-Object Drawing.Size(105, 26); $form.Controls.Add($btnPkg); $y += 30
    Add-Label 'VPN-Profil (.xml):' 20 $y | Out-Null; $tbProf = Add-TextBox 200 $y 470
    $btnProf = New-Object Windows.Forms.Button; $btnProf.Text = 'Auswählen ...'; $btnProf.Location = New-Object Drawing.Point(680, ($y - 1)); $btnProf.Size = New-Object Drawing.Size(105, 26); $form.Controls.Add($btnProf); $y += 34
    $chkProtect = New-Object Windows.Forms.CheckBox; $chkProtect.Checked = $true
    $chkProtect.Text = 'Schutz: bereits installierte Thin Clients nicht automatisch erneut installieren (empfohlen)'
    $chkProtect.Location = New-Object Drawing.Point(20, $y); $chkProtect.Size = New-Object Drawing.Size(760, 22); $form.Controls.Add($chkProtect); $y += 24
    $chkWipe = New-Object Windows.Forms.CheckBox; $chkWipe.Checked = $true
    $chkWipe.Text = 'Ist die Platte nicht leer: vor dem Löschen einen Zufallscode eintippen lassen (empfohlen)'
    $chkWipe.Location = New-Object Drawing.Point(20, $y); $chkWipe.Size = New-Object Drawing.Size(760, 22); $form.Controls.Add($chkWipe); $y += 24
    $chkTerm = New-Object Windows.Forms.CheckBox; $chkTerm.Checked = $true
    $chkTerm.Text = 'Terminal für den Kiosk-Benutzer "user" sperren, auch Strg+Alt+T (empfohlen)'
    $chkTerm.Location = New-Object Drawing.Point(20, $y); $chkTerm.Size = New-Object Drawing.Size(760, 22); $form.Controls.Add($chkTerm); $y += 24
    $chkUpd = New-Object Windows.Forms.CheckBox; $chkUpd.Checked = $false
    $chkUpd.Text = 'Updates schon bei der Installation einspielen (ca. 7 Minuten länger; sonst später über die Übersichtsseite)'
    $chkUpd.Location = New-Object Drawing.Point(20, $y); $chkUpd.Size = New-Object Drawing.Size(760, 22); $form.Controls.Add($chkUpd); $y += 24
    $chkReadOnly = New-Object Windows.Forms.CheckBox; $chkReadOnly.Checked = $false
    $chkReadOnly.Text = 'Nur-Lesen-Modus: Änderungen am Thin Client sind nach jedem Neustart weg (keine automatischen Updates!)'
    $chkReadOnly.Location = New-Object Drawing.Point(20, $y); $chkReadOnly.Size = New-Object Drawing.Size(760, 22); $form.Controls.Add($chkReadOnly); $y += 24
    $chkVnc = New-Object Windows.Forms.CheckBox; $chkVnc.Checked = $true
    $chkVnc.Text = 'Fernwartung: Bildschirm über die Übersichtsseite ansehen und bedienen (VNC, nur über SSH)'
    $chkVnc.Location = New-Object Drawing.Point(20, $y); $chkVnc.Size = New-Object Drawing.Size(760, 22); $form.Controls.Add($chkVnc); $y += 24
    $chkVncAsk = New-Object Windows.Forms.CheckBox; $chkVncAsk.Checked = $true
    $chkVncAsk.Text = 'Benutzer am Thin Client muss jedes Mal zustimmen (empfohlen)'
    $chkVncAsk.Location = New-Object Drawing.Point(40, $y); $chkVncAsk.Size = New-Object Drawing.Size(740, 22); $form.Controls.Add($chkVncAsk); $y += 24
    $chkTs = New-Object Windows.Forms.CheckBox; $chkTs.Checked = $false
    $chkTs.Text = 'Fernzugang über Tailscale/Headscale: Thin Client meldet sich im Tailnet an (nur SSH)'
    $chkTs.Location = New-Object Drawing.Point(20, $y); $chkTs.Size = New-Object Drawing.Size(560, 22); $form.Controls.Add($chkTs)
    $btnTs = New-Object Windows.Forms.Button; $btnTs.Text = 'Tailnet ...'; $btnTs.Location = New-Object Drawing.Point(680, ($y - 2)); $btnTs.Size = New-Object Drawing.Size(105, 26); $form.Controls.Add($btnTs); $y += 32
    $script:TcTs = [pscustomobject]@{ Server = ''; Tags = 'tag:thinclient'; Key = '' }

    # --- Fortschritt + Log ---
    $btnBuild = New-Object Windows.Forms.Button; $btnBuild.Text = 'Stick erstellen'; $btnBuild.Font = New-Object Drawing.Font('Segoe UI', 10, [Drawing.FontStyle]::Bold)
    $btnBuild.Location = New-Object Drawing.Point(20, $y); $btnBuild.Size = New-Object Drawing.Size(180, 34); $form.Controls.Add($btnBuild)
    $btnClose = New-Object Windows.Forms.Button; $btnClose.Text = 'Schließen'; $btnClose.Location = New-Object Drawing.Point(210, $y); $btnClose.Size = New-Object Drawing.Size(110, 34); $form.Controls.Add($btnClose)
    $lblStatus = Add-Label '' 335 ($y + 5) 450
    $y += 42
    $bar = New-Object Windows.Forms.ProgressBar; $bar.Location = New-Object Drawing.Point(20, $y); $bar.Size = New-Object Drawing.Size(765, 22); $form.Controls.Add($bar); $y += 30
    $tbLog = New-Object Windows.Forms.TextBox; $tbLog.Multiline = $true; $tbLog.ReadOnly = $true; $tbLog.ScrollBars = 'Vertical'
    $tbLog.Font = New-Object Drawing.Font('Consolas', 8.5); $tbLog.Location = New-Object Drawing.Point(20, $y); $tbLog.Size = New-Object Drawing.Size(765, (940 - $y - 20)); $form.Controls.Add($tbLog)

    # --- Verhalten ---
    $refresh = {
        $cbDisk.Items.Clear()
        $script:TcDiskList = @(Get-TcUsbDisks -IncludeExternalHdd:$chkExt.Checked)
        foreach ($d in $script:TcDiskList) { [void]$cbDisk.Items.Add($d.Display) }
        if ($cbDisk.Items.Count -gt 0) { $cbDisk.SelectedIndex = 0 } else { [void]$cbDisk.Items.Add('(kein USB-Wechseldatenträger gefunden)'); $cbDisk.SelectedIndex = 0 }
        $chkConfirm.Checked = $false
    }
    $btnRefresh.Add_Click($refresh); $chkExt.Add_CheckedChanged($refresh)
    $cbDisk.Add_SelectedIndexChanged({ $chkConfirm.Checked = $false })
    $btnPkg.Add_Click({ $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = 'Cisco Secure Client Linux (*.tar.gz;*.tgz;*.deb)|*.tar.gz;*.tgz;*.deb|Alle Dateien (*.*)|*.*'; if ($d.ShowDialog() -eq 'OK') { $tbPkg.Text = $d.FileName } })
    $btnProf.Add_Click({ $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = 'VPN-Profil (*.xml)|*.xml'; if ($d.ShowDialog() -eq 'OK') { $tbProf.Text = $d.FileName } })
    $btnClose.Add_Click({ $form.Close() })
    # Cisco-Felder nur aktiv (und Pflicht), wenn der Haken gesetzt ist
    $ciscoToggle = { foreach ($c in $tbVpn, $tbPkg, $btnPkg, $tbProf, $btnProf) { $c.Enabled = $chkCisco.Checked } }
    $chkCisco.Add_CheckedChanged($ciscoToggle); & $ciscoToggle
    # RDP-Anmeldung: Benutzername nur bei "fest"/"automatisch", Passwort nur bei "automatisch".
    # Remmina kann weder merken noch automatisch anmelden.
    $script:TcLoginWarned = $false
    # Vorbelegen aus vorhandenem Stick oder Sicherung (leere Passwortfelder = bisheriges Passwort bleibt)
    # --- Verbindungsliste: $script:TcConns[i] haelt die Felder jeder Verbindung, $script:TcConnIdx die gewaehlte ---
    $newConn = { [pscustomobject]@{ RdpName = ''; RdpServer = ''; RdpDomain = ''; RdpLogin = $(if ($cbClient.SelectedIndex -eq 1) { 'manual' } else { 'remember' }); RdpUser = ''; RdpPassword = ''; RdpPasswordB64 = ''; RdpCertIgnore = $false } }
    $connFromCfg = { param($c) [pscustomobject]@{ RdpName = (Get-TcCfgValue $c 'RdpName'); RdpServer = (Get-TcCfgValue $c 'RdpServer'); RdpDomain = (Get-TcCfgValue $c 'RdpDomain')
            RdpLogin = (Get-TcCfgValue $c 'RdpLogin'); RdpUser = (Get-TcCfgValue $c 'RdpUser'); RdpPassword = ''; RdpPasswordB64 = (Get-TcCfgValue $c 'RdpPasswordB64'); RdpCertIgnore = (Test-TcFlag $c 'RdpCertIgnore') } }
    $script:TcConns = New-Object System.Collections.ArrayList; [void]$script:TcConns.Add((& $newConn)); $script:TcConnIdx = 0; $script:TcConnBusy = $false
    $saveConn = {
        if ($script:TcConnIdx -lt 0 -or $script:TcConnIdx -ge $script:TcConns.Count) { return }
        $c = $script:TcConns[$script:TcConnIdx]
        $c.RdpName = $tbConnName.Text.Trim(); $c.RdpServer = $tbRdp.Text.Trim(); $c.RdpDomain = $tbDom.Text.Trim()
        $c.RdpLogin = @('manual', 'remember', 'fixed', 'auto')[$cbLogin.SelectedIndex]
        $c.RdpUser = $(if ($cbLogin.SelectedIndex -in 2, 3) { $tbRdpUser.Text.Trim() } else { '' })
        $c.RdpPassword = $(if ($cbLogin.SelectedIndex -eq 3) { $tbRdpPw.Text } else { '' })
        if ($cbLogin.SelectedIndex -ne 3) { $c.RdpPasswordB64 = '' }
        $c.RdpCertIgnore = $chkCertIgnore.Checked
    }
    $connItems = {
        $script:TcConnBusy = $true
        $cbConn.Items.Clear()
        for ($i = 0; $i -lt $script:TcConns.Count; $i++) {
            $c = $script:TcConns[$i]
            $nm = $(if ($c.RdpName) { $c.RdpName } elseif ($i -eq 0) { 'Firmen-PC' } else { "Verbindung $($i + 1)" })
            [void]$cbConn.Items.Add("$($i + 1): $nm$(if ($c.RdpServer) { " ($($c.RdpServer))" })")
        }
        $cbConn.SelectedIndex = $script:TcConnIdx
        $btnConnDel.Enabled = $script:TcConns.Count -gt 1; $btnConnAdd.Enabled = $script:TcConns.Count -lt 9
        $script:TcConnBusy = $false
    }
    $loadConn = {
        $c = $script:TcConns[$script:TcConnIdx]
        if ($c.RdpLogin -eq 'auto') { $script:TcLoginWarned = $true }
        $tbConnName.Text = $c.RdpName; $tbRdp.Text = $c.RdpServer; $tbDom.Text = $c.RdpDomain
        $cbLogin.SelectedIndex = [math]::Max(0, [array]::IndexOf(@('manual', 'remember', 'fixed', 'auto'), [string]$c.RdpLogin))
        $tbRdpUser.Text = $c.RdpUser; $tbRdpPw.Text = $c.RdpPassword
        $script:TcCertQuiet = $true; $chkCertIgnore.Checked = [bool]$c.RdpCertIgnore; $script:TcCertQuiet = $false
    }
    $cbConn.Add_SelectedIndexChanged({
        if ($script:TcConnBusy -or $cbConn.SelectedIndex -lt 0 -or $cbConn.SelectedIndex -eq $script:TcConnIdx) { return }
        & $saveConn; $script:TcConnIdx = $cbConn.SelectedIndex; & $loadConn; & $connItems
    })
    $btnConnAdd.Add_Click({
        & $saveConn; [void]$script:TcConns.Add((& $newConn)); $script:TcConnIdx = $script:TcConns.Count - 1
        & $loadConn; & $connItems; [void]$tbRdp.Focus()
    })
    $btnConnDel.Add_Click({
        if ($script:TcConns.Count -le 1) { return }
        $c = $script:TcConns[$script:TcConnIdx]
        if ([Windows.Forms.MessageBox]::Show("Verbindung $($script:TcConnIdx + 1) ($($c.RdpServer)) entfernen?", 'Verbindung entfernen', 'YesNo', 'Question') -ne 'Yes') { return }
        $script:TcConns.RemoveAt($script:TcConnIdx); $script:TcConnIdx = [math]::Max(0, $script:TcConnIdx - 1)
        & $loadConn; & $connItems
    })
    $prefill = {
        param($s)
        $cbClient.SelectedIndex = $(if ($s.RdpClient -eq 'remmina') { 1 } else { 0 })
        $script:TcConns.Clear(); [void]$script:TcConns.Add((& $connFromCfg $s))
        foreach ($x in @(Get-TcRdpExtra $s)) { [void]$script:TcConns.Add((& $connFromCfg $x)) }
        $script:TcConnIdx = 0; & $loadConn; & $connItems
        $chkCisco.Checked = [bool]$s.CiscoEnabled; $tbVpn.Text = $s.VpnAddress; $tbPkg.Text = $s.CiscoPackage; $tbProf.Text = $s.CiscoProfile
        $chkProtect.Checked = [bool]$s.ProtectInstalled; $chkTerm.Checked = [bool]$s.LockTerminal; $chkReadOnly.Checked = [bool]$s.ReadOnlyMode; $chkUpd.Checked = [bool]$s.InstallUpdates
        $script:TcVncQuiet = $true; $chkVnc.Checked = Test-TcFlagOn $s 'VncEnabled'; $chkVncAsk.Checked = Test-TcFlagOn $s 'VncConsent'
        $chkWipe.Checked = Test-TcFlagOn $s 'WipeConfirm'
        $script:TcTs = [pscustomobject]@{ Server = (Get-TcCfgValue $s 'TailscaleServer'); Tags = (Get-TcTailscaleTags $s); Key = (Get-TcCfgValue $s 'TailscaleAuthKey') }
        $chkTs.Checked = Test-TcFlag $s 'TailscaleEnabled'; $script:TcVncQuiet = $false
        $lblPwHdr.Text = '3. Passwörter (leer lassen = bisheriges Passwort bleibt; neu: mind. 8 Zeichen)'
    }
    if ($Stick) { & $prefill $Stick.Settings }
    elseif ($Preset) { & $prefill $Preset; $lblPwHdr.Text = '3. Passwörter (mind. 8 Zeichen; werden nur als SHA-512-Hash gespeichert)'; $btnManage.Visible = $false }   # verwalten: im Manager-Reiter
    else { & $connItems }
    $loginToggle = {
        if ($cbClient.SelectedIndex -eq 1 -and $cbLogin.SelectedIndex -in 1, 3) { $cbLogin.SelectedIndex = 0 }
        $tbRdpUser.Enabled = $cbLogin.SelectedIndex -in 2, 3
        $tbRdpPw.Enabled = $cbLogin.SelectedIndex -eq 3
        if (-not $tbRdpPw.Enabled) { $tbRdpPw.Text = '' }
        if ($cbLogin.SelectedIndex -eq 3 -and -not $script:TcLoginWarned) {
            $script:TcLoginWarned = $true
            [void][Windows.Forms.MessageBox]::Show(("Bei der automatischen Anmeldung wird das Windows-Passwort gespeichert:`n" +
                    "- auf dem Stick (lesbar) und`n- auf jedem installierten Thin Client.`n`n" +
                    "Wer den Stick oder ein Gerät mitnimmt, kann sich damit am Firmen-PC anmelden. " +
                    "Jeder, der vor dem Thin Client sitzt, ist sofort angemeldet.`n`n" +
                    "Nur verwenden, wenn das Gerät sicher steht und das Konto wenig Rechte hat."), 'Achtung: Passwort wird gespeichert', 'OK', 'Warning')
        }
    }
    $cbLogin.Add_SelectedIndexChanged($loginToggle); $cbClient.Add_SelectedIndexChanged($loginToggle); & $loginToggle
    # Zertifikat nicht pruefen: beim Anhaken einmal deutlich warnen
    $script:TcVncQuiet = $false
    $chkVnc.Add_CheckedChanged({ $chkVncAsk.Enabled = $chkVnc.Checked }); $chkVncAsk.Enabled = $chkVnc.Checked   # auch nach dem Vorbelegen
    $chkVncAsk.Add_CheckedChanged({
        if (-not $chkVncAsk.Checked -and -not $script:TcVncQuiet) {
            [void][Windows.Forms.MessageBox]::Show(("Ohne Zustimmung kann jeder mit dem SSH-Schlüssel und dem Passwort von admin den Bildschirm " +
                    "ansehen und bedienen, ohne dass der Benutzer gefragt wird. Am Thin Client erscheint nur ein Hinweis.`n`n" +
                    "Nur verwenden, wenn die Benutzer darüber informiert sind (Datenschutz, ggf. Betriebsrat)."), 'Achtung: Fernwartung ohne Zustimmung', 'OK', 'Warning')
        }
    })
    $tsToggle = { $btnTs.Enabled = $chkTs.Checked }
    $chkTs.Add_CheckedChanged({
        & $tsToggle
        if ($chkTs.Checked -and -not $script:TcVncQuiet -and -not $script:TcTs.Key) {
            $r = Show-TcTailscaleDialog -Current $script:TcTs -Owner $form
            if ($r) { $script:TcTs = $r } else { $chkTs.Checked = $false }
        }
    })
    $btnTs.Add_Click({ $r = Show-TcTailscaleDialog -Current $script:TcTs -Owner $form; if ($r) { $script:TcTs = $r } })
    & $tsToggle
    $chkWipe.Add_CheckedChanged({
        if (-not $chkWipe.Checked -and -not $script:TcVncQuiet) {
            [void][Windows.Forms.MessageBox]::Show(("Ohne Rückfrage löscht der Stick JEDEN Rechner, von dem er startet, nach 15 Sekunden Warnung, " +
                    "auch einen Büro-PC mit Windows, in dem der Stick nur vergessen wurde.`n`n" +
                    "Nur abwählen, wenn viele Geräte ohne Aufsicht installiert werden und der Stick danach sicher verwahrt wird."), 'Achtung: Löschen ohne Rückfrage', 'OK', 'Warning')
        }
    })
    $chkCertIgnore.Add_CheckedChanged({
        if ($chkCertIgnore.Checked -and -not $script:TcCertQuiet) {
            [void][Windows.Forms.MessageBox]::Show(("Ohne Zertifikatsprüfung merkt der Thin Client nicht, wenn sich ein anderes Gerät " +
                    "als Firmen-PC ausgibt (Man-in-the-Middle). Anmeldedaten und Bildschirminhalt könnten dann mitgelesen werden.`n`n" +
                    "Nur verwenden, wenn Thin Client und Firmen-PC in einem geschützten Netz stehen (oder über das Cisco-VPN verbinden) " +
                    "und die Frage nach einem geänderten Zertifikat stört."), 'Achtung: keine Zertifikatsprüfung', 'OK', 'Warning')
        }
    })
    & $refresh
    if ($VhdxPath) { $cbDisk.Items.Clear(); [void]$cbDisk.Items.Add("TESTMODUS: VHDX $VhdxPath ($VhdxSizeGB GB) - kein USB-Stick"); $cbDisk.SelectedIndex = 0; $cbDisk.Enabled = $false; $btnRefresh.Enabled = $false; $chkExt.Enabled = $false }
    if ($Stick) {
        $cbDisk.Items.Clear(); [void]$cbDisk.Items.Add("$($Stick.Display)  - nichts wird gelöscht"); $cbDisk.SelectedIndex = 0
        foreach ($c in $cbDisk, $btnRefresh, $chkExt, $btnManage, $btnFromBak) { $c.Enabled = $false }
        $chkConfirm.Visible = $false
        $btnBuild.Text = 'Einstellungen speichern'
    }
    $btnManage.Add_Click({
        if ($script:TcBusy) { return }
        Show-TcManageGui
        $script:TcBusy = $false; $script:TcSync = $null
        & $refresh
    })
    $btnFromBak.Add_Click({
        if ($script:TcBusy) { return }
        $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = 'Thin-Client-Sicherung (*.tcbak)|*.tcbak|Alle Dateien (*.*)|*.*'
        if ($d.ShowDialog() -ne 'OK') { return }
        $pw = Read-TcPasswordDialog -Title 'Sicherung öffnen' -Text "Passwort der Sicherung $(Split-Path -Leaf $d.FileName):"
        if (-not $pw) { return }
        $dir = New-TcPrivateTempDir 'tc-restore' -AllowAdmins
        $form.Cursor = 'WaitCursor'
        try { $s = Expand-TcBackup -Path $d.FileName -Password $pw -Dir $dir }
        catch {
            Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
            [void][Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Sicherung nicht lesbar', 'OK', 'Error'); return
        } finally { $form.Cursor = 'Default'; $pw = $null }
        if ($script:TcRestoreDir) { Remove-Item -LiteralPath $script:TcRestoreDir -Recurse -Force -ErrorAction SilentlyContinue }
        $script:TcRestoreDir = $dir; $script:TcKeep = $s
        & $prefill $s
        $n = @(Get-ChildItem -LiteralPath (Join-Path $dir 'reports') -Directory -ErrorAction SilentlyContinue).Count
        [void][Windows.Forms.MessageBox]::Show(("Einstellungen aus der Sicherung übernommen.`n`n" +
                "Passwortfelder leer lassen = Passwörter aus der Sicherung bleiben.`n" +
                "Nach dem Bau werden $n Gerät(e) in reports\ aufgespielt (mit SSH-Schlüsseln).`n`nJetzt den Stick auswählen und bestätigen."), 'Sicherung geladen', 'OK', 'Information')
    })
    $script:TcBusy = $false
    $form.Add_FormClosing({ param($s, $e) if ($script:TcBusy) { [void][Windows.Forms.MessageBox]::Show('Bitte warten, bis der Vorgang abgeschlossen ist. Ein Abbruch würde einen unbrauchbaren Stick hinterlassen.', 'Läuft noch', 'OK', 'Warning'); $e.Cancel = $true } })
    $form.Add_FormClosed({ if ($script:TcRestoreDir) { Remove-Item -LiteralPath $script:TcRestoreDir -Recurse -Force -ErrorAction SilentlyContinue; $script:TcRestoreDir = $null } })

    $timer = New-Object Windows.Forms.Timer; $timer.Interval = 250
    $btnBuild.Add_Click({
        $disk = $null
        if (-not $VhdxPath -and -not $Stick) {
            if ($cbDisk.SelectedIndex -ge 0 -and $cbDisk.SelectedIndex -lt $script:TcDiskList.Count) { $disk = $script:TcDiskList[$cbDisk.SelectedIndex] }
        }
        $errs = New-Object System.Collections.Generic.List[string]
        if (-not $VhdxPath -and -not $Stick -and -not $chkConfirm.Checked) { $errs.Add('Bitte bestätigen, dass der Stick gelöscht wird.') }
        if ($tbA1.Text -ne $tbA2.Text) { $errs.Add('Die Passwörter für admin stimmen nicht überein.') }
        if ($tbU1.Text -ne $tbU2.Text) { $errs.Add('Die Passwörter für user stimmen nicht überein.') }
        & $saveConn
        $c1 = $script:TcConns[0]
        $cfg = [pscustomobject]@{
            DiskNumber = $(if ($disk) { $disk.Number } else { $null }); DiskSizeBytes = $(if ($disk) { $disk.SizeBytes } else { $null })
            CiscoEnabled = $chkCisco.Checked
            VpnAddress = $(if ($chkCisco.Checked) { $tbVpn.Text.Trim() } else { '' })
            RdpClient = $cbClient.SelectedItem.ToString().ToLower()
            RdpName = $c1.RdpName; RdpServer = $c1.RdpServer; RdpDomain = $c1.RdpDomain; RdpLogin = $c1.RdpLogin; RdpUser = $c1.RdpUser
            RdpPassword = $c1.RdpPassword; RdpPasswordB64 = $c1.RdpPasswordB64; RdpCertIgnore = $c1.RdpCertIgnore
            RdpExtra = @($script:TcConns | Select-Object -Skip 1 | ForEach-Object { $_.PSObject.Copy() })
            AdminPassword = $tbA1.Text; UserPassword = $tbU1.Text
            AdminPasswordHash = $null; UserPasswordHash = $null
            CiscoPackage = $(if ($chkCisco.Checked) { $tbPkg.Text.Trim() } else { '' }); CiscoProfile = $(if ($chkCisco.Checked) { $tbProf.Text.Trim() } else { '' }); ProtectInstalled = $chkProtect.Checked
            ReadOnlyMode = $chkReadOnly.Checked; LockTerminal = $chkTerm.Checked; InstallUpdates = $chkUpd.Checked
            VncEnabled = $chkVnc.Checked; VncConsent = $chkVncAsk.Checked; WipeConfirm = $chkWipe.Checked
            TailscaleEnabled = $chkTs.Checked; TailscaleServer = $(if ($chkTs.Checked) { $script:TcTs.Server } else { '' })
            TailscaleTags = $(if ($chkTs.Checked) { $script:TcTs.Tags } else { 'tag:thinclient' }); TailscaleAuthKey = $(if ($chkTs.Checked) { $script:TcTs.Key } else { '' })
        }
        Merge-TcKeptSecrets -Cfg $cfg -Keep $script:TcKeep
        foreach ($m in (Test-TcConfig $cfg)) { $errs.Add($m) }
        if ($errs.Count) { [void][Windows.Forms.MessageBox]::Show(($errs -join "`n"), 'Bitte prüfen', 'OK', 'Warning'); return }

        if ($Stick) {
            if ([Windows.Forms.MessageBox]::Show("Einstellungen auf dem Stick $($Stick.DataRoot) ändern?`n`nNichts wird gelöscht. Gilt nur für künftige Installationen; bereits installierte Thin Clients bleiben, wie sie sind.", 'Einstellungen speichern', 'YesNo', 'Question') -ne 'Yes') { return }
        } elseif (-not $VhdxPath) {
            $vols = Get-TcDiskVolumesText $disk.Number
            $q = "Wirklich ALLE Daten löschen?`n`n$($disk.Display)`nLaufwerke: $vols`n`nDieser Vorgang kann nicht rückgängig gemacht werden."
            if ([Windows.Forms.MessageBox]::Show($q, 'Letzte Bestätigung', 'YesNo', 'Warning', 'Button2') -ne 'Yes') { return }
        }
        foreach ($t in $tbA1, $tbA2, $tbU1, $tbU2, $tbRdpPw) { $t.Text = '' }
        foreach ($c in $script:TcConns) { $c.RdpPassword = '' }

        # Hintergrund-Runspace, damit das Fenster reagiert
        # (v0.4.0 bis v0.4.5 fehlten hier die Zweige fuer einen NEUEN Stick - nur "Einstellungen aendern" lief)
        if ($Stick) { $bg = Start-TcBuildRunspace -Cfg $cfg -Call 'Invoke-TcStickUpdate -DataRoot $args[1] -Cfg $args[0]' -More @($Stick.DataRoot) }
        elseif ($script:TcRestoreDir) {
            # Neuer Stick aus einer Sicherung: Invoke-TcBuildFromBackup spielt danach reports\ auf und loescht den Ordner
            $bg = Start-TcBuildRunspace -Cfg $cfg -Call 'Invoke-TcBuildFromBackup -Cfg $args[0] -RestoreDir $args[1]' -More @($script:TcRestoreDir) -VhdxPath $VhdxPath -VhdxSizeGB $VhdxSizeGB
            $script:TcRestoreDir = $null
        }
        else { $bg = Start-TcBuildRunspace -Cfg $cfg -VhdxPath $VhdxPath -VhdxSizeGB $VhdxSizeGB }
        $script:TcBusy = $true
        foreach ($c in $btnBuild, $btnClose, $chkCisco) { $c.Enabled = $false }
        if (-not $VhdxPath -and -not $Stick) { foreach ($c in $cbDisk, $btnRefresh, $btnManage, $btnFromBak) { $c.Enabled = $false } }   # wie im Timer
        $script:TcHandle = $bg.Handle; $script:TcPs = $bg.Ps
        $timer.Start()
    })

    $timer.Add_Tick({
        $s = $script:TcSync; if (-not $s) { return }
        $line = $null
        while ($s.Log.TryDequeue([ref]$line)) { $tbLog.AppendText($line + "`r`n") }
        $bar.Value = [math]::Max(0, [math]::Min(100, [int]$s.Percent)); $lblStatus.Text = $s.Status
        if ($s.Done) {
            $timer.Stop(); $script:TcBusy = $false
            try { $script:TcPs.EndInvoke($script:TcHandle) } catch { }
            $script:TcPs.Runspace.Close(); $script:TcPs.Dispose()
            $btnClose.Enabled = $true; $btnBuild.Enabled = $true; $chkCisco.Enabled = $true; if (-not $VhdxPath -and -not $Stick) { $cbDisk.Enabled = $true; $btnRefresh.Enabled = $true; $btnManage.Enabled = $true; $btnFromBak.Enabled = $true }
            if ($s.Error) { [void][Windows.Forms.MessageBox]::Show("Fehler:`n`n$($s.Error)`n`nDetails im Log:`n$($script:TcLogFile)", 'Abbruch', 'OK', 'Error') }
            else { [void][Windows.Forms.MessageBox]::Show($s.Summary, 'Zusammenfassung', 'OK', 'Information') }
            $script:TcSync = $null
        }
    })

    [void]$form.ShowDialog()
}

function Read-TcPasswordDialog {
    <# Kleines Passwortfenster. Mit -Confirm zweimal eingeben, mindestens 12 Zeichen. $null = Abbruch. #>
    param([string]$Title, [string]$Text, [switch]$Confirm, [string]$Hint = 'Mindestens 12 Zeichen. Ohne dieses Passwort ist die Sicherung nicht lesbar - gut aufbewahren.')
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $f = New-Object Windows.Forms.Form
    $f.Text = $Title; $f.StartPosition = 'CenterParent'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.Font = New-Object Drawing.Font('Segoe UI', 9); $f.Size = New-Object Drawing.Size(480, $(if ($Confirm) { 245 } else { 175 }))
    $l = New-Object Windows.Forms.Label; $l.Text = $Text; $l.Location = New-Object Drawing.Point(14, 12); $l.Size = New-Object Drawing.Size(440, 36); $f.Controls.Add($l)
    $t1 = New-Object Windows.Forms.TextBox; $t1.UseSystemPasswordChar = $true; $t1.Location = New-Object Drawing.Point(14, 52); $t1.Size = New-Object Drawing.Size(435, 24); $f.Controls.Add($t1)
    $y = 86; $t2 = $null
    if ($Confirm) {
        $l2 = New-Object Windows.Forms.Label; $l2.Text = 'Wiederholen:'; $l2.Location = New-Object Drawing.Point(14, $y); $l2.Size = New-Object Drawing.Size(200, 20); $f.Controls.Add($l2)
        $t2 = New-Object Windows.Forms.TextBox; $t2.UseSystemPasswordChar = $true; $t2.Location = New-Object Drawing.Point(14, ($y + 22)); $t2.Size = New-Object Drawing.Size(435, 24); $f.Controls.Add($t2)
        $hint = New-Object Windows.Forms.Label; $hint.Text = $Hint
        $hint.ForeColor = [Drawing.Color]::DimGray; $hint.Location = New-Object Drawing.Point(14, ($y + 52)); $hint.Size = New-Object Drawing.Size(440, 20); $f.Controls.Add($hint)
        $y += 80
    }
    $ok = New-Object Windows.Forms.Button; $ok.Text = 'OK'; $ok.DialogResult = 'OK'; $ok.Location = New-Object Drawing.Point(270, $y); $ok.Size = New-Object Drawing.Size(85, 28); $f.Controls.Add($ok)
    $ca = New-Object Windows.Forms.Button; $ca.Text = 'Abbrechen'; $ca.DialogResult = 'Cancel'; $ca.Location = New-Object Drawing.Point(364, $y); $ca.Size = New-Object Drawing.Size(85, 28); $f.Controls.Add($ca)
    $f.AcceptButton = $ok; $f.CancelButton = $ca
    try {
        while ($true) {
            if ($f.ShowDialog() -ne 'OK') { return $null }
            if ($Confirm) {
                if ($t1.Text -ne $t2.Text) { [void][Windows.Forms.MessageBox]::Show('Die beiden Eingaben stimmen nicht überein.', $Title, 'OK', 'Warning'); continue }
                if ($t1.Text.Length -lt 12) { [void][Windows.Forms.MessageBox]::Show('Bitte mindestens 12 Zeichen.', $Title, 'OK', 'Warning'); continue }
            } elseif (-not $t1.Text) { continue }
            return $t1.Text
        }
    } finally { $f.Dispose() }
}

function Show-TcManageGui {
    <# Stick verwalten: Einstellungen aendern, Updates, Sichern, Wiederherstellen, Neu bauen.
       Mit -Container (ThinClientManager, ab v0.5.0) werden die Bedienelemente in diesen Container (Reiter)
       gelegt und die Funktion kehrt sofort zurueck. Alle Elemente liegen in $script:TcMg, weil die
       Ereignisse dann erst nach dem Ende der Funktion ausgeloest werden (keine lokalen Variablen mehr). #>
    param([string]$DataRoot, $Container)
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()
    $script:TcMg = @{ DataRoot = $DataRoot; Embedded = [bool]$Container }
    if ($Container) { $script:TcMg.form = $Container }
    else {
        $script:TcMg.form = New-Object Windows.Forms.Form
        $script:TcMg.form.Text = "Thin-Client-Stick verwalten (v$(Get-TcVersion))"
        $script:TcMg.form.Size = New-Object Drawing.Size(820, 760)
        $script:TcMg.form.StartPosition = 'CenterScreen'; $script:TcMg.form.FormBorderStyle = 'FixedDialog'; $script:TcMg.form.MaximizeBox = $false
        $script:TcMg.form.Font = New-Object Drawing.Font('Segoe UI', 9)
    }
    $script:TcMg.hdr = { param($text, $yy) $l = New-Object Windows.Forms.Label; $l.Text = $text; $l.Font = New-Object Drawing.Font('Segoe UI', 10, [Drawing.FontStyle]::Bold); $l.Location = New-Object Drawing.Point(12, $yy); $l.Size = New-Object Drawing.Size(780, 22); $script:TcMg.form.Controls.Add($l) }

    $y = 12
    & $script:TcMg.hdr '1. Stick' $y; $y += 26
    $script:TcMg.cb = New-Object Windows.Forms.ComboBox; $script:TcMg.cb.DropDownStyle = 'DropDownList'; $script:TcMg.cb.Location = New-Object Drawing.Point(20, $y); $script:TcMg.cb.Size = New-Object Drawing.Size(640, 24); $script:TcMg.form.Controls.Add($script:TcMg.cb)
    $script:TcMg.btnFind = New-Object Windows.Forms.Button; $script:TcMg.btnFind.Text = 'Neu suchen'; $script:TcMg.btnFind.Location = New-Object Drawing.Point(670, ($y - 1)); $script:TcMg.btnFind.Size = New-Object Drawing.Size(115, 26); $script:TcMg.form.Controls.Add($script:TcMg.btnFind)
    $y += 32
    $script:TcMg.lblInfo = New-Object Windows.Forms.Label; $script:TcMg.lblInfo.Location = New-Object Drawing.Point(20, $y); $script:TcMg.lblInfo.Size = New-Object Drawing.Size(765, 66); $script:TcMg.form.Controls.Add($script:TcMg.lblInfo)
    $y += 72
    & $script:TcMg.hdr '2. Aufgaben (Änderungen gelten nur für künftige Installationen)' $y; $y += 28
    $rows = @(
        @('Einstellungen ändern ...', 'RDP-Server, Anmeldung, Passwörter, Cisco, Schutz, Nur-Lesen'),
        @('Nach Updates suchen', 'Neue Version dieses Programms (GitHub) und neues Xubuntu prüfen und einspielen'),
        @('Sichern ...', 'Verschlüsselte Datei: Einstellungen, Reports mit SSH-Schlüsseln, Cisco-Dateien'),
        @('Wiederherstellen ...', 'Sicherung auf diesen Stick zurückspielen (Einstellungen ersetzt, Reports ergänzt)'),
        @('Neu bauen ...', 'Stick LÖSCHEN und mit neuestem Xubuntu neu schreiben; Einstellungen und Reports bleiben')
    )
    $script:TcMg.btns = @()
    foreach ($r in $rows) {
        $b = New-Object Windows.Forms.Button; $b.Text = $r[0]; $b.Location = New-Object Drawing.Point(20, $y); $b.Size = New-Object Drawing.Size(200, 30); $script:TcMg.form.Controls.Add($b)
        $l = New-Object Windows.Forms.Label; $l.Text = $r[1]; $l.Location = New-Object Drawing.Point(232, ($y + 7)); $l.Size = New-Object Drawing.Size(555, 20); $script:TcMg.form.Controls.Add($l)
        $script:TcMg.btns += $b; $y += 36
    }
    $script:TcMg.bSet = $script:TcMg.btns[0]; $script:TcMg.bUpd = $script:TcMg.btns[1]; $script:TcMg.bBak = $script:TcMg.btns[2]; $script:TcMg.bRes = $script:TcMg.btns[3]; $script:TcMg.bNew = $script:TcMg.btns[4]
    $y += 6
    $script:TcMg.btnClose = New-Object Windows.Forms.Button; $script:TcMg.btnClose.Text = 'Schließen'; $script:TcMg.btnClose.Location = New-Object Drawing.Point(20, $y); $script:TcMg.btnClose.Size = New-Object Drawing.Size(110, 30); $script:TcMg.form.Controls.Add($script:TcMg.btnClose)
    $script:TcMg.lblStatus = New-Object Windows.Forms.Label; $script:TcMg.lblStatus.Location = New-Object Drawing.Point(145, ($y + 7)); $script:TcMg.lblStatus.Size = New-Object Drawing.Size(640, 20); $script:TcMg.form.Controls.Add($script:TcMg.lblStatus)
    $y += 38
    $script:TcMg.bar = New-Object Windows.Forms.ProgressBar; $script:TcMg.bar.Location = New-Object Drawing.Point(20, $y); $script:TcMg.bar.Size = New-Object Drawing.Size(765, 20); $script:TcMg.form.Controls.Add($script:TcMg.bar); $y += 28
    $script:TcMg.tbLog = New-Object Windows.Forms.TextBox; $script:TcMg.tbLog.Multiline = $true; $script:TcMg.tbLog.ReadOnly = $true; $script:TcMg.tbLog.ScrollBars = 'Vertical'
    $script:TcMg.tbLog.Font = New-Object Drawing.Font('Consolas', 8.5); $script:TcMg.tbLog.Location = New-Object Drawing.Point(20, $y); $script:TcMg.tbLog.Size = New-Object Drawing.Size(765, (712 - $y - 20)); $script:TcMg.form.Controls.Add($script:TcMg.tbLog)

    # --- Verhalten ---
    $script:TcSticks = @()
    $script:TcMg.cur = { if ($script:TcMg.cb.SelectedIndex -ge 0 -and $script:TcMg.cb.SelectedIndex -lt $script:TcSticks.Count) { $script:TcSticks[$script:TcMg.cb.SelectedIndex] } else { $null } }
    $script:TcMg.showInfo = {
        $s = & $script:TcMg.cur
        foreach ($b in $script:TcMg.btns) { $b.Enabled = [bool]$s -and -not $script:TcBusy }
        if (-not $s) { $script:TcMg.lblInfo.Text = 'Kein Thin-Client-Stick gefunden. Stick einstecken und "Neu suchen" klicken.'; return }
        $c = $s.Settings
        $script:TcMg.lblInfo.Text = ("Stick-Build {0} vom {1}: Xubuntu {2}, geschrieben mit Version v{3} (dieses Programm: v{4})`n" +
            "RDP-Server {5} ({6}) - {7}`nCisco VPN: {8}; Nur-Lesen: {9}; Fernwartung: {11}; Geräte in reports: {10}") -f $c.BuildId, $c.BuildDate, $c.XubuntuVersion, $c.BuilderVersion, (Get-TcVersion),
            ($c.RdpServer + $(if (@(Get-TcRdpExtra $c).Count) { " und $(@(Get-TcRdpExtra $c).Count) weitere Verbindung(en)" })), $c.RdpClient, (Get-TcRdpLoginText $c), $(if ($c.CiscoEnabled) { 'ja' } else { 'nein' }), $(if ($c.ReadOnlyMode) { 'EIN' } else { 'aus' }), $s.Reports, $(if (-not (Test-TcFlagOn $c 'VncEnabled')) { 'aus' } elseif (Test-TcFlagOn $c 'VncConsent') { 'an, mit Zustimmung' } else { 'an, OHNE Zustimmung' })
    }
    $script:TcMg.load = {
        $keepRoot = $(if (& $script:TcMg.cur) { (& $script:TcMg.cur).DataRoot } elseif ($script:TcMg.DataRoot) { ConvertTo-TcDataRoot $script:TcMg.DataRoot } else { '' })
        $script:TcMg.cb.Items.Clear()
        $script:TcSticks = @(Get-TcSticks)
        foreach ($s in $script:TcSticks) { [void]$script:TcMg.cb.Items.Add($s.Display) }
        if ($script:TcSticks.Count) {
            $i = 0
            for ($k = 0; $k -lt $script:TcSticks.Count; $k++) { if ($script:TcSticks[$k].DataRoot -eq $keepRoot) { $i = $k } }
            $script:TcMg.cb.SelectedIndex = $i
        } else { [void]$script:TcMg.cb.Items.Add('(kein Thin-Client-Stick gefunden)'); $script:TcMg.cb.SelectedIndex = 0 }
        & $script:TcMg.showInfo
    }
    $script:TcMg.cb.Add_SelectedIndexChanged({ & $script:TcMg.showInfo })
    $script:TcMg.btnFind.Add_Click({ & $script:TcMg.load })
    $script:TcMg.btnClose.Add_Click({ $script:TcMg.form.Close() })
    if ($Container) { $script:TcMg.btnClose.Visible = $false }

    $script:TcBusy = $false; $script:TcAfter = $null
    if (-not $Container) { $script:TcMg.form.Add_FormClosing({ param($s, $e) if ($script:TcBusy) { [void][Windows.Forms.MessageBox]::Show('Bitte warten, bis der Vorgang abgeschlossen ist.', 'Läuft noch', 'OK', 'Warning'); $e.Cancel = $true } }) }
    $script:TcMg.timer = New-Object Windows.Forms.Timer; $script:TcMg.timer.Interval = 250
    $script:TcMg.run = {
        param([string]$Call, [object[]]$More, $After)
        $script:TcAfter = $After
        $bg = Start-TcBuildRunspace -Call $Call -More $More
        $script:TcBusy = $true
        foreach ($c in @($script:TcMg.btns) + @($script:TcMg.cb, $script:TcMg.btnFind, $script:TcMg.btnClose)) { $c.Enabled = $false }
        $script:TcHandle = $bg.Handle; $script:TcPs = $bg.Ps
        $script:TcMg.timer.Start()
    }
    $script:TcMg.timer.Add_Tick({
        $s = $script:TcSync; if (-not $s) { return }
        $line = $null
        while ($s.Log.TryDequeue([ref]$line)) { $script:TcMg.tbLog.AppendText($line + "`r`n") }
        $script:TcMg.bar.Value = [math]::Max(0, [math]::Min(100, [int]$s.Percent)); $script:TcMg.lblStatus.Text = $s.Status
        if ($s.Done) {
            $script:TcMg.timer.Stop(); $script:TcBusy = $false
            try { $script:TcPs.EndInvoke($script:TcHandle) } catch { }
            $script:TcPs.Runspace.Close(); $script:TcPs.Dispose()
            $script:TcSync = $null
            foreach ($c in $script:TcMg.cb, $script:TcMg.btnFind, $script:TcMg.btnClose) { $c.Enabled = $true }
            & $script:TcMg.load
            if ($s.Error) { [void][Windows.Forms.MessageBox]::Show("Fehler:`n`n$($s.Error)`n`nDetails im Log:`n$($script:TcLogFile)", 'Abbruch', 'OK', 'Error') }
            elseif ($script:TcAfter) { $a = $script:TcAfter; $script:TcAfter = $null; & $a $s.Summary }
            else { [void][Windows.Forms.MessageBox]::Show([string]$s.Summary, 'Fertig', 'OK', 'Information') }
        }
    })

    $script:TcMg.bSet.Add_Click({
        $s = & $script:TcMg.cur; if (-not $s) { return }
        Show-TcGui -Stick $s
        $script:TcBusy = $false; $script:TcSync = $null
        & $script:TcMg.load
    })
    $script:TcMg.bUpd.Add_Click({
        $s = & $script:TcMg.cur; if (-not $s) { return }
        & $script:TcMg.run 'Get-TcUpdateInfo -DataRoot $args[1]' @($s.DataRoot) {
            param($info)
            $root = (& $script:TcMg.cur).DataRoot
            if ($info.BuilderNew) {
                $q = "$($info.Text)`n`nJetzt die neue Version herunterladen (Prüfsumme wird geprüft) und den Stick $root damit neu schreiben?`n`nEinstellungen, Reports und Schlüssel bleiben. Das Xubuntu auf dem Stick bleibt."
                if ([Windows.Forms.MessageBox]::Show($q, 'Neue Version', 'YesNo', 'Question') -eq 'Yes') { & $script:TcMg.run 'Update-TcBuilder -DataRoot $args[1]' @($root) $null }
            } elseif ($info.StickOld) {
                $q = "$($info.Text)`n`nDen Stick $root jetzt mit dieser Version (v$(Get-TcVersion)) neu schreiben?`n`nEinstellungen, Reports und Schlüssel bleiben."
                if ([Windows.Forms.MessageBox]::Show($q, 'Stick aktualisieren', 'YesNo', 'Question') -eq 'Yes') { & $script:TcMg.run 'Invoke-TcStickUpdate -DataRoot $args[1] -Cfg (Read-TcStickSettings $args[1])' @($root) $null }
            } elseif ($info.XubuntuNew) {
                [void][Windows.Forms.MessageBox]::Show("$($info.Text)`n`nFür das neue Xubuntu ""Neu bauen ..."" wählen (vorher am besten sichern).", 'Neues Xubuntu', 'OK', 'Information')
            } else { [void][Windows.Forms.MessageBox]::Show("$($info.Text)`n`nAlles aktuell.", 'Updates', 'OK', 'Information') }
        }
    })
    $script:TcMg.bBak.Add_Click({
        $s = & $script:TcMg.cur; if (-not $s) { return }
        $d = New-Object Windows.Forms.SaveFileDialog; $d.Filter = 'Thin-Client-Sicherung (*.tcbak)|*.tcbak'
        $d.FileName = 'thinclient-stick-' + (Get-Date -Format 'yyyyMMdd-HHmm') + '.tcbak'
        $d.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
        if ($d.ShowDialog() -ne 'OK') { return }
        if ($d.FileName.StartsWith($s.DataRoot, [StringComparison]::OrdinalIgnoreCase)) { [void][Windows.Forms.MessageBox]::Show('Bitte nicht auf demselben Stick sichern - geht er verloren, ist die Sicherung mit weg.', 'Sichern', 'OK', 'Warning'); return }
        $pw = Read-TcPasswordDialog -Title 'Sicherung verschlüsseln' -Text 'Passwort für die Sicherung (schützt die SSH-Schlüssel der Thin Clients):' -Confirm
        if (-not $pw) { return }
        & $script:TcMg.run 'Save-TcBackup -DataRoot $args[1] -Path $args[2] -Password $args[3]' @($s.DataRoot, $d.FileName, $pw) $null
        $pw = $null
    })
    $script:TcMg.bRes.Add_Click({
        $s = & $script:TcMg.cur; if (-not $s) { return }
        $d = New-Object Windows.Forms.OpenFileDialog; $d.Filter = 'Thin-Client-Sicherung (*.tcbak)|*.tcbak|Alle Dateien (*.*)|*.*'
        $d.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
        if ($d.ShowDialog() -ne 'OK') { return }
        $q = "Sicherung $(Split-Path -Leaf $d.FileName) auf den Stick $($s.DataRoot) zurückspielen?`n`nDie Einstellungen des Sticks werden durch die aus der Sicherung ersetzt, die Reports werden ergänzt. Das Xubuntu auf dem Stick bleibt."
        if ([Windows.Forms.MessageBox]::Show($q, 'Wiederherstellen', 'YesNo', 'Question') -ne 'Yes') { return }
        $pw = Read-TcPasswordDialog -Title 'Sicherung öffnen' -Text "Passwort der Sicherung $(Split-Path -Leaf $d.FileName):"
        if (-not $pw) { return }
        & $script:TcMg.run 'Restore-TcBackup -DataRoot $args[1] -Path $args[2] -Password $args[3]' @($s.DataRoot, $d.FileName, $pw) $null
        $pw = $null
    })
    $script:TcMg.bNew.Add_Click({
        $s = & $script:TcMg.cur; if (-not $s) { return }
        $q = ("Der Stick $($s.DataRoot) wird GELÖSCHT und mit dem neuesten Xubuntu neu geschrieben.`n`n" +
            "Einstellungen und Reports (mit SSH-Schlüsseln) bleiben: Sie werden dafür kurz auf diesem PC zwischengespeichert " +
            "(nur für dich lesbar) und danach wieder gelöscht.`n`nEmpfehlung: vorher ""Sichern ..."".`n`nJetzt neu bauen?")
        if ([Windows.Forms.MessageBox]::Show($q, 'Neu bauen', 'YesNo', 'Warning', 'Button2') -ne 'Yes') { return }
        & $script:TcMg.run 'Invoke-TcRebuild -DataRoot $args[1]' @($s.DataRoot) $null
    })

    & $script:TcMg.load
    if (-not $Container) { [void]$script:TcMg.form.ShowDialog() }
}

# =============================================================================
#  Einstieg
# =============================================================================
if ($Library) { return }       # nur Funktionen (dot-sourced)
if ($Worker) {
    # Erhoehter Hilfsprozess (von Invoke-TcElevated gestartet). Fehler landen im Ergebnis, nicht in einem Fenster.
    try { Invoke-TcWorker -Dir $Worker } catch {
        try { [pscustomobject]@{ Error = "Hilfsprozess: $($_.Exception.Message)"; Summary = $null } | Export-Clixml -LiteralPath (Join-Path $Worker 'result.xml') } catch { }
        exit 1
    }
    exit 0
}
if ($SelfTest) {
    if (Test-TcSha512Crypt) { Write-Host 'SHA-512-crypt: alle Testvektoren OK' -ForegroundColor Green; exit 0 }
    Write-Host 'SHA-512-crypt: FEHLER' -ForegroundColor Red; exit 1
}

# Adminrechte: Die Fenster (Stick bauen, Stick verwalten) laufen ab v0.5.0 OHNE Adminrechte; nur das Schreiben
# auf den Stick fordert sie an (Invoke-TcElevated). Ohne Fenster (-NoGui, -ApplyTo) wie bisher sofort anfordern.
$isAdmin = Test-TcAdmin
$needAdminNow = [bool]($NoGui -or $ApplyTo)
# Relative Pfade VOR der Rechteanhebung absolut machen (die erhoehte Sitzung startet in System32)
if ($ConfigFile) { $ConfigFile = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($ConfigFile); $PSBoundParameters['ConfigFile'] = $ConfigFile }
if ($VhdxPath) { $VhdxPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($VhdxPath); $PSBoundParameters['VhdxPath'] = $VhdxPath }
if ($ApplyTo -and -not $isAdmin) { Write-Host '-ApplyTo braucht Adminrechte.' -ForegroundColor Red; exit 1 }
if ($DataRoot) { $DataRoot = ConvertTo-TcDataRoot $DataRoot; $PSBoundParameters['DataRoot'] = $DataRoot.TrimEnd('\') }
if (-not $isAdmin -and $needAdminNow) {
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA')
    if ($NoGui) { $argList += '-NoExit' }      # Konsolenausgabe/Zusammenfassung sichtbar lassen
    $argList += @('-File', "`"$PSCommandPath`"")
    foreach ($k in $PSBoundParameters.Keys) {
        $v = $PSBoundParameters[$k]
        if ($v -is [switch]) { if ($v) { $argList += "-$k" } } else { $argList += "-$k"; $argList += "`"$v`"" }
    }
    try {
        Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Verb RunAs -ArgumentList $argList | Out-Null
    } catch { Write-Host "Adminrechte wurden nicht erteilt: $($_.Exception.Message)" -ForegroundColor Red; exit 1 }
    exit 0
}

New-Item -ItemType Directory -Path $script:TcLogDir -Force | Out-Null
$script:TcLogFile = Join-Path $script:TcLogDir ('build-{0}.log' -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
if ($VhdxPath) { $VhdxPath = [IO.Path]::GetFullPath($VhdxPath); if ($VhdxPath -notmatch '\.vhdx$') { throw 'VhdxPath muss auf .vhdx enden.' } }

if ($ApplyTo) {
    try {
        $root = ConvertTo-TcDataRoot $ApplyTo
        $summary = Invoke-TcStickUpdate -DataRoot $root -Cfg (Read-TcStickSettings $root)
        Write-Host "`n$summary" -ForegroundColor Green; exit 0
    } catch { Write-TcLog "ABBRUCH: $($_.Exception.Message)" 'ERROR'; exit 1 }
}
if ($Manage) { Show-TcManageGui -DataRoot $DataRoot; exit 0 }

if ($NoGui) {
    if (-not $ConfigFile) { throw '-NoGui benoetigt -ConfigFile <json>.' }
    $cfg = Get-Content -LiteralPath $ConfigFile -Raw | ConvertFrom-Json
    foreach ($p in 'AdminPassword', 'UserPassword', 'AdminPasswordHash', 'UserPasswordHash', 'RdpDomain', 'RdpLogin', 'RdpUser', 'RdpPassword', 'RdpCertIgnore', 'DiskSizeBytes', 'DiskNumber', 'ProtectInstalled', 'LockTerminal',
                   'VpnAddress', 'RdpServer', 'RdpClient', 'CiscoPackage', 'CiscoProfile', 'CiscoEnabled') {
        if (-not $cfg.PSObject.Properties[$p]) { $cfg | Add-Member -NotePropertyName $p -NotePropertyValue $null }
    }
    if ($null -eq $cfg.ProtectInstalled) { $cfg.ProtectInstalled = $true }
    if ($null -eq $cfg.LockTerminal) { $cfg.LockTerminal = $true }
    if ($null -eq $cfg.CiscoEnabled) {
        $cfg.CiscoEnabled = $false
        if ($cfg.CiscoPackage -or $cfg.CiscoProfile) { Write-TcLog 'CiscoEnabled fehlt in der Konfiguration -> Cisco wird NICHT installiert (Standard). Fuer Cisco "CiscoEnabled": true setzen.' 'WARN' }
    }
    $errs = Test-TcConfig $cfg
    if ($errs.Count) { $errs | ForEach-Object { Write-TcLog $_ 'ERROR' }; exit 2 }
    if (-not $VhdxPath) {
        $d = Get-TcUsbDisks -IncludeExternalHdd | Where-Object Number -eq $cfg.DiskNumber
        if (-not $d) { Write-TcLog "Datentraeger $($cfg.DiskNumber) ist kein USB-Datentraeger." 'ERROR'; exit 2 }
        $cfg.DiskSizeBytes = $d.SizeBytes
    }
    if ($env:TC_BUILD_VIA_RUNSPACE -eq '1') {
        # Test des Fenster-Wegs: gleicher Hintergrund-Runspace wie im Fenster
        $bg = Start-TcBuildRunspace -Cfg $cfg -VhdxPath $VhdxPath -VhdxSizeGB $VhdxSizeGB
        while (-not $bg.Sync.Done) { Start-Sleep -Milliseconds 500; $l = $null; while ($bg.Sync.Log.TryDequeue([ref]$l)) { Write-Host $l } }
        try { $bg.Ps.EndInvoke($bg.Handle) } catch { }
        $bg.Ps.Runspace.Close(); $bg.Ps.Dispose()
        if ($bg.Sync.Error) { exit 1 }
        Write-Host "`n$($bg.Sync.Summary)" -ForegroundColor Green; exit 0
    }
    try { $summary = Invoke-TcBuild -Cfg $cfg; Write-Host "`n$summary" -ForegroundColor Green; exit 0 }
    catch { Write-TcLog "ABBRUCH: $($_.Exception.Message)" 'ERROR'; exit 1 }
} else {
    Show-TcGui
}
