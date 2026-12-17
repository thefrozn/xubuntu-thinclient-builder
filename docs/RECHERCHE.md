# Recherche-Ergebnisse (Stand: 2026-12-04)

Hier steht, was **geprüft** ist und was **noch offen** ist.
Bitte nichts als Tatsache übernehmen, was unter „Offen“ steht. Das muss erst in der VM getestet werden.

## Geprüft

### Xubuntu-Version und ISO
- Neueste LTS: **Xubuntu 26.04.1** („resolute“), veröffentlicht am 2026-08-26.
  Quelle: https://cdimage.ubuntu.com/xubuntu/releases/26.04.1/release/
- Neben den Versionen liegen dort auch `26.10/` und `27.04/`. Das sind keine LTS-Versionen.
  LTS heißt: gerade Jahreszahl und `.04`. Das Build-Skript filtert danach.
- Datei: `xubuntu-26.04.1-desktop-amd64.iso`, 4,8 GB.
  SHA256 laut SHA256SUMS: `0cd5160f72ae6b7a26be7a29248b60cbd579b9e6aa8fbd274e95264da0ade43d`
- **Stolperfalle:** `Invoke-WebRequest` liefert SHA256SUMS und `.list` als **Byte-Array**
  (Content-Type octet-stream). Deshalb mit `[Text.Encoding]::UTF8.GetString()` dekodieren.
- Laut `.list` enthält das ISO u. a.:
  - `casper/install-sources.yaml`
  - **mehrschichtige Squashfs-Dateien** (`minimal.squashfs`, `minimal.standard.squashfs`,
    `minimal.standard.live.squashfs`)
  - `EFI/boot/bootx64.efi` (shim), `grubx64.efi`, `mmx64.efi`
  - `boot/grub/grub.cfg`
  - `.disk/info`
  - Daraus folgt: Es ist der neue **Subiquity-basierte Installer**, nicht Ubiquity.

### Installer
- Ab Xubuntu 24.04 gilt: „Ubiquity has been replaced by the Flutter-based Ubuntu Installer
  (ubuntu-desktop-provision)“. Quelle: https://xubuntu.org/releasedocs/24.04/release-notes/
- ubuntu-desktop-provision ist die Flutter-Oberfläche. Im Hintergrund arbeitet **Subiquity**.
  Quelle: https://github.com/canonical/ubuntu-desktop-provision
- Laut Subiquity 24.04.1 Release Notes funktioniert Autoinstall für Desktop und Flavors, **ausdrücklich
  auch für Xubuntu**. Quelle: https://discourse.ubuntu.com/t/subiquity-24-04-1-has-been-released-to-the-stable-channel/44493

### Autoinstall (offizielle Doku)
Quellen:
- https://canonical-subiquity.readthedocs-hosted.com/en/latest/tutorial/providing-autoinstall.html
- https://canonical-subiquity.readthedocs-hosted.com/en/latest/reference/autoinstall-reference.html
- https://canonical-subiquity.readthedocs-hosted.com/en/latest/explanation/zero-touch-autoinstall.html

Was dort steht:
- **Suchreihenfolge:** 1. Kernel-Kommandozeile (`subiquity.autoinstallpath=`), 2. Wurzel des
  Installationssystems, 3. cloud-config, 4. **Wurzel des Installationsmediums** (das Verzeichnis
  mit `casper/`), dort als Datei `autoinstall.yaml`.
- **Bestätigungsabfrage** („Continue with autoinstall? (yes|no)“): Sie erscheint vor dem Schreiben
  auf die Platte, **außer** das Wort `autoinstall` steht auf der Kernel-Kommandozeile.
- Die Konfiguration liegt im Live-System unter **`/autoinstall.yaml`** (egal woher sie stammt).
  Sie wird **nach den early-commands neu eingelesen**. Early-commands dürfen sie also ändern.
  Darüber setzen wir Zielplatte und Hostnamen dynamisch.
- **Source-IDs:** Xubuntu-Desktop-ISO: `xubuntu-desktop` (Standard) und `xubuntu-desktop-minimal`.
  Prüfen lässt sich das über `casper/install-sources.yaml` im ISO.
  Das Build-Skript liest die Datei aus und bricht ab, wenn die ID fehlt.
- `storage.match` kennt die Schlüssel `path`, `model`, `vendor`, `serial`, `ssd`,
  `size: largest|smallest` und `install-media`. Laut Doku liefern `size` und `ssd` nie das
  Installationsmedium. Wir verlassen uns trotzdem nicht darauf und setzen `path` explizit.
- `identity` (ein Benutzer, Passwort als Hash) ist Pflicht, außer `user-data` ist gesetzt.
- `ssh.install-server` braucht auf dem Desktop-ISO **Zugriff aufs Ubuntu-Archiv**, also Netzwerk.
- `late-commands` laufen im Installer, das Zielsystem ist unter `/target` eingehängt.
  `curtin in-target -- <cmd>` führt Befehle im Zielsystem aus.
- `error-commands`: Logs liegen unter `/var/log/installer`.
- `shutdown: reboot` ist der Standard. In einem Discourse-Thread wird berichtet, dass `poweroff`
  auf dem Desktop nicht funktioniert.
- `updates: security|all`: wird vor dem Neustart angewendet.
- Bei `kernel` installiert der Desktop standardmäßig die HWE-Variante.

### Pakete in 26.04 (resolute)
Quelle: https://packages.ubuntu.com/resolute/

| Paket | Bereich | Hinweise |
|---|---|---|
| `freerdp3-x11` | universe | 3.32.2; Übergangspaket, Binary: `/usr/bin/xfreerdp3` |
| `remmina` | main | 1.4.43 |
| `remmina-plugin-rdp` | main | |
| `zenity` | main | 4.2.1 |

### FreeRDP
- `/args-from:file|stdin|fd:<n>|env:<name>`: liest die Kommandozeile ein, ein Argument pro Zeile,
  und lässt sich nicht mit anderen Argumenten kombinieren. Wir nutzen das, damit das Passwort nicht
  in `ps` sichtbar ist. Quelle: https://man.archlinux.org/man/xfreerdp3.1.en

### Benutzername „admin“ ist in Subiquity RESERVIERT (wichtig!)
- In https://raw.githubusercontent.com/canonical/subiquity/main/reserved-usernames steht `admin`.
  `user` steht dort nicht.
- In `subiquity/server/controllers/identity.py` ruft `load_autoinstall_data()`
  `validate_username()` auf und wirft bei reservierten Namen `AutoinstallError`.
  Mit `identity.username: admin` bricht das Autoinstall also ab.
- **Lösung:** `identity` legt den Hilfsbenutzer `tcsetup` an (Passwort-Hash von admin).
  `late.sh` benennt ihn im Zielsystem mit `usermod -l admin -d /home/admin -m` und
  `groupmod -n admin` um. Danach werden auch subuid/subgid und AccountsService angepasst.
  Den Benutzer `user` legt `late.sh` selbst per `useradd` an.

### Updates bei der Installation überspringen (geprüft 2026-12-17)
- Subiquity-Doku (autoinstall-reference): `updates` nur `security` (Standard) oder `all`, kein Wert
  zum Überspringen. Quelltext (`subiquity/server/controllers/install.py`, main): postinstall ruft
  `run_unattended_upgrades` auf, wenn `has_network`; es schreibt
  `/target/etc/apt/apt.conf.d/zzzz-temp-installer-unattended-upgrade` (Allowed-Origins) und startet
  `unattended-upgrades -v` im Ziel.
- unattended-upgrades README: `Unattended-Upgrade::Package-Blacklist` ist eine Liste regulärer
  Ausdrücke; passende Pakete werden nicht aktualisiert.
- VM-Test tc-test (UEFI+SB, 2 Kerne, 4 GB): mit Sperre `".*"` lief der Update-Schritt 3 s statt
  6,5 min; Installation gesamt 13 statt 18,5 min. Rund 420 Pakete waren seit 26.04.1 neuer. Der
  Download ist nicht der Engpass (≈ 20 MB/s), sondern das Einspielen.
- Start bis Installer ≈ 45 s; der Installer startet parallel zum Live-Desktop. Ohne Desktop zu starten
  brächte kaum Zeit und ist nicht geprüft (der Installer hängt am Snap `ubuntu-desktop-bootstrap`).

## Offen: muss in der VM oder auf echter Hardware geprüft werden
1. ~~Startet der Xubuntu-Live-Desktop den Installer bei Autoinstall automatisch?~~ **Geprüft
   2026-12-05 (tc-test):** Es erscheint KEIN Installer-Fenster, nur der Live-Desktop. Der
   Subiquity-Server installiert aber ohne Klick im Hintergrund durch (ca. 16 min). Die Anzeige ist
   irreführend, die Installation läuft trotzdem.
1b. **Geprüft 2026-12-05:** Sprache (`locale`) und Zeitzone (`timezone`) setzt Subiquity auf dem
   Desktop erst beim ersten Start per cloud-init (postinstall-Modelle im
   `subiquity-server-debug.log`). Weil `late.sh` cloud-init abschaltet, lief das System auf UTC und
   Englisch → `late.sh` setzt beides jetzt selbst. Die Tastatur setzt Subiquity direkt
   (`setup_target: configuring keyboard`).
2. Ist `/cdrom` im Live-System das eingehängte Medium? Das ist der Casper-Standard, für 26.04 aber
   nicht ausdrücklich dokumentiert. Unser Design hängt davon nicht ab: Die Daten-Partition wird
   über das Label `TCDATA` gefunden.
3. ~~Startet der Desktop-Installer nach den late-commands automatisch neu?~~ Nicht mehr relevant:
   Seit der Nachkorrektur (2026-12-05) schaltet `late.sh` selbst aus (`systemctl poweroff`).
   **Neu offen (VM-Test):**
   a. Läuft der late-command 10 Minuten durch, ohne dass Subiquity oder die Desktop-Oberfläche ihn
      per Zeitlimit abbricht? In Doku und Code ist uns kein Zeitlimit für late-commands bekannt,
      geprüft ist das aber nicht.
   b. Kommen Tastendrücke auf VT 8 an, während die grafische Sitzung auf einem anderen VT läuft?
   c. Funktioniert `systemctl poweroff` aus dem late-command heraus (Live-System, Installer läuft noch)?
   d. Löst das Beenden des Installers beim Ausschalten error-commands aus? Falls ja, sorgt der Merker
      `install-complete` dafür, dass `error.sh` nichts tut.
4. Wo liegt bei Cisco Secure Client 5.x unter Linux die Benutzer-Präferenzdatei mit
   `DefaultHostName`? Wir schreiben `~/.anyconnect` **und** `~/.cisco/vpn/.anyconnect`.
   Dazu gibt es keine offizielle Doku.
5. Wird `AutoConnectOnStart` (Benutzer-Präferenz) unter Linux von `vpnui` beachtet?
   Dazu gibt es keine offizielle Doku. Wenn nicht, muss der Benutzer einmal auf „Connect“ klicken.
6. Remmina: Beendet sich `remmina -c datei.remmina` nach dem Ende der Verbindung?
   Und funktionieren `viewmode=4` und `multimon=1` über beide Monitore?
7. Xfce 4.20: Welche Werte hat die Property `displays:/Notify`? Wir setzen 0.
8. ~~Ist `admin` reserviert?~~ Geklärt, siehe unten.
9. ~~Dateien > 4 GB im ISO?~~ Geklärt: Die größte Datei hat 1984 MB (siehe STATUS.md).
10. Enthält das signierte `EFI/boot/grubx64.efi` des ISOs das `ext2`-Modul, damit der GRUB-Schutz
    `/etc/thinclient-builder.installed` auf der internen ext4-Platte findet? Laut Ubuntu-Build-Skripten
    ist es eingebaut, auf dem 26.04-ISO ist das aber nicht geprüft. Wird die Datei nicht gefunden,
    installiert GRUB wie bei einem neuen Gerät. Fehlerverhalten: wie in der Anforderung.
11. Funktioniert `xfreerdp3 /args-from:stdin` mit FreeRDP 3.32 wie dokumentiert?
12. Zeigt das Xubuntu-Live-System die VT-Ausgabe (`chvt 8`) über der grafischen Oberfläche an?
13. Ohne Cisco: Ist der RDP-Server im Firmen-LAN direkt erreichbar? Das hängt vom Netz des
    Auftraggebers ab. Der Kiosk wartet und meldet sich, wenn nicht.
14. Existiert `tcsetup` beim Start der late-commands schon (und ist der Hash gesetzt)? `late.sh`
    wartet bis 30 s und legt sonst `admin` direkt an (Warnung im Report). Im VM-Test im
    `install.log` nachsehen, welcher Fall eintrat („Benutzerzustand: …“).
15. Liefert `stat -c '%U %a'` per `curtin in-target` für `/home/admin/.ssh` die erwarteten Werte
    (`admin 700` / `admin 600`)? Logisch ja (chmod/chown in late.sh), im echten Zielsystem aber
    ungetestet. Schlägt es fehl, bricht die Installation mit klarer Meldung ab.
16. Wirkt `echo 3 > /proc/sys/vm/drop_caches` vor der Stick-Prüfung auf vfat wie erwartet (Lesen
    vom Gerät)? Falls nicht, wird nur der Cache geprüft; fehlende oder leere Dateien werden
    trotzdem erkannt.
17. Diagnose-Logs im echten Live-System: Wie groß werden `logs/installer` und `journal.log`
    (Platz auf TCDATA)? Gibt es in `/var/log/installer` Dateien mit Geheimnissen, die der Filter
    nicht kennt (z. B. andere Feldnamen)? Die grep-Nachprüfung löscht solche Dateien; dann fehlen
    sie zur Diagnose. Nach dem ersten VM-Test `logs/PRUEFUNG-GEHEIMNISSE.txt` ansehen.
