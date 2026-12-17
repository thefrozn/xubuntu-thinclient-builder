#!/bin/bash
# Test fuer src/payload/scripts/thinclient-vnc.sh (Fernwartung, Knopf "Bildschirm") mit Attrappen
# fuer zenity, xset und den VNC-Server. Laeuft in Git Bash und unter Linux.
# Aufruf: bash tests/test-vnc.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SH="$ROOT/src/payload/scripts/thinclient-vnc.sh"
W="$(mktemp -d)"
cleanup() { pkill -f "$W/bin/" 2>/dev/null; rm -rf "$W"; }
trap cleanup EXIT
FAIL=0
ok()    { echo "OK   $1"; }
bad()   { echo "FAIL $1"; FAIL=1; }
has()   { if grep -qF -- "$2" "$3" 2>/dev/null; then ok "$1"; else bad "$1 (fehlt: '$2')"; fi; }
hasnt() { if grep -qF -- "$2" "$3" 2>/dev/null; then bad "$1 (unerwartet: '$2')"; else ok "$1"; fi; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (erwartet '$2', ist '$3')"; fi; }

B="$W/bin"; mkdir -p "$B" "$W/home" "$W/base"
CALLS="$W/calls"
stub() { printf '#!/bin/bash\n%s\n' "$2" > "$B/$1"; chmod +x "$B/$1"; }
# zenity: Rueckfrage -> Code aus $W/zq (0 erlauben, 1 ablehnen, 5 keine Antwort); Hinweis -> laeuft bis kill
stub zenity 'echo "zenity $* DISPLAY=$DISPLAY XAUTHORITY=$XAUTHORITY" >> "'"$CALLS"'"
case "$*" in
  *--question*) exit "$(cat "'"$W"'/zq" 2>/dev/null || echo 0)" ;;
  *--notification*) trap "echo hinweis-beendet >> '"$CALLS"'; exit 0" TERM; sleep 30 & wait ;;
esac'
# Meldung: notify-send gibt eine ID aus, gdbus schliesst sie
stub notify-send 'echo "notify-send $* BUS=$DBUS_SESSION_BUS_ADDRESS" >> "'"$CALLS"'"; echo 7'
stub gdbus 'echo "gdbus $*" >> "'"$CALLS"'"'
stub xset 'exit "$(cat "'"$W"'/xq" 2>/dev/null || echo 0)"'
stub FakeVnc 'echo "server $*" >> "'"$CALLS"'"; trap "echo server-beendet >> '"$CALLS"'; exit 0" TERM; sleep 30 & wait'
export PATH="$B:$PATH"

conf() { printf "TC_RDP_SERVER=x\n%s" "$1" > "$W/tc.conf"; }
vrun() { TC_VNC_TEST=1 TC_VNC_BUS="unix:path=$W/bus" TC_VNC_CONF="$W/tc.conf" TC_VNC_BASE="${VBASE:-$W/gibtsnicht}" TC_VNC_CMDLINE="$W/cmdline" TC_VNC_HOME="$W/home" \
         TC_VNC_SERVER="${VSERVER:-FakeVnc}" TC_VNC_WAIT=3 bash "$SH" "$@" > "$W/out" 2>&1; }
val() { ( set -a; . "$W/tc.conf"; eval "printf '%s' \"\$$1\"" ); }
echo "BOOT_IMAGE=/vmlinuz ro quiet" > "$W/cmdline"
echo "MIT-MAGIC" > "$W/home/.Xauthority"

echo "--- status / Schalter ---"
conf ""
vrun status; check "status ohne Schluessel: Code 0" 0 $?
has "fehlt -> Fernwartung erlaubt"           "Fernwartung   : erlaubt" "$W/out"
has "fehlt -> Zustimmung noetig"             "jedes Mal zustimmen" "$W/out"
has "Server installiert (Attrappe)"          "VNC-Server    : installiert" "$W/out"
vrun off; check "off: Code 0" 0 $?; check "off schreibt TC_VNC=false" false "$(val TC_VNC)"
has "off: Status AUS"                        "Fernwartung   : AUS" "$W/out"
vrun on; check "on schreibt TC_VNC=true" true "$(val TC_VNC)"
vrun consent off; check "consent off" false "$(val TC_VNC_CONSENT)"
has "consent off: Warnung im Status"         "NICHT noetig" "$W/out"
vrun consent on; check "consent on" true "$(val TC_VNC_CONSENT)"
vrun consent vielleicht; check "consent falsch -> Code 2" 2 $?
vrun falsch; check "falscher Aufruf -> Code 2" 2 $?
n=$(grep -c '^TC_VNC=' "$W/tc.conf"); check "Schluessel nur einmal" 1 "$n"

echo "--- Nur-Lesen: Schalter auch auf der echten Platte ---"
echo "BOOT_IMAGE=/vmlinuz ro rd.overlay=tmpfs:size=50%" > "$W/cmdline"
mkdir -p "$(dirname "$W/base$W/tc.conf")"; cp "$W/tc.conf" "$W/base$W/tc.conf"
VBASE="$W/base" vrun off; check "Nur-Lesen off: Code 0" 0 $?
has "Nur-Lesen: auf der Platte"              "TC_VNC=false" "$W/base$W/tc.conf"
has "Nur-Lesen: Hinweis"                     "auch auf der Platte gespeichert" "$W/out"
has "Nur-Lesen: rw und wieder ro"            "remount,ro" "$W/base.mounts"
VBASE="$W/base" vrun on
echo "BOOT_IMAGE=/vmlinuz ro quiet" > "$W/cmdline"

echo "--- session: Vorbedingungen ---"
conf "TC_VNC=false
"
: > "$CALLS"; vrun session; check "aus -> Code 4" 4 $?
has "aus: Meldung"                           "ausgeschaltet" "$W/out"
hasnt "aus: keine Rueckfrage"                "--question" "$CALLS"
conf "TC_VNC=true
TC_VNC_CONSENT=true
"
VSERVER=GibtsNicht vrun session; check "Server fehlt -> Code 5" 5 $?
has "Server fehlt: Paketname"                "tigervnc-scraping-server" "$W/out"
mv "$W/home/.Xauthority" "$W/xa"; vrun session; check "keine Sitzung -> Code 1" 1 $?; mv "$W/xa" "$W/home/.Xauthority"
echo 1 > "$W/xq"; vrun session; check "Bildschirm nicht erreichbar -> Code 1" 1 $?; rm -f "$W/xq"
vrun session abc; check "Port ungueltig -> Code 1" 1 $?

echo "--- session: Zustimmung ---"
echo 1 > "$W/zq"; : > "$CALLS"; vrun session; check "abgelehnt -> Code 3" 3 $?
has "abgelehnt: Meldung"                     "abgelehnt" "$W/out"
hasnt "abgelehnt: kein Server"               "server " "$CALLS"
has "Rueckfrage auf dem Bildschirm von user" "DISPLAY=:0 XAUTHORITY=$W/home/.Xauthority" "$CALLS"
has "Rueckfrage mit Zeitlimit"               "--timeout=3" "$CALLS"
has "Rueckfrage: Erlauben/Ablehnen"          "--ok-label=Erlauben --cancel-label=Ablehnen" "$CALLS"
has "Protokoll: abgelehnt"                   "Zustimmung abgelehnt" "$W/tc.conf.log"
echo 5 > "$W/zq"; vrun session; check "keine Antwort -> Code 3" 3 $?
has "keine Antwort: Meldung"                 "Keine Antwort" "$W/out"

echo 0 > "$W/zq"; : > "$CALLS"
( sleep 2; echo ) | { TC_VNC_TEST=1 TC_VNC_BUS="unix:path=$W/bus" TC_VNC_CONF="$W/tc.conf" TC_VNC_BASE="$W/gibtsnicht" TC_VNC_CMDLINE="$W/cmdline" TC_VNC_HOME="$W/home" \
    TC_VNC_SERVER=FakeVnc TC_VNC_WAIT=3 bash "$SH" session 5900 > "$W/out" 2>&1; }
check "zugestimmt, Enter -> Code 0" 0 $?
has "bereit-Zeile fuer die Uebersicht"       "VNC-BEREIT 127.0.0.1:5900" "$W/out"
has "Server nur auf localhost"               "server -display :0 -localhost -interface 127.0.0.1 -rfbport 5900" "$CALLS"
has "Server ohne VNC-Passwort (nur Tunnel)"  "-SecurityTypes None" "$CALLS"
has "Server endet ohne Viewer"               "-MaxDisconnectionTime 60" "$CALLS"
has "Viewer darf Aufloesung nicht aendern"   "-AcceptSetDesktopSize=0" "$CALLS"
has "Hinweis am Bildschirm"                  "Fernwartung aktiv" "$CALLS"
sleep 1
has "Server nach Enter beendet"              "server-beendet" "$CALLS"
has "Hinweis nach Enter geschlossen"          "org.freedesktop.Notifications.CloseNotification 7" "$CALLS"
has "Hinweis dauerhaft (kritisch)"            "notify-send -p -u critical" "$CALLS"
has "Hinweis auf dem Session-Bus von user"    "BUS=unix:path=$W/bus" "$CALLS"
has "Ende gemeldet"                          "Fernwartung beendet" "$W/out"
has "Protokoll: gestartet"                   "Fernwartung gestartet (127.0.0.1:5900)" "$W/tc.conf.log"

echo "--- session: ohne Zustimmung ---"
conf "TC_VNC=true
TC_VNC_CONSENT=false
"
: > "$CALLS"
( sleep 2; echo ) | { TC_VNC_TEST=1 TC_VNC_BUS="unix:path=$W/bus" TC_VNC_CONF="$W/tc.conf" TC_VNC_BASE="$W/gibtsnicht" TC_VNC_CMDLINE="$W/cmdline" TC_VNC_HOME="$W/home" \
    TC_VNC_SERVER=FakeVnc TC_VNC_WAIT=3 bash "$SH" session 5911 > "$W/out" 2>&1; }
check "ohne Zustimmung: Code 0" 0 $?
hasnt "ohne Zustimmung: keine Rueckfrage"    "--question" "$CALLS"
has "ohne Zustimmung: trotzdem Hinweis"      "Fernwartung aktiv" "$CALLS"
has "eigener Port"                           "-rfbport 5911" "$CALLS"
sleep 1

echo "--- Server endet von selbst (Viewer geschlossen) ---"
stub FakeVnc2 'echo "server $*" >> "'"$CALLS"'"; sleep 1'
: > "$CALLS"
sleep 20 | { TC_VNC_TEST=1 TC_VNC_BUS="unix:path=$W/bus" TC_VNC_CONF="$W/tc.conf" TC_VNC_BASE="$W/gibtsnicht" TC_VNC_CMDLINE="$W/cmdline" TC_VNC_HOME="$W/home" \
    TC_VNC_SERVER=FakeVnc2 TC_VNC_WAIT=3 timeout 15 bash "$SH" session > "$W/out" 2>&1; }
check "Sitzung endet mit dem Server (ohne Enter)" 0 $?
has "Ende gemeldet"                          "Fernwartung beendet" "$W/out"

echo "--- Viewer geschlossen -> Sitzung endet ohne Enter ---"
# Kurze Pruefverbindung (eine Pruefung) zaehlt nicht; Viewer 3 Pruefungen da, dann weg -> Ende
echo 0 > "$W/clients"
( sleep 2; echo 1 > "$W/clients"; sleep 1.5; echo 0 > "$W/clients"; sleep 3; echo 1 > "$W/clients"; sleep 6; echo 0 > "$W/clients" ) &
: > "$CALLS"
sleep 40 | { TC_VNC_TEST=1 TC_VNC_BUS="unix:path=$W/bus" TC_VNC_CLIENTS="$W/clients" TC_VNC_CONF="$W/tc.conf" TC_VNC_BASE="$W/gibtsnicht" TC_VNC_CMDLINE="$W/cmdline" TC_VNC_HOME="$W/home" \
    TC_VNC_SERVER=FakeVnc TC_VNC_WAIT=3 timeout 35 bash "$SH" session > "$W/out" 2>&1; }
check "Viewer zu: Code 0 (nicht Zeitlimit)" 0 $?
has "Viewer zu: Meldung"                      "Viewer geschlossen." "$W/out"
has "Viewer zu: Hinweis geschlossen"          "CloseNotification 7" "$CALLS"
sleep 1
has "Viewer zu: Server beendet"               "server-beendet" "$CALLS"

echo "--- Kein Passwort, kein set -x ---"
if grep -qE '^[^#]*set -x' "$SH"; then bad "set -x im Skript"; else ok "kein set -x"; fi
bash -n "$SH" && ok "bash -n" || bad "bash -n"
if grep -qE "pkill -u +-" "$SH"; then bad "pkill ohne Benutzer"; else ok "pkill nur fuer user"; fi

echo
[ "$FAIL" = 0 ] && echo "Alle Tests bestanden" || echo "TESTS FEHLGESCHLAGEN"
exit "$FAIL"
