#!/bin/bash
# =============================================================================
#  late.sh - laeuft als Subiquity "late-command" im Live-System (root).
#  Das installierte System ist unter /target eingehaengt; Befehle darin per in_target.
#
#  Aufgaben: Benutzer (mit Endkontrolle), SSH (mit Kontrolle), Cisco Secure Client (optional),
#            Kiosk, Xfce/Energie, Netzwerk, Report + connect.cmd auf den Stick, Stick pruefen
#            und aushaengen, Report 10 min anzeigen,
#            AUSSCHALTEN (poweroff, nicht Neustart).
#  Kritische Schritte brechen mit Fehler ab (-> error.sh). Optionale Schritte nur Warnung.
# =============================================================================
set -uo pipefail
. "$(dirname "$0")/common.sh"
tc_script_init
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

# Updates bei der Installation uebersprungen? (progress.sh hat dazu eine Sperrliste fuer
# unattended-upgrades ins Zielsystem gelegt.) Sperre ZUERST entfernen - sonst bekaeme der Thin Client
# nie automatische Sicherheitsupdates.
rm -f "$T/$TC_SKIP_UPDATES_FILE"
[ -e "$T/$TC_SKIP_UPDATES_FILE" ] && die "Update-Sperre $TC_SKIP_UPDATES_FILE konnte nicht entfernt werden."
if [ "${TC_INSTALL_UPDATES:-true}" = false ] && [ -e "$TC_RUN/updates-skipped" ]; then
    UPD_TEXT="NICHT bei der Installation - spaeter ueber die Uebersichtsseite (Knopf Updates)"
    log "Updates bei der Installation uebersprungen ($(cat "$TC_RUN/updates-skipped")), Sperre entfernt."
elif [ "${TC_INSTALL_UPDATES:-true}" = false ]; then
    UPD_TEXT="bei der Installation eingespielt (Ueberspringen hat nicht gegriffen)"
    log "Updates sollten uebersprungen werden, die Sperre wurde aber nie gesetzt - Updates sind eingespielt."
else
    UPD_TEXT="bei der Installation eingespielt"
fi

# Datei im Zielsystem mit Inhalt (stdin) anlegen: write_file <pfad> <modus>
write_file() {
    install -D -m "$2" /dev/null "$T$1"
    cat > "$T$1"
}

# =============================================================================
# 1. Benutzer
# =============================================================================
step "Benutzer"
# 1a. tcsetup -> admin (admin ist in Subiquity reserviert, siehe docs/RECHERCHE.md)
# Zeitpunkt absichern: tcsetup kann beim Start der late-commands noch fehlen (Benutzer wird
# gerade angelegt) oder schon umbenannt sein (late.sh lief bereits). Daher mehrmals pruefen.
USER_TRIES="${TC_USER_TRIES:-10}"; USER_STEP="${TC_USER_STEP:-3}"   # 10 x 3 s = 30 s
user_state() {   # tcsetup | renamed | conflict | none
    local t=0 a=0
    in_target id tcsetup >/dev/null 2>&1 && t=1
    in_target id admin   >/dev/null 2>&1 && a=1
    case "$t$a" in 10) echo tcsetup ;; 01) echo renamed ;; 11) echo conflict ;; *) echo none ;; esac
}
USTATE="$(user_state)"; i=1
while [ "$USTATE" = none ] && [ "$i" -lt "$USER_TRIES" ]; do
    log "Weder tcsetup noch admin im Zielsystem - warte ${USER_STEP} s (Versuch $i/$USER_TRIES)"
    sleep "$USER_STEP"; i=$((i + 1)); USTATE="$(user_state)"
done
log "Benutzerzustand: $USTATE"
case "$USTATE" in
conflict)
    die "Benutzer tcsetup UND admin existieren im Zielsystem - unklarer Zustand, Abbruch."
    ;;
tcsetup)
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
    ;;
renamed)
    log "tcsetup ist bereits in admin umbenannt"
    ;;
none)
    # Absicherung: Aeltere Subiquity-Versionen legten den identity-Benutzer erst beim ersten
    # Start per cloud-init an. Fehlt er auch nach dem Warten, wird admin direkt angelegt.
    warn "identity-Benutzer tcsetup fehlte im Zielsystem - admin wird direkt angelegt"
    run in_target useradd -m -s /bin/bash -c "Administrator" admin
    ;;
esac
# Passwort-Hash immer (erneut) setzen: so stimmt er in jedem der Faelle oben. Hash nicht loggen.
log "+ usermod -p <hash> admin"
in_target usermod -p "$TC_ADMIN_HASH" admin >> "$TC_LOG" 2>&1 || die "Passwort fuer admin konnte nicht gesetzt werden."
in_target id admin >/dev/null 2>&1 || die "Benutzer admin fehlt."
run in_target usermod -aG sudo admin
for g in adm lpadmin; do in_target getent group "$g" >/dev/null 2>&1 && in_target usermod -aG "$g" admin; done
# Endkontrolle: admin existiert, hat sudo, richtiger Hash; tcsetup gibt es nicht mehr.
in_target id admin >/dev/null 2>&1           || die "Endkontrolle: Benutzer admin fehlt."
in_target id -nG admin 2>/dev/null | tr ' ' '\n' | grep -qx sudo \
                                             || die "Endkontrolle: admin ist nicht in der Gruppe sudo."
[ "$(in_target getent shadow admin 2>/dev/null | cut -d: -f2)" = "$TC_ADMIN_HASH" ] \
                                             || die "Endkontrolle: Passwort-Hash von admin stimmt nicht."
in_target id tcsetup >/dev/null 2>&1         && die "Endkontrolle: Benutzer tcsetup existiert noch."
log "Endkontrolle Benutzer ok: admin vorhanden, sudo, Passwort-Hash stimmt, tcsetup entfernt"
# cloud-init wird nicht gebraucht (alles ist eingerichtet). Abschalten verhindert, dass ein im
# Seed noch genannter Benutzer "tcsetup" beim ersten Start erneut angelegt wird und Host-Keys
# neu erzeugt werden.
if [ -d "$T/etc/cloud" ]; then
    touch "$T/etc/cloud/cloud-init.disabled"
    log "cloud-init im Zielsystem deaktiviert"
fi

# Sprache und Zeitzone: Subiquity setzt sie auf dem Desktop erst beim ersten Start per cloud-init
# (Modelle "locale"/"timezone" der postinstall-Stufe, siehe subiquity-server-debug.log). Da
# cloud-init oben abgeschaltet wird, setzen wir sie hier selbst - sonst laeuft das System auf UTC
# und Englisch (im Test auf tc-test beobachtet). Werte wie in autoinstall.yaml.
TC_LOCALE="${TC_LOCALE:-de_DE.UTF-8}"
TC_TIMEZONE="${TC_TIMEZONE:-Europe/Berlin}"
[ -e "$T/usr/share/zoneinfo/$TC_TIMEZONE" ] || die "Zeitzone $TC_TIMEZONE fehlt im Zielsystem."
run in_target ln -sfn "/usr/share/zoneinfo/$TC_TIMEZONE" /etc/localtime
printf '%s\n' "$TC_TIMEZONE" > "$T/etc/timezone"
run in_target locale-gen "$TC_LOCALE"
run in_target update-locale "LANG=$TC_LOCALE"
grep -qx "LANG=$TC_LOCALE" "$T/etc/default/locale" || die "Sprache $TC_LOCALE nicht in /etc/default/locale eingetragen."
log "Sprache $TC_LOCALE und Zeitzone $TC_TIMEZONE gesetzt"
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
step "SSH"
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
# Fehlerhafte SSH-Konfiguration = Geraet ist nicht wartbar -> Installation ABBRECHEN (error.sh).
log "+ sshd -t"
SSHD_OUT="$(in_target /usr/sbin/sshd -t 2>&1)"; SSHD_RC=$?
[ -n "$SSHD_OUT" ] && printf '%s\n' "$SSHD_OUT" >> "$TC_LOG"
[ "$SSHD_RC" -eq 0 ] || die "SSH-Konfiguration fehlerhaft (sshd -t, Code $SSHD_RC): $(printf '%s' "$SSHD_OUT" | head -n1)"

# Pro Geraet neues ed25519-Schluesselpaar fuer admin. Privater Schluessel -> Stick.
rm -f "$T/root/tc_admin_ed25519" "$T/root/tc_admin_ed25519.pub"
run in_target ssh-keygen -q -t ed25519 -N "" -C "admin@$TC_HOSTNAME" -f /root/tc_admin_ed25519
ADMIN_KEY_FP="$(in_target ssh-keygen -lf /root/tc_admin_ed25519.pub 2>/dev/null)"
# Pruefsumme des Originals merken: am Ende wird die Kopie auf dem Stick damit verglichen
ADMIN_KEY_SHA="$(sha256sum < "$T/root/tc_admin_ed25519" | cut -d' ' -f1)"
cp "$T/root/tc_admin_ed25519"     "$TC_REPORT_DIR/admin_ed25519"     || die "Privater Schluessel konnte nicht auf den Stick kopiert werden."
cp "$T/root/tc_admin_ed25519.pub" "$TC_REPORT_DIR/admin_ed25519.pub" || die "Oeffentlicher Schluessel konnte nicht kopiert werden."
install -d -m 0700 "$T/home/admin/.ssh"
cat "$T/root/tc_admin_ed25519.pub" > "$T/home/admin/.ssh/authorized_keys"
chmod 0600 "$T/home/admin/.ssh/authorized_keys"
run in_target chown -R admin:admin /home/admin/.ssh
# Kontrolle (im Zielsystem, damit der Name "admin" aus dessen passwd aufgeloest wird):
# authorized_keys existiert, enthaelt den Schluessel, gehoert admin, Rechte 600; .ssh 700.
AK=/home/admin/.ssh/authorized_keys
[ -s "$T$AK" ] || die "SSH: $AK fehlt oder ist leer."
grep -qF "$(awk '{print $2}' "$T/root/tc_admin_ed25519.pub")" "$T$AK" || die "SSH: $AK enthaelt den neuen Schluessel nicht."
AK_STAT="$(in_target stat -c '%U %a' "$AK" 2>/dev/null)"
[ "$AK_STAT" = "admin 600" ] || die "SSH: $AK hat falschen Besitzer/Rechte ('${AK_STAT:-?}', erwartet 'admin 600')."
SSHDIR_STAT="$(in_target stat -c '%U %a' /home/admin/.ssh 2>/dev/null)"
[ "$SSHDIR_STAT" = "admin 700" ] || die "SSH: /home/admin/.ssh hat falschen Besitzer/Rechte ('${SSHDIR_STAT:-?}', erwartet 'admin 700')."
log "SSH-Kontrolle ok: sshd -t, authorized_keys (admin 600), .ssh (admin 700)"
shred -u "$T/root/tc_admin_ed25519" 2>/dev/null || rm -f "$T/root/tc_admin_ed25519"
rm -f "$T/root/tc_admin_ed25519.pub"
sync
log "Admin-Schluessel: $ADMIN_KEY_FP"

# =============================================================================
# 3. Automatische Sicherheitsupdates
# =============================================================================
step "unattended-upgrades"
[ -e "$T/usr/bin/unattended-upgrade" ] || warn "unattended-upgrades ist nicht installiert"
write_file /etc/apt/apt.conf.d/20auto-upgrades 0644 <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
EOF

# =============================================================================
# 4. Kiosk-Dateien, Konfiguration, Autostart
# =============================================================================
step "Kiosk"
install -d -m 0755 "$T/usr/local/lib/thinclient" "$T/etc/thinclient" "$T/var/lib/thinclient"
for f in "$KIOSK_SRC"/*; do
    install -m 0755 "$f" "$T/usr/local/lib/thinclient/$(basename "$f")"
done
# Nur nicht-geheime Werte ins Zielsystem (keine Passwort-Hashes).
# TC_CISCO_ENABLED steuert den Kiosk: true = erst VPN, dann RDP; false = direkt RDP.
# Cisco gewaehlt, aber Paket/Profil fehlen (missing): Kiosk OHNE VPN starten - sonst wartete er endlos
# auf ein VPN, das nie installiert wird (Pruefung 2026-12-13). Der Report warnt deutlich.
if [ "$CISCO_ACTION" = "install" ]; then KIOSK_CISCO=true; KIOSK_VPN="${TC_VPN_ADDRESS:-}"; else KIOSK_CISCO=false; KIOSK_VPN=""; fi
# Anzahl der RDP-Verbindungen (ab v0.4.1; fehlt bei alten Sticks -> 1)
RDP_COUNT="${TC_RDP_COUNT:-1}"
case "$RDP_COUNT" in [1-9]) ;; *) warn "TC_RDP_COUNT ungueltig ($RDP_COUNT) - nur Verbindung 1"; RDP_COUNT=1 ;; esac
{
    echo "# xubuntu-thinclient-builder - erzeugt $(date '+%Y-%m-%d %H:%M:%S')"
    printf 'TC_CISCO_ENABLED=%q\n' "$KIOSK_CISCO"
    printf 'TC_VPN_ADDRESS=%q\n' "$KIOSK_VPN"
    printf 'TC_RDP_SERVER=%q\n'  "$TC_RDP_SERVER"
    printf 'TC_RDP_DOMAIN=%q\n'  "$TC_RDP_DOMAIN"
    printf 'TC_RDP_CLIENT=%q\n'  "$TC_RDP_CLIENT"
    printf 'TC_RDP_LOGIN=%q\n'   "${TC_RDP_LOGIN:-manual}"
    printf 'TC_RDP_USER=%q\n'    "${TC_RDP_USER:-}"
    # Server-Zertifikat nicht pruefen (beim Stick-Bau gewaehlt; spaeter: sudo thinclient-rdpcert)
    if [ "${TC_RDP_CERT_IGNORE:-false}" = true ]; then echo "TC_RDP_CERT_IGNORE=true"; else echo "TC_RDP_CERT_IGNORE=false"; fi
    # Mehrere Verbindungen (ab v0.4.1): Name von Verbindung 1, Anzahl, weitere als TC_RDP<n>_*
    printf 'TC_RDP_NAME=%q\n' "${TC_RDP_NAME:-}"
    printf 'TC_RDP_COUNT=%q\n' "$RDP_COUNT"
    for (( n = 2; n <= RDP_COUNT; n++ )); do
        for k in NAME SERVER DOMAIN LOGIN USER; do v="TC_RDP${n}_$k"; printf 'TC_RDP%s_%s=%q\n' "$n" "$k" "${!v:-}"; done
        v="TC_RDP${n}_CERT_IGNORE"; if [ "${!v:-false}" = true ]; then echo "TC_RDP${n}_CERT_IGNORE=true"; else echo "TC_RDP${n}_CERT_IGNORE=false"; fi
    done
    # Fernwartung per VNC (ab v0.4.3; fehlt bei alten Sticks -> an, mit Zustimmung). Spaeter: sudo thinclient-vnc
    if [ "${TC_VNC:-true}" = false ]; then echo "TC_VNC=false"; else echo "TC_VNC=true"; fi
    if [ "${TC_VNC_CONSENT:-true}" = false ]; then echo "TC_VNC_CONSENT=false"; else echo "TC_VNC_CONSENT=true"; fi
    # Fernzugang ueber Tailscale/Headscale (ab v0.8.0, Standard aus). Spaeter: sudo thinclient-tailscale on|off
    if [ "${TC_TAILSCALE:-false}" = true ]; then echo "TC_TAILSCALE=true"; else echo "TC_TAILSCALE=false"; fi
    printf 'TC_TAILSCALE_SERVER=%q\n' "${TC_TAILSCALE_SERVER:-}"
    printf 'TC_TAILSCALE_TAGS=%q\n' "${TC_TAILSCALE_TAGS:-tag:thinclient}"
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
step "LightDM"
SESSION=""
for s in xubuntu xfce; do
    [ -f "$T/usr/share/xsessions/$s.desktop" ] && { SESSION="$s"; break; }
done
# Ohne Sitzung oder LightDM gaebe es keine automatische Anmeldung und damit keinen Kiosk -> Abbruch
# statt "ERFOLGREICH" (Pruefung 2026-12-13: vorher nur Warnung, Report meldete trotzdem Autologin)
[ -n "$SESSION" ] || die "Keine Xfce-X11-Sitzung in /usr/share/xsessions - automatische Anmeldung unmoeglich."
[ -d "$T/etc/lightdm" ] || die "LightDM fehlt im Zielsystem - automatische Anmeldung unmoeglich."
write_file /etc/lightdm/lightdm.conf.d/50-thinclient.conf 0644 <<EOF
# xubuntu-thinclient-builder: automatische Anmeldung, kein Bildschirm-Abschalten im X-Server
[Seat:*]
autologin-user=user
autologin-user-timeout=0
autologin-session=$SESSION
user-session=$SESSION
xserver-command=X -s 0 -dpms
EOF
# Kontrolle: Was gilt nach ALLEN LightDM-Dateien wirklich? (/etc/lightdm/lightdm.conf und spaetere
# conf.d-Dateien koennten unsere Werte ueberschreiben.) "lightdm --show-config" liest nur die
# Dateien (Quelle: lightdm 1.32, src/lightdm.c) und schreibt nach stderr.
LDM_CFG="$(in_target lightdm --show-config 2>&1)"; LDM_RC=$?
printf '%s\n' "$LDM_CFG" >> "$TC_LOG"
if [ "$LDM_RC" -ne 0 ] || ! printf '%s\n' "$LDM_CFG" | grep -q '\[Seat:\*\]'; then
    warn "LightDM-Konfiguration konnte nicht geprueft werden (lightdm --show-config, Code $LDM_RC)"
else
    printf '%s\n' "$LDM_CFG" | grep -qE "^[A-Z0-9]+ +autologin-user=user\$" \
        || die "LightDM: autologin-user=user wird von einer anderen Datei ueberschrieben (siehe late.log)."
    printf '%s\n' "$LDM_CFG" | grep -qE "^[A-Z0-9]+ +autologin-session=$SESSION\$" \
        || die "LightDM: autologin-session=$SESSION wird von einer anderen Datei ueberschrieben (siehe late.log)."
    log "LightDM-Kontrolle ok: autologin-user=user, autologin-session=$SESSION"
fi

# =============================================================================
# 6. Bildschirmschoner, Sperre, Energiesparen AUS
# =============================================================================
step "Energie/Sperre"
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

# Automatische RDP-Anmeldung (nur auf ausdruecklichen Wunsch beim Stick-Bau): Das Passwort liegt
# Base64-kodiert in einer eigenen Datei und wird hier NIE in eine Variable gelesen (sonst stuende
# es im Bash-Trace-Log). Lesbar nur fuer root und die Gruppe user (Kiosk).
# Je Verbindung eine Datei: rdp-autologin (1), rdp-autologin-2 ... (ab v0.4.1).
for (( n = 1; n <= RDP_COUNT; n++ )); do
    if [ "$n" = 1 ]; then sfx=""; lv=TC_RDP_LOGIN; uv=TC_RDP_USER; else sfx="-$n"; lv="TC_RDP${n}_LOGIN"; uv="TC_RDP${n}_USER"; fi
    [ "${!lv:-}" = auto ] || continue
    RDP_PW_SRC="$TC_DATA/autoinstall/rdp-autologin$sfx"
    if [ -s "$RDP_PW_SRC" ]; then
        install -m 0640 "$RDP_PW_SRC" "$T/etc/thinclient/rdp-autologin$sfx"
        run in_target chown root:user "/etc/thinclient/rdp-autologin$sfx"
        log "Automatische RDP-Anmeldung (Verbindung $n) als ${!uv:-?} eingerichtet (Passwort gespeichert)"
    else
        warn "Automatische RDP-Anmeldung (Verbindung $n) gewaehlt, aber das Passwort fehlt auf dem Stick - es erscheint der Anmeldedialog"
    fi
done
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
step "Netzwerk"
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
step "Cisco Secure Client"
CISCO_STATUS=skip; CISCO_ERR=""; CISCO_VERSION=""
# install-cisco.sh im Zielsystem; eigenes Log (logs/skripte/install-cisco.log) + Kopie in install.log
run_install_cisco() {
    local t0=$SECONDS rc=0 clog="$TC_LOGS_RAM/install-cisco.log"
    log "+ install-cisco.sh $TC_CISCO_FILE $TC_CISCO_PROFILE (Log: logs/skripte/install-cisco.log)"
    in_target /usr/local/lib/thinclient/install-cisco.sh "$CISCO_DIR/$TC_CISCO_FILE" "$CISCO_DIR/$TC_CISCO_PROFILE" \
        > "$clog" 2>&1 || rc=$?
    cat "$clog" >> "$TC_LOG" 2>/dev/null
    vlog "  ENDE (Exit $rc, $((SECONDS - t0)) s): install-cisco.sh"
    return "$rc"
}
case "$CISCO_ACTION" in
skip)
    log "Cisco nicht gewaehlt - keine Installation, kein Dienst, keine Cisco-Einstellungen"
    ;;
missing)
    # Gewuenscht, aber Dateien fehlen: deutlich melden, Installation laeuft weiter
    CISCO_STATUS=error; CISCO_ERR="$CISCO_REASON"
    warn "CISCO GEWAEHLT, ABER NICHT INSTALLIERT: $CISCO_REASON - der Kiosk verbindet RDP ohne VPN"
    ;;
install)
    CISCO_DIR=/var/lib/thinclient/cisco
    install -d -m 0700 "$T$CISCO_DIR"
    install -m 0755 "$SCRIPTS/install-cisco.sh" "$T/usr/local/lib/thinclient/install-cisco.sh"
    if ! cp "$TC_DATA/payload/cisco/$TC_CISCO_FILE" "$TC_DATA/payload/cisco/$TC_CISCO_PROFILE" "$T$CISCO_DIR/"; then
        CISCO_STATUS=error; CISCO_ERR="Paket/Profil konnten nicht vom Stick kopiert werden"
        warn "Cisco: $CISCO_ERR"
    elif run_install_cisco; then
        CISCO_STATUS=installed
        CISCO_VERSION="$(cat "$T/var/lib/thinclient/cisco-version" 2>/dev/null || echo unbekannt)"
        log "Cisco Secure Client installiert: $CISCO_VERSION"
    else
        CISCO_STATUS=error; CISCO_ERR="Installation fehlgeschlagen - wird beim ersten Start wiederholt, siehe logs/skripte/install-cisco.log"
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
# 8b. Fernzugang ueber Tailscale oder Headscale (optional, Standard aus)
#     Paketquelle pkgs.tailscale.com mit fest hinterlegter Pruefsumme des Signaturschluessels.
#     Vom Tailnet kommt nur TCP 22 herein (nftables), egal was die Regeln im Tailnet erlauben.
#     Anmeldung schon jetzt (voruebergehender tailscaled aus dem Zielsystem, Zustand nach
#     /var/lib/tailscale im Zielsystem); klappt das nicht, beim ersten Start (Dienst
#     thinclient-tailscale-join). Der Auth-Key wird nie in eine Variable gelesen.
# =============================================================================
step "Tailscale"
TS_STATUS=skip; TS_TEXT="AUS (einschalten geht nur, wenn beim Stick-Bau gewaehlt)"; TS_IP=""; TS_NAME=""; TS_NODEKEY=""; TS_STATE=""
TS_KEY_SRC="$TC_DATA/autoinstall/tailscale-authkey"
TS_GPG_SHA256="3e03dacf222698c60b8e2f990b809ca1b3e104de127767864284e6c228f1fb39"   # Fingerprint 2596A99EAAB33821893C0A79458CA832957F5868
install -D -m 0755 "$SCRIPTS/thinclient-tailscale.sh" "$T/usr/local/sbin/thinclient-tailscale" || warn "thinclient-tailscale konnte nicht installiert werden"
tailscale_install() {
    local code
    code="$(. "$T/etc/os-release" && echo "${VERSION_CODENAME:-}")"
    [[ "$code" =~ ^[a-z]+$ ]] || { warn "Tailscale: Ubuntu-Codename unbekannt"; return 1; }
    try in_target env DEBIAN_FRONTEND=noninteractive apt-get install -y curl ca-certificates nftables || { warn "Tailscale: curl/nftables nicht installiert"; return 1; }
    try in_target curl -fsSL --proto =https --tlsv1.2 -o /usr/share/keyrings/tailscale-archive-keyring.gpg \
        "https://pkgs.tailscale.com/stable/ubuntu/$code.noarmor.gpg" || { warn "Tailscale: Signaturschluessel nicht geladen (Internet?)"; return 1; }
    if [ "$(sha256sum < "$T/usr/share/keyrings/tailscale-archive-keyring.gpg" | cut -d' ' -f1)" != "$TS_GPG_SHA256" ]; then
        rm -f "$T/usr/share/keyrings/tailscale-archive-keyring.gpg"
        warn "Tailscale: Signaturschluessel hat eine unerwartete Pruefsumme - NICHT installiert"
        return 1
    fi
    write_file /etc/apt/sources.list.d/tailscale.sources 0644 <<EOT
Types: deb
URIs: https://pkgs.tailscale.com/stable/ubuntu
Suites: $code
Components: main
Signed-By: /usr/share/keyrings/tailscale-archive-keyring.gpg
EOT
    # Sicherheitsupdates auch fuer Tailscale automatisch einspielen
    write_file /etc/apt/apt.conf.d/52thinclient-tailscale 0644 <<'EOT'
// xubuntu-thinclient-builder: Tailscale-Updates automatisch (unattended-upgrades)
Unattended-Upgrade::Origins-Pattern { "origin=Tailscale,codename=${distro_codename}"; };
EOT
    try in_target apt-get update || { warn "Tailscale: apt-get update fehlgeschlagen"; return 1; }
    try in_target env DEBIAN_FRONTEND=noninteractive apt-get install -y tailscale || { warn "Tailscale: Paket nicht installiert"; return 1; }
    # Firewall: vom Tailnet nur SSH herein
    write_file /etc/thinclient/tailscale.nft 0644 <<'EOT'
# xubuntu-thinclient-builder: vom Tailnet (tailscale0) nur SSH herein. Alles andere wird verworfen,
# auch wenn die Regeln im Tailnet mehr erlauben. Andere Netze (LAN) sind hiervon nicht betroffen.
table inet thinclient_tailscale
delete table inet thinclient_tailscale
table inet thinclient_tailscale {
    chain input {
        type filter hook input priority filter + 10; policy accept;
        iifname != "tailscale0" accept
        ct state established,related accept
        tcp dport 22 accept
        counter drop
    }
}
EOT
    write_file /etc/systemd/system/thinclient-tailscale-fw.service 0644 <<'EOT'
[Unit]
Description=Thin Client: Firewall fuer Tailscale (nur SSH aus dem Tailnet)
Before=tailscaled.service
DefaultDependencies=no
After=local-fs.target

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/sbin/nft -f /etc/thinclient/tailscale.nft

[Install]
WantedBy=multi-user.target
EOT
    # tailscaled nur mit Firewall und nur, wenn der Fernzugang an ist (sudo thinclient-tailscale on|off)
    write_file /etc/systemd/system/tailscaled.service.d/10-thinclient.conf 0644 <<'EOT'
[Unit]
Requires=thinclient-tailscale-fw.service
After=thinclient-tailscale-fw.service

[Service]
ExecCondition=/usr/local/sbin/thinclient-tailscale enabled
EOT
    write_file /etc/systemd/system/thinclient-tailscale-join.service 0644 <<'EOT'
[Unit]
Description=Thin Client: im Tailnet anmelden (nur solange der Auth-Key auf dem Geraet liegt)
ConditionPathExists=/etc/thinclient/tailscale-authkey
Requires=tailscaled.service
After=tailscaled.service network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecCondition=/usr/local/sbin/thinclient-tailscale enabled
ExecStart=/usr/local/sbin/thinclient-tailscale join
Restart=on-failure
RestartSec=120

[Install]
WantedBy=multi-user.target
EOT
    try in_target systemctl enable thinclient-tailscale-fw.service tailscaled.service thinclient-tailscale-join.service \
        || { warn "Tailscale: Dienste nicht aktiviert"; return 1; }
    return 0
}
# Anmeldung jetzt: tailscaled des Zielsystems im Live-System (Userspace-Netz, ohne tun), Zustand im Zielsystem
tailscale_join_now() {
    local sock=/run/tc-tailscale.sock pid i rc=0 tslog="$TC_LOGS_RAM/tailscale-install.log"
    [ -x "$T/usr/sbin/tailscaled" ] && [ -x "$T/usr/bin/tailscale" ] || return 1
    install -d -m 0700 "$T/var/lib/tailscale"
    log "+ tailscaled (voruebergehend, Userspace) - Log: logs/skripte/tailscale-install.log"
    "$T/usr/sbin/tailscaled" --tun=userspace-networking --statedir="$T/var/lib/tailscale" --socket="$sock" >> "$tslog" 2>&1 &
    pid=$!
    for (( i = 0; i < 30; i++ )); do [ -S "$sock" ] && break; kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    if [ -S "$sock" ]; then
        TC_TS_BIN="$T/usr/bin/tailscale" TC_TS_SOCKET="$sock" TC_TS_CONF="$T/etc/thinclient/thinclient.conf" TC_TS_HOSTNAME="$TC_HOSTNAME" \
            TC_TS_TIMEOUT=45s bash "$SCRIPTS/thinclient-tailscale.sh" join "$TS_KEY_SRC" >> "$tslog" 2>&1 || rc=$?
        while IFS='=' read -r k v; do
            case "$k" in TS_STATE) TS_STATE="$v" ;; TS_IP) TS_IP="$v" ;; TS_NAME) TS_NAME="$v" ;; TS_NODEKEY) TS_NODEKEY="$v" ;; esac
        done < <(TC_TS_BIN="$T/usr/bin/tailscale" TC_TS_SOCKET="$sock" TC_TS_CONF="$T/etc/thinclient/thinclient.conf" bash "$SCRIPTS/thinclient-tailscale.sh" info 2>>"$tslog")
    else
        rc=1; log "tailscaled startete nicht (siehe tailscale-install.log)"
    fi
    kill "$pid" 2>/dev/null; for (( i = 0; i < 10; i++ )); do kill -0 "$pid" 2>/dev/null || break; sleep 1; done
    kill -9 "$pid" 2>/dev/null; rm -f "$sock"
    cat "$tslog" >> "$TC_LOG" 2>/dev/null
    [ "$rc" = 0 ] && { [ "$TS_STATE" = Running ] || [ "$TS_STATE" = NeedsMachineAuth ]; }
}
if [ "${TC_TAILSCALE:-false}" = true ]; then
    if [ ! -s "$TS_KEY_SRC" ]; then
        TS_STATUS=error; TS_TEXT="GEWAEHLT, ABER KEIN AUTH-KEY auf dem Stick - nicht eingerichtet"
        warn "TAILSCALE GEWAEHLT, ABER autoinstall/tailscale-authkey fehlt - kein Fernzugang"
    elif ! tailscale_install; then
        TS_STATUS=error; TS_TEXT="FEHLER bei der Installation - kein Fernzugang (siehe logs/skripte/late.log)"
    elif tailscale_join_now; then
        TS_STATUS=ok
        case "$TS_STATE" in
            Running) TS_TEXT="an, verbunden - ${TS_IP:-?} (${TS_NAME:-?})" ;;
            *)       TS_TEXT="an, WARTET AUF FREIGABE im Tailnet - ${TS_IP:-?} (${TS_NAME:-?})" ;;
        esac
        log "Tailscale angemeldet: $TS_STATE ${TS_IP} ${TS_NAME}"
    else
        # Beim ersten Start erneut versuchen: Key nur fuer root lesbar ins Zielsystem
        install -m 0600 "$TS_KEY_SRC" "$T/etc/thinclient/tailscale-authkey"
        TS_STATUS=later; TS_TEXT="an, Anmeldung beim ersten Start (bei der Installation fehlgeschlagen, Key liegt bis dahin auf dem Geraet)"
        warn "Tailscale: Anmeldung bei der Installation fehlgeschlagen - wird beim ersten Start wiederholt (siehe logs/skripte/tailscale-install.log)"
    fi
fi

# =============================================================================
# 9. Marker (fuer den GRUB-Schutz gegen Endlos-Neuinstallation)
# =============================================================================
printf 'hostname=%s\ninstalled=%s\nbuild=%s\n' "$TC_HOSTNAME" "$(date -Iseconds)" "${TC_BUILD_ID:-?}" \
    | write_file /etc/thinclient-builder.installed 0644

# =============================================================================
# 9b. Terminal-Sperre (Standard an) und Nur-Lesen-Modus (optional). Das Umschalt-Skript liegt auf jedem Geraet; ohne Aufruf von
#     "on" aendert es nichts am System. Klappt das Einschalten nicht, bleibt das Geraet normal
#     beschreibbar (Warnung im Report).
# =============================================================================
step "Terminal-Sperre"
TERM_CMD=/usr/local/sbin/thinclient-terminal
install -D -m 0755 "$SCRIPTS/thinclient-terminal.sh" "$T$TERM_CMD" || warn "thinclient-terminal konnte nicht installiert werden"
TERM_TEXT="frei - user kann ein Terminal oeffnen (sperren: sudo thinclient-terminal lock)"
if [ "${TC_LOCK_TERMINAL:-true}" = true ]; then
    if try in_target "$TERM_CMD" lock; then
        TERM_TEXT="fuer user gesperrt (freigeben: sudo thinclient-terminal unlock)"
    else
        TERM_TEXT="NICHT gesperrt - Sperren fehlgeschlagen"
        warn "TERMINAL NICHT GESPERRT: Fehler siehe logs/skripte/late.log"
    fi
fi

step "Nur-Lesen-Modus"
RO_CMD=/usr/local/sbin/thinclient-readonly
install -D -m 0755 "$SCRIPTS/thinclient-readonly.sh" "$T$RO_CMD" || warn "thinclient-readonly konnte nicht installiert werden"
# Helfer fuer den Kiosk: im Nur-Lesen-Modus gemerkten Benutzernamen und Server-Zertifikat auf die
# Platte uebernehmen. Immer einrichten (der Modus laesst sich spaeter einschalten). sudo nur fuer
# "user", nur dieses Programm, nur ohne Argumente ("").
PERSIST_CMD=/usr/local/sbin/thinclient-persist
if install -D -m 0755 "$SCRIPTS/thinclient-persist.sh" "$T$PERSIST_CMD"; then
    printf '# xubuntu-thinclient-builder: Kiosk speichert im Nur-Lesen-Modus Name/Zertifikat\nuser ALL=(root) NOPASSWD: %s ""\n' "$PERSIST_CMD" \
        | write_file /etc/sudoers.d/thinclient-persist 0600
    chmod 0440 "$T/etc/sudoers.d/thinclient-persist"
    if ! try in_target visudo -cf /etc/sudoers.d/thinclient-persist; then
        rm -f "$T/etc/sudoers.d/thinclient-persist"     # fehlerhafte sudoers-Datei sperrt sudo ganz
        warn "sudo-Freigabe fuer thinclient-persist fehlerhaft und entfernt - im Nur-Lesen-Modus wird nichts gemerkt"
    fi
else
    warn "thinclient-persist konnte nicht installiert werden"
fi
# Umschalter fuer die Pruefung des RDP-Server-Zertifikats (wirkt auf thinclient.conf)
install -D -m 0755 "$SCRIPTS/thinclient-rdpcert.sh" "$T/usr/local/sbin/thinclient-rdpcert" || warn "thinclient-rdpcert konnte nicht installiert werden"
install -D -m 0755 "$SCRIPTS/thinclient-rdp.sh" "$T/usr/local/sbin/thinclient-rdp" || warn "thinclient-rdp konnte nicht installiert werden"
# Fernwartung (Bildschirm per VNC ueber SSH-Tunnel). Paket wird immer installiert, damit sie sich spaeter
# einschalten laesst; ob sie erlaubt ist, steht in thinclient.conf (TC_VNC).
install -D -m 0755 "$SCRIPTS/thinclient-vnc.sh" "$T/usr/local/sbin/thinclient-vnc" || warn "thinclient-vnc konnte nicht installiert werden"
if [ "${TC_VNC:-true}" = false ]; then
    VNC_TEXT="AUS (einschalten: sudo thinclient-vnc on)"
elif [ "${TC_VNC_CONSENT:-true}" = false ]; then
    VNC_TEXT="an, OHNE Rueckfrage beim Benutzer (Rueckfrage: sudo thinclient-vnc consent on)"
else
    VNC_TEXT="an, Benutzer muss jedes Mal zustimmen (ausschalten: sudo thinclient-vnc off)"
fi
if [ "${TC_VNC:-true}" != false ] && [ ! -x "$T/usr/bin/X0tigervnc" ]; then
    VNC_TEXT="$VNC_TEXT - VNC-Server FEHLT"
    warn "VNC-Server (tigervnc-scraping-server) nicht installiert - Fernwartung geht erst nach: sudo apt-get install tigervnc-scraping-server"
fi
RO_TEXT="aus (einschalten: sudo thinclient-readonly on)"
if [ "${TC_READONLY:-false}" = true ]; then
    if [ "$CISCO_STATUS" = error ]; then
        # Das Nachinstallieren von Cisco braucht ein beschreibbares System
        RO_TEXT="AUS - wegen Cisco-Fehler nicht eingeschaltet"
        warn "NUR-LESEN-MODUS NICHT EINGESCHALTET: erst Cisco in Ordnung bringen, dann: sudo thinclient-readonly on"
    elif try in_target "$RO_CMD" on; then
        RO_TEXT="EIN (Wartung/Updates: sudo thinclient-readonly off, neu starten)"
    else
        RO_TEXT="AUS - Einschalten fehlgeschlagen"
        warn "NUR-LESEN-MODUS NICHT EINGESCHALTET: Fehler siehe logs/skripte/late.log"
    fi
fi

# =============================================================================
# 9c. Bootloader passend zum Bootmodus? (Subiquity/curtin waehlen ihn selbst: UEFI -> GRUB/shim
#     signiert auf der ESP, Legacy-BIOS -> grub-pc im MBR/bios_grub.) Nur Kontrolle, kein Eingriff.
# =============================================================================
step "Bootloader"
BOOTMODE="${TC_BOOTMODE:-$(boot_mode)}"
pkg_installed() { in_target dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q 'install ok installed'; }
case "$BOOTMODE" in
    Legacy-BIOS)
        if pkg_installed grub-pc; then log "Bootloader: grub-pc (Legacy-BIOS) ist installiert"
        else warn "BOOTLOADER: grub-pc fehlt im Zielsystem, obwohl im Legacy-BIOS-Modus installiert wurde - Start pruefen"; fi ;;
    UEFI*)
        if pkg_installed grub-efi-amd64-signed || pkg_installed grub-efi-amd64; then log "Bootloader: GRUB fuer UEFI ist installiert"
        else warn "BOOTLOADER: GRUB fuer UEFI fehlt im Zielsystem - Start pruefen"; fi ;;
esac

# =============================================================================
# 10. Report, known_hosts, connect.cmd
# =============================================================================
step "Report"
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
echo "Bootmodus         : $BOOTMODE"
echo "Benutzer          : admin (sudo, SSH nur mit Schluessel), user (Autologin, ohne Adminrechte)"
echo "SSH-Host-Key      : ${HOSTKEY_FPS[0]}"
for fp in "${HOSTKEY_FPS[@]:1}"; do echo "                    $fp"; done
echo "Admin-Schluessel  : $ADMIN_KEY_FP"
cisco_report_lines "$CISCO_STATUS" "$CISCO_ERR" "$CISCO_VERSION"
echo "RDP-Server        : $TC_RDP_SERVER (Domaene: ${TC_RDP_DOMAIN:-keine}, Client: $TC_RDP_CLIENT)"
case "${TC_RDP_LOGIN:-manual}" in
    remember) echo "RDP-Anmeldung     : Benutzername wird gemerkt" ;;
    fixed)    echo "RDP-Anmeldung     : Benutzer fest: ${TC_RDP_USER:-?}" ;;
    auto)     echo "RDP-Anmeldung     : AUTOMATISCH als ${TC_RDP_USER:-?} (Passwort gespeichert!)" ;;
    *)        echo "RDP-Anmeldung     : Benutzername und Passwort eingeben" ;;
esac
if [ "${TC_RDP_CERT_IGNORE:-false}" = true ]; then
    echo "RDP-Zertifikat    : wird NICHT geprueft - unsicher (pruefen: sudo thinclient-rdpcert check)"
else
    echo "RDP-Zertifikat    : wird geprueft (ausschalten: sudo thinclient-rdpcert ignore)"
fi
if [ "$RDP_COUNT" -gt 1 ]; then
    echo "RDP-Verbindungen  : $RDP_COUNT (Auswahlliste vor jeder Anmeldung; oben: 1 = ${TC_RDP_NAME:-Firmen-PC})"
    for (( n = 2; n <= RDP_COUNT; n++ )); do
        nv="TC_RDP${n}_NAME"; sv="TC_RDP${n}_SERVER"; lv="TC_RDP${n}_LOGIN"; uv="TC_RDP${n}_USER"; cv="TC_RDP${n}_CERT_IGNORE"
        case "${!lv:-manual}" in
            remember) lt="Benutzer gemerkt" ;; fixed) lt="fest: ${!uv:-?}" ;;
            auto) lt="AUTOMATISCH als ${!uv:-?} (Passwort gespeichert!)" ;; *) lt="eingeben" ;;
        esac
        ct="geprueft"; [ "${!cv:-false}" = true ] && ct="NICHT geprueft - unsicher"
        dv="TC_RDP${n}_DOMAIN"
        echo "  $n ${!nv:-Verbindung $n}: ${!sv:-?} (Domaene: ${!dv:-keine}) - Anmeldung $lt, Zertifikat $ct"
    done
fi
echo "Terminal (user)   : $TERM_TEXT"
echo "Nur-Lesen-Modus   : $RO_TEXT"
echo "Fernwartung (VNC) : $VNC_TEXT"
echo "Tailscale         : $TS_TEXT"
if [ "$TS_STATUS" != skip ]; then
    echo "Tailnet-Server    : ${TC_TAILSCALE_SERVER:-tailscale.com} (Tags: ${TC_TAILSCALE_TAGS:-tag:thinclient})"
    [ -n "$TS_NODEKEY" ] && echo "Tailnet-Geraet    : $TS_NODEKEY"
    [ -n "$TS_IP" ] && echo "Tailnet-IP        : $TS_IP"
fi
echo "Updates           : $UPD_TEXT"
echo "Stick-Build       : ${TC_BUILD_ID:-?} vom ${TC_BUILD_DATE:-?} (Builder v${TC_BUILDER_VERSION:-?})"
if [ "${#WARNINGS[@]}" -gt 0 ]; then
    echo "WARNUNGEN         :"
    for w in "${WARNINGS[@]}"; do echo "  - $w"; done
fi
echo "======================================================================="
echo "SSH: connect.cmd im selben Ordner per Doppelklick (Windows)."
echo "Diagnose-Logs: Ordner logs/ - nur fuer die Fehlersuche. Nach erfolgreicher"
echo "Installation kann logs/ geloescht werden."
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
    [ -n "$TS_IP" ] && echo "$TS_IP $keydata" >> "$KH"            # Fernzugang ueber das Tailnet
    [ -n "$TS_NAME" ] && echo "$TS_NAME $keydata" >> "$KH"
done

# connect.cmd: Schluessel in eindeutigen Ordner unter %TEMP% kopieren, Rechte per icacls nur fuer
# den aktuellen Benutzer, verbinden, Ordner immer loeschen (siehe write_connect_cmd in common.sh).
write_connect_cmd "$TC_REPORT_DIR/connect.cmd" "$IP" "$TC_HOSTNAME"

log "Report geschrieben: $REPORT"

# =============================================================================
# 11. Stick pruefen, aushaengen, Report 10 Minuten anzeigen, AUSSCHALTEN
#     Reihenfolge: sync -> Dateien auf dem Stick pruefen (Pruefsumme Schluessel) -> status.txt ->
#     sync -> aushaengen (mit Wiederholungen) -> Anzeige -> poweroff.
#     Ausgeschaltet wird HIER (nicht vom Installer), damit die Anzeige nicht durch den
#     Installer beendet wird. autoinstall.yaml setzt zusaetzlich "shutdown: poweroff".
# =============================================================================
step "Diagnose-Logs"
collect_diag_logs "$TC_REPORT_DIR/logs" ok
step "Stick pruefen"
sync
# Seiten-Cache verwerfen, damit die Pruefung wirklich vom Stick liest (nicht aus dem RAM)
{ echo 3 > /proc/sys/vm/drop_caches; } 2>/dev/null || true
verify_stick_files "$TC_REPORT_DIR" "$ADMIN_KEY_SHA"
log "Stick-Pruefung:"$'\n'"${STICK_CHECK_LINES%$'\n'}"
FINAL_WARNING=""
if [ "$STICK_CHECK_OK" = 1 ]; then
    if [ "${#WARNINGS[@]}" -gt 0 ]; then
        STATUS="ERFOLGREICH MIT WARNUNGEN ($(date '+%Y-%m-%d %H:%M:%S')) - siehe report.txt"
    else
        STATUS="ERFOLGREICH ($(date '+%Y-%m-%d %H:%M:%S'))"
    fi
    STICK_RESULT="Stick-Pruefung: OK"
else
    log "FEHLER: Stick-Pruefung fehlgeschlagen: $STICK_CHECK_FAILED"
    STATUS="INSTALLIERT, ABER DATEIEN AUF DEM STICK UNVOLLSTAENDIG ($(date '+%Y-%m-%d %H:%M:%S'))"
    STICK_RESULT="Stick-Pruefung: FEHLER - $STICK_CHECK_FAILED"
    FINAL_WARNING="Stick-Pruefung fehlgeschlagen ($STICK_CHECK_FAILED). Report evtl. unvollständig, Stick prüfen!"
fi
{
    echo "$STATUS"
    echo "$STICK_RESULT"
    printf '%s' "$STICK_CHECK_LINES"
} | sed 's/$/\r/' > "$TC_REPORT_DIR/status.txt" || log "FEHLER: status.txt konnte nicht geschrieben werden"
sync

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
UMOUNT_TRIES="${TC_UMOUNT_TRIES:-5}"; UMOUNT_OK=0
for i in $(seq 1 "$UMOUNT_TRIES"); do
    if umount_data; then UMOUNT_OK=1; break; fi
    log "Aushaengen fehlgeschlagen (Versuch $i/$UMOUNT_TRIES) - warte 2 s"
    sleep 2; sync
done
if [ "$UMOUNT_OK" = 1 ]; then
    UMOUNT_MSG="Stick sauber ausgehaengt."
else
    # Letzte Notloesung: lazy unmount. Ob alle Daten geschrieben sind, ist dann nicht sicher.
    umount -l "$TC_DATA" 2>/dev/null || true
    UMOUNT_MSG="Stick NICHT sauber ausgehaengt (nur lazy unmount nach $UMOUNT_TRIES Versuchen)."
    FINAL_WARNING="${FINAL_WARNING:+$FINAL_WARNING }Stick nur notfalls ausgehaengt (lazy). Report evtl. unvollständig, Stick prüfen!"
fi
log "$UMOUNT_MSG"
sync
{
    printf '\n%s\n%s\n' "$STICK_RESULT" "$UMOUNT_MSG"
    [ "$STICK_CHECK_OK" = 1 ] || printf '%s' "$STICK_CHECK_LINES"
} >> "$TC_RUN/report-final.txt"
final_screen_and_poweroff "$TC_RUN/report-final.txt" "$FINAL_SECONDS" "$FINAL_WARNING"
exit 0
