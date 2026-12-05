#!/bin/bash
# =============================================================================
#  common.sh - gemeinsame Funktionen fuer early.sh / late.sh / error.sh
#  Laeuft im Live-System des Installers (als root), NICHT im Zielsystem.
# =============================================================================

TC_DATA="${TC_DATA:-/run/tcdata}"                      # eingehaengte Daten-Partition TCDATA des Sticks
TC_RUN="${TC_RUN:-/run/tc}"                          # Zustand zwischen early/late/error (RAM)
TC_STATE="$TC_RUN/state.env"              # z. B. TC_HOSTNAME, TC_DISK
TC_CONF="$TC_DATA/autoinstall/thinclient.conf"   # Werte aus der GUI (vom Build-Skript)
TC_VT=8                                   # Text-Konsole fuer Warnung/Report
TC_TTY="${TC_TTY:-/dev/tty$TC_VT}"        # Ausgabe (Tests: Datei)
TC_TTY_IN="${TC_TTY_IN:-$TC_TTY}"         # Tastatur-Eingabe (Tests: Pipe)
TC_LOG="$TC_RUN/install.log"              # bis der Report-Ordner feststeht

mkdir -p "$TC_RUN"

# ---------------------------------------------------------------------------
# Logging: alles mit Zeitstempel in die Logdatei (spaeter auf dem Stick) und stderr.
# ---------------------------------------------------------------------------
log() {
    local msg
    msg="$(date '+%Y-%m-%d %H:%M:%S') [$(basename "$0")] $*"
    echo "$msg" >&2
    echo "$msg" >> "$TC_LOG" 2>/dev/null || true
}

die() {
    log "FEHLER: $*"
    exit 1
}

# Befehl ausfuehren und Ausgabe ins Log; Fehler fuehrt nicht zum Abbruch (fuer optionale Schritte).
try() {
    log "+ $*"
    if ! "$@" >> "$TC_LOG" 2>&1; then
        log "WARNUNG: fehlgeschlagen (ignoriert): $*"
        return 1
    fi
}

# Befehl ausfuehren; Fehler bricht das Skript ab.
run() {
    log "+ $*"
    "$@" >> "$TC_LOG" 2>&1 || die "Befehl fehlgeschlagen: $*"
}

# Befehl im Zielsystem (/target) ausfuehren. curtin ist im Installer-PATH vorhanden.
in_target() {
    curtin in-target --target=/target -- "$@"
}

# Zustand speichern/laden (einfaches KEY='VALUE'-Format, sicher gequotet).
state_set() {
    local key="$1" val="$2"
    touch "$TC_STATE"
    sed -i "/^${key}=/d" "$TC_STATE"
    printf "%s=%q\n" "$key" "$val" >> "$TC_STATE"
}
state_load() {
    # shellcheck disable=SC1090
    [ -f "$TC_STATE" ] && . "$TC_STATE"
    return 0
}

# Konfiguration aus der GUI laden (vom Build-Skript sicher gequotet erzeugt).
conf_load() {
    [ -f "$TC_CONF" ] || die "Konfiguration fehlt: $TC_CONF"
    # shellcheck disable=SC1090
    . "$TC_CONF"
}

# ---------------------------------------------------------------------------
# Bildschirmausgabe auf einer Text-Konsole (VT).
# Die grafische Oberflaeche des Installers laeuft weiter; wir schalten kurz auf VT 8
# um, zeigen gross und deutlich den Text und schalten danach zurueck.
# ---------------------------------------------------------------------------
TC_PREV_VT=""

vt_begin() {
    TC_PREV_VT="$(fgconsole 2>/dev/null || true)"
    local font
    font="$(ls /usr/share/consolefonts/*TerminusBold32x16.psf.gz 2>/dev/null | head -n1 || true)"
    [ -n "$font" ] && setfont -C "$TC_TTY" "$font" 2>/dev/null || true
    setterm --blank 0 --powerdown 0 --cursor off >> "$TC_TTY" 2>/dev/null || true
    chvt "$TC_VT" 2>/dev/null || true
    printf '\033[2J\033[H' >> "$TC_TTY" 2>/dev/null || true
}

# Wie vt_begin, waehlt aber die groesste Terminus-Schrift, bei der mind. $1 Zeilen passen.
vt_begin_fit() {
    local need="$1" f rows
    TC_PREV_VT="$(fgconsole 2>/dev/null || true)"
    setterm --blank 0 --powerdown 0 --cursor off >> "$TC_TTY" 2>/dev/null || true
    chvt "$TC_VT" 2>/dev/null || true
    for f in 32x16 28x14 24x12 22x11 20x10 18x10 16x8; do
        f="$(ls /usr/share/consolefonts/*TerminusBold${f}.psf.gz 2>/dev/null | head -n1 || true)"
        [ -n "$f" ] || continue
        setfont -C "$TC_TTY" "$f" 2>/dev/null || continue
        rows="$(stty -F "$TC_TTY" size 2>/dev/null | cut -d' ' -f1)"
        [ -n "$rows" ] && [ "$rows" -ge "$need" ] && break
    done
    printf '\033[2J\033[H' >> "$TC_TTY" 2>/dev/null || true
}

vt_cols() {
    local c
    c="$(stty -F "$TC_TTY" size 2>/dev/null | cut -d' ' -f2)"
    echo "${c:-100}"
}

# Leerraum am Anfang/Ende entfernen (ohne xargs, das an Anfuehrungszeichen scheitert)
trim() { sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'; }

vt_print() {
    # $1 = Text (darf Escape-Sequenzen enthalten)
    printf '%b' "$1" >> "$TC_TTY" 2>/dev/null || true
}

vt_end() {
    printf '\033[0m\033[2J\033[H' >> "$TC_TTY" 2>/dev/null || true
    if [ -n "$TC_PREV_VT" ] && [ "$TC_PREV_VT" != "$TC_VT" ]; then
        chvt "$TC_PREV_VT" 2>/dev/null || true
    fi
}

# Die Daten-Partition muss eingehaengt und beschreibbar sein.
require_data_partition() {
    mountpoint -q "$TC_DATA" || die "Daten-Partition TCDATA ist nicht unter $TC_DATA eingehaengt."
    touch "$TC_DATA/.rwtest" 2>/dev/null && rm -f "$TC_DATA/.rwtest" \
        || die "Daten-Partition TCDATA ist nicht beschreibbar."
}

# Gibt den Datentraeger (z. B. /dev/sdb) zu einer Partition (/dev/sdb2) aus.
parent_disk() {
    local pk
    pk="$(lsblk -no PKNAME "$1" 2>/dev/null | head -n1)"
    [ -n "$pk" ] && echo "/dev/$pk"
}

# Text unveraendert ausgeben (keine Escape-Auswertung, z. B. fuer den Report)
vt_raw() {
    printf '%s' "$1" >> "$TC_TTY" 2>/dev/null || true
}

# ---------------------------------------------------------------------------
# Cisco optional: Entscheidung, ob installiert wird (rein logisch, damit testbar).
#   cisco_plan <verzeichnis-mit-paket-und-profil>
#   Ergebnis: CISCO_ACTION = skip | install | missing,  CISCO_REASON = Klartext bei "missing"
#   Installiert wird nur, wenn TC_CISCO_ENABLED=true UND Paket und Profil vorhanden sind.
# ---------------------------------------------------------------------------
cisco_plan() {
    local dir="$1" miss=""
    CISCO_ACTION=skip; CISCO_REASON=""
    [ "${TC_CISCO_ENABLED:-false}" = "true" ] || return 0
    if [ -z "${TC_CISCO_FILE:-}" ] || [ ! -f "$dir/${TC_CISCO_FILE}" ]; then
        miss="Paket ${TC_CISCO_FILE:-(nicht angegeben)}"
    fi
    if [ -z "${TC_CISCO_PROFILE:-}" ] || [ ! -f "$dir/${TC_CISCO_PROFILE}" ]; then
        miss="${miss:+$miss und }Profil ${TC_CISCO_PROFILE:-(nicht angegeben)}"
    fi
    if [ -n "$miss" ]; then
        CISCO_ACTION=missing
        CISCO_REASON="$miss fehlt auf dem Stick"
    else
        CISCO_ACTION=install
    fi
}

# Report-Zeilen zu Cisco.  cisco_report_lines <installed|skip|error> <grund> <version>
cisco_report_lines() {
    case "$1" in
        installed)
            echo "Cisco VPN         : installiert"
            echo "VPN-Adresse       : ${TC_VPN_ADDRESS:-}"
            echo "Cisco-Version     : ${3:-unbekannt}" ;;
        skip)
            echo "Cisco VPN         : nicht gewählt"
            echo "VPN-Adresse       : nicht installiert"
            echo "Cisco-Version     : nicht installiert" ;;
        *)
            echo "Cisco VPN         : Fehler (${2:-unbekannt})"
            echo "VPN-Adresse       : nicht installiert"
            echo "Cisco-Version     : nicht installiert" ;;
    esac
}

# ---------------------------------------------------------------------------
# Abschluss: Report anzeigen, dann AUSSCHALTEN.
#   final_screen_and_poweroff <report-datei-im-RAM> <sekunden>
#   Der Stick ist zu diesem Zeitpunkt bereits ausgehaengt (Report liegt als Kopie in /run/tc).
#   Ein beliebiger Tastendruck beendet die Anzeige vorzeitig.
# ---------------------------------------------------------------------------
final_screen_and_poweroff() {
    local report="$1" secs="$2" end left rc reason="Zeit abgelaufen" kbd=0 _k
    vt_begin_fit 40
    vt_print '\033[H\033[2J\033[1;97;42m  INSTALLATION ABGESCHLOSSEN  \033[0m\n'
    vt_print '\033[1;93m  Installation abgeschlossen. Gerät schaltet sich aus.\n  Stick abziehen, dann einschalten.\033[0m\n\n'
    vt_raw "$(tr -d '\r' < "$report" | cut -c1-"$(vt_cols)")"
    vt_print '\n\n\033[1;97m  Beliebige Taste: sofort ausschalten.\033[0m\n'

    # Tastatur oeffnen und Tastendruecke aus der Installationszeit verwerfen
    if [ -r "$TC_TTY_IN" ] && exec 7<"$TC_TTY_IN"; then
        kbd=1
        while read -rsn1 -t 0.05 -u 7 _k; do :; done
    fi
    log "Report-Anzeige laeuft (max. ${secs} s, Taste beendet vorzeitig)"
    end=$(( $(date +%s) + secs ))
    while :; do
        left=$(( end - $(date +%s) ))
        [ "$left" -gt 0 ] || break
        # nur die Countdown-Zeile neu schreiben (kein Flackern, kein Scrollen)
        vt_print "\r\033[1;93m  Ausschalten in $(printf '%2d:%02d' $(( left / 60 )) $(( left % 60 ))) min\033[0m\033[K"
        if [ "$kbd" = 1 ]; then
            read -rsn1 -t 1 -u 7 _k; rc=$?
            if [ "$rc" -eq 0 ]; then reason="Taste gedrueckt"; break; fi
            [ "$rc" -gt 128 ] || sleep 1       # EOF/Lesefehler: nicht im Kreis drehen
        else
            sleep 1
        fi
    done
    [ "$kbd" = 1 ] && exec 7<&-
    log "Report-Anzeige beendet ($reason) - schalte aus"
    vt_print "\n\n\033[1;97m  Schalte aus ...\033[0m\n"
    tc_poweroff
}

tc_poweroff() {
    sync
    if [ -n "${TC_TEST_POWEROFF_FILE:-}" ]; then          # nur fuer Tests
        echo "POWEROFF" >> "$TC_TEST_POWEROFF_FILE"; return 0
    fi
    systemctl --check-inhibitors=no poweroff 2>/dev/null || systemctl -i poweroff 2>/dev/null \
        || systemctl poweroff 2>/dev/null || poweroff 2>/dev/null
    # Haengt das regulaere Ausschalten, nach 90 s hart ausschalten (Daten sind per sync geschrieben)
    sleep 90
    poweroff -f 2>/dev/null
    echo s > /proc/sysrq-trigger 2>/dev/null; sleep 2
    echo o > /proc/sysrq-trigger 2>/dev/null
}
