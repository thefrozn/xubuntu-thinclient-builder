#!/bin/bash
# Simulation von late.sh (ohne Root, ohne echtes Zielsystem; laeuft in Git Bash).
# curtin, findmnt, umount, mountpoint, sync sind Attrappen. Geprueft werden:
#   - beide Varianten (mit/ohne Cisco) und Cisco-Fehlerfaelle
#   - Benutzer: tcsetup sofort da / erst spaeter / fehlt (Fallback) / schon umbenannt,
#     Endkontrolle (sudo, Passwort-Hash, tcsetup entfernt) -> sonst Abbruch
#   - SSH: sshd -t schlaegt fehl, authorized_keys/.ssh falsche Rechte -> Abbruch (error.sh)
#   - Stick: Datei fehlt / Schluessel beschaedigt -> status.txt + Warnung am Bildschirm
#   - Aushaengen mit Wiederholungen, lazy unmount nur als Notloesung (mit Warnung)
#   - Reihenfolge Report -> Pruefung -> Aushaengen -> Anzeige -> Ausschalten
# Fehler-Simulation ueber SIM_*-Variablen (nur in diesem Test, die Attrappen lesen sie).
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
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (erwartet '$2', ist '$3')"; fi; }

# sim <name> <cisco true|false> <dateien: both|none> <install-fail: 0|1> [SIM_x=y ...]
#   SIM_TCSETUP   = now (Standard) | later (erscheint bei der 3. Pruefung) | never | renamed | both
#   SIM_RENAME_BROKEN=1  usermod -l legt admin an, entfernt tcsetup aber nicht
#   SIM_HASH_BROKEN=1    usermod -p setzt einen falschen Hash
#   SIM_NOSUDO=1         admin landet nicht in sudo
#   SIM_SSHD_FAIL=1      sshd -t meldet Fehler
#   SIM_AK_STAT / SIM_SSHDIR_STAT   Ausgabe von "stat -c '%U %a'" (Standard: admin 600 / admin 700)
#   SIM_LOSE=<datei>     sync "verliert" diese Datei im Report-Ordner
#   SIM_CORRUPT=1        sync beschaedigt den privaten Schluessel auf dem Stick
#   SIM_UMOUNT_FAIL=<n>|always   umount scheitert n-mal bzw. immer (lazy klappt)
#   SIM_TERM=false       Terminal-Sperre abgewaehlt; SIM_TERM_FAIL=1 Sperren scheitert
#   SIM_RO=true          Nur-Lesen-Modus gewaehlt; SIM_RO_FAIL=1 Einschalten scheitert
#   SIM_LEAK_KEY=1       ein Installer-Log enthaelt den Inhalt des neuen privaten Schluessels
#   SIM_BOOT=uefi-sb (Standard) | uefi | bios   Bootmodus (Attrappe /sys/firmware/efi)
#   SIM_LOGIN=remember|fixed|auto  RDP-Anmeldung; SIM_RDPUSER=<name>; SIM_RDPPW=<passwort> (auto)
#   SIM_CERTIGN=true               RDP-Server-Zertifikat nicht pruefen
#   SIM_BOOTLOADER=missing   Bootloader-Paket fehlt im Zielsystem
#   SIM_LDM=override|fail    lightdm --show-config: Autologin ueberschrieben | Befehl fehlt
#   SIM_NOSESSION=1          keine Xfce-Sitzung in /usr/share/xsessions
#   SIM_UPD=false            Updates erst spaeter; SIM_SKIPSET=1: progress.sh hat die Sperre gesetzt
sim() {
    local name="$1" cisco="$2" files="$3" instfail="$4"; shift 4
    unset "${!SIM_@}"
    local kv; for kv in "$@"; do export "${kv?}"; done
    W="$(mktemp -d)"; ALLW+=("$W"); ST="$W/state"; B="$W/bin"; T="$W/target"; D="$W/data"; R="$W/run"
    EV="$W/events"; CALLS="$W/calls"
    # Installer-Logs (Attrappe) mit Geheimnissen -> muessen gefiltert auf dem Stick landen
    IL="$W/var-log-installer"; mkdir -p "$IL/curtin-install"
    mkdir -p "$ST" "$B" "$T"/{etc/ssh,usr/sbin,usr/share/xsessions,etc/lightdm,etc/netplan,root,home} \
             "$D"/{autoinstall,payload/cisco,reports/tc-test} "$R/scripts"
    cp "$SRC"/scripts/*.sh "$R/scripts/"; cp -r "$SRC"/scripts "$SRC"/kiosk "$SRC"/xfconf "$D/payload/"
    case "${SIM_TCSETUP:-now}" in
        now) touch "$ST/tcsetup" ;; renamed) touch "$ST/admin" ;; both) touch "$ST/tcsetup" "$ST/admin" ;;
    esac
    [ -n "${SIM_NOSESSION:-}" ] || touch "$T/usr/share/xsessions/xubuntu.desktop"; mkdir -p "$T/usr/bin" "$T/usr/share/zoneinfo/Europe" "$T/etc/default"
    touch "$T/usr/share/zoneinfo/Europe/Berlin"
    printf '#!/bin/sh\n' > "$T/usr/sbin/sshd"; touch "$T/usr/bin/unattended-upgrade"
    # VNC-Server (Paket tigervnc-scraping-server), SIM_NOVNC = Paket fehlt
    [ -n "${SIM_NOVNC:-}" ] || { printf '#!/bin/sh\n' > "$T/usr/bin/X0tigervnc"; chmod +x "$T/usr/bin/X0tigervnc"; }
    chmod +x "$T/usr/sbin/sshd"
    echo 'PRETTY_NAME="Ubuntu 26.04.1 LTS"' > "$T/etc/os-release"
    echo "ssh-ed25519 AAAAC3NzaHOSTKEY root@x" > "$T/etc/ssh/ssh_host_ed25519_key.pub"
    echo "network: {}" > "$T/etc/netplan/50-cloud-init.yaml"
    case "${SIM_BOOT:-uefi-sb}" in
        uefi-sb) mkdir -p "$W/efi/efivars"; printf "\006\000\000\000\001" > "$W/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c" ;;
        uefi)    mkdir -p "$W/efi/efivars"; printf "\006\000\000\000\000" > "$W/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c" ;;
    esac
    if [ -n "${SIM_SKIPSET:-}" ]; then mkdir -p "$T/etc/apt/apt.conf.d"; echo "Unattended-Upgrade::Package-Blacklist { \".*\"; };" > "$T/etc/apt/apt.conf.d/99thinclient-skip-install-updates"; echo 12:00:00 > "$R/updates-skipped"; fi
    [ "$files" = both ]  && touch "$D/payload/cisco/csc.tar.gz" "$D/payload/cisco/vpn.xml"
    cat > "$D/autoinstall/thinclient.conf" <<C
TC_BUILD_ID='b1'
TC_CISCO_ENABLED='$cisco'
TC_VPN_ADDRESS='$([ "$cisco" = true ] && echo vpn.firma.de)'
TC_RDP_SERVER='rds01.firma.local'
TC_RDP_DOMAIN='FIRMA'
TC_RDP_CLIENT='freerdp'
TC_RDP_LOGIN='${SIM_LOGIN:-manual}'
TC_RDP_USER='${SIM_RDPUSER:-}'
TC_RDP_CERT_IGNORE='${SIM_CERTIGN:-false}'
TC_READONLY='${SIM_RO:-false}'
TC_LOCK_TERMINAL='${SIM_TERM:-true}'
TC_INSTALL_UPDATES='${SIM_UPD:-true}'
$([ -n "${SIM_VNC:-}" ] && echo "TC_VNC='$SIM_VNC'")
$([ -n "${SIM_VNCASK:-}" ] && echo "TC_VNC_CONSENT='$SIM_VNCASK'")
TC_USER_HASH='\$6\$x\$y'
TC_ADMIN_HASH='\$6\$x\$z'
TC_CISCO_FILE='$([ "$cisco" = true ] && echo csc.tar.gz)'
TC_CISCO_PROFILE='$([ "$cisco" = true ] && echo vpn.xml)'
C
    # Gespeichertes RDP-Passwort wie vom Build-Skript: Base64 + Zeilenende
    [ -n "${SIM_RDPPW:-}" ] && printf '%s\n' "$(printf '%s' "$SIM_RDPPW" | base64 | tr -d '\n')" > "$D/autoinstall/rdp-autologin"
    # Mehrere Verbindungen (ab v0.4.1): SIM_MULTI = zusaetzliche conf-Zeilen, SIM_RDPPW2 = Passwort Verbindung 2
    [ -n "${SIM_MULTI:-}" ] && printf "%s\n" "$SIM_MULTI" >> "$D/autoinstall/thinclient.conf"
    [ -n "${SIM_RDPPW2:-}" ] && printf "%s\n" "$(printf "%s" "$SIM_RDPPW2" | base64 | tr -d "\n")" > "$D/autoinstall/rdp-autologin-2"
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
  "id tcsetup")
      if [ "\${SIM_TCSETUP:-}" = later ] && [ ! -e "$ST/tc_appeared" ]; then
          echo x >> "$ST/tc_checks"
          [ "\$(wc -l < "$ST/tc_checks")" -ge 3 ] && touch "$ST/tcsetup" "$ST/tc_appeared"
      fi
      [ -e "$ST/tcsetup" ]; exit ;;
  "id admin")   [ -e "$ST/admin" ];   exit ;;
  "id user")    [ -e "$ST/user" ];    exit ;;
  "id -nG")     [ -e "$ST/admin" ] || exit 1
                if [ -n "\${SIM_NOSUDO:-}" ]; then echo "admin adm"; else echo "admin sudo adm"; fi ;;
  "getent group") [ "\$3" != admin ]; exit ;;
  "getent shadow") [ -e "$ST/admin" ] || exit 2; echo "admin:\$(cat "$ST/admin_hash" 2>/dev/null):20000:0:99999:7:::" ;;
  "usermod -l") [ -n "\${SIM_RENAME_BROKEN:-}" ] || rm -f "$ST/tcsetup"; touch "$ST/admin" ;;
  "usermod -p") if [ "\$4" = admin ]; then
                    if [ -n "\${SIM_HASH_BROKEN:-}" ]; then echo 'falsch' > "$ST/admin_hash"; else printf '%s\n' "\$3" > "$ST/admin_hash"; fi
                fi ;;
  "useradd -m") touch "$ST/\${@: -1}" ;;
  "stat -c")
      case "\$4" in
        */authorized_keys) [ -e "$T\$4" ] || exit 1; echo "\${SIM_AK_STAT:-admin 600}" ;;
        */.ssh)            [ -d "$T\$4" ] || exit 1; echo "\${SIM_SSHDIR_STAT:-admin 700}" ;;
      esac ;;
  "/usr/sbin/sshd -t")
      if [ -n "\${SIM_SSHD_FAIL:-}" ]; then
          echo "/etc/ssh/sshd_config.d/00-thinclient.conf line 3: Bad configuration option: Foo" >&2; exit 255
      fi ;;
  "ssh-keygen -A") echo "ssh-keygen: generating new host keys: ED25519" ;;
  "ln -sfn") echo "\$3" > "$T\$4" ;;   # Git Bash kann keine echten Symlinks
  "update-locale "*) [ -n "\${SIM_LOCALE_BROKEN:-}" ] || echo "\$2" > "$T/etc/default/locale" ;;
  "ssh-keygen -q")
      printf -- '-----BEGIN OPENSSH PRIVATE KEY-----\n%s\n-----END OPENSSH PRIVATE KEY-----\n' "$KEYBODY" > "$T/root/tc_admin_ed25519"
      echo "ssh-ed25519 AAAAPUB admin" > "$T/root/tc_admin_ed25519.pub"
      [ -n "\${SIM_LEAK_KEY:-}" ] && echo "debug: $KEYBODY" > "$IL/leck.log" ;;
  "/usr/local/sbin/thinclient-terminal lock") [ -z "\${SIM_TERM_FAIL:-}" ]; exit ;;
  "/usr/local/sbin/thinclient-readonly on") [ -z "\${SIM_RO_FAIL:-}" ]; exit ;;
  "ssh-keygen -lf") echo "256 SHA256:test (ED25519)" ;;
  "lightdm --show-config")   # Format wie lightdm 1.32 (stderr): Gruppe, dann "<Quelle>  key=value"
      [ "\${SIM_LDM:-}" = fail ] && { echo "lightdm: command not found" >&2; exit 127; }
      { echo "   [Seat:*]"
        sed -n 's/^\([a-z-]*=.*\)/A  \1/p' "$T/etc/lightdm/lightdm.conf.d/50-thinclient.conf" \
          | { if [ "\${SIM_LDM:-}" = override ]; then sed 's/^A  autologin-user=.*/B  autologin-user=/'; else cat; fi; }
      } >&2 ;;
  "dpkg-query -W")
      [ "\${SIM_BOOTLOADER:-}" = missing ] && exit 1
      case "\$4" in
        grub-pc)               [ "\${SIM_BOOT:-uefi-sb}" = bios ] || exit 1 ;;
        grub-efi-amd64-signed) [ "\${SIM_BOOT:-uefi-sb}" != bios ] || exit 1 ;;
        *) exit 1 ;;
      esac
      printf 'install ok installed' ;;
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
if [ "\$1" = -l ]; then echo "UMOUNT_LAZY" >> "$EV"; touch "$ST/unmounted"; exit 0; fi
echo x >> "$ST/umount_calls"
n=\$(wc -l < "$ST/umount_calls")
case "\${SIM_UMOUNT_FAIL:-0}" in
  always) echo "UMOUNT_FAIL" >> "$EV"; exit 32 ;;
  *) if [ "\$n" -le "\${SIM_UMOUNT_FAIL:-0}" ]; then echo "UMOUNT_FAIL" >> "$EV"; exit 32; fi ;;
esac
echo "UMOUNT report=\$( [ -s "$D/reports/tc-test/report.txt" ] && echo ja ) key=\$( [ -s "$D/reports/tc-test/admin_ed25519" ] && echo ja ) connect=\$( [ -s "$D/reports/tc-test/connect.cmd" ] && echo ja ) status=\$( [ -s "$D/reports/tc-test/status.txt" ] && echo ja )" >> "$EV"
touch "$ST/unmounted"
X
    cat > "$B/sync" <<X
#!/bin/bash
RD="$D/reports/tc-test"
[ -n "\${SIM_LOSE:-}" ] && rm -f "\$RD/\$SIM_LOSE"
if [ -n "\${SIM_CORRUPT:-}" ] && [ -f "\$RD/admin_ed25519" ] && [ ! -e "$ST/corrupted" ]; then
    printf 'X' >> "\$RD/admin_ed25519"; touch "$ST/corrupted"
fi
exit 0
X
    printf '#!/bin/bash\nexit 0\n' > "$B/mountpoint"
    printf '#!/bin/bash\necho 4\n' > "$B/nproc"
    printf '#!/bin/bash\necho "2: eth0    inet 10.0.0.5/24 brd 10.0.0.255 scope global eth0"\n' > "$B/ip"
    chmod +x "$B"/*
    : > "$W/tty"
    printf 'identity:\n  password: "%s"\n' "$ADMIN_HASH_LIT" > "$IL/autoinstall-user-data"
    echo "curtin laeuft" > "$IL/curtin-install.log"
    SIMENV=(PATH="$B:$PATH" TC_RUN="$R" TC_DATA="$D" TC_TARGET="$T" TC_FINAL_SECONDS=2
            TC_INSTALLER_LOGDIR="$IL" TC_VARLOG="$W/varlog" TC_SYSFS_EFI="$W/efi"
            TC_TTY="$W/tty" TC_TTY_IN=/dev/null TC_TEST_POWEROFF_FILE="$EV"
            TC_USER_TRIES=4 TC_USER_STEP=0 TC_UMOUNT_TRIES=3)
    env "${SIMENV[@]}" bash "$R/scripts/late.sh" > "$W/out" 2>&1
    RC=$?
    LOGS="$D/reports/tc-test/logs"
    REP="$D/reports/tc-test/report.txt"; STATUS="$D/reports/tc-test/status.txt"; LOG="$D/reports/tc-test/install.log"
    echo "--- $name (rc=$RC) ---"
}
sim_ok() {
    [ "$RC" = 0 ] && ok "late.sh endet ohne Fehler" || { bad "late.sh rc=$RC"; tail -5 "$W/out"; }
}
# Erwarteter Abbruch: late.sh rc=1, danach error.sh wie im Installer (error-commands)
sim_abort() {   # sim_abort <grund-teiltext>
    [ "$RC" = 1 ] && ok "late.sh bricht ab (rc=1)" || bad "late.sh rc=$RC, Abbruch erwartet"
    missing "kein Merker install-complete" "$R/install-complete"
    hasnt "nicht ausgeschaltet"   "POWEROFF" "$EV"
    env "${SIMENV[@]}" bash "$R/scripts/error.sh" > "$W/err-out" 2>&1
    has "status.txt: FEHLGESCHLAGEN"   "FEHLGESCHLAGEN" "$STATUS"
    has "status.txt: Grund"            "$1" "$STATUS"
    has "report.txt: Grund"            "$1" "$REP"
    has "report.txt: Bootmodus"        "Bootmodus         : UEFI (Secure Boot an)" "$REP"
    has "Bildschirm: Grund"            "$1" "$W/tty"
    has "Bildschirm: rote Kopfzeile"   "INSTALLATION FEHLGESCHLAGEN" "$W/tty"
    has "Log: FEHLER mit Grund"        "FEHLER: $1" "$LOG"
    has "logs/FEHLER.txt: Grund"       "Grund         : $1" "$LOGS/FEHLER.txt"
    has "logs/FEHLER.txt: Schritt"     "Schritt       : late.sh: " "$LOGS/FEHLER.txt"
    has "logs/FEHLER.txt: late.log"    "=== Letzte 200 Zeilen aus late.log ===" "$LOGS/FEHLER.txt"
    has "Bildschirm: Log-Ordner"       "reports/tc-test/logs/" "$W/tty"
    no_secrets
}
no_secrets() {
    local hits
    hits="$(grep -rlE -e '\$(1|2a|2b|2y|5|6|7|y|gy)\$[./A-Za-z0-9]' -e '-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----' -e "$KEYBODY" "$LOGS" 2>/dev/null)"
    [ -z "$hits" ] && ok "logs/: keine Hashes/Schluessel (grep)" || bad "Geheimnisse in logs/: $hits"
}
logs_ok() {   # Diagnose-Logs nach erfolgreicher Installation
    [ ! -e "$LOGS/FEHLER.txt" ] && ok "Erfolg: keine FEHLER.txt" || bad "FEHLER.txt bei Erfolg"
    has "logs/skripte/late.log: Schritt-Start"  "SCHRITT START: Benutzer" "$LOGS/skripte/late.log"
    has "logs/skripte/late.log: Schritt-Ende"   "SCHRITT ENDE : SSH (Exit 0" "$LOGS/skripte/late.log"
    has "logs/skripte/late.log: Befehl mit Exit" "ENDE (Exit 0" "$LOGS/skripte/late.log"
    has "logs/skripte/late.log: Befehlsausgabe"  "    | ssh-keygen: generating new host keys: ED25519" "$LOGS/skripte/late.log"
    [ -s "$LOGS/skripte/late.trace.log" ] && ok "logs/skripte/late.trace.log" || bad "Trace fehlt"
    has "Installer-Logs kopiert"        "curtin laeuft" "$LOGS/installer/curtin-install.log"
    has "Installer-Log gefiltert"       "password: <ENTFERNT>" "$LOGS/installer/autoinstall-user-data"
    [ -f "$LOGS/system/journal.log" ] && ok "system/journal.log" || bad "journal.log fehlt"
    has "Geheimnis-Pruefung OK"         "OK - keine" "$LOGS/PRUEFUNG-GEHEIMNISSE.txt"
    has "report.txt: logs/ loeschbar"   "Installation kann logs/ geloescht werden." "$REP"
    no_secrets
}
order_ok() {   # Report/Schluessel/status vor dem Aushaengen, Ausschalten danach
    has "Report, Schluessel, connect.cmd, status.txt vor dem Aushaengen geschrieben" \
        "UMOUNT report=ja key=ja connect=ja status=ja" "$EV"
    [ "$(tail -n1 "$EV")" = POWEROFF ] && ok "Ausschalten als letzter Schritt" || bad "Reihenfolge: $(tr '\n' ' ' < "$EV")"
    has "Anzeige mit Countdown"     "Ausschalten in" "$W/tty"
    has "Anzeige: Hinweis"          "Stick abziehen, dann einschalten." "$W/tty"
    has "Anzeige: Stick ausgehaengt" "Stick sauber ausgehaengt." "$W/tty"
    has "Anzeige zeigt Report"      "Hostname          : tc-test" "$W/tty"
    exists "Merker fuer error.sh"   "$R/install-complete"
    hasnt "keine Neustart-Reste"    "reboot" "$W/out"
}
stick_ok() {
    has "status.txt: Stick-Pruefung OK"     "Stick-Pruefung: OK" "$STATUS"
    has "status.txt: Pruefsumme Schluessel" "SHA-256 stimmt mit Original ueberein" "$STATUS"
    has "Log: Stick-Pruefung"               "known_hosts        ok" "$LOG"
    hasnt "keine ACHTUNG-Warnung"           "ACHTUNG" "$W/tty"
}
users_ok() {
    exists  "admin existiert"         "$ST/admin"
    missing "tcsetup existiert nicht" "$ST/tcsetup"
    has "admin-Hash gesetzt"          '$6$x$z' "$ST/admin_hash"
    has "Log: Endkontrolle ok"        "Endkontrolle Benutzer ok" "$LOG"
    hasnt "Hash nicht im Log"         '$6$x$z' "$LOG"
}

KEYBODY='b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW'
ADMIN_HASH_LIT='$6$x$z'
# ============================ Varianten / Cisco ==============================
sim "OHNE Cisco" false none 0
sim_ok
has   "Report: Cisco nicht gewaehlt"     "Cisco VPN         : nicht gewählt" "$REP"
has   "Report: VPN nicht installiert"    "VPN-Adresse       : nicht installiert" "$REP"
has   "Report: Version nicht installiert" "Cisco-Version     : nicht installiert" "$REP"
has   "Zeitzone gesetzt"                "Europe/Berlin" "$T/etc/timezone"
has   "localtime -> Europe/Berlin"       "/usr/share/zoneinfo/Europe/Berlin" "$T/etc/localtime"
has   "Sprache gesetzt"                 "LANG=de_DE.UTF-8" "$T/etc/default/locale"
has   "locale-gen aufgerufen"           "locale-gen de_DE.UTF-8" "$CALLS"
has   "Ziel-Konfig: Cisco aus"           "TC_CISCO_ENABLED=false" "$T/etc/thinclient/thinclient.conf"
has   "Ziel-Konfig: keine VPN-Adresse"   "TC_VPN_ADDRESS=''" "$T/etc/thinclient/thinclient.conf"
missing "kein install-cisco.sh im Ziel"  "$T/usr/local/lib/thinclient/install-cisco.sh"
missing "kein Cisco-Wiederholungsdienst" "$T/etc/systemd/system/thinclient-cisco-retry.service"
missing "kein Cisco-Ordner im Ziel"      "$T/var/lib/thinclient/cisco"
hasnt "kein Cisco-Aufruf"                "install-cisco" "$CALLS"
exists "Kiosk-Autostart vorhanden"       "$T/etc/xdg/autostart/thinclient-kiosk.desktop"
exists "Firmen-PC-Verknuepfung im Ziel"  "$T/usr/local/lib/thinclient/Firmen-PC.desktop"
has   "status: ERFOLGREICH (ohne Warnung)" "ERFOLGREICH (" "$STATUS"
has   "sshd -t aufgerufen"               "/usr/sbin/sshd -t" "$CALLS"
has   "Log: SSH-Kontrolle ok"            "SSH-Kontrolle ok" "$LOG"
has   "connect.cmd: eindeutiger Ordner"  'tc-ssh-%RANDOM%' "$D/reports/tc-test/connect.cmd"
[ "$(tr -cd '\r' < "$D/reports/tc-test/connect.cmd" | wc -c)" -gt 10 ] && ok "connect.cmd: CRLF" || bad "connect.cmd ohne CRLF"
users_ok
stick_ok
logs_ok
order_ok

sim "MIT Cisco, installiert" true both 0
sim_ok
has   "Report: installiert"              "Cisco VPN         : installiert" "$REP"
has   "Report: VPN-Adresse"              "VPN-Adresse       : vpn.firma.de" "$REP"
has   "Report: Version"                  "Cisco-Version     : 5.1.8.105" "$REP"
has   "Ziel-Konfig: Cisco an"            "TC_CISCO_ENABLED=true" "$T/etc/thinclient/thinclient.conf"
has   "install-cisco-Log in logs/"      "ENDE (Exit 0" "$LOGS/skripte/late.log"
[ -f "$LOGS/skripte/install-cisco.log" ] && ok "logs/skripte/install-cisco.log" || bad "install-cisco.log fehlt"
has   "install-cisco.sh aufgerufen"      "/usr/local/lib/thinclient/install-cisco.sh /var/lib/thinclient/cisco/csc.tar.gz /var/lib/thinclient/cisco/vpn.xml" "$CALLS"
missing "kein Wiederholungsdienst noetig" "$T/etc/systemd/system/thinclient-cisco-retry.service"
order_ok

sim "MIT Cisco, Installation scheitert" true both 1
sim_ok
has   "Report: Fehler mit Grund"         "Cisco VPN         : Fehler (Installation fehlgeschlagen" "$REP"
has   "Report: VPN nicht installiert"    "VPN-Adresse       : nicht installiert" "$REP"
exists "Wiederholungsdienst angelegt"    "$T/etc/systemd/system/thinclient-cisco-retry.service"
has   "status: MIT WARNUNGEN"            "ERFOLGREICH MIT WARNUNGEN" "$STATUS"
order_ok

sim "MIT Cisco, Paket/Profil fehlen auf dem Stick" true none 0
sim_ok
has   "Report: Fehler, Dateien fehlen"   "Cisco VPN         : Fehler (Paket csc.tar.gz und Profil vpn.xml fehlt auf dem Stick)" "$REP"
has   "Report-Warnung deutlich"          "CISCO GEWAEHLT, ABER NICHT INSTALLIERT" "$REP"
has   "Log: deutlich"                    "CISCO GEWAEHLT, ABER NICHT INSTALLIERT" "$LOG"
missing "kein Wiederholungsdienst (nichts zu installieren)" "$T/etc/systemd/system/thinclient-cisco-retry.service"
has   "Kiosk ohne VPN (sonst endlose VPN-Warteschleife)" "TC_CISCO_ENABLED=false" "$T/etc/thinclient/thinclient.conf"
has   "Report: Hinweis RDP ohne VPN"     "der Kiosk verbindet RDP ohne VPN" "$REP"
has   "Installation trotzdem fertig"     "ERFOLGREICH MIT WARNUNGEN" "$STATUS"
order_ok

# ============================ Terminal-Sperre ================================
sim "Terminal-Sperre (Standard an)" false none 0
sim_ok
exists "Sperr-Skript liegt im Ziel"      "$T/usr/local/sbin/thinclient-terminal"
has   "gesperrt"                         "/usr/local/sbin/thinclient-terminal lock" "$CALLS"
has   "Report: gesperrt"                 "Terminal (user)   : fuer user gesperrt" "$REP"
has   "status: ERFOLGREICH (ohne Warnung)" "ERFOLGREICH (" "$STATUS"

sim "Terminal-Sperre abgewaehlt" false none 0 SIM_TERM=false
sim_ok
hasnt "nicht gesperrt"                   "thinclient-terminal lock" "$CALLS"
has   "Report: frei"                     "Terminal (user)   : frei" "$REP"

sim "Terminal-Sperre scheitert" false none 0 SIM_TERM_FAIL=1
sim_ok
has   "Report: nicht gesperrt"           "Terminal (user)   : NICHT gesperrt - Sperren fehlgeschlagen" "$REP"
has   "status: MIT WARNUNGEN"            "ERFOLGREICH MIT WARNUNGEN" "$STATUS"
order_ok

# ============================ Updates bei der Installation ===================
has   "Report: Updates eingespielt (alter Stick ohne Schalter)" "Updates           : bei der Installation eingespielt" "$REP"
sim "Updates spaeter, Sperre war gesetzt" false none 0 SIM_UPD=false SIM_SKIPSET=1
sim_ok
missing "Update-Sperre im Ziel entfernt"  "$T/etc/apt/apt.conf.d/99thinclient-skip-install-updates"
has   "Report: Updates spaeter"           "Updates           : NICHT bei der Installation - spaeter ueber die Uebersichtsseite (Knopf Updates)" "$REP"
has   "Log: uebersprungen"                "Updates bei der Installation uebersprungen (12:00:00), Sperre entfernt." "$LOG"
has   "automatische Updates danach aktiv" 'APT::Periodic::Unattended-Upgrade "1";' "$T/etc/apt/apt.conf.d/20auto-upgrades"
sim "Updates spaeter, Sperre nie gesetzt" false none 0 SIM_UPD=false
sim_ok
has   "Report: hat nicht gegriffen"       "Updates           : bei der Installation eingespielt (Ueberspringen hat nicht gegriffen)" "$REP"
sim "Updates bei der Installation, verirrte Sperre wird trotzdem entfernt" false none 0 SIM_UPD=true SIM_SKIPSET=1
sim_ok
missing "Sperre entfernt"                  "$T/etc/apt/apt.conf.d/99thinclient-skip-install-updates"
has   "Report: eingespielt"               "Updates           : bei der Installation eingespielt" "$REP"

# ============================ Nur-Lesen-Modus ================================
sim "Nur-Lesen-Modus aus (Standard)" false none 0
sim_ok
exists "Umschalt-Skript liegt im Ziel"   "$T/usr/local/sbin/thinclient-readonly"
hasnt "nicht eingeschaltet"              "thinclient-readonly on" "$CALLS"
has   "Report: aus"                      "Nur-Lesen-Modus   : aus" "$REP"

sim "RDP-Anmeldung: Standard (eingeben)" false none 0
sim_ok
has   "Ziel-Konfig: Anmeldung manual"    "TC_RDP_LOGIN=manual" "$T/etc/thinclient/thinclient.conf"
has   "Report: eingeben"                 "RDP-Anmeldung     : Benutzername und Passwort eingeben" "$REP"
missing "keine Passwortdatei"            "$T/etc/thinclient/rdp-autologin"
has   "Ziel-Konfig: Zertifikat pruefen"  "TC_RDP_CERT_IGNORE=false" "$T/etc/thinclient/thinclient.conf"
has   "Report: Zertifikat geprueft"      "RDP-Zertifikat    : wird geprueft" "$REP"
exists "thinclient-rdpcert im Ziel"      "$T/usr/local/sbin/thinclient-rdpcert"
exists "thinclient-rdp im Ziel"          "$T/usr/local/sbin/thinclient-rdp"

# ============================ Fernwartung (VNC, ab v0.4.3) ====================
sim "Fernwartung: alter Stick ohne Schluessel -> an, mit Zustimmung" false none 0
sim_ok
TCC="$T/etc/thinclient/thinclient.conf"
has   "Ziel-Konfig: TC_VNC=true"         "TC_VNC=true" "$TCC"
has   "Ziel-Konfig: Zustimmung an"       "TC_VNC_CONSENT=true" "$TCC"
exists "thinclient-vnc im Ziel"          "$T/usr/local/sbin/thinclient-vnc"
has   "Report: an mit Zustimmung"        "Fernwartung (VNC) : an, Benutzer muss jedes Mal zustimmen" "$REP"
hasnt "keine VNC-Warnung"                "VNC-Server (tigervnc" "$REP"

sim "Fernwartung: aus" false none 0 SIM_VNC=false SIM_VNCASK=true
sim_ok
has   "Ziel-Konfig: TC_VNC=false"        "TC_VNC=false" "$T/etc/thinclient/thinclient.conf"
has   "Report: AUS"                      "Fernwartung (VNC) : AUS (einschalten: sudo thinclient-vnc on)" "$REP"
exists "Werkzeug trotzdem im Ziel"       "$T/usr/local/sbin/thinclient-vnc"

sim "Fernwartung: ohne Zustimmung" false none 0 SIM_VNC=true SIM_VNCASK=false
sim_ok
has   "Ziel-Konfig: Zustimmung aus"      "TC_VNC_CONSENT=false" "$T/etc/thinclient/thinclient.conf"
has   "Report: OHNE Rueckfrage"          "Fernwartung (VNC) : an, OHNE Rueckfrage" "$REP"

sim "Fernwartung: VNC-Server fehlt" false none 0 SIM_NOVNC=1
has   "Report: Server fehlt"             "VNC-Server FEHLT" "$REP"
has   "Warnung mit Befehl"               "sudo apt-get install tigervnc-scraping-server" "$REP"
sim "RDP: Zertifikat nicht pruefen" false none 0 SIM_CERTIGN=true

sim_ok
has   "Ziel-Konfig: Zertifikat ignorieren" "TC_RDP_CERT_IGNORE=true" "$T/etc/thinclient/thinclient.conf"
has   "Report: NICHT geprueft"           "RDP-Zertifikat    : wird NICHT geprueft" "$REP"

sim "RDP-Anmeldung: Benutzer fest" false none 0 SIM_LOGIN=fixed SIM_RDPUSER='FIRMA\max muster'
sim_ok
has   "Ziel-Konfig: fixed"               "TC_RDP_LOGIN=fixed" "$T/etc/thinclient/thinclient.conf"
has   "Ziel-Konfig: Benutzer gequotet"   "TC_RDP_USER=FIRMA\\\\max\\ muster" "$T/etc/thinclient/thinclient.conf"
has   "Report: Benutzer fest"            'RDP-Anmeldung     : Benutzer fest: FIRMA\max muster' "$REP"
missing "keine Passwortdatei"            "$T/etc/thinclient/rdp-autologin"

PW_SIM='Sehr-Geheim!42'
PW_SIM_B64="$(printf '%s' "$PW_SIM" | base64 | tr -d '\n')"
sim "RDP-Anmeldung: automatisch" false none 0 SIM_LOGIN=auto SIM_RDPUSER=max SIM_RDPPW="$PW_SIM"
sim_ok
has   "Ziel-Konfig: auto"                "TC_RDP_LOGIN=auto" "$T/etc/thinclient/thinclient.conf"
has   "Passwortdatei im Ziel (Base64)"   "$PW_SIM_B64" "$T/etc/thinclient/rdp-autologin"
has   "Passwortdatei: root:user"         "chown root:user /etc/thinclient/rdp-autologin" "$CALLS"
hasnt "Passwort nicht in thinclient.conf" "$PW_SIM" "$T/etc/thinclient/thinclient.conf"
has   "Report: AUTOMATISCH"              "RDP-Anmeldung     : AUTOMATISCH als max (Passwort gespeichert!)" "$REP"
leak="$(grep -rlF -e "$PW_SIM" -e "$PW_SIM_B64" "$D/reports" 2>/dev/null)"
[ -z "$leak" ] && ok "Passwort weder klar noch Base64 in Report/Logs (auch Trace)" || bad "Passwort in: $leak"
has   "Geheimnis-Pruefung: nichts geloescht" "OK - keine" "$LOGS/PRUEFUNG-GEHEIMNISSE.txt"
[ -s "$LOGS/skripte/late.trace.log" ] && ok "Trace-Log bleibt erhalten" || bad "Trace-Log fehlt"

PW2_SIM='Lager-Geheim#77'
PW2_SIM_B64="$(printf '%s' "$PW2_SIM" | base64 | tr -d '\n')"
sim "Mehrere RDP-Verbindungen (3, Verbindung 2 automatisch)" false none 0 SIM_LOGIN=fixed SIM_RDPUSER=max SIM_RDPPW2="$PW2_SIM" SIM_MULTI="TC_RDP_NAME='Buero'
TC_RDP_COUNT='3'
TC_RDP2_NAME='Lager Halle 3'
TC_RDP2_SERVER='192.0.2.20:3390'
TC_RDP2_DOMAIN='LAGER'
TC_RDP2_LOGIN='auto'
TC_RDP2_USER='LAGER\\max2'
TC_RDP2_CERT_IGNORE='true'
TC_RDP3_NAME=''
TC_RDP3_SERVER='192.0.2.30'
TC_RDP3_DOMAIN=''
TC_RDP3_LOGIN='remember'
TC_RDP3_USER=''
TC_RDP3_CERT_IGNORE='false'"
sim_ok
TCC="$T/etc/thinclient/thinclient.conf"
tcval() { ( set +u; . "$TCC"; eval "printf '%s' \"\${$1:-}\"" ); }
check "Ziel: Anzahl 3"                   3 "$(tcval TC_RDP_COUNT)"
check "Ziel: Name 1"                     Buero "$(tcval TC_RDP_NAME)"
check "Ziel: Name 2 mit Leerzeichen"     'Lager Halle 3' "$(tcval TC_RDP2_NAME)"
check "Ziel: Server 2 mit Port"          192.0.2.20:3390 "$(tcval TC_RDP2_SERVER)"
check "Ziel: Benutzer 2 mit Backslash"   'LAGER\max2' "$(tcval TC_RDP2_USER)"
check "Ziel: Zertifikat 2 ignore"        true "$(tcval TC_RDP2_CERT_IGNORE)"
check "Ziel: Server 3"                   192.0.2.30 "$(tcval TC_RDP3_SERVER)"
check "Ziel: Anmeldung 3"                remember "$(tcval TC_RDP3_LOGIN)"
has   "Passwortdatei 2 im Ziel"          "$PW2_SIM_B64" "$T/etc/thinclient/rdp-autologin-2"
has   "Passwortdatei 2: root:user"       "chown root:user /etc/thinclient/rdp-autologin-2" "$CALLS"
missing "Verbindung 1 (fixed): keine Passwortdatei" "$T/etc/thinclient/rdp-autologin"
hasnt "Passwort 2 nicht in thinclient.conf" "$PW2_SIM" "$TCC"
has   "Report: Anzahl"                   "RDP-Verbindungen  : 3 (Auswahlliste" "$REP"
has   "Report: Verbindung 2"             "2 Lager Halle 3: 192.0.2.20:3390 (Domaene: LAGER) - Anmeldung AUTOMATISCH als LAGER\\max2 (Passwort gespeichert!), Zertifikat NICHT geprueft" "$REP"
has   "Report: Verbindung 3 Standardname" "3 Verbindung 3: 192.0.2.30" "$REP"
leak="$(grep -rlF -e "$PW2_SIM" -e "$PW2_SIM_B64" "$D/reports" 2>/dev/null)"
[ -z "$leak" ] && ok "Passwort 2 weder klar noch Base64 in Report/Logs" || bad "Passwort 2 in: $leak"

sim "Mehrere RDP-Verbindungen: Anzahl ungueltig" false none 0 SIM_MULTI="TC_RDP_COUNT='12'"
sim_ok
check "ungueltige Anzahl -> 1"           1 "$(TCC="$T/etc/thinclient/thinclient.conf"; ( . "$TCC"; echo "$TC_RDP_COUNT" ))"
has   "Warnung im Report"                "TC_RDP_COUNT ungueltig" "$REP"
hasnt "eine Verbindung: keine Report-Zeile" "RDP-Verbindungen" "$REP"

sim "RDP-Anmeldung: automatisch, Passwort fehlt" false none 0 SIM_LOGIN=auto SIM_RDPUSER=max
sim_ok
missing "keine Passwortdatei"            "$T/etc/thinclient/rdp-autologin"
has   "Warnung im Report"                "Passwort fehlt auf dem Stick" "$REP"

sim "Nur-Lesen-Modus ein" false none 0 SIM_RO=true
sim_ok
has   "eingeschaltet"                    "/usr/local/sbin/thinclient-readonly on" "$CALLS"
has   "Report: EIN"                      "Nur-Lesen-Modus   : EIN" "$REP"
has   "status: ERFOLGREICH (ohne Warnung)" "ERFOLGREICH (" "$STATUS"
order_ok

sim "Nur-Lesen-Modus scheitert" false none 0 SIM_RO=true SIM_RO_FAIL=1
sim_ok
has   "Report: AUS mit Grund"            "Nur-Lesen-Modus   : AUS - Einschalten fehlgeschlagen" "$REP"
has   "status: MIT WARNUNGEN"            "ERFOLGREICH MIT WARNUNGEN" "$STATUS"
order_ok

sim "Nur-Lesen-Modus, aber Cisco-Fehler" true both 1 SIM_RO=true
sim_ok
hasnt "nicht eingeschaltet"              "thinclient-readonly on" "$CALLS"
has   "Report: AUS wegen Cisco"          "Nur-Lesen-Modus   : AUS - wegen Cisco-Fehler" "$REP"

# ============================ Bootmodus ======================================
sim "Bootmodus UEFI mit Secure Boot (Standard)" false none 0
sim_ok
has   "Report: Bootmodus"                "Bootmodus         : UEFI (Secure Boot an)" "$REP"
has   "Log: UEFI-Bootloader geprueft"    "Bootloader: GRUB fuer UEFI ist installiert" "$LOG"
has   "logs/system/bootmodus.txt"        "Bootmodus: UEFI (Secure Boot an)" "$LOGS/system/bootmodus.txt"
has   "status: ERFOLGREICH (ohne Warnung)" "ERFOLGREICH (" "$STATUS"

sim "Bootmodus UEFI ohne Secure Boot" false none 0 SIM_BOOT=uefi
sim_ok
has   "Report: Secure Boot aus"          "Bootmodus         : UEFI (Secure Boot aus)" "$REP"

sim "Bootmodus Legacy-BIOS, Nur-Lesen-Modus und Terminal-Sperre" false none 0 SIM_BOOT=bios SIM_RO=true
sim_ok
has   "Report: Legacy-BIOS"              "Bootmodus         : Legacy-BIOS" "$REP"
has   "Log: grub-pc geprueft"            "Bootloader: grub-pc (Legacy-BIOS) ist installiert" "$LOG"
has   "BIOS: Terminal gesperrt"          "/usr/local/sbin/thinclient-terminal lock" "$CALLS"
has   "BIOS: Nur-Lesen eingeschaltet"    "/usr/local/sbin/thinclient-readonly on" "$CALLS"
has   "Report: Nur-Lesen EIN"            "Nur-Lesen-Modus   : EIN" "$REP"
missing "BIOS: kein efibootmgr-Log"      "$LOGS/system/efibootmgr.txt"
has   "status: ERFOLGREICH (ohne Warnung)" "ERFOLGREICH (" "$STATUS"
order_ok

sim "Legacy-BIOS, aber grub-pc fehlt im Ziel" false none 0 SIM_BOOT=bios SIM_BOOTLOADER=missing
sim_ok
has   "Warnung im Report"                "BOOTLOADER: grub-pc fehlt" "$REP"
has   "status: MIT WARNUNGEN"            "ERFOLGREICH MIT WARNUNGEN" "$STATUS"

sim "UEFI, aber GRUB fehlt im Ziel" false none 0 SIM_BOOTLOADER=missing
sim_ok
has   "Warnung im Report"                "BOOTLOADER: GRUB fuer UEFI fehlt" "$REP"

# ============================ Benutzer / tcsetup =============================
sim "tcsetup erscheint erst bei der 3. Pruefung" false none 0 SIM_TCSETUP=later
sim_ok
has   "Log: gewartet"                    "warte 0 s (Versuch 2/4)" "$LOG"
has   "umbenannt statt Fallback"         "usermod -l admin -d /home/admin -m tcsetup" "$CALLS"
hasnt "kein Fallback-useradd admin"      "useradd -m -s /bin/bash -c Administrator admin" "$CALLS"
users_ok

sim "tcsetup fehlt ganz -> Fallback admin" false none 0 SIM_TCSETUP=never
sim_ok
has   "Log: alle Versuche"               "Versuch 3/4" "$LOG"
has   "Fallback: admin direkt angelegt"  "useradd -m -s /bin/bash -c Administrator admin" "$CALLS"
has   "Fallback als Warnung im Report"   "tcsetup fehlte im Zielsystem" "$REP"
users_ok
order_ok

sim "tcsetup schon umbenannt" false none 0 SIM_TCSETUP=renamed
sim_ok
has   "Log: bereits umbenannt"           "bereits in admin umbenannt" "$LOG"
hasnt "kein usermod -l"                  "usermod -l" "$CALLS"
users_ok

sim "tcsetup UND admin vorhanden" false none 0 SIM_TCSETUP=both
sim_abort "Benutzer tcsetup UND admin existieren"

sim "Umbenennen laesst tcsetup uebrig" false none 0 SIM_RENAME_BROKEN=1
sim_abort "Endkontrolle: Benutzer tcsetup existiert noch"

sim "admin-Hash falsch" false none 0 SIM_HASH_BROKEN=1
sim_abort "Endkontrolle: Passwort-Hash von admin stimmt nicht"

sim "admin ohne sudo" false none 0 SIM_NOSUDO=1
sim_abort "Endkontrolle: admin ist nicht in der Gruppe sudo"

sim "Sprache nicht gesetzt" false none 0 SIM_LOCALE_BROKEN=1
sim_abort "Sprache de_DE.UTF-8 nicht in /etc/default/locale eingetragen"

# ============================ LightDM-Kontrolle ==============================
sim "LightDM: autologin-user wird ueberschrieben" false none 0 SIM_LDM=override
sim_abort "LightDM: autologin-user=user wird von einer anderen Datei ueberschrieben (siehe late.log)."
sim "LightDM: --show-config nicht nutzbar" false none 0 SIM_LDM=fail
sim_ok
has   "Warnung: nicht geprueft"          "LightDM-Konfiguration konnte nicht geprueft werden" "$REP"
sim "LightDM: keine Xfce-Sitzung" false none 0 SIM_NOSESSION=1
sim_abort "Keine Xfce-X11-Sitzung in /usr/share/xsessions - automatische Anmeldung unmoeglich."
sim "LightDM: normal" false none 0
sim_ok
exists "thinclient-persist im Ziel"      "$T/usr/local/sbin/thinclient-persist"
has   "sudo nur dieses Programm ohne Argumente" 'user ALL=(root) NOPASSWD: /usr/local/sbin/thinclient-persist ""' "$T/etc/sudoers.d/thinclient-persist"
has   "sudoers-Datei geprueft"           "visudo -cf /etc/sudoers.d/thinclient-persist" "$CALLS"
has   "Log: Kontrolle ok"                "LightDM-Kontrolle ok: autologin-user=user, autologin-session=xubuntu" "$LOG"

# ================================== SSH ======================================
sim "sshd -t schlaegt fehl" false none 0 SIM_SSHD_FAIL=1
sim_abort "SSH-Konfiguration fehlerhaft (sshd -t, Code 255): /etc/ssh/sshd_config.d/00-thinclient.conf line 3: Bad configuration option: Foo"
has   "sshd-Ausgabe im Log"              "Bad configuration option" "$LOG"
missing "kein Schluessel erzeugt"        "$D/reports/tc-test/admin_ed25519"

sim "authorized_keys falsche Rechte" false none 0 "SIM_AK_STAT=admin 644"
sim_abort "SSH: /home/admin/.ssh/authorized_keys hat falschen Besitzer/Rechte ('admin 644', erwartet 'admin 600')"

sim "authorized_keys falscher Besitzer" false none 0 "SIM_AK_STAT=root 600"
sim_abort "SSH: /home/admin/.ssh/authorized_keys hat falschen Besitzer/Rechte ('root 600', erwartet 'admin 600')"

sim ".ssh falsche Rechte" false none 0 "SIM_SSHDIR_STAT=admin 755"
sim_abort "SSH: /home/admin/.ssh hat falschen Besitzer/Rechte ('admin 755', erwartet 'admin 700')"

# ================================ Stick ======================================
sim "known_hosts fehlt auf dem Stick" false none 0 SIM_LOSE=known_hosts
sim_ok
has   "status.txt: unvollstaendig"       "INSTALLIERT, ABER DATEIEN AUF DEM STICK UNVOLLSTAENDIG" "$STATUS"
has   "status.txt: welche Datei"         "Stick-Pruefung: FEHLER - known_hosts: FEHLT" "$STATUS"
has   "Log: Fehler Stick-Pruefung"       "FEHLER: Stick-Pruefung fehlgeschlagen: known_hosts: FEHLT" "$LOG"
has   "Bildschirm: Warnung"              "Report evtl. unvollständig, Stick prüfen" "$W/tty"
has   "Bildschirm: welche Datei"         "known_hosts: FEHLT" "$W/tty"
[ "$(tail -n1 "$EV")" = POWEROFF ] && ok "trotzdem ausgeschaltet" || bad "nicht ausgeschaltet"

sim "Schluessel auf dem Stick beschaedigt" false none 0 SIM_CORRUPT=1
sim_ok
has   "status.txt: Pruefsumme falsch"    "admin_ed25519: PRUEFSUMME FALSCH" "$STATUS"
has   "Bildschirm: Warnung"              "Report evtl. unvollständig, Stick prüfen" "$W/tty"

sim "Aushaengen klappt erst beim 3. Versuch" false none 0 SIM_UMOUNT_FAIL=2
sim_ok
has   "Log: Wiederholung"                "Aushaengen fehlgeschlagen (Versuch 2/3)" "$R/install-final.log"
hasnt "kein lazy unmount"                "UMOUNT_LAZY" "$EV"
order_ok
hasnt "keine Warnung"                    "ACHTUNG" "$W/tty"

sim "Aushaengen scheitert immer -> lazy" false none 0 SIM_UMOUNT_FAIL=always
sim_ok
has   "lazy unmount als Notloesung"      "UMOUNT_LAZY" "$EV"
[ "$(grep -c UMOUNT_FAIL "$EV")" = 3 ] && ok "vorher 3 normale Versuche" || bad "Versuche: $(grep -c UMOUNT_FAIL "$EV")"
has   "Bildschirm: Warnung lazy"         "Stick nur notfalls ausgehaengt (lazy). Report evtl. unvollständig, Stick prüfen!" "$W/tty"
has   "Anzeige: nicht sauber"            "Stick NICHT sauber ausgehaengt" "$W/tty"
[ "$(tail -n1 "$EV")" = POWEROFF ] && ok "trotzdem ausgeschaltet" || bad "nicht ausgeschaltet"

sim "Schluessel-Inhalt in einem Installer-Log" false none 0 SIM_LEAK_KEY=1
sim_ok
[ ! -e "$LOGS/installer/leck.log" ] && ok "Datei mit Schluessel-Inhalt entfernt" || bad "leck.log auf dem Stick"
has   "Pruefung nennt die Datei"         "installer/leck.log" "$LOGS/PRUEFUNG-GEHEIMNISSE.txt"
no_secrets

echo
[ "$FAIL" = 0 ] && echo "Alle Tests bestanden" || echo "TESTS FEHLGESCHLAGEN"
exit "$FAIL"
