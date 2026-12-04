#!/bin/bash
# =============================================================================
#  common.sh - gemeinsame Funktionen fuer early.sh / late.sh / error.sh
#  Laeuft im Live-System des Installers (als root), NICHT im Zielsystem.
# =============================================================================

TC_DATA=/run/tcdata                       # eingehaengte Daten-Partition TCDATA des Sticks
TC_RUN=/run/tc                            # Zustand zwischen early/late/error (RAM)
TC_STATE="$TC_RUN/state.env"              # z. B. TC_HOSTNAME, TC_DISK
TC_CONF="$TC_DATA/autoinstall/thinclient.conf"   # Werte aus der GUI (vom Build-Skript)
TC_VT=8                                   # Text-Konsole fuer Warnung/Report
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
    [ -n "$font" ] && setfont -C "/dev/tty$TC_VT" "$font" 2>/dev/null || true
    setterm --blank 0 --powerdown 0 --cursor off > "/dev/tty$TC_VT" 2>/dev/null || true
    chvt "$TC_VT" 2>/dev/null || true
    printf '\033[2J\033[H' > "/dev/tty$TC_VT" 2>/dev/null || true
}

# Wie vt_begin, waehlt aber die groesste Terminus-Schrift, bei der mind. $1 Zeilen passen.
vt_begin_fit() {
    local need="$1" f rows
    TC_PREV_VT="$(fgconsole 2>/dev/null || true)"
    setterm --blank 0 --powerdown 0 --cursor off > "/dev/tty$TC_VT" 2>/dev/null || true
    chvt "$TC_VT" 2>/dev/null || true
    for f in 32x16 28x14 24x12 22x11 20x10 18x10 16x8; do
        f="$(ls /usr/share/consolefonts/*TerminusBold${f}.psf.gz 2>/dev/null | head -n1 || true)"
        [ -n "$f" ] || continue
        setfont -C "/dev/tty$TC_VT" "$f" 2>/dev/null || continue
        rows="$(stty -F "/dev/tty$TC_VT" size 2>/dev/null | cut -d' ' -f1)"
        [ -n "$rows" ] && [ "$rows" -ge "$need" ] && break
    done
    printf '\033[2J\033[H' > "/dev/tty$TC_VT" 2>/dev/null || true
}

vt_cols() {
    local c
    c="$(stty -F "/dev/tty$TC_VT" size 2>/dev/null | cut -d' ' -f2)"
    echo "${c:-100}"
}

# Leerraum am Anfang/Ende entfernen (ohne xargs, das an Anfuehrungszeichen scheitert)
trim() { sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//'; }

vt_print() {
    # $1 = Text (darf Escape-Sequenzen enthalten)
    printf '%b' "$1" > "/dev/tty$TC_VT" 2>/dev/null || true
}

vt_end() {
    printf '\033[0m\033[2J\033[H' > "/dev/tty$TC_VT" 2>/dev/null || true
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
