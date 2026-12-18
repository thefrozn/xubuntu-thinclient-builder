# Glossar

[English](en/GLOSSARY.md)

Neue Begriffe kommen zuerst hierher.

- **admin / user:** Die zwei Konten auf dem Thin Client. `admin` ist das Wartungskonto mit
  Adminrechten (SSH nur mit Schlüssel). `user` meldet sich automatisch an und hat keine Adminrechte.
- **Ausführungsrichtlinie (Execution Policy):** Windows-Regel, welche PowerShell-Skripte laufen
  dürfen. `RemoteSigned`: Skripte aus dem Internet nur signiert oder entsperrt. `AllSigned`: nur
  signierte Skripte. Per Gruppenrichtlinie gesetzt, hat sie Vorrang vor `-ExecutionPolicy Bypass`.
- **Auswahlliste:** Erscheint ab v0.4.1 am Thin Client vor jeder Anmeldung, wenn mehrere
  RDP-Verbindungen eingerichtet sind („Mit welchem PC verbinden?“).
- **Automatische RDP-Anmeldung:** Optional. Der Thin Client verbindet sich ohne Anmeldefenster
  mit gespeichertem Windows-Passwort. Bequem, aber das Passwort liegt auf Stick und Gerät.
- **Auth-Key (Tailscale):** Schlüssel, mit dem sich ein Gerät ohne Anmeldung im Browser im Tailnet anmeldet.
  Ab v0.8.0 für den Fernzugang; trägt den Tag `tag:thinclient`, sollte kurz gültig und nicht 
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
- **Fortschrittsanzeige:** Bildschirm „THIN CLIENT WIRD INSTALLIERT“ während der Installation, mit
  Schritt 1 bis 6, Laufzeit und Gerätename. Danach kommt der Report.
- **Fernzugang (Tailscale):** Ab v0.8.0, optional (Standard aus): Der Thin Client meldet sich im Tailnet an und ist
  für die Admins von überall per SSH erreichbar, auch beim Kunden. Aus dem Tailnet kommt nur Port 22 herein.
- **Fernwartung:** Ab v0.4.3 lässt sich der Bildschirm eines Thin Clients von Windows aus ansehen und
  bedienen (Knopf **Bildschirm** der Übersicht). Standard: an, der Benutzer muss jedes Mal zustimmen.
- **FreeRDP / Remmina:** Zwei RDP-Programme unter Linux. Standard ist FreeRDP.
- **Geräte-Freigabe (Device approval):** Einstellung im Tailnet. Ein neu angemeldetes Gerät ist erst erreichbar, wenn
  ein Admin es in der Konsole freigibt (
- **GRUB:** Der Bootloader, der Linux startet. Auf dem Stick liegt für Legacy-BIOS GNU GRUB 2.12.
- **Headscale:** Freier Server zum Selbstbetreiben, der die Koordination von Tailscale übernimmt. Statt tailscale.com
  trägst du beim Stick-Bau dessen Adresse ein (`https://...`).
- **Inventar:** Ab v0.6.0 die Liste der Thin Clients im ThinClientManager: je Gerät eine Datei
  `data\clients\<gerät>.json` (Hardware, IP, MAC, Version, Optionen, letzter Status) und ein Ordner mit
  Report und Logs. Ohne private Schlüssel und Passwörter.
- **Konflikt (Abgleich):** Ab v0.7.0: Dieselbe Datei wurde lokal und im zentralen Ordner geändert.
  Beide Versionen bleiben; im Reiter **Backup** wird entschieden, welche gilt.
- **KeePassXC:** Freier Passwort-Manager. Der Tresor ist eine KeePassXC-Datei; der ThinClientManager
  nutzt dessen Kommandozeilenprogramm `keepassxc-cli`.
- **Kiosk:** Der Thin Client zeigt nach dem Start nur die Anmeldung am Firmen-PC, sonst nichts.
- **Legacy-BIOS:** Die ältere Firmware von PCs, vor UEFI. Auch „CSM“ oder „Legacy“ genannt.
- **Master-Passwort:** Das eine Passwort, mit dem der Tresor verschlüsselt ist. Wird nirgends
  gespeichert und lässt sich nicht zurückholen.
- **MBR:** Die Partitionstabelle des Sticks. Sie funktioniert mit UEFI und Legacy-BIOS.
- **NLA (Network Level Authentication):** Bei Windows-RDP-Servern wird die Anmeldung geprüft, bevor
  die Sitzung startet. Ein falsches Passwort meldet der Thin Client dann selbst.
- **Nur-Lesen-Modus:** Änderungen auf dem Thin Client landen im RAM und sind nach einem Neustart weg.
- **OAuth-Client (Tailscale):** Zugang für Programme zur Tailscale-API, mit Client-ID und Secret und nur den
  gewählten Rechten. Der ThinClientManager braucht „Devices: Core“, um Thin Clients freizugeben und zu entfernen.
  Das Secret liegt nur im Tresor.
- **Protokoll (`audit.log`):** Ab v0.7.0 die Datei im zentralen Ordner, in der steht, wer (Windows-
  Benutzer, Rechner) wann was im ThinClientManager gemacht hat. Ohne Passwörter.
- **RDP (Remote Desktop Protocol):** Das Windows-Protokoll für die Fernanmeldung am Firmen-PC.
- **Report:** Zusammenfassung einer Installation (Hardware, Netzwerk, Fingerabdrücke), am Bildschirm
  und auf dem Stick unter `reports\<gerätename>\`.
- **Rückfrage vor dem Löschen:** Ab v0.4.5 (Standard an). Liegt schon etwas auf der Platte, löscht der
  Stick erst, wenn am Gerät ein vierstelliger Zufallscode eingetippt wird; sonst schaltet er aus.
- **Server-Zertifikat (RDP):** Ausweis des Firmen-PCs. Der Thin Client merkt es sich beim ersten
  Verbinden und fragt nach, wenn es sich ändert. Die Prüfung lässt sich abschalten (unsicher: dann
  fällt nicht auf, wenn sich ein anderes Gerät als Firmen-PC ausgibt, „Man-in-the-Middle“).
- **Secure Boot:** UEFI-Funktion, die nur signierte Bootloader startet. Der Stick startet damit.
- **Sicherung (`.tcbak`):** Verschlüsselte Datei mit Einstellungen, Reports und SSH-Schlüsseln eines
  Sticks. Wird in „Stick verwalten“ erstellt und mit eigenem Passwort geöffnet. Ab v0.7.0 gibt es auch
  eine Sicherung der Daten des ThinClientManager (Verbindungen, Inventar, Tresor, Einstellungen),
  im Reiter **Backup**.
- **Sperre (`sync.lock`):** Ab v0.7.0 die Datei im zentralen Ordner, solange jemand abgleicht. Sie
  nennt Benutzer, Rechner und Zeit; nach 10 Minuten gilt sie als verwaist und wird entfernt.
- **SSH:** Verschlüsselter Fernzugang zur Kommandozeile des Thin Clients.
- **Stick-Partitionen:** `TCBOOT` (versteckt, Startdateien) und `TCDATA` (sichtbar, Konfiguration und
  Reports).
- **Stick verwalten:** `Stick-verwalten.cmd` auf dem Stick. Einstellungen ändern, Updates einspielen,
  sichern, wiederherstellen oder mit neuem Xubuntu neu bauen, ohne von vorn anzufangen.
- **Tag (Tailscale):** Kennzeichen eines Geräts im Tailnet, z. B. `tag:thinclient`. Die Regeln im Tailnet erlauben
  Zugriffe nach Tags. Ein getaggtes Gerät gehört keiner Person.
- **Tailnet:** Das private Netz aus allen Geräten, die bei Tailscale (oder Headscale) zu deinem Konto gehören.
- **Tailscale:** Dienst für ein privates Netz über WireGuard. Geräte verbinden sich direkt und verschlüsselt, auch
  hinter Routern ohne Portfreigabe.
- **Terminal-Sperre:** `user` kann kein Terminal öffnen, `admin` schon.
- **Thin Client:** Ein kleiner, meist alter PC, der nur als Bildschirm für den Firmen-PC dient.
- **thinclient-rdp:** Werkzeug auf dem Thin Client, ändert die RDP-Einstellungen (Knopf **RDP** der
  Übersicht).
- **ThinClientManager:** Ab v0.5.0 das portable Verwaltungstool (Ordner `ThinClientManager`, Start
  mit `Start.cmd`). Reiter Sticks, Thin Clients, Verbindungen, Backup, Einstellungen. Siehe
  [Handbuch](HANDBUCH.md#thinclientmanager-verwaltungstool).
- **Übersichtsseite:** `Thin-Clients-Uebersicht.cmd` auf dem Stick. Zeigt alle installierten Geräte im
  Browser, mit Verbinden, Log und Updates per Klick. Läuft nur auf dem eigenen PC.
- **Tresor:** Ab v0.6.0 die verschlüsselte Datei `data\tresor.kdbx` des ThinClientManager mit den
  privaten SSH-Schlüsseln der Thin Clients und Passwörtern. Öffnet sich nur mit dem Master-Passwort.
- **UEFI:** Die moderne Firmware von PCs, Nachfolger des BIOS.
- **Vom Stick übernehmen:** Ab v0.6.0: Der ThinClientManager holt neue Reports vom Stick ins Inventar und
  den privaten Schlüssel in den Tresor; erst nach erfolgreicher Prüfung wird der Schlüssel auf dem Stick gelöscht.
- **Verbindung (ThinClientManager):** Eine gespeicherte RDP-Verbindung (Name, Server, Domäne,
  Anmeldeart, optional Cisco). Das Windows-Passwort der automatischen Anmeldung liegt nur im Tresor.
  Beim Bau eines Sticks werden die gewünschten angehakt.
- **VNC:** Verfahren, einen Bildschirm über das Netz zu übertragen und fernzubedienen. Hier nur über
  einen SSH-Tunnel genutzt (Server TigerVNC am Thin Client, Viewer TigerVNC unter Windows).
- **Xubuntu:** Eine Ubuntu-Variante mit der schlanken Oberfläche Xfce. Wird auf dem Thin Client
  installiert.
- **Zentraler Ordner:** Netzlaufwerk, das im ThinClientManager eingetragen ist. Von dort holt er
  neue Versionen; ab v0.7.0 gleicht er dorthin Verbindungen, Inventar und Tresor ab (**Abgleich**).
