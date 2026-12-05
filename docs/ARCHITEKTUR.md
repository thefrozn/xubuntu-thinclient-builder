# Architektur und Design-Entscheidungen

## Stick-Layout (GPT)

| Partition | Typ | Dateisystem | Label | Inhalt |
|---|---|---|---|---|
| 1 | EFI System Partition | FAT32 | `TCBOOT` | Vollständiger ISO-Inhalt, eigene `boot/grub/grub.cfg`, `/autoinstall.yaml` (vom Mechanismus vorgegeben) |
| 2 | Basic Data | FAT32 (max. 32 GB) | `TCDATA` | `/autoinstall` (Konfiguration), `/payload` (Skripte; Cisco-Paket und Profil nur mit Cisco), `/reports` |

**Warum zwei Partitionen?**
- Casper hängt das Boot-Medium unter `/cdrom` nur lesend ein, weil die Squashfs-Dateien darauf in
  Benutzung sind. Man könnte es zwar mit `remount,rw` beschreibbar machen, aber vor dem Neustart
  nicht sauber aushängen.
- Eine eigene Daten-Partition können wir frei rw einhängen und am Ende **sauber mit `umount`
  aushängen**, wie in der Anforderung verlangt.
- In Windows erscheint nur `TCDATA` mit Laufwerksbuchstaben, weil die ESP versteckt ist.
  Reports und `connect.cmd` sind also direkt erreichbar.
  Mehrere Partitionen auf Wechseldatenträgern unterstützt Windows ab 10 1703.
- **Warum FAT32 für TCDATA statt exFAT?** FAT32 kann jeder Kernel und jedes initrd sicher.
  Ob das exFAT-Modul im Live-System vorhanden ist, ist nicht geprüft.
  Windows `Format-Volume` formatiert FAT32 nur bis 32 GB, deshalb wird TCDATA höchstens 32 GB groß.

**Secure Boot:** Wir kopieren `EFI/boot/bootx64.efi` (shim, mit Microsoft UEFI CA signiert),
`grubx64.efi` (signiert von Canonical) und `mmx64.efi` unverändert. Das ist dieselbe Methode wie
der „ISO-Modus“ von Rufus. Das signierte GRUB findet seine Partition über `/.disk/info` und lädt
dann `/boot/grub/grub.cfg`. Diese Datei ist **nicht** signiert und darf geändert werden.
Es wird kein Fremdtool gebraucht.

**FAT32-Grenze (4 GB pro Datei):** Das 26.04-ISO verwendet mehrschichtige Squashfs-Dateien.
Das Build-Skript prüft **vor** dem Löschen des Sticks die Größe jeder Datei im eingebundenen ISO.
Ist eine Datei ≥ 4 GiB, bricht es mit einer Erklärung ab. Eine Aufteilung ist bei Squashfs nicht
möglich, und NTFS/exFAT können wir unter Secure Boot nicht sicher lesen. Ergebnis für 26.04.1:
siehe STATUS.md.

## Boot-Ablauf
1. UEFI → shim → GRUB → unser `grub.cfg` (`timeout=0`, `timeout_style=hidden`).
   Kernel-Parameter: `autoinstall noprompt` (vor `---`).
   - `autoinstall` unterdrückt die Bestätigungsabfrage (siehe RECHERCHE.md).
   - `noprompt` unterdrückt die Casper-Abfrage „Medium entfernen und Enter drücken“ beim Neustart.
   - Parameter **vor** `---` werden nicht ins installierte System übernommen.
2. **Schutz vor Endlosschleife** (zusätzlich, abschaltbar in der GUI):
   - Nach der Installation startet der Rechner neu. Ist USB in der Bootreihenfolge vorn und der
     Stick steckt noch, würde er sich erneut löschen.
   - Deshalb sucht `grub.cfg` auf allen Platten nach `/etc/thinclient-builder.installed`.
   - Gefunden: Menü mit 10 s Timeout, Standard ist „Vom internen Datenträger starten“ (`exit`,
     zurück zur Firmware). „NEU INSTALLIEREN“ muss man ausdrücklich wählen.
   - Nicht gefunden: kein Menü, sofort Autoinstall, wie gefordert.
3. Subiquity liest `/autoinstall.yaml` von der Wurzel des Mediums.
4. **early-commands** hängen TCDATA unter `/run/tcdata` ein und rufen `payload/scripts/early.sh` auf:
   - Hardware erkennen, Hostnamen bilden (eindeutig gegenüber `/reports`), Ordner reservieren.
   - Zielplatte bestimmen: größte Platte, kein USB, nicht entfernbar, kein SD, nicht das Boot-Medium.
   - Platzhalter in `/autoinstall.yaml` ersetzen. Subiquity liest die Datei danach neu ein (dokumentiert).
   - 15-s-Warnung mit Countdown auf einer Text-Konsole (VT) in großer Schrift.
     Danach geht es zurück zur grafischen Oberfläche.
5. Subiquity installiert (Layout `direct` = Standardlayout des Desktop-Installers), lädt Updates
   und Pakete.
6. **late-commands** rufen `payload/scripts/late.sh` auf: Benutzer anlegen, SSH, Cisco (optional),
   Kiosk, Xfce-Einstellungen, Report → `sync` → Stick aushängen → Report **10 Minuten** auf VT 8
   (Countdown, beliebige Taste beendet vorzeitig) → **Ausschalten** (`systemctl poweroff`).
   - Ausgeschaltet wird **in late.sh selbst**, nicht vom Installer. So kann der Installer die
     Anzeige nicht vorzeitig beenden, und das Verhalten hängt nicht davon ab, ob
     `shutdown: poweroff` auf dem Desktop-Installer greift (dazu gibt es Berichte, dass nicht).
     `shutdown: poweroff` steht trotzdem in `autoinstall.yaml`, falls late.sh vorher zurückkehrt.
   - Der Report wird vor dem Aushängen nach `/run/tc` (RAM) kopiert und von dort angezeigt.
   - Merker `/run/tc/install-complete`: Beendet der Shutdown den Installer, sieht Subiquity das
     evtl. als Fehler und startet error-commands. `error.sh` tut dann nichts (sonst würde es den
     Stick erneut einhängen und „FEHLGESCHLAGEN“ schreiben).
   - Kernel-Parameter `consoleblank=0`, damit die Konsole in den 10 Minuten nicht dunkel wird.
   - Tastendrücke aus der Installationszeit werden vor dem Countdown verworfen.
   - Hängt das reguläre Ausschalten, folgt nach 90 s `poweroff -f`, dann SysRq.
7. **error-commands** rufen `payload/scripts/error.sh` auf: Logs auf den Stick kopieren und den
   Fehler am Bildschirm anzeigen.

## Benutzer
- `identity` erstellt `tcsetup`, weil `admin` reserviert ist. `late.sh` benennt ihn in `admin` um.
  `admin` hat sudo.
- `user` legt `late.sh` per `useradd` an (Gruppen audio, video, plugdev; kein sudo).
- Passwörter liegen nur als SHA-512-crypt vor (`$6$rounds=...$salt$hash`).
  Der Hash wird in PowerShell per C#-Implementierung berechnet und gegen die offiziellen
  Testvektoren geprüft.

## Kiosk (Zielsystem)
- LightDM-Autologin für `user` (`/etc/lightdm/lightdm.conf.d/50-thinclient.conf`).
- XDG-Autostart `/etc/xdg/autostart/thinclient-kiosk.desktop` startet
  `/usr/local/lib/thinclient/kiosk.sh`, aber nur für `user`.
- Kiosk-Schleife: Monitore erweitern → Verbindung vorbereiten → RDP starten → nach Ende von vorn.
  - **Mit Cisco** (`TC_CISCO_ENABLED=true` in `/etc/thinclient/thinclient.conf`): VPN verbunden?
    Falls nicht, `vpnui` starten und warten (`vpn state`).
  - **Ohne Cisco:** warten, bis eine Standardroute existiert (Netzwerk/DHCP) und der RDP-Server
    per TCP antwortet (Bash `/dev/tcp`, 3 s pro Versuch; Port 3389 oder aus `server:port`).
    Hinweisfenster per `zenity --progress`. Nach 180 s Meldung „nicht erreichbar“, dann neuer Versuch.
- **Cisco optional:** Die Entscheidung trifft `cisco_plan` in `common.sh`: installiert wird nur bei
  `TC_CISCO_ENABLED=true` **und** wenn Paket und Profil auf dem Stick liegen. Fehlen sie, gibt es
  eine deutliche Warnung in Log und Report, die Installation läuft weiter. Ohne Cisco werden weder
  `install-cisco.sh` noch der Wiederholungsdienst noch Cisco-Benutzereinstellungen angelegt.
- FreeRDP: Zugangsdaten per `zenity --forms`. Die Argumente gehen per `/args-from:stdin` an
  `xfreerdp3`, damit das Passwort nicht in der Prozessliste steht. Optionen `/multimon /f`.
- Remmina: Profil mit leerem Benutzer/Passwort, Remmina fragt selbst nach.
- Desktop-Verknüpfung „Firmen-PC“: wird beim Login in `$(xdg-user-dir DESKTOP)` angelegt
  (bei deutscher Sprache „Schreibtisch“) und per `gio`-Checksumme als vertrauenswürdig markiert.
  Das ist nur innerhalb der Sitzung möglich.

## Sicherheitsentscheidungen
- `known_hosts` mit dem echten Host-Key wird in den Report-Ordner geschrieben. `connect.cmd` nutzt
  ihn, dadurch ist der erste Verbindungsaufbau bereits verifiziert. Trotzdem steht wie verlangt
  `accept-new` drin.
- sshd-Drop-in `00-thinclient.conf`: Der Name beginnt mit 00, weil bei sshd der erste Wert gewinnt
  und z. B. `50-cloud-init.conf` sonst Vorrang hätte.
- cloud-init (falls im Zielsystem vorhanden): `ssh_deletekeys: false`. Sonst würden die Host-Keys
  beim ersten Boot neu erzeugt, und der Fingerprint im Report wäre falsch.
- Werte aus der GUI werden per Regex auf erlaubte Zeichen geprüft und in Shell-Konfigurationen
  sicher gequotet (Schutz vor Injection).
- Alle Textdateien für Linux werden mit LF geschrieben (`.gitattributes` plus Normalisierung im
  Build-Skript).
