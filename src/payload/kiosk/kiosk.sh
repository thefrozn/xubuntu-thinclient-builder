#!/bin/bash
# =============================================================================
#  kiosk.sh - Kiosk-Ablauf in der Benutzersitzung (Zielsystem)
#
#    kiosk.sh --loop   Autostart (nur Benutzer "user"): endlos Verbindung pruefen -> RDP -> ...
#    kiosk.sh --once   Desktop-Verknuepfung "Firmen-PC": einmal pruefen und RDP starten
#
#  Ablauf MIT Cisco (TC_CISCO_ENABLED=true):
#          Cisco Secure Client (vpnui) starten -> warten bis "vpn state" = Connected -> RDP
#  Ablauf OHNE Cisco (TC_CISCO_ENABLED=false):
#          warten, bis Netzwerk steht und der RDP-Server per TCP (Standard 3389) erreichbar ist
#          (Zeitlimit, danach Meldung und neuer Versuch) -> RDP
#  RDP-Client (FreeRDP oder Remmina) im Vollbild ueber alle Monitore ->
#  nach Abmeldung/Abbruch von vorn (nur --loop).
# =============================================================================
set -u
MODE="${1:---once}"
LIB="${TC_KIOSK_LIB:-/usr/local/lib/thinclient}"              # TC_KIOSK_*: nur fuer Tests
# shellcheck disable=SC1090
. "${TC_KIOSK_CONF:-/etc/thinclient/thinclient.conf}"
RDP_WAIT="${TC_RDP_WAIT:-180}"        # so lange auf Netzwerk/RDP-Server warten, dann Meldung
RDP_RETRY="${TC_RDP_RETRY:-15}"       # Pause vor dem naechsten Versuch

CISCO="${TC_KIOSK_CISCO_BASE:-/opt/cisco/secureclient}"
VPN="$CISCO/bin/vpn"
VPNUI="$CISCO/bin/vpnui"
LOGF="$HOME/.cache/thinclient-kiosk.log"
LOCK="${XDG_RUNTIME_DIR:-/tmp}/thinclient-rdp.lock"
mkdir -p "$HOME/.cache"

log() { echo "$(date '+%F %T') [$MODE] $*" >> "$LOGF"; }
cisco_enabled() { [ "${TC_CISCO_ENABLED:-false}" = "true" ]; }

# Autostart nur fuer den Kiosk-Benutzer (admin soll eine normale Sitzung bekommen)
if [ "$MODE" = "--loop" ] && [ "$(id -un)" != "user" ]; then
    exit 0
fi
# Log klein halten
[ -f "$LOGF" ] && [ "$(stat -c %s "$LOGF")" -gt 1000000 ] && mv -f "$LOGF" "$LOGF.old"

# ---------------------------------------------------------------------------
# Einmalige Vorbereitung der Sitzung
# ---------------------------------------------------------------------------
setup_session() {
    # Kein Bildschirmschoner / kein Abschalten (zusaetzlich zu Xfce-Einstellungen)
    xset s off 2>/dev/null; xset s noblank 2>/dev/null; xset -dpms 2>/dev/null

    # Desktop-Verknuepfung "Firmen-PC" (Ordnername sprachabhaengig, z. B. "Schreibtisch").
    # Xfce verlangt fuer ausfuehrbare Starter eine Pruefsumme in den gio-Metadaten,
    # sonst erscheint "Nicht vertrauenswuerdiger Starter" - das geht nur in der Sitzung.
    local desk
    desk="$(xdg-user-dir DESKTOP 2>/dev/null)"
    [ -n "$desk" ] && [ "$desk" != "$HOME" ] || desk="$HOME/Desktop"
    mkdir -p "$desk"
    install -m 0755 "$LIB/Firmen-PC.desktop" "$desk/Firmen-PC.desktop"
    gio set "$desk/Firmen-PC.desktop" metadata::xfce-exe-checksum \
        "$(sha256sum "$desk/Firmen-PC.desktop" | cut -d' ' -f1)" 2>/dev/null || true

    # Cisco: VPN-Adresse vorbelegen und automatisch verbinden lassen (nur mit Cisco).
    # Der genaue Ort der Benutzer-Praeferenzen ist fuer Secure Client 5 unter Linux nicht
    # offiziell dokumentiert -> beide bekannten Orte schreiben (siehe docs/RECHERCHE.md).
    cisco_enabled || return 0
    local f
    for f in "$HOME/.anyconnect" "$HOME/.cisco/vpn/.anyconnect"; do
        [ -f "$f" ] && grep -q "<DefaultHostName>${TC_VPN_ADDRESS}</DefaultHostName>" "$f" && continue
        mkdir -p "$(dirname "$f")"
        cat > "$f" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<AnyConnectPreferences>
<DefaultUser></DefaultUser>
<DefaultSecondUser></DefaultSecondUser>
<ClientCertificateThumbprint></ClientCertificateThumbprint>
<ServerCertificateThumbprint></ServerCertificateThumbprint>
<DefaultHostName>${TC_VPN_ADDRESS}</DefaultHostName>
<DefaultHostAddress>${TC_VPN_ADDRESS}</DefaultHostAddress>
<DefaultGroup></DefaultGroup>
<ProxyHost></ProxyHost>
<ProxyPort></ProxyPort>
<SDITokenType>none</SDITokenType>
<ControllablePreferences>
<AutoConnectOnStart>true</AutoConnectOnStart>
</ControllablePreferences>
</AnyConnectPreferences>
EOF
    done
}

# ---------------------------------------------------------------------------
# VPN
# ---------------------------------------------------------------------------
vpn_connected() {
    "$VPN" state 2>/dev/null | grep -q 'state: Connected'
}

ensure_vpn() {
    if [ ! -x "$VPN" ]; then
        log "Cisco Secure Client fehlt"
        zenity --error --width=420 --timeout=30 --title="Firmen-PC" \
            --text="Cisco Secure Client ist nicht installiert.\nBitte den Administrator informieren." 2>/dev/null
        return 1
    fi
    vpn_connected && return 0
    log "VPN nicht verbunden - starte Cisco Secure Client ($TC_VPN_ADDRESS)"
    while ! vpn_connected; do
        # Cisco-Fenster (fragt Passwort / 2FA). Wurde es geschlossen, erneut oeffnen.
        if ! pgrep -u "$(id -u)" -x vpnui >/dev/null; then
            "$VPNUI" >/dev/null 2>&1 &
            sleep 5
        fi
        sleep 3
    done
    log "VPN verbunden"
    return 0
}

# ---------------------------------------------------------------------------
# Ohne Cisco: auf Netzwerk und RDP-Server warten
# ---------------------------------------------------------------------------
# TC_RDP_SERVER ist "host" oder "host:port" (vom Build-Skript geprueft, kein IPv6)
rdp_host() { echo "${TC_RDP_SERVER%%:*}"; }
rdp_port() { case "$TC_RDP_SERVER" in *:*) echo "${TC_RDP_SERVER##*:}" ;; *) echo 3389 ;; esac; }

network_up() {
    # Standardroute vorhanden = Netzwerk (DHCP) steht
    ip -4 route show default 2>/dev/null | grep -q . || ip -6 route show default 2>/dev/null | grep -q .
}

rdp_reachable() {
    # TCP-Verbindungsaufbau mit Bash-Bordmittel /dev/tcp, max. 3 s
    timeout 3 bash -c 'exec 3<>"/dev/tcp/$1/$2"' _ "$(rdp_host)" "$(rdp_port)" 2>/dev/null
}

WAIT_PID=""
show_wait() {    # nicht blockierendes Hinweisfenster
    hide_wait
    zenity --progress --pulsate --no-cancel --width=420 --title="Firmen-PC" --text="$1" \
        < <(sleep "$(( RDP_WAIT + 30 ))") >/dev/null 2>&1 &
    WAIT_PID=$!
}
hide_wait() { [ -n "$WAIT_PID" ] && kill "$WAIT_PID" 2>/dev/null; WAIT_PID=""; return 0; }

# Gibt 0 zurueck, sobald der RDP-Server erreichbar ist; 1 nach RDP_WAIT Sekunden.
wait_for_rdp() {
    local end state="" new
    rdp_reachable && { log "RDP-Server $(rdp_host):$(rdp_port) erreichbar"; return 0; }
    end=$(( $(date +%s) + RDP_WAIT ))
    while [ "$(date +%s)" -lt "$end" ]; do
        if ! network_up; then new="Warte auf Netzwerk ..."
        elif rdp_reachable; then
            hide_wait; log "RDP-Server $(rdp_host):$(rdp_port) erreichbar"; return 0
        else new="Netzwerk steht. Warte auf Firmen-PC ($(rdp_host), Port $(rdp_port)) ..."
        fi
        if [ "$new" != "$state" ]; then state="$new"; log "$state"; show_wait "$state"; fi
        sleep 3
    done
    hide_wait
    log "Zeitlimit: RDP-Server $(rdp_host):$(rdp_port) nach ${RDP_WAIT} s nicht erreichbar"
    zenity --error --width=460 --timeout=20 --title="Firmen-PC" \
        --text="Der Firmen-PC ($(rdp_host)) ist nicht erreichbar.\n\nBitte Netzwerkkabel prüfen.\nEs wird automatisch erneut versucht." 2>/dev/null
    return 1
}

# Verbindung vorbereiten: mit Cisco das VPN, ohne Cisco Netzwerk + RDP-Server
prepare_connection() {
    if cisco_enabled; then ensure_vpn; else wait_for_rdp; fi
}

# ---------------------------------------------------------------------------
# RDP
# ---------------------------------------------------------------------------
rdp_freerdp() {
    local creds u p rc start
    # zenity --password --username statt --forms: Nur hier schickt Enter im Passwortfeld den Dialog
    # ab (zenity 4.2.1: gtk_entry_set_activates_default, password.c; --forms kennt das nicht).
    # Ausgabe "benutzer|passwort" -> am ERSTEN "|" trennen (Windows-Benutzernamen enthalten kein "|",
    # das Passwort darf es enthalten). Text im Dialog ist fest; der Server steht im Titel.
    creds="$(zenity --password --username --title="Firmen-PC: $(rdp_host)" \
        --ok-label="Verbinden" --cancel-label="Abbrechen" 2>/dev/null)" \
        || { log "Anmeldung abgebrochen"; return 2; }
    u="${creds%%|*}"; p="${creds#*|}"
    [ -n "$u" ] || return 2
    # Server kurz vor dem Start noch einmal pruefen. Ohne das haengt xfreerdp3 bei einem
    # ausgefallenen Server bis zu ~1 min ohne jede Rueckmeldung (Test 2026-12-09).
    if ! rdp_reachable; then
        unset p creds
        log "RDP-Server $(rdp_host):$(rdp_port) beim Verbinden nicht erreichbar"
        # Ohne Cisco zeigt die Schleife (--loop) gleich "Warte auf Firmen-PC". Mit Cisco oder beim
        # Desktop-Symbol (--once) kaeme sonst keine Rueckmeldung -> hier erklaeren.
        if cisco_enabled || [ "$MODE" != "--loop" ]; then
            local hint="Bitte Netzwerkkabel prüfen." again="Bitte später erneut versuchen."
            cisco_enabled && hint="Bitte VPN-Verbindung prüfen."
            [ "$MODE" = "--loop" ] && again="Es wird automatisch erneut versucht."
            zenity --error --width=420 --timeout=10 --title="Firmen-PC" \
                --text="Der Firmen-PC ($(rdp_host)) ist nicht erreichbar.\n\n${hint}\n${again}" 2>/dev/null
        fi
        return 1
    fi

    local args=("/v:${TC_RDP_SERVER}" "/u:${u}" "/p:${p}" "/f" "/multimon" "/cert:tofu" "+clipboard" "/sound")
    # Domaene nur setzen, wenn der Benutzer sie nicht selbst angegeben hat (DOM\user oder user@dom)
    if [ -n "${TC_RDP_DOMAIN:-}" ] && [[ "$u" != *\\* ]] && [[ "$u" != *@* ]]; then
        args+=("/d:${TC_RDP_DOMAIN}")
    fi
    log "Starte xfreerdp3 zu $TC_RDP_SERVER als $u"
    start=$(date +%s)
    # Argumente per stdin (ein Argument pro Zeile) -> Passwort nicht in der Prozessliste sichtbar
    printf '%s\n' "${args[@]}" | xfreerdp3 /args-from:stdin >> "$LOGF" 2>&1
    rc=$?
    unset p creds args
    log "xfreerdp3 beendet (Code $rc)"
    if [ "$rc" -ne 0 ] && [ $(( $(date +%s) - start )) -lt 20 ]; then
        zenity --error --width=420 --timeout=10 --title="Firmen-PC" \
            --text="Verbindung fehlgeschlagen (Code $rc).\nBenutzername/Passwort prüfen." 2>/dev/null
    fi
    return 0
}

rdp_remmina() {
    local prof="$HOME/.local/share/remmina/firmen-pc.remmina"
    mkdir -p "$(dirname "$prof")" "$HOME/.config/remmina"
    # Benutzer/Passwort leer -> Remmina fragt selbst danach.
    cat > "$prof" <<EOF
[remmina]
name=Firmen-PC
group=
protocol=RDP
server=${TC_RDP_SERVER}
domain=${TC_RDP_DOMAIN:-}
username=
password=
viewmode=4
multimon=1
resolution_mode=2
colordepth=99
sound=local
cert_ignore=0
disableautoreconnect=0
EOF
    chmod 600 "$prof"
    # Kein Tray-Symbol (sonst laeuft Remmina nach dem Trennen im Hintergrund weiter)
    grep -q '^disable_tray_icon=' "$HOME/.config/remmina/remmina.pref" 2>/dev/null || \
        printf '[remmina_pref]\ndisable_tray_icon=true\nfullscreen_on_auto=true\n' >> "$HOME/.config/remmina/remmina.pref"
    log "Starte Remmina zu $TC_RDP_SERVER"
    remmina -c "$prof" >> "$LOGF" 2>&1
    # Falls Remmina bereits lief, kehrt der Aufruf sofort zurueck -> auf Ende warten
    while pgrep -u "$(id -u)" -x remmina >/dev/null; do sleep 2; done
    log "Remmina beendet"
    return 0
}

run_rdp() {
    "$LIB/displays.sh" >/dev/null 2>&1 || true
    case "$TC_RDP_CLIENT" in
        remmina) rdp_remmina ;;
        *)       rdp_freerdp ;;
    esac
}

# ---------------------------------------------------------------------------
# Hauptablauf
# ---------------------------------------------------------------------------
log "Start (Benutzer $(id -un), Cisco: $(cisco_enabled && echo ja || echo nein))"
[ "$MODE" = "--loop" ] && setup_session
trap hide_wait EXIT

while true; do
    if prepare_connection; then
        (
            # Nur EINE RDP-Sitzung gleichzeitig (Autostart-Schleife und Desktop-Symbol)
            if ! flock -n 9; then
                [ "$MODE" = "--once" ] && zenity --info --width=360 --timeout=8 --title="Firmen-PC" \
                    --text="Die Verbindung zum Firmen-PC läuft bereits." 2>/dev/null
                exit 0
            fi
            run_rdp
        ) 9>"$LOCK"
    else
        [ "$MODE" = "--loop" ] || break
        if cisco_enabled; then sleep 30; else sleep "$RDP_RETRY"; fi
    fi
    [ "$MODE" = "--loop" ] || break
    sleep 3
done
