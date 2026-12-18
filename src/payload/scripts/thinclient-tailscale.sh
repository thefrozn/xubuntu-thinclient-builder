#!/bin/bash
# =============================================================================
#  thinclient-tailscale - Fernzugang ueber Tailscale oder Headscale (Zielsystem, root)
#
#    thinclient-tailscale status         zeigt, ob der Fernzugang an ist, Tailnet-Adresse, Freigabe
#    thinclient-tailscale on | off       Fernzugang einschalten | ausschalten (bleibt nach Neustart)
#    thinclient-tailscale join [datei]   im Tailnet anmelden (Auth-Key aus Datei, Standard
#                                        /etc/thinclient/tailscale-authkey); danach wird der Key geloescht
#    thinclient-tailscale enabled        Code 0, wenn der Fernzugang an ist (fuer systemd ExecCondition)
#    thinclient-tailscale info           Zeilen fuer Report/Uebersicht: TS_STATE, TS_IP, TS_NAME, TS_NODEKEY
#
#  Der Auth-Key wird nur als Datei uebergeben (--auth-key=file:...), nie auf der Kommandozeile und nie in
#  einer Variablen. Vom Tailnet aus kommt nur TCP 22 herein (nftables-Tabelle thinclient_tailscale,
#  Dienst thinclient-tailscale-fw), auch wenn die Regeln im Tailnet mehr erlauben wuerden.
#  Werte in /etc/thinclient/thinclient.conf: TC_TAILSCALE, TC_TAILSCALE_SERVER, TC_TAILSCALE_TAGS.
# =============================================================================
set -uo pipefail
[ -n "${TC_TS_TEST:-}" ] || export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin   # Tests: Attrappen im PATH
export LC_ALL=C.UTF-8
CONF="${TC_TS_CONF:-/etc/thinclient/thinclient.conf}"
BASE="${TC_TS_BASE:-/run/rootfsbase}"
CMDLINE="${TC_TS_CMDLINE:-/proc/cmdline}"
TESTMODE="${TC_TS_TEST:-}"
TS="${TC_TS_BIN:-tailscale}"                     # late.sh: Programm aus dem Zielsystem
SOCK="${TC_TS_SOCKET:-}"                         # late.sh: eigener Socket des voruebergehenden tailscaled
KEYFILE="${TC_TS_KEYFILE:-/etc/thinclient/tailscale-authkey}"
TIMEOUT="${TC_TS_TIMEOUT:-60s}"
STATEDIR="${TC_TS_STATEDIR:-/var/lib/tailscale}"

fail() { echo "FEHLER: $*" >&2; exit 1; }
is_mounted() { if [ -n "$TESTMODE" ]; then [ -d "$BASE" ]; else mountpoint -q "$BASE"; fi; }
remount() {
    if [ -n "$TESTMODE" ]; then echo "remount,$1" >> "$BASE.mounts"; return 0; fi
    mount -o "remount,$1" "$BASE"
}
readonly_active() { grep -qE '(^| )rd\.overlay(=| |$)' "$CMDLINE" 2>/dev/null && is_mounted; }
val() { ( set +u; . "$CONF" 2>/dev/null; eval "printf '%s' \"\${$1:-}\"" ); }
put_value() {
    local f="$1" k="$2" v="$3" tmp
    [ -f "$f" ] || { echo "FEHLER: $f fehlt." >&2; return 1; }
    tmp="$(mktemp "$f.XXXXXX")" || return 1
    { grep -v "^$k=" "$f"; printf '%s=%q\n' "$k" "$v"; } > "$tmp" \
        && chmod 0644 "$tmp" && mv -f "$tmp" "$f" || { rm -f "$tmp"; return 1; }
}
set_flag() {   # set_flag KEY true|false  (im Nur-Lesen-Modus auch auf der echten Platte)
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
log() { if [ -n "$TESTMODE" ]; then echo "LOG: $*" >> "$CONF.log"; else logger -t thinclient-tailscale -- "$*"; fi; }
ts() { if [ -n "$SOCK" ]; then "$TS" --socket="$SOCK" "$@"; else "$TS" "$@"; fi; }
is_on() { [ "$(val TC_TAILSCALE)" = true ]; }
svc() { [ -n "$TESTMODE" ] && { echo "systemctl $*" >> "$CONF.log"; return 0; }; systemctl "$@"; }

# Status als JSON (nur das eigene Geraet) -> einzelne Felder ohne jq
selfjson() { ts status --json --peers=false 2>/dev/null; }
field() {   # field <json> <Name>  -> erster Wert "Name": "..."
    printf '%s' "$1" | tr -d '\n' | grep -o "\"$2\": *\"[^\"]*\"" | head -n1 | sed 's/^[^:]*: *"//; s/"$//'
}
# Erste Zeichenkette in "Name": ["a", ...]
field_first() {
    printf '%s' "$1" | tr -d '\n' | grep -o "\"$2\": *\[[^]]*\]" | head -n1 | grep -o '"[^"]*"' | sed -n '2p' | tr -d '"'
}

info() {
    local j state ip name nk
    if ! command -v "$TS" >/dev/null 2>&1; then echo "TS_STATE=NichtInstalliert"; return 0; fi
    j="$(selfjson)"
    [ -n "$j" ] || { echo "TS_STATE=KeinDienst"; return 0; }
    state="$(field "$j" BackendState)"; [ -n "$state" ] || state=Unbekannt
    ip="$(field_first "$j" TailscaleIPs)"
    name="$(field "$j" DNSName)"; name="${name%.}"
    # Eigener Geraeteschluessel: steht im Abschnitt "Self"
    nk="$(printf '%s' "$j" | tr -d '\n' | sed -n 's/.*"Self": *{[^}]*"PublicKey": *"\(nodekey:[0-9a-f]*\)".*/\1/p' | head -n1)"
    # Nur harmlose Zeichen weitergeben (die Werte kommen vom Koordinationsserver)
    echo "TS_STATE=$(printf '%s' "$state" | tr -cd 'A-Za-z')"
    echo "TS_IP=$(printf '%s' "$ip" | tr -cd '0-9.')"
    echo "TS_NAME=$(printf '%s' "$name" | tr -cd 'A-Za-z0-9.-')"
    echo "TS_NODEKEY=$(printf '%s' "$nk" | tr -cd 'a-z0-9:')"
}
# Ausgabe von info in Variablen uebernehmen (ohne eval)
load_info() {
    local k v
    TS_STATE=Unbekannt; TS_IP=""; TS_NAME=""; TS_NODEKEY=""
    while IFS='=' read -r k v; do
        case "$k" in TS_STATE) TS_STATE="$v" ;; TS_IP) TS_IP="$v" ;; TS_NAME) TS_NAME="$v" ;; TS_NODEKEY) TS_NODEKEY="$v" ;; esac
    done < <(info)
}

state_text() {   # Status in Worten (Report, Uebersicht)
    case "$1" in
        Running)          echo "verbunden" ;;
        NeedsMachineAuth) echo "WARTET AUF FREIGABE im Tailnet (Admin-Konsole: Machines -> Approve)" ;;
        NeedsLogin)       echo "NICHT angemeldet (neuer Auth-Key noetig: sudo thinclient-tailscale join <datei>)" ;;
        Stopped)          echo "angehalten" ;;
        Starting)         echo "verbindet ..." ;;
        NichtInstalliert) echo "Tailscale ist nicht installiert" ;;
        KeinDienst)       echo "Dienst laeuft nicht (aus oder noch nicht gestartet)" ;;
        *)                echo "unbekannt ($1)" ;;
    esac
}

status() {
    if is_on; then echo "Fernzugang    : AN (Tailscale)"; else echo "Fernzugang    : AUS"; fi
    local server tags; server="$(val TC_TAILSCALE_SERVER)"; tags="$(val TC_TAILSCALE_TAGS)"
    echo "Server        : ${server:-tailscale.com}"
    echo "Tags          : ${tags:-tag:thinclient}"
    load_info
    echo "Zustand       : $(state_text "$TS_STATE")"
    [ -n "$TS_IP" ] && echo "Tailnet-IP    : $TS_IP"
    [ -n "$TS_NAME" ] && echo "Tailnet-Name  : $TS_NAME"
    [ -n "$TS_NODEKEY" ] && echo "Geraeteschl.  : $TS_NODEKEY"
    [ -s "$KEYFILE" ] && echo "Auth-Key      : liegt noch auf dem Geraet (Anmeldung steht aus)"
    return 0
}

join() {
    local kf="${1:-$KEYFILE}" server tags host st rc=0
    [ -s "$kf" ] || { echo "Kein Auth-Key gefunden ($kf)." >&2; exit 6; }
    server="$(val TC_TAILSCALE_SERVER)"; tags="$(val TC_TAILSCALE_TAGS)"; tags="${tags:-tag:thinclient}"
    host="${TC_TS_HOSTNAME:-$(hostname 2>/dev/null)}"
    [[ "$tags" =~ ^tag:[a-z0-9-]+(,tag:[a-z0-9-]+)*$ ]] || fail "Tags ungueltig: $tags"
    [ -z "$server" ] || [[ "$server" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._/-]*)?$ ]] || fail "Server ungueltig: $server"
    local args=(up "--auth-key=file:$kf" "--hostname=$host" "--advertise-tags=$tags"
                --accept-routes=false --accept-dns=false --ssh=false --shields-up=false "--timeout=$TIMEOUT")
    [ -n "$server" ] && args+=("--login-server=$server")
    log "Anmeldung im Tailnet (${server:-tailscale.com}, $tags, $host)"
    ts "${args[@]}" || rc=$?
    load_info
    case "$TS_STATE" in
        Running|NeedsMachineAuth)
            # Angemeldet: Key wird nicht mehr gebraucht (die Geraeteidentitaet liegt in /var/lib/tailscale)
            if [ "$kf" = "$KEYFILE" ]; then rm -f "$kf"; fi
            # Nur-Lesen-Modus: Geraeteidentitaet auf die echte Platte, sonst waere sie nach dem Neustart weg
            if readonly_active; then
                if remount rw; then
                    install -d -m 0700 "$BASE/var/lib/tailscale"
                    cp -a "$STATEDIR/." "$BASE/var/lib/tailscale/" || echo "WARNUNG: Tailscale-Zustand nicht auf der Platte gespeichert." >&2
                    [ "$kf" = "$KEYFILE" ] && rm -f "$BASE$KEYFILE"
                    sync; remount ro || echo "WARNUNG: Platte bleibt bis zum Neustart beschreibbar." >&2
                else
                    echo "WARNUNG: Nur-Lesen-Modus - Anmeldung gilt nur bis zum Neustart." >&2
                fi
            fi
            log "Tailnet: $TS_STATE ${TS_IP:-} ${TS_NAME:-}"
            echo "Angemeldet: $(state_text "$TS_STATE")"
            [ -n "$TS_IP" ] && echo "Tailnet-IP: $TS_IP"
            return 0 ;;
        *)
            log "Anmeldung fehlgeschlagen (Code $rc, Zustand $TS_STATE)"
            echo "Anmeldung fehlgeschlagen (Code $rc, Zustand: $(state_text "$TS_STATE"))." >&2
            exit 7 ;;
    esac
}

case "${1:-status}" in
    status)  [ -f "$CONF" ] || fail "$CONF fehlt - ist das ein Thin Client?"; status ;;
    enabled) is_on ;;
    info)    info ;;
    on|off)
        [ -n "$TESTMODE" ] || [ "$(id -u)" = 0 ] || fail "Bitte mit sudo aufrufen."
        if [ "$1" = on ]; then
            command -v "$TS" >/dev/null 2>&1 || fail "Tailscale ist nicht installiert (Fernzugang wurde beim Stick-Bau nicht gewaehlt)."
            set_flag TC_TAILSCALE true
            svc start thinclient-tailscale-fw.service tailscaled.service || fail "tailscaled startet nicht."
            [ -s "$KEYFILE" ] && { ( join ) || echo "Anmeldung klappte noch nicht - der Dienst versucht es weiter." >&2; }
        else
            # Nicht "tailscale down": das bliebe gespeichert. Der Dienst startet nur bei TC_TAILSCALE=true.
            set_flag TC_TAILSCALE false
            svc stop tailscaled.service || true
        fi
        log "Fernzugang $1"; status ;;
    join)
        [ -n "$TESTMODE" ] || [ "$(id -u)" = 0 ] || fail "Bitte mit sudo aufrufen."
        is_on || fail "Fernzugang ist aus (einschalten: sudo thinclient-tailscale on)."
        join "${2:-}" ;;
    *) echo "Aufruf: thinclient-tailscale status | on | off | join [datei] | enabled | info" >&2; exit 2 ;;
esac
