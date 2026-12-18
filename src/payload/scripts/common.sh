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
TC_LOGS_RAM="$TC_RUN/logs"                # Verbose-Log + Trace je Skript (RAM, Kopie -> Stick logs/)
TC_VLOG=""                                # Verbose-Log des laufenden Skripts (tc_script_init)
TC_STEP=""; TC_STEP_T0=0                  # aktueller Schritt (step)
TC_INSTALLER_LOGDIR="${TC_INSTALLER_LOGDIR:-/var/log/installer}"   # Tests: Verzeichnis-Attrappe
TC_VARLOG="${TC_VARLOG:-/var/log}"

mkdir -p "$TC_RUN"

# ---------------------------------------------------------------------------
# Logging: alles mit Zeitstempel in die Logdatei (spaeter auf dem Stick) und stderr,
# zusaetzlich ins Verbose-Log des Skripts (logs/skripte/<skript>.log auf dem Stick).
# ---------------------------------------------------------------------------
log() {
    local msg
    msg="$(date '+%Y-%m-%d %H:%M:%S') [$(basename "$0")] $*"
    echo "$msg" >&2
    echo "$msg" >> "$TC_LOG" 2>/dev/null || true
    [ -z "$TC_VLOG" ] || echo "$msg" >> "$TC_VLOG" 2>/dev/null || true
}
# Nur ins Verbose-Log (Details wie Befehlsausgaben, Ende/Exit-Code)
vlog() {
    [ -z "$TC_VLOG" ] || echo "$(date '+%Y-%m-%d %H:%M:%S') [$(basename "$0")] $*" >> "$TC_VLOG" 2>/dev/null || true
}

# Verbose-Modus fuer early/late/error: eigenes Log, Bash-Trace jeder Zeile, Skript-Ende mit Exit-Code.
tc_script_init() {
    local name; name="$(basename "$0" .sh)"
    mkdir -p "$TC_LOGS_RAM"
    TC_VLOG="$TC_LOGS_RAM/$name.log"
    vlog "===== SKRIPT START: $name (PID $$) ====="
    # Trace: jede ausgefuehrte Zeile mit Zeitstempel (Sekunden seit 1970, EPOCHREALTIME), Datei, Zeile.
    # Enthaelt evtl. Hashes -> wird beim Kopieren auf den Stick gefiltert (sanitize_log).
    if exec {TC_XFD}>>"$TC_LOGS_RAM/$name.trace.log"; then
        BASH_XTRACEFD=$TC_XFD
        PS4='+ ${EPOCHREALTIME:-?} ${BASH_SOURCE[0]##*/}:${LINENO}: '
        set -x
    fi
    trap 'tc_on_exit $?' EXIT
}
tc_on_exit() {
    { set +x; } 2>/dev/null
    step_end "$1"
    vlog "===== SKRIPT ENDE: $(basename "$0") Exit $1 ====="
}

# Schritte: step <name> beendet den vorigen Schritt (Exit 0) und beginnt den neuen.
step() {
    step_end 0
    TC_STEP="$1"; TC_STEP_T0=$SECONDS
    log "--- $1 ---"
    vlog "SCHRITT START: $1"
}
step_end() {   # step_end <exit-code>
    [ -n "$TC_STEP" ] || return 0
    vlog "SCHRITT ENDE : $TC_STEP (Exit $1, $((SECONDS - TC_STEP_T0)) s)"
    TC_STEP=""
}

die() {
    log "FEHLER: $*"
    # Grund und Schritt fuer error.sh merken (Report, status.txt, FEHLER.txt, Bildschirm)
    printf '%s\n' "$*" > "$TC_RUN/fail-reason" 2>/dev/null || true
    printf '%s: %s\n' "$(basename "$0")" "${TC_STEP:-(vor dem ersten Schritt)}" > "$TC_RUN/fail-step" 2>/dev/null || true
    exit 1
}

# Befehl ausfuehren, Ausgabe ins Log (und ins Verbose-Log), Ende mit Exit-Code und Dauer.
_tc_exec() {
    local t0=$SECONDS out="$TC_RUN/cmd.out.$$"
    TC_RC=0
    "$@" > "$out" 2>&1 || TC_RC=$?
    cat "$out" >> "$TC_LOG" 2>/dev/null
    [ -z "$TC_VLOG" ] || sed 's/^/    | /' "$out" >> "$TC_VLOG" 2>/dev/null
    rm -f "$out"
    vlog "  ENDE (Exit $TC_RC, $((SECONDS - t0)) s): $*"
}

# Befehl ausfuehren; Fehler fuehrt nicht zum Abbruch (fuer optionale Schritte).
try() {
    log "+ $*"
    _tc_exec "$@"
    if [ "$TC_RC" -ne 0 ]; then
        log "WARNUNG: fehlgeschlagen (ignoriert, Exit $TC_RC): $*"
        return 1
    fi
}

# Befehl ausfuehren; Fehler bricht das Skript ab.
run() {
    log "+ $*"
    _tc_exec "$@"
    [ "$TC_RC" -eq 0 ] || die "Befehl fehlgeschlagen (Exit $TC_RC): $*"
}

# Befehl im Zielsystem (/target) ausfuehren. curtin ist im Installer-PATH vorhanden.
in_target() {
    curtin in-target --target=/target -- "$@"
}

# Bootmodus des laufenden Systems: "UEFI (Secure Boot an|aus|unbekannt)" oder "Legacy-BIOS".
# Der Installer richtet das Zielsystem im selben Modus ein (UEFI: GPT + ESP, BIOS: grub-pc).
# SecureBoot-Variable: 4 Byte Attribute, dann 1 Byte Wert (1 = an).
boot_mode() {
    local efi="${TC_SYSFS_EFI:-/sys/firmware/efi}" sb=""
    if [ ! -d "$efi" ]; then echo "Legacy-BIOS"; return 0; fi
    sb="$(od -An -tu1 -j4 -N1 "$efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c" 2>/dev/null | tr -d ' \n')"
    if [ -z "$sb" ] && command -v mokutil >/dev/null 2>&1; then
        case "$(mokutil --sb-state 2>/dev/null)" in
            *enabled*)  sb=1 ;;
            *disabled*) sb=0 ;;
        esac
    fi
    case "$sb" in
        1) echo "UEFI (Secure Boot an)" ;;
        0) echo "UEFI (Secure Boot aus)" ;;
        *) echo "UEFI (Secure Boot unbekannt)" ;;
    esac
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

# ---------------------------------------------------------------------------
# Fortschrittsanzeige waehrend der Installation (Textkonsole $TC_VT). Ohne sie sieht man nur den
# Live-Desktop und kann nicht erkennen, dass installiert wird (Rueckmeldung 2026-12-17).
# progress.sh zeichnet alle 3 s; vt_begin/vt_begin_fit (Report, Fehler) beenden sie.
# ---------------------------------------------------------------------------
TC_PROGRESS_STEPS=6

# Aktueller Schritt als "<Nummer>|<Text>". Quelle: letzte "start: subiquity/Install/install/..."-Zeile
# im Installer-Log und die letzte Schrittzeile von late.sh.
progress_phase() {
    local f last ls
    f="$(ls -t "$TC_INSTALLER_LOGDIR"/subiquity-server-debug.log* 2>/dev/null | head -n1 || true)"
    last=""
    [ -n "$f" ] && last="$(grep -o 'start: subiquity/Install/install/[A-Za-z0-9_/.-]*' "$f" 2>/dev/null | tail -n1 || true)"
    ls="$(grep -h '\[late\.sh\] --- ' "$TC_LOGS_RAM/late.log" 2>/dev/null | tail -n1 | sed -e 's/.*\[late\.sh\] --- //' -e 's/ ---$//' || true)"
    if [ -n "$ls" ]; then echo "6|Thin Client wird eingerichtet: $ls"; return; fi
    case "$last" in
        *postinstall*)        echo "5|Abschliessende Einrichtung (Sprachpakete, ggf. Updates)" ;;
        *system-upgrade*)     echo "4|Updates werden installiert" ;;
        *stage-curthooks*)    echo "4|System wird eingerichtet (Kernel, Bootloader)" ;;
        *stage-extract*)      echo "3|Xubuntu wird auf die Platte kopiert" ;;
        *stage-partitioning*) echo "2|Platte wird vorbereitet" ;;
        *)                    echo "1|Installation wird vorbereitet" ;;
    esac
}

# Einmal zeichnen. $1 = Startzeit (Sekunden seit 1970), $2 = Drehzeichen-Index
progress_draw() {
    local t0="$1" k="$2" p n txt min bar i spin host
    p="$(progress_phase)"; n="${p%%|*}"; txt="${p#*|}"
    min=$(( ( $(date +%s) - t0 ) / 60 ))
    host="$(state_load; echo "${TC_HOSTNAME:-}")"
    bar=""; for i in $(seq 1 "$TC_PROGRESS_STEPS"); do if [ "$i" -le "$n" ]; then bar="$bar######"; else bar="$bar......"; fi; done
    spin='|/-\'; spin="${spin:$(( k % 4 )):1}"
    vt_print '\033[H\033[1;97;44m\033[K  THIN CLIENT WIRD INSTALLIERT\033[K\n\033[K\033[0m\n'
    vt_print "\033[1;93m  Bitte NICHT ausschalten und den Stick NICHT abziehen.\033[0m\033[K\n\033[K\n"
    vt_print "\033[1;97m  Geraet       : ${host:-?}\033[K\n"
    vt_print "  Laeuft seit  : $min Min. (meist 15 bis 30 Min.)\033[K\n\033[K\n"
    vt_print "  Schritt $n von $TC_PROGRESS_STEPS : $txt\033[K\n\033[K\n"
    # Drehzeichen als Text (%s), nicht ueber %b: sonst wird "\\" + "\033[K" zu sichtbarem Text
    printf '  [%s]  %s\033[K\n\033[K\n\033[0m' "$bar" "$spin" >> "$TC_TTY" 2>/dev/null || true
    vt_print "  Danach erscheint hier der Report, dann schaltet sich das Geraet aus.\033[K\n"
    vt_print "  Den Stick erst abziehen, wenn das Geraet aus ist.\033[K\n\033[J"
}

# Anzeige im Hintergrund starten, vom Installer geloest (alle geerbten Dateideskriptoren zu, sonst
# wartet Subiquity auf das Ende der early-commands).
# Updates bei der Installation ueberspringen (TC_INSTALL_UPDATES='false'). Subiquity kennt dafuer
# keinen Schalter (updates: nur security|all); es ruft in postinstall unattended-upgrades im
# Zielsystem auf. Eine Sperrliste ".*" (Package-Blacklist = Liste regulaerer Ausdruecke) laesst
# es nichts aktualisieren. Die Datei kommt nach dem Kopieren des Systems (Schritt >= 4) ins Ziel;
# late.sh entfernt sie als Erstes wieder. Greift das nicht, laufen die Updates wie bisher.
TC_SKIP_UPDATES_FILE="etc/apt/apt.conf.d/99thinclient-skip-install-updates"
skip_updates_tick() {   # $1 = aktuelle Schrittnummer; Rueckgabe 0 = nichts mehr zu tun
    local tgt="${TC_TARGET:-/target}"
    [ -e "$TC_RUN/updates-skipped" ] && return 0
    grep -qx "TC_INSTALL_UPDATES='false'" "$TC_CONF" 2>/dev/null || return 0
    [ "$1" -ge 4 ] && [ "$1" -le 5 ] && [ -d "$tgt/etc/apt/apt.conf.d" ] || return 1
    printf '%s\n' '// Thin Client: Updates erst nach der Installation (entfernt von late.sh)' \
        'Unattended-Upgrade::Package-Blacklist { ".*"; };' > "$tgt/$TC_SKIP_UPDATES_FILE" || return 1
    date '+%H:%M:%S' > "$TC_RUN/updates-skipped"
}

progress_start() {
    rm -f "$TC_RUN/progress.stop"
    ( exec </dev/null >/dev/null 2>&1
      for fd in /proc/$BASHPID/fd/*; do n="${fd##*/}"; [ "$n" -gt 2 ] 2>/dev/null && eval "exec $n>&-"; done
      exec setsid -f /bin/bash "$(dirname "${BASH_SOURCE[0]}")/progress.sh" ) || true
}

progress_stop() {
    local pid
    [ -f "$TC_RUN/progress.pid" ] || return 0
    : > "$TC_RUN/progress.stop" 2>/dev/null || true
    pid="$(cat "$TC_RUN/progress.pid" 2>/dev/null || true)"
    [ -n "$pid" ] && kill "$pid" 2>/dev/null || true
    rm -f "$TC_RUN/progress.pid"
    sleep 0.3
}

vt_begin() {
    progress_stop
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
    progress_stop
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
    local report="$1" secs="$2" warning="${3:-}" end left rc reason="Zeit abgelaufen" kbd=0 _k
    vt_begin_fit 40
    vt_print '\033[H\033[2J\033[1;97;42m  INSTALLATION ABGESCHLOSSEN  \033[0m\n'
    vt_print '\033[1;93m  Installation abgeschlossen. Gerät schaltet sich aus.\n  Stick abziehen, dann einschalten.\033[0m\n\n'
    if [ -n "$warning" ]; then      # z. B. Stick nur "lazy" ausgehaengt oder Stick-Pruefung fehlgeschlagen
        vt_print '\033[1;97;41m  ACHTUNG: '
        vt_raw "$warning"
        vt_print '  \033[0m\n\n'
    fi
    vt_raw "$(tr -d '\r' < "$report" | cut -c1-"$(vt_cols)")"
    vt_print '\n\n\033[1;97m  Beliebige Taste: sofort ausschalten.\033[0m\n'

    # Tastatur oeffnen und Tastendruecke aus der Installationszeit verwerfen
    if [ -r "$TC_TTY_IN" ] && exec 7<"$TC_TTY_IN"; then
        kbd=1
        while read -rsn1 -t 0.05 -u 7 _k; do :; done
    fi
    log "Report-Anzeige laeuft (max. ${secs} s, Taste beendet vorzeitig)"
    end=$(( SECONDS + secs ))            # SECONDS: Bash-intern, kein Prozess pro Sekunde
    while :; do
        left=$(( end - SECONDS ))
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

# ---------------------------------------------------------------------------
# Schutz vor versehentlichem Loeschen (ab v0.4.5): Steht auf der Zielplatte schon etwas, muss
# vor dem Loeschen ein Zufallscode eingetippt werden (Rueckmeldung 2026-12-18: "Stick bleibt im
# Rechner stecken ... die Gefahr ist gross, dass man sich etwas zerschiesst").
# ---------------------------------------------------------------------------

# disk_content <platte>: beschreibt, was auf der Platte liegt (eine Zeile je Fund).
# Leere Ausgabe = Platte leer (keine Partitionstabelle, kein Dateisystem, keine Partitionen).
disk_content() {
    local d="$1" sig parts
    sig="$(wipefs --noheadings --output TYPE "$d" 2>/dev/null | sort -u | tr '\n' ' ' | trim)"
    parts="$(lsblk -lnpo NAME,SIZE,FSTYPE,LABEL "$d" 2>/dev/null | tail -n +2 | trim)"
    [ -n "$sig" ] && echo "Kennung der Platte: $sig"
    [ -n "$parts" ] && printf '%s\n' "$parts" | sed 's/^/Partition: /'
    return 0
}

# Kernel-Parameter tc.reinstall=1 setzt nur der GRUB-Eintrag "NEU INSTALLIEREN" (bewusste Wahl).
reinstall_chosen() {
    grep -qw 'tc.reinstall=1' "${TC_CMDLINE:-/proc/cmdline}" 2>/dev/null
}

# Vierstelliger Zufallscode 1000..9999 (Ziffern: gleich auf deutscher und US-Tastatur)
tc_random_code() {
    local n
    n="$(od -An -N4 -tu4 /dev/urandom 2>/dev/null | tr -dc 0-9)"
    echo $(( ${n:-$RANDOM} % 9000 + 1000 ))
}

# confirm_wipe <platte> <modell> <groesse-gb> <inhalt>
#   Rueckgabe 0 = Code richtig eingegeben, 1 = dreimal falsch / keine Tastatur, 2 = Zeit abgelaufen.
#   Leere Eingabe (z. B. klemmende Enter-Taste) zaehlt nicht als Versuch.
confirm_wipe() {
    local disk="$1" model="$2" gb="$3" content="$4" code tries=0 end left line rc r _k
    local secs="${TC_CONFIRM_TIMEOUT:-600}"
    code="$(tc_random_code)"
    if ! { [ -r "$TC_TTY_IN" ] && exec 7<"$TC_TTY_IN"; }; then
        log "Bestaetigung: Tastatur ($TC_TTY_IN) nicht lesbar"
        return 1
    fi
    # alte Tastendruecke verwerfen (nur an einer echten Konsole; in Tests ist die Eingabe eine Datei)
    [ -c "$TC_TTY_IN" ] && while read -rsn1 -t 0.05 -u 7 _k; do :; done
    stty -F "$TC_TTY" icanon echo 2>/dev/null || true
    setterm --cursor on >> "$TC_TTY" 2>/dev/null || true
    end=$(( SECONDS + secs ))
    while :; do
        left=$(( end - SECONDS ))
        if [ "$left" -le 0 ]; then rc=2; break; fi
        vt_print '\033[H\033[2J\033[1;97;41m'
        vt_print "\n  !!!  ACHTUNG - DIESE PLATTE IST NICHT LEER  !!!  \033[0m\n\n"
        vt_print "\033[1;97m  Die Thin-Client-Installation wuerde sie VOLLSTAENDIG LOESCHEN:\n\n"
        vt_print "    Platte  : $disk  $model\n    Groesse : $gb GB\n\033[0m"
        vt_raw "$(printf '%s\n' "$content" | head -n 12 | cut -c1-90 | sed 's/^/    /')"
        vt_print "\n\n\033[1;93m  Nur wenn dieser Rechner geloescht werden soll, diesen Code eingeben\n"
        vt_print "  (Zifferntasten oben auf der Tastatur) und Enter druecken:\033[0m\n\n"
        vt_print "\033[1;97;44m        $code        \033[0m\n\n"
        [ "$tries" -gt 0 ] && vt_print "\033[1;91m  Falscher Code ($tries von 3 Versuchen).\033[0m\n"
        vt_print "\033[1;97m  Sonst nichts tun: nach $(( (left + 59) / 60 )) Min. Ausschalten, ohne etwas zu loeschen.\033[0m\n\n"
        vt_print "  Code: "
        read -r -t "$left" -u 7 line; r=$?
        if [ "$r" -ne 0 ]; then
            # Zeit abgelaufen (>128) oder Eingabe beendet (EOF): nichts loeschen
            if [ "$r" -gt 128 ]; then rc=2; else rc=1; fi
            break
        fi
        line="${line//[[:space:]]/}"
        [ -z "$line" ] && continue
        if [ "$line" = "$code" ]; then rc=0; break; fi
        tries=$(( tries + 1 ))
        log "Bestaetigung: falscher Code ($tries von 3)"
        if [ "$tries" -ge 3 ]; then rc=1; break; fi
    done
    exec 7<&-
    setterm --cursor off >> "$TC_TTY" 2>/dev/null || true
    return "$rc"
}

# abort_no_wipe <grund> <platte>: nichts loeschen, Hinweis zeigen, auf dem Stick vermerken, ausschalten.
abort_no_wipe() {
    local why="$1" disk="$2"
    log "ABGEBROCHEN ohne Loeschen: $why (Platte $disk)"
    mkdir -p "$TC_DATA/reports" 2>/dev/null
    echo "$(date '+%Y-%m-%d %H:%M:%S %Z') Installation abgebrochen, nichts geloescht: $why (Platte $disk)" \
        >> "$TC_DATA/reports/abgebrochen.txt" 2>/dev/null || true
    vt_print '\033[H\033[2J\033[1;97;42m\n  ABGEBROCHEN - ES WURDE NICHTS GELOESCHT  \033[0m\n\n'
    vt_print "\033[1;97m  Grund: $why\n\n"
    vt_print "  Bitte den Stick abziehen. Der Rechner schaltet sich gleich aus.\033[0m\n"
    sleep "${TC_ABORT_WAIT:-20}"
    tc_poweroff
}

# ---------------------------------------------------------------------------
# Pruefung der Dateien auf dem Stick (vor dem Aushaengen, nach sync).
#   verify_stick_files <report-ordner> <sha256-des-original-schluessels>
#   Ergebnis: STICK_CHECK_OK=1|0, STICK_CHECK_LINES (eine Zeile je Datei),
#             STICK_CHECK_FAILED (Kurzliste der Fehler, leer wenn alles ok)
#   Vorher sollte der Seiten-Cache verworfen sein, damit wirklich vom Stick gelesen wird.
# ---------------------------------------------------------------------------
STICK_FILES="report.txt admin_ed25519 admin_ed25519.pub known_hosts connect.cmd"
verify_stick_files() {
    local dir="$1" want="$2" f res got
    STICK_CHECK_OK=1; STICK_CHECK_LINES=""; STICK_CHECK_FAILED=""
    for f in $STICK_FILES; do
        if [ ! -e "$dir/$f" ]; then res="FEHLT"
        elif [ ! -s "$dir/$f" ]; then res="LEER"
        else res="ok"; fi
        if [ "$f" = "admin_ed25519" ] && [ "$res" = "ok" ]; then
            got="$(sha256sum < "$dir/$f" 2>/dev/null | cut -d' ' -f1)"
            if [ -n "$want" ] && [ "$got" = "$want" ]; then
                res="ok (SHA-256 stimmt mit Original ueberein)"
            else
                res="PRUEFSUMME FALSCH (Kopie beschaedigt)"
            fi
        fi
        STICK_CHECK_LINES="${STICK_CHECK_LINES}$(printf '  %-18s %s' "$f" "$res")"$'\n'
        case "$res" in
            ok*) ;;
            *) STICK_CHECK_OK=0; STICK_CHECK_FAILED="${STICK_CHECK_FAILED:+$STICK_CHECK_FAILED, }$f: $res" ;;
        esac
    done
}

# ---------------------------------------------------------------------------
# connect.cmd fuer Windows erzeugen.  write_connect_cmd <datei> <ip> <hostname>
#   - kopiert den Schluessel in einen eindeutigen Ordner %TEMP%\tc-ssh-<Zufall>
#   - loescht beim Start Reste frueherer Laeufe (%TEMP%\tc-ssh-*)
#   - Rechte per icacls nur fuer den aktuellen Benutzer (Windows-OpenSSH verlangt das)
#   - loescht den Ordner nach ssh IMMER, auch wenn ssh mit Fehler endet
#   (Wird das Fenster hart geschlossen, raeumt der naechste Start die Reste weg.)
# ---------------------------------------------------------------------------
write_connect_cmd() {
    local f="$1" ip="$2" host="$3"
    {
        printf '@echo off\nsetlocal EnableExtensions\n'
        printf 'rem ==== xubuntu-thinclient-builder: SSH-Verbindung zu %s als admin ====\n' "$host"
        printf 'rem Laeuft per Doppelklick direkt vom Stick. Benoetigt Windows-OpenSSH (Bordmittel).\n'
        printf 'set "TC_IP=%s"\nset "TC_HOST=%s"\n' "$ip" "$host"
        cat <<'EOF'
set "SRC=%~dp0"
where ssh >nul 2>&1 || (echo FEHLER: OpenSSH-Client fehlt. Windows-Einstellungen ^> Optionale Features ^> OpenSSH-Client. & pause & exit /b 1)
rem Reste frueherer Laeufe entfernen (Fenster geschlossen, Absturz ...)
for /d %%D in ("%TEMP%\tc-ssh-*") do call :cleanup "%%~fD"
rem Eindeutiger Arbeitsordner mit Zufallsnamen
:newdir
set "WD=%TEMP%\tc-ssh-%RANDOM%%RANDOM%%RANDOM%"
if exist "%WD%" goto newdir
mkdir "%WD%" || (echo FEHLER: Ordner "%WD%" konnte nicht angelegt werden. & pause & exit /b 1)
set "KEY=%WD%\admin_ed25519"
set "KH=%WD%\known_hosts"
copy /y "%SRC%admin_ed25519" "%KEY%" >nul 2>&1 || (echo FEHLER: Schluessel nicht gefunden: "%SRC%admin_ed25519" & call :cleanup "%WD%" & pause & exit /b 1)
copy /y "%SRC%known_hosts" "%KH%" >nul 2>&1
icacls "%KEY%" /inheritance:r >nul
icacls "%KEY%" /grant:r "%USERDOMAIN%\%USERNAME%:R" >nul 2>&1 || icacls "%KEY%" /grant:r "%USERNAME%:R" >nul
if "%TC_IP%"=="unbekannt" set "TC_IP=%TC_HOST%"
echo Verbinde mit admin@%TC_IP% ...
ssh -i "%KEY%" -o StrictHostKeyChecking=accept-new -o "UserKnownHostsFile=\"%KH%\"" -o IdentitiesOnly=yes admin@%TC_IP%
set "RC=%ERRORLEVEL%"
call :cleanup "%WD%"
if exist "%WD%" echo WARNUNG: Temporaerer Schluessel konnte nicht geloescht werden: "%WD%" - bitte von Hand loeschen.
if not "%RC%"=="0" (echo. & echo SSH beendet mit Code %RC%. IP geaendert? Dann TC_IP oben in dieser Datei anpassen. & pause)
endlocal & exit /b %RC%

:cleanup
rem Schreibschutz (nur Leserecht) aufheben und Ordner samt Schluessel loeschen
icacls "%~1" /grant "%USERNAME%:F" /T /C >nul 2>&1
rd /s /q "%~1" >nul 2>&1
exit /b 0
EOF
    } > "$f"
    sed -i 's/$/\r/' "$f"           # CRLF fuer cmd.exe
}

# ===========================================================================
# Diagnose-Logs auf dem Stick (Erfolg UND Fehler): reports/<hostname>/logs/
#   FEHLER.txt          nur bei Fehler: Schritt, Grund, letzte 200 Logzeilen (oberste Datei)
#   skripte/            early/late/error/install-cisco: Verbose-Log + Bash-Trace
#   installer/          /var/log/installer komplett (Subiquity, curtin, cloud-init) + cloud-init der Live-Sitzung
#   system/             journalctl -b, dmesg, lsblk, blkid, ip a, lspci, lsusb, cpuinfo, free
#   PRUEFUNG-GEHEIMNISSE.txt  Ergebnis der grep-Pruefung nach dem Kopieren
# Alles wird VOR dem Kopieren gefiltert (sanitize_log) und DANACH per grep geprueft (check_secrets).
# ===========================================================================

# Geheimnisse aus einer Textdatei entfernen: sanitize_log <quelle> <ziel>
#   - private Schluessel (-----BEGIN ... PRIVATE KEY----- bis -----END ...-----, auch einzeilig)
#   - crypt-Hashes ($1$, $5$, $6$, $y$, $2b$ ...)
#   - Werte hinter password/passwd/passphrase/hashed_passwd/secret/token (: oder =)
#   - Tailscale-Schluessel (tskey-...)
sanitize_log() {
    awk '
        inkey { if ($0 ~ /-----END [A-Z0-9 ]*PRIVATE KEY-----/) inkey = 0; next }
        /-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----/ {
            if ($0 !~ /-----END [A-Z0-9 ]*PRIVATE KEY-----/) inkey = 1
            line = $0
            sub(/-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----.*/, "<PRIVATER SCHLUESSEL ENTFERNT>", line)
            print line; next
        }
        { print }
    ' "$1" | sed -E \
        -e 's/\$(1|2a|2b|2y|5|6|7|y|gy)\$[^[:space:]"'"'"',;:]+/<HASH ENTFERNT>/g' \
        -e 's/tskey-[A-Za-z0-9_-]+/<TAILSCALE-KEY ENTFERNT>/g' \
        -e 's/((pass(word|wd|phrase)?|hashed_passwd|secret|token)["'"'"']?[[:space:]]*[:=][[:space:]]*)("[^"]*"|'"'"'[^'"'"']*'"'"'|[^[:space:],;}]+)/\1<ENTFERNT>/Ig' \
        > "$2"
}

# Befehl fuer die Systeminfo ausfuehren und gefiltert speichern: diag_cmd <ziel> <befehl...>
diag_cmd() {
    local out="$1" tmp="$TC_RUN/diag.tmp.$$" rc=0
    shift
    if ! command -v "$1" >/dev/null 2>&1; then echo "nicht verfuegbar: $1" > "$out"; return 0; fi
    { echo "# $*  ($(date '+%Y-%m-%d %H:%M:%S'))"; } > "$tmp"
    "$@" >> "$tmp" 2>&1 || rc=$?
    echo "# Exit $rc" >> "$tmp"
    sanitize_log "$tmp" "$out"
    rm -f "$tmp"
}

# FEHLER.txt: fehlgeschlagener Schritt, Grund, letzte 200 Logzeilen. write_fehler_txt <ziel>
write_fehler_txt() {
    local out="$1" step reason src name tmp="$TC_RUN/fehler.tmp.$$"
    step="$(head -n1 "$TC_RUN/fail-step" 2>/dev/null)"
    reason="$(head -n1 "$TC_RUN/fail-reason" 2>/dev/null)"
    name="${step%%:*}"; name="${name%.sh}"
    src=""
    [ -n "$name" ] && [ -f "$TC_LOGS_RAM/$name.log" ] && src="$TC_LOGS_RAM/$name.log"
    if [ -z "$src" ]; then
        # Kein Skript-Fehler gemeldet (z. B. Abbruch im Installer selbst): Installer-Log nehmen
        for f in "$TC_INSTALLER_LOGDIR/subiquity-server-debug.log" "$TC_INSTALLER_LOGDIR/curtin-install.log"; do
            [ -f "$f" ] && { src="$f"; break; }
        done
    fi
    [ -n "$src" ] || src="$(ls -t "$TC_LOGS_RAM"/*.log 2>/dev/null | grep -v -e '\.trace\.log$' -e '/error\.log$' | head -n1)"
    {
        echo "================== INSTALLATION FEHLGESCHLAGEN =================="
        echo "Zeit          : $(date '+%Y-%m-%d %H:%M:%S %Z')"
        echo "Hostname      : ${TC_HOSTNAME:-noch nicht festgelegt}"
        echo "Schritt       : ${step:-unbekannt (Abbruch ausserhalb der Thin-Client-Skripte, siehe installer/)}"
        echo "Grund         : ${reason:-unbekannt}"
        echo "Weitere Logs  : skripte/, installer/, system/ (in diesem Ordner)"
        echo "================================================================="
        echo
        if [ -n "$src" ]; then
            echo "=== Letzte 200 Zeilen aus $(basename "$src") ==="
            tail -n 200 "$src"
        else
            echo "(kein Log gefunden)"
        fi
    } > "$tmp"
    sanitize_log "$tmp" "$out"
    sed -i 's/$/\r/' "$out"          # CRLF fuer Windows-Editor
    rm -f "$tmp"
}

# Nach dem Kopieren: per grep auf Geheimnisse pruefen. Treffer-Dateien werden geloescht.
#   check_secrets <logs-ordner>  -> SECRET_CHECK_RESULT (Klartext)
check_secrets() {
    local dir="$1" pats="$TC_RUN/secret-pats.$$" hits v n=0
    : > "$pats"
    for v in "${TC_ADMIN_HASH:-}" "${TC_USER_HASH:-}"; do
        [ -n "$v" ] && printf '%s\n' "$v" >> "$pats"
    done
    # Gespeichertes RDP-Passwort (automatische Anmeldung): kodiert und im Klartext. Nur Datei ->
    # Datei, nie ueber eine Variable (Bash-Trace).
    # Je Verbindung eine Datei (rdp-autologin, rdp-autologin-2 ... ab v0.4.1).
    for v in "$TC_DATA"/autoinstall/rdp-autologin "$TC_DATA"/autoinstall/rdp-autologin-[2-9]; do
        [ -s "$v" ] || continue
        tr -d '\r\n' < "$v" >> "$pats"; echo >> "$pats"
        base64 -d "$v" >> "$pats" 2>/dev/null; echo >> "$pats"
    done
    # Tailscale-Auth-Key (Fernzugang, ab v0.8.0): nur Datei -> Datei
    if [ -s "$TC_DATA/autoinstall/tailscale-authkey" ]; then
        tr -d '\r\n' < "$TC_DATA/autoinstall/tailscale-authkey" >> "$pats"; echo >> "$pats"
    fi
    sed -i '/^$/d' "$pats"     # leere Zeile wuerde bei grep -F auf JEDE Datei passen
    # Inhalt des privaten Admin-Schluessels (falls schon erzeugt): Base64-Zeilen ab 20 Zeichen
    if [ -n "${TC_REPORT_DIR:-}" ] && [ -f "$TC_REPORT_DIR/admin_ed25519" ]; then
        grep -v -- '-----' "$TC_REPORT_DIR/admin_ed25519" | tr -d '\r' | awk 'length($0) >= 20' >> "$pats"
    fi
    hits="$( {
        grep -rlE -e '\$(1|2a|2b|2y|5|6|7|y|gy)\$[./A-Za-z0-9]' -e '-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----' -e 'tskey-[A-Za-z0-9]' "$dir"
        [ -s "$pats" ] && grep -rlF -f "$pats" "$dir"
    } 2>/dev/null | sort -u)"
    rm -f "$pats"
    if [ -z "$hits" ]; then
        SECRET_CHECK_RESULT="OK - keine Passwort-Hashes, privaten Schluessel oder Zugangsdaten gefunden"
    else
        while IFS= read -r v; do
            [ -n "$v" ] || continue
            rm -f "$v"; n=$((n + 1))
            log "WARNUNG: Geheimnis in Log gefunden - Datei entfernt: ${v#$dir/}"
        done <<< "$hits"
        SECRET_CHECK_RESULT="$n Datei(en) mit Geheimnissen gefunden und GELOESCHT: $(printf '%s' "$hits" | sed "s#^$dir/##" | tr '\n' ' ')"
    fi
    printf 'Geheimnis-Pruefung (%s): %s\r\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$SECRET_CHECK_RESULT" > "$dir/PRUEFUNG-GEHEIMNISSE.txt"
    log "Geheimnis-Pruefung logs/: $SECRET_CHECK_RESULT"
}

# Alles sammeln: collect_diag_logs <ziel-ordner .../logs> <ok|fehler>
collect_diag_logs() {
    local dest="$1" mode="$2" f rel out xt="$-"
    { set +x; } 2>/dev/null                      # Sammeln selbst nicht tracen
    log "Diagnose-Logs sammeln -> $dest ($mode)"
    mkdir -p "$dest/skripte" "$dest/installer" "$dest/system" || { log "FEHLER: $dest nicht anlegbar"; return 1; }
    # 1. eigene Skript-Logs (Verbose + Trace) aus dem RAM, dazu Zustand und Gesamt-Log
    for f in "$TC_LOGS_RAM"/*; do
        [ -f "$f" ] && sanitize_log "$f" "$dest/skripte/$(basename "$f")"
    done
    [ -f "$TC_STATE" ] && sanitize_log "$TC_STATE" "$dest/skripte/state.env"
    # 2. Installer-Logs komplett. Dateinamen FAT-tauglich machen; Binaerdateien nur auflisten.
    if [ -d "$TC_INSTALLER_LOGDIR" ]; then
        while IFS= read -r -d '' f; do
            rel="${f#"$TC_INSTALLER_LOGDIR"/}"
            out="$dest/installer/$(printf '%s' "$rel" | tr ':*?"<>|\\' '________')"
            mkdir -p "$(dirname "$out")"
            if [ ! -s "$f" ] || grep -Iq . "$f" 2>/dev/null; then
                sanitize_log "$f" "$out"
            else
                echo "$rel" >> "$dest/installer/_binaerdateien-nicht-kopiert.txt"
            fi
        done < <(find "$TC_INSTALLER_LOGDIR" -type f -print0 2>/dev/null)
    else
        echo "$TC_INSTALLER_LOGDIR nicht vorhanden" > "$dest/installer/_nicht-vorhanden.txt"
    fi
    for f in "$TC_VARLOG/cloud-init.log" "$TC_VARLOG/cloud-init-output.log"; do
        [ -f "$f" ] || continue
        mkdir -p "$dest/installer/cloud-init-live-system"
        sanitize_log "$f" "$dest/installer/cloud-init-live-system/$(basename "$f")"
    done
    # 3. Journal, Kernel, Systeminfo
    diag_cmd "$dest/system/journal.log"  journalctl -b --no-pager -o short-precise
    diag_cmd "$dest/system/dmesg.log"    dmesg
    diag_cmd "$dest/system/lsblk.txt"    lsblk -o NAME,SIZE,TYPE,TRAN,RM,RO,MODEL,SERIAL,FSTYPE,LABEL,MOUNTPOINTS
    diag_cmd "$dest/system/blkid.txt"    blkid
    diag_cmd "$dest/system/ip-a.txt"     ip a
    diag_cmd "$dest/system/lspci.txt"    lspci -nnk
    diag_cmd "$dest/system/lsusb.txt"    lsusb
    diag_cmd "$dest/system/cpuinfo.txt"  cat /proc/cpuinfo
    diag_cmd "$dest/system/free.txt"     free -h
    { echo "Bootmodus: $(boot_mode)"; } > "$dest/system/bootmodus.txt" 2>/dev/null
    [ -d "${TC_SYSFS_EFI:-/sys/firmware/efi}" ] && diag_cmd "$dest/system/efibootmgr.txt" efibootmgr -v
    # 4. Fehlerfall: FEHLER.txt ganz oben im Ordner
    [ "$mode" = "fehler" ] && write_fehler_txt "$dest/FEHLER.txt"
    # 5. Nachpruefen
    check_secrets "$dest"
    sync
    case "$xt" in *x*) set -x ;; esac
    return 0
}
