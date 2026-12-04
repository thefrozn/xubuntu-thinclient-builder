#!/bin/bash
# =============================================================================
#  displays.sh [verzoegerung_s] - alle angeschlossenen Monitore ERWEITERT nebeneinander.
#  Reihenfolge links -> rechts = Reihenfolge der Anschluesse laut xrandr (z. B. DP-1, DP-2).
#  Stimmt die Reihenfolge am Arbeitsplatz nicht, einfach die Kabel tauschen.
# =============================================================================
sleep "${1:-0}"
command -v xrandr >/dev/null || exit 0
mapfile -t OUTS < <(xrandr --query 2>/dev/null | awk '$2 == "connected" {print $1}')
[ "${#OUTS[@]}" -ge 1 ] || exit 0

ARGS=(--output "${OUTS[0]}" --auto --primary --pos 0x0 --rotate normal)
PREV="${OUTS[0]}"
for o in "${OUTS[@]:1}"; do
    ARGS+=(--output "$o" --auto --rotate normal --right-of "$PREV")
    PREV="$o"
done
xrandr "${ARGS[@]}"
