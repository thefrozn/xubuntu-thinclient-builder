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
        else new="Netzwerk steht. Warte auf $(conn_name) ($(rdp_host), Port $(rdp_port)) ..."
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
# RDP-Anmeldung (TC_RDP_LOGIN, beim Stick-Bau gewaehlt):
#   manual    Benutzername und Passwort eingeben (Standard fuer alte Installationen)
#   remember  letzten erfolgreichen Benutzernamen merken -> nur Passwort eingeben
#   fixed     Benutzername fest (TC_RDP_USER) -> nur Passwort eingeben
#   auto      Benutzername fest, Passwort gespeichert (RDP_PWFILE) -> ohne Dialog verbinden
RDP_PWFILE="${TC_KIOSK_PWFILE:-/etc/thinclient/rdp-autologin}"
LAST_USER="$HOME/.config/thinclient/rdp-benutzer"
AUTO_OFF="${XDG_RUNTIME_DIR:-/tmp}/thinclient-auto-aus"       # nach Fehlschlag: bis Neustart kein Auto
AUTO_PAUSE="${XDG_RUNTIME_DIR:-/tmp}/thinclient-auto-pause"   # nach Abmelden: erst auf Klick wieder
OTHER_USER="Anderer Benutzer"

# ---------------------------------------------------------------------------
# Mehrere Verbindungen (ab v0.4.1): Verbindung 1 = TC_RDP_*, weitere = TC_RDP<n>_* (n = 2..TC_RDP_COUNT).
# Vor jeder Anmeldung waehlt der Benutzer aus einer Liste (nur bei mehr als einer Verbindung).
# Je Verbindung eigene Passwortdatei (rdp-autologin, rdp-autologin-2, ...), eigener gemerkter
# Benutzer und eigene Sperre der automatischen Anmeldung. TC_RDP_CLIENT gilt fuer alle.
# ---------------------------------------------------------------------------
CONN_KEYS="NAME SERVER DOMAIN LOGIN USER CERT_IGNORE"
RDP_COUNT="${TC_RDP_COUNT:-1}"
case "$RDP_COUNT" in [1-9]) ;; *) RDP_COUNT=1 ;; esac
PWFILE_BASE="$RDP_PWFILE"; LAST_USER_BASE="$LAST_USER"; AUTO_OFF_BASE="$AUTO_OFF"; AUTO_PAUSE_BASE="$AUTO_PAUSE"
for k in $CONN_KEYS; do v="TC_RDP_$k"; printf -v "TC_RDP1_$k" '%s' "${!v:-}"; done
CONN=1

conn_value() { local v="TC_RDP${1}_$2"; printf '%s' "${!v:-}"; }
conn_label() {
    local n; n="$(conn_value "$1" NAME)"
    if [ -n "$n" ]; then printf '%s' "$n"; elif [ "$1" = 1 ]; then printf 'Firmen-PC'; else printf 'Verbindung %s' "$1"; fi
}
conn_name() { conn_label "$CONN"; }

# Verbindung n laden: TC_RDP_* und die Dateien der Verbindung setzen
use_connection() {
    local n="$1" k v sfx=""
    [ "$n" = 1 ] || sfx="-$n"
    for k in $CONN_KEYS; do v="TC_RDP${n}_$k"; printf -v "TC_RDP_$k" '%s' "${!v:-}"; done
    RDP_PWFILE="$PWFILE_BASE$sfx"; LAST_USER="$LAST_USER_BASE$sfx"
    AUTO_OFF="$AUTO_OFF_BASE$sfx"; AUTO_PAUSE="$AUTO_PAUSE_BASE$sfx"
    CONN="$n"
}

# Liste "Mit welchem PC verbinden?" -> use_connection. Rueckgabe 1 = abgebrochen/nichts gewaehlt.
choose_connection() {
    local rows=() n sel
    if [ "$RDP_COUNT" -le 1 ]; then use_connection 1; return 0; fi
    for (( n = 1; n <= RDP_COUNT; n++ )); do
        [ -n "$(conn_value "$n" SERVER)" ] || continue
        rows+=("$n" "$(conn_label "$n")" "$(conn_value "$n" SERVER)")
    done
    sel="$(zenity --list --title="Verbindung wählen" --text="Mit welchem PC verbinden?" \
        --width=520 --height=$(( 190 + 34 * RDP_COUNT )) --ok-label="Verbinden" --cancel-label="Abbrechen" \
        --column="Nr." --column="Name" --column="Server" --hide-column=1 --print-column=1 \
        "${rows[@]}" 2>/dev/null)" || return 1
    sel="${sel%%|*}"
    case "$sel" in [1-9]) [ "$sel" -le "$RDP_COUNT" ] || return 1 ;; *) return 1 ;; esac
    use_connection "$sel"
    log "Verbindung $sel gewaehlt: $(conn_name) ($TC_RDP_SERVER)"
    return 0
}

rdp_login_mode() {
    case "${TC_RDP_LOGIN:-manual}" in remember|fixed|auto) echo "$TC_RDP_LOGIN" ;; *) echo manual ;; esac
}

# Vorbelegter Benutzer (fest oder gemerkt), sonst leer
known_user() {
    case "$(rdp_login_mode)" in
        fixed|auto) printf '%s' "${TC_RDP_USER:-}" ;;
        remember)   [ -f "$LAST_USER" ] && head -n1 "$LAST_USER" ;;
    esac
}

# Zugangsdaten ermitteln -> U, P, AUTO (1 = gespeichertes Passwort). Rueckgabe 2 = abgebrochen.
get_credentials() {
    local ku out rc
    U=""; P=""; AUTO=0
    if [ "$(rdp_login_mode)" = auto ] && [ -n "${TC_RDP_USER:-}" ] && [ ! -e "$AUTO_OFF" ]; then
        if [ -r "$RDP_PWFILE" ] && P="$(base64 -d "$RDP_PWFILE" 2>/dev/null)" && [ -n "$P" ]; then
            if [ -e "$AUTO_PAUSE" ] && [ "$RDP_COUNT" -le 1 ]; then
                # Nach dem Abmelden nicht sofort wieder verbinden, sonst kommt man nie heraus
                zenity --question --width=380 --title="$(conn_name): $(rdp_host)" \
                    --text="Die Verbindung zum Firmen-PC wurde beendet." \
                    --ok-label="Verbinden" --cancel-label="Abbrechen" 2>/dev/null || { P=""; return 2; }
                rm -f "$AUTO_PAUSE"
            fi
            U="$TC_RDP_USER"; AUTO=1; return 0
        fi
        P=""
        log "Automatische Anmeldung: Passwortdatei fehlt oder ist leer -> Anmeldedialog"
    fi
    ku="$(known_user)"
    if [ -n "$ku" ]; then
        # Nur Passwort; zenity kann kein Feld vorbelegen (4.2.1, password.c), daher Benutzer im Titel.
        # --extra-button gibt seine Beschriftung aus (Exit 1, wie Abbrechen).
        out="$(zenity --password --title="$(conn_name): $(rdp_host) – Anmelden als $ku" \
            --ok-label="Verbinden" --cancel-label="Abbrechen" --extra-button="$OTHER_USER" 2>/dev/null)"; rc=$?
        if [ "$rc" -eq 0 ]; then
            # Leeres Passwort nicht schicken: Jeder Fehlversuch zaehlt in Windows zur Kontosperre
            # (VM-Test 2026-12-10: Klick auf "Verbinden" ohne Eingabe -> Ereignis 4625)
            [ -n "$out" ] || { log "Kein Passwort eingegeben - keine Verbindung"; return 2; }
            U="$ku"; P="$out"; return 0
        fi
        [ "$out" = "$OTHER_USER" ] || return 2
    fi
    # zenity --password --username statt --forms: Nur hier schickt Enter im Passwortfeld den Dialog
    # ab (zenity 4.2.1: gtk_entry_set_activates_default, password.c; --forms kennt das nicht).
    # Ausgabe "benutzer|passwort" -> am ERSTEN "|" trennen (Windows-Benutzernamen enthalten kein "|",
    # das Passwort darf es enthalten). Text im Dialog ist fest; der Server steht im Titel.
    out="$(zenity --password --username --title="$(conn_name): $(rdp_host)" \
        --ok-label="Verbinden" --cancel-label="Abbrechen" 2>/dev/null)" || return 2
    U="${out%%|*}"; P="${out#*|}"
    [ -n "$U" ] || return 2
    [ -n "$P" ] || { log "Kein Passwort eingegeben - keine Verbindung"; return 2; }
    return 0
}

# Gespeichertes Server-Zertifikat von FreeRDP 3 (/cert:tofu): ~/.config/freerdp/server/<host>_<port>.pem,
# Name klein, ":" -> ".", "/" und "\" -> "_" (FreeRDP 3.33.1 certificate_data.c, certificate_store.c)
# Zertifikat pruefen (tofu: beim ersten Verbinden merken, Aenderung -> cert_changed) oder - nur wenn
# beim Stick-Bau bzw. mit "sudo thinclient-rdpcert ignore" gewaehlt - gar nicht pruefen (ignore).
cert_ignored() { [ "${TC_RDP_CERT_IGNORE:-false}" = true ]; }
cert_mode() { if cert_ignored; then echo ignore; else echo tofu; fi; }

cert_file() {
    local h
    h="$(rdp_host | tr '[:upper:]' '[:lower:]' | tr ':/\\' '.__')"
    echo "${XDG_CONFIG_HOME:-$HOME/.config}/freerdp/server/${h}_$(rdp_port).pem"
}

# Server-Zertifikat hat sich geaendert. Windows erneuert sein selbst ausgestelltes RDP-Zertifikat
# regelmaessig; es kann aber auch ein Angriff sein -> der Benutzer entscheidet, nicht der Kiosk.
# Ohne das schlug jede Verbindung fehl und die Meldung sprach von Passwort (Pruefung 2026-12-13).
cert_changed() {
    log "Server-Zertifikat von $(rdp_host):$(rdp_port) hat sich geaendert"
    if zenity --question --width=480 --title="$(conn_name): $(rdp_host)" \
        --text="Das Sicherheitszertifikat des Firmen-PCs hat sich geändert.\n\nDas ist normal, wenn Windows es erneuert hat. Es kann aber auch bedeuten,\ndass sich ein anderes Gerät als Firmen-PC ausgibt.\n\nIm Zweifel zuerst die IT fragen." \
        --ok-label="Neues Zertifikat annehmen" --cancel-label="Abbrechen" 2>/dev/null; then
        rm -f "$(cert_file)"
        log "Neues Zertifikat angenommen (altes geloescht) - verbinde erneut"
    else
        log "Neues Zertifikat abgelehnt"
        # Automatische Anmeldung nicht sofort wiederholen (sonst kaeme die Frage endlos)
        [ "$AUTO" = 1 ] && touch "$AUTO_PAUSE"
    fi
}

rdp_freerdp() {
    local u p rc start
    get_credentials || { P=""; log "Anmeldung abgebrochen"; return 2; }
    u="$U"; p="$P"; P=""
    # Server kurz vor dem Start noch einmal pruefen. Ohne das haengt xfreerdp3 bei einem
    # ausgefallenen Server bis zu ~1 min ohne jede Rueckmeldung (Test 2026-12-09).
    if ! rdp_reachable; then
        unset p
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

    local args=("/v:${TC_RDP_SERVER}" "/u:${u}" "/p:${p}" "/f" "/multimon" "/cert:$(cert_mode)" "+clipboard" "/sound")
    # Domaene nur setzen, wenn der Benutzer sie nicht selbst angegeben hat (DOM\user oder user@dom)
    if [ -n "${TC_RDP_DOMAIN:-}" ] && [[ "$u" != *\\* ]] && [[ "$u" != *@* ]]; then
        args+=("/d:${TC_RDP_DOMAIN}")
    fi
    log "Starte xfreerdp3 zu $TC_RDP_SERVER als $u$([ "$AUTO" = 1 ] && echo ' (automatische Anmeldung)')"
    start=$(date +%s)
    # Argumente ueber Dateideskriptor 3 (ein Argument pro Zeile, Pipe) -> Passwort nicht in der
    # Prozessliste sichtbar. NICHT ueber stdin: FreeRDP schliesst den gelesenen Strom (fclose in
    # args_from_fp, cmdline.c 3.33.1); die Rueckfrage bei GEAENDERTEM Zertifikat wartete dann auf
    # einen fremden Deskriptor und hing endlos (VM-Test 2026-12-14). stdin = /dev/null: die Rueckfrage
    # liest sofort EOF und lehnt ab (client_cli_accept_certificate). Das erkennen wir unten.
    local out="${XDG_RUNTIME_DIR:-/tmp}/thinclient-rdp.out"
    xfreerdp3 /args-from:fd:3 3< <(printf '%s\n' "${args[@]}") < /dev/null > "$out" 2>&1
    rc=$?
    unset p args
    cat "$out" >> "$LOGF"
    log "xfreerdp3 beendet (Code $rc)"
    if grep -q 'Certificate for .* has changed' "$out" 2>/dev/null; then
        rm -f "$out"
        cert_changed
        return 0
    fi
    rm -f "$out"
    if [ "$rc" -ne 0 ] && [ $(( $(date +%s) - start )) -lt 20 ]; then
        if [ "$AUTO" = 1 ]; then
            # Nicht wiederholen: ein falsches gespeichertes Passwort koennte das Konto sperren
            touch "$AUTO_OFF"
            log "Automatische Anmeldung fehlgeschlagen (Code $rc) -> bis zum Neustart Anmeldedialog"
            zenity --error --width=460 --timeout=20 --title="Firmen-PC" \
                --text="Automatische Anmeldung fehlgeschlagen (Code $rc).\nWurde das Windows-Passwort geändert?\n\nBitte selbst anmelden und der IT Bescheid geben." 2>/dev/null
        else
            zenity --error --width=420 --timeout=10 --title="Firmen-PC" \
                --text="Verbindung fehlgeschlagen (Code $rc).\nBenutzername/Passwort prüfen." 2>/dev/null
        fi
        return 0
    fi
    # Erfolgreich angemeldet
    if [ "$(rdp_login_mode)" = remember ]; then
        mkdir -p "$(dirname "$LAST_USER")" && printf '%s\n' "$u" > "$LAST_USER" && chmod 600 "$LAST_USER"
    fi
    persist_if_readonly
    [ "$AUTO" = 1 ] && touch "$AUTO_PAUSE"
    return 0
}

# Nur-Lesen-Modus: Gemerkten Benutzernamen und angenommenes Server-Zertifikat auf die Platte
# uebernehmen, sonst sind beide nach jedem Neustart weg (Pruefung 2026-12-13). Das erledigt
# thinclient-persist (root, ohne Argumente, per sudoers nur fuer "user" freigegeben).
persist_if_readonly() {
    grep -qE '(^| )rd\.overlay(=| |$)' "${TC_KIOSK_CMDLINE:-/proc/cmdline}" 2>/dev/null || return 0
    if sudo -n /usr/local/sbin/thinclient-persist >> "$LOGF" 2>&1; then
        log "Nur-Lesen-Modus: Benutzername/Zertifikat dauerhaft gespeichert"
    else
        log "Nur-Lesen-Modus: dauerhaftes Speichern fehlgeschlagen"
    fi
}

rdp_remmina() {
    local prof="$HOME/.local/share/remmina/firmen-pc.remmina"
    mkdir -p "$(dirname "$prof")" "$HOME/.config/remmina"
    # Passwort leer -> Remmina fragt selbst danach. Benutzer nur bei "fest" vorbelegt
    # (Merken und automatische Anmeldung gibt es nur mit FreeRDP).
    local ruser="" rdom="${TC_RDP_DOMAIN:-}"
    [ "$(rdp_login_mode)" = fixed ] && ruser="${TC_RDP_USER:-}"
    # "FIRMA\max" (so schlaegt es das Stick-Fenster vor) in Domaene und Benutzer teilen, wie bei FreeRDP
    # gilt dann die Domaene des Benutzers. Ein Backslash im .remmina-Profil (GLib-Schluesseldatei)
    # waere sonst eine ungueltige Escape-Sequenz und der Benutzer fehlte (Pruefung 2026-12-13).
    if [[ "$ruser" == *\\* ]]; then rdom="${ruser%%\\*}"; ruser="${ruser#*\\}"; fi
    ruser="${ruser//\\/\\\\}"; rdom="${rdom//\\/\\\\}"
    cat > "$prof" <<EOF
[remmina]
name=Firmen-PC
group=
protocol=RDP
server=${TC_RDP_SERVER}
domain=${rdom}
username=${ruser}
password=
viewmode=4
multimon=1
resolution_mode=2
colordepth=99
sound=local
cert_ignore=$(if cert_ignored; then echo 1; else echo 0; fi)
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
log "Start (Benutzer $(id -un), Verbindungen: $RDP_COUNT, Cisco: $(cisco_enabled && echo ja || echo nein), Zertifikat: $(cert_ignored && echo 'NICHT geprueft' || echo geprueft))"
[ "$MODE" = "--loop" ] && setup_session
trap hide_wait EXIT

while true; do
    if ! choose_connection; then
        log "Verbindungsauswahl abgebrochen"
        [ "$MODE" = "--loop" ] || break
        sleep 2; continue
    fi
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
