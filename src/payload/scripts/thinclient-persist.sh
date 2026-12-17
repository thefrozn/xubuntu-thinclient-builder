#!/bin/bash
# =============================================================================
#  thinclient-persist - im Nur-Lesen-Modus die Kiosk-Daten von "user" dauerhaft auf die Platte
#  uebernehmen (Zielsystem, root, KEINE Argumente). kiosk.sh ruft es nach einer erfolgreichen
#  RDP-Anmeldung per "sudo -n" auf (freigegeben in /etc/sudoers.d/thinclient-persist).
#
#  Uebernommen werden nur:
#    ~/.config/thinclient/rdp-benutzer[-N]    gemerkte RDP-Benutzernamen ("Benutzername merken",
#                                             je Verbindung)
#    ~/.config/freerdp/server/*.pem           angenommene Server-Zertifikate (FreeRDP /cert:tofu)
#  Ohne das waeren beide nach jedem Neustart weg: Der Name muesste jeden Morgen neu eingegeben
#  werden, und das erste Verbinden nach dem Start vertraute jedem Zertifikat (Pruefung 2026-12-13).
#
#  Technik wie thinclient-readonly (Schalter in grubenv): die echte Platte unter /run/rootfsbase
#  kurz beschreibbar einhaengen, kopieren, wieder nur lesend. Kopiert wird ALS "user" (runuser):
#  Symlinks oder Dateien anderer Benutzer im Heimordner bringen so keine root-Rechte.
#  Ist der Nur-Lesen-Modus aus, tut das Skript nichts (Daten liegen dann ohnehin auf der Platte).
# =============================================================================
set -uo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C.UTF-8
BASE=/run/rootfsbase                       # hier liegt im Nur-Lesen-Modus die echte Platte
CMDLINE=/proc/cmdline
KIOSK_USER=user

fail() { echo "FEHLER: $*" >&2; exit 1; }

[ "$#" -eq 0 ] || { echo "Aufruf: thinclient-persist (ohne Argumente)" >&2; exit 2; }
[ "$(id -u)" = 0 ] || fail "Bitte mit sudo starten."
if ! grep -qE '(^| )rd\.overlay(=| |$)' "$CMDLINE" || ! mountpoint -q "$BASE"; then
    echo "Nur-Lesen-Modus ist aus - nichts zu tun."
    exit 0
fi
HOME_DIR="$(getent passwd "$KIOSK_USER" | cut -d: -f6)"
[ -n "$HOME_DIR" ] && [ -d "$HOME_DIR" ] || fail "Heimordner von $KIOSK_USER fehlt."
[ -d "$BASE$HOME_DIR" ] || fail "Heimordner von $KIOSK_USER fehlt auf der Platte."

exec 9>/run/thinclient-persist.lock
flock -w 30 9 || fail "Ein anderer Aufruf laeuft noch."
mount -o remount,rw "$BASE" || fail "Platte konnte nicht beschreibbar gemacht werden."

# shellcheck disable=SC2016
runuser -u "$KIOSK_USER" -- /bin/sh -c '
    src="$1"; dst="$2"; rc=0
    # rdp-benutzer (Verbindung 1), rdp-benutzer-2 ... (weitere Verbindungen, ab v0.4.1)
    for f in .config/thinclient/rdp-benutzer .config/thinclient/rdp-benutzer-2 .config/thinclient/rdp-benutzer-3 \
             .config/thinclient/rdp-benutzer-4 .config/thinclient/rdp-benutzer-5 .config/thinclient/rdp-benutzer-6 \
             .config/thinclient/rdp-benutzer-7 .config/thinclient/rdp-benutzer-8 .config/thinclient/rdp-benutzer-9; do
        if [ -f "$src/$f" ] && [ ! -L "$src/$f" ]; then
            mkdir -p "$dst/.config/thinclient" && cp "$src/$f" "$dst/$f" && chmod 600 "$dst/$f" || rc=1
        fi
    done
    d=.config/freerdp/server
    if [ -d "$src/$d" ] && [ ! -L "$src/$d" ]; then
        mkdir -p "$dst/$d" || rc=1
        # Auf der Platte nur behalten, was auch jetzt gilt (abgeloestes Zertifikat entfernen)
        for p in "$dst/$d"/*.pem; do
            [ -e "$p" ] || continue
            [ -e "$src/$d/${p##*/}" ] || rm -f "$p" || rc=1
        done
        for p in "$src/$d"/*.pem; do
            [ -f "$p" ] && [ ! -L "$p" ] || continue
            cp "$p" "$dst/$d/" || rc=1
        done
    fi
    exit "$rc"
' sh "$HOME_DIR" "$BASE$HOME_DIR"
RC=$?
sync
mount -o remount,ro "$BASE" || echo "WARNUNG: Platte bleibt bis zum Neustart beschreibbar." >&2
[ "$RC" = 0 ] || fail "Nicht alle Dateien konnten gespeichert werden."
echo "Gespeichert: gemerkter Benutzername und Server-Zertifikate."
