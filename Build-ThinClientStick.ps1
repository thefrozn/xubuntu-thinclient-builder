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
    LockTerminal (true/false, Standard true), ReadOnlyMode (true/false, Standard false), CiscoEnabled (true/false, Standard false) und nur bei CiscoEnabled=true:
    VpnAddress, CiscoPackage, CiscoProfile.
.PARAMETER VhdxPath
    Statt eines USB-Sticks eine virtuelle Platte (VHDX) erzeugen und beschreiben, z. B. fuer
    einen Hyper-V-Test. Es wird KEIN physischer Datentraeger angefasst.
.PARAMETER VhdxSizeGB
    Groesse der VHDX (Standard 16).
.PARAMETER SelfTest
    Prueft nur die SHA-512-crypt-Implementierung gegen offizielle Testvektoren.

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
    [switch]$SelfTest
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
# Windows PowerShell 5.1 bietet je nach System kein TLS 1.2 an - cdimage.ubuntu.com verlangt es.
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$script:TcRoot = $PSScriptRoot
$script:TcCacheDir = Join-Path $env:LOCALAPPDATA 'xubuntu-thinclient-builder\cache'
$script:TcLogDir = Join-Path $env:LOCALAPPDATA 'xubuntu-thinclient-builder\logs'
$script:TcSync = $null
$script:TcLogFile = $null

function Get-TcVersion { '0.3.9' }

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
    @(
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
        "TC_LOCK_TERMINAL=$(& $q $(if (Test-TcFlag $Cfg 'LockTerminal') { 'true' } else { 'false' }))",
        "TC_READONLY=$(& $q $(if (Test-TcFlag $Cfg 'ReadOnlyMode') { 'true' } else { 'false' }))"
    ) -join "`n"
}

# =============================================================================
#  Haupt-Build (laeuft in der GUI in einem Hintergrund-Runspace)
# =============================================================================
function Invoke-TcBuild {
    param([Parameter(Mandatory)]$Cfg)

    $src = Join-Path $script:TcRoot 'src'
    foreach ($f in 'autoinstall\autoinstall.yaml', 'grub\grub.cfg', 'grub\grub-bios.cfg', 'grub\grub-bios-early.cfg', 'payload\scripts\early.sh', 'payload\scripts\late.sh', 'windows\Thin-Clients-Uebersicht.ps1', 'windows\Thin-Clients-Uebersicht.cmd') {
        if (-not (Test-Path -LiteralPath (Join-Path $src $f))) { throw "Projektdatei fehlt: src\$f (Skript aus dem vollstaendigen Repository starten)" }
    }
    $buildId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + ([guid]::NewGuid().ToString('N').Substring(0, 6))
    Write-TcLog "xubuntu-thinclient-builder v$(Get-TcVersion), Build-ID $buildId"

    # --- Passwoerter hashen (Klartext wird danach verworfen) -----------------------------------
    Set-TcProgress 1 'Erzeuge Passwort-Hashes (SHA-512-crypt) ...'
    if (-not (Test-TcSha512Crypt)) { throw 'SHA-512-crypt-Selbsttest fehlgeschlagen - Abbruch.' }
    $adminHash = if ($Cfg.AdminPasswordHash) { $Cfg.AdminPasswordHash } else { New-TcPasswordHash $Cfg.AdminPassword }
    $userHash = if ($Cfg.UserPasswordHash) { $Cfg.UserPasswordHash } else { New-TcPasswordHash $Cfg.UserPassword }
    $Cfg.AdminPassword = $null; $Cfg.UserPassword = $null
    # Automatische RDP-Anmeldung (ausdruecklich gewaehlt): Passwort Base64-kodiert in eine eigene Datei
    # auf dem Stick (NICHT in thinclient.conf - die Installationsskripte protokollieren sie im Trace).
    $rdpLogin = Get-TcRdpLogin $Cfg
    $rdpPwB64 = $null
    if ($rdpLogin -eq 'auto') { $rdpPwB64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((Get-TcCfgValue $Cfg 'RdpPassword'))) }
    if ($Cfg.PSObject.Properties['RdpPassword']) { $Cfg.RdpPassword = $null }
    Write-TcLog ('RDP-Anmeldung: {0}' -f (Get-TcRdpLoginText $Cfg))
    if (Test-TcFlag $Cfg 'RdpCertIgnore') { Write-TcLog 'RDP-Server-Zertifikat wird NICHT geprueft (ausdruecklich gewaehlt) - nur im geschuetzten Netz verwenden.' 'WARN' }
    # Cisco optional: ohne Haken kommen weder Paket noch Profil noch VPN-Adresse auf den Stick
    $cisco = Test-TcCiscoEnabled $Cfg
    $vpnAddr = if ($cisco) { $Cfg.VpnAddress } else { '' }
    $ciscoFile = if ($cisco) { Split-Path -Leaf $Cfg.CiscoPackage } else { '' }
    $ciscoProf = if ($cisco) { Split-Path -Leaf $Cfg.CiscoProfile } else { '' }
    Write-TcLog ('Cisco Secure Client VPN: {0}' -f $(if ($cisco) { "JA ($ciscoFile, $ciscoProf, VPN $vpnAddr)" } else { 'nicht gewaehlt' }))
    foreach ($h in $adminHash, $userHash) { if ($h -notmatch '^\$6\$(rounds=\d+\$)?[./0-9A-Za-z]{1,16}\$[./0-9A-Za-z]{86}$') { throw 'Ungueltiger Passwort-Hash.' } }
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
    $vhdAttached = $false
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
        $srcYaml = Get-Content -LiteralPath (Join-Path $isoRoot 'casper\install-sources.yaml') -Raw
        $ids = [regex]::Matches($srcYaml, '(?m)^\s*id:\s*(\S+)\s*$') | ForEach-Object { $_.Groups[1].Value }
        if ($ids -contains 'xubuntu-desktop') { $sourceId = 'xubuntu-desktop' }
        else { throw "Source-ID 'xubuntu-desktop' nicht im ISO gefunden (vorhanden: $($ids -join ', '))." }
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
        $grub = (Get-Content -LiteralPath (Join-Path $src 'grub\grub.cfg') -Raw).Replace('@@BUILD_ID@@', $buildId).Replace('@@PROTECT_INSTALLED@@', $(if ($Cfg.ProtectInstalled) { '1' } else { '0' }))
        $grubPath = Join-Path $boot 'boot\grub\grub.cfg'
        Write-TcLfFile -Path $grubPath -Text $grub
        # md5sum.txt: Zeile fuer die geaenderte grub.cfg entfernen, damit die Medienpruefung nicht
        # anschlaegt. Kein MD5 berechnen: Mit FIPS-Modus (Firmen-PCs) wirft .NET bei MD5 eine
        # Ausnahme (Rueckmeldung 2026-12-10, "nicht Teil der FIPS-ueberprueften ... Algorithmen").
        $md5Path = Join-Path $boot 'md5sum.txt'
        if (Test-Path -LiteralPath $md5Path) {
            Write-TcLfFile -Path $md5Path -Text (Remove-TcMd5Entry -Text ([IO.File]::ReadAllText($md5Path)) -RelPath './boot/grub/grub.cfg')
        }

        $pkgs = @('openssh-server', 'unattended-upgrades', 'zenity', 'x11-xserver-utils')
        if ($Cfg.RdpClient -eq 'remmina') { $pkgs += 'remmina', 'remmina-plugin-rdp' } else { $pkgs += 'freerdp3-x11' }
        $ai = (Get-Content -LiteralPath (Join-Path $src 'autoinstall\autoinstall.yaml') -Raw).
            Replace('@@SOURCE_ID@@', $sourceId).
            Replace('@@ADMIN_HASH@@', $adminHash).
            Replace('@@PACKAGES@@', (($pkgs | ForEach-Object { "    - $_" }) -join "`n"))
        if ($ai -match '@@') { throw 'Nicht ersetzte Platzhalter in autoinstall.yaml.' }
        Write-TcLfFile -Path (Join-Path $boot 'autoinstall.yaml') -Text $ai
        Write-TcLog 'Boot-Partition: grub.cfg (Timeout 0, autoinstall), autoinstall.yaml, md5sum.txt geschrieben.' 'OK'

        # --- Legacy-BIOS-Start (MBR + core.img, gleiche grub.cfg) ---------------------------
        Set-TcProgress 90 'Richte Legacy-BIOS-Start ein (GRUB) ...'
        Write-VolumeCache -DriveLetter $p1.DriveLetter
        $bios = Invoke-TcBiosSetup -Grub $grubBios -BootRoot $boot -DiskNumber $diskNo -BuildId $buildId -SrcDir $src

        # --- Daten-Partition: /autoinstall, /payload, /reports ---------------------------
        Set-TcProgress 92 'Schreibe Konfiguration, Payload und Skripte ...'
        $conf = New-TcConfText -Cfg $Cfg -BuildId $buildId -XubuntuVersion $iso.Version -UserHash $userHash -AdminHash $adminHash
        Write-TcLfFile -Path (Join-Path $data 'autoinstall\thinclient.conf') -Text ($conf + "`n")
        if ($rdpPwB64) {
            Write-TcLfFile -Path (Join-Path $data 'autoinstall\rdp-autologin') -Text "$rdpPwB64`n"
            $rdpPwB64 = $null
            Write-TcLog 'Automatische RDP-Anmeldung: Windows-Passwort liegt auf dem Stick (autoinstall\rdp-autologin) und danach auf jedem Thin Client. Stick sicher verwahren!' 'WARN'
        }
        Write-TcLfFile -Path (Join-Path $data 'autoinstall\build-id') -Text "$buildId`n"
        Write-TcLfFile -Path (Join-Path $data 'autoinstall\autoinstall.yaml.INFO-KOPIE') -Text ("# INFO-KOPIE. Wirksam ist /autoinstall.yaml auf der Boot-Partition TCBOOT.`n" + $ai)

        foreach ($sub in 'scripts', 'kiosk', 'xfconf') {
            Get-ChildItem -LiteralPath (Join-Path $src "payload\$sub") -File | ForEach-Object {
                Copy-TcLfFile -Source $_.FullName -Destination (Join-Path $data "payload\$sub\$($_.Name)")
            }
        }
        # Uebersicht der installierten Thin Clients (Windows-Dateien: CRLF bleibt erhalten)
        New-Item -ItemType Directory -Path (Join-Path $data 'payload\windows') -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $src 'windows\Thin-Clients-Uebersicht.ps1') -Destination (Join-Path $data 'payload\windows\') -Force
        Copy-Item -LiteralPath (Join-Path $src 'windows\Thin-Clients-Uebersicht.cmd') -Destination $data -Force
        New-Item -ItemType Directory -Path (Join-Path $data 'reports') -Force | Out-Null
        if ($cisco) {
            New-Item -ItemType Directory -Path (Join-Path $data 'payload\cisco') -Force | Out-Null
            Copy-Item -LiteralPath $Cfg.CiscoPackage -Destination (Join-Path $data 'payload\cisco\') -Force
            Copy-Item -LiteralPath $Cfg.CiscoProfile -Destination (Join-Path $data 'payload\cisco\') -Force
        }

        $readme = @"
XUBUNTU THIN-CLIENT-INSTALLATIONSSTICK  (Build $buildId, Xubuntu $($iso.Version))
=================================================================================

!!! WARNUNG: Dieser Stick LOESCHT OHNE RUECKFRAGE die interne Platte JEDES Rechners,
!!! der von ihm startet (nach 15 Sekunden Warnung). Sicher verwahren und beschriften!

!!! Unter reports\<hostname>\ liegt der PRIVATE SSH-SCHLUESSEL (admin_ed25519) fuer jeden
!!! installierten Thin Client. Wer den Stick hat, kann sich als admin (sudo) anmelden.
!!! Schluessel nach der Inbetriebnahme an einen sicheren Ort verschieben und hier loeschen.
$(if ($rdpLogin -eq 'auto') { @"

!!! AUTOMATISCHE RDP-ANMELDUNG: autoinstall\rdp-autologin enthaelt das WINDOWS-PASSWORT
!!! (nur Base64, also lesbar). Es liegt auch auf jedem installierten Thin Client.
!!! Nach der LETZTEN Installation diese Datei loeschen; bei Verlust des Sticks Passwort aendern.
"@ })

Ordner:
  autoinstall\   Konfiguration (thinclient.conf, Passwoerter nur als SHA-512-Hash)
  payload\       Installations- und Kiosk-Skripte, ggf. Cisco-Paket und -Profil
  reports\       Pro installiertem Geraet: report.txt, install.log, connect.cmd, Schluessel

UEBERSICHT aller installierten Thin Clients: Thin-Clients-Uebersicht.cmd doppelklicken
  (Liste im Browser mit Verbinden, Log und Updates; laeuft nur auf diesem PC).
SSH-Zugriff auf ein Geraet: reports\<hostname>\connect.cmd doppelklicken.
"@
        [IO.File]::WriteAllText((Join-Path $data 'LIESMICH.txt'), ($readme -replace "`r?`n", "`r`n"), (New-Object Text.UTF8Encoding($true)))
        Write-TcLog ('Daten-Partition: autoinstall\, payload\ (Skripte{0}), reports\ angelegt.' -f $(if ($cisco) { ', Cisco' } else { '' })) 'OK'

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
        $mbrEnd = Get-TcDiskBytes -DiskNumber $diskNo -Offset 0 -Count 512
        $pt = @(Get-TcMbrPartitions $mbrEnd)
        $codeOk = $true; for ($i = 0; $i -lt 0x1B8; $i++) { if ($mbrEnd[$i] -ne $bios.Mbr[$i]) { $codeOk = $false; break } }
        if (-not $codeOk) { throw 'GRUB-Startcode im MBR wurde nach dem Setzen des Partitionstyps ueberschrieben - Legacy-BIOS-Start waere nicht moeglich.' }
        if ($pt[0].Boot -ne 0x80) { throw 'Partition 1 ist nach dem Setzen des Partitionstyps nicht mehr aktiv.' }
        Write-TcLog ('MBR geprueft: GRUB-Startcode vorhanden, Partition 1 aktiv (Typ 0x{0:X2}), Partition 2 Typ 0x{1:X2}.' -f $pt[0].Type, $pt[1].Type) 'OK'

        Set-TcProgress 100 'Fertig.'
        $summary = @"
Stick erfolgreich erstellt.

Xubuntu:       $($iso.Version) (SHA256 geprueft, Source-ID $sourceId)
Datentraeger:  $(if ($VhdxPath) { "VHDX $VhdxPath" } else { "$diskNo - $($disk.FriendlyName)" })
Builder:       v$(Get-TcVersion)
Partitionen:   MBR: TCBOOT (FAT32, aktiv, ISO-Inhalt) + TCDATA ($($p2.DriveLetter):, FAT32, beschreibbar)
Start:         UEFI (mit und ohne Secure Boot) und Legacy-BIOS (GRUB $($grubBios.Version), Startsektoren geprueft)
Cisco VPN:     $(if ($cisco) { "ja - $ciscoFile / $ciscoProf" } else { 'nicht gewaehlt (Kiosk verbindet direkt per RDP)' })
VPN-Adresse:   $(if ($cisco) { $vpnAddr } else { '-' })
RDP:           $($Cfg.RdpServer)  Domaene: $(if ($Cfg.RdpDomain) { $Cfg.RdpDomain } else { '(keine)' })  Client: $($Cfg.RdpClient)
RDP-Anmeldung: $(Get-TcRdpLoginText $Cfg)
Zertifikat:    $(if (Test-TcFlag $Cfg 'RdpCertIgnore') { 'WIRD NICHT GEPRUEFT - ein fremdes Geraet koennte sich als Firmen-PC ausgeben' } else { 'beim ersten Verbinden gemerkt, Aenderung muss bestaetigt werden' })
Ende:          Report 10 Minuten am Bildschirm, danach schaltet sich das Geraet AUS
Passwoerter:   admin + user nur als SHA-512-crypt (100000 Runden)
Schutz:        $(if ($Cfg.ProtectInstalled) { 'bereits installierte Thin Clients werden NICHT automatisch neu installiert' } else { 'AUS - jeder Start vom Stick installiert neu' })
Terminal:      $(if (Test-TcFlag $Cfg 'LockTerminal') { 'fuer den Kiosk-Benutzer "user" gesperrt' } else { 'NICHT gesperrt - "user" kann ein Terminal oeffnen (Strg+Alt+T)' })
Nur-Lesen:     $(if (Test-TcFlag $Cfg 'ReadOnlyMode') { 'EIN - Aenderungen am Thin Client sind nach jedem Neustart weg, KEINE automatischen Updates' } else { 'aus' })
Build-ID:      $buildId

ACHTUNG:
 - Der Stick LOESCHT jeden Rechner, der von ihm bootet (nach 15 s Warnung).
 - reports\ enthaelt nach Installationen PRIVATE SSH-Schluessel (admin mit sudo).
"@
        Write-TcLog 'Build abgeschlossen.' 'OK'
        return $summary
    } finally {
        if ($grubBios) { try { [IO.Directory]::Delete($grubBios.TempDir, $true) } catch { } }
        if ($isoMountedByUs) { try { Dismount-DiskImage -ImagePath $iso.Path -ErrorAction SilentlyContinue | Out-Null } catch { } }
        if ($vhdAttached) {
            try { Dismount-DiskImage -ImagePath $VhdxPath -ErrorAction SilentlyContinue | Out-Null; Write-TcLog "VHDX abgehaengt: $VhdxPath" } catch { }
        }
    }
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

function Test-TcFlag {
    <# $true nur, wenn der Schalter $Name ausdruecklich gesetzt ist (Standard: aus). #>
    param($Cfg, [string]$Name)
    $prop = $Cfg.PSObject.Properties[$Name]
    if (-not $prop -or $null -eq $prop.Value) { return $false }
    if ($prop.Value -is [string]) { return $prop.Value -match '^(true|1|ja|yes)$' }
    return [bool]$prop.Value
}

function Test-TcConfig {
    param($Cfg)
    $e = New-Object System.Collections.Generic.List[string]
    $cisco = Test-TcCiscoEnabled $Cfg
    if (-not $VhdxPath -and ($null -eq $Cfg.DiskNumber)) { $e.Add('Bitte einen USB-Stick auswaehlen.') }
    if ($cisco -and $Cfg.VpnAddress -notmatch '^(https://)?[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:\d{1,5})?(/[A-Za-z0-9._~/-]*)?$') { $e.Add('VPN-Adresse ungueltig (z. B. vpn.firma.de oder vpn.firma.de/gruppe).') }
    if ($Cfg.RdpServer -notmatch '^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:\d{1,5})?$') { $e.Add('RDP-Server ungueltig (Hostname oder IP, optional :Port).') }
    if ($Cfg.RdpDomain -and $Cfg.RdpDomain -notmatch '^[A-Za-z0-9]([A-Za-z0-9._-]*[A-Za-z0-9])?$') { $e.Add('Windows-Domaene ungueltig (z. B. FIRMA oder firma.local).') }
    if ($Cfg.RdpClient -notin 'freerdp', 'remmina') { $e.Add('RDP-Client muss FreeRDP oder Remmina sein.') }
    $login = Get-TcRdpLogin $Cfg
    if ($login -notin 'manual', 'remember', 'fixed', 'auto') { $e.Add('RDP-Anmeldung muss manual, remember, fixed oder auto sein.') }
    elseif ($Cfg.RdpClient -eq 'remmina' -and $login -in 'remember', 'auto') { $e.Add('Mit Remmina gibt es nur "Benutzername und Passwort eingeben" oder "Benutzername fest vorgeben". Merken und automatische Anmeldung gehen nur mit FreeRDP.') }
    if ($login -in 'fixed', 'auto') {
        $ru = Get-TcCfgValue $Cfg 'RdpUser'
        if (-not $ru -or $ru.Trim() -ne $ru -or $ru -notmatch '^[^\x00-\x1f|"]{1,104}$') { $e.Add('RDP-Benutzername fehlt oder ist ungueltig (z. B. max, FIRMA\max oder max@example.com).') }
    }
    if ($login -eq 'auto') {
        $rp = Get-TcCfgValue $Cfg 'RdpPassword'
        if ($rp.Length -lt 8) { $e.Add('RDP-Passwort fuer die automatische Anmeldung: mindestens 8 Zeichen.') }
        elseif ($rp -match '[\x00-\x1f]') { $e.Add('RDP-Passwort enthaelt Steuerzeichen.') }
    }
    foreach ($u in 'Admin', 'User') {
        $pw = $Cfg."${u}Password"; $hash = $null
        if ($Cfg.PSObject.Properties["${u}PasswordHash"]) { $hash = $Cfg."${u}PasswordHash" }
        if (-not $hash) {
            if (-not $pw -or $pw.Length -lt 8) { $e.Add("Passwort fuer $($u.ToLower()): mindestens 8 Zeichen.") }
            elseif ($pw -match '[\x00-\x1f]') { $e.Add("Passwort fuer $($u.ToLower()) enthaelt Steuerzeichen.") }
        }
    }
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
function Start-TcBuildRunspace {
    <# Startet Invoke-TcBuild in einem eigenen Runspace (wie im Fenster, damit es reagiert).
       Gibt @{ Ps; Handle; Sync } zurueck. Auch fuer den Test des Fenster-Wegs (TC_BUILD_VIA_RUNSPACE=1). #>
    param([Parameter(Mandatory)]$Cfg, [string]$VhdxPath, [int]$VhdxSizeGB = 16)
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
try { $TcSync.Summary = Invoke-TcBuild -Cfg $args[0] }
catch { $TcSync.Error = $_.Exception.Message; Write-TcLog ("ABBRUCH: " + $_.Exception.Message + " (" + $_.InvocationInfo.PositionMessage + ")") 'ERROR' }
finally { $TcSync.Done = $true }
'@).AddArgument($Cfg)
    return @{ Ps = $ps; Handle = $ps.BeginInvoke(); Sync = $sync }
}

function Show-TcGui {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()

    $form = New-Object Windows.Forms.Form
    $form.Text = "Xubuntu Thin-Client-Stick erstellen (v$(Get-TcVersion))"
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
    $chkExt = New-Object Windows.Forms.CheckBox; $chkExt.Text = 'Auch externe USB-Festplatten anzeigen (Vorsicht!)'; $chkExt.Location = New-Object Drawing.Point(20, $y); $chkExt.Size = New-Object Drawing.Size(500, 22); $form.Controls.Add($chkExt)
    $y += 24
    $chkConfirm = New-Object Windows.Forms.CheckBox; $chkConfirm.Text = 'Ich bestätige: ALLE DATEN auf dem gewählten Stick werden unwiderruflich GELÖSCHT.'
    $chkConfirm.ForeColor = [Drawing.Color]::DarkRed; $chkConfirm.Font = New-Object Drawing.Font('Segoe UI', 9, [Drawing.FontStyle]::Bold)
    $chkConfirm.Location = New-Object Drawing.Point(20, $y); $chkConfirm.Size = New-Object Drawing.Size(760, 22); $form.Controls.Add($chkConfirm)
    $y += 34

    # --- Verbindung ---
    Add-Header '2. Verbindung' $y; $y += 26
    Add-Label 'RDP-Server:' 20 $y | Out-Null; $tbRdp = Add-TextBox 200 $y 400; $y += 30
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
    Add-Header '3. Passwörter (mind. 8 Zeichen; werden nur als SHA-512-Hash gespeichert)' $y; $y += 26
    Add-Label 'Passwort "admin":' 20 $y | Out-Null; $tbA1 = Add-TextBox 200 $y 220 -Password; Add-Label 'Wiederholen:' 440 $y 90 | Out-Null; $tbA2 = Add-TextBox 535 $y 220 -Password; $y += 30
    Add-Label 'Passwort "user":' 20 $y | Out-Null; $tbU1 = Add-TextBox 200 $y 220 -Password; Add-Label 'Wiederholen:' 440 $y 90 | Out-Null; $tbU2 = Add-TextBox 535 $y 220 -Password; $y += 38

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
    $chkTerm = New-Object Windows.Forms.CheckBox; $chkTerm.Checked = $true
    $chkTerm.Text = 'Terminal für den Kiosk-Benutzer "user" sperren, auch Strg+Alt+T (empfohlen)'
    $chkTerm.Location = New-Object Drawing.Point(20, $y); $chkTerm.Size = New-Object Drawing.Size(760, 22); $form.Controls.Add($chkTerm); $y += 24
    $chkReadOnly = New-Object Windows.Forms.CheckBox; $chkReadOnly.Checked = $false
    $chkReadOnly.Text = 'Nur-Lesen-Modus: Änderungen am Thin Client sind nach jedem Neustart weg (keine automatischen Updates!)'
    $chkReadOnly.Location = New-Object Drawing.Point(20, $y); $chkReadOnly.Size = New-Object Drawing.Size(760, 22); $form.Controls.Add($chkReadOnly); $y += 32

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
    $chkCertIgnore.Add_CheckedChanged({
        if ($chkCertIgnore.Checked) {
            [void][Windows.Forms.MessageBox]::Show(("Ohne Zertifikatsprüfung merkt der Thin Client nicht, wenn sich ein anderes Gerät " +
                    "als Firmen-PC ausgibt (Man-in-the-Middle). Anmeldedaten und Bildschirminhalt könnten dann mitgelesen werden.`n`n" +
                    "Nur verwenden, wenn Thin Client und Firmen-PC in einem geschützten Netz stehen (oder über das Cisco-VPN verbinden) " +
                    "und die Frage nach einem geänderten Zertifikat stört."), 'Achtung: keine Zertifikatsprüfung', 'OK', 'Warning')
        }
    })
    & $refresh
    if ($VhdxPath) { $cbDisk.Items.Clear(); [void]$cbDisk.Items.Add("TESTMODUS: VHDX $VhdxPath ($VhdxSizeGB GB) - kein USB-Stick"); $cbDisk.SelectedIndex = 0; $cbDisk.Enabled = $false; $btnRefresh.Enabled = $false; $chkExt.Enabled = $false }

    $script:TcBusy = $false
    $form.Add_FormClosing({ param($s, $e) if ($script:TcBusy) { [void][Windows.Forms.MessageBox]::Show('Bitte warten, bis der Vorgang abgeschlossen ist. Ein Abbruch würde einen unbrauchbaren Stick hinterlassen.', 'Läuft noch', 'OK', 'Warning'); $e.Cancel = $true } })

    $timer = New-Object Windows.Forms.Timer; $timer.Interval = 250
    $btnBuild.Add_Click({
        $disk = $null
        if (-not $VhdxPath) {
            if ($cbDisk.SelectedIndex -ge 0 -and $cbDisk.SelectedIndex -lt $script:TcDiskList.Count) { $disk = $script:TcDiskList[$cbDisk.SelectedIndex] }
        }
        $errs = New-Object System.Collections.Generic.List[string]
        if (-not $VhdxPath -and -not $chkConfirm.Checked) { $errs.Add('Bitte bestätigen, dass der Stick gelöscht wird.') }
        if ($tbA1.Text -ne $tbA2.Text) { $errs.Add('Die Passwörter für admin stimmen nicht überein.') }
        if ($tbU1.Text -ne $tbU2.Text) { $errs.Add('Die Passwörter für user stimmen nicht überein.') }
        $cfg = [pscustomobject]@{
            DiskNumber = $(if ($disk) { $disk.Number } else { $null }); DiskSizeBytes = $(if ($disk) { $disk.SizeBytes } else { $null })
            CiscoEnabled = $chkCisco.Checked
            VpnAddress = $(if ($chkCisco.Checked) { $tbVpn.Text.Trim() } else { '' }); RdpServer = $tbRdp.Text.Trim(); RdpDomain = $tbDom.Text.Trim()
            RdpClient = $cbClient.SelectedItem.ToString().ToLower()
            RdpLogin = @('manual', 'remember', 'fixed', 'auto')[$cbLogin.SelectedIndex]
            RdpUser = $(if ($cbLogin.SelectedIndex -in 2, 3) { $tbRdpUser.Text.Trim() } else { '' })
            RdpPassword = $(if ($cbLogin.SelectedIndex -eq 3) { $tbRdpPw.Text } else { '' })
            RdpCertIgnore = $chkCertIgnore.Checked
            AdminPassword = $tbA1.Text; UserPassword = $tbU1.Text
            AdminPasswordHash = $null; UserPasswordHash = $null
            CiscoPackage = $(if ($chkCisco.Checked) { $tbPkg.Text.Trim() } else { '' }); CiscoProfile = $(if ($chkCisco.Checked) { $tbProf.Text.Trim() } else { '' }); ProtectInstalled = $chkProtect.Checked
            ReadOnlyMode = $chkReadOnly.Checked; LockTerminal = $chkTerm.Checked
        }
        foreach ($m in (Test-TcConfig $cfg)) { $errs.Add($m) }
        if ($errs.Count) { [void][Windows.Forms.MessageBox]::Show(($errs -join "`n"), 'Bitte prüfen', 'OK', 'Warning'); return }

        if (-not $VhdxPath) {
            $vols = Get-TcDiskVolumesText $disk.Number
            $q = "Wirklich ALLE Daten löschen?`n`n$($disk.Display)`nLaufwerke: $vols`n`nDieser Vorgang kann nicht rückgängig gemacht werden."
            if ([Windows.Forms.MessageBox]::Show($q, 'Letzte Bestätigung', 'YesNo', 'Warning', 'Button2') -ne 'Yes') { return }
        }
        foreach ($t in $tbA1, $tbA2, $tbU1, $tbU2, $tbRdpPw) { $t.Text = '' }

        # Hintergrund-Runspace, damit das Fenster reagiert
        $bg = Start-TcBuildRunspace -Cfg $cfg -VhdxPath $VhdxPath -VhdxSizeGB $VhdxSizeGB
        $script:TcBusy = $true
        foreach ($c in $btnBuild, $btnClose, $cbDisk, $btnRefresh, $chkCisco) { $c.Enabled = $false }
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
            $btnClose.Enabled = $true; $btnBuild.Enabled = $true; $chkCisco.Enabled = $true; if (-not $VhdxPath) { $cbDisk.Enabled = $true; $btnRefresh.Enabled = $true }
            if ($s.Error) { [void][Windows.Forms.MessageBox]::Show("Fehler:`n`n$($s.Error)`n`nDetails im Log:`n$($script:TcLogFile)", 'Abbruch', 'OK', 'Error') }
            else { [void][Windows.Forms.MessageBox]::Show($s.Summary, 'Zusammenfassung', 'OK', 'Information') }
            $script:TcSync = $null
        }
    })

    [void]$form.ShowDialog()
}

# =============================================================================
#  Einstieg
# =============================================================================
if ($SelfTest) {
    if (Test-TcSha512Crypt) { Write-Host 'SHA-512-crypt: alle Testvektoren OK' -ForegroundColor Green; exit 0 }
    Write-Host 'SHA-512-crypt: FEHLER' -ForegroundColor Red; exit 1
}

# Adminrechte selbst anfordern (Windows PowerShell 5.1, STA fuer WinForms)
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
# Relative Pfade VOR der Rechteanhebung absolut machen (die erhoehte Sitzung startet in System32)
if ($ConfigFile) { $ConfigFile = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($ConfigFile); $PSBoundParameters['ConfigFile'] = $ConfigFile }
if ($VhdxPath) { $VhdxPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($VhdxPath); $PSBoundParameters['VhdxPath'] = $VhdxPath }
if (-not $isAdmin) {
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
