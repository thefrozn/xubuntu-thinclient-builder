#!/bin/bash
# Simulation von late.sh (ohne Root, ohne echtes Zielsystem; laeuft in Git Bash).
# curtin, findmnt, umount, mountpoint sind Attrappen. Geprueft werden fuer beide Varianten
# (mit/ohne Cisco) und die Fehlerfaelle: Cisco-Entscheidung, Zielkonfiguration, Dienste,
# Report-Zeilen, Reihenfolge Report -> Aushaengen -> Anzeige -> Ausschalten.
# Aufruf: bash tests/test-late-sim.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC="$ROOT/src/payload"
FAIL=0
ALLW=()
trap 'rm -rf "${ALLW[@]}"' EXIT
ok()   { echo "OK   $1"; }
bad()  { echo "FAIL $1"; FAIL=1; }
has()   { if grep -qF -- "$2" "$3" 2>/dev/null; then ok "$1"; else bad "$1 (fehlt: '$2' in $(basename "$3"))"; fi; }
hasnt() { if grep -qF -- "$2" "$3" 2>/dev/null; then bad "$1 (unerwartet: '$2')"; else ok "$1"; fi; }
exists()  { [ -e "$2" ] && ok "$1" || bad "$1 (fehlt: $2)"; }
missing() { [ -e "$2" ] && bad "$1 (sollte fehlen: $2)" || ok "$1"; }

# sim <name> <cisco true|false> <dateien: both|nopkg|none> <install-ok: 0|1>
sim() {
    local name="$1" cisco="$2" files="$3" instfail="$4"
    W="$(mktemp -d)"; ALLW+=("$W"); ST="$W/state"; B="$W/bin"; T="$W/target"; D="$W/data"; R="$W/run"
    EV="$W/events"; CALLS="$W/calls"
    mkdir -p "$ST" "$B" "$T"/{etc/ssh,usr/sbin,usr/share/xsessions,etc/lightdm,etc/netplan,root,home} \
             "$D"/{autoinstall,payload/cisco,reports/tc-test} "$R/scripts"
    cp "$SRC"/scripts/*.sh "$R/scripts/"; cp -r "$SRC"/scripts "$SRC"/kiosk "$SRC"/xfconf "$D/payload/"
    touch "$ST/tcsetup" "$T/usr/share/xsessions/xubuntu.desktop"; mkdir -p "$T/usr/bin"
    printf '#!/bin/sh\n' > "$T/usr/sbin/sshd"; touch "$T/usr/bin/unattended-upgrade"
    chmod +x "$T/usr/sbin/sshd"
    echo 'PRETTY_NAME="Ubuntu 26.04.1 LTS"' > "$T/etc/os-release"
    echo "ssh-ed25519 AAAAC3NzaHOSTKEY root@x" > "$T/etc/ssh/ssh_host_ed25519_key.pub"
    echo "network: {}" > "$T/etc/netplan/50-cloud-init.yaml"
    [ "$files" = both ]  && touch "$D/payload/cisco/csc.tar.gz" "$D/payload/cisco/vpn.xml"
    cat > "$D/autoinstall/thinclient.conf" <<C
TC_BUILD_ID='b1'
TC_CISCO_ENABLED='$cisco'
TC_VPN_ADDRESS='$([ "$cisco" = true ] && echo vpn.firma.de)'
TC_RDP_SERVER='rds01.firma.local'
TC_RDP_DOMAIN='FIRMA'
TC_RDP_CLIENT='freerdp'
TC_USER_HASH='\$6\$x\$y'
TC_ADMIN_HASH='\$6\$x\$z'
TC_CISCO_FILE='$([ "$cisco" = true ] && echo csc.tar.gz)'
TC_CISCO_PROFILE='$([ "$cisco" = true ] && echo vpn.xml)'
C
    cat > "$R/state.env" <<S
TC_LOG=$D/reports/tc-test/install.log
TC_HOSTNAME=tc-test
TC_REPORT_DIR=$D/reports/tc-test
TC_DISK=/dev/sda
TC_DISK_SIZE=64000000000
TC_DISK_MODEL=Virtual
TC_NIC=eth0
TC_MAC=00:15:5d:aa:bb:cc
S
    # --- Attrappen ---
    cat > "$B/curtin" <<X
#!/bin/bash
shift 3   # in-target --target=/target --
echo "\$*" >> "$CALLS"
case "\$1 \${2:-}" in
  "id tcsetup") [ -e "$ST/tcsetup" ]; exit ;;
  "id admin")   [ -e "$ST/admin" ];   exit ;;
  "id user")    [ -e "$ST/user" ];    exit ;;
  "getent group") [ "\$3" != admin ]; exit ;;
  "usermod -l") rm -f "$ST/tcsetup"; touch "$ST/admin" ;;
  "useradd -m") touch "$ST/\${@: -1}" ;;
  "ssh-keygen -q") echo PRIV > "$T/root/tc_admin_ed25519"; echo "ssh-ed25519 AAAAPUB admin" > "$T/root/tc_admin_ed25519.pub" ;;
  "ssh-keygen -lf") echo "256 SHA256:test (ED25519)" ;;
  "/usr/local/lib/thinclient/install-cisco.sh "*)
      [ "$instfail" = 1 ] && exit 1
      mkdir -p "$T/var/lib/thinclient"; echo 5.1.8.105 > "$T/var/lib/thinclient/cisco-version" ;;
esac
exit 0
X
    cat > "$B/findmnt" <<X
#!/bin/bash
[ -e "$ST/unmounted" ] && exit 1
case "\$*" in *SOURCE*) echo /dev/sdb2 ;; *) echo "$D" ;; esac
X
    cat > "$B/umount" <<X
#!/bin/bash
echo "UMOUNT report=\$( [ -s "$D/reports/tc-test/report.txt" ] && echo ja ) key=\$( [ -s "$D/reports/tc-test/admin_ed25519" ] && echo ja ) connect=\$( [ -s "$D/reports/tc-test/connect.cmd" ] && echo ja )" >> "$EV"
touch "$ST/unmounted"
X
    printf '#!/bin/bash\nexit 0\n' > "$B/mountpoint"
    printf '#!/bin/bash\necho 4\n' > "$B/nproc"
    printf '#!/bin/bash\necho "2: eth0    inet 10.0.0.5/24 brd 10.0.0.255 scope global eth0"\n' > "$B/ip"
    chmod +x "$B"/*
    : > "$W/tty"
    PATH="$B:$PATH" TC_RUN="$R" TC_DATA="$D" TC_TARGET="$T" TC_FINAL_SECONDS=2 \
        TC_TTY="$W/tty" TC_TTY_IN=/dev/null TC_TEST_POWEROFF_FILE="$EV" \
        bash "$R/scripts/late.sh" > "$W/out" 2>&1
    RC=$?
    REP="$D/reports/tc-test/report.txt"
    echo "--- $name (rc=$RC) ---"
    [ "$RC" = 0 ] && ok "late.sh endet ohne Fehler" || { bad "late.sh rc=$RC"; tail -5 "$W/out"; }
}
order_ok() {   # Report/Schluessel vor dem Aushaengen, Ausschalten danach
    has "Report, Schluessel, connect.cmd vor dem Aushaengen geschrieben" "UMOUNT report=ja key=ja connect=ja" "$EV"
    [ "$(tail -n1 "$EV")" = POWEROFF ] && ok "Ausschalten als letzter Schritt" || bad "Reihenfolge: $(tr '\n' ' ' < "$EV")"
    has "Anzeige mit Countdown"     "Ausschalten in" "$W/tty"
    has "Anzeige: Hinweis"          "Stick abziehen, dann einschalten." "$W/tty"
    has "Anzeige: Stick ausgehaengt" "Stick sauber ausgehaengt." "$W/tty"
    has "Anzeige zeigt Report"      "Hostname          : tc-test" "$W/tty"
    exists "Merker fuer error.sh"   "$R/install-complete"
    hasnt "keine Neustart-Reste"    "reboot" "$W/out"
}

sim "OHNE Cisco" false none 0
has   "Report: Cisco nicht gewaehlt"     "Cisco VPN         : nicht gewählt" "$REP"
has   "Report: VPN nicht installiert"    "VPN-Adresse       : nicht installiert" "$REP"
has   "Report: Version nicht installiert" "Cisco-Version     : nicht installiert" "$REP"
has   "Ziel-Konfig: Cisco aus"           "TC_CISCO_ENABLED=false" "$T/etc/thinclient/thinclient.conf"
has   "Ziel-Konfig: keine VPN-Adresse"   "TC_VPN_ADDRESS=''" "$T/etc/thinclient/thinclient.conf"
missing "kein install-cisco.sh im Ziel"  "$T/usr/local/lib/thinclient/install-cisco.sh"
missing "kein Cisco-Wiederholungsdienst" "$T/etc/systemd/system/thinclient-cisco-retry.service"
missing "kein Cisco-Ordner im Ziel"      "$T/var/lib/thinclient/cisco"
hasnt "kein Cisco-Aufruf"                "install-cisco" "$CALLS"
exists "Kiosk-Autostart vorhanden"       "$T/etc/xdg/autostart/thinclient-kiosk.desktop"
exists "Firmen-PC-Verknuepfung im Ziel"  "$T/usr/local/lib/thinclient/Firmen-PC.desktop"
has   "status: ERFOLGREICH (ohne Warnung)" "ERFOLGREICH (" "$D/reports/tc-test/status.txt"
order_ok

sim "MIT Cisco, installiert" true both 0
has   "Report: installiert"              "Cisco VPN         : installiert" "$REP"
has   "Report: VPN-Adresse"              "VPN-Adresse       : vpn.firma.de" "$REP"
has   "Report: Version"                  "Cisco-Version     : 5.1.8.105" "$REP"
has   "Ziel-Konfig: Cisco an"            "TC_CISCO_ENABLED=true" "$T/etc/thinclient/thinclient.conf"
has   "install-cisco.sh aufgerufen"      "/usr/local/lib/thinclient/install-cisco.sh /var/lib/thinclient/cisco/csc.tar.gz /var/lib/thinclient/cisco/vpn.xml" "$CALLS"
missing "kein Wiederholungsdienst noetig" "$T/etc/systemd/system/thinclient-cisco-retry.service"
order_ok

sim "MIT Cisco, Installation scheitert" true both 1
has   "Report: Fehler mit Grund"         "Cisco VPN         : Fehler (Installation fehlgeschlagen" "$REP"
has   "Report: VPN nicht installiert"    "VPN-Adresse       : nicht installiert" "$REP"
exists "Wiederholungsdienst angelegt"    "$T/etc/systemd/system/thinclient-cisco-retry.service"
has   "status: MIT WARNUNGEN"            "ERFOLGREICH MIT WARNUNGEN" "$D/reports/tc-test/status.txt"
order_ok

sim "MIT Cisco, Paket/Profil fehlen auf dem Stick" true none 0
has   "Report: Fehler, Dateien fehlen"   "Cisco VPN         : Fehler (Paket csc.tar.gz und Profil vpn.xml fehlt auf dem Stick)" "$REP"
has   "Report-Warnung deutlich"          "CISCO GEWAEHLT, ABER NICHT INSTALLIERT" "$REP"
has   "Log: deutlich"                    "CISCO GEWAEHLT, ABER NICHT INSTALLIERT" "$D/reports/tc-test/install.log"
missing "kein Wiederholungsdienst (nichts zu installieren)" "$T/etc/systemd/system/thinclient-cisco-retry.service"
has   "Installation trotzdem fertig"     "ERFOLGREICH MIT WARNUNGEN" "$D/reports/tc-test/status.txt"
order_ok

echo
[ "$FAIL" = 0 ] && echo "Alle Tests bestanden" || echo "TESTS FEHLGESCHLAGEN"
exit "$FAIL"
