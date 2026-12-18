#!/bin/bash
# Tests fuer die Rueckfrage vor dem Loeschen (ab v0.4.5), laeuft auch in Git Bash ohne Root:
#   - disk_content: leere / nicht leere Platte (wipefs, lsblk als Attrappen)
#   - reinstall_chosen: nur mit tc.reinstall=1 auf der Kernel-Kommandozeile
#   - tc_random_code: vierstellig, 1000..9999
#   - confirm_wipe: richtiger Code, falscher Code (3 Versuche), leere Eingaben zaehlen nicht,
#     Eingabe zu Ende, keine Tastatur, Zeit abgelaufen
#   - abort_no_wipe: Vermerk auf dem Stick, Hinweis am Bildschirm, Ausschalten
#   - Entscheidung in early.sh (Block "Zielplatte pruefen"): leer / NEU INSTALLIEREN / abgewaehlt /
#     Code richtig / Code falsch -> nie mit Exit 0 weiter
# Aufruf: bash tests/test-wipe-confirm.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPTS="$ROOT/src/payload/scripts"
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
export TC_RUN="$W/run" TC_DATA="$W/data" TC_TTY="$W/tty" TC_TEST_POWEROFF_FILE="$W/poweroff" TC_ABORT_WAIT=0
mkdir -p "$TC_RUN" "$TC_DATA"
# shellcheck disable=SC1091
. "$SCRIPTS/common.sh"
TC_LOG="$W/test.log"

FAIL=0
ok()   { echo "OK   $1"; }
bad()  { echo "FAIL $1"; FAIL=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 -> '$3' (erwartet '$2')"; fi; }
has()   { if grep -qF -- "$2" "$3"; then ok "$1"; else bad "$1 (fehlt: '$2')"; fi; }
hasnt() { if grep -qF -- "$2" "$3"; then bad "$1 (unerwartet: '$2')"; else ok "$1"; fi; }

# Attrappen: Inhalt der Platte steht in $W/sig (wipefs) und $W/parts (lsblk ohne Kopfzeile)
wipefs() { cat "$W/sig" 2>/dev/null; }
lsblk()  { echo "/dev/sda 64G"; cat "$W/parts" 2>/dev/null; }
stty()   { :; }
setterm() { :; }
empty_disk() { : > "$W/sig"; : > "$W/parts"; }

echo "--- disk_content ---"
empty_disk
check "leere Platte -> keine Ausgabe" "" "$(disk_content /dev/sda)"
printf 'gpt\nPMBR\n' > "$W/sig"
printf '/dev/sda1 100M vfat SYSTEM\n/dev/sda2 63.9G ntfs Windows\n' > "$W/parts"
disk_content /dev/sda > "$W/dc"
has "Kennung genannt"          "Kennung der Platte: PMBR gpt" "$W/dc"
has "Windows-Partition genannt" "Partition: /dev/sda2 63.9G ntfs Windows" "$W/dc"
: > "$W/parts"
check "nur Partitionstabelle -> nicht leer" "Kennung der Platte: PMBR gpt" "$(disk_content /dev/sda)"
: > "$W/sig"; echo "/dev/sda1 64G ext4" > "$W/parts"
check "nur Partition -> nicht leer" "Partition: /dev/sda1 64G ext4" "$(disk_content /dev/sda)"

echo "--- reinstall_chosen ---"
echo "BOOT_IMAGE=/casper/vmlinuz autoinstall noprompt tc.reinstall=1 fsck.mode=skip --- quiet" > "$W/cmd1"
echo "BOOT_IMAGE=/casper/vmlinuz autoinstall noprompt fsck.mode=skip --- quiet" > "$W/cmd2"
echo "BOOT_IMAGE=/casper/vmlinuz autoinstall tc.reinstall=10 ---" > "$W/cmd3"
TC_CMDLINE="$W/cmd1" reinstall_chosen && ok "mit tc.reinstall=1 -> gewaehlt" || bad "tc.reinstall=1 nicht erkannt"
TC_CMDLINE="$W/cmd2" reinstall_chosen && bad "ohne Parameter als gewaehlt erkannt" || ok "ohne Parameter -> nicht gewaehlt"
TC_CMDLINE="$W/cmd3" reinstall_chosen && bad "tc.reinstall=10 als gewaehlt erkannt" || ok "tc.reinstall=10 -> nicht gewaehlt"
TC_CMDLINE="$W/fehlt" reinstall_chosen && bad "fehlende Kommandozeile als gewaehlt erkannt" || ok "Kommandozeile fehlt -> nicht gewaehlt"

echo "--- tc_random_code ---"
okc=1; seen=""
for _ in $(seq 1 50); do
    c="$(tc_random_code)"
    [[ "$c" =~ ^[1-9][0-9]{3}$ ]] || okc=0
    seen="$seen $c"
done
check "50 Codes vierstellig 1000..9999" 1 "$okc"
check "Codes nicht alle gleich" 1 "$( [ "$(echo $seen | tr ' ' '\n' | sort -u | wc -l)" -gt 1 ] && echo 1 || echo 0)"

echo "--- confirm_wipe ---"
# Der Code wird zufaellig gebildet; fuer den Test fest vorgeben
tc_random_code() { echo 4711; }
run_confirm() {   # $1 = Eingabezeilen (printf-Format); Ergebnis in RC, Bildschirm in $W/tty
    : > "$TC_TTY"; printf "$1" > "$W/in"
    TC_TTY_IN="$W/in" confirm_wipe /dev/sda "Samsung SSD" 64 "Partition: /dev/sda2 63.9G ntfs Windows"
    RC=$?
}
run_confirm '4711\n';                 check "richtiger Code -> 0" 0 "$RC"
has "Bildschirm: Warnung"             "DIESE PLATTE IST NICHT LEER" "$TC_TTY"
has "Bildschirm: Platte und Modell"   "/dev/sda  Samsung SSD" "$TC_TTY"
has "Bildschirm: Inhalt"              "/dev/sda2 63.9G ntfs Windows" "$TC_TTY"
has "Bildschirm: Code"                "4711" "$TC_TTY"
has "Bildschirm: Hinweis Ausschalten" "Ausschalten, ohne etwas zu loeschen" "$TC_TTY"
run_confirm ' 47 11 \n';              check "Code mit Leerzeichen -> 0" 0 "$RC"
run_confirm '1\n2\n3\n4711\n';        check "dreimal falsch -> 1 (vierter Versuch zaehlt nicht)" 1 "$RC"
has "Bildschirm: falscher Code"       "Falscher Code (2 von 3 Versuchen)" "$TC_TTY"
run_confirm '1\n4711\n';              check "einmal falsch, dann richtig -> 0" 0 "$RC"
run_confirm '\n\n\n\n\n4711\n';       check "fuenf leere Eingaben zaehlen nicht -> 0" 0 "$RC"
run_confirm '\n\n\n\n\n';             check "nur Enter, dann Eingabe zu Ende -> 1" 1 "$RC"
run_confirm '';                       check "keine Eingabe (EOF) -> 1" 1 "$RC"
: > "$TC_TTY"; TC_TTY_IN="$W/gibtsnicht" confirm_wipe /dev/sda m 64 x; RC=$?
check "Tastatur nicht lesbar -> 1" 1 "$RC"
# Zeit abgelaufen: Eingabe aus einer FIFO, die nie etwas liefert
if mkfifo "$W/fifo" 2>/dev/null; then
    ( exec 9>"$W/fifo"; sleep 4 ) &
    : > "$TC_TTY"; TC_CONFIRM_TIMEOUT=1 TC_TTY_IN="$W/fifo" confirm_wipe /dev/sda m 64 x; RC=$?
    check "keine Eingabe innerhalb der Zeit -> 2" 2 "$RC"
    wait
else
    echo "SKIP Zeitablauf (mkfifo nicht verfuegbar)"
fi

echo "--- abort_no_wipe ---"
: > "$TC_TTY"; rm -f "$W/poweroff"
abort_no_wipe "Code nicht bestaetigt" /dev/sda
has "Vermerk auf dem Stick"            "Installation abgebrochen, nichts geloescht: Code nicht bestaetigt (Platte /dev/sda)" "$TC_DATA/reports/abgebrochen.txt"
has "Bildschirm: nichts geloescht"     "ES WURDE NICHTS GELOESCHT" "$TC_TTY"
has "Bildschirm: Stick abziehen"       "Bitte den Stick abziehen" "$TC_TTY"
has "ausgeschaltet"                    "POWEROFF" "$W/poweroff"

echo "--- Entscheidung in early.sh ---"
BLOCK="$W/block.sh"
sed -n '/^step "Zielplatte pruefen"/,/^step "Hostname bilden"/p' "$SCRIPTS/early.sh" | sed '$d' > "$BLOCK"
grep -q 'confirm_wipe' "$BLOCK" && ok "Block aus early.sh gelesen" || bad "Block nicht gefunden"
# Block in einer Subshell ausfuehren; exit dort beendet nur die Subshell
decide() {   # $1 = TC_WIPE_CONFIRM, $2 = Kommandozeile, $3 = Eingabe; Ergebnis: "rc CONFIRMED"
    echo "$2" > "$W/cmdline"; printf "$3" > "$W/in"; : > "$TC_TTY"; rm -f "$W/poweroff"
    (
        step() { :; }; vt_begin() { :; }
        TARGET=/dev/sda TARGET_MODEL=m TARGET_SIZE=64000000000 TC_WIPE_CONFIRM="$1"
        TC_CMDLINE="$W/cmdline" TC_TTY_IN="$W/in"
        [ -z "$1" ] && unset TC_WIPE_CONFIRM
        . "$BLOCK"
        echo "weiter $CONFIRMED"
    ) > "$W/decide.out" 2>&1
    echo "$? $(grep -o 'weiter [01]' "$W/decide.out" | tail -n1)"
}
NORM="BOOT_IMAGE=x autoinstall noprompt --- quiet"
REIN="BOOT_IMAGE=x autoinstall noprompt tc.reinstall=1 --- quiet"
empty_disk
check "leere Platte: ohne Frage weiter"          "0 weiter 0" "$(decide true "$NORM" '')"
hasnt "leere Platte: kein Code am Bildschirm"    "NICHT LEER" "$TC_TTY"
printf 'gpt\n' > "$W/sig"; echo "/dev/sda1 64G ntfs Windows" > "$W/parts"
check "nicht leer, richtiger Code: weiter, bestaetigt" "0 weiter 1" "$(decide true "$NORM" '4711\n')"
check "nicht leer, Schalter fehlt (alter Stick): fragt" "0 weiter 1" "$(decide '' "$NORM" '4711\n')"
check "nicht leer, falscher Code: Abbruch Exit 3" "3 " "$(decide true "$NORM" '1\n2\n3\n')"
has   "Abbruch: ausgeschaltet"                   "POWEROFF" "$W/poweroff"
check "nicht leer, keine Eingabe: Abbruch Exit 3" "3 " "$(decide true "$NORM" '')"
check "nicht leer, NEU INSTALLIEREN: ohne Frage weiter" "0 weiter 0" "$(decide true "$REIN" '')"
hasnt "NEU INSTALLIEREN: kein Code am Bildschirm" "NICHT LEER" "$TC_TTY"
check "nicht leer, Rueckfrage abgewaehlt: ohne Frage weiter" "0 weiter 0" "$(decide false "$NORM" '')"
check "early.sh: Countdown entfaellt nach Code" 1 "$(grep -c 'COUNT=15; \[ "\$CONFIRMED" = 1 \] && COUNT=0' "$SCRIPTS/early.sh")"
check "early.sh: Pruefung vor der Hostname-Reservierung" 1 "$( [ "$(grep -n 'step "Zielplatte pruefen"' "$SCRIPTS/early.sh" | cut -d: -f1)" -lt "$(grep -n 'mkdir "\$TC_DATA/reports/\$cand"' "$SCRIPTS/early.sh" | cut -d: -f1)" ] && echo 1 || echo 0)"

echo
if [ "$FAIL" = 0 ]; then echo "ALLE TESTS OK"; else echo "FEHLER"; exit 1; fi
