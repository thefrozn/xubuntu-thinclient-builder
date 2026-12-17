#!/bin/bash
# Ablauftest fuer src/payload/kiosk/kiosk.sh mit Attrappen (zenity, xfreerdp3, ip, vpn ...).
# Prueft beide Varianten: mit Cisco (erst VPN, dann RDP) und ohne Cisco (Netzwerk + TCP-Port,
# dann RDP), inkl. Zeitlimit/erneutem Versuch und Endlosschleife (--loop).
# Laeuft in Git Bash; fuer "erreichbar" startet der Test einen TCP-Listener per PowerShell
# (unter Linux per python3, falls vorhanden).
# Aufruf: bash tests/test-kiosk.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KIOSK="$ROOT/src/payload/kiosk/kiosk.sh"
W="$(mktemp -d)"
LPID=""
cleanup() { [ -n "$LPID" ] && kill "$LPID" 2>/dev/null; rm -rf "$W"; }
trap cleanup EXIT

FAIL=0
ok()   { echo "OK   $1"; }
bad()  { echo "FAIL $1"; FAIL=1; }
has()   { if grep -qF -- "$2" "$3" 2>/dev/null; then ok "$1"; else bad "$1 (fehlt: '$2')"; fi; }
hasnt() { if grep -qF -- "$2" "$3" 2>/dev/null; then bad "$1 (unerwartet: '$2')"; else ok "$1"; fi; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (erwartet '$2', ist '$3')"; fi; }

# ---- Attrappen ---------------------------------------------------------------
B="$W/bin"; mkdir -p "$B"
CALLS="$W/calls"
stub() { printf '#!/bin/bash\n%s\n' "$2" > "$B/$1"; chmod +x "$B/$1"; }
stub zenity 'echo "zenity $*" >> "'"$CALLS"'"
case "$*" in
  *--password*--username*)  # Anmeldedialog; mit drop-on-login faellt der 2. Server waehrend der Eingabe aus
                 if [ -e "'"$W"'/drop-on-login" ]; then touch "'"$W"'/stop2"; sleep 2; fi
                 if [ -e "'"$W"'/full-empty" ]; then printf "anna|\n"; else printf "anna|geh|eim\n"; fi ;;
  *--password*)  # nur Passwort (Benutzer bekannt); zmode: pw (Standard) | other | cancel
                 case "$(cat "'"$W"'/zmode" 2>/dev/null)" in
                   other)  echo "Anderer Benutzer"; exit 1 ;;
                   cancel) exit 1 ;;
                   empty)  echo "" ;;
                   *)      echo "nur-pw!" ;;
                 esac ;;
  *--question*) [ -e "'"$W"'/zno" ] && exit 1 ;;
  *--progress*) cat >/dev/null ;;           # bleibt offen, bis kiosk.sh es beendet
esac
exit 0'
# Exit-Code von xfreerdp3 aus $W/rdp-rc (Standard 0)
stub xfreerdp3 'echo "xfreerdp3 $* stdin:$(tr "\n" " " <&3)stdinleer:$([ -z "$(cat)" ] && echo ja)" >> "'"$CALLS"'"; if [ -e "'"$W"'/cert-changed" ]; then echo "!!!Certificate for 127.0.0.1:53389 (RDP-Server) has changed!!!"; exit 143; fi; exit "$(cat "'"$W"'/rdp-rc" 2>/dev/null || echo 0)"'
stub remmina   'echo "remmina $*" >> "'"$CALLS"'"; exit 0'
# Netzwerk "steht", sobald $W/net existiert
stub ip 'if [ -e "'"$W"'/net" ]; then echo "default via 10.0.0.1 dev eth0"; fi'
stub flock 'exit 0'
stub sudo  'echo "sudo $*" >> "'"$CALLS"'"'
stub xset  'exit 0'
stub gio   'echo "gio $*" >> "'"$CALLS"'"'
stub xdg-user-dir 'echo "$HOME/Schreibtisch"'
stub pgrep 'exit 1'
stub id 'case "$1" in -un) echo user ;; -u) echo 1000 ;; *) echo "uid=1000(user)" ;; esac'
export PATH="$B:$PATH"

# Cisco-Attrappe: vpn state -> Connected
CB="$W/cisco"; mkdir -p "$CB/bin"
printf '#!/bin/bash\necho "vpn $*" >> "%s"\necho "  >> state: Connected"\n' "$CALLS" > "$CB/bin/vpn"
printf '#!/bin/bash\necho "vpnui" >> "%s"\n' "$CALLS" > "$CB/bin/vpnui"
chmod +x "$CB/bin/vpn" "$CB/bin/vpnui"

export TC_KIOSK_LIB="$ROOT/src/payload/kiosk" XDG_RUNTIME_DIR="$W/xdg"
mkdir -p "$XDG_RUNTIME_DIR"

# ---- TCP-Listener (RDP-Server-Attrappe) ---------------------------------------
PORT=53389
start_listener() {
    if command -v python3 >/dev/null 2>&1 && python3 -c 'import socket' 2>/dev/null && [ "$(uname -s)" = Linux ]; then
        python3 -c "import socket,time
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1',$PORT)); s.listen(50)
while True:
    c,_=s.accept(); c.close()" &
    else
        powershell.exe -NoProfile -Command "\$l=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$PORT); \$l.Start(); \$t=[DateTime]::Now.AddSeconds(900); while([DateTime]::Now -lt \$t){ if(\$l.Pending()){ \$l.AcceptTcpClient().Close() } else { Start-Sleep -Milliseconds 50 } }; \$l.Stop()" &
    fi
    LPID=$!
    for _ in $(seq 1 60); do timeout 1 bash -c "exec 3<>/dev/tcp/127.0.0.1/$PORT" 2>/dev/null && return 0; sleep 0.5; done
    echo "Listener startet nicht"; exit 1
}
# Zweiter Listener auf PORT2, der aufhoert, sobald $W/stop2 existiert (Server faellt aus)
PORT2=53390
start_listener2() {
    rm -f "$W/stop2"
    if command -v python3 >/dev/null 2>&1 && python3 -c 'import socket' 2>/dev/null && [ "$(uname -s)" = Linux ]; then
        python3 -c "import socket,os
s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(('127.0.0.1',$PORT2)); s.listen(50); s.settimeout(0.1)
while not os.path.exists('$W/stop2'):
    try:
        c,_=s.accept(); c.close()
    except socket.timeout:
        pass
s.close()" &
    else
        local stop; stop="$(cygpath -w "$W/stop2")"
        powershell.exe -NoProfile -Command "\$l=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$PORT2); \$l.Start(); \$t=[DateTime]::Now.AddSeconds(60); while([DateTime]::Now -lt \$t -and -not (Test-Path '$stop')){ if(\$l.Pending()){ \$l.AcceptTcpClient().Close() } else { Start-Sleep -Milliseconds 50 } }; \$l.Stop()" &
    fi
    for _ in $(seq 1 60); do timeout 1 bash -c "exec 3<>/dev/tcp/127.0.0.1/$PORT2" 2>/dev/null && return 0; sleep 0.5; done
    echo "Listener 2 startet nicht"; exit 1
}

# ---- Testlauf ------------------------------------------------------------------
# run_kiosk <name> <cisco true|false> <rdp-server> <modus> [timeout] [zusatz-env ...]
run_kiosk() {
    local name="$1" cisco="$2" server="$3" mode="$4" to="${5:-30}"; shift 5
    export HOME="$W/home-$name"; mkdir -p "$HOME"
    : > "$CALLS"
    cat > "$W/conf-$name" <<EOF
TC_CISCO_ENABLED=$cisco
TC_VPN_ADDRESS=$([ "$cisco" = true ] && echo vpn.firma.de)
TC_RDP_SERVER=$server
TC_RDP_DOMAIN=FIRMA
TC_RDP_CLIENT=freerdp
EOF
    [ -n "${KCONF_EXTRA:-}" ] && printf '%s\n' "$KCONF_EXTRA" >> "$W/conf-$name"
    rm -f "$XDG_RUNTIME_DIR"/thinclient-auto-*
    local t0; t0=$(date +%s)
    env TC_KIOSK_CONF="$W/conf-$name" "$@" timeout "$to" bash "$KIOSK" "$mode"
    RC=$?; DUR=$(( $(date +%s) - t0 ))
    LOG="$HOME/.cache/thinclient-kiosk.log"
}

start_listener
touch "$W/net"

echo "--- OHNE Cisco: Server erreichbar ---"
run_kiosk a false "127.0.0.1:$PORT" --once 30 TC_KIOSK_CISCO_BASE="$CB"
has   "RDP gestartet mit Server und Port"      "xfreerdp3 /args-from:fd:3 stdin:/v:127.0.0.1:$PORT" "$CALLS"
has   "stdin leer (/dev/null): Zertifikats-Rueckfrage haengt nicht" "stdinleer:ja" "$CALLS"
has   "Vollbild ueber alle Monitore"            "/f /multimon" "$CALLS"
has   "Domaene gesetzt"                         "/d:FIRMA" "$CALLS"
hasnt "Passwort NICHT in der Kommandozeile"     "xfreerdp3 /p:" "$CALLS"
has   "Anmeldedialog: zenity --password --username (Enter schickt ab)" "zenity --password --username" "$CALLS"
has   "Server im Dialogtitel"                   "--title=Firmen-PC: 127.0.0.1" "$CALLS"
has   "Benutzer am ersten | getrennt"           "/u:anna " "$CALLS"
has   "Passwort darf | enthalten"               "/p:geh|eim " "$CALLS"
hasnt "kein Cisco-Aufruf (vpn)"                 "vpn " "$CALLS"
hasnt "kein Cisco-Fenster (vpnui)"              "vpnui" "$CALLS"
has   "Log: erreichbar"                         "RDP-Server 127.0.0.1:$PORT erreichbar" "$LOG"
has   "Log: Cisco nein"                         "Cisco: nein" "$LOG"

echo "--- OHNE Cisco: Server nicht erreichbar (Zeitlimit 4 s) ---"
run_kiosk b false "127.0.0.1:1" --once 30 TC_RDP_WAIT=4
hasnt "kein RDP-Start"                          "xfreerdp3" "$CALLS"
has   "Wartefenster gezeigt"                    "Warte auf Firmen-PC (127.0.0.1, Port 1)" "$CALLS"
has   "Fehlermeldung nach Zeitlimit"            "ist nicht erreichbar" "$CALLS"
has   "Log: Zeitlimit"                          "nach 4 s nicht erreichbar" "$LOG"
[ "$DUR" -ge 4 ] && [ "$DUR" -le 15 ] && ok "--once endet nach Zeitlimit ($DUR s)" || bad "--once Dauer $DUR s"

echo "--- OHNE Cisco: Netzwerk erst nach 4 s da ---"
# (127.0.0.1 ist auch ohne Netzwerk erreichbar -> hier geschlossener Port, geprueft wird der
#  Wechsel der Wartemeldung, sobald die Standardroute da ist)
rm -f "$W/net"; ( sleep 4; touch "$W/net" ) &
run_kiosk c false "127.0.0.1:1" --once 60 TC_RDP_WAIT=12
has   "Wartefenster Netzwerk"                   "Warte auf Netzwerk" "$CALLS"
has   "danach Wartefenster Firmen-PC"           "Netzwerk steht. Warte auf Firmen-PC" "$CALLS"
has   "Log: Reihenfolge Netzwerk -> Server"     "Netzwerk steht" "$LOG"
touch "$W/net"

echo "--- OHNE Cisco: Standardport 3389 ---"
run_kiosk d false "rds01.example.invalid" --once 30 TC_RDP_WAIT=2
has   "Port 3389 verwendet"                     "Port 3389" "$CALLS"

echo "--- OHNE Cisco: erneuter Versuch im Loop, bis Server erreichbar ---"
# Server erst nicht erreichbar (anderer Port), Konfiguration zeigt aber auf den Listener-Port
# -> hier: Listener laeuft; Loop muss RDP mehrfach starten (Neustart nach Abmeldung)
run_kiosk e false "127.0.0.1:$PORT" --loop 12
n=$(grep -c '^xfreerdp3' "$CALLS")
[ "$n" -ge 2 ] && ok "Loop: RDP nach Ende erneut gestartet ($n x in 12 s)" || bad "Loop: nur $n RDP-Starts"
[ -f "$HOME/Schreibtisch/Firmen-PC.desktop" ] && ok "Firmen-PC.desktop vorhanden" || bad "Firmen-PC.desktop fehlt"
has   "Verknuepfung ruft kiosk.sh --once"       "Exec=/usr/local/lib/thinclient/kiosk.sh --once" "$HOME/Schreibtisch/Firmen-PC.desktop"
[ ! -e "$HOME/.anyconnect" ] && [ ! -e "$HOME/.cisco" ] && ok "keine Cisco-Einstellungen ohne Cisco" || bad "Cisco-Einstellungen angelegt"

echo "--- OHNE Cisco: Loop, Server faellt aus -> Meldung, neuer Versuch ---"
run_kiosk f false "127.0.0.1:1" --loop 30 TC_RDP_WAIT=3 TC_RDP_RETRY=1
n=$(grep -c 'ist nicht erreichbar' "$CALLS")
[ "$n" -ge 2 ] && ok "Loop: nach Zeitlimit automatisch neuer Versuch ($n Meldungen)" || bad "Loop: nur $n Versuche"

echo "--- OHNE Cisco, --loop: Server faellt waehrend der Anmeldung aus -> sofort wieder Warten ---"
start_listener2; touch "$W/drop-on-login"
run_kiosk f2 false "127.0.0.1:$PORT2" --loop 14 TC_RDP_WAIT=60
rm -f "$W/drop-on-login"
hasnt "kein RDP-Start zum ausgefallenen Server"  "xfreerdp3" "$CALLS"
has   "Log: beim Verbinden nicht erreichbar"     "beim Verbinden nicht erreichbar" "$LOG"
n=$(grep -c 'Warte auf Firmen-PC' "$CALLS")
[ "$n" -ge 1 ] && ok "danach sofort wieder Wartefenster ($n x)" || bad "kein neues Wartefenster ($n x)"
hasnt "keine Extra-Fehlermeldung im Loop ohne Cisco" "ist nicht erreichbar" "$CALLS"

echo "--- OHNE Cisco, --once (Desktop-Symbol): Server faellt waehrend der Anmeldung aus -> Meldung ---"
start_listener2; touch "$W/drop-on-login"
run_kiosk f3 false "127.0.0.1:$PORT2" --once 20
rm -f "$W/drop-on-login"
hasnt "kein RDP-Start"                          "xfreerdp3" "$CALLS"
has   "Meldung nicht erreichbar"                "ist nicht erreichbar" "$CALLS"
has   "Hinweis Netzwerkkabel"                   "Bitte Netzwerkkabel prüfen" "$CALLS"
has   "Hinweis spaeter erneut"                  "Bitte später erneut versuchen" "$CALLS"

echo "--- RDP-Anmeldung: Benutzername merken ---"
KCONF_EXTRA="TC_RDP_LOGIN=remember"
run_kiosk m1 false "127.0.0.1:$PORT" --once 30
has   "1. Mal: voller Dialog"                   "zenity --password --username" "$CALLS"
has   "Benutzer gemerkt"                        "anna" "$HOME/.config/thinclient/rdp-benutzer"
run_kiosk m1 false "127.0.0.1:$PORT" --once 30
hasnt "2. Mal: kein voller Dialog"              "zenity --password --username" "$CALLS"
has   "2. Mal: Benutzer im Titel"               "Anmelden als anna" "$CALLS"
has   "2. Mal: Knopf Anderer Benutzer"          "--extra-button=Anderer Benutzer" "$CALLS"
has   "2. Mal: gemerkter Benutzer + Passwort"   "/u:anna /p:nur-pw! " "$CALLS"
echo other > "$W/zmode"
run_kiosk m1 false "127.0.0.1:$PORT" --once 30
has   "Anderer Benutzer -> voller Dialog"       "zenity --password --username" "$CALLS"
echo cancel > "$W/zmode"
run_kiosk m1 false "127.0.0.1:$PORT" --once 30
hasnt "Abbrechen -> kein RDP"                   "xfreerdp3" "$CALLS"
echo empty > "$W/zmode"
run_kiosk m1 false "127.0.0.1:$PORT" --once 30
hasnt "leeres Passwort -> kein RDP (Kontosperre)" "xfreerdp3" "$CALLS"
has   "Log: kein Passwort"                      "Kein Passwort eingegeben" "$LOG"
rm -f "$W/zmode"; touch "$W/full-empty"
run_kiosk m3 false "127.0.0.1:$PORT" --once 30
hasnt "voller Dialog, leeres Passwort -> kein RDP" "xfreerdp3" "$CALLS"
rm -f "$W/full-empty"
echo 131 > "$W/rdp-rc"
run_kiosk m2 false "127.0.0.1:$PORT" --once 30
[ ! -e "$HOME/.config/thinclient/rdp-benutzer" ] && ok "Fehlgeschlagen -> nichts gemerkt" || bad "Benutzer trotz Fehler gemerkt"
has   "Fehlermeldung Benutzername/Passwort"     "Benutzername/Passwort prüfen" "$CALLS"
rm -f "$W/rdp-rc"

echo "--- RDP-Anmeldung: Benutzer fest ---"
KCONF_EXTRA="TC_RDP_LOGIN=fixed
TC_RDP_USER='FIRMA\\max'"
run_kiosk x1 false "127.0.0.1:$PORT" --once 30
hasnt "kein voller Dialog"                      "zenity --password --username" "$CALLS"
has   "Benutzer im Titel"                       'Anmelden als FIRMA\max' "$CALLS"
has   "fester Benutzer + Passwort"              '/u:FIRMA\max /p:nur-pw! ' "$CALLS"
hasnt "keine /d: bei DOM\\user"                  "/d:FIRMA" "$CALLS"
[ ! -e "$HOME/.config/thinclient/rdp-benutzer" ] && ok "fest: nichts gemerkt" || bad "fest: Benutzer gemerkt"

echo "--- RDP-Anmeldung: automatisch ---"
APW='Auto-Geheim|42'; printf '%s\n' "$(printf '%s' "$APW" | base64 | tr -d '\n')" > "$W/pwfile"
KCONF_EXTRA="TC_RDP_LOGIN=auto
TC_RDP_USER=max"
run_kiosk a1 false "127.0.0.1:$PORT" --once 30 TC_KIOSK_PWFILE="$W/pwfile"
hasnt "kein Anmeldedialog"                      "zenity --password" "$CALLS"
has   "verbindet mit gespeichertem Passwort"    "/u:max /p:$APW " "$CALLS"
has   "Log: automatische Anmeldung"             "als max (automatische Anmeldung)" "$LOG"
hasnt "Passwort nicht im Log"                   "$APW" "$LOG"
run_kiosk a2 false "127.0.0.1:$PORT" --loop 10 TC_KIOSK_PWFILE="$W/pwfile"
has   "nach Abmelden: erst Rueckfrage"          "zenity --question" "$CALLS"
n=$(grep -c '^xfreerdp3' "$CALLS")
[ "$n" -ge 2 ] && ok "Loop: nach Klick erneut automatisch ($n x)" || bad "Loop: nur $n RDP-Starts"
echo 131 > "$W/rdp-rc"
run_kiosk a3 false "127.0.0.1:$PORT" --loop 10 TC_KIOSK_PWFILE="$W/pwfile"
n=$(grep -c 'automatische Anmeldung)' "$LOG")
[ "$n" -eq 1 ] && ok "Fehlschlag: nur EIN automatischer Versuch (Kontosperre)" || bad "$n automatische Versuche"
has   "Meldung: automatische Anmeldung fehlgeschlagen" "Automatische Anmeldung fehlgeschlagen" "$CALLS"
has   "danach Passwortdialog fuer max"          "Anmelden als max" "$CALLS"
rm -f "$W/rdp-rc"
run_kiosk a4 false "127.0.0.1:$PORT" --once 30 TC_KIOSK_PWFILE="$W/gibtsnicht"
has   "Passwortdatei fehlt -> Dialog fuer max"  "Anmelden als max" "$CALLS"
has   "Log: Passwortdatei fehlt"                "Passwortdatei fehlt" "$LOG"

echo "--- RDP-Anmeldung mit Remmina: Benutzer fest im Profil ---"
KCONF_EXTRA="TC_RDP_CLIENT=remmina
TC_RDP_LOGIN=fixed
TC_RDP_USER=max"
run_kiosk r1 false "127.0.0.1:$PORT" --once 30
has   "Remmina-Profil: Benutzer vorbelegt"      "username=max" "$HOME/.local/share/remmina/firmen-pc.remmina"
has   "Remmina-Profil: Passwort leer"           "password=" "$HOME/.local/share/remmina/firmen-pc.remmina"
KCONF_EXTRA="TC_RDP_CLIENT=remmina
TC_RDP_LOGIN=fixed
TC_RDP_USER='FIRMA\\max'"
run_kiosk r2 false "127.0.0.1:$PORT" --once 30
has   "Remmina-Profil: FIRMA\\max -> Benutzer"  "username=max" "$HOME/.local/share/remmina/firmen-pc.remmina"
has   "Remmina-Profil: FIRMA\\max -> Domaene"   "domain=FIRMA" "$HOME/.local/share/remmina/firmen-pc.remmina"
hasnt "Remmina-Profil: kein roher Backslash"    'FIRMA\' "$HOME/.local/share/remmina/firmen-pc.remmina"
unset KCONF_EXTRA

echo "--- FreeRDP: Server-Zertifikat geaendert ---"
PEM_REL=".config/freerdp/server/127.0.0.1_$PORT.pem"
mkdir -p "$W/home-c1/$(dirname "$PEM_REL")"; echo alt > "$W/home-c1/$PEM_REL"
touch "$W/cert-changed"
run_kiosk c1 false "127.0.0.1:$PORT" --once 30
has   "Frage nach neuem Zertifikat"             "Sicherheitszertifikat des Firmen-PCs hat sich geändert" "$CALLS"
hasnt "keine falsche Passwort-Meldung"          "Benutzername/Passwort prüfen" "$CALLS"
missing_file() { [ -e "$2" ] && bad "$1 (sollte fehlen: $2)" || ok "$1"; }
missing_file "angenommen -> altes Zertifikat geloescht" "$W/home-c1/$PEM_REL"
has   "Log: angenommen"                         "Neues Zertifikat angenommen" "$LOG"
mkdir -p "$W/home-c2/$(dirname "$PEM_REL")"; echo alt > "$W/home-c2/$PEM_REL"; touch "$W/zno"
run_kiosk c2 false "127.0.0.1:$PORT" --once 30
[ -e "$W/home-c2/$PEM_REL" ] && ok "abgelehnt -> Zertifikat bleibt" || bad "abgelehnt, aber Zertifikat geloescht"
has   "Log: abgelehnt"                          "Neues Zertifikat abgelehnt" "$LOG"
echo 'pw' | base64 > "$W/pwfile2"
KCONF_EXTRA="TC_RDP_LOGIN=auto
TC_RDP_USER=max"
run_kiosk c3 false "127.0.0.1:$PORT" --once 30 TC_KIOSK_PWFILE="$W/pwfile2"
missing_file "auto: nach Zertifikatswechsel nicht abgeschaltet" "$XDG_RUNTIME_DIR/thinclient-auto-aus"
hasnt "auto: keine Passwort-Meldung"            "Wurde das Windows-Passwort geändert" "$CALLS"
unset KCONF_EXTRA
rm -f "$W/cert-changed" "$W/zno" "$XDG_RUNTIME_DIR/thinclient-auto-pause"

echo "--- Nur-Lesen-Modus: nach erfolgreicher Anmeldung dauerhaft speichern ---"
echo "BOOT_IMAGE=/vmlinuz root=UUID=x ro rd.overlay=tmpfs:size=50%" > "$W/cmdline-ro"
echo "BOOT_IMAGE=/vmlinuz root=UUID=x ro quiet splash" > "$W/cmdline-rw"
run_kiosk p1 false "127.0.0.1:$PORT" --once 30 TC_KIOSK_CMDLINE="$W/cmdline-ro"
has   "Nur-Lesen: thinclient-persist aufgerufen" "sudo -n /usr/local/sbin/thinclient-persist" "$CALLS"
run_kiosk p2 false "127.0.0.1:$PORT" --once 30 TC_KIOSK_CMDLINE="$W/cmdline-rw"
hasnt "normal: kein sudo"                       "sudo" "$CALLS"
has   "Standard: Zertifikat pruefen (/cert:tofu)" "/cert:tofu" "$CALLS"

echo "--- Zertifikat NICHT pruefen (TC_RDP_CERT_IGNORE=true) ---"
KCONF_EXTRA="TC_RDP_CERT_IGNORE=true"
run_kiosk i1 false "127.0.0.1:$PORT" --once 30
has   "FreeRDP: /cert:ignore"                   "/cert:ignore" "$CALLS"
hasnt "FreeRDP: kein /cert:tofu"                "/cert:tofu" "$CALLS"
has   "Log: Zertifikat NICHT geprueft"          "Zertifikat: NICHT geprueft" "$LOG"
KCONF_EXTRA="TC_RDP_CLIENT=remmina
TC_RDP_CERT_IGNORE=true"
run_kiosk i2 false "127.0.0.1:$PORT" --once 30
has   "Remmina-Profil: cert_ignore=1"           "cert_ignore=1" "$HOME/.local/share/remmina/firmen-pc.remmina"
KCONF_EXTRA="TC_RDP_CLIENT=remmina"
run_kiosk i3 false "127.0.0.1:$PORT" --once 30
has   "Remmina-Profil Standard: cert_ignore=0"  "cert_ignore=0" "$HOME/.local/share/remmina/firmen-pc.remmina"
unset KCONF_EXTRA

echo "--- thinclient-rdpcert (Umschalter am Geraet) ---"
RC_SH="$ROOT/src/payload/scripts/thinclient-rdpcert.sh"
printf "TC_RDP_SERVER=x\nTC_RDP_CERT_IGNORE=false\n" > "$W/rc.conf"
echo "BOOT_IMAGE=/vmlinuz ro quiet" > "$W/rc-cmdline"
rcrun() { TC_RDPCERT_CONF="$W/rc.conf" TC_RDPCERT_CMDLINE="$W/rc-cmdline" TC_RDPCERT_BASE="$W/gibtsnicht" bash "$RC_SH" "$@" > "$W/rc.out" 2>&1; }
rcrun status; has "status: wird geprueft"         "wird geprueft" "$W/rc.out"
rcrun ignore; has "ignore: Wert true"             "TC_RDP_CERT_IGNORE=true" "$W/rc.conf"
has   "ignore: Warnung"                         "ACHTUNG" "$W/rc.out"
has   "ignore: andere Werte bleiben"            "TC_RDP_SERVER=x" "$W/rc.conf"
n=$(grep -c '^TC_RDP_CERT_IGNORE=' "$W/rc.conf"); [ "$n" = 1 ] && ok "ignore: Schalter genau einmal" || bad "Schalter $n mal"
rcrun status; has "status: NICHT geprueft"        "NICHT geprueft" "$W/rc.out"
( set -a; . "$W/rc.conf"; [ "$TC_RDP_CERT_IGNORE" = true ] ) && ok "Datei bleibt per Bash lesbar" || bad "Datei nicht lesbar"
rcrun check;  has "check: Wert false"             "TC_RDP_CERT_IGNORE=false" "$W/rc.conf"
printf "TC_RDP_SERVER=x\n" > "$W/rc.conf"; rcrun ignore
has   "fehlender Schalter wird ergaenzt"        "TC_RDP_CERT_IGNORE=true" "$W/rc.conf"
rcrun falsch; [ $? = 2 ] && ok "falscher Aufruf -> Code 2" || bad "falscher Aufruf nicht abgelehnt"

echo "--- thinclient-rdp (RDP-Einstellungen am Geraet, Knopf RDP der Uebersicht) ---"
RD_SH="$ROOT/src/payload/scripts/thinclient-rdp.sh"
RD="$W/rd"; mkdir -p "$RD/base/etc/thinclient" "$RD/etc"
printf "TC_CISCO_ENABLED=false\nTC_RDP_SERVER=alt.firma.local\nTC_RDP_DOMAIN=FIRMA\nTC_RDP_CLIENT=freerdp\nTC_RDP_LOGIN=remember\nTC_RDP_USER=''\nTC_RDP_CERT_IGNORE=false\n" > "$RD/tc.conf"
echo "BOOT_IMAGE=/vmlinuz ro quiet" > "$RD/cmdline"
rdrun() { TC_RDP_TEST=1 TC_RDP_CONF="$RD/tc.conf" TC_RDP_PWFILE="$RD/pw" TC_RDP_CMDLINE="$RD/cmdline" TC_RDP_BASE="$RD/gibtsnicht" bash "$RD_SH" "$@" > "$RD/out" 2>&1; }
rdval() { ( set -a; . "$RD/tc.conf"; eval "printf '%s' \"\$$1\"" ); }
rdrun status; has "status: Server"                 "RDP-Server    : alt.firma.local" "$RD/out"
has   "status: gemerkt"                          "Benutzername wird gemerkt" "$RD/out"
rdrun set server neu.firma.local:3390; check "Server mit Port gesetzt" "neu.firma.local:3390" "$(rdval TC_RDP_SERVER)"
rdrun set server 'x;reboot'; check "Server mit Sonderzeichen abgelehnt (Exit 1)" 1 $?
check "Server unveraendert" "neu.firma.local:3390" "$(rdval TC_RDP_SERVER)"
rdrun set domain -; check "Domaene geleert" "" "$(rdval TC_RDP_DOMAIN)"
rdrun set domain firma.local; check "Domaene gesetzt" "firma.local" "$(rdval TC_RDP_DOMAIN)"
rdrun set user 'FIRMA\Max Muster'; check "Benutzer mit Backslash und Leerzeichen" 'FIRMA\Max Muster' "$(rdval TC_RDP_USER)"
rdrun set user 'a"b'; check "Benutzer mit Anfuehrungszeichen abgelehnt" 1 $?
rdrun set login auto; check "Anmeldung auto" auto "$(rdval TC_RDP_LOGIN)"
has   "auto: Warnung"                            "ACHTUNG: Mit automatischer Anmeldung" "$RD/out"
has   "auto ohne Passwort: Hinweis"              "kein Passwort" "$RD/out"
rdrun set client remmina; check "Remmina bei auto abgelehnt" 1 $?
rdrun set login falsch; check "falsche Anmeldeart abgelehnt" 1 $?
printf 'GeheimesPw1\nGeheimesPw1\n' | TC_RDP_TEST=1 TC_RDP_CONF="$RD/tc.conf" TC_RDP_PWFILE="$RD/pw" TC_RDP_CMDLINE="$RD/cmdline" TC_RDP_BASE="$RD/gibtsnicht" bash "$RD_SH" password > "$RD/out" 2>&1
check "Passwort gespeichert (Base64)" "GeheimesPw1" "$(base64 -d "$RD/pw")"
hasnt "Passwort nicht in der Ausgabe"            "GeheimesPw1" "$RD/out"
hasnt "Passwort nicht in der conf"               "GeheimesPw1" "$RD/tc.conf"
has   "status: Passwort gespeichert"             "Passwort      : gespeichert" "$RD/out"
printf 'GeheimesPw1\nAnderesPw22\n' | TC_RDP_TEST=1 TC_RDP_CONF="$RD/tc.conf" TC_RDP_PWFILE="$RD/pw" TC_RDP_CMDLINE="$RD/cmdline" TC_RDP_BASE="$RD/gibtsnicht" bash "$RD_SH" password > "$RD/out" 2>&1; check "verschiedene Eingaben -> Exit 1" 1 $?
check "altes Passwort bleibt" "GeheimesPw1" "$(base64 -d "$RD/pw")"
printf 'kurz\nkurz\n' | TC_RDP_TEST=1 TC_RDP_CONF="$RD/tc.conf" TC_RDP_PWFILE="$RD/pw" TC_RDP_CMDLINE="$RD/cmdline" TC_RDP_BASE="$RD/gibtsnicht" bash "$RD_SH" password > "$RD/out" 2>&1; check "zu kurz -> Exit 1" 1 $?
rdrun set cert ignore; check "Zertifikat nicht pruefen" true "$(rdval TC_RDP_CERT_IGNORE)"
has   "cert ignore: Warnung"                     "Man-in-the-Middle" "$RD/out"
rdrun password-remove; [ ! -e "$RD/pw" ] && ok "Passwort geloescht" || bad "Passwortdatei noch da"
has   "auto ohne Passwort: Hinweis nach Loeschen" "Besser: set login fixed" "$RD/out"
n=$(grep -c '^TC_RDP_SERVER=' "$RD/tc.conf"); check "jeder Schluessel genau einmal" 1 "$n"
check "andere Werte bleiben" false "$(rdval TC_CISCO_ENABLED)"
rdrun set farbe rot; check "unbekannte Einstellung -> Code 2" 2 $?
bash "$RD_SH" set server x > "$RD/out" 2>&1; [ $? = 1 ] && grep -q "sudo" "$RD/out" && ok "ohne root abgelehnt" || bad "ohne root nicht abgelehnt"
# Nur-Lesen-Modus: echte Platte (BASE) wird mit geaendert
echo "BOOT_IMAGE=/vmlinuz ro rd.overlay=tmpfs:size=50%" > "$RD/cmdline"
mkdir -p "$(dirname "$RD/base$RD/tc.conf")"; cp "$RD/tc.conf" "$RD/base$RD/tc.conf"
rorun() { TC_RDP_TEST=1 TC_RDP_CONF="$RD/tc.conf" TC_RDP_PWFILE="$RD/pw" TC_RDP_CMDLINE="$RD/cmdline" TC_RDP_BASE="$RD/base" bash "$RD_SH" "$@" > "$RD/out" 2>&1; }
rorun set server ro.firma.local; check "Nur-Lesen: Exit 0" 0 $?
check "Nur-Lesen: laufendes System geaendert" "ro.firma.local" "$(rdval TC_RDP_SERVER)"
has   "Nur-Lesen: echte Platte geaendert"        "TC_RDP_SERVER=ro.firma.local" "$RD/base$RD/tc.conf"
check "Nur-Lesen: Platte rw und wieder ro" "remount,rw remount,ro" "$(tr '\n' ' ' < "$RD/base.mounts" | sed 's/ $//')"
has   "Nur-Lesen: Hinweis"                       "bleibt nach dem Neustart" "$RD/out"
printf 'GeheimesPw1\nGeheimesPw1\n' | TC_RDP_TEST=1 TC_RDP_CONF="$RD/tc.conf" TC_RDP_PWFILE="$RD/pw" TC_RDP_CMDLINE="$RD/cmdline" TC_RDP_BASE="$RD/base" bash "$RD_SH" password > "$RD/out" 2>&1
check "Nur-Lesen: Passwort auch auf der Platte" "GeheimesPw1" "$(base64 -d "$RD/base$RD/pw" 2>/dev/null)"
rorun password-remove
[ ! -e "$RD/base$RD/pw" ] && [ ! -e "$RD/pw" ] && ok "Nur-Lesen: Passwort beidseitig geloescht" || bad "Passwort noch vorhanden"

echo "--- MIT Cisco: Server hinter dem VPN nicht erreichbar -> Meldung, kein RDP ---"
run_kiosk g2 true "127.0.0.1:1" --once 30 TC_KIOSK_CISCO_BASE="$CB"
hasnt "kein RDP-Start"                          "xfreerdp3" "$CALLS"
has   "Meldung mit VPN-Hinweis"                 "Bitte VPN-Verbindung prüfen" "$CALLS"

echo "--- MIT Cisco: VPN verbunden -> RDP ---"
run_kiosk g true "127.0.0.1:$PORT" --once 30 TC_KIOSK_CISCO_BASE="$CB"
has   "VPN-Status abgefragt"                    "vpn state" "$CALLS"
has   "RDP gestartet (ohne TCP-Wartefenster)"   "xfreerdp3 /args-from:fd:3" "$CALLS"
hasnt "kein TCP-Warten mit Cisco"               "Warte auf Firmen-PC" "$CALLS"

echo "--- MIT Cisco: Loop legt Cisco-Einstellungen an ---"
run_kiosk h true "127.0.0.1:$PORT" --loop 6 TC_KIOSK_CISCO_BASE="$CB"
has   "Cisco-Praeferenz mit VPN-Adresse"        "<DefaultHostName>vpn.firma.de</DefaultHostName>" "$HOME/.anyconnect"
has   "Desktop-Verknuepfung auch mit Cisco"     "Name=Firmen-PC" "$HOME/Schreibtisch/Firmen-PC.desktop"

echo "--- MIT Cisco, aber Cisco fehlt -> Fehlermeldung, kein RDP ---"
run_kiosk i true "127.0.0.1:$PORT" --once 40 TC_KIOSK_CISCO_BASE="$W/gibtsnicht"
has   "Meldung Cisco fehlt"                     "Cisco Secure Client ist nicht installiert" "$CALLS"
hasnt "kein RDP ohne VPN"                       "xfreerdp3" "$CALLS"

echo
[ "$FAIL" = 0 ] && echo "Alle Tests bestanden" || echo "TESTS FEHLGESCHLAGEN"
exit "$FAIL"
