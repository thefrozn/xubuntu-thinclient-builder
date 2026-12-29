<#
.SYNOPSIS
    Uebersicht der installierten Thin Clients (xubuntu-thinclient-builder).
    Start per Doppelklick auf "Thin-Clients-Uebersicht.cmd" (TCDATA des Sticks, ganz oben).

    Liest bei jedem Start alle Ordner unter reports\, die einen Login enthalten (admin_ed25519),
    und zeigt sie als Seite im Browser: Ergebnis, Datum, Version, IP, Nur-Lesen, Erreichbarkeit;
    Knoepfe "Verbinden" (SSH als admin), "Log" (Report und Diagnose-Logs) und "Updates".

    Sicherheit:
      - Die Seite laeuft nur auf diesem PC (127.0.0.1), nicht im Netz.
      - Jede Anfrage braucht einen Zufallsschluessel (steht nur in der Adresse, die das Skript oeffnet);
        Aktionen zusaetzlich als POST mit eigenem Kopf - fremde Webseiten koennen nichts ausloesen.
      - Schluessel und Passwoerter zeigt die Seite nie an; ausgeliefert werden nur report.txt,
        status.txt und Dateien unter logs\.
      - SSH prueft den Host-Schluessel gegen known_hosts vom Stick (HostKeyAlias = Geraetename),
        auch wenn sich die IP geaendert hat.

    Aufruf (sonst nur intern):
      Thin-Clients-Uebersicht.ps1 [-Reports <ordner>] [-NoBrowser] [-Port <n>]
      Thin-Clients-Uebersicht.ps1 -Run connect|update|readonly|rdp|screen -Dir <reports\name> -Addr <ip|name> [-RemoveDir]
      -RemoveDir: -Dir ist ein Temp-Ordner mit Schluessel (ThinClientManager, aus dem Tresor) - danach loeschen.
    Windows PowerShell 5.1, nur Bordmittel, keine Adminrechte. Datei nur ASCII.
#>
param(
    [string]$Reports = '',
    [switch]$NoBrowser,
    [int]$Port = 0,
    [ValidateSet('', 'connect', 'update', 'readonly', 'rdp', 'screen')][string]$Run = '',
    [string]$Dir = '',
    [string]$Addr = '',
    [switch]$RemoveDir
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0

# Testschalter: TC_UEBERSICHT_DRYRUN=<datei> -> statt Fenster/SSH zu starten, Befehl in die Datei schreiben
$script:DryRun = [string]$env:TC_UEBERSICHT_DRYRUN

# Befehl fuer "Updates" (laeuft auf dem Thin Client als admin; sudo fragt nach dem admin-Passwort)
$script:UpdateScript = @'
#!/bin/bash
echo "=== Updates fuer $(hostname) ==="
if grep -qE '(^| )rd\.overlay(=| |$)' /proc/cmdline; then
    echo "Der Nur-Lesen-Modus ist eingeschaltet - Updates waeren nach dem Neustart wieder weg."
    echo "So geht es:"
    echo "  1. Nur-Lesen-Modus jetzt ausschalten - der Thin Client startet neu."
    echo "  2. Danach erneut auf 'Updates' klicken."
    echo "  3. Zum Schluss mit 'Nur-Lesen' wieder einschalten (wieder mit Neustart)."
    printf 'Nur-Lesen-Modus jetzt ausschalten und neu starten? Laufende RDP-Sitzung wird getrennt. [j/N] '
    read -r a; a="${a%$'\r'}"
    case "$a" in
        j|J|ja|Ja|JA) echo "sudo fragt nach dem Passwort von admin."
                      sudo /usr/local/sbin/thinclient-readonly off && sudo systemctl reboot; exit $? ;;
    esac
    echo "Nichts geaendert."
    exit 3
fi
echo "sudo fragt nach dem Passwort von admin."
L='-o DPkg::Lock::Timeout=300'
sudo apt-get $L update &&
sudo env DEBIAN_FRONTEND=noninteractive apt-get $L -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold full-upgrade &&
sudo env DEBIAN_FRONTEND=noninteractive apt-get $L -y autoremove
rc=$?
if [ "$rc" -ne 0 ]; then echo; echo "FEHLER: Updates mit Code $rc beendet."; exit "$rc"; fi
echo
echo "Updates fertig."
[ -e /var/run/reboot-required ] && echo "Ein Neustart ist noetig, damit alle Updates wirken."
[ -e /etc/dracut.conf.d/50-thinclient-readonly.conf ] && echo "War der Nur-Lesen-Modus vorher an: jetzt mit 'Nur-Lesen' wieder einschalten."
printf 'Jetzt neu starten? Laufende RDP-Sitzung wird getrennt. [j/N] '
read -r a; a="${a%$'\r'}"
case "$a" in j|J|ja|Ja|JA) sudo systemctl reboot ;; *) echo "Kein Neustart." ;; esac
'@

# Befehl fuer "Nur-Lesen" (ein/aus; wirkt erst nach einem Neustart, siehe thinclient-readonly)
$script:ReadOnlyScript = @'
#!/bin/bash
echo "=== Nur-Lesen-Modus von $(hostname) ==="
RO=/usr/local/sbin/thinclient-readonly
[ -x "$RO" ] || { echo "thinclient-readonly fehlt auf diesem Geraet."; exit 4; }
"$RO" status
echo
echo "Nur-Lesen EIN: Aenderungen am Thin Client sind nach jedem Neustart weg (auch Updates)."
echo "Nur-Lesen AUS: normal beschreibbar - noetig fuer Updates."
echo "ACHTUNG: Die Umstellung wirkt erst nach einem NEUSTART des Thin Clients."
printf 'e = einschalten, a = ausschalten, Enter = nichts aendern: '
read -r a; a="${a%$'\r'}"
case "$a" in e|E) m=on ;; a|A) m=off ;; *) echo "Nichts geaendert."; exit 0 ;; esac
echo "sudo fragt nach dem Passwort von admin. Einschalten kann beim ersten Mal 1-2 Minuten dauern."
sudo "$RO" "$m" || { echo "FEHLER beim Umschalten."; exit 1; }
printf 'Jetzt neu starten, damit es wirkt? Laufende RDP-Sitzung wird getrennt. [j/N] '
read -r b; b="${b%$'\r'}"
case "$b" in j|J|ja|Ja|JA) sudo systemctl reboot ;; *) echo "Kein Neustart - wirkt beim naechsten Start." ;; esac
'@

# Befehl fuer "RDP" (Einstellungen aendern). @@TOOL@@ wird durch das Werkzeug thinclient-rdp (Base64)
# ersetzt, das neben diesem Skript bzw. unter payload\scripts\ liegt - so geht es auch mit Geraeten,
# die vor v0.4.0 installiert wurden. Fehlt es, wird das Werkzeug auf dem Geraet benutzt.
$script:RdpScript = @'
#!/bin/bash
echo "=== RDP-Einstellungen von $(hostname) ==="
TOOL="$(mktemp)"; trap 'rm -f "$TOOL"' EXIT
echo '@@TOOL@@' | base64 -d > "$TOOL" 2>/dev/null
if [ ! -s "$TOOL" ]; then
    TOOL=/usr/local/sbin/thinclient-rdp
    [ -x "$TOOL" ] || { echo "thinclient-rdp fehlt auf diesem Geraet und auf dem Stick - Stick aktualisieren."; exit 4; }
fi
if grep -qE '(^| )rd\.overlay(=| |$)' /proc/cmdline 2>/dev/null; then
    echo "HINWEIS: Der Nur-Lesen-Modus ist an. Aenderungen werden zusaetzlich direkt auf die Platte"
    echo "         geschrieben und bleiben nach dem Neustart erhalten. Nur-Lesen bleibt an."
fi
echo "sudo fragt nach dem Passwort von admin."
ask() { printf '%s' "$1"; IFS= read -r v; v="${v%$'\r'}"; }
# Verbindung N (ab v0.4.1 mehrere): -n nur ab 2, so geht es auch mit dem Werkzeug aelterer Geraete
N=1
T() { if [ "$N" = 1 ]; then sudo bash "$TOOL" "$@"; else sudo bash "$TOOL" -n "$N" "$@"; fi; }
count() { sudo bash "$TOOL" list 2>/dev/null | grep -c '^[1-9] '; }
# Mehrere Verbindungen nur, wenn der Kiosk des Geraets die Auswahlliste kennt (installiert ab v0.4.1)
multi_ok() { grep -q 'TC_RDP_COUNT' "${TC_RDP_KIOSK:-/usr/local/lib/thinclient/kiosk.sh}" 2>/dev/null; }
T status || exit 1
if [ "$(count)" -gt 1 ]; then echo; echo "Alle Verbindungen (Auswahlliste am Geraet):"; sudo bash "$TOOL" list; fi
changed=0
while true; do
    echo
    echo "  Verbindung $N:"
    echo "  1 RDP-Server            2 Domaene              3 Anmeldeart        4 Benutzername"
    echo "  5 Passwort fuer automatische Anmeldung speichern   6 gespeichertes Passwort loeschen"
    echo "  7 Zertifikat pruefen    9 Name in der Auswahlliste"
    echo "  8 Programm (FreeRDP/Remmina, gilt fuer alle Verbindungen)"
    echo "  w = andere Verbindung   n = neue Verbindung   x = diese Verbindung loeschen   0 = fertig"
    ask 'Auswahl: '
    case "$v" in
        1) ask 'Neuer RDP-Server (z. B. firmen-pc.local oder 192.0.2.10:3390): '
           T set server "$v" && changed=1 ;;
        2) ask 'Neue Domaene (leer = keine): '; [ -n "$v" ] || v=-
           T set domain "$v" && changed=1 ;;
        3) echo "  m = Benutzername und Passwort eingeben   r = Benutzername merken (nur FreeRDP)"
           echo "  f = Benutzername fest vorgeben           a = AUTOMATISCH (Windows-Passwort auf dem Geraet!)"
           ask 'Anmeldeart: '
           case "$v" in m|M) v=manual ;; r|R) v=remember ;; f|F) v=fixed ;; a|A) v=auto ;; *) echo "Nichts geaendert."; continue ;; esac
           T set login "$v" && changed=1 ;;
        4) ask 'Benutzername (z. B. max, FIRMA\max oder max@example.com; leer = keiner): '; [ -n "$v" ] || v=-
           T set user "$v" && changed=1 ;;
        5) echo "ACHTUNG: Das Windows-Passwort liegt dann (nur Base64-kodiert) auf dem Thin Client. Jeder, der"
           echo "         das Geraet einschaltet, ist am Firmen-PC angemeldet."
           T password && changed=1 ;;
        6) T password-remove && changed=1 ;;
        7) ask 'p = Zertifikat pruefen (empfohlen), n = NICHT pruefen (unsicher): '
           case "$v" in p|P) v=check ;; n|N) v=ignore ;; *) echo "Nichts geaendert."; continue ;; esac
           T set cert "$v" && changed=1 ;;
        8) ask 'f = FreeRDP (empfohlen), r = Remmina: '
           case "$v" in f|F) v=freerdp ;; r|R) v=remmina ;; *) echo "Nichts geaendert."; continue ;; esac
           sudo bash "$TOOL" set client "$v" && changed=1 ;;
        9) ask 'Name in der Auswahlliste (z. B. Buchhaltung; leer = Standardname): '; [ -n "$v" ] || v=-
           T set name "$v" && changed=1 ;;
        w|W) sudo bash "$TOOL" list
           ask 'Nummer der Verbindung: '
           if [[ "$v" =~ ^[1-9]$ ]] && [ "$v" -le "$(count)" ]; then N="$v"; T status; else echo "Diese Nummer gibt es nicht."; fi ;;
        n|N) if ! multi_ok; then
               echo "Dieses Geraet wurde vor v0.4.1 installiert: Sein Kiosk kennt keine Auswahlliste."
               echo "Fuer mehrere Verbindungen das Geraet mit einem aktuellen Stick neu installieren."; continue
           fi
           ask 'RDP-Server der neuen Verbindung (z. B. lager-pc.local oder 192.0.2.20): '; s="$v"
           ask 'Name in der Auswahlliste (z. B. Lager; leer = Standardname): '
           if sudo bash "$TOOL" add "$s" "$v"; then changed=1; N="$(count)"; echo "Weiter mit Verbindung $N (Anmeldeart usw.)."; T status; fi ;;
        x|X) if [ "$(count)" -le 1 ]; then echo "Die letzte Verbindung kann nicht geloescht werden."; continue; fi
           ask "Verbindung $N wirklich loeschen (auch ein gespeichertes Passwort)? [j/N] "
           case "$v" in j|J|ja|Ja|JA) T remove && { changed=1; N=1; } ;; *) echo "Nichts geaendert." ;; esac ;;
        0|'') break ;;
        *) echo "Bitte 0 bis 9, w, n oder x." ;;
    esac
done
[ "$changed" = 1 ] || { echo "Nichts geaendert."; exit 0; }
printf 'Jetzt neu starten, damit es wirkt? Laufende RDP-Sitzung wird getrennt. [j/N] '
read -r b; b="${b%$'\r'}"
case "$b" in j|J|ja|Ja|JA) sudo systemctl reboot ;; *) echo "Kein Neustart - wirkt beim naechsten Start (oder user ab- und wieder anmelden)." ;; esac
'@

# Fernwartung (Knopf "Bildschirm", ab v0.4.3): Menue auf dem Thin Client; thinclient-vnc ist eingebettet
$script:VncScript = @'
#!/bin/bash
echo "=== Fernwartung (Bildschirm) von $(hostname) ==="
TOOL="$(mktemp)"; trap 'rm -f "$TOOL"' EXIT
echo '@@TOOL@@' | base64 -d > "$TOOL" 2>/dev/null
if [ ! -s "$TOOL" ]; then
    TOOL=/usr/local/sbin/thinclient-vnc
    [ -x "$TOOL" ] || { echo "thinclient-vnc fehlt auf diesem Geraet und auf dem Stick - Stick aktualisieren."; exit 4; }
fi
echo "sudo fragt nach dem Passwort von admin."
sudo bash "$TOOL" status || exit 1
ask() { printf '%s' "$1"; IFS= read -r v; v="${v%$'\r'}"; }
yes_no() { case "$1" in j|J|ja|Ja|JA) return 0 ;; *) return 1 ;; esac; }
while true; do
    echo
    echo "  Enter = Bildschirm ansehen   e = Fernwartung ein/aus   z = Zustimmung ein/aus   0 = Ende"
    ask 'Auswahl: '
    case "$v" in
        ''|b|B)
            echo "Der Viewer oeffnet sich von selbst, sobald der Bildschirm bereitsteht."
            sudo bash "$TOOL" session 5900; rc=$?
            if [ "$rc" = 4 ]; then
                ask 'Fernwartung einschalten? [j/N] '; yes_no "$v" && sudo bash "$TOOL" on
            elif [ "$rc" = 5 ]; then
                if grep -qE '(^| )rd\.overlay(=| |$)' /proc/cmdline 2>/dev/null; then
                    echo "Der Nur-Lesen-Modus ist an: erst ausschalten (Knopf Nur-Lesen), neu starten, dann installieren."
                else
                    ask 'VNC-Server jetzt installieren (braucht Internet)? [j/N] '
                    yes_no "$v" && sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y tigervnc-scraping-server
                fi
            fi ;;
        e|E) if sudo bash "$TOOL" status | grep -q '^Fernwartung   : erlaubt'; then sudo bash "$TOOL" off; else sudo bash "$TOOL" on; fi ;;
        z|Z) if sudo bash "$TOOL" status | grep -q 'jedes Mal zustimmen'; then
                 echo "ACHTUNG: Ohne Zustimmung sieht der Benutzer nur einen Hinweis, wenn jemand zuschaut."
                 ask 'Zustimmung wirklich abschalten? [j/N] '; yes_no "$v" && sudo bash "$TOOL" consent off
             else
                 sudo bash "$TOOL" consent on
             fi ;;
        0) break ;;
        *) echo "Bitte Enter, e, z oder 0." ;;
    esac
done
'@

# TigerVNC-Viewer fuer Windows: wird beim ersten Gebrauch geladen und per SHA-256 geprueft (geprueft
# 2026-12-17: MD5 wie auf SourceForge, Authenticode gueltig, signiert von TigerVNC-Entwickler B. Hinz)
$script:VncViewer = @{
    Name   = 'vncviewer64-1.16.2.exe'
    Url    = 'https://sourceforge.net/projects/tigervnc/files/stable/1.16.2/vncviewer64-1.16.2.exe/download'
    Sha256 = '58396D99556026DA6B906C9ED51AD6CB5C840CC3FB65E53653C52CA5A80BFAD9'
}

function Get-TcVncViewer {
    <# Pfad zum geprueften Viewer; laedt ihn bei Bedarf in den Cache. Falsche Pruefsumme -> Datei weg, Fehler. #>
    param([string]$CacheDir = $(if ($env:TC_VNC_VIEWER_DIR) { $env:TC_VNC_VIEWER_DIR } else { Join-Path $env:LOCALAPPDATA 'xubuntu-thinclient-builder\cache' }),
          [string]$Url = $script:VncViewer.Url, [string]$Sha256 = $script:VncViewer.Sha256)
    $vp = Join-Path $CacheDir $script:VncViewer.Name
    if (-not (Test-Path -LiteralPath $vp)) {
        New-Item -ItemType Directory -Path $CacheDir -Force | Out-Null
        Write-Host "Lade den VNC-Viewer (TigerVNC, ca. 24 MB) ..."
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $part = "$vp.part"
        Invoke-WebRequest -Uri $Url -OutFile $part -UseBasicParsing -UserAgent 'Wget' -MaximumRedirection 10
        Move-Item -LiteralPath $part -Destination $vp -Force
    }
    $h = (Get-FileHash -LiteralPath $vp -Algorithm SHA256).Hash
    if ($h -ne $Sha256) {
        [IO.File]::Delete($vp)
        throw "VNC-Viewer: Pruefsumme falsch ($h) - Datei geloescht. Nicht starten."
    }
    return $vp
}

# Laeuft unsichtbar neben dem SSH-Fenster: wartet, bis am Tunnel ein VNC-Server antwortet ("RFB ..."),
# startet dann den Viewer (ohne Fernaendern der Aufloesung). Nach dem Schliessen des Viewers beendet thinclient-vnc die
# Sitzung nach wenigen Sekunden; der Waechter prueft solange nicht (jede Pruefung ist eine Verbindung) und wartet dann auf
# die naechste Sitzung. Endet mit dem SSH-Fenster.
$script:VncWatch = @'
$ErrorActionPreference = 'SilentlyContinue'
while (Get-Process -Id @@PARENT@@) {
    $ok = $false
    try {
        $c = New-Object Net.Sockets.TcpClient; $c.ReceiveTimeout = 1500; $c.Connect('127.0.0.1', @@PORT@@)
        $b = New-Object byte[] 12; $n = $c.GetStream().Read($b, 0, 12); $c.Close()
        $ok = $n -ge 4 -and [Text.Encoding]::ASCII.GetString($b, 0, 4) -eq 'RFB '
    } catch { }
    if ($ok) { $v = Start-Process -FilePath '@@VIEWER@@' -ArgumentList '-RemoteResize=0 127.0.0.1::@@PORT@@' -PassThru; while ((Get-Process -Id @@PARENT@@) -and -not $v.HasExited) { Start-Sleep -Seconds 1 }; Start-Sleep -Seconds 12 }
    Start-Sleep -Seconds 2
}
'@

function Get-TcFreePort {
    $l = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, 0); $l.Start(); $lp = $l.LocalEndpoint.Port; $l.Stop(); return $lp
}

function Get-TcToolScript {
    <# Menue-Skript mit eingebettetem Werkzeug (falls neben der Uebersicht oder in payload\scripts vorhanden). #>
    param([Parameter(Mandatory)][string]$Template, [Parameter(Mandatory)][string]$ToolName, [string]$Dir = $PSScriptRoot)
    $tool = ''
    foreach ($tp in (Join-Path $Dir $ToolName), (Join-Path (Split-Path -Parent $Dir) "scripts\$ToolName")) {
        if (Test-Path -LiteralPath $tp) {
            $raw = [IO.File]::ReadAllBytes($tp); $tool = [Convert]::ToBase64String([byte[]]@($raw | Where-Object { $_ -ne 13 }))
            break
        }
    }
    return $Template.Replace('@@TOOL@@', $tool)
}

function Get-TcRdpScript {
    <# RDP-Skript mit eingebettetem thinclient-rdp (falls auf dem Stick vorhanden). #>
    param([string]$Dir = $PSScriptRoot)
    return (Get-TcToolScript -Template $script:RdpScript -ToolName 'thinclient-rdp.sh' -Dir $Dir)
}

function Get-TcVncScript {
    <# Fernwartungs-Menue mit eingebettetem thinclient-vnc. #>
    param([string]$Dir = $PSScriptRoot)
    return (Get-TcToolScript -Template $script:VncScript -ToolName 'thinclient-vnc.sh' -Dir $Dir)
}

function Get-TcFields([string]$Text) {
    <# Alle Felder "Name : Wert" eines Reports als Tabelle (Gross/klein genau, erster Treffer gilt, fehlt = $null).
       Einmal je Report aufrufen: ein Funktionsaufruf je Feld war bei vielen Geraeten der groesste Zeitanteil. #>
    # [ \t] statt \s: ein leeres Feld darf nicht in die naechste Zeile greifen (z. B. Seriennummer leer)
    $h = New-Object Collections.Hashtable
    foreach ($m in [regex]::Matches($Text, '(?m)^([^:\r\n]*?)[ \t]*:[ \t]*(.*?)[ \t]*\r?$')) {
        $g = $m.Groups; $k = $g[1].Value
        if (-not $h.ContainsKey($k)) { $h[$k] = $g[2].Value }
    }
    return $h
}

function Get-TcClients {
    <# Alle Ordner unter $Root. Login = admin_ed25519 vorhanden. Gibt Objekte sortiert nach Name zurueck. #>
    param([Parameter(Mandatory)][string]$Root)
    $list = @()
    if (-not (Test-Path -LiteralPath $Root -PathType Container)) { return , $list }
    foreach ($d in Get-ChildItem -LiteralPath $Root -Directory | Sort-Object Name) {
        $rep = ''; $sta = ''
        $rf = Join-Path $d.FullName 'report.txt'; $sf = Join-Path $d.FullName 'status.txt'
        if ([IO.File]::Exists($rf)) { $rep = [IO.File]::ReadAllText($rf, [Text.Encoding]::UTF8) }
        if ([IO.File]::Exists($sf)) { $sta = [IO.File]::ReadAllText($sf, [Text.Encoding]::UTF8) }
        $first = (($sta -split "`r?`n") | Select-Object -First 1)
        if ($null -eq $first) { $first = '' }
        $state = 'unbekannt'
        if ($first -match '^ERFOLGREICH MIT WARNUNGEN') { $state = 'warnung' }
        elseif ($first -match '^ERFOLGREICH') { $state = 'ok' }
        elseif ($first -match '^INSTALLIERT, ABER') { $state = 'warnung' }
        elseif ($first -match '^FEHLGESCHLAGEN') { $state = 'fehler' }
        elseif ($first -match '^INSTALLATION LAEUFT') { $state = 'abgebrochen' }
        $fld = Get-TcFields $rep
        $ip = ([string]$fld['IP-Adresse (LAN)']) -replace '\s.*$', ''
        if ($ip -notmatch '^[0-9]{1,3}(\.[0-9]{1,3}){3}$') { $ip = '' }
        $date = [string]$fld['Datum']
        $dm = [regex]::Match($date, '^(\d{4})-(\d{2})-(\d{2})\s+(\d{2}:\d{2})')
        if ($dm.Success) { $date = '{0}.{1}.{2} {3}' -f $dm.Groups[3].Value, $dm.Groups[2].Value, $dm.Groups[1].Value, $dm.Groups[4].Value }
        $ver = ''
        $vm = [regex]::Match(([string]$fld['Stick-Build']), 'Builder v([0-9][0-9.]*)')
        if ($vm.Success) { $ver = $vm.Groups[1].Value }
        $ro = ([string]$fld['Nur-Lesen-Modus']) -match '^EIN'
        $tsIp = [string]$fld['Tailnet-IP']                       # Fernzugang ueber Tailscale (ab v0.8.0)
        if ($tsIp -notmatch '^[0-9]{1,3}(\.[0-9]{1,3}){3}$') { $tsIp = '' }
        $model = (([string]$fld['Hersteller']) + ' ' + ([string]$fld['Modell'])).Trim()
        $list += [pscustomobject]@{
            Id       = $d.Name
            Path     = $d.FullName
            Login    = ([IO.File]::Exists((Join-Path $d.FullName 'admin_ed25519')))
            State    = $state
            StateText = $first.Trim()
            Date     = $date
            Version  = $ver
            Ip       = $ip
            ReadOnly = $ro
            TailnetIp = $tsIp
            Tailscale = [string]$fld['Tailscale']
            Model    = $model
            HasErrorLog = ([IO.File]::Exists((Join-Path $d.FullName 'logs\FEHLER.txt')))
        }
    }
    return , $list
}

function ConvertTo-TcHtmlText([string]$s) { return [Net.WebUtility]::HtmlEncode($s) }

function Get-TcPageHead([string]$Title) {
    return @"
<!DOCTYPE html>
<html lang="de"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer"><title>$(ConvertTo-TcHtmlText $Title)</title>
<style>
:root { --fg:#1f2328; --mute:#656d76; --line:#d0d7de; --bg:#f6f8fa; --ok:#1a7f37; --warn:#9a6700; --bad:#cf222e; --acc:#0969da; }
* { box-sizing:border-box; }
body { margin:0; font:15px/1.45 "Segoe UI", system-ui, sans-serif; color:var(--fg); background:#fff; }
header { padding:18px 28px 10px; border-bottom:1px solid var(--line); background:var(--bg); }
h1 { margin:0; font-size:22px; font-weight:600; }
.sub { color:var(--mute); font-size:13px; margin-top:2px; }
main { padding:18px 28px 28px; }
table { border-collapse:collapse; width:100%; }
th { text-align:left; font-size:12px; text-transform:uppercase; letter-spacing:.04em; color:var(--mute); font-weight:600; padding:6px 10px; border-bottom:1px solid var(--line); }
td { padding:9px 10px; border-bottom:1px solid var(--line); vertical-align:middle; }
td .m { display:block; color:var(--mute); font-size:12px; }
.name { font-weight:600; }
.dot { display:inline-block; width:9px; height:9px; border-radius:50%; margin-right:6px; background:#afb8c1; }
.s-ok .dot, .r-ok .dot { background:var(--ok); } .s-warnung .dot { background:var(--warn); } .s-fehler .dot, .s-abgebrochen .dot, .r-no .dot { background:var(--bad); }
.r-wait { color:var(--mute); }
button, a.btn { font:inherit; font-size:13px; padding:4px 11px; margin-right:4px; border:1px solid var(--line); border-radius:6px; background:#fff; color:var(--fg); cursor:pointer; text-decoration:none; display:inline-block; }
button:hover, a.btn:hover { border-color:var(--acc); color:var(--acc); }
button.primary { background:var(--acc); border-color:var(--acc); color:#fff; }
button.primary:hover { color:#fff; filter:brightness(1.1); }
button:disabled { opacity:.45; cursor:default; }
.ro { color:var(--mute); font-size:13px; }
#msg { min-height:22px; margin:10px 0 0; color:var(--mute); font-size:13px; }
.extra { margin-top:22px; color:var(--mute); font-size:13px; } .extra a { color:var(--acc); }
pre { background:var(--bg); border:1px solid var(--line); border-radius:6px; padding:12px; overflow:auto; font:13px/1.4 Consolas, monospace; }
ul.files { columns:2; padding-left:18px; } ul.files a { color:var(--acc); }
</style></head><body>
"@
}

function Get-TcIndexHtml {
    param([Parameter(Mandatory)]$Clients, [Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Token)
    $withLogin = @($Clients | Where-Object { $_.Login })
    $without = @($Clients | Where-Object { -not $_.Login })
    $t = [Uri]::EscapeDataString($Token)
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append((Get-TcPageHead 'Thin Clients'))
    [void]$sb.Append("<header><h1>Thin Clients</h1><div class=""sub"">$($withLogin.Count) $(if ($withLogin.Count -eq 1) { 'Ger&auml;t' } else { 'Ger&auml;te' }) mit Login &middot; <span id=""sum"">Erreichbarkeit wird gepr&uuml;ft &hellip;</span> &middot; Ordner: $(ConvertTo-TcHtmlText $Root)</div></header><main>")
    if ($withLogin.Count -eq 0) {
        [void]$sb.Append('<p>Noch kein Thin Client mit Login in diesem Ordner. Nach jeder Installation liegt hier ein Ordner pro Ger&auml;t.</p>')
    } else {
        [void]$sb.Append('<table><thead><tr><th>Ger&auml;t</th><th>Installation</th><th>Version</th><th>IP-Adresse</th><th>Nur-Lesen</th><th>Erreichbar</th><th></th></tr></thead><tbody>')
        foreach ($c in $withLogin) {
            $id = [Uri]::EscapeDataString($c.Id)
            $stateLabel = @{ ok = 'erfolgreich'; warnung = 'mit Warnungen'; fehler = 'fehlgeschlagen'; abgebrochen = 'abgebrochen'; unbekannt = 'unbekannt' }[$c.State]
            $date = if ($c.Date) { ConvertTo-TcHtmlText $c.Date } else { '&ndash;' }
            $ver = if ($c.Version) { 'v' + (ConvertTo-TcHtmlText $c.Version) } else { '&ndash;' }
            $ip = if ($c.Ip) { ConvertTo-TcHtmlText $c.Ip } else { '&ndash;' }
            if ($c.TailnetIp) { $ip += '<span class="m">Tailnet ' + (ConvertTo-TcHtmlText $c.TailnetIp) + '</span>' }
            $ro = if ($c.ReadOnly) { 'ein' } else { 'aus' }
            $upd = "<button data-a=""update"" data-id=""$id"" title=""Alle Updates jetzt einspielen (fragt nach dem admin-Passwort; im Nur-Lesen-Modus wird zuerst das Ausschalten angeboten)"">Updates</button>" + "<button data-a=""readonly"" data-id=""$id"" title=""Nur-Lesen-Modus ein- oder ausschalten (wirkt erst nach einem Neustart)"">Nur-Lesen</button>" + "<button data-a=""rdp"" data-id=""$id"" title=""RDP-Einstellungen aendern: Server, Domaene, Anmeldung, Zertifikat (auch im Nur-Lesen-Modus)"">RDP</button>" + "<button data-a=""screen"" data-id=""$id"" title=""Fernwartung: Bildschirm ansehen und bedienen (VNC ueber SSH; der Benutzer muss zustimmen, falls eingestellt)"">Bildschirm</button>"
            [void]$sb.Append("<tr data-id=""$id""><td><span class=""name"">$(ConvertTo-TcHtmlText $c.Id)</span><span class=""m"">$(ConvertTo-TcHtmlText $c.Model)</span></td>")
            [void]$sb.Append("<td class=""s-$($c.State)""><span class=""dot""></span>$stateLabel<span class=""m"">$date</span></td><td>$ver</td><td class=""ip"">$ip</td><td class=""ro"">$ro</td>")
            [void]$sb.Append("<td class=""reach r-wait"">&hellip;</td><td style=""white-space:nowrap""><button class=""primary"" data-a=""connect"" data-id=""$id"" title=""SSH-Fenster als admin"">Verbinden</button><a class=""btn"" href=""/log?id=$id&amp;t=$t"" target=""_blank"">Log</a>$upd</td></tr>")
        }
        [void]$sb.Append('</tbody></table>')
    }
    [void]$sb.Append('<div id="msg"></div>')
    if ($without.Count) {
        $links = ($without | ForEach-Object { "<a href=""/log?id=$([Uri]::EscapeDataString($_.Id))&amp;t=$t"" target=""_blank"">$(ConvertTo-TcHtmlText $_.Id)</a>" }) -join ', '
        [void]$sb.Append("<div class=""extra"">Ohne Login (fehlgeschlagen oder abgebrochen): $links</div>")
    }
    [void]$sb.Append(@"
<div class="extra">Diese Seite l&auml;uft nur auf diesem PC. Zum Beenden das schwarze Fenster schlie&szlig;en.</div>
</main>
<script>
var T = new URLSearchParams(location.search).get('t') || '';
function post(u) { return fetch(u, { method: 'POST', headers: { 'X-Tc-Token': T } }); }
function msg(s) { document.getElementById('msg').textContent = s; }
post('/status').then(function (r) { return r.json(); }).then(function (list) {
  var n = 0;
  list.forEach(function (e) {
    var row = document.querySelector('tr[data-id="' + encodeURIComponent(e.id) + '"]'); if (!row) return;
    var c = row.querySelector('.reach');
    c.classList.remove('r-wait'); c.classList.add(e.ok ? 'r-ok' : 'r-no');
    c.innerHTML = '<span class="dot"></span>' + (e.ok ? 'ja' : 'nein');
    if (e.ok) { n++; if (e.addr !== e.ip) { c.innerHTML += '<span class="m">als ' + e.addr.replace(/[^A-Za-z0-9.-]/g, '') + '</span>'; } }
  });
  document.getElementById('sum').textContent = n + ' erreichbar';
}).catch(function () { document.getElementById('sum').textContent = 'Erreichbarkeit unbekannt'; });
document.addEventListener('click', function (ev) {
  var b = ev.target.closest('button[data-a]'); if (!b) return;
  var name = decodeURIComponent(b.getAttribute('data-id'));
  post('/run?a=' + b.getAttribute('data-a') + '&id=' + b.getAttribute('data-id')).then(function (r) { return r.text(); })
    .then(function (s) { msg(name + ': ' + s); }, function () { msg(name + ': Fehler - laeuft das schwarze Fenster noch?'); });
});
</script></body></html>
"@)
    return $sb.ToString()
}

function Get-TcLogHtml {
    param([Parameter(Mandatory)]$Client, [Parameter(Mandatory)][string]$Token)
    $t = [Uri]::EscapeDataString($Token); $id = [Uri]::EscapeDataString($Client.Id)
    $sb = New-Object Text.StringBuilder
    [void]$sb.Append((Get-TcPageHead "Log $($Client.Id)"))
    [void]$sb.Append("<header><h1>$(ConvertTo-TcHtmlText $Client.Id)</h1><div class=""sub"">Installationsreport und Diagnose-Logs</div></header><main>")
    foreach ($f in 'status.txt', 'report.txt') {
        $p = Join-Path $Client.Path $f
        if (Test-Path -LiteralPath $p) { [void]$sb.Append("<h3>$f</h3><pre>$(ConvertTo-TcHtmlText ([IO.File]::ReadAllText($p, [Text.Encoding]::UTF8)))</pre>") }
    }
    $logs = Join-Path $Client.Path 'logs'
    if (Test-Path -LiteralPath $logs) {
        $files = @(Get-ChildItem -LiteralPath $logs -Recurse -File | ForEach-Object { $_.FullName.Substring($logs.Length + 1) } | Sort-Object { if ($_ -eq 'FEHLER.txt') { '0' } else { '1' + $_ } })
        [void]$sb.Append("<h3>Diagnose-Logs ($($files.Count) Dateien)</h3><ul class=""files"">")
        foreach ($r in $files) { [void]$sb.Append("<li><a href=""/file?id=$id&amp;p=$([Uri]::EscapeDataString($r))&amp;t=$t"" target=""_blank"">$(ConvertTo-TcHtmlText $r)</a></li>") }
        [void]$sb.Append('</ul>')
    } else { [void]$sb.Append('<p>Keine Diagnose-Logs vorhanden.</p>') }
    [void]$sb.Append('</main></body></html>')
    return $sb.ToString()
}

function Resolve-TcLogFile {
    <# Nur Dateien unter <client>\logs\ - sonst $null (kein Schluessel, kein Ausbruch per ..\). #>
    param([Parameter(Mandatory)]$Client, [string]$Rel)
    if (-not $Rel -or $Rel -match '(^|[\\/])\.\.([\\/]|$)' -or $Rel -match '^[\\/]|:') { return $null }
    $base = [IO.Path]::GetFullPath((Join-Path $Client.Path 'logs')) + '\'
    $full = [IO.Path]::GetFullPath((Join-Path $base $Rel))
    if (-not $full.StartsWith($base, [StringComparison]::OrdinalIgnoreCase)) { return $null }
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { return $null }
    return $full
}

function Test-TcReach {
    <# Prueft parallel TCP-Port 22. Vorrang: IP aus dem Report, dann Geraetename, zuletzt Tailnet-IP (Fernzugang). #>
    param([Parameter(Mandatory)]$Clients, [int]$TimeoutMs = 1500, [int]$SshPort = 22)
    $res = @{}
    if ($env:TC_UEBERSICHT_DEMO_REACH) {     # nur fuer Screenshots: diese Geraete gelten als erreichbar
        $demo = $env:TC_UEBERSICHT_DEMO_REACH -split ','
        foreach ($c in $Clients) { $ok = $demo -contains $c.Id; $res[$c.Id] = @{ id = $c.Id; ok = $ok; addr = $(if ($ok) { $c.Ip } else { '' }); ip = $c.Ip } }
        return $res
    }
    # Alle Adressen gleichzeitig (ein ausgeschaltetes Geraet kostet ein Zeitlimit statt drei). Die Reihenfolge
    # entscheidet weiterhin: eine spaetere Adresse gilt erst, wenn die davor gescheitert sind (oder Zeit um).
    # IPs zuerst starten und ohne DNS: haengende Namensaufloesungen sollen sie nicht aufhalten.
    $rank = @{ ip = 0; name = 1; tailnet = 2 }
    $jobs = @(foreach ($kind in 'ip', 'tailnet', 'name') {
            foreach ($c in $Clients) {
                $a = switch ($kind) { 'ip' { $c.Ip } 'name' { $c.Id } default { if ($c.PSObject.Properties['TailnetIp']) { $c.TailnetIp } else { '' } } }
                if (-not $a -or $a -notmatch '^[A-Za-z0-9.-]+$') { continue }
                $tcp = New-Object Net.Sockets.TcpClient; $lit = $null
                try { $task = $(if ([Net.IPAddress]::TryParse($a, [ref]$lit)) { $tcp.ConnectAsync($lit, $SshPort) } else { $tcp.ConnectAsync([string]$a, $SshPort) }) } catch { $tcp.Close(); continue }
                [pscustomobject]@{ C = $c; Tcp = $tcp; Task = $task; Addr = $a; Rank = $rank[$kind] }
            }
        })
    $open = @($jobs | Group-Object { $_.C.Id } | ForEach-Object { , @($_.Group | Sort-Object Rank) })
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while ($open.Count) {
        $late = $sw.ElapsedMilliseconds -ge $TimeoutMs
        $open = @(foreach ($g in $open) {
                $hit = $null; $wait = $false
                foreach ($j in $g) {
                    if (-not $j.Task.IsCompleted) { if ($late) { continue }; $wait = $true; break }
                    if ($j.Task.Status -eq 'RanToCompletion' -and $j.Tcp.Connected) { $hit = $j; break }
                }
                if ($wait) { , $g; continue }
                $c = $g[0].C; $res[$c.Id] = @{ id = $c.Id; ok = [bool]$hit; addr = $(if ($hit) { $hit.Addr } else { '' }); ip = $c.Ip }
            })
        $tasks = @($open | ForEach-Object { $_ } | Where-Object { -not $_.Task.IsCompleted } | ForEach-Object { $_.Task })
        if ($tasks.Count) { [void][Threading.Tasks.Task]::WaitAny([Threading.Tasks.Task[]]$tasks, [int][Math]::Max(0, $TimeoutMs - $sw.ElapsedMilliseconds)) }
    }
    foreach ($j in $jobs) { $j.Tcp.Close() }
    foreach ($c in $Clients) { if (-not $res.ContainsKey($c.Id)) { $res[$c.Id] = @{ id = $c.Id; ok = $false; addr = ''; ip = $c.Ip } } }
    return $res
}

function Start-TcRunner {
    <# Oeffnet ein eigenes Fenster fuer SSH (connect) bzw. Updates. #>
    param([Parameter(Mandatory)][string]$Action, [Parameter(Mandatory)]$Client, [Parameter(Mandatory)][string]$Address, [switch]$RemoveDir)
    if ($Address -notmatch '^[A-Za-z0-9.-]+$') { throw 'Adresse ungueltig' }
    $self = $PSCommandPath
    $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$self`" -Run $Action -Dir `"$($Client.Path)`" -Addr $Address"
    if ($RemoveDir) { $argLine += ' -RemoveDir' }
    if ($script:DryRun) { Add-Content -LiteralPath $script:DryRun -Value "START powershell.exe $argLine"; return }
    return (Start-Process -FilePath 'powershell.exe' -ArgumentList $argLine -PassThru)
}

function Remove-TcKeyDir([string]$Dir) {
    <# Temp-Ordner des ThinClientManager mit Schluessel aus dem Tresor (tc-key-*\<geraet>) loeschen - nur diesen Aufbau. #>
    $parent = Split-Path -Parent $Dir
    if ((Split-Path -Leaf $parent) -notmatch '^tc-key-[0-9a-f]{32}$') { return }
    Remove-Item -LiteralPath $parent -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $parent) { Write-Host "WARNUNG: Temporaerer Schluessel konnte nicht geloescht werden: $parent - bitte von Hand loeschen." }
}

function New-TcRemoteCommand([string]$Script) {
    <# Befehl fuer ssh: Skript gzip-komprimiert und Base64-kodiert, auf dem Geraet in eine Temp-Datei.
       Komprimiert, weil Windows eine Befehlszeile bei 32767 Zeichen abschneidet (RDP-Skript mit
       eingebettetem Werkzeug waere sonst zu lang, v0.4.1). #>
    $raw = [Text.Encoding]::UTF8.GetBytes(($Script -replace "`r`n", "`n"))
    $ms = New-Object IO.MemoryStream
    $gz = New-Object IO.Compression.GZipStream($ms, [IO.Compression.CompressionMode]::Compress)
    $gz.Write($raw, 0, $raw.Length); $gz.Close()
    $b64 = [Convert]::ToBase64String($ms.ToArray())
    "f=`$(mktemp) && echo $b64 | base64 -d | gzip -dc > `$f && bash `$f; rc=`$?; rm -f `$f; exit `$rc"
}

function Invoke-TcRun {
    <# Laeuft im eigenen Fenster: Schluessel in einen geschuetzten Temp-Ordner, ssh, aufraeumen. #>
    param([Parameter(Mandatory)][string]$Action, [Parameter(Mandatory)][string]$Dir, [Parameter(Mandatory)][string]$Address, [switch]$RemoveDir)
    $name = Split-Path -Leaf $Dir
    $host.UI.RawUI.WindowTitle = "$name - $(@{ update = 'Updates'; readonly = 'Nur-Lesen-Modus'; rdp = 'RDP-Einstellungen'; screen = 'Fernwartung (Bildschirm)'; connect = 'SSH als admin' }[$Action])"
    if ($Address -notmatch '^[A-Za-z0-9.-]+$' -or $name -notmatch '^[A-Za-z0-9._-]+$') { throw 'Adresse oder Geraetename ungueltig' }
    $ssh = Get-Command ssh.exe -ErrorAction SilentlyContinue
    if (-not $ssh -and -not $script:DryRun) { throw 'OpenSSH-Client fehlt (Windows-Einstellungen > Optionale Features > OpenSSH-Client).' }
    $wd = Join-Path ([IO.Path]::GetTempPath()) ('tc-ssh-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $wd | Out-Null
    try {
        $key = Join-Path $wd 'admin_ed25519'; $kh = Join-Path $wd 'known_hosts'
        Copy-Item -LiteralPath (Join-Path $Dir 'admin_ed25519') -Destination $key
        if (Test-Path -LiteralPath (Join-Path $Dir 'known_hosts')) { Copy-Item -LiteralPath (Join-Path $Dir 'known_hosts') -Destination $kh } else { New-Item -ItemType File -Path $kh | Out-Null }
        & icacls.exe $key /inheritance:r | Out-Null
        & icacls.exe $key /grant:r "$($env:USERDOMAIN)\$($env:USERNAME):R" 2>$null | Out-Null
        if ($LASTEXITCODE) { & icacls.exe $key /grant:r "$($env:USERNAME):R" | Out-Null }
        # Host-Schluessel immer gegen den Eintrag mit dem Geraetenamen pruefen (auch bei neuer IP)
        $sshArgs = @('-i', $key, '-o', 'IdentitiesOnly=yes', '-o', "UserKnownHostsFile=$kh", '-o', "HostKeyAlias=$name", '-o', 'StrictHostKeyChecking=yes')
        if ($Action -eq 'screen') {
            # Viewer zuerst (laden + Pruefsumme), dann Tunnel: lokaler freier Port -> 127.0.0.1:5900 am Thin Client.
            # LogLevel=FATAL: sonst meldet ssh jeden Verbindungsversuch des Waechters, solange der Server noch nicht laeuft.
            $lp = Get-TcFreePort
            if ($script:DryRun) { $viewer = 'VIEWER' } else { $viewer = Get-TcVncViewer }
            $watch = $script:VncWatch.Replace('@@PARENT@@', [string]$PID).Replace('@@PORT@@', [string]$lp).Replace('@@VIEWER@@', $viewer.Replace("'", "''"))
            $enc = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($watch))
            if ($script:DryRun) { Add-Content -LiteralPath $script:DryRun -Value "WATCH port=$lp" }
            else { Start-Process -FilePath 'powershell.exe' -ArgumentList "-NoProfile -WindowStyle Hidden -EncodedCommand $enc" -WindowStyle Hidden | Out-Null }
            $sshArgs += @('-o', 'LogLevel=FATAL', '-o', 'ExitOnForwardFailure=yes', '-L', "$($lp):127.0.0.1:5900", '-t', "admin@$Address", (New-TcRemoteCommand (Get-TcVncScript)))
        } elseif ($Action -in 'update', 'readonly', 'rdp') {
            $scr = switch ($Action) { 'update' { $script:UpdateScript } 'readonly' { $script:ReadOnlyScript } default { Get-TcRdpScript } }
            $sshArgs += @('-t', "admin@$Address", (New-TcRemoteCommand $scr))
        } else {
            $sshArgs += @("admin@$Address")
        }
        Write-Host "Verbinde mit admin@$Address ($name) ..."
        if ($script:DryRun) { Add-Content -LiteralPath $script:DryRun -Value ("SSH " + ($sshArgs -join ' | ')); $rc = 0 }
        else { & $ssh.Source @sshArgs; $rc = $LASTEXITCODE }
        if ($rc -eq 255) { Write-Host "`nVerbindung fehlgeschlagen. Stimmt der Host-Schluessel nicht, ist es evtl. ein anderes Geraet (oder neu installiert)." }
        elseif ($rc -ne 0) { Write-Host "`nBeendet mit Code $rc." }
    } finally {
        & icacls.exe $wd /grant "$($env:USERNAME):F" /T /C 2>$null | Out-Null
        Remove-Item -LiteralPath $wd -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $wd) { Write-Host "WARNUNG: Temporaerer Schluessel konnte nicht geloescht werden: $wd - bitte von Hand loeschen." }
        if ($RemoveDir) { Remove-TcKeyDir $Dir }
    }
    if (-not $script:DryRun) { Write-Host ''; Read-Host 'Enter druecken zum Schliessen' | Out-Null }
}

# ------------------------------ kleiner HTTP-Server ------------------------------
function Send-TcResponse($Stream, [int]$Code, [string]$Type, [byte[]]$Body) {
    $reason = @{ 200 = 'OK'; 400 = 'Bad Request'; 403 = 'Forbidden'; 404 = 'Not Found'; 405 = 'Method Not Allowed'; 500 = 'Internal Server Error' }[$Code]
    $head = "HTTP/1.1 $Code $reason`r`nContent-Type: $Type`r`nContent-Length: $($Body.Length)`r`nCache-Control: no-store`r`nX-Content-Type-Options: nosniff`r`nReferrer-Policy: no-referrer`r`nX-Frame-Options: DENY`r`nContent-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'`r`nConnection: close`r`n`r`n"
    $hb = [Text.Encoding]::ASCII.GetBytes($head)
    $Stream.Write($hb, 0, $hb.Length); if ($Body.Length) { $Stream.Write($Body, 0, $Body.Length) }
}

function Get-TcQuery([string]$Q) {
    $h = @{}
    foreach ($p in ($Q.TrimStart('?') -split '&')) {
        if (-not $p) { continue }
        $kv = $p -split '=', 2
        $h[[Uri]::UnescapeDataString($kv[0])] = $(if ($kv.Count -gt 1) { [Uri]::UnescapeDataString($kv[1].Replace('+', ' ')) } else { '' })
    }
    return $h
}

function Invoke-TcRequest {
    <# Bearbeitet eine Anfrage. Gibt @{ Code; Type; Body } zurueck (testbar ohne Netzwerk). #>
    param([string]$Method, [string]$Target, [hashtable]$Headers, [string]$Root, [string]$Token, [int]$PortNo, [hashtable]$State)
    $html = 'text/html; charset=utf-8'; $txt = 'text/plain; charset=utf-8'
    $u8 = New-Object Text.UTF8Encoding($false)
    $r = { param($c, $t, $s) @{ Code = $c; Type = $t; Body = $u8.GetBytes($s) } }
    # DNS-Rebinding: nur Anfragen an genau diese Adresse
    if ($Headers['host'] -ne "127.0.0.1:$PortNo") { return (& $r 403 $txt 'Falscher Host') }
    $path = $Target; $q = ''
    $i = $Target.IndexOf('?'); if ($i -ge 0) { $path = $Target.Substring(0, $i); $q = $Target.Substring($i + 1) }
    $query = Get-TcQuery $q
    $isPost = $Method -eq 'POST'
    $tokOk = if ($isPost) { $Headers['x-tc-token'] -eq $Token } else { $query['t'] -eq $Token }
    if ($path -eq '/favicon.ico') { return @{ Code = 404; Type = $txt; Body = [byte[]]@() } }
    if (-not $tokOk) { return (& $r 403 $txt 'Zugriff verweigert. Bitte die Seite ueber Thin-Clients-Uebersicht.cmd oeffnen.') }
    $clients = Get-TcClients -Root $Root
    $byId = @{}; foreach ($c in $clients) { $byId[$c.Id] = $c }
    $cl = $null; if ($query.ContainsKey('id') -and $byId.ContainsKey($query['id'])) { $cl = $byId[$query['id']] }
    switch ($path) {
        '/' {
            if ($isPost) { return (& $r 405 $txt 'Nur GET') }
            return (& $r 200 $html (Get-TcIndexHtml -Clients $clients -Root $Root -Token $Token))
        }
        '/log' {
            if (-not $cl) { return (& $r 404 $txt 'Unbekanntes Geraet') }
            return (& $r 200 $html (Get-TcLogHtml -Client $cl -Token $Token))
        }
        '/file' {
            if (-not $cl) { return (& $r 404 $txt 'Unbekanntes Geraet') }
            $f = Resolve-TcLogFile -Client $cl -Rel $query['p']
            if (-not $f) { return (& $r 404 $txt 'Datei nicht gefunden') }
            return @{ Code = 200; Type = $txt; Body = [IO.File]::ReadAllBytes($f) }
        }
        '/status' {
            if (-not $isPost) { return (& $r 405 $txt 'Nur POST') }
            $res = Test-TcReach -Clients @($clients | Where-Object { $_.Login })
            $State.Reach = $res
            $json = ConvertTo-Json -InputObject @($res.Values | ForEach-Object { [pscustomobject]$_ }) -Compress
            if (-not $res.Count) { $json = '[]' }
            return (& $r 200 'application/json; charset=utf-8' $json)
        }
        '/run' {
            if (-not $isPost) { return (& $r 405 $txt 'Nur POST') }
            if (-not $cl -or -not $cl.Login) { return (& $r 404 $txt 'Unbekanntes Geraet oder kein Login') }
            $a = $query['a']
            if ($a -notin 'connect', 'update', 'readonly', 'rdp', 'screen') { return (& $r 400 $txt 'Unbekannte Aktion') }
            $addr = $cl.Ip
            if ($State.Reach -and $State.Reach.ContainsKey($cl.Id) -and $State.Reach[$cl.Id].ok) { $addr = $State.Reach[$cl.Id].addr }
            if (-not $addr) { $addr = $cl.Id }
            [void](Start-TcRunner -Action $a -Client $cl -Address $addr)
            $what = @{ update = 'Fenster fuer Updates geoeffnet'; readonly = 'Fenster fuer den Nur-Lesen-Modus geoeffnet (Umstellung wirkt erst nach einem Neustart)'; rdp = 'Fenster fuer die RDP-Einstellungen geoeffnet'; screen = 'Fenster fuer die Fernwartung geoeffnet (der Viewer startet, sobald der Bildschirm bereitsteht)'; connect = 'SSH-Fenster geoeffnet' }[$a]
            return (& $r 200 $txt "$what (admin@$addr).")
        }
        default { return (& $r 404 $txt 'Nicht gefunden') }
    }
}

function Read-TcRequest($Stream) {
    <# Liest Anfragezeile und Koepfe (Rumpf wird nicht gebraucht). #>
    $buf = New-Object byte[] 1; $sb = New-Object Text.StringBuilder; $n = 0
    while ($n -lt 16384) {
        if ($Stream.Read($buf, 0, 1) -le 0) { break }
        [void]$sb.Append([char]$buf[0]); $n++
        if ($n -ge 4 -and $sb.ToString($n - 4, 4) -eq "`r`n`r`n") { break }
    }
    $lines = $sb.ToString() -split "`r`n"
    $parts = $lines[0] -split ' '
    if ($parts.Count -lt 2) { return $null }
    $h = @{}
    foreach ($l in $lines[1..($lines.Count - 1)]) { $i = $l.IndexOf(':'); if ($i -gt 0) { $h[$l.Substring(0, $i).Trim().ToLowerInvariant()] = $l.Substring($i + 1).Trim() } }
    return @{ Method = $parts[0]; Target = $parts[1]; Headers = $h }
}

function Start-TcServer {
    param([Parameter(Mandatory)][string]$Root, [int]$PortNo = 0, [switch]$NoBrowser)
    $rng = New-Object Security.Cryptography.RNGCryptoServiceProvider
    $tb = New-Object byte[] 24; $rng.GetBytes($tb)
    $token = ([BitConverter]::ToString($tb) -replace '-', '').ToLowerInvariant()
    $listener = New-Object Net.Sockets.TcpListener([Net.IPAddress]::Loopback, $PortNo)
    $listener.Start()
    $PortNo = ([Net.IPEndPoint]$listener.LocalEndpoint).Port
    $url = "http://127.0.0.1:$PortNo/?t=$token"
    $state = @{ Reach = $null }
    Write-Host "Thin-Client-Uebersicht laeuft: $Root"
    Write-Host 'Die Seite oeffnet sich im Browser. Dieses Fenster offen lassen - Schliessen beendet die Uebersicht.'
    if ($env:TC_UEBERSICHT_URLFILE) { [IO.File]::WriteAllText($env:TC_UEBERSICHT_URLFILE, $url) }
    if (-not $NoBrowser) { Start-Process $url }
    try {
        while ($true) {
            if (-not $listener.Pending()) { Start-Sleep -Milliseconds 50; continue }
            $client = $listener.AcceptTcpClient()
            try {
                $client.ReceiveTimeout = 3000; $client.SendTimeout = 10000
                $st = $client.GetStream()
                $req = Read-TcRequest $st
                if ($req) {
                    try { $res = Invoke-TcRequest -Method $req.Method -Target $req.Target -Headers $req.Headers -Root $Root -Token $token -PortNo $PortNo -State $state }
                    catch { $res = @{ Code = 500; Type = 'text/plain; charset=utf-8'; Body = [Text.Encoding]::UTF8.GetBytes("Fehler: $($_.Exception.Message)") } }
                    Send-TcResponse $st $res.Code $res.Type $res.Body
                    if ($req.Target -notmatch '^/(status|favicon)') { Write-Host ('{0:HH:mm:ss} {1} {2} -> {3}' -f (Get-Date), $req.Method, ($req.Target -replace '([?&]t=)[0-9a-f]+', '$1...'), $res.Code) }
                }
            } catch { } finally { $client.Close() }
        }
    } finally { $listener.Stop() }
}

# ------------------------------ Einstieg ------------------------------
if ($MyInvocation.InvocationName -eq '.') { return }     # nur Funktionen laden (Tests)
if ($Run) {
    try { Invoke-TcRun -Action $Run -Dir $Dir -Address $Addr -RemoveDir:$RemoveDir }
    catch { Write-Host "FEHLER: $($_.Exception.Message)" -ForegroundColor Red; if (-not $script:DryRun) { Read-Host 'Enter druecken zum Schliessen' | Out-Null }; exit 1 }
    exit 0
}
if (-not $Reports) { $Reports = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) 'reports' }
$Reports = [IO.Path]::GetFullPath($Reports)
Start-TcServer -Root $Reports -PortNo $Port -NoBrowser:$NoBrowser
