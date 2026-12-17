#!/bin/bash
# =============================================================================
#  thinclient-vnc - Fernwartung: Bildschirm des Thin Clients per VNC (Zielsystem, root)
#
#    thinclient-vnc status              zeigt, ob Fernwartung erlaubt ist und ob zugestimmt werden muss
#    thinclient-vnc on | off            Fernwartung erlauben (Standard) | verbieten
#    thinclient-vnc consent on | off    Benutzer muss jedes Mal zustimmen (Standard) | nicht
#    thinclient-vnc session [port]      fuer die Uebersicht (Knopf "Bildschirm"): fragt den Benutzer
#                                       (falls eingestellt), startet den VNC-Server NUR auf 127.0.0.1
#                                       und beendet ihn mit Enter oder wenn die Verbindung endet.
#
#  Der VNC-Server (TigerVNC X0tigervnc, Paket tigervnc-scraping-server) lauscht nur auf 127.0.0.1;
#  erreichbar ist er nur ueber den SSH-Tunnel von admin. Er laeuft als "user" (zeigt dessen Bildschirm)
#  und ohne VNC-Passwort: Jeder Prozess auf dem Geraet koennte sich waehrend der Sitzung verbinden -
#  auf dem Geraet gibt es aber nur "user" (dessen Bildschirm es ist) und admin.
#  Waehrend der Sitzung zeigt der Thin Client einen Hinweis. Werte in /etc/thinclient/thinclient.conf
#  (TC_VNC, TC_VNC_CONSENT; fehlen sie, gilt beides als "an"). Im Nur-Lesen-Modus wird zusaetzlich
#  die echte Platte geaendert (wie thinclient-rdp).
# =============================================================================
set -uo pipefail
[ -n "${TC_VNC_TEST:-}" ] || export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin   # Tests: Attrappen im PATH
export LC_ALL=C.UTF-8
CONF="${TC_VNC_CONF:-/etc/thinclient/thinclient.conf}"
BASE="${TC_VNC_BASE:-/run/rootfsbase}"
CMDLINE="${TC_VNC_CMDLINE:-/proc/cmdline}"
TESTMODE="${TC_VNC_TEST:-}"                      # Tests: kein root, kein runuser
VUSER=user
VHOME="${TC_VNC_HOME:-/home/user}"
SERVER="${TC_VNC_SERVER:-X0tigervnc}"
WAIT="${TC_VNC_WAIT:-60}"                        # Sekunden fuer die Zustimmung
# Session-Bus von user (fuer die Meldung "Fernwartung aktiv")
VBUS="${TC_VNC_BUS:-unix:path=/run/user/$(id -u "$VUSER" 2>/dev/null)/bus}"

fail() { echo "FEHLER: $*" >&2; exit 1; }
is_mounted() { if [ -n "$TESTMODE" ]; then [ -d "$BASE" ]; else mountpoint -q "$BASE"; fi; }
remount() {
    if [ -n "$TESTMODE" ]; then echo "remount,$1" >> "$BASE.mounts"; return 0; fi
    mount -o "remount,$1" "$BASE"
}
readonly_active() { grep -qE '(^| )rd\.overlay(=| |$)' "$CMDLINE" 2>/dev/null && is_mounted; }
val() { ( set +u; . "$CONF" 2>/dev/null; eval "printf '%s' \"\${$1:-}\"" ); }
flag() { [ "$(val "$1")" != false ]; }            # fehlt -> an
put_value() {
    local f="$1" k="$2" v="$3" tmp
    [ -f "$f" ] || { echo "FEHLER: $f fehlt." >&2; return 1; }
    tmp="$(mktemp "$f.XXXXXX")" || return 1
    { grep -v "^$k=" "$f"; printf '%s=%q\n' "$k" "$v"; } > "$tmp" \
        && chmod 0644 "$tmp" && mv -f "$tmp" "$f" || { rm -f "$tmp"; return 1; }
}
set_flag() {   # set_flag KEY true|false
    put_value "$CONF" "$1" "$2" || fail "$CONF konnte nicht geschrieben werden."
    if readonly_active; then
        local rc
        remount rw || fail "Platte konnte nicht beschreibbar gemacht werden (Aenderung gilt nur bis zum Neustart)."
        put_value "$BASE$CONF" "$1" "$2"; rc=$?
        sync
        remount ro || echo "WARNUNG: Platte bleibt bis zum Neustart beschreibbar." >&2
        [ "$rc" = 0 ] || fail "Auf der Platte nicht gespeichert - gilt nur bis zum Neustart."
        echo "Nur-Lesen-Modus ist an: Aenderung auch auf der Platte gespeichert, sie bleibt nach dem Neustart."
    fi
}
# Als "user" auf dessen Bildschirm ausfuehren
as_user() {
    if [ -n "$TESTMODE" ]; then env DISPLAY=:0 XAUTHORITY="$VHOME/.Xauthority" DBUS_SESSION_BUS_ADDRESS="$VBUS" "$@"
    else runuser -u "$VUSER" -- env DISPLAY=:0 XAUTHORITY="$VHOME/.Xauthority" DBUS_SESSION_BUS_ADDRESS="$VBUS" "$@"; fi
}
# Fuer Hintergrundprozesse (... &): exec, damit $! der Prozess selbst ist und kill ihn trifft
as_user_exec() {
    if [ -n "$TESTMODE" ]; then exec env DISPLAY=:0 XAUTHORITY="$VHOME/.Xauthority" "$@"
    else exec runuser -u "$VUSER" -- env DISPLAY=:0 XAUTHORITY="$VHOME/.Xauthority" "$@"; fi
}
# Anzahl verbundener Viewer (ueber den Tunnel kommen sie von 127.0.0.1); Tests: Zahl aus Datei
clients() {
    if [ -n "$TESTMODE" ]; then cat "${TC_VNC_CLIENTS:-/dev/null}" 2>/dev/null || echo 0; return; fi
    ss -Htn state established "( sport = :$1 )" 2>/dev/null | wc -l
}
log() { if [ -n "$TESTMODE" ]; then echo "LOG: $*" >> "$CONF.log"; else logger -t thinclient-vnc -- "$*"; fi; }

status() {
    if flag TC_VNC; then echo "Fernwartung   : erlaubt (Bildschirm per VNC, nur ueber SSH)"; else echo "Fernwartung   : AUS"; fi
    if flag TC_VNC_CONSENT; then echo "Zustimmung    : Benutzer muss jedes Mal zustimmen"; else echo "Zustimmung    : NICHT noetig - der Bildschirm kann ohne Rueckfrage angesehen werden"; fi
    if command -v "$SERVER" >/dev/null 2>&1; then echo "VNC-Server    : installiert"; else echo "VNC-Server    : FEHLT (Paket tigervnc-scraping-server)"; fi
}

session() {
    local port="${1:-5900}" rc spid nid i n seen=0 had=0 gone=0
    [[ "$port" =~ ^[0-9]{4,5}$ ]] || fail "Port ungueltig: $port"
    flag TC_VNC || { echo "Fernwartung ist auf diesem Geraet ausgeschaltet (einschalten: sudo thinclient-vnc on)." >&2; exit 4; }
    command -v "$SERVER" >/dev/null 2>&1 || { echo "VNC-Server fehlt (Geraet vor v0.4.3 installiert). Installieren: sudo apt-get install tigervnc-scraping-server" >&2; exit 5; }
    [ -s "$VHOME/.Xauthority" ] || fail "Keine Bildschirmsitzung von $VUSER gefunden ($VHOME/.Xauthority fehlt)."
    as_user xset q >/dev/null 2>&1 || fail "Bildschirm von $VUSER nicht erreichbar (ist der Thin Client angemeldet?)."
    if flag TC_VNC_CONSENT; then
        echo "Warte auf Zustimmung am Thin Client (bis $WAIT Sekunden) ..."
        as_user zenity --question --title="Fernwartung" --width=440 --timeout="$WAIT" \
            --ok-label="Erlauben" --cancel-label="Ablehnen" \
            --text="Der Administrator möchte Ihren Bildschirm sehen und bedienen.\n\nErlauben?" 2>/dev/null
        rc=$?
        case "$rc" in
            0) log "Zustimmung erteilt"; echo "Zugestimmt." ;;
            5) log "keine Antwort auf die Rueckfrage"; echo "Keine Antwort am Thin Client - abgebrochen." >&2; exit 3 ;;
            *) log "Zustimmung abgelehnt"; echo "Am Thin Client abgelehnt." >&2; exit 3 ;;
        esac
    fi
    if command -v ss >/dev/null 2>&1 && [ -n "$(ss -Hltn "sport = :$port" 2>/dev/null)" ]; then fail "Port $port ist schon belegt."; fi
    as_user_exec "$SERVER" -display :0 -localhost -interface 127.0.0.1 -rfbport "$port" -SecurityTypes None \
        -AlwaysShared -MaxDisconnectionTime 60 -AcceptSetDesktopSize=0 >/dev/null 2>&1 &   # Viewer darf die Aufloesung nicht aendern
    spid=$!
    # Dauerhafte Meldung (kritisch = laeuft nicht ab), auch ueber Vollbild-RDP sichtbar (am Geraet geprueft).
    # zenity --notification taugt nicht: endet sofort und zeigt ohne Session-Bus nichts.
    nid="$(as_user notify-send -p -u critical -i dialog-warning -a Fernwartung "Fernwartung aktiv" \
        "Der Administrator sieht und bedient gerade Ihren Bildschirm." 2>/dev/null | tr -dc 0-9)"
    [ -n "$nid" ] || nid=0
    # Werte jetzt einsetzen: beim Beenden gibt es die lokalen Variablen nicht mehr (set -u)
    trap "kill $spid 2>/dev/null; pkill -u $VUSER -f '$SERVER -display :0 -localhost -interface 127.0.0.1 -rfbport $port ' 2>/dev/null; [ $nid = 0 ] || as_user gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.CloseNotification $nid >/dev/null 2>&1; log 'Fernwartung beendet'; echo 'Fernwartung beendet.'" EXIT
    log "Fernwartung gestartet (127.0.0.1:$port)"
    for (( i = 0; i < 20; i++ )); do
        if [ -n "$TESTMODE" ] || { command -v ss >/dev/null 2>&1 && [ -n "$(ss -Hltn "sport = :$port" 2>/dev/null)" ]; }; then break; fi
        kill -0 "$spid" 2>/dev/null || fail "VNC-Server startete nicht."
        sleep 0.5
    done
    echo "VNC-BEREIT 127.0.0.1:$port"
    echo "Der Bildschirm wird uebertragen. Enter beendet die Fernwartung (sie endet auch, wenn der Viewer geschlossen wird)."
    # Ende: Enter, Server weg, oder Viewer geschlossen (Verbindung war mind. 2 Pruefungen da, ist 3 Pruefungen weg;
    # kurze Pruefverbindungen der Uebersicht zaehlen so nicht)
    while kill -0 "$spid" 2>/dev/null; do
        if read -r -t 2 _; then break; fi
        n="$(clients "$port" | tr -dc 0-9)"
        if [ "${n:-0}" -gt 0 ]; then seen=$((seen + 1)); gone=0; [ "$seen" -ge 2 ] && had=1
        else seen=0; [ "$had" = 1 ] && gone=$((gone + 1)); fi
        if [ "$gone" -ge 3 ]; then echo "Viewer geschlossen."; break; fi
    done
}

case "${1:-status}" in
    status) [ -f "$CONF" ] || fail "$CONF fehlt - ist das ein Thin Client?"; status ;;
    on|off)
        [ -n "$TESTMODE" ] || [ "$(id -u)" = 0 ] || fail "Bitte mit sudo aufrufen."
        set_flag TC_VNC "$([ "$1" = on ] && echo true || echo false)"
        log "Fernwartung $1"; status ;;
    consent)
        [ -n "$TESTMODE" ] || [ "$(id -u)" = 0 ] || fail "Bitte mit sudo aufrufen."
        case "${2:-}" in on) v=true ;; off) v=false ;; *) echo "Aufruf: thinclient-vnc consent on|off" >&2; exit 2 ;; esac
        set_flag TC_VNC_CONSENT "$v"
        log "Zustimmung $2"; status ;;
    session)
        [ -n "$TESTMODE" ] || [ "$(id -u)" = 0 ] || fail "Bitte mit sudo aufrufen."
        session "${2:-5900}" ;;
    *) echo "Aufruf: thinclient-vnc status | on | off | consent on|off | session [port]" >&2; exit 2 ;;
esac
