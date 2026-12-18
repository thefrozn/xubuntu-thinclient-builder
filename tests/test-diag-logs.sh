#!/bin/bash
# Tests fuer die Diagnose-Logs auf dem Stick (laeuft in Git Bash, ohne Root):
#   A. sanitize_log: Hashes, private Schluessel, Passwort-Felder werden entfernt, Rest bleibt
#   B. collect_diag_logs: Ordneraufbau, Installer-Logs komplett, Systeminfo, FAT-Namen, Binaerdateien
#   C. check_secrets: was der Filter nicht erkennt (Schluessel-Inhalt), wird per grep gefunden
#      und die Datei geloescht
#   D. Abbruch in early.sh (Hostname noch unbekannt, Stick inzwischen ausgehaengt):
#      error.sh haengt neu ein, legt reports/_unbekannt-<Datum>/logs/ mit FEHLER.txt an,
#      Bildschirm nennt den Ordner
# Aufruf: bash tests/test-diag-logs.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPTS="$ROOT/src/payload/scripts"
W="$(mktemp -d)"
trap '[ -n "${KEEP:-}" ] && echo "W=$W" || rm -rf "$W"' EXIT
FAIL=0
ok()   { echo "OK   $1"; }
bad()  { echo "FAIL $1"; FAIL=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 -> '$3' (erwartet '$2')"; fi; }
has()   { if grep -qF -- "$2" "$3" 2>/dev/null; then ok "$1"; else bad "$1 (fehlt: '$2' in ${3#$W/})"; fi; }
hasnt() { if grep -qF -- "$2" "$3" 2>/dev/null; then bad "$1 (unerwartet: '$2' in ${3#$W/})"; else ok "$1"; fi; }
# Keine Geheimnisse irgendwo im Ordner (rekursiv)
clean() {
    local hits
    hits="$(grep -rlE -e '\$(1|2a|2b|2y|5|6|7|y|gy)\$[./A-Za-z0-9]' -e '-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----' \
            -e 'geheim123' -e 'S3cretT0ken' -e "$KEYBODY" "$2" 2>/dev/null)"
    [ -z "$hits" ] && ok "$1" || bad "$1: $hits"
}
ADMIN_HASH='$6$rounds=5000$saltsalt$Adm1nHashWertABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefghijklmn'
USER_HASH='$y$j9T$saltsaltsalt$UserHashWertABCDEFGHIJKLMNOPQRSTUVWXYZ012'
KEYBODY='b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW'

# ---------------------------------------------------------------------------
export TC_RUN="$W/run" TC_DATA="$W/data"
mkdir -p "$TC_RUN" "$TC_DATA"
# shellcheck disable=SC1091
. "$SCRIPTS/common.sh"
TC_LOG="$W/test.log"

echo "--- A. sanitize_log ---"
cat > "$W/in.txt" <<EOF
normale Zeile bleibt
TC_ADMIN_HASH='$ADMIN_HASH'
usermod -p $USER_HASH user
  password: "$ADMIN_HASH"
{"passwd": "geheim123", "name": "admin"}
hashed_passwd=$ADMIN_HASH
token: S3cretT0ken
PasswordAuthentication no
tests passed: 5
-----BEGIN OPENSSH PRIVATE KEY-----
$KEYBODY
AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
-----END OPENSSH PRIVATE KEY-----
nach dem Schluessel
tailscale up --auth-key=tskey-auth-kGEHEIM123CNTRL-abcDEF ok
{"key": "-----BEGIN OPENSSH PRIVATE KEY-----\\n$KEYBODY\\n-----END OPENSSH PRIVATE KEY-----\\n"}
letzte Zeile
EOF
sanitize_log "$W/in.txt" "$W/out.txt"
clean "keine Geheimnisse mehr" "$W/out.txt"
has   "normale Zeile bleibt"           "normale Zeile bleibt" "$W/out.txt"
has   "Hash ersetzt"                    "TC_ADMIN_HASH='<HASH ENTFERNT>'" "$W/out.txt"
has   "Hash im Befehl ersetzt"          "usermod -p <HASH ENTFERNT> user" "$W/out.txt"
has   "JSON-Passwort ersetzt"           '"passwd": <ENTFERNT>' "$W/out.txt"
has   "Name bleibt"                     '"name": "admin"' "$W/out.txt"
has   "Token ersetzt"                   "token: <ENTFERNT>" "$W/out.txt"
has   "sshd-Option bleibt"              "PasswordAuthentication no" "$W/out.txt"
has   "'passed: 5' bleibt"              "tests passed: 5" "$W/out.txt"
has   "Schluesselblock ersetzt"         "<PRIVATER SCHLUESSEL ENTFERNT>" "$W/out.txt"
has   "Zeile nach Block bleibt"         "nach dem Schluessel" "$W/out.txt"
has   "einzeiliger Schluessel ersetzt"  '{"key": "<PRIVATER SCHLUESSEL ENTFERNT>' "$W/out.txt"
has   "Dateiende bleibt"                "letzte Zeile" "$W/out.txt"
has   "Tailscale-Key ersetzt"          "--auth-key=<TAILSCALE-KEY ENTFERNT> ok" "$W/out.txt"

# ---------------------------------------------------------------------------
echo "--- B. collect_diag_logs (Erfolg) ---"
B="$W/bin"; mkdir -p "$B"
stub() { printf '#!/bin/bash\n%s\n' "$2" > "$B/$1"; chmod +x "$B/$1"; }
stub journalctl "echo 'Dez 05 subiquity: password: geheim123'; echo 'Dez 05 curtin: hash $ADMIN_HASH'; echo 'Dez 05 normal'"
stub dmesg      "echo '[    1.0] Linux version 6.x'"
stub lsblk      'case "$*" in *PKNAME*) ;; *) echo "sda 64G disk sata"; echo "sdb 16G disk usb" ;; esac'
stub blkid      'echo "/dev/sdb2: LABEL=\"TCDATA\" TYPE=\"vfat\""'
stub lspci      "echo '00:02.0 VGA compatible controller'"
stub lsusb      "echo 'Bus 001 Device 002: ID 0781:5567 SanDisk'"
stub free       "echo 'Mem: 8Gi'"
stub ip         "echo '2: eth0: <BROADCAST> inet 10.0.0.5/24'"
export PATH="$B:$PATH"

IL="$W/var-log-installer"; mkdir -p "$IL/curtin-install" "$IL/block"
echo "subiquity normal" > "$IL/subiquity-server-debug.log"
printf 'autoinstall:\n  identity:\n    username: tcsetup\n    password: "%s"\n' "$ADMIN_HASH" > "$IL/autoinstall-user-data"
printf 'curtin\n-----BEGIN RSA PRIVATE KEY-----\n%s\n-----END RSA PRIVATE KEY-----\nweiter\n' "$KEYBODY" > "$IL/curtin-install/subiquity-curthooks.conf"
echo "cloud-init passwd=geheim123 ok" > "$IL/cloud-init.log"
echo "doppelpunkt" > "$IL/block/probe:data.json"
printf '\x00\x01\x02binaer' > "$IL/block/disk.img"
VL="$W/var-log"; mkdir -p "$VL"; echo "live cloud-init" > "$VL/cloud-init.log"
export TC_INSTALLER_LOGDIR="$IL" TC_VARLOG="$VL"
mkdir -p "$TC_LOGS_RAM"
echo "2026-12-05 10:00:00 [late.sh] SCHRITT START: SSH" > "$TC_LOGS_RAM/late.log"
echo "+ 1733400000.1 late.sh:120: in_target usermod -p '$ADMIN_HASH' admin" > "$TC_LOGS_RAM/late.trace.log"
TC_ADMIN_HASH="$ADMIN_HASH"; TC_USER_HASH="$USER_HASH"
L="$W/stick/reports/tc-test/logs"
collect_diag_logs "$L" ok 2>/dev/null
for d in skripte installer system; do [ -d "$L/$d" ] && ok "Ordner logs/$d" || bad "Ordner logs/$d fehlt"; done
[ ! -e "$L/FEHLER.txt" ] && ok "Erfolg: keine FEHLER.txt" || bad "FEHLER.txt bei Erfolg"
has   "Skript-Log kopiert"              "SCHRITT START: SSH" "$L/skripte/late.log"
has   "Trace kopiert, Hash entfernt"    "usermod -p '<HASH ENTFERNT>' admin" "$L/skripte/late.trace.log"
has   "Installer-Log kopiert"           "subiquity normal" "$L/installer/subiquity-server-debug.log"
has   "autoinstall-user-data gefiltert" 'password: <ENTFERNT>' "$L/installer/autoinstall-user-data"
has   "Unterordner kopiert, Schluessel entfernt" "<PRIVATER SCHLUESSEL ENTFERNT>" "$L/installer/curtin-install/subiquity-curthooks.conf"
has   "Text nach Schluessel bleibt"     "weiter" "$L/installer/curtin-install/subiquity-curthooks.conf"
[ -f "$L/installer/block/probe_data.json" ] && ok "FAT-tauglicher Name (: -> _)" || bad "probe:data.json nicht umbenannt"
has   "Binaerdatei nur aufgelistet"     "block/disk.img" "$L/installer/_binaerdateien-nicht-kopiert.txt"
has   "cloud-init der Live-Sitzung"     "live cloud-init" "$L/installer/cloud-init-live-system/cloud-init.log"
has   "journalctl -b"                   "Dez 05 normal" "$L/system/journal.log"
has   "journal gefiltert"               "password: <ENTFERNT>" "$L/system/journal.log"
has   "dmesg"                           "Linux version" "$L/system/dmesg.log"
for f in lsblk blkid ip-a lspci lsusb cpuinfo free; do
    [ -s "$L/system/$f.txt" ] && ok "Systeminfo $f.txt" || bad "Systeminfo $f.txt fehlt"
done
has   "Exit-Code notiert"               "# Exit 0" "$L/system/lsblk.txt"
has   "Geheimnis-Pruefung OK"           "OK - keine Passwort-Hashes" "$L/PRUEFUNG-GEHEIMNISSE.txt"
clean "logs/ komplett ohne Geheimnisse" "$L"

# ---------------------------------------------------------------------------
echo "--- C. check_secrets findet, was der Filter nicht kennt ---"
RD="$W/stick/reports/tc-test"; TC_REPORT_DIR="$RD"
printf -- '-----BEGIN OPENSSH PRIVATE KEY-----\n%s\n-----END OPENSSH PRIVATE KEY-----\n' "$KEYBODY" > "$RD/admin_ed25519"
echo "irgendwo: $KEYBODY" > "$L/installer/leck.log"           # Schluessel-Inhalt ohne BEGIN-Zeile
printf 'x %s y\n' "${ADMIN_HASH#\$6\$}" > "$L/system/hash-ohne-praefix.txt"   # unvollstaendig -> kein Treffer
check_secrets "$L" 2>/dev/null
[ ! -e "$L/installer/leck.log" ] && ok "Datei mit Schluessel-Inhalt geloescht" || bad "leck.log noch da"
has   "Ergebnis nennt die Datei"         "installer/leck.log" "$L/PRUEFUNG-GEHEIMNISSE.txt"
has   "Warnung im Log"                   "Geheimnis in Log gefunden - Datei entfernt: installer/leck.log" "$TC_LOG"
[ -e "$L/installer/subiquity-server-debug.log" ] && ok "andere Dateien bleiben" || bad "zu viel geloescht"
echo "x $ADMIN_HASH" > "$L/system/exakt.txt"
check_secrets "$L" 2>/dev/null
[ ! -e "$L/system/exakt.txt" ] && ok "exakter Admin-Hash gefunden und Datei geloescht" || bad "exakt.txt noch da"
unset TC_REPORT_DIR

echo "--- C2. check_secrets: gespeichertes RDP-Passwort (automatische Anmeldung) ---"
RPW='Rdp-Geheim#77'; RPW64="$(printf '%s' "$RPW" | base64 | tr -d '\n')"
mkdir -p "$TC_DATA/autoinstall"; printf '%s\n' "$RPW64" > "$TC_DATA/autoinstall/rdp-autologin"
echo "xfreerdp /p:$RPW" > "$L/system/rdp-klar.txt"
echo "datei: $RPW64" > "$L/system/rdp-b64.txt"
check_secrets "$L" 2>/dev/null
[ ! -e "$L/system/rdp-klar.txt" ] && ok "Klartext-Passwort gefunden, Datei geloescht" || bad "rdp-klar.txt noch da"
[ ! -e "$L/system/rdp-b64.txt" ] && ok "Base64-Passwort gefunden, Datei geloescht" || bad "rdp-b64.txt noch da"
[ -e "$L/installer/subiquity-server-debug.log" ] && ok "andere Dateien bleiben" || bad "zu viel geloescht"
# Kaputte Datei (base64 -d scheitert) darf keine leere Musterzeile erzeugen -> sonst alles geloescht
printf '%%%%\n' > "$TC_DATA/autoinstall/rdp-autologin"
check_secrets "$L" 2>/dev/null
[ -e "$L/installer/subiquity-server-debug.log" ] && ok "kaputte Passwortdatei loescht nicht alles" || bad "alles geloescht (leere Musterzeile)"
rm -f "$TC_DATA/autoinstall/rdp-autologin"

# ---------------------------------------------------------------------------
echo "--- D. Abbruch in early.sh -> error.sh (Stick neu einhaengen, _unbekannt-<Datum>) ---"
R2="$W/run2"; D2="$W/data2"; mkdir -p "$R2/scripts" "$D2/autoinstall"
cp "$SCRIPTS"/*.sh "$R2/scripts/"
printf "TC_ADMIN_HASH='%s'\nTC_USER_HASH='%s'\nTC_RDP_SERVER='rds'\n" "$ADMIN_HASH" "$USER_HASH" > "$D2/autoinstall/thinclient.conf"
echo b1 > "$D2/autoinstall/build-id"
touch "$W/mounted"
stub mountpoint "[ -e '$W/mounted' ]"
stub mount      "echo \"MOUNT \$*\" >> '$W/events'; touch '$W/mounted'"
stub findmnt    "[ -e '$W/mounted' ] || exit 1; case \"\$*\" in *SOURCE*) echo /dev/sdb2 ;; *) echo '$D2' ;; esac"
stub umount     "echo UMOUNT >> '$W/events'; rm -f '$W/mounted'"
stub blkid      'case "$*" in *LABEL=TCDATA*) echo /dev/sdb2 ;; *) echo "/dev/sdb2: LABEL=\"TCDATA\"" ;; esac'
E2=(TC_RUN="$R2" TC_DATA="$D2" TC_TTY="$W/tty2" TC_INSTALLER_LOGDIR="$IL" TC_VARLOG="$VL")
: > "$W/tty2"
env "${E2[@]}" bash "$R2/scripts/early.sh" > "$W/early.out" 2>&1; rc=$?
check "early.sh bricht ab" 1 "$rc"
has   "Grund gemerkt"                   "Datentraeger der Daten-Partition nicht ermittelbar." "$R2/fail-reason"
has   "Schritt gemerkt"                 "early.sh: Stick pruefen" "$R2/fail-step"
has   "Verbose-Log: Schritt-Start"      "SCHRITT START: Stick pruefen" "$R2/logs/early.log"
has   "Verbose-Log: Schritt-Ende mit Exit" "SCHRITT ENDE : Stick pruefen (Exit 1" "$R2/logs/early.log"
has   "Verbose-Log: Skript-Ende mit Exit" "SKRIPT ENDE: early.sh Exit 1" "$R2/logs/early.log"
[ -s "$R2/logs/early.trace.log" ] && ok "Trace geschrieben" || bad "kein Trace"
rm -f "$W/mounted"                       # Stick inzwischen ausgehaengt
env "${E2[@]}" bash "$R2/scripts/error.sh" > "$W/error.out" 2>&1; rc=$?
check "error.sh endet mit 0" 0 "$rc"
has   "Stick neu eingehaengt"           "MOUNT -o rw,flush /dev/sdb2 $D2" "$W/events"
U="$(ls -d "$D2"/reports/_unbekannt-* 2>/dev/null | head -n1)"
[ -n "$U" ] && ok "Ordner reports/$(basename "$U")" || bad "kein _unbekannt-Ordner"
[[ "$(basename "$U")" =~ ^_unbekannt-[0-9]{8}-[0-9]{6}$ ]] && ok "Name _unbekannt-<Datum-Uhrzeit>" || bad "Name: $(basename "$U")"
F="$U/logs/FEHLER.txt"
has   "FEHLER.txt: Schritt"             "Schritt       : early.sh: Stick pruefen" "$F"
has   "FEHLER.txt: Grund"               "Grund         : Datentraeger der Daten-Partition nicht ermittelbar." "$F"
has   "FEHLER.txt: letzte Logzeilen"    "=== Letzte 200 Zeilen aus early.log ===" "$F"
has   "FEHLER.txt: Inhalt early.log"    "SCHRITT START: Stick pruefen" "$F"
n=$(sed -n '/=== Letzte 200 Zeilen/,$p' "$F" | wc -l); [ "$n" -le 201 ] && ok "hoechstens 200 Logzeilen ($((n - 1)))" || bad "$n Zeilen"
[ "$(ls -p "$U/logs" | grep -v / | head -n1)" = "FEHLER.txt" ] && ok "FEHLER.txt ist die oberste Datei" || bad "Reihenfolge: $(ls -p "$U/logs" | tr '\n' ' ')"
has   "early-Log auf dem Stick"         "SKRIPT ENDE: early.sh Exit 1" "$U/logs/skripte/early.log"
has   "error-Log auf dem Stick"         "SCHRITT START: Diagnose-Logs" "$U/logs/skripte/error.log"
[ -s "$U/logs/skripte/early.trace.log" ] && ok "early-Trace auf dem Stick" || bad "early-Trace fehlt"
has   "Installer-Logs auch bei fruehem Abbruch" "subiquity normal" "$U/logs/installer/subiquity-server-debug.log"
has   "journal auch bei fruehem Abbruch" "Dez 05 normal" "$U/logs/system/journal.log"
KEYBODY="kein-schluessel-vorhanden-xxxxxxxxxxxxxxxx"
clean "keine Geheimnisse (Trace enthielt die Konfiguration mit Hashes)" "$U"
has   "Pruefung OK"                     "OK - keine Passwort-Hashes" "$U/logs/PRUEFUNG-GEHEIMNISSE.txt"
has   "status.txt verweist auf FEHLER.txt" "Zuerst logs/FEHLER.txt lesen." "$U/status.txt"
has   "Bildschirm: Ordner der Logs"     "reports/$(basename "$U")/logs/" "$W/tty2"
has   "Bildschirm: FEHLER.txt lesen"    "Zuerst FEHLER.txt in diesem Ordner lesen." "$W/tty2"
has   "danach ausgehaengt"              "UMOUNT" "$W/events"

echo
[ "$FAIL" = 0 ] && echo "Alle Tests bestanden" || echo "TESTS FEHLGESCHLAGEN"
exit "$FAIL"
