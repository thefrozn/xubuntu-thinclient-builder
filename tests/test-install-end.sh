#!/bin/bash
# Tests fuer das Ende der Installation (laeuft auch in Git Bash, ohne Root):
#   - Cisco optional: cisco_plan (installieren / nicht gewaehlt / Dateien fehlen)
#   - Report-Zeilen zu Cisco
#   - Report-Anzeige mit Countdown, Tastendruck beendet vorzeitig, danach Ausschalten
#   - Warnzeile auf dem Abschlussbildschirm, Stick-Pruefung (verify_stick_files), die -> fail-reason
#   - error.sh tut nichts, wenn late.sh bereits fertig ist (Ausschalten ist kein Fehler)
# Aufruf: bash tests/test-install-end.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCRIPTS="$ROOT/src/payload/scripts"
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
export TC_RUN="$W/run" TC_DATA="$W/data"
mkdir -p "$TC_RUN" "$TC_DATA/payload/cisco"
# shellcheck disable=SC1091
. "$SCRIPTS/common.sh"
TC_LOG="$W/test.log"

FAIL=0
ok()   { echo "OK   $1"; }
bad()  { echo "FAIL $1"; FAIL=1; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 -> '$3' (erwartet '$2')"; fi; }
has()   { if grep -qF -- "$2" "$3"; then ok "$1"; else bad "$1 (fehlt: '$2')"; fi; }
hasnt() { if grep -qF -- "$2" "$3"; then bad "$1 (unerwartet: '$2')"; else ok "$1"; fi; }

echo "--- cisco_plan ---"
CDIR="$TC_DATA/payload/cisco"
TC_CISCO_ENABLED=false TC_CISCO_FILE="" TC_CISCO_PROFILE=""; cisco_plan "$CDIR"
check "nicht gewaehlt -> skip" skip "$CISCO_ACTION"
unset TC_CISCO_ENABLED; cisco_plan "$CDIR"
check "Variable fehlt -> skip (Standard aus)" skip "$CISCO_ACTION"
TC_CISCO_ENABLED=false TC_CISCO_FILE=pkg.tar.gz TC_CISCO_PROFILE=p.xml
touch "$CDIR/pkg.tar.gz" "$CDIR/p.xml"; cisco_plan "$CDIR"
check "nicht gewaehlt, Dateien liegen da -> trotzdem skip" skip "$CISCO_ACTION"
TC_CISCO_ENABLED=true; cisco_plan "$CDIR"
check "gewaehlt + Paket + Profil -> install" install "$CISCO_ACTION"
rm "$CDIR/pkg.tar.gz"; cisco_plan "$CDIR"
check "gewaehlt, Paket fehlt -> missing" missing "$CISCO_ACTION"
check "Grund nennt Paket" "Paket pkg.tar.gz fehlt auf dem Stick" "$CISCO_REASON"
rm "$CDIR/p.xml"; cisco_plan "$CDIR"
check "Grund nennt beides" "Paket pkg.tar.gz und Profil p.xml fehlt auf dem Stick" "$CISCO_REASON"
TC_CISCO_FILE="" TC_CISCO_PROFILE=""; cisco_plan "$CDIR"
check "gewaehlt, keine Namen -> missing" missing "$CISCO_ACTION"

echo "--- Report-Zeilen ---"
TC_VPN_ADDRESS=vpn.firma.de
cisco_report_lines installed "" 5.1.8.105 > "$W/r1"
has "installiert: Status"      "Cisco VPN         : installiert"   "$W/r1"
has "installiert: VPN-Adresse" "VPN-Adresse       : vpn.firma.de"  "$W/r1"
has "installiert: Version"     "Cisco-Version     : 5.1.8.105"     "$W/r1"
cisco_report_lines skip "" "" > "$W/r2"
has "nicht gewaehlt: Status"   "Cisco VPN         : nicht gewählt" "$W/r2"
has "nicht gewaehlt: VPN"      "VPN-Adresse       : nicht installiert" "$W/r2"
has "nicht gewaehlt: Version"  "Cisco-Version     : nicht installiert" "$W/r2"
hasnt "nicht gewaehlt: keine VPN-Adresse" "vpn.firma.de" "$W/r2"
cisco_report_lines error "Paket x fehlt auf dem Stick" "" > "$W/r3"
has "Fehler: Status mit Grund" "Cisco VPN         : Fehler (Paket x fehlt auf dem Stick)" "$W/r3"
hasnt "Fehler: keine VPN-Adresse" "vpn.firma.de" "$W/r3"

echo "--- Report-Anzeige und Ausschalten ---"
printf 'Hostname          : test-pc\r\nIP-Adresse (LAN)  : 10.0.0.5\r\n' > "$W/report.txt"
export TC_TEST_POWEROFF_FILE="$W/poweroff"

run_screen() {   # run_screen <sekunden> <eingabe>  -> Laufzeit in $DUR
    rm -f "$TC_TEST_POWEROFF_FILE"; : > "$W/tty"
    local t0; t0=$(date +%s)
    TC_TTY="$W/tty" TC_TTY_IN="$2" final_screen_and_poweroff "$W/report.txt" "$1"
    DUR=$(( $(date +%s) - t0 ))
}

# 1) 10-Minuten-Anzeige, Taste nach ca. 2 s -> sofort aus
TC_TTY="$W/tty"; TC_TTY_IN=""
run_screen 600 <(sleep 2; printf 'x')
check "Taste beendet 10-min-Anzeige vorzeitig (nach ~2 s)" 1 "$([ "$DUR" -ge 1 ] && [ "$DUR" -le 5 ] && echo 1 || echo "$DUR s")"
has "danach ausgeschaltet"            "POWEROFF" "$TC_TEST_POWEROFF_FILE"
has "Countdown startet bei 10:00"     "Ausschalten in 10:00 min" "$W/tty"
has "Hinweis Zeile 1"                 "Installation abgeschlossen. Gerät schaltet sich aus." "$W/tty"
has "Hinweis Zeile 2"                 "Stick abziehen, dann einschalten." "$W/tty"
has "Tasten-Hinweis"                  "Beliebige Taste: sofort ausschalten." "$W/tty"
has "Report-Inhalt angezeigt"         "Hostname          : test-pc" "$W/tty"
if grep -q $'\r' <(sed 's/\r\x1b/X/g; s/\r  Ausschalten/X/g' "$W/tty"); then bad "Report ohne CR angezeigt"; else ok "Report ohne CR angezeigt"; fi
has "Log: Grund Taste"                "Report-Anzeige beendet (Taste gedrueckt)" "$TC_LOG"

# 2) Ohne Taste: laeuft bis zum Ende, dann aus
run_screen 3 <(sleep 30)
check "ohne Taste: volle Dauer (3 s)" 1 "$([ "$DUR" -ge 3 ] && [ "$DUR" -le 5 ] && echo 1 || echo "$DUR s")"
has "ohne Taste: ausgeschaltet" "POWEROFF" "$TC_TEST_POWEROFF_FILE"
has "Countdown zaehlt herunter"  "Ausschalten in  0:01 min" "$W/tty"
has "Log: Grund Zeit"            "Report-Anzeige beendet (Zeit abgelaufen)" "$TC_LOG"

# 3) Tastendruecke aus der Installationszeit werden verworfen (stehen schon im Puffer)
printf 'abc' > "$W/oldkeys"
run_screen 3 "$W/oldkeys"
check "alte Tastendruecke beenden die Anzeige nicht" 1 "$([ "$DUR" -ge 3 ] && echo 1 || echo "$DUR s")"

# 4) Eingabe nicht lesbar (EOF / fehlt): kein Dauerschleifen-Lauf, trotzdem Ausschalten
run_screen 3 /dev/null
check "EOF auf Eingabe: volle Dauer, kein Fehler" 1 "$([ "$DUR" -ge 3 ] && [ "$DUR" -le 5 ] && echo 1 || echo "$DUR s")"
run_screen 2 "$W/gibt-es-nicht"
check "Eingabe fehlt: trotzdem ausgeschaltet" POWEROFF "$(cat "$TC_TEST_POWEROFF_FILE" 2>/dev/null)"

# 5) Warnzeile (z. B. lazy unmount) erscheint rot oben
run_screen 1 /dev/null
hasnt "ohne Warnung keine ACHTUNG-Zeile" "ACHTUNG" "$W/tty"
rm -f "$TC_TEST_POWEROFF_FILE"; : > "$W/tty"
TC_TTY="$W/tty" TC_TTY_IN=/dev/null final_screen_and_poweroff "$W/report.txt" 1 "Report evtl. unvollständig, Stick prüfen"
has "Warnzeile angezeigt" "ACHTUNG: Report evtl. unvollständig, Stick prüfen" "$W/tty"
has "mit Warnung trotzdem ausgeschaltet" "POWEROFF" "$TC_TEST_POWEROFF_FILE"

echo "--- Stick-Pruefung (verify_stick_files) ---"
SD="$W/stick"; mkdir -p "$SD"
echo PRIV > "$W/orig_key"; SHA="$(sha256sum < "$W/orig_key" | cut -d' ' -f1)"
for f in report.txt admin_ed25519.pub known_hosts connect.cmd; do echo inhalt > "$SD/$f"; done
cp "$W/orig_key" "$SD/admin_ed25519"
verify_stick_files "$SD" "$SHA"
check "alles vorhanden -> OK" 1 "$STICK_CHECK_OK"
check "keine Fehlerliste" "" "$STICK_CHECK_FAILED"
printf '%s' "$STICK_CHECK_LINES" > "$W/lines"
has "Zeile Pruefsumme ok" "admin_ed25519      ok (SHA-256 stimmt mit Original ueberein)" "$W/lines"
check "eine Zeile je Datei" 5 "$(grep -c . "$W/lines")"
rm "$SD/known_hosts"; verify_stick_files "$SD" "$SHA"
check "Datei fehlt -> Fehler" "0|known_hosts: FEHLT" "$STICK_CHECK_OK|$STICK_CHECK_FAILED"
echo inhalt > "$SD/known_hosts"; : > "$SD/connect.cmd"; verify_stick_files "$SD" "$SHA"
check "Datei leer -> Fehler" "0|connect.cmd: LEER" "$STICK_CHECK_OK|$STICK_CHECK_FAILED"
echo inhalt > "$SD/connect.cmd"; printf 'X' >> "$SD/admin_ed25519"; verify_stick_files "$SD" "$SHA"
check "Schluessel veraendert -> Pruefsumme falsch" "0|admin_ed25519: PRUEFSUMME FALSCH (Kopie beschaedigt)" "$STICK_CHECK_OK|$STICK_CHECK_FAILED"
cp "$W/orig_key" "$SD/admin_ed25519"; verify_stick_files "$SD" ""
check "ohne Original-Pruefsumme -> nicht ok" 0 "$STICK_CHECK_OK"
rm "$SD/report.txt" "$SD/admin_ed25519"; verify_stick_files "$SD" "$SHA"
check "mehrere Fehler gelistet" "report.txt: FEHLT, admin_ed25519: FEHLT" "$STICK_CHECK_FAILED"

echo "--- die merkt den Grund fuer error.sh ---"
( die "Testgrund XY" ) 2>/dev/null
check "fail-reason geschrieben" "Testgrund XY" "$(cat "$TC_RUN/fail-reason")"
rm -f "$TC_RUN/fail-reason"

echo "--- error.sh nach erfolgreichem late.sh ---"
touch "$TC_RUN/install-complete"
: > "$W/tty"
out="$(TC_TTY="$W/tty" bash "$SCRIPTS/error.sh" 2>&1)"; rc=$?
check "error.sh beendet sich sofort mit 0" "0|" "$rc|$out"
check "error.sh zeigt nichts an" 0 "$(wc -c < "$W/tty")"
[ -d "$TC_DATA/reports" ] && bad "error.sh hat reports/ angelegt" || ok "error.sh legt keinen Fehlerordner an"

echo
[ "$FAIL" = 0 ] && echo "Alle Tests bestanden" || echo "TESTS FEHLGESCHLAGEN"
exit "$FAIL"
