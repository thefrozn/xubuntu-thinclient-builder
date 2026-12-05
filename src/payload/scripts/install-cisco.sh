#!/bin/bash
# =============================================================================
#  install-cisco.sh <paket> <profil.xml>
#  Installiert Cisco Secure Client (VPN-Modul) unbeaufsichtigt. Laeuft IM ZIELSYSTEM:
#   - waehrend der Installation per "curtin in-target" (chroot), oder
#   - beim ersten Start durch thinclient-cisco-retry.service, falls es vorher scheiterte.
#
#  Unterstuetzte Pakete:
#   - cisco-secure-client-linux64-<ver>-predeploy-k9.tar.gz   (enthaelt vpn/vpn_install.sh)
#   - cisco-secure-client-linux64-<ver>-predeploy-deb-k9.tar.gz (enthaelt .deb-Pakete)
#   - einzelne .deb-Datei (cisco-secure-client-vpn_<ver>_amd64.deb)
#  Lizenz: vpn_install.sh fragt "Do you accept the terms in the license agreement? [y/n]".
#  Die Antwort "y" wird automatisch geliefert (Auftrag: Lizenz automatisch bestaetigen).
# =============================================================================
set -euo pipefail
PKG="${1:?Paket fehlt}"
PROFILE="${2:?Profil fehlt}"
BASE=/opt/cisco/secureclient
STATE=/var/lib/thinclient
export DEBIAN_FRONTEND=noninteractive

# Verbose: Meldungen mit Zeitstempel, Bash-Trace jeder Zeile (auf stderr -> landet im
# Log logs/skripte/install-cisco.log bzw. im Journal des Wiederholungsdienstes), Ende mit Exit-Code.
log() { echo "$(date '+%Y-%m-%d %H:%M:%S') [install-cisco] $*"; }
WORK=""
on_exit() {
    local rc=$?
    { set +x; } 2>/dev/null
    [ -n "$WORK" ] && rm -rf "$WORK"
    log "===== ENDE: Exit $rc ====="
}
trap on_exit EXIT
log "===== START: $PKG $PROFILE ====="
PS4='+ $(date +%H:%M:%S) install-cisco:${LINENO}: '
set -x
[ -f "$PKG" ]     || { log "Paket nicht gefunden: $PKG"; exit 1; }
[ -f "$PROFILE" ] || { log "Profil nicht gefunden: $PROFILE"; exit 1; }

WORK="$(mktemp -d /tmp/tc-cisco.XXXXXX)"

install_debs() {
    # NUR das VPN-Modul installieren (DART, Posture, NVM usw. nicht - NVM bringt z. B. einen
    # Kernel-Treiber mit). Ein evtl. separates Basispaket (core) wird mitgenommen.
    local debs=()
    mapfile -t debs < <(find "$1" -maxdepth 3 -name '*.deb' | grep -Ei '(^|/)cisco-secure-client-(vpn|core)[-_]' | sort)
    if [ "${#debs[@]}" -eq 0 ]; then   # einzelne .deb mit anderem Namen (vom Benutzer gewaehlt)
        mapfile -t debs < <(find "$1" -maxdepth 1 -name '*.deb' | sort)
    fi
    [ "${#debs[@]}" -gt 0 ] || { log "Keine .deb-Dateien gefunden"; return 1; }
    log "Installiere: ${debs[*]}"
    apt-get install -y "${debs[@]}"
}

case "$PKG" in
    *.deb)
        cp "$PKG" "$WORK/"
        install_debs "$WORK"
        ;;
    *.tar.gz|*.tgz)
        tar -xzf "$PKG" -C "$WORK"
        INST="$(find "$WORK" -maxdepth 3 -path '*/vpn/vpn_install.sh' | head -n1)"
        if [ -n "$INST" ]; then
            log "Starte $INST (Lizenz wird automatisch mit y bestaetigt)"
            # vpn_install.sh muss aus seinem eigenen Verzeichnis laufen.
            # In einem chroot meldet systemctl "Running in chroot, ignoring request" - das ist ok.
            # pipefail aus: "yes" endet sonst mit SIGPIPE (141) und der Pipe-Status waere "Fehler".
            # Ob die Installation geklappt hat, entscheidet die Pruefung auf bin/vpn weiter unten.
            rc=0
            ( set +o pipefail; cd "$(dirname "$INST")" && yes y | ./vpn_install.sh ) || rc=$?
            [ "$rc" -eq 0 ] || log "vpn_install.sh endete mit Code $rc (Ergebnis wird geprueft)"
        else
            install_debs "$WORK"
        fi
        ;;
    *)
        log "Unbekanntes Paketformat: $PKG"; exit 1 ;;
esac

[ -x "$BASE/bin/vpn" ] || { log "$BASE/bin/vpn fehlt nach der Installation"; exit 1; }

# Profil ablegen
install -d -m 0755 "$BASE/vpn/profile"
install -m 0644 "$PROFILE" "$BASE/vpn/profile/$(basename "$PROFILE")"
log "Profil installiert: $BASE/vpn/profile/$(basename "$PROFILE")"

# Optional: eingebetteter Browser fuer SAML/2FA in vpnui (Paketname je nach Release)
apt-get install -y libwebkit2gtk-4.1-0 >/dev/null 2>&1 || log "Hinweis: libwebkit2gtk-4.1-0 nicht installierbar (nur fuer SAML-Login noetig)"

# Agent beim Start aktivieren (Dienstname je nach Version)
for svc in vpnagentd.service; do
    systemctl enable "$svc" 2>/dev/null || log "Hinweis: $svc konnte nicht aktiviert werden"
done

# Version ermitteln: update.txt (z. B. "5,1,8,105"), sonst dpkg, sonst Dateiname
VER=""
UPD="$(find "$BASE" -maxdepth 3 -name update.txt 2>/dev/null | head -n1)"
[ -n "$UPD" ] && VER="$(head -n1 "$UPD" | tr ',' '.' | tr -d '[:space:]')"
[ -z "$VER" ] && VER="$(dpkg-query -W -f '${Version}' 'cisco-secure-client-vpn' 2>/dev/null || true)"
[ -z "$VER" ] && VER="$(basename "$PKG" | grep -oE '[0-9]+\.[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1 || true)"
install -d "$STATE"
echo "${VER:-unbekannt}" > "$STATE/cisco-version"
date -Iseconds > "$STATE/cisco-installed"
log "Fertig. Version: ${VER:-unbekannt}"
