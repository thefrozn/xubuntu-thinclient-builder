#!/bin/bash
# Logiktest fuer Programme, die sonst nur als Aufruf geprueft werden:
#   A. Zielplatten-Auswahl in early.sh (welche Platte geloescht wird)
#   B. thinclient-readonly  (Nur-Lesen-Modus umschalten)
#   C. thinclient-terminal  (Terminal sperren/freigeben)
#   D. thinclient-persist   (Kiosk-Daten im Nur-Lesen-Modus auf die Platte)
#   E. install-cisco.sh     (Paketformate, nur VPN-Modul, Version)
#   F. displays.sh          (Monitore nebeneinander)
# Die Skripte laufen als Kopie, in der feste Systempfade (/etc, /boot, /run, /sys ...) auf ein
# Testverzeichnis zeigen; Systemprogramme sind Attrappen. Laeuft in Git Bash und unter Linux.
# Aufruf: bash tests/test-helpers.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCR="$ROOT/src/payload/scripts"
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT

FAIL=0
ok()    { echo "OK   $1"; }
bad()   { echo "FAIL $1"; FAIL=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (erwartet '$2', ist '$3')"; fi; }
has()   { if grep -qF -- "$2" "$3" 2>/dev/null; then ok "$1"; else bad "$1 (fehlt: '$2')"; fi; }
hasnt() { if grep -qF -- "$2" "$3" 2>/dev/null; then bad "$1 (unerwartet: '$2')"; else ok "$1"; fi; }

B="$W/bin"; mkdir -p "$B"
CALLS="$W/calls"
stub() { printf '#!/bin/bash\n%s\n' "$2" > "$B/$1"; chmod +x "$B/$1"; }
export PATH="$B:$PATH"

# Kopie eines Skripts: Pfade umbiegen, PATH-Zeile entfernen (sonst greifen die Attrappen nicht)
# $1 Quelle, $2 Ziel, $3 Testwurzel, weitere: Pfadpraefixe
relocate() {
    local src="$1" dst="$2" r="$3" p expr=()
    shift 3
    for p in "$@"; do expr+=(-e "s#$p#$r$p#g"); done
    sed -e '/^export PATH=/d' "${expr[@]}" "$src" > "$dst"
}

# =============================== A. Zielplatte ===============================
echo "--- A. Zielplatten-Auswahl (early.sh) ---"
R="$W/a"
DISKSEL="$W/disksel.sh"
{
    echo 'log() { echo "$*" >> "$DLOG"; }'
    sed -n '/^is_usb_disk() {/,/^done$/p' "$SCR/early.sh" \
        | sed -e "s#/sys/block#\$R/sys/block#g" -e 's#\[ -b "\$dev" \]#[ -e "$R$dev" ]#'
    echo 'echo "$TARGET"'
} > "$DISKSEL"
grep -q 'TARGET="\$dev"' "$DISKSEL" && ok "Auswahl-Schleife aus early.sh gelesen" || bad "Auswahl-Schleife nicht gefunden"
# Platte anlegen: name groesse_GB removable ro [usb] [hidden] [mmc-typ]
disk() {
    local n="$1" d="$R/sys/block/$1"
    mkdir -p "$d/device" "$R/dev"
    echo $(( $2 * 1000 * 1000 * 1000 / 512 )) > "$d/size"
    echo "$3" > "$d/removable"; echo "$4" > "$d/ro"
    echo "${6:-0}" > "$d/hidden"
    [ -n "${7:-}" ] && echo "$7" > "$d/device/type"
    [ "${5:-}" = usb ] && echo "$n" >> "$R/usb"
    : > "$R/dev/$n"
}
stub udevadm 'n="${@: -1}"; n="${n#/dev/}"; grep -qx "$n" "'"$W"'/a/usb" 2>/dev/null && echo ID_BUS=usb; exit 0'
pick() { R="$R" DLOG="$R/log" DATA_DISK="${DATA_DISK:-/dev/sdz}" BOOT_DISK="${BOOT_DISK:-}" bash "$DISKSEL"; }
reset_a() { rm -rf "$R"; mkdir -p "$R/sys/block"; : > "$R/usb"; }

reset_a; disk nvme0n1 256 0 0; disk sda 32 1 0 usb
DATA_DISK=/dev/sda; check "NVMe gewinnt, Stick (Boot) ausgeschlossen" /dev/nvme0n1 "$(pick)"
has "Log: Boot-Stick ausgeschlossen" "/dev/sda (32 GB) ausgeschlossen: Boot-Stick" "$R/log"

reset_a; disk sda 500 0 0; disk sdb 64 0 0 usb; disk sdc 32 1 0 usb
DATA_DISK=/dev/sdc; check "zweiter USB-Datentraeger (nicht removable) nie Ziel" /dev/sda "$(pick)"
has "Log: USB ausgeschlossen" "/dev/sdb (64 GB) ausgeschlossen: USB" "$R/log"

reset_a; disk sda 2000 0 0 usb; disk mmcblk0 32 0 0 "" 0 MMC
DATA_DISK=/dev/sdz; check "USB-Festplatte (2 TB) nie Ziel, eMMC schon" /dev/mmcblk0 "$(pick)"

reset_a; disk mmcblk0 64 0 0 "" 0 SD; disk mmcblk1 32 0 0 "" 0 MMC
check "SD-Karte ausgeschlossen, eMMC gewaehlt" /dev/mmcblk1 "$(pick)"
has "Log: SD-Karte" "ausgeschlossen: SD-Karte (kein eMMC)" "$R/log"

reset_a; disk mmcblk0 32 0 0 "" 0 MMC; mkdir -p "$R/sys/block/mmcblk0boot0"; echo 8192 > "$R/sys/block/mmcblk0boot0/size"; : > "$R/dev/mmcblk0boot0"
check "eMMC-Bootbereich uebersprungen" /dev/mmcblk0 "$(pick)"
hasnt "Bootbereich nicht einmal Kandidat" "mmcblk0boot0" "$R/log"

reset_a; disk sda 15 0 0; disk sdb 120 1 0; disk sdc 250 0 1
check "zu klein / Wechseldatentraeger / schreibgeschuetzt -> kein Ziel" "" "$(pick)"
has "Log: kleiner als 16 GB" "ausgeschlossen: kleiner als 16 GB" "$R/log"
has "Log: Wechseldatentraeger" "ausgeschlossen: Wechseldatentraeger" "$R/log"
has "Log: schreibgeschuetzt" "ausgeschlossen: schreibgeschuetzt" "$R/log"

reset_a; disk sda 16 0 0
check "genau 16 GB reicht" /dev/sda "$(pick)"

reset_a; disk sda 128 0 0; disk nvme0n1 512 0 0; disk nvme0c0n1 512 0 0 "" 1
check "groesste Platte gewinnt, versteckter NVMe-Pfad ignoriert" /dev/nvme0n1 "$(pick)"
hasnt "versteckter Pfad nicht im Log" "nvme0c0n1" "$R/log"

reset_a; disk sda 128 0 0; rm -f "$R/sys/block/sda/removable" "$R/sys/block/sda/ro"
check "fehlende sysfs-Angaben -> vorsichtig ausgeschlossen" "" "$(pick)"

reset_a; disk loop0 500 0 0; disk sr0 500 0 0; disk zram0 500 0 0; disk dm-0 500 0 0; disk md0 500 0 0; disk sda 100 0 0
check "loop/sr/zram/dm/md nie Ziel" /dev/sda "$(pick)"

reset_a; disk sda 100 0 0; disk sdb 300 0 0
DATA_DISK=/dev/sdc BOOT_DISK=/dev/sdb; check "Boot-Medium (andere Disk als TCDATA) ausgeschlossen" /dev/sda "$(pick)"
BOOT_DISK=""

# =============================== B. thinclient-readonly ======================
echo "--- B. thinclient-readonly ---"
R="$W/b"
RO="$W/thinclient-readonly"
relocate "$SCR/thinclient-readonly.sh" "$RO" "$R" /proc/cmdline /run/rootfsbase /boot/ /etc/
reset_b() {
    rm -rf "$R"; mkdir -p "$R/proc" "$R/boot/grub" "$R/etc/grub.d" "$R/etc/update-motd.d" "$R/run/rootfsbase$R/boot/grub"
    echo "BOOT_IMAGE=/vmlinuz root=UUID=x ro quiet" > "$R/proc/cmdline"
    echo "0123456789abcdef0123456789abcdef" > "$R/etc/machine-id"
    : > "$R/boot/initrd.img-7.0-generic"; : > "$CALLS"
}
stub id         'case "$1" in -u) echo "${TC_TEST_UID:-0}" ;; *) exit 0 ;; esac'
stub mountpoint '[ -e "'"$W"'/mounted" ]'
stub mount      'echo "mount $*" >> "'"$CALLS"'"; [ -z "${TC_TEST_MOUNT_FAIL:-}" ]'
stub sync       'exit 0'
stub dracut     'exit 0'
# grub-editenv DATEI list|set k=v (einfache Schluessel=Wert-Datei)
stub grub-editenv 'f="$1"; shift; echo "grub-editenv $f $*" >> "'"$CALLS"'"
[ -n "${TC_TEST_ENV_FAIL:-}" ] && exit 1
case "$1" in list) cat "$f" 2>/dev/null ;; set) mkdir -p "$(dirname "$f")"; k="${2%%=*}"; { grep -v "^$k=" "$f" 2>/dev/null; echo "$2"; } > "$f.n"; mv "$f.n" "$f" ;; esac'
# lsinitrd: Modul nur drin, nachdem update-initramfs lief
stub lsinitrd   '[ -e "'"$W"'/initrd-ok" ] && echo "usr/lib/dracut/hooks/mount/01-mount-overlayfs.sh"; exit 0'
stub update-initramfs 'echo "update-initramfs $*" >> "'"$CALLS"'"; [ -z "${TC_TEST_INITRD_BROKEN:-}" ] && touch "'"$W"'/initrd-ok"; exit 0'
stub update-grub 'echo "update-grub" >> "'"$CALLS"'"; [ -n "${TC_TEST_GRUB_NOSNIPPET:-}" ] && opt="" || opt=" \$tc_overlay"; printf "menuentry x {\n\tlinux /vmlinuz root=UUID=x ro quiet splash%s\n}\n" "$opt" > "'"$W"'/b/boot/grub/grub.cfg"'
stub systemd-machine-id-setup 'echo "0123456789abcdef0123456789abcdef" > "'"$W"'/b/etc/machine-id"'
rm -f "$W/mounted" "$W/initrd-ok"

reset_b
bash "$RO" status > "$W/out" 2>&1; check "status: Exit 0" 0 $?
has "status: jetzt AUS" "Nur-Lesen-Modus jetzt: AUS" "$W/out"
has "status: naechster Start AUS" "Beim naechsten Start:  AUS" "$W/out"
TC_TEST_UID=1000 bash "$RO" on > "$W/out" 2>&1; check "on ohne root -> Exit 1" 1 $?
has "on ohne root: Hinweis sudo" "Bitte mit sudo starten." "$W/out"
bash "$RO" kaputt > "$W/out" 2>&1; check "falsches Argument -> Exit 2" 2 $?

reset_b
bash "$RO" on > "$W/out" 2>&1; check "on: Exit 0" 0 $?
has "on: grubenv tc_readonly=1" "tc_readonly=1" "$R/boot/grub/grubenv"
has "on: dracut-Modul overlayfs" 'add_dracutmodules+=" overlayfs "' "$R/etc/dracut.conf.d/50-thinclient-readonly.conf"
has "on: GRUB-Kernelzeile mit \$tc_overlay" '$GRUB_CMDLINE_LINUX_DEFAULT \$tc_overlay' "$R/etc/default/grub.d/90-thinclient-readonly.cfg"
has "on: GRUB-Snippet setzt rd.overlay" 'set tc_overlay="rd.overlay=tmpfs:size=50%"' "$R/etc/grub.d/06_thinclient_readonly"
has "on: GRUB-Snippet leert have_grubenv (kein 30-s-Menue)" 'set have_grubenv=' "$R/etc/grub.d/06_thinclient_readonly"
[ -x "$R/etc/grub.d/06_thinclient_readonly" ] && ok "on: GRUB-Snippet ausfuehrbar" || bad "on: GRUB-Snippet nicht ausfuehrbar"
for u in apt-daily.timer snapd.service swap.img.swap boot-efi.mount grub-initrd-fallback.service; do
    has "on: $u im Nur-Lesen-Modus aus" 'ConditionKernelCommandLine=!rd.overlay' "$R/etc/systemd/system/$u.d/50-thinclient-readonly.conf"
done
has "on: initrd neu gebaut" "update-initramfs -u -k all" "$CALLS"
has "on: update-grub" "update-grub" "$CALLS"
has "on: motd-Hinweis" "thinclient-readonly status" "$R/etc/update-motd.d/98-thinclient-readonly"
has "on: Status naechster Start EIN" "Beim naechsten Start:  EIN" "$W/out"
hasnt "on (Modus aus): kein remount" "remount" "$CALLS"

reset_b; : > "$R/etc/machine-id"
bash "$RO" on > "$W/out" 2>&1; check "on: leere Maschinen-ID wird erzeugt" 0 $?
grep -qxE '[0-9a-f]{32}' "$R/etc/machine-id" && ok "on: Maschinen-ID gueltig" || bad "on: Maschinen-ID ungueltig"

reset_b; rm -f "$W/initrd-ok"
TC_TEST_INITRD_BROKEN=1 bash "$RO" on > "$W/out" 2>&1; check "on: Modul fehlt im initrd -> Exit 1" 1 $?
has "on: Meldung Modul fehlt" "Modul overlayfs fehlt im initrd." "$W/out"
hasnt "on: Schalter bei Fehler NICHT gesetzt" "tc_readonly=1" "$R/boot/grub/grubenv"

reset_b
TC_TEST_GRUB_NOSNIPPET=1 bash "$RO" on > "$W/out" 2>&1; check "on: Schalter fehlt in grub.cfg -> Exit 1" 1 $?
hasnt "on: grub.cfg-Fehler -> Schalter NICHT gesetzt" "tc_readonly=1" "$R/boot/grub/grubenv"

reset_b
TC_TEST_ENV_FAIL=1 bash "$RO" on > "$W/out" 2>&1; check "on: grubenv nicht schreibbar -> Exit 1" 1 $?
has "on: Meldung Schalter nicht gespeichert" "Schalter konnte nicht gespeichert werden" "$W/out"

# Aktiver Nur-Lesen-Modus: Schalter liegt auf der echten Platte unter /run/rootfsbase
reset_b; echo "BOOT_IMAGE=/vmlinuz root=UUID=x ro quiet rd.overlay=tmpfs:size=50%" > "$R/proc/cmdline"; touch "$W/mounted"
echo "tc_readonly=1" > "$R/run/rootfsbase$R/boot/grub/grubenv"
bash "$RO" status > "$W/out" 2>&1
has "aktiv: status jetzt EIN" "Nur-Lesen-Modus jetzt: EIN" "$W/out"
has "aktiv: liest Schalter von der Platte" "Beim naechsten Start:  EIN" "$W/out"
bash "$RO" off > "$W/out" 2>&1; check "aktiv: off Exit 0" 0 $?
has "aktiv: off schreibt auf die Platte" "tc_readonly=0" "$R/run/rootfsbase$R/boot/grub/grubenv"
[ -e "$R/boot/grub/grubenv" ] && bad "aktiv: off schrieb in die RAM-Schicht" || ok "aktiv: RAM-Schicht unberuehrt"
has "aktiv: remount rw" "mount -o remount,rw $R/run/rootfsbase" "$CALLS"
has "aktiv: danach remount ro" "mount -o remount,ro $R/run/rootfsbase" "$CALLS"
has "aktiv: Status naechster Start AUS" "Beim naechsten Start:  AUS" "$W/out"
: > "$CALLS"
bash "$RO" on > "$W/out" 2>&1; check "aktiv: on Exit 0 (ohne neue Vorbereitung)" 0 $?
hasnt "aktiv: on baut initrd nicht neu" "update-initramfs" "$CALLS"
: > "$CALLS"
TC_TEST_MOUNT_FAIL=1 bash "$RO" off > "$W/out" 2>&1; check "aktiv: remount rw scheitert -> Exit 1" 1 $?
hasnt "aktiv: ohne rw kein Schreibversuch" "grub-editenv $R/run/rootfsbase$R/boot/grub/grubenv set" "$CALLS"
rm -f "$W/mounted"
echo "BOOT_IMAGE=/vmlinuz rd.overlayx=1" > "$R/proc/cmdline"; touch "$W/mounted"
bash "$RO" status > "$W/out" 2>&1
has "rd.overlayx zaehlt nicht als aktiv" "Nur-Lesen-Modus jetzt: AUS" "$W/out"
rm -f "$W/mounted"

# =============================== C. thinclient-terminal ======================
echo "--- C. thinclient-terminal ---"
R="$W/c"
TT="$W/thinclient-terminal"
relocate "$SCR/thinclient-terminal.sh" "$TT" "$R" /usr/bin/ /usr/share/applications /home/
SO="$W/statoverride"
reset_c() {
    rm -rf "$R"; mkdir -p "$R/usr/bin" "$R/usr/share/applications" "$R/home/user"
    for f in xfce4-terminal xterm; do printf '#!/bin/sh\n' > "$R/usr/bin/$f"; chmod 755 "$R/usr/bin/$f"; done
    printf '[Desktop Entry]\nExec=xfce4-terminal\n' > "$R/usr/share/applications/xfce4-terminal.desktop"
    printf '[Desktop Entry]\nTryExec=xterm\nExec=xterm -ls\n' > "$R/usr/share/applications/debian-xterm.desktop"
    printf '[Desktop Entry]\nExec=xterminal-tool\n' > "$R/usr/share/applications/andere.desktop"
    printf '[Desktop Entry]\nExec=mousepad\n' > "$R/usr/share/applications/mousepad.desktop"
    : > "$SO"; : > "$CALLS"
}
stub getent 'case "$1" in group) [ "$2" = sudo ] && [ -z "${TC_TEST_NOSUDO:-}" ] && echo "sudo:x:27:admin" ;; passwd) echo "user:x:1000:1000::'"$W"'/d/home/user:/bin/bash" ;; esac'
stub dpkg-statoverride 'echo "dpkg-statoverride $*" >> "'"$CALLS"'"
case "$1" in
  --list)   grep -q " ${2}$" "'"$SO"'" ;;
  --remove) grep -v " ${2}$" "'"$SO"'" > "'"$SO"'.n"; mv "'"$SO"'.n" "'"$SO"'" ;;
  --update) [ -n "${TC_TEST_SO_FAIL:-}" ] && exit 1; echo "$3 $4 $5 $6" >> "'"$SO"'" ;;
esac'
stub install 'while [ $# -gt 0 ]; do case "$1" in -d) ;; -o|-g|-m) shift ;; *) mkdir -p "$1" ;; esac; shift; done'
stub chown 'exit 0'
stub chmod 'command -p chmod "$@" 2>/dev/null; exit 0'
# runuser: "test -x" aus Sicht von user -> gesperrt, wenn in der statoverride-Liste (ausser TC_TEST_STILL_X)
stub runuser 'while [ "$1" != -- ]; do shift; done; shift
if [ "$1 $2" = "test -x" ]; then [ -n "${TC_TEST_STILL_X:-}" ] && exit 0; grep -q " $3$" "'"$SO"'" && exit 1; exit 0; fi
exec "$@"'

reset_c
bash "$TT" status > "$W/out" 2>&1; check "status: Exit 0" 0 $?
has "status: xfce4-terminal frei" "frei     : $R/usr/bin/xfce4-terminal" "$W/out"
bash "$TT" lock > "$W/out" 2>&1; check "lock: Exit 0" 0 $?
has "lock: xfce4-terminal 0750 root:sudo" "root sudo 0750 $R/usr/bin/xfce4-terminal" "$SO"
has "lock: xterm gesperrt" "root sudo 0750 $R/usr/bin/xterm" "$SO"
has "lock: Status gesperrt" "gesperrt : $R/usr/bin/xterm" "$W/out"
H="$R/home/user/.local/share/applications"
has "lock: Menue xfce4-terminal ausgeblendet" "Hidden=true" "$H/xfce4-terminal.desktop"
has "lock: Menue xterm (TryExec) ausgeblendet" "Hidden=true" "$H/debian-xterm.desktop"
[ -e "$H/andere.desktop" ] && bad "lock: fremdes Programm mit aehnlichem Namen ausgeblendet" || ok "lock: xterminal-tool bleibt sichtbar"
[ -e "$H/mousepad.desktop" ] && bad "lock: Editor ausgeblendet" || ok "lock: andere Menueeintraege bleiben"
bash "$TT" lock > "$W/out" 2>&1; check "lock zweimal: Exit 0" 0 $?
check "lock zweimal: je Programm nur ein Eintrag" 2 "$(wc -l < "$SO" | tr -d ' ')"
printf '[Desktop Entry]\nName=eigener\n' > "$H/eigener.desktop"
bash "$TT" unlock > "$W/out" 2>&1; check "unlock: Exit 0" 0 $?
check "unlock: keine Sperren mehr" 0 "$(wc -l < "$SO" | tr -d ' ')"
[ -e "$H/xfce4-terminal.desktop" ] && bad "unlock: Ausblendung bleibt" || ok "unlock: Ausblendung entfernt"
[ -e "$H/eigener.desktop" ] && ok "unlock: fremde Menuedatei bleibt" || bad "unlock: fremde Menuedatei geloescht"
has "unlock: Status frei" "frei     : $R/usr/bin/xterm" "$W/out"

reset_c
TC_TEST_STILL_X=1 bash "$TT" lock > "$W/out" 2>&1; check "lock: Kontrolle schlaegt an -> Exit 1" 1 $?
has "lock: Meldung user darf noch starten" "user darf $R/usr/bin/" "$W/out"
reset_c
TC_TEST_SO_FAIL=1 bash "$TT" lock > "$W/out" 2>&1; check "lock: statoverride scheitert -> Exit 1" 1 $?
reset_c
TC_TEST_NOSUDO=1 bash "$TT" lock > "$W/out" 2>&1; check "lock: Gruppe sudo fehlt -> Exit 1" 1 $?
reset_c; rm -f "$R/usr/bin/"*
bash "$TT" lock > "$W/out" 2>&1; check "lock: kein Terminal -> Exit 1" 1 $?
has "lock: Meldung kein Terminal" "Kein Terminal-Programm gefunden." "$W/out"
reset_c
TC_TEST_UID=1000 bash "$TT" lock > "$W/out" 2>&1; check "lock ohne root -> Exit 1" 1 $?
[ -s "$SO" ] && bad "lock ohne root: trotzdem gesperrt" || ok "lock ohne root: nichts geaendert"
bash "$TT" foo > /dev/null 2>&1; check "falsches Argument -> Exit 2" 2 $?

# =============================== D. thinclient-persist =======================
echo "--- D. thinclient-persist ---"
R="$W/d"
PE="$W/thinclient-persist"
relocate "$SCR/thinclient-persist.sh" "$PE" "$R" /proc/cmdline /run/
stub flock 'exit 0'
stub runuser 'while [ "$1" != -- ]; do shift; done; shift; exec "$@"'
HU="$R/home/user"; DU="$R/run/rootfsbase$R/home/user"
reset_d() {
    rm -rf "$R"; mkdir -p "$R/proc" "$HU/.config/thinclient" "$HU/.config/freerdp/server" "$DU/.config/freerdp/server"
    echo "BOOT_IMAGE=/vmlinuz ro quiet rd.overlay=tmpfs:size=50%" > "$R/proc/cmdline"
    echo "anna" > "$HU/.config/thinclient/rdp-benutzer"
    echo "NEU" > "$HU/.config/freerdp/server/firmen-pc_3389.pem"
    echo "ALT" > "$DU/.config/freerdp/server/alter-pc_3389.pem"
    touch "$W/mounted"; : > "$CALLS"
}
reset_d
bash "$PE" > "$W/out" 2>&1; check "persist: Exit 0" 0 $?
check "persist: Benutzername auf der Platte" anna "$(cat "$DU/.config/thinclient/rdp-benutzer" 2>/dev/null)"
check "persist: Zertifikat auf der Platte" NEU "$(cat "$DU/.config/freerdp/server/firmen-pc_3389.pem" 2>/dev/null)"
[ -e "$DU/.config/freerdp/server/alter-pc_3389.pem" ] && bad "persist: abgeloestes Zertifikat bleibt" || ok "persist: abgeloestes Zertifikat entfernt"
has "persist: remount rw" "mount -o remount,rw $R/run/rootfsbase" "$CALLS"
has "persist: remount ro" "mount -o remount,ro $R/run/rootfsbase" "$CALLS"
has "persist: Meldung gespeichert" "Gespeichert:" "$W/out"

reset_d; rm -f "$W/mounted"
bash "$PE" > "$W/out" 2>&1; check "persist: Modus aus -> Exit 0" 0 $?
has "persist: Modus aus -> nichts zu tun" "nichts zu tun" "$W/out"
hasnt "persist: Modus aus -> kein mount" "mount" "$CALLS"
reset_d; echo "BOOT_IMAGE=/vmlinuz ro quiet" > "$R/proc/cmdline"
bash "$PE" > "$W/out" 2>&1; has "persist: ohne rd.overlay -> nichts zu tun" "nichts zu tun" "$W/out"
reset_d
bash "$PE" extra > "$W/out" 2>&1; check "persist: Argument -> Exit 2 (sudo-Regel nur ohne Argumente)" 2 $?
hasnt "persist: Argument -> kein mount" "mount" "$CALLS"
reset_d
TC_TEST_UID=1000 bash "$PE" > "$W/out" 2>&1; check "persist ohne root -> Exit 1" 1 $?
reset_d; rm -f "$HU/.config/thinclient/rdp-benutzer"
bash "$PE" > "$W/out" 2>&1; check "persist: kein gemerkter Name -> Exit 0" 0 $?
reset_d
TC_TEST_MOUNT_FAIL=1 bash "$PE" > "$W/out" 2>&1; check "persist: remount rw scheitert -> Exit 1" 1 $?
[ -e "$DU/.config/thinclient/rdp-benutzer" ] && bad "persist: trotz Fehler kopiert" || ok "persist: ohne rw nichts kopiert"
reset_d; rm -rf "$DU"
bash "$PE" > "$W/out" 2>&1; check "persist: Heimordner fehlt auf der Platte -> Exit 1" 1 $?
# Symlinks: nur pruefen, wo ln -s echte Links anlegt (Git Bash kopiert sonst)
reset_d; rm -f "$HU/.config/thinclient/rdp-benutzer"; echo geheim > "$W/fremd"
if ln -s "$W/fremd" "$HU/.config/thinclient/rdp-benutzer" 2>/dev/null && [ -L "$HU/.config/thinclient/rdp-benutzer" ]; then
    ln -s "$W/fremd" "$HU/.config/freerdp/server/link_3389.pem"
    bash "$PE" > "$W/out" 2>&1
    [ -e "$DU/.config/thinclient/rdp-benutzer" ] && bad "persist: Symlink (Name) kopiert" || ok "persist: Symlink (Name) nicht kopiert"
    [ -e "$DU/.config/freerdp/server/link_3389.pem" ] && bad "persist: Symlink (Zertifikat) kopiert" || ok "persist: Symlink (Zertifikat) nicht kopiert"
else
    echo "SKIP persist: Symlinks hier nicht moeglich (Git Bash)"
fi
rm -f "$W/mounted"

# =============================== E. install-cisco.sh =========================
echo "--- E. install-cisco.sh ---"
R="$W/e"
IC="$W/install-cisco.sh"
relocate "$SCR/install-cisco.sh" "$IC" "$R" /opt/cisco /var/lib/thinclient
CB="$R/opt/cisco/secureclient"
# apt-get: installiert ein VPN-Paket -> bin/vpn anlegen (ausser TC_TEST_APT_NOVPN)
stub apt-get 'echo "apt-get $*" >> "'"$CALLS"'"; case "$*" in *cisco-secure-client-vpn*|*eigenes*) [ -z "${TC_TEST_APT_NOVPN:-}" ] && mkdir -p "'"$CB"'/bin" && printf "#!/bin/sh\n" > "'"$CB"'/bin/vpn" && command -p chmod 755 "'"$CB"'/bin/vpn" ;; esac; exit 0'
stub systemctl 'echo "systemctl $*" >> "'"$CALLS"'"'
stub dpkg-query 'exit 1'
stub install 'exec /usr/bin/install "$@"'
stub chmod 'exec /usr/bin/chmod "$@" 2>/dev/null || exec /bin/chmod "$@"'
rm -f "$B/install" "$B/chmod"
P="$W/e-pkg"; mkdir -p "$P"; echo "<AnyConnectProfile/>" > "$P/vpn.xml"
reset_e() { rm -rf "$R" "$P/src"; mkdir -p "$R" "$P/src"; : > "$CALLS"; }

# predeploy-Archiv mit vpn_install.sh (fragt Lizenz ab)
reset_e; mkdir -p "$P/src/cisco-secure-client-linux64-5.1.8.105/vpn"
cat > "$P/src/cisco-secure-client-linux64-5.1.8.105/vpn/vpn_install.sh" <<EOF
#!/bin/bash
[ -f ./vpn_install.sh ] || { echo "nicht im eigenen Ordner"; exit 3; }
read -r a; [ "\$a" = y ] || exit 4
mkdir -p "$CB/bin"; printf '#!/bin/sh\n' > "$CB/bin/vpn"; chmod 755 "$CB/bin/vpn"; echo "5,1,8,105" > "$CB/update.txt"
EOF
chmod +x "$P/src/cisco-secure-client-linux64-5.1.8.105/vpn/vpn_install.sh"
tar -czf "$P/csc.tar.gz" -C "$P/src" .
bash "$IC" "$P/csc.tar.gz" "$P/vpn.xml" > "$W/out" 2>&1; check "predeploy: Exit 0" 0 $?
has "predeploy: Lizenz mit y bestaetigt" "Lizenz wird automatisch mit y bestaetigt" "$W/out"
has "predeploy: Profil installiert" "<AnyConnectProfile/>" "$CB/vpn/profile/vpn.xml"
check "predeploy: Version aus update.txt" 5.1.8.105 "$(cat "$R/var/lib/thinclient/cisco-version" 2>/dev/null)"
[ -s "$R/var/lib/thinclient/cisco-installed" ] && ok "predeploy: Zeitstempel" || bad "predeploy: Zeitstempel fehlt"
has "predeploy: Agent aktiviert" "systemctl enable vpnagentd.service" "$CALLS"
has "predeploy: Log endet mit Exit 0" "===== ENDE: Exit 0 =====" "$W/out"
ls -d /tmp/tc-cisco.* >/dev/null 2>&1 && bad "predeploy: Arbeitsordner bleibt liegen" || ok "predeploy: Arbeitsordner aufgeraeumt"

# deb-Archiv: nur vpn + core, nicht dart/nvm/posture
reset_e; mkdir -p "$P/src/x"
for n in cisco-secure-client-vpn_5.1.8.105_amd64 cisco-secure-client-core_5.1.8.105_amd64 cisco-secure-client-dart_5.1.8.105_amd64 cisco-secure-client-nvm_5.1.8.105_amd64 cisco-secure-client-posture_5.1.8.105_amd64; do : > "$P/src/x/$n.deb"; done
tar -czf "$P/cisco-secure-client-linux64-5.1.8.105-predeploy-deb-k9.tar.gz" -C "$P/src" .
bash "$IC" "$P/cisco-secure-client-linux64-5.1.8.105-predeploy-deb-k9.tar.gz" "$P/vpn.xml" > "$W/out" 2>&1; check "deb-Archiv: Exit 0" 0 $?
has "deb-Archiv: vpn installiert" "cisco-secure-client-vpn_5.1.8.105_amd64.deb" "$CALLS"
has "deb-Archiv: core installiert" "cisco-secure-client-core_5.1.8.105_amd64.deb" "$CALLS"
hasnt "deb-Archiv: kein DART" "dart" "$CALLS"
hasnt "deb-Archiv: kein NVM (Kernel-Treiber)" "nvm" "$CALLS"
hasnt "deb-Archiv: kein Posture" "posture" "$CALLS"
check "deb-Archiv: Version aus Dateiname" 5.1.8.105 "$(cat "$R/var/lib/thinclient/cisco-version" 2>/dev/null)"

# einzelne .deb mit eigenem Namen
reset_e; : > "$P/eigenes-vpn.deb"
bash "$IC" "$P/eigenes-vpn.deb" "$P/vpn.xml" > "$W/out" 2>&1; check "einzelne .deb: Exit 0" 0 $?
has "einzelne .deb: installiert" "eigenes-vpn.deb" "$CALLS"
check "einzelne .deb: Version unbekannt" unbekannt "$(cat "$R/var/lib/thinclient/cisco-version" 2>/dev/null)"

reset_e
TC_TEST_APT_NOVPN=1 bash "$IC" "$P/cisco-secure-client-linux64-5.1.8.105-predeploy-deb-k9.tar.gz" "$P/vpn.xml" > "$W/out" 2>&1; check "bin/vpn fehlt danach -> Exit 1" 1 $?
has "bin/vpn fehlt: Meldung" "bin/vpn fehlt nach der Installation" "$W/out"
[ -e "$R/var/lib/thinclient/cisco-installed" ] && bad "bin/vpn fehlt: trotzdem als installiert markiert" || ok "bin/vpn fehlt: nicht als installiert markiert"
reset_e; : > "$P/paket.zip"
bash "$IC" "$P/paket.zip" "$P/vpn.xml" > "$W/out" 2>&1; check "unbekanntes Format -> Exit 1" 1 $?
reset_e
bash "$IC" "$P/fehlt.tar.gz" "$P/vpn.xml" > "$W/out" 2>&1; check "Paket fehlt -> Exit 1" 1 $?
bash "$IC" "$P/csc.tar.gz" "$P/fehlt.xml" > "$W/out" 2>&1; check "Profil fehlt -> Exit 1" 1 $?
reset_e; mkdir -p "$P/src/leer"; : > "$P/src/leer/liesmich.txt"; tar -czf "$P/leer.tar.gz" -C "$P/src" .
bash "$IC" "$P/leer.tar.gz" "$P/vpn.xml" > "$W/out" 2>&1; check "Archiv ohne Installer/deb -> Exit 1" 1 $?
has "Archiv ohne Installer: Meldung" "Keine .deb-Dateien gefunden" "$W/out"

# =============================== F. displays.sh ==============================
echo "--- F. displays.sh ---"
DS="$ROOT/src/payload/kiosk/displays.sh"
stub xrandr 'if [ "$1" = --query ]; then cat "'"$W"'/xr"; else echo "xrandr $*" >> "'"$CALLS"'"; fi'
printf 'Screen 0: minimum 8 x 8\nDP-1 connected primary 1920x1080+0+0\nDP-2 disconnected\nHDMI-1 connected 1920x1080+0+0\nDP-3 connected (normal left)\n' > "$W/xr"
: > "$CALLS"; bash "$DS" 0
has "3 Monitore nebeneinander" "xrandr --output DP-1 --auto --primary --pos 0x0 --rotate normal --output HDMI-1 --auto --rotate normal --right-of DP-1 --output DP-3 --auto --rotate normal --right-of HDMI-1" "$CALLS"
hasnt "getrennter Anschluss nicht benutzt" "DP-2" "$CALLS"
printf 'Screen 0\neDP-1 connected 1366x768+0+0\n' > "$W/xr"; : > "$CALLS"; bash "$DS" 0
has "1 Monitor: nur primaer" "xrandr --output eDP-1 --auto --primary --pos 0x0 --rotate normal" "$CALLS"
hasnt "1 Monitor: kein right-of" "right-of" "$CALLS"
printf 'Screen 0\nDP-1 disconnected\n' > "$W/xr"; : > "$CALLS"; bash "$DS" 0; check "kein Monitor: Exit 0" 0 $?
check "kein Monitor: kein xrandr-Aufruf" 0 "$(wc -l < "$CALLS" | tr -d ' ')"

# =============================== G. Fortschrittsanzeige ======================
echo "--- G. Fortschrittsanzeige (progress.sh) ---"
G="$W/g"; mkdir -p "$G/run/logs" "$G/inst"
PE=(TC_RUN="$G/run" TC_LOGS_RAM="$G/run/logs" TC_INSTALLER_LOGDIR="$G/inst" TC_TTY="$G/tty" TC_DATA="$G/data")
phase() { env "${PE[@]}" bash -c ". '$SCR/common.sh'; TC_LOGS_RAM='$G/run/logs'; progress_phase"; }
IL="$G/inst/subiquity-server-debug.log.123"
check "ohne Installer-Log: Schritt 1" "1|Installation wird vorbereitet" "$(phase)"
add() { echo "2026-12-17 12:31:00,000 DEBUG root:38 start: subiquity/Install/install/$1: x" >> "$IL"; }
add configure_apt;                                                               check "apt: Schritt 1" 1 "$(phase | cut -d'|' -f1)"
add curtin_install/run_curtin_step/cmd-install/stage-partitioning/builtin;        check "Partitionierung: Schritt 2" 2 "$(phase | cut -d'|' -f1)"
add curtin_install/run_curtin_step/cmd-install/stage-extract/builtin;             check "Kopieren: Schritt 3" "3|Xubuntu wird auf die Platte kopiert" "$(phase)"
add curtin_install/run_curtin_step/cmd-install/stage-curthooks/builtin/cmd-curthooks/install-grub; check "curthooks: Schritt 4" 4 "$(phase | cut -d'|' -f1)"
add postinstall;                                                                 check "postinstall: Schritt 5" 5 "$(phase | cut -d'|' -f1)"
echo "2026-12-17 12:48:00 [late.sh] --- SSH einrichten ---" >> "$G/run/logs/late.log"
check "late.sh-Schritt: Schritt 6 mit Name" "6|Thin Client wird eingerichtet: SSH einrichten" "$(phase)"
printf 'TC_HOSTNAME=tc-muster\n' > "$G/run/state.env"
env "${PE[@]}" TC_PROGRESS_ONCE=1 bash "$SCR/progress.sh"; check "progress.sh einmal: Exit 0" 0 $?
has "Anzeige: Titel" "THIN CLIENT WIRD INSTALLIERT" "$G/tty"
has "Anzeige: Warnung" "NICHT ausschalten" "$G/tty"
has "Anzeige: Geraetename" "tc-muster" "$G/tty"
has "Anzeige: Schritt" "Schritt 6 von 6 : Thin Client wird eingerichtet: SSH einrichten" "$G/tty"
has "Anzeige: Balken voll" "[####################################]" "$G/tty"
[ -e "$G/run/progress.pid" ] && bad "PID-Datei bleibt liegen" || ok "PID-Datei entfernt"
check "keine Zeile breiter als 80 Zeichen" 0 "$(sed 's/\x1b\[[0-9;]*[A-Za-z]//g' "$G/tty" | awk 'length > 80' | grep -vc 'SSH einrichten')"
# Laufende Anzeige wird von vt_begin (Report/Fehler) beendet
: > "$G/tty"; rm -f "$G/run/progress.stop"
env "${PE[@]}" bash "$SCR/progress.sh" & PP=$!
for i in 1 2 3 4 5 6 7 8 9 10; do [ -s "$G/run/progress.pid" ] && break; sleep 0.2; done
has "laeuft: PID-Datei" "$PP" "$G/run/progress.pid"
env "${PE[@]}" bash -c ". '$SCR/common.sh'; vt_begin" 2>/dev/null
sleep 0.5; kill -0 "$PP" 2>/dev/null && { bad "vt_begin beendet progress.sh nicht"; kill "$PP"; } || ok "vt_begin beendet progress.sh"
wait "$PP" 2>/dev/null
[ -e "$G/run/progress.pid" ] && bad "PID-Datei nach Stopp noch da" || ok "PID-Datei nach Stopp entfernt"
# Drehzeichen "\" (Durchlauf 3) darf die Steuersequenz danach nicht als Text ausgeben
for k in 0 1 2 3; do
    : > "$G/tty"; env "${PE[@]}" bash -c ". '$SCR/common.sh'; progress_draw $(date +%s) $k"
    hasnt "Drehzeichen $k: keine sichtbare Steuersequenz" '033[' "$G/tty"
done
has "Drehzeichen 3 ist ein Backslash" ']  \' "$G/tty"

# Update-Sperre (Updates erst nach der Installation)
SK="$G/target/etc/apt/apt.conf.d/99thinclient-skip-install-updates"
tick() { env "${PE[@]}" TC_TARGET="$G/target" bash -c ". '$SCR/common.sh'; skip_updates_tick $1"; }
mkdir -p "$G/data/autoinstall"; rm -f "$G/run/updates-skipped"
echo "TC_INSTALL_UPDATES='true'" > "$G/data/autoinstall/thinclient.conf"; mkdir -p "$G/target/etc/apt/apt.conf.d"
tick 4; check "Updates gewaehlt: nichts zu tun (0)" 0 $?
[ -e "$SK" ] && bad "Sperre trotz Updates gesetzt" || ok "Updates gewaehlt: keine Sperre"
echo "TC_INSTALL_UPDATES='false'" > "$G/data/autoinstall/thinclient.conf"
tick 3; check "Schritt 3 (System wird noch kopiert): noch nicht (1)" 1 $?
[ -e "$SK" ] && bad "Sperre zu frueh gesetzt" || ok "Schritt 3: keine Sperre"
tick 4; check "Schritt 4: gesetzt (0)" 0 $?
has "Sperre: Blacklist .*" 'Unattended-Upgrade::Package-Blacklist { ".*"; };' "$SK"
[ -s "$G/run/updates-skipped" ] && ok "Merker fuer late.sh gesetzt" || bad "Merker fehlt"
rm -f "$SK"; tick 5; check "einmal gesetzt: nicht erneut (0)" 0 $?
[ -e "$SK" ] && bad "Sperre doppelt gesetzt" || ok "nicht erneut gesetzt"
rm -f "$G/run/updates-skipped"; tick 6; check "Schritt 6 (late.sh laeuft): zu spaet, nicht setzen (1)" 1 $?
[ -e "$SK" ] && bad "Sperre nach postinstall gesetzt" || ok "Schritt 6: keine Sperre"
grep -q 'skip_updates_tick' "$SCR/progress.sh" && ok "progress.sh setzt die Sperre" || bad "progress.sh ruft skip_updates_tick nicht"
grep -q 'TC_SKIP_UPDATES_FILE' "$SCR/late.sh" && ok "late.sh entfernt die Sperre" || bad "late.sh kennt die Sperre nicht"

grep -q 'progress_start' "$SCR/early.sh" && ok "early.sh startet die Anzeige" || bad "early.sh startet die Anzeige nicht"
check "early.sh: kein vt_end nach dem Countdown" 0 "$(sed -n '/Warnung mit Countdown/,$p' "$SCR/early.sh" | grep -c '^vt_end')"

echo
if [ "$FAIL" = 0 ]; then echo "Alle Tests bestanden"; else echo "Es gibt Fehler"; fi
exit "$FAIL"
