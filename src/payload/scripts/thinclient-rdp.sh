#!/bin/bash
# =============================================================================
#  thinclient-rdp - RDP-Einstellungen des Thin Clients aendern (Zielsystem, root)
#
#    thinclient-rdp list                         alle Verbindungen (Nummer, Name, Server)
#    thinclient-rdp [-n N] status                zeigt die Einstellungen von Verbindung N (Standard 1)
#    thinclient-rdp [-n N] set server <host[:port]>   RDP-Server
#    thinclient-rdp [-n N] set name <text|->     Name in der Auswahlliste ("-" = Standardname)
#    thinclient-rdp [-n N] set domain <DOMAENE|->     Windows-Domaene ("-" = keine)
#    thinclient-rdp [-n N] set login manual|remember|fixed|auto
#                                                eingeben | Benutzername merken | fest | automatisch
#    thinclient-rdp [-n N] set user <benutzer|->      Benutzername fuer fixed/auto ("-" = leer)
#    thinclient-rdp [-n N] set cert check|ignore      Server-Zertifikat pruefen (Standard) | NICHT pruefen
#    thinclient-rdp set client freerdp|remmina   RDP-Programm (gilt fuer alle Verbindungen)
#    thinclient-rdp [-n N] password              Windows-Passwort fuer die automatische Anmeldung
#                                                speichern (zweimal eingeben, nicht sichtbar)
#    thinclient-rdp [-n N] password-remove       gespeichertes Passwort loeschen
#    thinclient-rdp add <host[:port]> [name]     neue Verbindung (am Ende der Liste)
#    thinclient-rdp -n N remove                  Verbindung N loeschen (die folgenden ruecken auf)
#
#  Werte: /etc/thinclient/thinclient.conf (gelesen vom Kiosk). Verbindung 1 = TC_RDP_*, weitere
#  TC_RDP<n>_*, Anzahl TC_RDP_COUNT (ab v0.4.1, hoechstens 9). Passwort je Verbindung Base64 in
#  /etc/thinclient/rdp-autologin bzw. rdp-autologin-<n> (0640 root:user) - UNSICHER, siehe SICHERHEIT.md.
#  remove/add verschieben bzw. loeschen auch den gemerkten Benutzer (~user/.config/thinclient/rdp-benutzer[-n]).
#  Im Nur-Lesen-Modus wird zusaetzlich die echte Platte (/run/rootfsbase) geaendert, wie bei
#  thinclient-rdpcert - die Aenderung bleibt also nach dem Neustart erhalten.
#  Wirksam ab der naechsten Kiosk-Sitzung (Neustart oder user ab- und wieder anmelden).
#  Kein "set -x": das Passwort darf in keinem Trace stehen.
# =============================================================================
set -uo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C.UTF-8
CONF="${TC_RDP_CONF:-/etc/thinclient/thinclient.conf}"
PWBASE="${TC_RDP_PWFILE:-/etc/thinclient/rdp-autologin}"
UBASE="${TC_RDP_USERFILE:-/home/user/.config/thinclient/rdp-benutzer}"   # gemerkter Benutzer (Kiosk)
BASE="${TC_RDP_BASE:-/run/rootfsbase}"          # hier liegt im Nur-Lesen-Modus die echte Platte
CMDLINE="${TC_RDP_CMDLINE:-/proc/cmdline}"
TESTMODE="${TC_RDP_TEST:-}"                      # Tests: kein root, kein chown
MAXCONN=9
KEYS="NAME SERVER DOMAIN LOGIN USER CERT_IGNORE"

fail() { echo "FEHLER: $*" >&2; exit 1; }
is_mounted() { if [ -n "$TESTMODE" ]; then [ -d "$BASE" ]; else mountpoint -q "$BASE"; fi; }
remount() {   # $1 = rw|ro (Tests: nur protokollieren)
    if [ -n "$TESTMODE" ]; then echo "remount,$1" >> "$BASE.mounts"; return 0; fi
    mount -o "remount,$1" "$BASE"
}
readonly_active() { grep -qE '(^| )rd\.overlay(=| |$)' "$CMDLINE" 2>/dev/null && is_mounted; }
valf() { ( set +u; . "$1" 2>/dev/null; eval "printf '%s' \"\${$2:-}\"" ); }   # valf <datei> <KEY>
val() { valf "$CONF" "$1"; }

# Schluessel und Dateien von Verbindung n
key() { if [ "$1" = 1 ]; then printf 'TC_RDP_%s' "$2"; else printf 'TC_RDP%s_%s' "$1" "$2"; fi; }
pwfile() { if [ "$1" = 1 ]; then printf '%s' "$PWBASE"; else printf '%s-%s' "$PWBASE" "$1"; fi; }
ufile() { if [ "$1" = 1 ]; then printf '%s' "$UBASE"; else printf '%s-%s' "$UBASE" "$1"; fi; }
# Datei von Verbindung m+1 nach m schieben (fehlt sie, auch die von m loeschen): $1 Praefix, $2 Funktion, $3 m
shift_file() {
    local from to; from="$1$($2 $(($3 + 1)))"; to="$1$($2 "$3")"
    if [ -e "$from" ]; then mv -f "$from" "$to"; else rm -f "$to"; fi
}
count_in() { local c; c="$(valf "$1" TC_RDP_COUNT)"; case "$c" in [1-9]) echo "$c" ;; *) echo 1 ;; esac; }
count() { count_in "$CONF"; }
cval() { val "$(key "$N" "$1")"; }
conn_label() {   # $1 = n
    local n; n="$(val "$(key "$1" NAME)")"
    if [ -n "$n" ]; then printf '%s' "$n"; elif [ "$1" = 1 ]; then printf 'Firmen-PC'; else printf 'Verbindung %s' "$1"; fi
}

# Wert in eine conf-Datei schreiben (Bash-gequotet wie late.sh): put_value <datei> <KEY> <wert>
put_value() {
    local f="$1" k="$2" v="$3" tmp
    [ -f "$f" ] || { echo "FEHLER: $f fehlt." >&2; return 1; }
    tmp="$(mktemp "$f.XXXXXX")" || { echo "FEHLER: Temporaere Datei neben $f nicht moeglich." >&2; return 1; }
    { grep -v "^$k=" "$f"; printf '%s=%q\n' "$k" "$v"; } > "$tmp" \
        && chmod 0644 "$tmp" && mv -f "$tmp" "$f" || { rm -f "$tmp"; echo "FEHLER: $f konnte nicht geschrieben werden." >&2; return 1; }
}
del_value() {   # del_value <datei> <KEY>
    local f="$1" k="$2" tmp
    tmp="$(mktemp "$f.XXXXXX")" || return 1
    { grep -v "^$k=" "$f"; true; } > "$tmp" && chmod 0644 "$tmp" && mv -f "$tmp" "$f" || { rm -f "$tmp"; return 1; }
}

# Aenderung auf der laufenden Platte und (im Nur-Lesen-Modus) auf der echten Platte ausfuehren.
# $1 = Funktion, die als erstes Argument den Pfad-Praefix bekommt ("" bzw. "$BASE")
on_both() {
    local fn="$1"; shift
    "$fn" "" "$@" || return 1
    if readonly_active; then
        local rc
        remount rw || fail "Platte konnte nicht beschreibbar gemacht werden (Aenderung gilt nur bis zum Neustart)."
        "$fn" "$BASE" "$@"; rc=$?
        sync
        remount ro || echo "WARNUNG: Platte bleibt bis zum Neustart beschreibbar." >&2
        [ "$rc" = 0 ] || fail "Auf der Platte nicht gespeichert - gilt nur bis zum Neustart."
        echo "Nur-Lesen-Modus ist an: Aenderung auch auf der Platte gespeichert, sie bleibt nach dem Neustart."
    fi
}
do_put() { put_value "$1$CONF" "$2" "$3"; }
do_pw_install() {   # $1 Praefix, $2 Quelldatei (Base64), $3 Ziel
    install -m 0640 "$2" "$1$3" || return 1
    [ -n "$TESTMODE" ] || chown root:user "$1$3" || return 1
}
do_pw_remove() { rm -f "$1$2"; [ ! -e "$1$2" ]; }

# Neue Verbindung: $1 Praefix, $2 Nummer, $3 Server, $4 Name
do_add() {
    local f="$1$CONF" n="$2"
    put_value "$f" "$(key "$n" NAME)" "$4" && put_value "$f" "$(key "$n" SERVER)" "$3" \
        && put_value "$f" "$(key "$n" DOMAIN)" "" && put_value "$f" "$(key "$n" LOGIN)" manual \
        && put_value "$f" "$(key "$n" USER)" "" && put_value "$f" "$(key "$n" CERT_IGNORE)" false \
        && rm -f "$1$(pwfile "$n")" "$1$(ufile "$n")" && put_value "$f" TC_RDP_COUNT "$n"
}

# Verbindung loeschen, die folgenden ruecken auf: $1 Praefix, $2 Nummer
do_remove() {
    local f="$1$CONF" n="$2" c m k
    c="$(count_in "$f")"
    for (( m = n; m < c; m++ )); do
        for k in $KEYS; do put_value "$f" "$(key "$m" "$k")" "$(valf "$f" "$(key $((m + 1)) "$k")")" || return 1; done
        shift_file "$1" pwfile "$m" || return 1
        shift_file "$1" ufile "$m" || return 1    # gemerkter Benutzer rueckt mit (sonst erbt eine Verbindung fremde Namen)
    done
    for k in $KEYS; do del_value "$f" "$(key "$c" "$k")" || return 1; done
    rm -f "$1$(pwfile "$c")" "$1$(ufile "$c")" || return 1
    put_value "$f" TC_RDP_COUNT "$((c - 1))"
}

login_text() {
    case "$1" in
        remember) echo "Benutzername wird gemerkt" ;;
        fixed)    echo "Benutzername fest: $(cval USER)" ;;
        auto)     echo "AUTOMATISCH als $(cval USER) (Windows-Passwort auf dem Geraet gespeichert)" ;;
        *)        echo "Benutzername und Passwort eingeben" ;;
    esac
}
status() {
    local login pw; login="$(cval LOGIN)"; [ -n "$login" ] || login=manual; pw="$(pwfile "$N")"
    [ "$(count)" -gt 1 ] && echo "Verbindung    : $N von $(count) - $(conn_label "$N")"
    echo "RDP-Server    : $(cval SERVER)"
    echo "Domaene       : $(d="$(cval DOMAIN)"; echo "${d:-(keine)}")"
    echo "Programm      : $(val TC_RDP_CLIENT)"
    echo "Anmeldung     : $(login_text "$login")"
    if [ -s "$pw" ]; then echo "Passwort      : gespeichert (fuer automatische Anmeldung)"; else echo "Passwort      : nicht gespeichert"; fi
    if [ "$(cval CERT_IGNORE)" = true ]; then echo "Zertifikat    : wird NICHT geprueft (unsicher)"; else echo "Zertifikat    : wird geprueft"; fi
    if [ "$login" = auto ] && [ ! -s "$pw" ]; then echo "HINWEIS: automatische Anmeldung gewaehlt, aber kein Passwort - es erscheint der Anmeldedialog."; fi
    if [ "$login" = auto ] || [ "$login" = fixed ]; then [ -n "$(cval USER)" ] || echo "HINWEIS: Anmeldeart '$login' braucht einen Benutzernamen (set user ...)."; fi
}
list() {
    local n c; c="$(count)"
    for (( n = 1; n <= c; n++ )); do printf '%s  %s  (%s)\n' "$n" "$(conn_label "$n")" "$(val "$(key "$n" SERVER)")"; done
}
valid_server() { [[ "$1" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]{1,5})?$ ]]; }
valid_name() { [ -z "$1" ] || { [[ "$1" != *[[:cntrl:]\|\"]* ]] && [ "${#1}" -le 40 ] && [ "$1" = "$(printf '%s' "$1" | sed 's/^ *//;s/ *$//')" ]; }; }

N=1
if [ "${1:-}" = -n ]; then
    [[ "${2:-}" =~ ^[1-9]$ ]] || { echo "Aufruf: thinclient-rdp -n <1-$MAXCONN> ..." >&2; exit 2; }
    N="$2"; shift 2
fi
case "${1:-status}" in
    status|list)
        [ -f "$CONF" ] || fail "$CONF fehlt - ist das ein Thin Client?"
        [ "$N" -le "$(count)" ] || fail "Verbindung $N gibt es nicht (vorhanden: $(count))."
        if [ "${1:-status}" = list ]; then list; else status; fi; exit 0 ;;
    set|password|password-remove|add|remove) ;;
    *) echo "Aufruf: thinclient-rdp list | [-n N] status | [-n N] set server|name|domain|login|user|cert <wert> | set client <wert> | [-n N] password | [-n N] password-remove | add <server> [name] | -n N remove" >&2; exit 2 ;;
esac
[ "$(id -u)" = 0 ] || [ -n "$TESTMODE" ] || fail "Bitte mit sudo starten."
[ -f "$CONF" ] || fail "$CONF fehlt - ist das ein Thin Client?"
[ "$1" = add ] || [ "$N" -le "$(count)" ] || fail "Verbindung $N gibt es nicht (vorhanden: $(count))."

if [ "$1" = set ]; then
    [ $# -eq 3 ] || { echo "Aufruf: thinclient-rdp [-n N] set <name> <wert>" >&2; exit 2; }
    k="$2"; v="$3"
    case "$k" in
        server)
            valid_server "$v" || fail "RDP-Server ungueltig (Hostname oder IP, optional :Port)."
            on_both do_put "$(key "$N" SERVER)" "$v" ;;
        name)
            [ "$v" = - ] && v=""
            valid_name "$v" || fail "Name ungueltig (hoechstens 40 Zeichen, ohne | und \")."
            on_both do_put "$(key "$N" NAME)" "$v" ;;
        domain)
            [ "$v" = - ] && v=""
            [ -z "$v" ] || [[ "$v" =~ ^[A-Za-z0-9]([A-Za-z0-9._-]*[A-Za-z0-9])?$ ]] || fail "Windows-Domaene ungueltig (z. B. FIRMA oder firma.local)."
            on_both do_put "$(key "$N" DOMAIN)" "$v" ;;
        client)
            case "$v" in freerdp|remmina) ;; *) fail "Programm muss freerdp oder remmina sein." ;; esac
            if [ "$v" = remmina ]; then
                for (( m = 1; m <= $(count); m++ )); do
                    case "$(val "$(key "$m" LOGIN)")" in remember|auto) fail "Mit Remmina gibt es nur manual oder fixed - erst bei Verbindung $m 'set login' aendern." ;; esac
                done
            fi
            on_both do_put TC_RDP_CLIENT "$v" ;;
        login)
            case "$v" in manual|remember|fixed|auto) ;; *) fail "Anmeldung muss manual, remember, fixed oder auto sein." ;; esac
            if [ "$(val TC_RDP_CLIENT)" = remmina ]; then case "$v" in remember|auto) fail "Merken und automatische Anmeldung gehen nur mit FreeRDP." ;; esac; fi
            on_both do_put "$(key "$N" LOGIN)" "$v"
            [ "$v" = auto ] && echo "ACHTUNG: Mit automatischer Anmeldung liegt das Windows-Passwort auf dem Geraet. Jeder, der es einschaltet, ist am Firmen-PC angemeldet." ;;
        user)
            [ "$v" = - ] && v=""
            [ -z "$v" ] || { [[ "$v" != *[[:cntrl:]\|\"]* ]] && [ "${#v}" -le 104 ] && [ "$v" = "$(printf '%s' "$v" | sed 's/^ *//;s/ *$//')" ]; } || fail "Benutzername ungueltig (z. B. max, FIRMA\\max oder max@example.com)."
            on_both do_put "$(key "$N" USER)" "$v" ;;
        cert)
            case "$v" in check) v=false ;; ignore) v=true ;; *) fail "cert muss check oder ignore sein." ;; esac
            on_both do_put "$(key "$N" CERT_IGNORE)" "$v"
            [ "$v" = true ] && echo "ACHTUNG: Ohne Pruefung faellt ein Geraet, das sich als Firmen-PC ausgibt, nicht auf (Man-in-the-Middle)." ;;
        *) echo "Unbekannte Einstellung: $k (server, name, domain, client, login, user, cert)" >&2; exit 2 ;;
    esac
elif [ "$1" = password ]; then
    TMP="$(mktemp)" || fail "Temporaere Datei nicht moeglich."
    chmod 0600 "$TMP"; trap 'rm -f "$TMP"' EXIT
    printf 'Windows-Passwort fuer die automatische Anmeldung (Eingabe unsichtbar): ' >&2
    IFS= read -rs P1 || P1=""; echo >&2
    printf 'Noch einmal: ' >&2
    IFS= read -rs P2 || P2=""; echo >&2
    P1="${P1%$'\r'}"; P2="${P2%$'\r'}"
    if [ "$P1" != "$P2" ]; then unset P1 P2; fail "Die Eingaben sind verschieden - nichts gespeichert."; fi
    unset P2
    if [ "${#P1}" -lt 8 ]; then unset P1; fail "Mindestens 8 Zeichen - nichts gespeichert."; fi
    if [[ "$P1" == *[[:cntrl:]]* ]]; then unset P1; fail "Steuerzeichen im Passwort - nichts gespeichert."; fi
    { printf '%s' "$P1" | base64 -w0; echo; } > "$TMP"; unset P1
    on_both do_pw_install "$TMP" "$(pwfile "$N")"
    echo "Passwort gespeichert. ACHTUNG: Es liegt (nur Base64-kodiert, nicht verschluesselt) auf dem Geraet."
    [ "$(cval LOGIN)" = auto ] || echo "HINWEIS: Wirkt erst mit 'set login auto' (und einem Benutzernamen)."
elif [ "$1" = password-remove ]; then
    on_both do_pw_remove "$(pwfile "$N")"
    echo "Gespeichertes Passwort geloescht."
    [ "$(cval LOGIN)" = auto ] && echo "HINWEIS: Anmeldung steht noch auf auto - ohne Passwort erscheint der Anmeldedialog. Besser: set login fixed."
elif [ "$1" = add ]; then
    [ $# -ge 2 ] && [ $# -le 3 ] || { echo "Aufruf: thinclient-rdp add <server> [name]" >&2; exit 2; }
    c="$(count)"; [ "$c" -lt "$MAXCONN" ] || fail "Hoechstens $MAXCONN Verbindungen."
    valid_server "$2" || fail "RDP-Server ungueltig (Hostname oder IP, optional :Port)."
    valid_name "${3:-}" || fail "Name ungueltig (hoechstens 40 Zeichen, ohne | und \")."
    N=$((c + 1))
    on_both do_add "$N" "$2" "${3:-}"
    echo "Verbindung $N angelegt. Vor jeder Anmeldung erscheint jetzt eine Auswahlliste."
else
    [ $# -eq 1 ] || { echo "Aufruf: thinclient-rdp -n N remove" >&2; exit 2; }
    c="$(count)"; [ "$c" -gt 1 ] || fail "Die letzte Verbindung kann nicht geloescht werden."
    old="$(conn_label "$N")"
    on_both do_remove "$N"
    echo "Verbindung $N ($old) geloescht."
    [ "$(count)" -gt 1 ] || echo "Nur noch eine Verbindung - die Auswahlliste entfaellt."
    echo; list
    echo "Wirksam ab dem naechsten Neustart (oder user ab- und wieder anmelden)."
    exit 0
fi
echo
status
echo "Wirksam ab dem naechsten Neustart (oder user ab- und wieder anmelden)."
