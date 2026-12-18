#!/bin/bash
# Test fuer src/payload/scripts/thinclient-tailscale.sh (Fernzugang ueber Tailscale/Headscale) mit einer
# Attrappe fuer das Programm tailscale. Laeuft in Git Bash und unter Linux.
# Aufruf: bash tests/test-tailscale.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SH="$ROOT/src/payload/scripts/thinclient-tailscale.sh"
LATE="$ROOT/src/payload/scripts/late.sh"
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
FAIL=0
ok()    { echo "OK   $1"; }
bad()   { echo "FAIL $1"; FAIL=1; }
has()   { if grep -qF -- "$2" "$3" 2>/dev/null; then ok "$1"; else bad "$1 (fehlt: '$2')"; fi; }
hasnt() { if grep -qF -- "$2" "$3" 2>/dev/null; then bad "$1 (unerwartet: '$2')"; else ok "$1"; fi; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (erwartet '$2', ist '$3')"; fi; }

B="$W/bin"; mkdir -p "$B" "$W/state" "$W/base"
CALLS="$W/calls"
SECRET="tskey-auth-kGEHEIM1234CNTRL-abcdefGEHEIMxyz"
# Attrappe: "up" merkt sich die Argumente und setzt den Zustand aus $W/next; "status --json" liefert JSON
cat > "$B/tailscale" <<EOF
#!/bin/bash
echo "tailscale \$*" >> "$CALLS"
st="\$(cat "$W/state/now" 2>/dev/null)"
for a in "\$@"; do case "\$a" in
  up) cp "$W/next" "$W/state/now" 2>/dev/null; exit "\$(cat "$W/uprc" 2>/dev/null || echo 0)" ;;
  status) [ -n "\$st" ] || exit 1
     ip="100.64.0.7"; [ "\$st" = NeedsLogin ] && ip=""
     printf '{\n  "Version": "1.96.4",\n  "BackendState": "%s",\n  "TailscaleIPs": [\n    "%s",\n    "fd7a:115c:a1e0::7"\n  ],\n  "Self": {\n    "ID": "n1",\n    "PublicKey": "nodekey:0123abcd",\n    "HostName": "tc-test",\n    "DNSName": "tc-test.example.ts.net.",\n    "TailscaleIPs": [\n      "%s"\n    ]\n  },\n  "Peer": null\n}\n' "\$st" "\$ip" "\$ip"; exit 0 ;;
esac; done
EOF
chmod +x "$B/tailscale"
cat > "$B/hostname" <<'EOF'
#!/bin/bash
echo tc-test
EOF
chmod +x "$B/hostname"
export PATH="$B:$PATH"

conf() { printf "TC_RDP_SERVER=x\n%s" "$1" > "$W/tc.conf"; }
trun() { TC_TS_TEST=1 TC_TS_CONF="$W/tc.conf" TC_TS_BASE="${TBASE:-$W/gibtsnicht}" TC_TS_CMDLINE="$W/cmdline" TC_TS_KEYFILE="$W/authkey" \
         TC_TS_STATEDIR="$W/statedir" bash "$SH" "$@" > "$W/out" 2>&1; }
val() { ( set -a; . "$W/tc.conf"; eval "printf '%s' \"\$$1\"" ); }
echo "BOOT_IMAGE=/vmlinuz ro quiet" > "$W/cmdline"

echo "--- Schalter und Status ---"
conf ""
trun enabled; check "fehlt -> aus (enabled Code 1)" 1 $?
trun status; check "status: Code 0" 0 $?
has "status: AUS"                          "Fernzugang    : AUS" "$W/out"
has "status: ohne Dienst"                  "Dienst laeuft nicht" "$W/out"
has "status: Standard-Server"              "Server        : tailscale.com" "$W/out"
trun on; check "on: Code 0" 0 $?; check "on schreibt TC_TAILSCALE=true" true "$(val TC_TAILSCALE)"
has "on: startet Firewall und Dienst"      "systemctl start thinclient-tailscale-fw.service tailscaled.service" "$W/tc.conf.log"
trun enabled; check "an -> enabled Code 0" 0 $?
trun off; check "off schreibt false" false "$(val TC_TAILSCALE)"
hasnt "off: kein 'tailscale down' (bliebe gespeichert)" "tailscale down" "$CALLS"
has "off: Dienst gestoppt"                 "systemctl stop tailscaled.service" "$W/tc.conf.log"
check "Schluessel nur einmal" 1 "$(grep -c '^TC_TAILSCALE=' "$W/tc.conf")"
trun join; check "join bei aus -> Fehler" 1 $?
trun quatsch; check "falscher Aufruf -> Code 2" 2 $?

echo "--- Anmelden (Freigabe noetig) ---"
conf "TC_TAILSCALE=true
TC_TAILSCALE_TAGS=tag:thinclient,tag:tc-kunde-a
"
printf '%s\n' "$SECRET" > "$W/authkey"; : > "$CALLS"
echo NeedsMachineAuth > "$W/next"; echo 1 > "$W/uprc"   # up endet mit Zeitueberschreitung, Geraet wartet auf Freigabe
trun join; check "join: Code 0 bei wartender Freigabe" 0 $?
has "join: Key nur als Datei"              "--auth-key=file:$W/authkey" "$CALLS"
hasnt "join: Key nie auf der Kommandozeile" "$SECRET" "$CALLS"
hasnt "join: Key nicht in der Ausgabe"     "$SECRET" "$W/out"
hasnt "join: Key nicht im Log"             "$SECRET" "$W/tc.conf.log"
has "join: Tags"                           "--advertise-tags=tag:thinclient,tag:tc-kunde-a" "$CALLS"
has "join: keine fremden Routen"           "--accept-routes=false" "$CALLS"
has "join: kein fremdes DNS"               "--accept-dns=false" "$CALLS"
has "join: kein Tailscale SSH"             "--ssh=false" "$CALLS"
has "join: Hostname"                       "--hostname=tc-test" "$CALLS"
hasnt "join: ohne Server kein --login-server" "--login-server" "$CALLS"
has "join: Meldung Freigabe"               "WARTET AUF FREIGABE" "$W/out"
[ -e "$W/authkey" ] && bad "join: Key nach Anmeldung geloescht" || ok "join: Key nach Anmeldung geloescht"
trun status
has "status: Tailnet-IP"                   "Tailnet-IP    : 100.64.0.7" "$W/out"
has "status: Geraeteschluessel"            "nodekey:0123abcd" "$W/out"
has "status: Name ohne Punkt am Ende"      "Tailnet-Name  : tc-test.example.ts.net" "$W/out"
trun info
has "info: Zustand"                        "TS_STATE=NeedsMachineAuth" "$W/out"
has "info: IP"                             "TS_IP=100.64.0.7" "$W/out"

echo "--- Anmelden (Headscale, fehlgeschlagen) ---"
conf "TC_TAILSCALE=true
TC_TAILSCALE_SERVER=https://hs.example.com
"
printf '%s\n' "$SECRET" > "$W/authkey"; : > "$CALLS"; rm -f "$W/state/now"
echo NeedsLogin > "$W/next"; echo 1 > "$W/uprc"
trun join; check "join fehlgeschlagen -> Code 7" 7 $?
has "Headscale: --login-server"            "--login-server=https://hs.example.com" "$CALLS"
has "Standard-Tag"                         "--advertise-tags=tag:thinclient" "$CALLS"
[ -s "$W/authkey" ] && ok "fehlgeschlagen: Key bleibt fuer den naechsten Versuch" || bad "fehlgeschlagen: Key bleibt fuer den naechsten Versuch"
trun join "$W/andere-datei"; check "join mit fehlender Datei -> Code 6" 6 $?

echo "--- Eingaben werden geprueft ---"
conf "TC_TAILSCALE=true
TC_TAILSCALE_TAGS='tag:ok;reboot'
"
trun join; check "Tags mit Sonderzeichen -> Fehler" 1 $?
conf "TC_TAILSCALE=true
TC_TAILSCALE_SERVER='http://unsicher.example.com'
"
trun join; check "Server ohne https -> Fehler" 1 $?

echo "--- Werte vom Server werden nicht ausgefuehrt ---"
conf "TC_TAILSCALE=true
"
cat > "$B/tailscale" <<EOF
#!/bin/bash
printf '{"BackendState": "Running\$(touch $W/boese)", "Self": {"PublicKey": "nodekey:ab;rm", "DNSName": "x\$(id).ts.net.", "TailscaleIPs": ["100.64.0.9;x"]}}'
EOF
chmod +x "$B/tailscale"
trun info; trun status
[ -e "$W/boese" ] && bad "Befehl aus der Server-Antwort ausgefuehrt" || ok "Befehl aus der Server-Antwort nicht ausgefuehrt"
has "info: nur harmlose Zeichen (Name)"    "TS_NAME=xid.ts.net" <(TC_TS_TEST=1 TC_TS_CONF="$W/tc.conf" bash "$SH" info)

echo "--- Nur-Lesen: Schalter und Anmeldung auch auf der echten Platte ---"
echo "BOOT_IMAGE=/vmlinuz ro rd.overlay=tmpfs:size=50%" > "$W/cmdline"
conf ""
mkdir -p "$(dirname "$W/base$W/tc.conf")"; cp "$W/tc.conf" "$W/base$W/tc.conf"
TBASE="$W/base" trun on; check "Nur-Lesen on: Code 0" 0 $?
has "Nur-Lesen: auf der Platte"            "TC_TAILSCALE=true" "$W/base$W/tc.conf"

echo "--- late.sh: Einbau ---"
has "late: Pruefsumme des Signaturschluessels" 'TS_GPG_SHA256="3e03dacf222698c60b8e2f990b809ca1b3e104de127767864284e6c228f1fb39"' "$LATE"
has "late: Firewall nur SSH"               'tcp dport 22 accept' "$LATE"
has "late: tailscaled nur mit Firewall"    'Requires=thinclient-tailscale-fw.service' "$LATE"
has "late: tailscaled nur wenn an"         'ExecCondition=/usr/local/sbin/thinclient-tailscale enabled' "$LATE"
has "late: Report-Zeile"                   'echo "Tailscale         : $TS_TEXT"' "$LATE"
has "late: automatische Updates"           'origin=Tailscale,codename=${distro_codename}' "$LATE"
hasnt "late: Key nie mit cat gelesen"      'cat "$TS_KEY_SRC"' "$LATE"
hasnt "late: Key nie in eine Variable"     '$(cat "$TS_KEY_SRC")' "$LATE"

if [ "$FAIL" = 0 ]; then echo "Alle Tests bestanden."; else echo "TESTS FEHLGESCHLAGEN."; exit 1; fi
