#!/bin/bash
# =============================================================================
#  thinclient-rdp - RDP-Einstellungen des Thin Clients aendern (Zielsystem, root)
#
#    thinclient-rdp status                       zeigt alle RDP-Einstellungen
#    thinclient-rdp set server <host[:port]>     RDP-Server
#    thinclient-rdp set domain <DOMAENE|->       Windows-Domaene ("-" = keine)
#    thinclient-rdp set client freerdp|remmina   RDP-Programm
#    thinclient-rdp set login manual|remember|fixed|auto
#                                                eingeben | Benutzername merken | fest | automatisch
#    thinclient-rdp set user <benutzer|->        Benutzername fuer fixed/auto ("-" = leer)
#    thinclient-rdp set cert check|ignore        Server-Zertifikat pruefen (Standard) | NICHT pruefen
#    thinclient-rdp password                     Windows-Passwort fuer die automatische Anmeldung
#                                                speichern (zweimal eingeben, nicht sichtbar)
#    thinclient-rdp password-remove              gespeichertes Passwort loeschen
#
#  Werte: /etc/thinclient/thinclient.conf (gelesen vom Kiosk), Passwort Base64 in
#  /etc/thinclient/rdp-autologin (0640 root:user) - UNSICHER, siehe SICHERHEIT.md.
#  Im Nur-Lesen-Modus wird zusaetzlich die echte Platte (/run/rootfsbase) geaendert, wie bei
#  thinclient-rdpcert - die Aenderung bleibt also nach dem Neustart erhalten.
#  Wirksam ab der naechsten Kiosk-Sitzung (Neustart oder user ab- und wieder anmelden).
#  Kein "set -x": das Passwort darf in keinem Trace stehen.
# =============================================================================
set -uo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C.UTF-8
CONF="${TC_RDP_CONF:-/etc/thinclient/thinclient.conf}"
PWFILE="${TC_RDP_PWFILE:-/etc/thinclient/rdp-autologin}"
BASE="${TC_RDP_BASE:-/run/rootfsbase}"          # hier liegt im Nur-Lesen-Modus die echte Platte
CMDLINE="${TC_RDP_CMDLINE:-/proc/cmdline}"
TESTMODE="${TC_RDP_TEST:-}"                      # Tests: kein root, kein chown

fail() { echo "FEHLER: $*" >&2; exit 1; }
is_mounted() { if [ -n "$TESTMODE" ]; then [ -d "$BASE" ]; else mountpoint -q "$BASE"; fi; }
remount() {   # $1 = rw|ro (Tests: nur protokollieren)
    if [ -n "$TESTMODE" ]; then echo "remount,$1" >> "$BASE.mounts"; return 0; fi
    mount -o "remount,$1" "$BASE"
}
readonly_active() { grep -qE '(^| )rd\.overlay(=| |$)' "$CMDLINE" 2>/dev/null && is_mounted; }
val() { ( set +u; . "$CONF" 2>/dev/null; eval "printf '%s' \"\${$1:-}\"" ); }

# Wert in eine conf-Datei schreiben (Bash-gequotet wie late.sh): put_value <datei> <KEY> <wert>
put_value() {
    local f="$1" k="$2" v="$3" tmp
    [ -f "$f" ] || { echo "FEHLER: $f fehlt." >&2; return 1; }
    tmp="$(mktemp "$f.XXXXXX")" || { echo "FEHLER: Temporaere Datei neben $f nicht moeglich." >&2; return 1; }
    { grep -v "^$k=" "$f"; printf '%s=%q\n' "$k" "$v"; } > "$tmp" \
        && chmod 0644 "$tmp" && mv -f "$tmp" "$f" || { rm -f "$tmp"; echo "FEHLER: $f konnte nicht geschrieben werden." >&2; return 1; }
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
do_pw_install() {   # $1 Praefix, $2 Quelldatei (Base64)
    install -m 0640 "$2" "$1$PWFILE" || return 1
    [ -n "$TESTMODE" ] || chown root:user "$1$PWFILE" || return 1
}
do_pw_remove() { rm -f "$1$PWFILE"; [ ! -e "$1$PWFILE" ]; }

login_text() {
    case "$1" in
        remember) echo "Benutzername wird gemerkt" ;;
        fixed)    echo "Benutzername fest: $(val TC_RDP_USER)" ;;
        auto)     echo "AUTOMATISCH als $(val TC_RDP_USER) (Windows-Passwort auf dem Geraet gespeichert)" ;;
        *)        echo "Benutzername und Passwort eingeben" ;;
    esac
}
status() {
    local login; login="$(val TC_RDP_LOGIN)"; [ -n "$login" ] || login=manual
    echo "RDP-Server    : $(val TC_RDP_SERVER)"
    echo "Domaene       : $(d="$(val TC_RDP_DOMAIN)"; echo "${d:-(keine)}")"
    echo "Programm      : $(val TC_RDP_CLIENT)"
    echo "Anmeldung     : $(login_text "$login")"
    if [ -s "$PWFILE" ]; then echo "Passwort      : gespeichert (fuer automatische Anmeldung)"; else echo "Passwort      : nicht gespeichert"; fi
    if [ "$(val TC_RDP_CERT_IGNORE)" = true ]; then echo "Zertifikat    : wird NICHT geprueft (unsicher)"; else echo "Zertifikat    : wird geprueft"; fi
    if [ "$login" = auto ] && [ ! -s "$PWFILE" ]; then echo "HINWEIS: automatische Anmeldung gewaehlt, aber kein Passwort - es erscheint der Anmeldedialog."; fi
    if [ "$login" = auto ] || [ "$login" = fixed ]; then [ -n "$(val TC_RDP_USER)" ] || echo "HINWEIS: Anmeldeart '$login' braucht einen Benutzernamen (set user ...)."; fi
}

case "${1:-status}" in
    status) [ -f "$CONF" ] || fail "$CONF fehlt - ist das ein Thin Client?"; status; exit 0 ;;
    set|password|password-remove) ;;
    *) echo "Aufruf: thinclient-rdp status | set server|domain|client|login|user|cert <wert> | password | password-remove" >&2; exit 2 ;;
esac
[ "$(id -u)" = 0 ] || [ -n "$TESTMODE" ] || fail "Bitte mit sudo starten."
[ -f "$CONF" ] || fail "$CONF fehlt - ist das ein Thin Client?"

if [ "$1" = set ]; then
    [ $# -eq 3 ] || { echo "Aufruf: thinclient-rdp set <name> <wert>" >&2; exit 2; }
    k="$2"; v="$3"
    case "$k" in
        server)
            [[ "$v" =~ ^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?(:[0-9]{1,5})?$ ]] || fail "RDP-Server ungueltig (Hostname oder IP, optional :Port)."
            on_both do_put TC_RDP_SERVER "$v" ;;
        domain)
            [ "$v" = - ] && v=""
            [ -z "$v" ] || [[ "$v" =~ ^[A-Za-z0-9]([A-Za-z0-9._-]*[A-Za-z0-9])?$ ]] || fail "Windows-Domaene ungueltig (z. B. FIRMA oder firma.local)."
            on_both do_put TC_RDP_DOMAIN "$v" ;;
        client)
            case "$v" in freerdp|remmina) ;; *) fail "Programm muss freerdp oder remmina sein." ;; esac
            if [ "$v" = remmina ]; then case "$(val TC_RDP_LOGIN)" in remember|auto) fail "Mit Remmina gibt es nur manual oder fixed - erst 'set login' aendern." ;; esac; fi
            on_both do_put TC_RDP_CLIENT "$v" ;;
        login)
            case "$v" in manual|remember|fixed|auto) ;; *) fail "Anmeldung muss manual, remember, fixed oder auto sein." ;; esac
            if [ "$(val TC_RDP_CLIENT)" = remmina ]; then case "$v" in remember|auto) fail "Merken und automatische Anmeldung gehen nur mit FreeRDP." ;; esac; fi
            on_both do_put TC_RDP_LOGIN "$v"
            [ "$v" = auto ] && echo "ACHTUNG: Mit automatischer Anmeldung liegt das Windows-Passwort auf dem Geraet. Jeder, der es einschaltet, ist am Firmen-PC angemeldet." ;;
        user)
            [ "$v" = - ] && v=""
            [ -z "$v" ] || { [[ "$v" != *[[:cntrl:]\|\"]* ]] && [ "${#v}" -le 104 ] && [ "$v" = "$(printf '%s' "$v" | sed 's/^ *//;s/ *$//')" ]; } || fail "Benutzername ungueltig (z. B. max, FIRMA\\max oder max@example.com)."
            on_both do_put TC_RDP_USER "$v" ;;
        cert)
            case "$v" in check) v=false ;; ignore) v=true ;; *) fail "cert muss check oder ignore sein." ;; esac
            on_both do_put TC_RDP_CERT_IGNORE "$v"
            [ "$v" = true ] && echo "ACHTUNG: Ohne Pruefung faellt ein Geraet, das sich als Firmen-PC ausgibt, nicht auf (Man-in-the-Middle)." ;;
        *) echo "Unbekannte Einstellung: $k (server, domain, client, login, user, cert)" >&2; exit 2 ;;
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
    on_both do_pw_install "$TMP"
    echo "Passwort gespeichert. ACHTUNG: Es liegt (nur Base64-kodiert, nicht verschluesselt) auf dem Geraet."
    [ "$(val TC_RDP_LOGIN)" = auto ] || echo "HINWEIS: Wirkt erst mit 'set login auto' (und einem Benutzernamen)."
else
    on_both do_pw_remove
    echo "Gespeichertes Passwort geloescht."
    [ "$(val TC_RDP_LOGIN)" = auto ] && echo "HINWEIS: Anmeldung steht noch auf auto - ohne Passwort erscheint der Anmeldedialog. Besser: set login fixed."
fi
echo
status
echo "Wirksam ab dem naechsten Neustart (oder user ab- und wieder anmelden)."
