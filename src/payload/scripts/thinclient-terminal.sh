#!/bin/bash
# =============================================================================
#  thinclient-terminal - Terminal-Programme fuer Benutzer ohne Adminrechte sperren (Zielsystem, root)
#
#    thinclient-terminal status   zeigt, welche Terminal-Programme gesperrt sind
#    thinclient-terminal lock     nur noch root und Gruppe sudo (admin) duerfen sie starten
#    thinclient-terminal unlock   wieder fuer alle freigeben
#
#  Gesperrt werden die Programmdateien selbst (dpkg-statoverride, Rechte 0750 root:sudo) - das gilt
#  fuer Strg+Alt+T, das Menue und "Im Terminal ausfuehren" gleichermassen und bleibt bei
#  Paket-Updates erhalten. Die Menueeintraege werden fuer "user" ausgeblendet.
#  Kein vollstaendiger Schutz: Wer sich an der Text-Konsole anmelden kann (Strg+Alt+F3), braucht
#  dafuer aber das Passwort.
# =============================================================================
set -uo pipefail
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C.UTF-8
KNOWN="xfce4-terminal xfce4-terminal.wrapper xterm uxterm lxterm koi8rxterm gnome-terminal
       gnome-terminal.wrapper kgx ptyxis konsole mate-terminal lxterminal qterminal terminator
       tilix sakura urxvt rxvt-unicode alacritty kitty foot"
KIOSK_USER=user
HIDE_DIR="/home/$KIOSK_USER/.local/share/applications"
MARK="# thinclient-terminal"

fail() { echo "FEHLER: $*" >&2; exit 1; }

terminals() {      # echte Dateien (keine Links), einmal je Pfad
    local n p
    {
        for n in $KNOWN; do [ -e "/usr/bin/$n" ] && readlink -f "/usr/bin/$n"; done
        [ -e /usr/bin/x-terminal-emulator ] && readlink -f /usr/bin/x-terminal-emulator
    } | sort -u | while read -r p; do [ -f "$p" ] && echo "$p"; done
}

desktop_files() {  # Menueeintraege, die eines der Programme starten
    local names
    names="$(terminals | xargs -r -n1 basename | sed 's/[.]/[.]/g' | paste -sd'|')"
    [ -n "$names" ] || return 0
    grep -lE "^(Try)?Exec=([^ ]*/)?($names|x-terminal-emulator)( |$)" /usr/share/applications/*.desktop 2>/dev/null
}

lock() {
    local p n=0 f
    getent group sudo >/dev/null || fail "Gruppe sudo fehlt."
    for p in $(terminals); do
        dpkg-statoverride --list "$p" >/dev/null 2>&1 && dpkg-statoverride --remove "$p" >/dev/null
        dpkg-statoverride --update --add root sudo 0750 "$p" || fail "Sperre fuer $p fehlgeschlagen."
        n=$((n + 1))
    done
    [ "$n" -gt 0 ] || fail "Kein Terminal-Programm gefunden."
    if id "$KIOSK_USER" >/dev/null 2>&1; then
        install -d -o "$KIOSK_USER" -g "$KIOSK_USER" "/home/$KIOSK_USER/.local" "/home/$KIOSK_USER/.local/share" "$HIDE_DIR"
        for f in $(desktop_files); do
            printf '[Desktop Entry]\n%s\nType=Application\nName=%s\nHidden=true\n' "$MARK" "$(basename "$f" .desktop)" \
                > "$HIDE_DIR/$(basename "$f")"
            chown "$KIOSK_USER:$KIOSK_USER" "$HIDE_DIR/$(basename "$f")"
        done
        # Kontrolle aus Sicht des Kiosk-Benutzers
        for p in $(terminals); do
            runuser -u "$KIOSK_USER" -- test -x "$p" && fail "$KIOSK_USER darf $p noch starten."
        done
    fi
    return 0
}

unlock() {
    local p f
    for p in $(terminals); do
        if dpkg-statoverride --list "$p" >/dev/null 2>&1; then
            dpkg-statoverride --remove "$p" >/dev/null
            chown root:root "$p"; chmod 0755 "$p"
        fi
    done
    for f in "$HIDE_DIR"/*.desktop; do
        [ -f "$f" ] && grep -qxF "$MARK" "$f" && rm -f "$f"
    done
    return 0
}

status() {
    local p any=0
    for p in $(terminals); do
        any=1
        if dpkg-statoverride --list "$p" >/dev/null 2>&1; then echo "gesperrt : $p"; else echo "frei     : $p"; fi
    done
    [ "$any" = 1 ] || echo "Kein Terminal-Programm gefunden."
}

case "${1:-status}" in
    status) status; exit 0 ;;
    lock|unlock) [ "$(id -u)" = 0 ] || fail "Bitte mit sudo starten." ;;
    *) echo "Aufruf: thinclient-terminal status|lock|unlock" >&2; exit 2 ;;
esac
"$1"
status
