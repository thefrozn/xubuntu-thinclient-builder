#!/bin/bash
# =============================================================================
#  error.sh - laeuft als Subiquity "error-command", wenn die Installation scheitert.
#  Sichert Logs auf den Stick und zeigt den Fehler dauerhaft am Bildschirm an.
#  Es wird NICHT neu gestartet (damit niemand den Fehler uebersieht).
# =============================================================================
set -uo pipefail
. "$(dirname "$0")/common.sh"
state_load

# late.sh war bereits fertig (Report geschrieben, Stick ausgehaengt) und schaltet gerade aus.
# Wird der Installer dabei beendet, ist das KEIN Installationsfehler -> nichts tun.
[ -f "$TC_RUN/install-complete" ] && exit 0

if ! mountpoint -q "$TC_DATA"; then
    mkdir -p "$TC_DATA"
    dev="$(blkid -t LABEL=TCDATA -o device | head -n1)"
    [ -n "$dev" ] && mount -o rw,flush "$dev" "$TC_DATA" 2>/dev/null
fi

DIR="${TC_REPORT_DIR:-}"
if [ -z "$DIR" ] || [ ! -d "$DIR" ]; then
    DIR="$TC_DATA/reports/_FEHLER_$(date '+%Y%m%d-%H%M%S')"
    mkdir -p "$DIR" 2>/dev/null
    [ -f "$TC_RUN/install.log" ] && cat "$TC_RUN/install.log" >> "$DIR/install.log"
    TC_LOG="$DIR/install.log"
fi
log "===== INSTALLATION FEHLGESCHLAGEN - error.sh ====="

# Installer-Logs sichern (Subiquity/Curtin). Keine Passwoerter enthalten (nur Hashes werden
# in autoinstall-user-data geschrieben; diese Datei wird NICHT kopiert).
mkdir -p "$DIR/installer-logs"
for f in /var/log/installer/*.log /var/log/installer/curtin-install/*.log /var/log/syslog; do
    [ -f "$f" ] && cp "$f" "$DIR/installer-logs/" 2>/dev/null
done
journalctl -b --no-pager 2>/dev/null | tail -n 3000 > "$DIR/installer-logs/journal-tail.log"
echo "FEHLGESCHLAGEN ($(date '+%Y-%m-%d %H:%M:%S')) - siehe install.log und installer-logs/" > "$DIR/status.txt"
LAST="$(grep -E 'FEHLER|WARNUNG' "$TC_LOG" 2>/dev/null | tail -n 5)"
sync
cd /
UNMOUNTED="nein"
DEV="$(findmnt -no SOURCE "$TC_DATA" 2>/dev/null || true)"
if [ -n "$DEV" ]; then
    for m in $(findmnt -rno TARGET -S "$DEV" 2>/dev/null); do umount "$m" 2>/dev/null; done
    findmnt -rno TARGET -S "$DEV" >/dev/null 2>&1 || UNMOUNTED="ja"
fi
sync

vt_begin
vt_print '\033[H\033[2J\033[1;97;41m  INSTALLATION FEHLGESCHLAGEN  \033[0m\n\n'
vt_print "\033[1;97m  Rechner: ${TC_HOSTNAME:-unbekannt}\n\n  Letzte Meldungen:\n\033[0m"
vt_print "$(echo "${LAST:-  (keine - siehe Logs)}" | sed 's/^/    /')\n\n"
vt_print "\033[1;93m  Logs liegen auf dem Stick unter: reports/$(basename "$DIR")/\n"
if [ "$UNMOUNTED" = "ja" ]; then
    vt_print "  Der Stick ist ausgehaengt und kann entfernt werden. Rechner ausschalten.\033[0m\n"
else
    vt_print "  Stick konnte nicht ausgehaengt werden. Daten sind geschrieben (sync).\n  10 Sekunden warten, dann ausschalten.\033[0m\n"
fi
# Bewusst KEIN vt_end: die Meldung bleibt sichtbar.
exit 0
