#!/bin/bash
# =============================================================================
#  progress.sh - Fortschrittsanzeige waehrend der Installation (Textkonsole 8)
#  Gestartet von early.sh nach dem Countdown (progress_start), beendet von vt_begin/vt_begin_fit
#  (Report oder Fehlermeldung) bzw. ueber $TC_RUN/progress.stop. Sicherheitsnetz: nach 3 Stunden Ende.
#  Laeuft im Live-System des Installers (als root), NICHT im Zielsystem.
#  Setzt ausserdem die Update-Sperre (skip_updates_tick), wenn Updates erst spaeter kommen sollen.
#  TC_PROGRESS_ONCE=1: nur einmal zeichnen (Tests).
# =============================================================================
. "$(dirname "$0")/common.sh"
echo "$$" > "$TC_RUN/progress.pid"
T0="$(date +%s)"
k=0
while [ ! -e "$TC_RUN/progress.stop" ]; do
    progress_draw "$T0" "$k"
    p="$(progress_phase)"; skip_updates_tick "${p%%|*}" || true   # Updates ueberspringen (falls gewaehlt)
    [ "${TC_PROGRESS_ONCE:-0}" = 1 ] && break
    k=$((k + 1))
    [ $(( $(date +%s) - T0 )) -gt 10800 ] && break
    sleep 3
done
rm -f "$TC_RUN/progress.pid"
exit 0
