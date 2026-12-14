#!/bin/bash
# =============================================================================
#  thinclient-rdpcert - Pruefung des RDP-Server-Zertifikats ein-/ausschalten (Zielsystem, root)
#
#    thinclient-rdpcert status    zeigt, ob das Zertifikat geprueft wird
#    thinclient-rdpcert check     pruefen (Standard): beim ersten Verbinden merken, eine Aenderung
#                                 muss der Benutzer bestaetigen
#    thinclient-rdpcert ignore    NICHT pruefen (FreeRDP /cert:ignore, Remmina cert_ignore=1).
#                                 UNSICHER: Ein Geraet, das sich als Firmen-PC ausgibt, faellt nicht
#                                 auf (Man-in-the-Middle). Nur im geschuetzten Netz oder ueber VPN.
#
#  Schalter: TC_RDP_CERT_IGNORE in /etc/thinclient/thinclient.conf. Im Nur-Lesen-Modus wird er
#  zusaetzlich auf der echten Platte (/run/rootfsbase) geaendert, sonst waere er nach dem Neustart weg.
#  Wirksam ab der naechsten Kiosk-Sitzung (Neustart oder user ab- und wieder anmelden).
# =============================================================================
set -uo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C.UTF-8
CONF="${TC_RDPCERT_CONF:-/etc/thinclient/thinclient.conf}"
BASE="${TC_RDPCERT_BASE:-/run/rootfsbase}"     # hier liegt im Nur-Lesen-Modus die echte Platte
CMDLINE="${TC_RDPCERT_CMDLINE:-/proc/cmdline}"

fail() { echo "FEHLER: $*" >&2; exit 1; }

readonly_active() { grep -qE '(^| )rd\.overlay(=| |$)' "$CMDLINE" 2>/dev/null && mountpoint -q "$BASE"; }

set_value() {      # $1 = Datei, $2 = true|false
    local f="$1" tmp
    [ -f "$f" ] || { echo "FEHLER: $f fehlt." >&2; return 1; }
    tmp="$(mktemp "$f.XXXXXX")" || { echo "FEHLER: Temporaere Datei neben $f nicht moeglich." >&2; return 1; }
    { grep -v '^TC_RDP_CERT_IGNORE=' "$f"; printf 'TC_RDP_CERT_IGNORE=%s\n' "$2"; } > "$tmp" \
        && chmod 0644 "$tmp" && mv -f "$tmp" "$f" || { rm -f "$tmp"; echo "FEHLER: $f konnte nicht geschrieben werden." >&2; return 1; }
}

status() {
    if grep -qE "^TC_RDP_CERT_IGNORE='?true'?$" "$CONF" 2>/dev/null; then
        echo "Server-Zertifikat: wird NICHT geprueft (unsicher; einschalten: sudo thinclient-rdpcert check)"
    else
        echo "Server-Zertifikat: wird geprueft (ausschalten: sudo thinclient-rdpcert ignore)"
    fi
}

case "${1:-status}" in
    status) status; exit 0 ;;
    check) VAL=false ;;
    ignore) VAL=true ;;
    *) echo "Aufruf: thinclient-rdpcert status|check|ignore" >&2; exit 2 ;;
esac
[ "$(id -u)" = 0 ] || [ -n "${TC_RDPCERT_CONF:-}" ] || fail "Bitte mit sudo starten."

set_value "$CONF" "$VAL" || exit 1
if readonly_active; then
    mount -o remount,rw "$BASE" || fail "Platte konnte nicht beschreibbar gemacht werden (Aenderung gilt nur bis zum Neustart)."
    set_value "$BASE$CONF" "$VAL"; RC=$?
    sync
    mount -o remount,ro "$BASE" || echo "WARNUNG: Platte bleibt bis zum Neustart beschreibbar." >&2
    [ "$RC" = 0 ] || fail "Auf der Platte nicht gespeichert - gilt nur bis zum Neustart."
fi
[ "$VAL" = true ] && echo "ACHTUNG: Ohne Pruefung faellt ein Geraet, das sich als Firmen-PC ausgibt, nicht auf."
status
echo "Wirksam ab dem naechsten Neustart (oder user ab- und wieder anmelden)."
