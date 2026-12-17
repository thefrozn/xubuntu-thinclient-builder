# Glossar

Neue Begriffe kommen zuerst hierher.

- **admin / user:** Die zwei Konten auf dem Thin Client. `admin` ist das Wartungskonto mit
  Adminrechten (SSH nur mit Schlüssel). `user` meldet sich automatisch an und hat keine Adminrechte.
- **Ausführungsrichtlinie (Execution Policy):** Windows-Regel, welche PowerShell-Skripte laufen
  dürfen. `RemoteSigned`: Skripte aus dem Internet nur signiert oder entsperrt. `AllSigned`: nur
  signierte Skripte. Per Gruppenrichtlinie gesetzt, hat sie Vorrang vor `-ExecutionPolicy Bypass`.
- **Automatische RDP-Anmeldung:** Optional. Der Thin Client verbindet sich ohne Anmeldefenster
  mit gespeichertem Windows-Passwort. Bequem, aber das Passwort liegt auf Stick und Gerät.
- **Autoinstall:** Die unbeaufsichtigte Installation von Ubuntu/Xubuntu. Sie liest ihre Einstellungen
  aus einer Datei auf dem Stick und stellt keine Fragen.
- **Bootmodus:** Ob der Rechner per UEFI oder per Legacy-BIOS gestartet ist. Der Thin Client wird im
  selben Modus installiert, in dem er vom Stick gestartet ist.
- **Cisco Secure Client:** VPN-Programm von Cisco. Optional; das Paket stellt deine IT bereit.
- **connect.cmd:** Datei im Report-Ordner auf dem Stick. Ein Doppelklick öffnet eine SSH-Verbindung
  als `admin` zum Gerät.
- **Diagnose-Logs:** Der Ordner `logs\` im Report-Ordner. Nur für die Fehlersuche.
- **Domäne:** Der Windows-Anmeldebereich der Firma, z. B. `FIRMA`. Wird bei der RDP-Anmeldung
  mitgeschickt.
- **Firmen-PC:** Der Rechner oder Server, auf dem gearbeitet wird. Der Thin Client zeigt nur dessen
  Bildschirm.
- **FreeRDP / Remmina:** Zwei RDP-Programme unter Linux. Standard ist FreeRDP.
- **GRUB:** Der Bootloader, der Linux startet. Auf dem Stick liegt für Legacy-BIOS GNU GRUB 2.12.
- **Kiosk:** Der Thin Client zeigt nach dem Start nur die Anmeldung am Firmen-PC, sonst nichts.
- **Legacy-BIOS:** Die ältere Firmware von PCs, vor UEFI. Auch „CSM“ oder „Legacy“ genannt.
- **MBR:** Die Partitionstabelle des Sticks. Sie funktioniert mit UEFI und Legacy-BIOS.
- **NLA (Network Level Authentication):** Bei Windows-RDP-Servern wird die Anmeldung geprüft, bevor
  die Sitzung startet. Ein falsches Passwort meldet der Thin Client dann selbst.
- **Nur-Lesen-Modus:** Änderungen auf dem Thin Client landen im RAM und sind nach einem Neustart weg.
- **RDP (Remote Desktop Protocol):** Das Windows-Protokoll für die Fernanmeldung am Firmen-PC.
- **Report:** Zusammenfassung einer Installation (Hardware, Netzwerk, Fingerabdrücke), am Bildschirm
  und auf dem Stick unter `reports\<gerätename>\`.
- **Server-Zertifikat (RDP):** Ausweis des Firmen-PCs. Der Thin Client merkt es sich beim ersten
  Verbinden und fragt nach, wenn es sich ändert. Die Prüfung lässt sich abschalten (unsicher: dann
  fällt nicht auf, wenn sich ein anderes Gerät als Firmen-PC ausgibt, „Man-in-the-Middle“).
- **Secure Boot:** UEFI-Funktion, die nur signierte Bootloader startet. Der Stick startet damit.
- **SSH:** Verschlüsselter Fernzugang zur Kommandozeile des Thin Clients.
- **Stick-Partitionen:** `TCBOOT` (versteckt, Startdateien) und `TCDATA` (sichtbar, Konfiguration und
  Reports).
- **Terminal-Sperre:** `user` kann kein Terminal öffnen, `admin` schon.
- **Thin Client:** Ein kleiner, meist alter PC, der nur als Bildschirm für den Firmen-PC dient.
- **Übersichtsseite:** `Thin-Clients-Uebersicht.cmd` auf dem Stick. Zeigt alle installierten Geräte im
  Browser, mit Verbinden, Log und Updates per Klick. Läuft nur auf dem eigenen PC.
- **UEFI:** Die moderne Firmware von PCs, Nachfolger des BIOS.
- **Xubuntu:** Eine Ubuntu-Variante mit der schlanken Oberfläche Xfce. Wird auf dem Thin Client
  installiert.
