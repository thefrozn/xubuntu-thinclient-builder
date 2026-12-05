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

# ---- Attrappen ---------------------------------------------------------------
B="$W/bin"; mkdir -p "$B"
CALLS="$W/calls"
stub() { printf '#!/bin/bash\n%s\n' "$2" > "$B/$1"; chmod +x "$B/$1"; }
stub zenity 'echo "zenity $*" >> "'"$CALLS"'"
case "$*" in
  *--forms*)    printf "anna\037geheim\n" ;;
  *--progress*) cat >/dev/null ;;           # bleibt offen, bis kiosk.sh es beendet
esac
exit 0'
stub xfreerdp3 'echo "xfreerdp3 $* stdin:$(tr "\n" " ")" >> "'"$CALLS"'"; exit 0'
stub remmina   'echo "remmina $*" >> "'"$CALLS"'"; exit 0'
# Netzwerk "steht", sobald $W/net existiert
stub ip 'if [ -e "'"$W"'/net" ]; then echo "default via 10.0.0.1 dev eth0"; fi'
stub flock 'exit 0'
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
        powershell.exe -NoProfile -Command "\$l=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,$PORT); \$l.Start(); \$t=[DateTime]::Now.AddSeconds(120); while([DateTime]::Now -lt \$t){ if(\$l.Pending()){ \$l.AcceptTcpClient().Close() } else { Start-Sleep -Milliseconds 50 } }; \$l.Stop()" &
    fi
    LPID=$!
    for _ in $(seq 1 60); do timeout 1 bash -c "exec 3<>/dev/tcp/127.0.0.1/$PORT" 2>/dev/null && return 0; sleep 0.5; done
    echo "Listener startet nicht"; exit 1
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
    local t0; t0=$(date +%s)
    env TC_KIOSK_CONF="$W/conf-$name" "$@" timeout "$to" bash "$KIOSK" "$mode"
    RC=$?; DUR=$(( $(date +%s) - t0 ))
    LOG="$HOME/.cache/thinclient-kiosk.log"
}

start_listener
touch "$W/net"

echo "--- OHNE Cisco: Server erreichbar ---"
run_kiosk a false "127.0.0.1:$PORT" --once 30 TC_KIOSK_CISCO_BASE="$CB"
has   "RDP gestartet mit Server und Port"      "xfreerdp3 /args-from:stdin stdin:/v:127.0.0.1:$PORT" "$CALLS"
has   "Vollbild ueber alle Monitore"            "/f /multimon" "$CALLS"
has   "Domaene gesetzt"                         "/d:FIRMA" "$CALLS"
hasnt "Passwort NICHT in der Kommandozeile"     "xfreerdp3 /p:" "$CALLS"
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

echo "--- MIT Cisco: VPN verbunden -> RDP ---"
run_kiosk g true "127.0.0.1:1" --once 30 TC_KIOSK_CISCO_BASE="$CB"
has   "VPN-Status abgefragt"                    "vpn state" "$CALLS"
has   "RDP gestartet (ohne TCP-Wartefenster)"   "xfreerdp3 /args-from:stdin" "$CALLS"
hasnt "kein TCP-Warten mit Cisco"               "Warte auf Firmen-PC" "$CALLS"

echo "--- MIT Cisco: Loop legt Cisco-Einstellungen an ---"
run_kiosk h true "127.0.0.1:1" --loop 6 TC_KIOSK_CISCO_BASE="$CB"
has   "Cisco-Praeferenz mit VPN-Adresse"        "<DefaultHostName>vpn.firma.de</DefaultHostName>" "$HOME/.anyconnect"
has   "Desktop-Verknuepfung auch mit Cisco"     "Name=Firmen-PC" "$HOME/Schreibtisch/Firmen-PC.desktop"

echo "--- MIT Cisco, aber Cisco fehlt -> Fehlermeldung, kein RDP ---"
run_kiosk i true "127.0.0.1:$PORT" --once 40 TC_KIOSK_CISCO_BASE="$W/gibtsnicht"
has   "Meldung Cisco fehlt"                     "Cisco Secure Client ist nicht installiert" "$CALLS"
hasnt "kein RDP ohne VPN"                       "xfreerdp3" "$CALLS"

echo
[ "$FAIL" = 0 ] && echo "Alle Tests bestanden" || echo "TESTS FEHLGESCHLAGEN"
exit "$FAIL"
