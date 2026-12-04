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
