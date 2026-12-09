#!/bin/bash
# =============================================================================
#  thinclient-readonly - Nur-Lesen-Modus des Thin Clients umschalten (Zielsystem, root)
#
#    thinclient-readonly status   zeigt Modus jetzt und beim naechsten Start
#    thinclient-readonly on       ab dem naechsten Start: Systemplatte nur lesen
#    thinclient-readonly off      ab dem naechsten Start: normal beschreibbar (Wartung, Updates)
#
#  Technik: dracut-Modul "overlayfs" (in dracut-core enthalten) legt eine Schreibschicht im RAM
#  ueber die nur lesend eingehaengte Platte. Alle Aenderungen sind nach einem Neustart weg.
#  Der Schalter ist die Variable tc_readonly in /boot/grub/grubenv; GRUB haengt dann
#  "rd.overlay=..." an den Kernel an. Umschalten braucht daher kein update-grub.
#  Der Wiederherstellungs-Eintrag von GRUB (recovery mode) startet immer beschreibbar.
# =============================================================================
set -uo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C.UTF-8
BASE=/run/rootfsbase                       # hier liegt im Nur-Lesen-Modus die echte Platte
GRUBENV=/boot/grub/grubenv
DRACUT_CONF=/etc/dracut.conf.d/50-thinclient-readonly.conf
GRUB_DEFAULT=/etc/default/grub.d/90-thinclient-readonly.cfg
GRUB_SNIPPET=/etc/grub.d/06_thinclient_readonly
# Im Nur-Lesen-Modus nicht starten: Updates und Snaps wuerden bei jedem Start erneut in den RAM
# geladen; eine Swap-Datei geht auf overlayfs nicht; die EFI-Partition liegt nicht unter der
# Schreibschicht und bleibt deshalb ausgehaengt; die GRUB-Dienste wollen grubenv schreiben.
# Legacy-BIOS: gleiche Technik (grubenv und /etc/grub.d gelten fuer grub-pc genauso); boot-efi.mount
# gibt es dort nicht - ein Drop-in fuer eine fehlende Einheit wird von systemd ignoriert.
SKIP_UNITS="apt-daily.timer apt-daily-upgrade.timer fwupd-refresh.timer snapd.socket snapd.service
            snapd.seeded.service snapd.snap-repair.timer swap.img.swap boot-efi.mount
            grub2-common.service grub-initrd-fallback.service"

fail() { echo "FEHLER: $*" >&2; exit 1; }
active() { grep -qE '(^| )rd\.overlay(=| |$)' /proc/cmdline && mountpoint -q "$BASE"; }
env_file() { if active; then echo "$BASE$GRUBENV"; else echo "$GRUBENV"; fi; }
next_on() { grub-editenv "$(env_file)" list 2>/dev/null | grep -qx 'tc_readonly=1'; }

set_flag() {
    local rc=0
    if active; then mount -o remount,rw "$BASE" || fail "Platte konnte nicht beschreibbar gemacht werden."; fi
    grub-editenv "$(env_file)" set "tc_readonly=$1" || rc=1
    sync
    if active; then mount -o remount,ro "$BASE" || echo "WARNUNG: Platte bleibt bis zum Neustart beschreibbar." >&2; fi
    [ "$rc" = 0 ] || fail "Schalter konnte nicht gespeichert werden ($GRUBENV)."
}

initrds_ok() {     # jedes initrd muss das Modul enthalten, sonst startet das Geraet beschreibbar
    local f list n=0
    for f in /boot/initrd.img-*; do
        [ -f "$f" ] || continue
        list="$(lsinitrd "$f" 2>/dev/null)"
        case "$list" in *mount-overlayfs.sh*) n=$((n + 1)) ;; *) return 1 ;; esac
    done
    [ "$n" -gt 0 ]
}

prepare() {
    local u
    command -v dracut >/dev/null && command -v lsinitrd >/dev/null || fail "dracut fehlt."
    mkdir -p /etc/dracut.conf.d /etc/default/grub.d
    echo 'add_dracutmodules+=" overlayfs "' > "$DRACUT_CONF"

    # GRUB setzt $tc_overlay beim Start ein (hier bewusst nicht ausgewertet)
    cat > "$GRUB_DEFAULT" <<'EOF'
# xubuntu-thinclient-builder: siehe thinclient-readonly
GRUB_CMDLINE_LINUX_DEFAULT="$GRUB_CMDLINE_LINUX_DEFAULT \$tc_overlay"
EOF
    # have_grubenv leeren: GRUB merkt sich sonst bei jedem Start "recordfail" auf der Platte. Das
    # System kann den Merker im Nur-Lesen-Modus nicht loeschen -> 30 s Menue bei jedem Start.
    cat > "$GRUB_SNIPPET" <<'EOF'
#!/bin/sh
cat <<'GRUB'
set tc_overlay=
if [ "${tc_readonly}" = "1" ]; then
    set tc_overlay="rd.overlay=tmpfs:size=50%"
    set recordfail=
    set have_grubenv=
    set timeout_style=hidden
    set timeout=1
fi
export tc_overlay
GRUB
EOF
    chmod 0755 "$GRUB_SNIPPET"

    for u in $SKIP_UNITS; do
        mkdir -p "/etc/systemd/system/$u.d"
        printf '[Unit]\nConditionKernelCommandLine=!rd.overlay\n' > "/etc/systemd/system/$u.d/50-thinclient-readonly.conf"
    done

    # Ohne feste Maschinen-ID waere jeder Start ein "erster Start" mit neuer ID
    grep -qxE '[0-9a-f]{32}' /etc/machine-id 2>/dev/null || systemd-machine-id-setup || fail "Maschinen-ID konnte nicht erzeugt werden."
    grep -qxE '[0-9a-f]{32}' /etc/machine-id || fail "Maschinen-ID ungueltig."

    printf '#!/bin/sh\necho\n/usr/local/sbin/thinclient-readonly status\n' > /etc/update-motd.d/98-thinclient-readonly
    chmod 0755 /etc/update-motd.d/98-thinclient-readonly

    initrds_ok || update-initramfs -u -k all || fail "initrd konnte nicht erzeugt werden."
    initrds_ok || fail "Modul overlayfs fehlt im initrd."
    update-grub || fail "update-grub fehlgeschlagen."
    grep -qE '^[[:space:]]*linux.*[$]tc_overlay' /boot/grub/grub.cfg || fail "Schalter fehlt in grub.cfg."
}

status() {
    if active; then echo "Nur-Lesen-Modus jetzt: EIN - Aenderungen gehen beim Neustart verloren."
    else echo "Nur-Lesen-Modus jetzt: AUS"; fi
    if next_on; then echo "Beim naechsten Start:  EIN"; else echo "Beim naechsten Start:  AUS"; fi
}

case "${1:-status}" in
    status) status; exit 0 ;;
    on|off) [ "$(id -u)" = 0 ] || fail "Bitte mit sudo starten." ;;
    *) echo "Aufruf: thinclient-readonly status|on|off" >&2; exit 2 ;;
esac
if [ "$1" = on ]; then
    active || prepare
    set_flag 1
    next_on || fail "Schalter wurde nicht gespeichert."
else
    set_flag 0
fi
status
