# Originale Anforderung (vom Auftraggeber, unverändert)

Projektname: **xubuntu-thinclient-builder** · Sprache: PowerShell · GitHub-Repo: öffentlich (Account `thefrozn`)

```
Baue mir ein vollautomatisches Installationssystem für Linux-Thin-Clients.
Ergebnis: Ein PowerShell-Skript unter Windows erstellt einen USB-Stick. Bootet ein
Thin Client von diesem Stick, wird er ohne jede Rückfrage komplett installiert und
eingerichtet. Danach startet er direkt in eine RDP-Sitzung über Cisco Secure Client VPN.

=== TEIL 1: STICK-ERSTELLUNG (Windows, PowerShell) ===
Skript: Build-ThinClientStick.ps1, läuft unter Windows 10/11, PowerShell 5.1+,
fordert Adminrechte selbst an. Keine Fremdtools voraussetzen, wenn es irgendwie
geht (nur Bordmittel wie diskpart, Mount-DiskImage, robocopy, WinForms). Falls ein
Tool unvermeidbar ist, das Skript lädt es selbst und prüft die Prüfsumme.

GUI-Fenster (WinForms) mit:
- Auswahl des USB-Sticks (nur Wechseldatenträger anzeigen, mit Modell und Größe;
  ausdrückliche Bestätigung, dass der Stick gelöscht wird)
- VPN-Adresse
- RDP-Server
- Windows-Domäne
- RDP-Client für den Autostart: FreeRDP oder Remmina (Auswahlfeld)
- Passwort für "admin" und für "user" (je zweimal eingeben, maskiert)
- Dateiauswahl: Cisco-Secure-Client-Linux-Paket (predeploy .tar.gz bzw. .deb)
- Dateiauswahl: Cisco-VPN-Profil (.xml)
- Fortschrittsanzeige und Log

Ablauf:
1. Die neueste Xubuntu-LTS-Version automatisch ermitteln (cdimage.ubuntu.com/xubuntu/releases/),
   ISO herunterladen, mit SHA256SUMS prüfen und in einem Cache wiederverwenden.
2. Den Stick UEFI-bootfähig einrichten (GPT, FAT32, Secure Boot muss funktionieren).
   Falls Dateien >4 GB im ISO das verhindern, eine saubere Lösung umsetzen und begründen.
   Der Stick muss vom Installer aus BESCHREIBBAR sein (für Reports).
3. Den GRUB-Eintrag so ändern, dass ohne Menü (Timeout 0) automatisch der Autoinstall startet.
4. Ordner auf dem Stick anlegen: /autoinstall (Konfiguration), /payload (Cisco-Paket,
   Profil, Skripte), /reports (Ausgabe).
5. Passwörter NIE im Klartext ablegen, nur als SHA-512-crypt-Hash.
6. Am Ende eine Zusammenfassung anzeigen.

=== TEIL 2: AUTOMATISCHE INSTALLATION (Autoinstall / Subiquity) ===
- Den offiziellen Autoinstall-Mechanismus nutzen, den das aktuelle Xubuntu LTS unterstützt.
  Prüfe genau, wie das bei der Xubuntu-Variante dieser Version funktioniert, und dokumentiere es.
- Sicherheit: Vor dem Löschen 15 Sekunden eine deutliche Warnung mit Countdown auf dem
  Bildschirm (Hostname, Zielplatte, Größe). Keine Eingabe nötig, Abbruch nur durch Ausschalten.
- Zielplatte automatisch bestimmen: die größte interne Platte (NVMe/SATA/eMMC), NIEMALS
  den Boot-Stick oder andere USB-Datenträger. Platte vollständig löschen, Standardlayout.
- Netzwerk: DHCP über LAN.
- Sprache und Tastatur Deutsch, Zeitzone Europe/Berlin.
- Benutzer:
  - "admin": sudo-Rechte, festes Passwort aus der GUI, SSH-Zugang nur per Schlüssel
  - "user": keine Adminrechte, festes Passwort aus der GUI, automatische Anmeldung (LightDM)
- Hostname automatisch: Vendor + CPU + RAM (GB) + Platte (GB) + letzte 4 Stellen der MAC
  (erste kabelgebundene NIC), z. B. "dell-n5105-8g-64g-a1b2".
  Nur a-z, 0-9 und Bindestrich, max. 63 Zeichen, sinnvoll abkürzen.
  Gibt es diesen Namen schon in /reports auf dem Stick, Ziffer 1–9, dann 0 anhängen.
- SSH: openssh-server installieren, PasswordAuthentication no, PermitRootLogin no.
  Während der Installation pro Gerät ein neues ed25519-Schlüsselpaar erzeugen. Der öffentliche
  Schlüssel kommt in /home/admin/.ssh/authorized_keys, der private Schlüssel auf den Stick unter
  /reports/<hostname>/.
- Pakete: Updates, unattended-upgrades (Sicherheitsupdates automatisch),
  freerdp3-x11 bzw. remmina + remmina-plugin-rdp, zenity.
- Cisco Secure Client aus /payload unbeaufsichtigt installieren (Lizenz automatisch bestätigen),
  VPN-Profil nach /opt/cisco/secureclient/vpn/profile/ kopieren.
- Bildschirmschoner, Sperre und Energiesparen abschalten. Zwei Monitore automatisch erweitert
  nebeneinander.

=== TEIL 3: KIOSK-BETRIEB NACH DEM START ===
Einschalten → automatische Anmeldung als "user" → Cisco Secure Client startet und verbindet
mit der VPN-Adresse (fragt das VPN Passwort oder 2FA ab, erscheint das Cisco-Fenster) →
sobald VPN verbunden ist (Status per /opt/cisco/secureclient/bin/vpn state prüfen),
öffnet sich der gewählte RDP-Client im Vollbild über beide Monitore mit Server und Domäne
aus der GUI; Benutzername und Passwort werden abgefragt (bei FreeRDP per zenity) →
nach Abmeldung oder Abbruch startet die RDP-Anmeldung automatisch neu.
Zusätzlich eine Desktop-Verknüpfung "Firmen-PC" zum manuellen Start.

=== TEIL 4: REPORT ===
Am Ende der Installation:
- /reports/<hostname>/report.txt auf dem Stick mit: Datum, Hostname, IP, MAC, Hersteller,
  Modell, Seriennummer, CPU, RAM, Platte, OS-Version, Benutzernamen, Fingerprint des
  SSH-Host-Keys, Fingerprint des Admin-Schlüssels, VPN-Adresse, RDP-Server, Cisco-Version.
- Den Report 60 Sekunden gut lesbar auf dem Bildschirm anzeigen, danach automatisch neu starten
  (Stick vorher sauber aushängen).
- /reports/<hostname>/connect.cmd für Windows: verbindet per OpenSSH (Windows-Bordmittel) als
  admin mit der IP aus dem Report und nutzt den privaten Schlüssel aus demselben Ordner.
  Beachten: Windows-OpenSSH lehnt Schlüssel mit zu offenen Rechten ab, also den Schlüssel
  vorher nach %TEMP% kopieren und mit icacls auf den aktuellen Benutzer beschränken.
  StrictHostKeyChecking=accept-new. Läuft per Doppelklick direkt vom Stick.

=== ANFORDERUNGEN AN DICH ===
- Sauberer, kommentierter Code, robuste Fehlerbehandlung, Logs auf den Stick (/reports/<hostname>/install.log).
- README auf Deutsch, kurz: Stick bauen, Thin Client booten, Fehlerbehebung.
- Teste die Installation in einer VM (Hyper-V Generation 2, Secure Boot mit "Microsoft UEFI CA")
  oder beschreibe, wie ich das tue.
- Weise mich deutlich auf Sicherheitsrisiken hin (privater Schlüssel auf dem Stick,
  Stick löscht jeden Rechner, von dem er bootet).
- Wenn du etwas nicht sicher weißt (z. B. Autoinstall-Details der Xubuntu-Variante), prüfe es
  und triff keine Annahmen.
```

---

## Nachtrag 2026-12-05: Cisco optional, Ausschalten statt Neustart (wörtlich)

```
Nachkorrektur am bestehenden Thin-Client-Autoinstall-Projekt.
Lies zuerst den aktuellen Code (PowerShell-Builder, Autoinstall-Konfiguration,
Kiosk-Skripte, Report, README) und ändere nur, was für die folgenden Punkte nötig ist.

1. Cisco optional: Stick-Erstellung (PowerShell-GUI)
   - Neue Checkbox "Cisco Secure Client VPN installieren", Standard: aus.
   - Nur wenn angehakt: VPN-Adresse, Cisco-Paket und VPN-Profil sind aktiv und Pflichtfelder.
     Wenn nicht angehakt, sind die Felder ausgegraut und werden nicht geprüft.
   - Ohne Cisco kommen kein Paket, kein Profil und keine VPN-Adresse auf den Stick.
   - Die Auswahl in der Stick-Konfiguration speichern (z. B. CISCO_ENABLED=true/false).

2. Cisco optional: Installation
   - Cisco nur installieren, wenn CISCO_ENABLED=true ist UND Paket und Profil auf dem Stick liegen.
   - Ist CISCO_ENABLED=true, aber Paket oder Profil fehlen: deutlich ins Log und in den Report
     schreiben, die Installation aber nicht abbrechen.
   - Ohne Cisco keine Cisco-Autostarts, Desktop-Einträge oder Abhängigkeiten anlegen.

3. Cisco optional: Kiosk-Start
   - Mit Cisco: unverändert (erst VPN verbunden, dann RDP).
   - Ohne Cisco: nach dem Auto-Login warten, bis das Netzwerk steht und der RDP-Server auf
     TCP 3389 erreichbar ist (mit Timeout und erneutem Versuch), dann den gewählten RDP-Client
     im Vollbild über beide Monitore starten.
   - Der automatische Neustart nach Abmeldung oder Abbruch gilt in beiden Fällen.
   - Die Desktop-Verknüpfung "Firmen-PC" funktioniert in beiden Fällen.

4. Cisco optional: Report
   - Neue Zeile "Cisco VPN: installiert / nicht gewählt / Fehler (Grund)".
   - VPN-Adresse und Cisco-Version nur ausgeben, wenn installiert, sonst "nicht installiert".

5. Ende der Installation: Ausschalten statt Neustart
   - Nach der Installation den Rechner AUSSCHALTEN (poweroff), nicht neu starten.
   - Reihenfolge: Report und Schlüssel auf den Stick schreiben → sync → Stick sauber
     aushängen → Report 10 MINUTEN gut lesbar auf dem Bildschirm anzeigen, mit sichtbarem
     Countdown und dem Hinweis "Installation abgeschlossen. Gerät schaltet sich aus.
     Stick abziehen, dann einschalten." → poweroff.
   - Ein beliebiger Tastendruck beendet die Anzeige vorzeitig und schaltet sofort aus.
   - Sicherstellen, dass der Ubuntu-Installer am Ende nicht selbst neu startet
     (Autoinstall-Option shutdown: poweroff setzen bzw. passend überschreiben) und dass
     die 10-Minuten-Anzeige nicht durch Timeouts des Installers abgebrochen wird.

6. README
   - Beide Varianten (mit/ohne Cisco) und das Ausschalten am Ende kurz erklären.

7. Test und Abschluss
   - Beide Varianten prüfen (mit und ohne Cisco), mindestens die Logik und die Skripte,
     dazu das Ausschalten inklusive 10-Minuten-Anzeige und Tastendruck.
   - Sag mir, was du getestet hast und was ich selbst in der VM testen sollte.
   - Am Ende: kurze Liste der geänderten Dateien und was sich jeweils geändert hat.
```

## Nachtrag 2026-12-05 (2): SSH-Kontrolle, Stick-Prüfung, connect.cmd, tcsetup-Timing (wörtlich)

```
Nachkorrektur am Repo xubuntu-thinclient-builder. Lies zuerst den betroffenen Code
und ändere nur, was für diese Punkte nötig ist.

1. SSH-Konfiguration muss stimmen (late.sh)
   - Schlägt "sshd -t" fehl, die Installation mit klarer Fehlermeldung ABBRECHEN
     (error.sh-Pfad, Fehler im Report und auf dem Bildschirm), statt nur zu warnen.
   - Zusätzlich prüfen: authorized_keys für admin existiert, gehört admin, Rechte 600,
     .ssh hat Rechte 700. Wenn nicht: ebenfalls abbrechen.

2. Report und Schlüssel vollständig auf dem Stick (late.sh)
   - Vor dem Aushängen: sync, danach prüfen, dass report.txt, der private und der
     öffentliche Schlüssel, known_hosts und connect.cmd auf dem Stick existieren und
     nicht leer sind. Den privaten Schlüssel per Prüfsumme mit dem Original vergleichen.
   - Unmount mit Wiederholungen. Lazy-Unmount nur als letzte Notlösung und danach
     deutlich auf dem Bildschirm warnen: "Report evtl. unvollständig, Stick prüfen".
   - Die Prüfergebnisse in status.txt und ins Log schreiben.

3. connect.cmd räumt den Schlüssel immer auf
   - Den Schlüssel in einen eindeutigen Unterordner von %TEMP% kopieren (z. B. mit Zufallsnamen).
   - Beim Start alte Reste aus früheren Läufen löschen (Ordner mit festem Präfix).
   - Nach dem SSH-Aufruf immer löschen, auch wenn ssh mit Fehler endet.
   - Rechte weiterhin per icacls nur für den aktuellen Benutzer.

4. tcsetup-Timing absichern (late.sh)
   - Robust behandeln, dass tcsetup beim Lauf der late-commands noch fehlt oder schon
     umbenannt ist: kurz warten bzw. mehrmals prüfen, danach den bestehenden Fallback
     (admin direkt anlegen) nutzen. Am Ende muss gelten: admin existiert, hat sudo und
     das richtige Passwort-Hash, tcsetup existiert nicht mehr. Sonst abbrechen.

5. Tests und Abschluss
   - Tests in tests/ für diese Fälle ergänzen (u. a. sshd -t schlägt fehl, Datei auf dem
     Stick fehlt, ssh endet mit Fehler, tcsetup fehlt).
   - docs/STATUS.md aktualisieren, Widerspruch zu "committed/pushed" bereinigen.
   - Am Ende: Liste der geänderten Dateien und was ich in der VM gezielt testen soll.
```

## Nachtrag 2026-12-05 (3): Diagnose-Logs und README-Neufassung (wörtlich)

```
Zusatz zur laufenden Korrektur. Die Punkte 1–5 bleiben unverändert, setze sie wie geplant um.
Ergänze zusätzlich Folgendes:

6. Vollständige Diagnose-Logs auf dem Stick, IMMER (Erfolg und Fehler)
   - Ordner /reports/<hostname>/logs/ auf dem Stick. Falls der Hostname noch nicht feststeht
     (Fehler sehr früh), /reports/_unbekannt-<Datum-Uhrzeit>/logs/ verwenden.
   - Inhalt:
     - eigene Skript-Logs (early, late, error, install-cisco) im Verbose-Modus mit
       Zeitstempel, jeder Schritt mit Start, Ende und Exit-Code
     - Installer-Logs: /var/log/installer/ komplett (Subiquity, curtin, cloud-init),
       dazu journalctl -b und dmesg
     - Systeminfo: lsblk, blkid, ip a, lspci, lsusb, /proc/cpuinfo, free
     - Bei Fehler zusätzlich: der fehlgeschlagene Schritt und die letzten 200 Logzeilen
       als FEHLER.txt ganz oben im Ordner
   - error.sh muss die Logs genauso sichern wie late.sh, auch wenn die Installation
     abbricht, bevor late.sh läuft. Den Stick dafür wenn nötig neu einhängen.
   - Geheimnisse entfernen und das prüfen: keine Passwort-Hashes, keine privaten Schlüssel
     und keine Zugangsdaten in den Logs (vor dem Kopieren filtern, danach per grep prüfen).
   - Erfolgreiche Installation: Hinweis in README und report.txt, dass logs/ gelöscht
     werden kann.
   - Fehlerfall: Auf dem Bildschirm anzeigen, in welchem Ordner auf dem Stick die Logs liegen.

   Ergänze dafür einen Test und nimm die Änderungen in die abschließende Dateiliste auf.
Erst ausführen, wenn die laufenden Korrekturen (SSH-Prüfung, Stick-Prüfung, connect.cmd,
tcsetup, Diagnose-Logs) fertig sind. Daran nichts ändern. Die README danach auf dem neuen
Stand schreiben, inklusive dieser Änderungen.

Schreib die README.md komplett neu. Inhaltlich nichts erfinden, nur was das Projekt wirklich kann.
Ziel: In 30 Sekunden klar, was es tut, danach eine lückenlose Anleitung, bei der niemand googeln muss.

AUFBAU (genau diese Reihenfolge):

1. Hero (ganz oben, max. 6 Zeilen)
   - Projektname
   - Ein Satz: was es ist (z. B. "Ein USB-Stick, der Thin Clients vollautomatisch zu RDP-Arbeitsplätzen macht.")
   - 3–4 Bullet Points: Stick unter Windows per Klick bauen · einstecken, einschalten, fertig ·
     startet direkt in die RDP-Anmeldung auf zwei Monitoren · optional mit Cisco VPN
   - Ablauf als eine Zeile: Stick bauen → Thin Client booten → ausschalten lassen → einschalten → RDP

2. "Was du brauchst" (kurze Liste)
   Windows-10/11-PC mit Adminrechten und Internet · USB-Stick (Mindestgröße angeben, wird
   GELÖSCHT) · Thin Client mit UEFI und LAN-Kabel · RDP-Server-Adresse und Domäne ·
   optional: Cisco-Linux-Paket und VPN-Profil von der IT

3. "Schritt für Schritt" (nummeriert, jeder Schritt eine Handlung, exakte Klicks und Texte)
   A) Download: genau beschreiben (Seite öffnen → grüner Button "Code" → "Download ZIP" →
      im Download-Ordner Rechtsklick → "Alle extrahieren"). Alternativ git clone in einer Zeile.
   B) Stick bauen: Ordner öffnen → genau beschreiben, wie man das Skript startet (inkl. was
      bei der Windows-Sicherheitsabfrage und der UAC-Abfrage zu klicken ist) → jedes GUI-Feld
      mit einem halben Satz erklären → wie man den richtigen Stick erkennt → wie lange es dauert
      → Stick sicher entfernen.
   C) Thin Client installieren: LAN-Kabel und Stick rein → Boot-Menü-Taste als kleine Tabelle
      pro Hersteller (Dell, HP, Lenovo, Fujitsu, IGEL) → was man auf dem Bildschirm sieht
      (15-s-Warnung, Dauer, Report 10 min, Gerät schaltet aus) → Stick abziehen → einschalten.
   D) Fertig: was nach dem Einschalten passiert. Wo Report, Logs und connect.cmd liegen,
      und wie man per Doppelklick auf connect.cmd verbindet (Voraussetzung OpenSSH nennen,
      ab Windows 10 1809 vorhanden, sonst wie man es aktiviert).

4. "Wichtig" (max. 5 Bullets): Stick löscht jeden Rechner, von dem er bootet · privater
   Schlüssel liegt auf dem Stick, Stick sicher aufbewahren · logs/-Ordner nach Erfolg löschbar

5. "Wenn etwas nicht klappt": nur die 5 häufigsten Probleme, je eine Zeile Problem → Lösung,
   inklusive "Logs liegen auf dem Stick unter /reports/<hostname>/logs/".
   Alles Weitere nach docs/FEHLERBEHEBUNG.md.

6. Ganz unten kurze Links: VM-Test (nach docs/VM-TEST.md auslagern, Hinweis: Hyper-V
   braucht Windows Pro/Enterprise), Projektstruktur, Lizenz.

REGELN:
- Deutsch, Du-Form, kurze Sätze, keine Fachwörter ohne halben Satz Erklärung.
- Jeder Schritt: eine Handlung, das erwartete Ergebnis, nichts voraussetzen.
- Befehle immer als kopierbarer Codeblock.
- Lieber auslagern als die README aufblähen; Ziel: Schritte 1–3 passen auf zwei Bildschirmseiten.
- Am Ende: Liste der geänderten und neuen Dateien.
```

## Nachtrag 2026-12-09 (4): Legacy-BIOS zusätzlich zu UEFI (wörtlich)

```
Neue Funktion: Der Stick soll zusätzlich auf Rechnern mit Legacy-BIOS (MBR-Boot) booten
und installieren. UEFI mit Secure Boot muss genauso funktionieren wie bisher.
Lies zuerst den aktuellen Stand (Build-Skript, grub.cfg, early.sh, late.sh,
thinclient-readonly.sh, Doku) und ändere nur, was dafür nötig ist.

ZIEL
- EIN Stick bootet beides: UEFI (mit und ohne Secure Boot) UND Legacy-BIOS. Keine Auswahl
  in der GUI. Eine Auswahl nur dann einbauen, wenn sich im Test zeigt, dass beides
  gleichzeitig nicht zuverlässig geht. Dann mir das begründen.
- Der Thin Client wird automatisch in dem Modus installiert, in dem er gebootet wurde
  (UEFI → GPT mit ESP, BIOS → passendes Layout mit bios_grub bzw. MBR, so wie Subiquity/curtin
  es vorsieht).

1. Stick-Aufbau (Build-Skript)
   - Partitionstabelle MBR statt GPT, erste Partition FAT32 und aktiv (bootfähig),
     Datenpartition wie bisher. Labels, Prüfsummen und Schreibbarkeit bleiben unverändert.
   - UEFI: EFI/BOOT mit signiertem shim + GRUB wie bisher (Secure Boot muss weiter gehen).
   - BIOS: einen Legacy-Bootloader einrichten, der denselben Autoinstall mit denselben
     Kernel-Parametern startet wie der UEFI-Weg. Windows kann das nicht mit Bordmitteln.
     Wähle die schlankste zuverlässige Lösung, die unter Windows läuft (z. B. syslinux für
     Windows oder fertige GRUB-i386-pc-Images). Bedingungen: kein Linux und kein WSL auf dem
     Bau-PC nötig, das Tool lädt das Skript selbst von einer offiziellen Quelle mit fest
     hinterlegter Prüfsumme, und die Lizenz des Tools ist mit unserer Lizenz (Elastic License
     2.0) und dem Mitliefern vereinbar. Begründe die Wahl in docs/ARCHITEKTUR.md.
   - Beide Bootwege nutzen eine gemeinsame Quelle für die Kernel-Parameter, damit sie nie
     auseinanderlaufen.

2. Schutz vor Endlos-Neuinstallation
   - Der bestehende Schutz (Marker /etc/thinclient-builder.installed) muss auch im BIOS-Weg
     greifen. Wenn das im Legacy-Bootloader nicht gleich lösbar ist, eine gleichwertige
     Lösung finden und dokumentieren.

3. Installationsskripte prüfen
   - early.sh, late.sh, error.sh, thinclient-readonly.sh und alles andere auf UEFI-
     Annahmen durchsuchen (efibootmgr, /boot/efi, EFI-Mount, grubenv, Secure-Boot-Abfragen,
     Bootreihenfolge) und für BIOS korrekt machen.
   - Nur-Lesen-Modus und Terminal-Sperre müssen in beiden Modi funktionieren.
   - Den Bootmodus erkennen (/sys/firmware/efi vorhanden oder nicht) und ins Log schreiben.

4. Report
   - Neue Zeile "Bootmodus: UEFI (Secure Boot an/aus) / Legacy-BIOS".

5. Test (Proxmox)
   - Beide Modi testen: TEST-VM mit OVMF (Secure Boot an) und mit SeaBIOS.
   - Das bisherige Steuerskript kann den BIOS-Typ der TEST-VM vermutlich nicht
     umschalten. Falls nicht: NICHT selbst umgehen, sondern mir am Ende einen fertigen,
     kompletten Prompt für meine Proxmox-Verwaltungsinstanz geben. Er soll das Steuerskript um
     einen Befehl erweitern, der nur bei der TEST-VM zwischen OVMF und SeaBIOS umschaltet
     (bzw. eine zweite Test-VM mit SeaBIOS anlegt, falls das sauberer ist), inklusive
     Rechte-Prüfung, Tests und Ergänzung der Home-Assistant-Doku.
   - Bis dahin alles testen, was ohne BIOS-VM geht, vor allem dass UEFI mit Secure Boot
     unverändert funktioniert (kein Rückschritt).

6. Doku und Abschluss
   - README (Voraussetzungen: "UEFI oder Legacy-BIOS"), ARCHITEKTUR.md, FEHLERBEHEBUNG.md
     (z. B. "Stick wird im BIOS nicht angezeigt") und STATUS.md aktualisieren.
   - Tests in tests/ ergänzen.
   - Version auf v0.2.0 erhöhen.
   - Am Ende: Liste der geänderten Dateien, was getestet ist und was noch im BIOS-Test fehlt.
```
