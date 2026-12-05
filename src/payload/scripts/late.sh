#!/bin/bash
# =============================================================================
#  late.sh - laeuft als Subiquity "late-command" im Live-System (root).
#  Das installierte System ist unter /target eingehaengt; Befehle darin per in_target.
#
#  Aufgaben: Benutzer, SSH, Cisco Secure Client (optional), Kiosk, Xfce/Energie, Netzwerk,
#            Report + connect.cmd auf den Stick, Stick aushaengen, Report 10 min anzeigen,
#            AUSSCHALTEN (poweroff, nicht Neustart).
#  Kritische Schritte brechen mit Fehler ab (-> error.sh). Optionale Schritte nur Warnung.
# =============================================================================
set -uo pipefail
. "$(dirname "$0")/common.sh"
state_load
conf_load
require_data_partition

SCRIPTS="$TC_DATA/payload/scripts"
KIOSK_SRC="$TC_DATA/payload/kiosk"
T="${TC_TARGET:-/target}"          # TC_TARGET nur fuer Tests (curtin arbeitet immer mit /target)
WARNINGS=()
warn() { log "WARNUNG: $*"; WARNINGS+=("$*"); }
FINAL_SECONDS="${TC_FINAL_SECONDS:-600}"     # Report-Anzeige am Ende: 10 Minuten

# Cisco optional: Entscheidung VOR allen Schritten treffen (siehe cisco_plan in common.sh)
cisco_plan "$TC_DATA/payload/cisco"
log "Cisco: TC_CISCO_ENABLED=${TC_CISCO_ENABLED:-false} -> $CISCO_ACTION ${CISCO_REASON}"

log "===== late.sh gestartet (Host $TC_HOSTNAME) ====="
[ -d "$T/etc" ] || die "Zielsystem ist nicht unter $T eingehaengt."

# Datei im Zielsystem mit Inhalt (stdin) anlegen: write_file <pfad> <modus>
write_file() {
    install -D -m "$2" /dev/null "$T$1"
    cat > "$T$1"
}

# =============================================================================
# 1. Benutzer
# =============================================================================
log "--- Benutzer ---"
# 1a. tcsetup -> admin (admin ist in Subiquity reserviert, siehe docs/RECHERCHE.md)
if in_target id tcsetup >/dev/null 2>&1; then
    in_target id admin >/dev/null 2>&1 && die "Benutzer admin existiert bereits im Zielsystem."
    run in_target usermod -l admin -d /home/admin -m tcsetup
    if in_target getent group admin >/dev/null 2>&1; then
        warn "Gruppe admin existiert bereits; Primaergruppe bleibt tcsetup"
    else
        run in_target groupmod -n admin tcsetup
    fi
    for f in /etc/subuid /etc/subgid; do
        [ -f "$T$f" ] && sed -i 's/^tcsetup:/admin:/' "$T$f"
    done
    if [ -f "$T/var/lib/AccountsService/users/tcsetup" ]; then
        mv "$T/var/lib/AccountsService/users/tcsetup" "$T/var/lib/AccountsService/users/admin"
    fi
fi
# Absicherung: Aeltere Subiquity-Versionen legten den identity-Benutzer erst beim ersten Start per
# cloud-init an. Fehlt er hier, wird admin direkt angelegt (Hash aus thinclient.conf).
if ! in_target id admin >/dev/null 2>&1; then
    warn "identity-Benutzer tcsetup fehlte im Zielsystem - admin wird direkt angelegt"
    run in_target useradd -m -s /bin/bash -c "Administrator" admin
    log "+ usermod -p <hash> admin"
    in_target usermod -p "$TC_ADMIN_HASH" admin >> "$TC_LOG" 2>&1 || die "Passwort fuer admin konnte nicht gesetzt werden."
fi
in_target id admin >/dev/null 2>&1 || die "Benutzer admin fehlt."
run in_target usermod -aG sudo admin
for g in adm lpadmin; do in_target getent group "$g" >/dev/null 2>&1 && in_target usermod -aG "$g" admin; done
# cloud-init wird nicht gebraucht (alles ist eingerichtet). Abschalten verhindert, dass ein im
# Seed noch genannter Benutzer "tcsetup" beim ersten Start erneut angelegt wird und Host-Keys
# neu erzeugt werden.
if [ -d "$T/etc/cloud" ]; then
    touch "$T/etc/cloud/cloud-init.disabled"
    log "cloud-init im Zielsystem deaktiviert"
fi
log "admin: $(in_target id admin 2>&1)"

# 1b. user (ohne Adminrechte), Passwort nur als SHA-512-crypt-Hash
if ! in_target id user >/dev/null 2>&1; then
    GROUPS_OK=""
    for g in audio video plugdev netdev; do
        in_target getent group "$g" >/dev/null 2>&1 && GROUPS_OK="${GROUPS_OK:+$GROUPS_OK,}$g"
    done
    run in_target useradd -m -s /bin/bash -c "Thin Client" ${GROUPS_OK:+-G "$GROUPS_OK"} user
fi
# Hash nicht ins Log schreiben (daher kein "run")
log "+ usermod -p <hash> user"
in_target usermod -p "$TC_USER_HASH" user >> "$TC_LOG" 2>&1 || die "Passwort fuer user konnte nicht gesetzt werden."
for g in sudo adm lpadmin; do   # sicherstellen: keine Adminrechte
    in_target gpasswd -d user "$g" >/dev/null 2>&1 || true
done
log "user: $(in_target id user 2>&1)"

# =============================================================================
# 2. SSH (nur Schluessel, kein root)
# =============================================================================
log "--- SSH ---"
if [ ! -x "$T/usr/sbin/sshd" ]; then
    warn "openssh-server fehlte - wird nachinstalliert"
    run in_target env DEBIAN_FRONTEND=noninteractive apt-get install -y openssh-server
fi
write_file /etc/ssh/sshd_config.d/00-thinclient.conf 0644 <<'EOF'
# xubuntu-thinclient-builder: nur Schluessel-Login, kein root.
# Dateiname "00-..." weil in sshd der ERSTE gefundene Wert gilt.
PasswordAuthentication no
KbdInteractiveAuthentication no
PermitRootLogin no
PubkeyAuthentication yes
AllowUsers admin
EOF
# cloud-init (falls vorhanden) darf die Host-Keys beim ersten Start NICHT neu erzeugen,
# sonst stimmt der Fingerprint im Report nicht mehr.
if [ -d "$T/etc/cloud" ]; then
    write_file /etc/cloud/cloud.cfg.d/99-thinclient.cfg 0644 <<'EOF'
ssh_deletekeys: false
ssh_pwauth: false
disable_root: true
EOF
fi
run in_target ssh-keygen -A
install -d -m 0755 "$T/run/sshd"           # sshd -t braucht das Privilege-Separation-Verzeichnis
try in_target /usr/sbin/sshd -t || warn "sshd -t meldet einen Konfigurationsfehler (siehe install.log)"

# Pro Geraet neues ed25519-Schluesselpaar fuer admin. Privater Schluessel -> Stick.
rm -f "$T/root/tc_admin_ed25519" "$T/root/tc_admin_ed25519.pub"
run in_target ssh-keygen -q -t ed25519 -N "" -C "admin@$TC_HOSTNAME" -f /root/tc_admin_ed25519
ADMIN_KEY_FP="$(in_target ssh-keygen -lf /root/tc_admin_ed25519.pub 2>/dev/null)"
cp "$T/root/tc_admin_ed25519"     "$TC_REPORT_DIR/admin_ed25519"     || die "Privater Schluessel konnte nicht auf den Stick kopiert werden."
cp "$T/root/tc_admin_ed25519.pub" "$TC_REPORT_DIR/admin_ed25519.pub" || die "Oeffentlicher Schluessel konnte nicht kopiert werden."
install -d -m 0700 "$T/home/admin/.ssh"
cat "$T/root/tc_admin_ed25519.pub" > "$T/home/admin/.ssh/authorized_keys"
chmod 0600 "$T/home/admin/.ssh/authorized_keys"
run in_target chown -R admin:admin /home/admin/.ssh
shred -u "$T/root/tc_admin_ed25519" 2>/dev/null || rm -f "$T/root/tc_admin_ed25519"
rm -f "$T/root/tc_admin_ed25519.pub"
sync
log "Admin-Schluessel: $ADMIN_KEY_FP"

# =============================================================================
# 3. Automatische Sicherheitsupdates
# =============================================================================
log "--- unattended-upgrades ---"
[ -e "$T/usr/bin/unattended-upgrade" ] || warn "unattended-upgrades ist nicht installiert"
write_file /etc/apt/apt.conf.d/20auto-upgrades 0644 <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF

# =============================================================================
# 4. Kiosk-Dateien, Konfiguration, Autostart
# =============================================================================
log "--- Kiosk ---"
install -d -m 0755 "$T/usr/local/lib/thinclient" "$T/etc/thinclient" "$T/var/lib/thinclient"
for f in "$KIOSK_SRC"/*; do
    install -m 0755 "$f" "$T/usr/local/lib/thinclient/$(basename "$f")"
done
# Nur nicht-geheime Werte ins Zielsystem (keine Passwort-Hashes).
# TC_CISCO_ENABLED steuert den Kiosk: true = erst VPN, dann RDP; false = direkt RDP.
if [ "$CISCO_ACTION" = "skip" ]; then KIOSK_CISCO=false; KIOSK_VPN=""; else KIOSK_CISCO=true; KIOSK_VPN="${TC_VPN_ADDRESS:-}"; fi
{
    echo "# xubuntu-thinclient-builder - erzeugt $(date '+%Y-%m-%d %H:%M:%S')"
    printf 'TC_CISCO_ENABLED=%q\n' "$KIOSK_CISCO"
    printf 'TC_VPN_ADDRESS=%q\n' "$KIOSK_VPN"
    printf 'TC_RDP_SERVER=%q\n'  "$TC_RDP_SERVER"
    printf 'TC_RDP_DOMAIN=%q\n'  "$TC_RDP_DOMAIN"
    printf 'TC_RDP_CLIENT=%q\n'  "$TC_RDP_CLIENT"
} | write_file /etc/thinclient/thinclient.conf 0644

write_file /etc/xdg/autostart/thinclient-kiosk.desktop 0644 <<'EOF'
[Desktop Entry]
Type=Application
Name=Thin Client Kiosk
Comment=Verbindung zum Firmen-PC automatisch starten (nur Benutzer "user")
Exec=/usr/local/lib/thinclient/kiosk.sh --loop
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF
write_file /etc/xdg/autostart/thinclient-displays.desktop 0644 <<'EOF'
[Desktop Entry]
Type=Application
Name=Thin Client Monitore
Comment=Alle Monitore erweitert nebeneinander
Exec=/usr/local/lib/thinclient/displays.sh 2
X-GNOME-Autostart-enabled=true
NoDisplay=true
EOF

# =============================================================================
# 5. LightDM-Autologin fuer "user"
# =============================================================================
log "--- LightDM ---"
SESSION=""
for s in xubuntu xfce; do
    [ -f "$T/usr/share/xsessions/$s.desktop" ] && { SESSION="$s"; break; }
done
[ -n "$SESSION" ] || { SESSION=xubuntu; warn "Keine Xfce-X11-Sitzung in /usr/share/xsessions gefunden"; }
[ -d "$T/etc/lightdm" ] || warn "LightDM-Verzeichnis fehlt - Autologin evtl. wirkungslos"
write_file /etc/lightdm/lightdm.conf.d/50-thinclient.conf 0644 <<EOF
# xubuntu-thinclient-builder: automatische Anmeldung, kein Bildschirm-Abschalten im X-Server
[Seat:*]
autologin-user=user
autologin-user-timeout=0
autologin-session=$SESSION
user-session=$SESSION
xserver-command=X -s 0 -dpms
EOF

# =============================================================================
# 6. Bildschirmschoner, Sperre, Energiesparen AUS
# =============================================================================
log "--- Energie/Sperre ---"
XFCONF_SRC="$TC_DATA/payload/xfconf"
AUTOSTART_HIDE="light-locker.desktop xfce4-screensaver.desktop xscreensaver.desktop"
for home in /etc/skel /home/user /home/admin; do
    dst="$T$home/.config/xfce4/xfconf/xfce-perchannel-xml"
    install -d "$dst"
    cp "$XFCONF_SRC"/*.xml "$dst/"
    install -d "$T$home/.config/autostart"
    for a in $AUTOSTART_HIDE; do
        printf '[Desktop Entry]\nType=Application\nName=%s\nHidden=true\n' "$a" > "$T$home/.config/autostart/$a"
    done
done
run in_target chown -R user:user /home/user/.config
run in_target chown -R admin:admin /home/admin/.config
try in_target systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target
install -d "$T/etc/systemd/logind.conf.d"
write_file /etc/systemd/logind.conf.d/50-thinclient.conf 0644 <<'EOF'
[Login]
IdleAction=ignore
HandleSuspendKey=ignore
HandleHibernateKey=ignore
HandleLidSwitch=ignore
EOF

# =============================================================================
# 7. Netzwerk: DHCP ueber LAN mit NetworkManager (Desktop-Standard)
# =============================================================================
log "--- Netzwerk ---"
install -d "$T/var/lib/thinclient/netplan-backup"
for f in "$T"/etc/netplan/*.yaml; do
    [ -e "$f" ] || continue
    case "$(basename "$f")" in 01-network-manager-all.yaml) continue ;; esac
    log "netplan: verschiebe $(basename "$f") nach /var/lib/thinclient/netplan-backup"
    mv "$f" "$T/var/lib/thinclient/netplan-backup/"
done
write_file /etc/netplan/01-network-manager-all.yaml 0600 <<'EOF'
# Alle Netzwerkgeraete von NetworkManager verwalten lassen (LAN: DHCP automatisch)
network:
  version: 2
  renderer: NetworkManager
EOF

# =============================================================================
# 8. Cisco Secure Client (optional)
# =============================================================================
log "--- Cisco Secure Client ---"
CISCO_STATUS=skip; CISCO_ERR=""; CISCO_VERSION=""
case "$CISCO_ACTION" in
skip)
    log "Cisco nicht gewaehlt - keine Installation, kein Dienst, keine Cisco-Einstellungen"
    ;;
missing)
    # Gewuenscht, aber Dateien fehlen: deutlich melden, Installation laeuft weiter
    CISCO_STATUS=error; CISCO_ERR="$CISCO_REASON"
    warn "CISCO GEWAEHLT, ABER NICHT INSTALLIERT: $CISCO_REASON"
    ;;
install)
    CISCO_DIR=/var/lib/thinclient/cisco
    install -d -m 0700 "$T$CISCO_DIR"
    install -m 0755 "$SCRIPTS/install-cisco.sh" "$T/usr/local/lib/thinclient/install-cisco.sh"
    if ! cp "$TC_DATA/payload/cisco/$TC_CISCO_FILE" "$TC_DATA/payload/cisco/$TC_CISCO_PROFILE" "$T$CISCO_DIR/"; then
        CISCO_STATUS=error; CISCO_ERR="Paket/Profil konnten nicht vom Stick kopiert werden"
        warn "Cisco: $CISCO_ERR"
    elif in_target /usr/local/lib/thinclient/install-cisco.sh "$CISCO_DIR/$TC_CISCO_FILE" "$CISCO_DIR/$TC_CISCO_PROFILE" >> "$TC_LOG" 2>&1; then
        CISCO_STATUS=installed
        CISCO_VERSION="$(cat "$T/var/lib/thinclient/cisco-version" 2>/dev/null || echo unbekannt)"
        log "Cisco Secure Client installiert: $CISCO_VERSION"
    else
        CISCO_STATUS=error; CISCO_ERR="Installation fehlgeschlagen - wird beim ersten Start wiederholt, siehe install.log"
        warn "Cisco: $CISCO_ERR"
    fi
    if [ "$CISCO_STATUS" != "installed" ] && [ -f "$T$CISCO_DIR/$TC_CISCO_FILE" ]; then
        # Wiederholungsdienst nur, wenn Paket und Profil im Zielsystem liegen.
        # Tut nichts mehr, sobald Cisco installiert ist (ConditionPathExists).
        write_file /etc/systemd/system/thinclient-cisco-retry.service 0644 <<EOT
[Unit]
Description=Thin Client: Cisco Secure Client nachinstallieren (falls bei Installation fehlgeschlagen)
ConditionPathExists=!/var/lib/thinclient/cisco-installed
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/lib/thinclient/install-cisco.sh $CISCO_DIR/$TC_CISCO_FILE $CISCO_DIR/$TC_CISCO_PROFILE
ExecStartPost=-/bin/systemctl start vpnagentd.service

[Install]
WantedBy=multi-user.target
EOT
        try in_target systemctl enable thinclient-cisco-retry.service
    fi
    ;;
esac
# =============================================================================
# 9. Marker (fuer den GRUB-Schutz gegen Endlos-Neuinstallation)
# =============================================================================
printf 'hostname=%s\ninstalled=%s\nbuild=%s\n' "$TC_HOSTNAME" "$(date -Iseconds)" "${TC_BUILD_ID:-?}" \
    | write_file /etc/thinclient-builder.installed 0644

# =============================================================================
# 10. Report, known_hosts, connect.cmd
# =============================================================================
log "--- Report ---"
dmi() { cat "/sys/class/dmi/id/$1" 2>/dev/null | trim || true; }
IP="$(ip -4 -o addr show dev "${TC_NIC:-none}" 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n1)"
[ -n "$IP" ] || IP="$(ip -4 -o route get 1.1.1.1 2>/dev/null | sed -n 's/.* src \([0-9.]*\).*/\1/p')"
[ -n "$IP" ] || { IP="unbekannt"; warn "Keine IP-Adresse ermittelt"; }
CPU="$(grep -m1 '^model name' /proc/cpuinfo | cut -d: -f2- | trim) ($(nproc) Threads)"
RAM_KB="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)"
OS="$(. "$T/etc/os-release" && echo "$PRETTY_NAME")"
KERNEL="$(ls "$T"/boot/vmlinuz-* 2>/dev/null | sort -V | tail -n1 | sed 's#.*/vmlinuz-##')"
HOSTKEY_FPS=()
for k in ed25519 ecdsa rsa; do
    [ -f "$T/etc/ssh/ssh_host_${k}_key.pub" ] && \
        HOSTKEY_FPS+=("$(in_target ssh-keygen -lf "/etc/ssh/ssh_host_${k}_key.pub" 2>/dev/null)")
done
[ "${#HOSTKEY_FPS[@]}" -gt 0 ] || { HOSTKEY_FPS=("unbekannt"); warn "Keine SSH-Host-Keys gefunden"; }

REPORT="$TC_REPORT_DIR/report.txt"
{
echo "=================== THIN-CLIENT-INSTALLATIONSREPORT ==================="
echo "Datum             : $(date '+%Y-%m-%d %H:%M:%S %Z')"
echo "Hostname          : $TC_HOSTNAME"
echo "IP-Adresse (LAN)  : $IP   (per DHCP - kann sich aendern)"
echo "MAC-Adresse       : ${TC_MAC:-unbekannt} (${TC_NIC:-?})"
echo "Hersteller        : $(dmi sys_vendor)"
echo "Modell            : $(dmi product_name) $(dmi product_version)"
echo "Seriennummer      : $(dmi product_serial)"
echo "CPU               : $CPU"
echo "RAM               : $(( RAM_KB / 1024 )) MiB"
echo "Platte            : $TC_DISK ${TC_DISK_MODEL} ($(( TC_DISK_SIZE / 1000000000 )) GB)"
echo "Betriebssystem    : $OS (Kernel ${KERNEL:-?})"
echo "Benutzer          : admin (sudo, SSH nur mit Schluessel), user (Autologin, ohne Adminrechte)"
echo "SSH-Host-Key      : ${HOSTKEY_FPS[0]}"
for fp in "${HOSTKEY_FPS[@]:1}"; do echo "                    $fp"; done
echo "Admin-Schluessel  : $ADMIN_KEY_FP"
cisco_report_lines "$CISCO_STATUS" "$CISCO_ERR" "$CISCO_VERSION"
echo "RDP-Server        : $TC_RDP_SERVER (Domaene: ${TC_RDP_DOMAIN:-keine}, Client: $TC_RDP_CLIENT)"
echo "Stick-Build       : ${TC_BUILD_ID:-?} vom ${TC_BUILD_DATE:-?}"
if [ "${#WARNINGS[@]}" -gt 0 ]; then
    echo "WARNUNGEN         :"
    for w in "${WARNINGS[@]}"; do echo "  - $w"; done
fi
echo "======================================================================="
echo "SSH: connect.cmd im selben Ordner per Doppelklick (Windows)."
} > "$REPORT"
sed -i 's/$/\r/' "$REPORT"      # CRLF, damit Windows-Editor es sauber anzeigt

# known_hosts mit dem ECHTEN Host-Key (IP und Hostname) -> erster Login ist bereits verifiziert
KH="$TC_REPORT_DIR/known_hosts"
: > "$KH"
for k in ed25519 ecdsa rsa; do
    pub="$T/etc/ssh/ssh_host_${k}_key.pub"
    [ -f "$pub" ] || continue
    keydata="$(awk '{print $1" "$2}' "$pub")"
    [ "$IP" != "unbekannt" ] && echo "$IP $keydata" >> "$KH"
    echo "$TC_HOSTNAME $keydata" >> "$KH"
done

# connect.cmd: Schluessel nach %TEMP% kopieren, Rechte per icacls auf aktuellen Benutzer
# beschraenken (Windows-OpenSSH lehnt sonst ab), verbinden, Kopie wieder loeschen.
CMD="$TC_REPORT_DIR/connect.cmd"
cat > "$CMD" <<EOF
@echo off
setlocal
rem ==== xubuntu-thinclient-builder: SSH-Verbindung zu $TC_HOSTNAME als admin ====
rem Laeuft per Doppelklick direkt vom Stick. Benoetigt Windows-OpenSSH (Bordmittel).
set "TC_IP=$IP"
set "TC_HOST=$TC_HOSTNAME"
set "SRC=%~dp0"
set "KEY=%TEMP%\\tc_%TC_HOST%_ed25519"
set "KH=%TEMP%\\tc_%TC_HOST%_known_hosts"
where ssh >nul 2>&1 || (echo FEHLER: OpenSSH-Client fehlt. Windows-Einstellungen ^> Optionale Features ^> OpenSSH-Client. & pause & exit /b 1)
rem Reste eines frueheren Laufs entfernen (schreibgeschuetzte Kopie)
if exist "%KEY%" (icacls "%KEY%" /grant:r "%USERNAME%:F" >nul 2>&1 & del /f /q "%KEY%" >nul 2>&1)
copy /y "%SRC%admin_ed25519" "%KEY%" >nul || (echo FEHLER: Schluessel nicht gefunden: "%SRC%admin_ed25519" & pause & exit /b 1)
copy /y "%SRC%known_hosts" "%KH%" >nul 2>&1
icacls "%KEY%" /inheritance:r >nul
icacls "%KEY%" /grant:r "%USERDOMAIN%\\%USERNAME%:R" >nul || icacls "%KEY%" /grant:r "%USERNAME%:R" >nul
if "%TC_IP%"=="unbekannt" set "TC_IP=%TC_HOST%"
echo Verbinde mit admin@%TC_IP% ...
ssh -i "%KEY%" -o StrictHostKeyChecking=accept-new -o "UserKnownHostsFile=\\"%KH%\\"" -o IdentitiesOnly=yes admin@%TC_IP%
set "RC=%ERRORLEVEL%"
del /f /q "%KEY%" >nul 2>&1
if not "%RC%"=="0" (echo. & echo SSH beendet mit Code %RC%. IP geaendert? Dann TC_IP oben in dieser Datei anpassen. & pause)
endlocal
EOF
sed -i 's/$/\r/' "$CMD"

# Installer-Logs (ohne Geheimnisse) zur Diagnose sichern
install -d "$TC_REPORT_DIR/installer-logs"
for f in /var/log/installer/curtin-install.log /var/log/installer/subiquity-server-info.log; do
    [ -f "$f" ] && cp "$f" "$TC_REPORT_DIR/installer-logs/" 2>/dev/null
done

if [ "${#WARNINGS[@]}" -gt 0 ]; then
    echo "ERFOLGREICH MIT WARNUNGEN ($(date '+%Y-%m-%d %H:%M:%S')) - siehe report.txt" > "$TC_REPORT_DIR/status.txt"
else
    echo "ERFOLGREICH ($(date '+%Y-%m-%d %H:%M:%S'))" > "$TC_REPORT_DIR/status.txt"
fi
sync
log "Report geschrieben: $REPORT"

# =============================================================================
# 11. Stick aushaengen, Report 10 Minuten anzeigen, AUSSCHALTEN
#     Reihenfolge: Report/Schluessel sind geschrieben -> sync -> aushaengen -> Anzeige -> poweroff.
#     Ausgeschaltet wird HIER (nicht vom Installer), damit die Anzeige nicht durch den
#     Installer beendet wird. autoinstall.yaml setzt zusaetzlich "shutdown: poweroff".
# =============================================================================
cp "$REPORT" "$TC_RUN/report-final.txt"          # Kopie im RAM fuer die Anzeige
# Merker fuer error.sh: Wird dieser Prozess beim Ausschalten beendet, darf das NICHT als
# Installationsfehler gelten (sonst wuerde error.sh den Stick erneut einhaengen).
touch "$TC_RUN/install-complete"
log "Haenge TCDATA aus. Danach ${FINAL_SECONDS} s Report-Anzeige, dann Ausschalten."
cd /
sync
DATA_DEV="$(findmnt -no SOURCE "$TC_DATA" 2>/dev/null || true)"
umount_data() {
    # Alle Einhaengepunkte des Geraets loesen (z. B. falls die Live-Sitzung es automatisch einhaengte)
    local m
    [ -n "$DATA_DEV" ] || return 1
    for m in $(findmnt -rno TARGET -S "$DATA_DEV" 2>/dev/null); do umount "$m" 2>/dev/null; done
    ! findmnt -rno TARGET -S "$DATA_DEV" >/dev/null 2>&1
}
TC_LOG="$TC_RUN/install-final.log"                 # ab hier nicht mehr auf den Stick schreiben
if umount_data || { sleep 2; sync; umount_data; }; then
    UMOUNT_MSG="Stick sauber ausgehaengt."
else
    umount -l "$TC_DATA" 2>/dev/null || true
    UMOUNT_MSG="Stick nicht vollstaendig ausgehaengt (Daten sind geschrieben)."
fi
log "$UMOUNT_MSG"
sync
printf '\n%s\n' "$UMOUNT_MSG" >> "$TC_RUN/report-final.txt"
final_screen_and_poweroff "$TC_RUN/report-final.txt" "$FINAL_SECONDS"
exit 0