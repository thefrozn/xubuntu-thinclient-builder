#!/bin/bash
# =============================================================================
#  early.sh - laeuft als Subiquity "early-command" im Live-System (root),
#  BEVOR Platten geprueft oder beschrieben werden.
#
#  Aufgaben:
#   1. Daten-Partition (TCDATA) pruefen: beschreibbar, auf demselben Stick wie das Boot-Medium
#   2. Zielplatte bestimmen: groesste interne Platte, niemals USB / Boot-Stick / SD-Karte
#   3. Hostnamen bilden (vendor-cpu-ramG-diskG-mac4), eindeutig gegenueber /reports
#   4. Platzhalter in /autoinstall.yaml ersetzen (Subiquity liest die Datei danach neu ein)
#   2b. Ist die Zielplatte nicht leer: Zufallscode verlangen (ausser "NEU INSTALLIEREN" im
#       Startmenue gewaehlt oder TC_WIPE_CONFIRM=false). Ohne richtigen Code: nichts loeschen,
#       ausschalten (abort_no_wipe).
#   5. 15 Sekunden deutliche Warnung mit Countdown anzeigen (entfaellt nach richtigem Code)
#  Bei jedem Fehler: Exit != 0 -> Subiquity bricht ab und ruft error.sh auf.
#  Es wird dann NICHTS geloescht.
# =============================================================================
set -uo pipefail
. "$(dirname "$0")/common.sh"

tc_script_init
log "===== early.sh gestartet ====="
step "Stick pruefen"
require_data_partition
conf_load
# Bootmodus: Subiquity installiert im selben Modus (UEFI -> GPT + ESP, BIOS -> grub-pc)
TC_BOOTMODE="$(boot_mode)"
state_set TC_BOOTMODE "$TC_BOOTMODE"
log "Bootmodus: $TC_BOOTMODE (/sys/firmware/efi $([ -d "${TC_SYSFS_EFI:-/sys/firmware/efi}" ] && echo vorhanden || echo fehlt))"

# --- 1. Boot-Medium und Daten-Partition muessen auf demselben Stick liegen -------------------
DATA_DEV="$(findmnt -no SOURCE "$TC_DATA")"
DATA_DISK="$(parent_disk "$DATA_DEV")"
BOOT_DEV="$(findmnt -no SOURCE /cdrom 2>/dev/null || true)"
[ -z "$BOOT_DEV" ] && BOOT_DEV="$(blkid -t LABEL=TCBOOT -o device | head -n1)"
BOOT_DISK="$(parent_disk "$BOOT_DEV")"
log "Daten-Partition: $DATA_DEV (Disk $DATA_DISK), Boot-Medium: ${BOOT_DEV:-?} (Disk ${BOOT_DISK:-?})"
[ -n "$DATA_DISK" ] || die "Datentraeger der Daten-Partition nicht ermittelbar."
if [ -n "$BOOT_DISK" ] && [ "$BOOT_DISK" != "$DATA_DISK" ]; then
    die "TCDATA ($DATA_DISK) liegt nicht auf dem Boot-Stick ($BOOT_DISK). Bitte nur EINEN Installations-Stick einstecken."
fi
[ -f "$TC_DATA/autoinstall/build-id" ] || die "build-id fehlt auf TCDATA - Stick unvollstaendig?"

step "Zielplatte bestimmen"
# --- 2. Zielplatte bestimmen --------------------------------------------------------------------
is_usb_disk() {
    # USB, wenn der sysfs-Pfad ueber einen USB-Controller fuehrt oder udev ID_BUS=usb meldet.
    local n="$1"
    readlink -f "/sys/block/$n" | grep -q '/usb[0-9]*/' && return 0
    udevadm info -q property -n "/dev/$n" 2>/dev/null | grep -qx 'ID_BUS=usb' && return 0
    return 1
}

TARGET=""; TARGET_SIZE=0
for d in /sys/block/*; do
    n="${d##*/}"
    case "$n" in
        loop*|sr*|zram*|ram*|fd*|dm-*|md*|nbd*) continue ;;   # keine physischen Platten
        mmcblk*boot*|mmcblk*rpmb) continue ;;                  # eMMC-Spezialbereiche
    esac
    dev="/dev/$n"
    # Versteckte Pfade (z. B. NVMe-Multipath nvme0c0n1) und Eintraege ohne Geraeteknoten ignorieren
    [ "$(cat "$d/hidden" 2>/dev/null || echo 0)" = "1" ] && continue
    [ -b "$dev" ] || continue
    size=$(( $(cat "$d/size" 2>/dev/null || echo 0) * 512 ))
    removable="$(cat "$d/removable" 2>/dev/null || echo 1)"
    readonly_="$(cat "$d/ro" 2>/dev/null || echo 1)"
    reason=""
    if   [ "$dev" = "$DATA_DISK" ] || [ "$dev" = "${BOOT_DISK:-}" ]; then reason="Boot-Stick"
    elif is_usb_disk "$n";                                         then reason="USB"
    elif [ "$removable" = "1" ];                                   then reason="Wechseldatentraeger"
    elif [ "$readonly_" = "1" ];                                   then reason="schreibgeschuetzt"
    elif [ "$size" -lt $((16 * 1000 * 1000 * 1000)) ];             then reason="kleiner als 16 GB"
    elif [[ "$n" == mmcblk* ]] && [ "$(cat "$d/device/type" 2>/dev/null)" != "MMC" ]; then
        reason="SD-Karte (kein eMMC)"
    fi
    if [ -n "$reason" ]; then
        log "Platte $dev ($((size / 1000000000)) GB) ausgeschlossen: $reason"
        continue
    fi
    log "Platte $dev ($((size / 1000000000)) GB) ist Kandidat"
    if [ "$size" -gt "$TARGET_SIZE" ]; then TARGET="$dev"; TARGET_SIZE="$size"; fi
done
[ -n "$TARGET" ] || die "Keine geeignete interne Platte (NVMe/SATA/eMMC, >= 16 GB) gefunden."
TARGET_MODEL="$(cat "/sys/block/${TARGET#/dev/}/device/model" 2>/dev/null | trim || true)"
log "Zielplatte: $TARGET ($TARGET_MODEL, $TARGET_SIZE Bytes)"

step "Zielplatte pruefen"
# --- 2b. Liegt schon etwas auf der Platte? Dann vor dem Loeschen einen Code verlangen ----------
#     Nicht noetig, wenn im Startmenue "NEU INSTALLIEREN" gewaehlt wurde (bewusste Entscheidung)
#     oder die Abfrage beim Stick-Bau abgewaehlt wurde (TC_WIPE_CONFIRM=false).
CONFIRMED=0
CONTENT="$(disk_content "$TARGET")"
if [ -z "$CONTENT" ]; then
    log "Zielplatte ist leer - keine Rueckfrage noetig."
else
    log "Zielplatte ist NICHT leer:"$'\n'"$CONTENT"
    if reinstall_chosen; then
        log "Im Startmenue NEU INSTALLIEREN gewaehlt - keine weitere Rueckfrage."
    elif [ "${TC_WIPE_CONFIRM:-true}" = false ]; then
        log "Rueckfrage vor dem Loeschen beim Stick-Bau abgewaehlt."
    else
        vt_begin
        confirm_wipe "$TARGET" "$TARGET_MODEL" "$(( TARGET_SIZE / 1000000000 ))" "$CONTENT"; rc=$?
        case "$rc" in
            0) CONFIRMED=1; log "Code richtig eingegeben - Platte wird geloescht." ;;
            2) abort_no_wipe "Keine Eingabe (Zeit abgelaufen)" "$TARGET" ;;
            *) abort_no_wipe "Code nicht bestaetigt" "$TARGET" ;;
        esac
        if [ "$CONFIRMED" != 1 ]; then
            # Echtes Geraet: tc_poweroff kehrt nicht zurueck. Nie mit Exit 0 enden (sonst wuerde geloescht).
            exit 3
        fi
    fi
fi

step "Hostname bilden"
# --- 3. Hostname --------------------------------------------------------------------------------
sanitize() {   # Kleinbuchstaben, nur a-z 0-9 -, keine doppelten/fuehrenden/abschliessenden '-'
    echo "$1" | tr '[:upper:]' '[:lower:]' | sed -e 's/[^a-z0-9-]/-/g' -e 's/--*/-/g' -e 's/^-//' -e 's/-$//'
}

host_vendor() {
    local v
    v="$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null)"
    case "$(echo "$v" | tr '[:upper:]' '[:lower:]')" in
        ""|"to be filled by o.e.m."|"default string"|"system manufacturer"|"o.e.m.")
            v="$(cat /sys/class/dmi/id/board_vendor 2>/dev/null)" ;;
    esac
    v="$(echo "$v" | tr '[:upper:]' '[:lower:]')"
    case "$v" in
        hewlett*|hp*)          echo hp ;;
        dell*)                 echo dell ;;
        lenovo*)               echo lenovo ;;
        fujitsu*)              echo fujitsu ;;
        igel*)                 echo igel ;;
        "microsoft corporation") echo msft ;;
        "")                    echo pc ;;
        *) v="$(sanitize "${v%% *}")"; v="${v:0:10}"; echo "${v:-pc}" ;;
    esac
}

host_cpu() {
    # Modellbezeichnung extrahieren: laengstes Wort mit Ziffer, ohne Marken-/Fuellwoerter.
    # "Intel(R) Celeron(R) N5105 @ 2.00GHz" -> n5105 ; "AMD Ryzen 5 PRO 2400GE" -> 2400ge
    local m best="" t
    m="$(grep -m1 '^model name' /proc/cpuinfo | cut -d: -f2-)"
    m="${m%%@*}"
    m="$(echo "$m" | tr '[:upper:]' '[:lower:]' | sed -e 's/([^)]*)//g')"
    for t in $m; do
        case "$t" in
            intel|amd|core|cpu|processor|celeron|pentium|atom|xeon|ryzen|athlon|silver|gold|pro) continue ;;
            with|w/|radeon|graphics|vega|mobile|apu|*-core|gen|virtual) continue ;;
        esac
        [[ "$t" =~ [0-9] ]] || continue
        [[ "$t" =~ ^[0-9]+(th|st|nd|rd)$ ]] && continue            # "12th" (Gen)
        [ "${#t}" -gt "${#best}" ] && best="$t"
    done
    best="$(sanitize "$best")"
    best="${best:0:12}"
    echo "${best:-cpu}"
}

host_ram_gb() {   # MemTotal ist etwas kleiner als der verbaute RAM -> aufrunden auf ganze GiB
    local kb
    kb="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)"
    echo $(( (kb + 1048575) / 1048576 ))
}

nominal_gb() {    # Rohgroesse in Bytes -> uebliche Handelsgroesse (62.5 GB -> 64)
    # Die naechstliegende Handelsgroesse gewinnt (relative Abweichung, max. 8 %).
    local bytes="$1" g n d best="" bestd=999999
    g=$(( (bytes + 500000000) / 1000000000 ))
    for n in 8 16 32 64 120 128 240 250 256 480 500 512 960 1000 1024 2000 4000; do
        d=$(( (g > n ? g - n : n - g) * 10000 / n ))      # Abweichung in 1/100 %
        if [ "$d" -le 800 ] && [ "$d" -lt "$bestd" ]; then best="$n"; bestd="$d"; fi
    done
    echo "${best:-$g}"
}

first_wired_nic() {
    local n
    for n in $(ls /sys/class/net | sort); do
        [ "$n" = lo ] && continue
        [ -e "/sys/class/net/$n/device" ] || continue               # nur physische NICs
        [ -d "/sys/class/net/$n/wireless" ] && continue             # kein WLAN
        [ -e "/sys/class/net/$n/phy80211" ] && continue
        [ "$(cat "/sys/class/net/$n/type" 2>/dev/null)" = "1" ] || continue   # Ethernet
        echo "$n"; return 0
    done
    return 1
}

NIC="$(first_wired_nic || true)"
MAC=""; [ -n "$NIC" ] && MAC="$(cat "/sys/class/net/$NIC/address")"
MAC4="$(echo "$MAC" | tr -d ':' | tr '[:upper:]' '[:lower:]' | tail -c 5)"
[ -n "$MAC4" ] || MAC4="0000"

BASE="$(sanitize "$(host_vendor)-$(host_cpu)-$(host_ram_gb)g-$(nominal_gb "$TARGET_SIZE")g-$MAC4")"
BASE="${BASE:0:61}"; BASE="${BASE%-}"     # Platz fuer Suffix "-N" lassen (max. 63)
log "Basis-Hostname: $BASE (NIC ${NIC:-keine}, MAC ${MAC:-?})"

mkdir -p "$TC_DATA/reports"
HOSTNAME_TC=""
for suffix in "" 1 2 3 4 5 6 7 8 9 0; do
    cand="$BASE"; [ -n "$suffix" ] && cand="$BASE-$suffix"
    # mkdir ist atomar: reserviert den Namen sofort
    if mkdir "$TC_DATA/reports/$cand" 2>/dev/null; then HOSTNAME_TC="$cand"; break; fi
    log "Name $cand existiert bereits in /reports"
done
[ -n "$HOSTNAME_TC" ] || die "Alle Hostnamen $BASE, $BASE-1 .. $BASE-0 sind in /reports belegt. Bitte alte Reports archivieren."

REPORT_DIR="$TC_DATA/reports/$HOSTNAME_TC"
# Bisheriges Log in den Report-Ordner uebernehmen und dort weiterschreiben
cat "$TC_LOG" >> "$REPORT_DIR/install.log" 2>/dev/null || true
TC_LOG="$REPORT_DIR/install.log"
echo "INSTALLATION LAEUFT (begonnen $(date '+%Y-%m-%d %H:%M:%S'))" > "$REPORT_DIR/status.txt"

state_set TC_LOG "$TC_LOG"
state_set TC_HOSTNAME "$HOSTNAME_TC"
state_set TC_REPORT_DIR "$REPORT_DIR"
state_set TC_DISK "$TARGET"
state_set TC_DISK_SIZE "$TARGET_SIZE"
state_set TC_DISK_MODEL "$TARGET_MODEL"
state_set TC_NIC "${NIC:-}"
state_set TC_MAC "${MAC:-}"
state_set TC_DATA_DISK "$DATA_DISK"
log "Hostname: $HOSTNAME_TC"

step "autoinstall.yaml anpassen"
# --- 4. /autoinstall.yaml anpassen --------------------------------------------------------------
AI=/autoinstall.yaml
[ -f "$AI" ] || die "$AI nicht gefunden."
cp "$AI" "$REPORT_DIR/autoinstall.effective.yaml.orig" 2>/dev/null || true
sed -i -e "s#tc-placeholder-hostname#${HOSTNAME_TC}#" -e "s#/dev/tc-placeholder-disk#${TARGET}#" "$AI"
grep -q "hostname: ${HOSTNAME_TC}" "$AI" || die "Hostname konnte nicht in $AI eingetragen werden."
grep -q "path: ${TARGET}" "$AI" || die "Zielplatte konnte nicht in $AI eingetragen werden."
# Kopie ohne Passwort-Hash zur Diagnose auf den Stick
sed -e 's/^\(\s*password:\).*/\1 "<entfernt>"/' "$AI" > "$REPORT_DIR/autoinstall.effective.yaml" 2>/dev/null || true
rm -f "$REPORT_DIR/autoinstall.effective.yaml.orig"
log "/autoinstall.yaml angepasst (Hostname, Zielplatte)."

step "Warnung mit Countdown"
# --- 5. Warnung mit Countdown (15 s, keine Eingabe; Abbruch nur durch Ausschalten) ---------------
SIZE_GB=$(( TARGET_SIZE / 1000000000 ))
vt_begin
COUNT=15; [ "$CONFIRMED" = 1 ] && COUNT=0     # Code eingegeben: nicht noch einmal warten
for i in $(seq "$COUNT" -1 1); do
    vt_print '\033[H\033[2J\033[1;97;41m'
    vt_print "\n  !!!  ACHTUNG - AUTOMATISCHE THIN-CLIENT-INSTALLATION  !!!  \n\n"
    vt_print "\033[0;1;93m"
    vt_print "  Die folgende Platte wird in  \033[1;97;41m $(printf '%2d' "$i") \033[0;1;93m  Sekunden VOLLSTAENDIG GELOESCHT:\n\n"
    vt_print "\033[0;1;97m"
    vt_print "    Hostname   : $HOSTNAME_TC\n"
    vt_print "    Zielplatte : $TARGET  ${TARGET_MODEL}\n"
    vt_print "    Groesse    : $SIZE_GB GB\n\n"
    vt_print "\033[0;1;91m  ABBRECHEN: JETZT AUSSCHALTEN (Netzschalter gedrueckt halten).\033[0m\n"
    sleep 1
done
# Kein vt_end: Konsole 8 bleibt sichtbar und zeigt ab jetzt den Fortschritt (sonst nur Live-Desktop)
vt_print '\033[0m\033[2J\033[H'
progress_start
log "Countdown abgelaufen - Installation beginnt, Fortschrittsanzeige gestartet."
exit 0
