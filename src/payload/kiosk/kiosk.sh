#!/bin/bash
# =============================================================================
#  kiosk.sh - Kiosk-Ablauf in der Benutzersitzung (Zielsystem)
#
#    kiosk.sh --loop   Autostart (nur Benutzer "user"): endlos VPN -> RDP -> VPN -> RDP ...
#    kiosk.sh --once   Desktop-Verknuepfung "Firmen-PC": einmal VPN pruefen und RDP starten
#
#  Ablauf: Cisco Secure Client (vpnui) starten -> warten bis "vpn state" = Connected ->
#          RDP-Client (FreeRDP oder Remmina) im Vollbild ueber alle Monitore ->
#          nach Abmeldung/Abbruch von vorn (nur --loop).
# =============================================================================
set -u
MODE="${1:---once}"
LIB=/usr/local/lib/thinclient
# shellcheck disable=SC1091
. /etc/thinclient/thinclient.conf

CISCO=/opt/cisco/secureclient
VPN="$CISCO/bin/vpn"
VPNUI="$CISCO/bin/vpnui"
LOGF="$HOME/.cache/thinclient-kiosk.log"
LOCK="${XDG_RUNTIME_DIR:-/tmp}/thinclient-rdp.lock"
mkdir -p "$HOME/.cache"

log() { echo "$(date '+%F %T') [$MODE] $*" >> "$LOGF"; }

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

    # Cisco: VPN-Adresse vorbelegen und automatisch verbinden lassen.
    # Der genaue Ort der Benutzer-Praeferenzen ist fuer Secure Client 5 unter Linux nicht
    # offiziell dokumentiert -> beide bekannten Orte schreiben (siehe docs/RECHERCHE.md).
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
# RDP
# ---------------------------------------------------------------------------
rdp_freerdp() {
    local creds u p rc start
    creds="$(zenity --forms --title="Firmen-PC" --width=420 \
        --text="Anmeldung an ${TC_RDP_SERVER}${TC_RDP_DOMAIN:+ (Domäne ${TC_RDP_DOMAIN})}" \
        --add-entry="Benutzername" --add-password="Passwort" \
        --separator=$'\x1f' --ok-label="Verbinden" --cancel-label="Abbrechen" 2>/dev/null)" \
        || { log "Anmeldung abgebrochen"; return 2; }
    u="${creds%%$'\x1f'*}"; p="${creds#*$'\x1f'}"
    [ -n "$u" ] || return 2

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
log "Start (Benutzer $(id -un))"
[ "$MODE" = "--loop" ] && setup_session

while true; do
    if ensure_vpn; then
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
        sleep 30
    fi
    [ "$MODE" = "--loop" ] || break
    sleep 3
done
