#!/bin/bash
# =============================================================================
#  error.sh - laeuft als Subiquity "error-command", wenn die Installation scheitert
#  (auch, wenn sie scheitert, BEVOR late.sh laeuft, z. B. in early.sh oder im Installer).
#  Haengt den Stick bei Bedarf neu ein, sichert die vollstaendigen Diagnose-Logs
#  (reports/<hostname>/logs/ mit FEHLER.txt, sonst reports/_unbekannt-<Datum-Uhrzeit>/logs/)
#  und zeigt den Fehler dauerhaft am Bildschirm an.
#  Es wird NICHT neu gestartet (damit niemand den Fehler uebersieht).
# =============================================================================
set -uo pipefail
. "$(dirname "$0")/common.sh"
state_load

# late.sh war bereits fertig (Report geschrieben, Stick ausgehaengt) und schaltet gerade aus.
# Wird der Installer dabei beendet, ist das KEIN Installationsfehler -> nichts tun.
[ -f "$TC_RUN/install-complete" ] && exit 0

tc_script_init
step "Stick einhaengen"
if ! mountpoint -q "$TC_DATA"; then
    mkdir -p "$TC_DATA"
    dev="$(blkid -t LABEL=TCDATA -o device 2>/dev/null | head -n1)"
    if [ -n "$dev" ]; then
        log "Stick nicht eingehaengt - haenge $dev neu ein"
        mount -o rw,flush "$dev" "$TC_DATA" 2>/dev/null || log "WARNUNG: Einhaengen von $dev fehlgeschlagen"
    else
        log "WARNUNG: Partition TCDATA nicht gefunden"
    fi
fi
STICK_OK=0
mountpoint -q "$TC_DATA" && touch "$TC_DATA/.rwtest" 2>/dev/null && rm -f "$TC_DATA/.rwtest" && STICK_OK=1
# Hashes aus der Konfiguration nur fuer die Geheimnis-Pruefung der Logs laden
[ -f "$TC_CONF" ] && . "$TC_CONF" 2>/dev/null

step "Report-Ordner"
DIR="${TC_REPORT_DIR:-}"
if [ -z "$DIR" ] || [ ! -d "$DIR" ]; then
    # Hostname steht noch nicht fest (Fehler sehr frueh)
    DIR="$TC_DATA/reports/_unbekannt-$(date '+%Y%m%d-%H%M%S')"
    mkdir -p "$DIR" 2>/dev/null
    [ -f "$TC_RUN/install.log" ] && cat "$TC_RUN/install.log" >> "$DIR/install.log"
    TC_LOG="$DIR/install.log"
fi
log "===== INSTALLATION FEHLGESCHLAGEN - error.sh ====="
REASON="$(head -n1 "$TC_RUN/fail-reason" 2>/dev/null)"
[ -n "$REASON" ] || REASON="unbekannt (Abbruch im Installer - siehe logs/FEHLER.txt)"
log "Grund: $REASON"
log "Schritt: $(head -n1 "$TC_RUN/fail-step" 2>/dev/null || echo unbekannt)"

step "Diagnose-Logs"
collect_diag_logs "$DIR/logs" fehler

step "Status und Kurzreport"
printf 'FEHLGESCHLAGEN (%s)\r\nGrund: %s\r\nZuerst logs/FEHLER.txt lesen.\r\n' \
    "$(date '+%Y-%m-%d %H:%M:%S')" "$REASON" > "$DIR/status.txt"
# Kurzreport mit dem Grund (der vollstaendige Report entsteht nur bei Erfolg)
if [ ! -s "$DIR/report.txt" ]; then
    {
        echo "=============== THIN-CLIENT-INSTALLATION FEHLGESCHLAGEN ==============="
        echo "Datum             : $(date '+%Y-%m-%d %H:%M:%S %Z')"
        echo "Hostname          : ${TC_HOSTNAME:-unbekannt}"
        echo "Bootmodus         : ${TC_BOOTMODE:-$(boot_mode)}"
        echo "Grund             : $REASON"
        echo "Logs              : logs/ (zuerst logs/FEHLER.txt lesen)"
        echo "Hinweis           : Rechner ist NICHT einsatzbereit. Fehler beheben, Stick erneut booten."
        echo "======================================================================="
    } | sed 's/$/\r/' > "$DIR/report.txt"
fi
LAST="$(grep -E 'FEHLER|WARNUNG' "$TC_LOG" 2>/dev/null | tail -n 5)"
LOGPATH="reports/$(basename "$DIR")/logs/"

step "Stick aushaengen"
sync
cd /
UNMOUNTED="nein"
DEV="$(findmnt -no SOURCE "$TC_DATA" 2>/dev/null || true)"
if [ -n "$DEV" ]; then
    for m in $(findmnt -rno TARGET -S "$DEV" 2>/dev/null); do umount "$m" 2>/dev/null; done
    findmnt -rno TARGET -S "$DEV" >/dev/null 2>&1 || UNMOUNTED="ja"
fi
sync
step_end 0

vt_begin
vt_print '\033[H\033[2J\033[1;97;41m  INSTALLATION FEHLGESCHLAGEN  \033[0m\n\n'
vt_print "\033[1;97m  Rechner: ${TC_HOSTNAME:-unbekannt}\n\n  Grund:\033[0m\n\033[1;91m    "
vt_raw "$REASON"
vt_print "\033[0m\n\n\033[1;97m  Letzte Meldungen:\n\033[0m"
vt_print "$(echo "${LAST:-  (keine - siehe Logs)}" | sed 's/^/    /')\n\n"
if [ "$STICK_OK" = 1 ]; then
    vt_print "\033[1;93m  Logs liegen auf dem Stick im Ordner:\n\033[1;97m    $LOGPATH\n\033[1;93m  Zuerst FEHLER.txt in diesem Ordner lesen.\n"
else
    vt_print "\033[1;91m  Stick (TCDATA) nicht beschreibbar - Logs konnten NICHT gesichert werden.\n\033[1;93m"
fi
if [ "$UNMOUNTED" = "ja" ]; then
    vt_print "  Der Stick ist ausgehaengt und kann entfernt werden. Rechner ausschalten.\033[0m\n"
else
    vt_print "  Stick konnte nicht ausgehaengt werden. Daten sind geschrieben (sync).\n  10 Sekunden warten, dann ausschalten.\033[0m\n"
fi
# Bewusst KEIN vt_end: die Meldung bleibt sichtbar.
exit 0
