# Tests

[English](en/TESTS.md)

Was getestet ist, in welcher Konstellation, und was nicht. Stand: v0.3.2 (Dezember 2026).
Begriffe: [Glossar](GLOSSAR.md).

**Wichtig:** Alle Installationstests liefen in virtuellen Maschinen. Auf echter Thin-Client-Hardware
ist v0.3.2 noch nicht getestet.

## Testumgebung

- **Thin Client:** virtuelle Maschine (QEMU/KVM unter Proxmox), 2 Kerne, 4 GB RAM, 32-GB-Platte,
  Netzwerk per DHCP.
- **Firmware:** wahlweise UEFI (OVMF) mit Secure Boot und den Microsoft-Schlüsseln oder
  Legacy-BIOS (SeaBIOS).
- **Stick:** virtueller 16-GB-USB-Stick (USB 3, Wechseldatenträger), gebaut unter Windows 11 Pro mit
  Windows PowerShell 5.1.
- **RDP-Ziel Linux:** Debian 13 mit Xfce und xrdp 0.10.1 (TLS, ohne NLA).
- **RDP-Ziel Windows:** Windows 11 Pro mit NLA (TLS), lokales Konto mit Domäne = Rechnername.
- Alle Tests im Schnellmodus (volle CPU). Messungen auf schwacher Hardware gibt es nicht.

## Getestete Konstellationen

### UEFI + Secure Boot · FreeRDP · Linux-Server (xrdp)

- Stick startet mit Secure Boot, Warnung mit 15-Sekunden-Countdown erscheint.
- Installation läuft allein durch (ca. 15–17 min), Report mit „UEFI (Secure Boot an)“, keine
  Warnungen, Stick-Prüfung OK, danach schaltet sich das Gerät aus.
- Nach dem Einschalten erscheint der Anmeldedialog von selbst; Enter im Passwortfeld verbindet.
- Sitzung im Vollbild, Zertifikat wird ohne Rückfrage gemerkt, deutsche Tastatur kommt an.
- Abmelden auf dem Server → Anmeldedialog sofort wieder.
- Server aus → „Warte auf Firmen-PC“; Server wieder da → Anmeldedialog von selbst (ca. 50 s).
- Server weg beim Klick auf „Verbinden“ → nach ca. 10 s „Warte auf Firmen-PC“.
- Zweiter Start mit gestecktem Stick → Menü „bereits installiert“, danach startet die interne Platte.

### Legacy-BIOS · FreeRDP · Linux-Server (xrdp)

- BIOS startet vom Stick (GRUB 2.12), Installation läuft allein durch.
- Report „Bootmodus: Legacy-BIOS“, Log „grub-pc ist installiert“, Platte GPT mit BIOS-Boot-Partition.
- Start von der Platte → Kiosk → RDP-Sitzung.
- Zweiter Start mit gestecktem Stick → Menü „bereits installiert“ → nach 10 s startet die interne
  Platte. (Ein Fehler dabei wurde gefunden, behoben und nachgetestet.)

### Legacy-BIOS · FreeRDP · Windows 11 mit NLA

- Falsches Passwort → Meldung „Verbindung fehlgeschlagen … Benutzername/Passwort prüfen“, danach
  Anmeldedialog von selbst.
- Richtiges Passwort → Windows-Sitzung im Vollbild, Maus und deutsche Tastatur funktionieren.
- Abmelden auf dem Server → Anmeldedialog sofort wieder.
- Server aus → „Warte auf Firmen-PC“, nach ca. 3 min „Der Firmen-PC … ist nicht erreichbar“, danach
  automatisch neuer Versuch.

### UEFI + Secure Boot · FreeRDP · Windows 11 mit NLA, Servername per mDNS

![Windows-Desktop im Vollbild auf dem Thin Client nach der Anmeldung mit FreeRDP](bilder/test-uefi-freerdp-windows.png)

- Server als Name statt IP eingetragen (`firmen-pc.local`, aufgelöst per mDNS im lokalen Netz).
- Installation ohne Warnungen, Report „UEFI (Secure Boot an)“.
- Anmeldedialog erscheint von selbst, Enter verbindet, Windows-Sitzung im Vollbild.
- Der Ablauf ist im Bild auf der [Startseite](../README.md) zu sehen.

### UEFI + Secure Boot · FreeRDP · Windows 11 mit NLA · automatische Anmeldung (v0.3.0)

- Installation ohne Warnungen, Report „RDP-Anmeldung: AUTOMATISCH als …“. Das Windows-Passwort
  steht in keinem Log und keinem Report auf dem Stick und auf dem PC (gesucht im Klartext und
  Base64-kodiert), die Geheimnisprüfung meldet „OK“.
- Nach dem Einschalten verbindet das Gerät ohne Anmeldefenster.
- Abmelden auf dem Server → Rückfrage „Die Verbindung zum Firmen-PC wurde beendet.“ mit „Verbinden“.
- Passwort auf dem Server geändert → **ein** Fehlversuch, Meldung „Automatische Anmeldung
  fehlgeschlagen“, danach das Fenster „Anmelden als …“ mit nur einem Passwortfeld.
- In diesem Fenster: Enter verbindet; falsches Passwort → Meldung; „Anderer Benutzer“ öffnet das
  Fenster mit Benutzername und Passwort; Anmeldung damit erfolgreich.
- Gefunden und behoben: Ein Klick auf „Verbinden“ ohne Passwort hat einen Fehlversuch ausgelöst
  (zählt zur Kontosperre). Jetzt wird ohne Passwort nicht verbunden (automatischer Test; auf dem
  Gerät noch nicht nachgetestet).
- „Benutzername merken“ ist nur automatisch getestet (gleiche Fenster wie oben).
- Zweiter Lauf mit Platzhaltern (`firmen-pc.local`, Konto „Max Muster“): Gerät einschalten →
  Windows-Desktop ohne eine einzige Eingabe.

![Automatische Anmeldung: Windows zeigt „Willkommen, Max Muster“, ohne Eingabe am Thin Client](bilder/anmeldung.png)

### UEFI + Secure Boot · Remmina · Windows 11 mit NLA

- Remmina startet nach dem Login von selbst im Vollbild, eigene Anmeldemaske mit vorbelegter Domäne.
- Falsches Passwort → Remmina fragt erneut (ohne Fehlermeldung).
- Richtiges Passwort → Windows-Sitzung, Maus und deutsche Tastatur funktionieren.
- Abmelden oder „Schließen“ → Anmeldung startet von vorn.
- Unterschied zu FreeRDP: Remmina fragt nach jedem Neustart einmal nach dem Server-Zertifikat.
- v0.3.1, „Benutzername fest“ (`max`, Server `firmen-pc.local`): Remmina zeigt den Benutzer
  vorbelegt, Passwort eintippen, Enter → Windows-Desktop.

![Remmina: Benutzer max vorgegeben, nur das Passwort eingeben](bilder/anmeldung-remmina.png)

### Stick-Bau unter FIPS-Modus (v0.3.2)

- Windows-VM mit eingeschaltetem FIPS-Modus (`FipsAlgorithmPolicy`): Der Code bis v0.3.1 bricht mit
  „nicht Teil der FIPS-überprüften kryptographischen Algorithmen“ ab (MD5), wie auf einem Firmen-PC gemeldet.
- Unter FIPS laufen: Passwort-Hash SHA-512-crypt (offizieller Testvektor), Zufalls-Salt, SHA-256-Prüfung.
- Stick mit v0.3.2 gebaut und installiert (UEFI + Secure Boot): Installation erfolgreich, Stick-Prüfung OK.
  Die Medienprüfung des Installers meldet `skip`; die gekürzte Prüfsummenliste stört also nicht.
- Kompletter Bau mit v0.3.5 unter FIPS (Windows-VM, `FipsAlgorithmPolicy=1`, MD5 nachweislich gesperrt):
  Release-ZIP von GitHub geladen (SHA-256 geprüft), Bau über den Fenster-Weg auf eine virtuelle Platte
  (`-VhdxPath`, denn der Test-Stick lässt sich an diese VM nicht anhängen). Zweimal erfolgreich: einmal
  mit ISO aus dem Cache, einmal mit frischem ISO-Download und SHA-256-Prüfung. Passwort-Hashes unter FIPS
  erzeugt, kein Klartext auf der Platte, Startsektoren geprüft.
- Diese virtuelle Platte wurde nicht gebootet; die Installation mit identischem Code ist oben getestet.
- **Echter Stick unter FIPS (v0.3.5):** Die Bau-VM selbst lief im FIPS-Modus (MD5 und SHA1Managed in
  Windows PowerShell 5.1 nachweislich gesperrt). Bau über den Fenster-Weg auf den Test-Stick: erfolgreich.
  Installation davon (UEFI + Secure Boot): ERFOLGREICH nach 28 Minuten, Stick-Prüfung OK, keine Geheimnisse
  in den Logs. Zweiter Bau mit leerem Zwischenspeicher: ISO, GRUB-Paket und GPL-Text frisch geladen und per
  SHA-256 geprüft, erfolgreich. Alle automatischen Tests und der Selbsttest bestehen unter FIPS.
- Unter FIPS ist dabei **nichts gescheitert**. Der Builder nutzt unter Windows nur SHA-256, SHA-512 und den
  Windows-Zufallsgenerator; MD5 und SHA-1 kommen nicht vor (automatischer Test).

### Stick-Bau über den Fenster-Weg (v0.3.4/v0.3.5)

- Der Bau lief im selben Hintergrund-Runspace wie im Fenster (Testschalter `TC_BUILD_VIA_RUNSPACE=1`),
  auch über die Stelle, an der v0.3.2 im Fenster abbrach.
- Installation vom Stick (UEFI + Secure Boot): erfolgreich, Stick-Prüfung OK, Geheimnis-Prüfung OK.
  Dauer diesmal ca. 29 Minuten; während der Installation ist zeitweise der Live-Desktop zu sehen.
- Neue automatische Tests: jede PowerShell-Datei ohne Syntaxfehler; der Hintergrund-Bau bekommt jede
  benötigte Funktion (beide mit Gegenprobe).

### Nur-Lesen-Modus und Terminal-Sperre (UEFI + Secure Boot)

- Platte schreibgeschützt, Testdatei nach Neustart weg, Aus- und Einschalten per Befehl mit Neustart.
- `user` bekommt beim Terminal „Keine Berechtigung“, `admin` darf Terminals starten.
- Kein fehlgeschlagener Systemdienst.

### UEFI + Secure Boot · FreeRDP · Windows 11 mit NLA · Nur-Lesen-Modus · Zertifikatswechsel (v0.3.7)

- Installation ohne Warnung; neue Kontrolle der automatischen Anmeldung (LightDM) und der sudo-Freigabe
  für `thinclient-persist` bestanden.
- Erststart: automatische Anmeldung, Kiosk, Verbindung über den neuen Weg (`/args-from:fd:3`).
- „Benutzername merken“ im Nur-Lesen-Modus: Name nach Neustart noch da.
- Windows erzeugt ein neues RDP-Zertifikat, Thin Client neu gestartet: Die Frage „Sicherheitszertifikat
  hat sich geändert“ erscheint (das alte Zertifikat hat den Neustart überstanden). Nach „Annehmen“
  verbindet er wieder.
- Erster Lauf mit `/args-from:stdin` hing an dieser Stelle ohne Meldung; danach behoben und erneut
  installiert.

![Frage nach geändertem Server-Zertifikat](bilder/test-zertifikat-geaendert.png)

### UEFI + Secure Boot · FreeRDP und Remmina · Windows 11 mit NLA · Zertifikat nicht prüfen (v0.3.8)

- Stick mit „Zertifikat des RDP-Servers nicht prüfen“: Zusammenfassung, Build-Log und Report weisen
  auf das Risiko hin, die Installation lief ohne Warnung durch.
- FreeRDP, Nur-Lesen-Modus, „Benutzername merken“: Erste Verbindung ohne Rückfrage. Danach erzeugt
  Windows ein neues RDP-Zertifikat. Nach dem Abmelden verbindet der Thin Client trotzdem sofort, ohne
  Frage nach dem Zertifikat (Bild).
- Remmina, Benutzername und Passwort eingeben: Remmina verbindet ohne die sonst übliche
  Zertifikatsfrage beim ersten Verbinden.
- Den Umschalter `thinclient-rdpcert` am Gerät decken bisher nur die automatischen Tests ab.

![Erneute Anmeldung nach Zertifikatswechsel, ohne Rückfrage](bilder/test-zertifikat-nicht-pruefen.png)

### UEFI + Secure Boot · Übersichtsseite am Windows-PC (v0.3.9)

- Stick gebaut, Thin Client installiert (Nur-Lesen aus), danach `Thin-Clients-Uebersicht.cmd`
  direkt vom Stick gestartet: Der Browser öffnet die Liste mit dem Gerät, Version, Datum und
  „erreichbar: ja“ (Bild, IP und Gerätename durch Platzhalter ersetzt).
- **Verbinden:** SSH-Fenster als `admin`, ohne Rückfrage zum Host-Schlüssel (geprüft über den
  Gerätenamen). Nach dem Schließen ist der temporäre Schlüssel gelöscht.
- **Updates:** fragt nach dem Passwort von `admin`, spielt die Updates ein, räumt alte Kernel auf und
  fragt nach dem Neustart. Nach „j“ startet das Gerät neu und ist wieder im Kiosk.
- Nachträglich am Gerät `sudo thinclient-readonly on` und Neustart (damit auch `thinclient-readonly`
  am Gerät getestet): **Updates** verweigert dann mit Hinweis („Nur-Lesen-Modus ist eingeschaltet“).
- **Log:** zeigt Status, Report und die Liste der Diagnose-Logs.
- Ob Windows beim Start der Übersicht eine Firewall-Abfrage zeigt, ließ sich in diesem Lauf nicht
  sicher klären (es stand bereits eine offene Abfrage aus einem früheren Test auf dem Bildschirm).

![Übersichtsseite mit dem installierten Test-Thin-Client](bilder/test-uebersicht.png)

### UEFI + Secure Boot · Stick verwalten · Fortschrittsanzeige · Updates später (v0.4.0)

- **Stick verwalten** an einem Stick aus v0.3.9 (am Windows-PC, Programm als Administrator):
  - „Vorhandenen Stick verwalten“ → aktualisiert auf v0.4.0: `builder\` und `Stick-verwalten.cmd`
    liegen auf dem Stick, SSH-Schlüssel und Reports unverändert, Startbereich (MBR) unverändert.
  - **Einstellungen ändern** (Schutz und Terminal-Sperre aus): danach steht es so in der
    Konfiguration und im Startmenü des Sticks; die Boot-Partition ist wieder ausgeblendet.
  - **Sichern** und **Wiederherstellen**: alle 39 Dateien (Reports, Schlüssel, Einstellungen)
    byte-gleich zurück; falsches Passwort und veränderte Sicherung werden erkannt.
  - **Neu bauen** vom Programm auf dem Stick selbst: Stick gelöscht und mit Xubuntu 26.04.1 neu
    geschrieben, alle 39 Report-Dateien unverändert zurück (Prüfsummen verglichen), keine Reste im
    Temp-Ordner.
- Installation vom verwalteten Stick: Report „Builder v0.4.0“, die geänderte Einstellung (Terminal
  frei) ist angekommen, Stick-Prüfung OK, Gerät schaltet aus.
- **Fortschrittsanzeige:** Nach dem Countdown steht „THIN CLIENT WIRD INSTALLIERT“ mit Schritt 1–6,
  Laufzeit und Gerätename; die Installation läuft dabei ohne Hänger durch, am Ende kommt der Report.
- **Updates später** (neuer Standard): Installation 13 statt 18,5 Minuten (2 Kerne, 4 GB). Der
  Update-Schritt dauert 3 Sekunden, die Sperre wird danach wieder entfernt, der Report sagt „Updates:
  NICHT bei der Installation“.
- **Knöpfe der Übersicht am installierten Gerät** (Windows 11 mit NLA als Firmen-PC):
  - **RDP**, Nur-Lesen aus: Benutzer gesetzt, Anmeldeart „automatisch“, Passwort gespeichert
    (zwei verschiedene Eingaben werden abgelehnt), Neustart → das Gerät ist ohne Dialog in der
    Windows-Sitzung.
  - **Nur-Lesen** einschalten → nach dem Neustart läuft das System als Overlay.
  - **RDP** bei Nur-Lesen an: Hinweis erscheint, Anmeldeart zurück auf „Benutzername merken“,
    Passwort gelöscht, Neustart → beides bleibt erhalten (auch auf der echten Platte), Nur-Lesen
    bleibt an, der Anmeldedialog erscheint wieder.
  - **Updates** bei Nur-Lesen an: „n“ ändert nichts; „j“ schaltet Nur-Lesen aus und startet neu.
    Danach **Updates**: 391 Pakete aktualisiert, alter Kernel entfernt (ca. 9 min). Danach
    **Nur-Lesen** wieder an → neuer Kernel, Overlay aktiv, keine Updates offen, Kiosk startet.

![Fortschrittsanzeige während der Installation (Gerätename durch Platzhalter ersetzt)](bilder/test-fortschritt.png)

### UEFI + Secure Boot · FreeRDP · Windows 11 mit NLA · zwei RDP-Verbindungen (v0.4.1)

- Stick mit **Einstellungen ändern** auf zwei Verbindungen umgestellt: 1 = „Windows (eingeben)“
  (Benutzername merken), 2 = „Windows automatisch“ (automatische Anmeldung mit Testkonto). Die
  Zusammenfassung nennt beide, die Warnung zum gespeicherten Passwort kommt für Verbindung 2.
- Installation 16 Minuten (2 Kerne, 4 GB, Updates später). Der Report nennt „RDP-Verbindungen: 2“
  mit beiden Namen.
- Erster Start: **Auswahlliste** „Mit welchem PC verbinden?“ mit beiden Verbindungen.
  - „Windows automatisch“ → ohne Dialog in der Windows-Sitzung.
  - In Windows abgemeldet → die Liste erscheint wieder.
  - „Windows (eingeben)“ → Anmeldedialog mit dem Namen der Verbindung im Titel.
  - **Abbrechen** im Anmeldedialog → zurück zur Liste.
![Auswahlliste mit zwei RDP-Verbindungen (Server-Adresse durch Platzhalter ersetzt)](bilder/test-auswahlliste.png)

### UEFI + Secure Boot · FreeRDP · Windows 11 mit NLA · mehrere RDP-Verbindungen · Nur-Lesen-Modus (v0.4.1/v0.4.2)

- Stick mit zwei Verbindungen und Nur-Lesen ab der Installation. Installation 12,5 Minuten, Report:
  „Nur-Lesen-Modus: EIN“ und beide Verbindungen.
- Die Auswahlliste erscheint auch bei aktivem Nur-Lesen. Die automatische Anmeldung (Verbindung 2)
  führt ohne Dialog in die Windows-Sitzung.
- Knopf **RDP** der Übersicht (per SSH als `admin`):
  - `n` legt Verbindung 3 an, danach Domäne und „Benutzername merken“ für Verbindung 3 (`w` → 3).
    Nach dem Neustart steht sie in der Liste, Nur-Lesen bleibt an.
  - Anmeldung über Verbindung 3, in Windows abgemeldet: Der Benutzername steht danach auch auf der
    echten Platte. Nach dem Neustart fragt Verbindung 3 nur noch nach dem Passwort.
  - `x` löscht Verbindung 3; auch das bleibt nach dem Neustart.
- **Dabei gefunden und in v0.4.2 behoben:**
  - In v0.4.1 startete der Knopf RDP nicht, weil die Befehlszeile zu lang war.
  - Der gemerkte Name einer gelöschten Verbindung blieb liegen.
  - Nach der Korrektur am Gerät geprüft: Neue Verbindung 3 anlegen und löschen entfernt den alten
    Namen, auch unter `/run/rootfsbase`.

![Verbindung 3 nach dem Neustart im Nur-Lesen-Modus: nur noch das Passwort (Adresse und Benutzer durch Platzhalter ersetzt)](bilder/test-nurlesen-gemerkt.png)

### UEFI + Secure Boot · FreeRDP · Windows 11 mit NLA · Fernwartung mit Zustimmung (v0.4.3/v0.4.4)

- Stick mit v0.4.3 frisch installiert (ca. 13 min). Report: „Fernwartung (VNC) : an, Benutzer muss
  jedes Mal zustimmen“, keine Warnung, VNC-Server installiert.
- Am Thin Client läuft eine Windows-Sitzung im Vollbild. Knopf **Bildschirm** (Testtreiber mit demselben
  Skript, Tunnel und Wächter wie die Übersicht):
  - Beim ersten Mal lädt die Übersicht den Viewer; die Prüfsumme passt.
  - Das Fenster „Fernwartung – Erlauben?“ erscheint **über** der Vollbild-Sitzung.
  - Nach „Erlauben“ öffnet sich der Viewer. Am Gerät besteht genau eine Verbindung von `127.0.0.1`.
    Der Server lauscht nur auf localhost.
  - „Ablehnen“ beendet ohne Server; das Systemlog nennt Zustimmung, Start, Ende und Ablehnung.
- Menü: `z` (mit Warnung und Rückfrage) schaltet die Zustimmung ab und wieder an. `e` schaltet die
  Fernwartung aus; dann lehnt „Bildschirm“ ab und bietet das Einschalten an.
- **Dabei gefunden und in v0.4.4 behoben:**
  - Der Viewer stellte die Auflösung des Thin Clients auf 800x600, und sie blieb so. Jetzt lehnt der
    Server Größenänderungen ab, und der Viewer verlangt keine. Danach am Gerät geprüft: Die Auflösung
    bleibt bei 1280x800.
  - Der Hinweis „Fernwartung aktiv“ erschien nicht, weil `zenity --notification` sich sofort beendet.
    Jetzt ist er eine Meldung, die nicht abläuft. Am Gerät geprüft: Sie ist über der Vollbild-Sitzung
    sichtbar und verschwindet mit dem Ende der Sitzung.
  - Schließen des Viewers beendete die Sitzung nicht: Der Viewer kam sofort wieder. Jetzt endet die
    Sitzung wenige Sekunden nach dem Schließen. Am Gerät geprüft: Kein neuer Viewer, Hinweis weg.
- Nicht am Gerät geprüft (nur simuliert): Fernwartung ohne Zustimmung und das Nachinstallieren des
  VNC-Servers auf einem älteren Gerät. Der Viewer erscheint unter Windows nicht immer im Vordergrund,
  dann in der Taskleiste anklicken.

![Rückfrage „Fernwartung – Erlauben?“ über der Windows-Sitzung im Vollbild](bilder/test-vnc-zustimmung.jpg)

![Während der Fernwartung: Hinweis „Fernwartung aktiv“ oben rechts](bilder/test-vnc-aktiv.jpg)

### UEFI + Secure Boot · Rückfrage vor dem Löschen (v0.4.5)

- Stick per „Stick verwalten“ auf v0.4.5 aktualisiert, für den Test der Schutz für bereits
  installierte Thin Clients aus, Rückfrage an. Test-VM mit installiertem Thin Client (Platte nicht leer).
- Start vom Stick: Statt des Countdowns erscheint „ACHTUNG – DIESE PLATTE IST NICHT LEER“ mit Platte,
  Größe, Partitionstabelle, beiden Partitionen und einem vierstelligen Code.
  - Nur Enter: zählt nicht als Versuch. Zweimal falscher Code: „Falscher Code (2 von 3 Versuchen)“,
    der Code bleibt gleich.
  - Dritter falscher Code: „ABGEBROCHEN – ES WURDE NICHTS GELÖSCHT“, die VM schaltet sich aus. Auf dem
    Stick steht der Vermerk in `reports\abgebrochen.txt`, es wurde kein Report-Ordner angelegt.
    Danach startet die VM ohne Stick wie vorher in den Kiosk: Die Platte ist unverändert.
  - Neuer Start, richtiger Code: Die Installation beginnt sofort, ohne 15-Sekunden-Countdown, und
    läuft erfolgreich durch (ca. 14 min).
- Danach Schutz wieder an: Start vom Stick zeigt das Menü „Thin Client ist bereits installiert“.
  „NEU INSTALLIEREN“ gewählt: kein Code (Log: „Im Startmenue NEU INSTALLIEREN gewaehlt – keine weitere
  Rueckfrage“), 15-Sekunden-Countdown, Installation erfolgreich.
- Installiertes Gerät: kein GRUB-Passwort gesetzt (`/etc/default/grub`, `/etc/grub.d`). Das
  versteckte Startmenü ließ sich über die Testumgebung nicht öffnen (Tasten kommen zu spät an); der
  Weg zum Zurücksetzen des Passworts über GRUB ist deshalb **nicht getestet**.

![„ACHTUNG – DIESE PLATTE IST NICHT LEER“ mit Inhalt der Platte und vierstelligem Code](bilder/test-loeschen-code.png)

### Zentraler Ordner, Abgleich, Sicherung (v0.7.0)

- Windows 11 Pro, Windows PowerShell 5.1 und PowerShell 7, Benutzer **ohne** Adminrechte. Zwei
  „Mitarbeiter“ als zwei Datenordner auf einem PC, zentraler Ordner lokal und über die Netzfreigabe
  `\\localhost\…` (SMB).
- Abgleich: Hochladen, Holen, Ändern und Löschen kommen beim anderen an; nochmal abgleichen ändert
  nichts. Dieselbe Datei auf beiden Seiten geändert bzw. neu angelegt: Konflikt, beide Versionen
  bleiben, auch beim erneuten Abgleich wird nichts überschrieben. Beide Auflösungen (lokal behalten,
  zentral übernehmen) geprüft. Nicht erreichbarer Ordner: Meldung, nichts geändert.
- Sperre: zweiter Versuch gesperrt (Meldung nennt den Benutzer), fremde Sperre bleibt, verwaiste
  (30 min alt) wird übernommen. **Zwei echte Prozesse gleichzeitig** zählen je 25-mal einen Zähler
  unter der Sperre hoch: Ergebnis 50, nichts verloren.
- Tresor zusammenführen mit echtem `keepassxc-cli`: nur lokal bzw. nur zentral → kopiert; Einträge
  beider Seiten kommen überall an; gesperrter Tresor wird nicht abgeglichen (Meldung). Master-Passwort
  bei A geändert: A wird nach dem alten gefragt, danach gilt zentral das neue; B (altes Passwort) wird
  nach dem neuen gefragt, falsches abgelehnt, danach hat B alle Einträge und das neue Passwort.
- Protokoll `audit.log` mit Windows-Benutzer, Rechner und Aktionen; keine Passwörter im zentralen
  Ordner, im Protokoll und in den Abgleich-Dateien. Automatische Sicherungen: von 36 bleiben die
  neuesten 30.
- Sicherung der Daten: kurzes Passwort abgelehnt, Datei verschlüsselt, falsches Passwort → Fehler;
  Vorschau (ersetzt / neu / gleich) stimmt; Wiederherstellen bringt den alten Stand zurück, spätere
  Dateien bleiben, vorheriger Stand gesichert; Sicherung mit `../` im Pfad abgelehnt.
- Fenster mit offenem Konflikt gestartet (Reiter Backup, siehe Bild). Dabei gefunden und behoben: Die
  Konfliktliste brach mit einem Fehlerdialog ab.
- `schnellstart.ps1` in Windows PowerShell 5.1 gestartet aus PowerShell 7 (Modulpfad geerbt):
  Prüfsumme und Entpacken laufen. Der ursprüngliche Fehler ließ sich auf diesem PC nicht nachstellen;
  die Korrektur setzt den Modulpfad wie `Start.cmd` und braucht `Get-FileHash` nicht mehr.
- **Nicht geprüft:** zwei echte PCs an einem echten Netzlaufwerk eines Servers, langsame oder
  abbrechende Netzverbindungen während des Abgleichs, die Dialoge (Abfrage beim Start/Beenden,
  Passwortabfrage beim Abgleich, Vorschau der Wiederherstellung) durch einen Menschen.

![ThinClientManager v0.7.0: Reiter Backup mit einem Konflikt (Beispieldaten)](bilder/manager-abgleich.png)

### Fernzugang über Tailscale (v0.8.0)

- Shell-Test `tests/test-tailscale.sh` (52 Prüfungen) mit einer Attrappe für `tailscale`: an/aus (bleibt im
  Nur-Lesen-Modus auf der Platte), Anmeldung mit wartender Freigabe und mit Headscale-Server, Key nur als
  `--auth-key=file:` (nie auf der Kommandozeile, nicht in Ausgabe und Log), Key nach der Anmeldung gelöscht,
  nach Fehlschlag behalten; Tags und Server mit Sonderzeichen abgelehnt; Antworten des Servers mit `$(...)`
  werden nicht ausgeführt.
- `test-diag-logs.sh`: `tskey-...` wird aus den Diagnose-Logs entfernt.
- `Test-StickVerwalten.ps1`: Standard aus, Key nie in `thinclient.conf`, Datei auf dem Stick, Warnung im
  `LIESMICH.txt`, Lesen vom Stick, Sicherung und Wiederherstellung mit Key, Abwählen löscht ihn; ungültige Eingaben
  abgelehnt.
- Paketquelle `pkgs.tailscale.com/stable/ubuntu` für 26.04 (`resolute`) und Fingerprint des Signaturschlüssels
  von Hand geprüft. Tailscale für Windows auf dem Admin-PC installiert und angemeldet.
- **Am Gerät (VM, UEFI + Secure Boot, Nur-Lesen-Modus an, tailscale.com, Tailnet ohne Geräte-Freigabe):** Anmeldung
  schon bei der Installation, Report zeigt „Tailscale: an, verbunden“ mit Tailnet-IP, Name und Geräteschlüssel. Nach dem
  Neustart von der Platte ist das Gerät im Tailnet als getaggtes Gerät (`tag:thinclient`) sichtbar. SSH als `admin` mit
  dem Schlüssel vom Stick über die Tailnet-IP: geht, Host-Schlüssel passt zu known_hosts aus dem Report.
  `tailscaled` und die Firewall-Regel laufen, der Anmelde-Dienst startet nicht (kein Key mehr), der Key ist auf
  dem Gerät gelöscht. Aus dem Tailnet ist nur Port 22 erreichbar (5900, 3389, 80, 631 zu; Ping kommt nicht an).

  ![Report-Ausschnitt: Tailscale an, verbunden; Tailnet-Adresse, Geräteschlüssel und IP abgedeckt](bilder/report-tailscale.png)

- **Noch nicht geprüft:** Geräte-Freigabe (wartender Zustand), Anmeldung beim ersten Start nach einem Fehlschlag,
  `thinclient-tailscale on/off` am Gerät, die Firewall-Regel allein (die Tailnet-Regeln erlauben ohnehin nur Port 22),
  Headscale.

### Tailnet im ThinClientManager (v0.8.1)

- `Test-Manager.ps1`, Abschnitt 10b (29 Prüfungen), die API ist durch eine Attrappe ersetzt: Tailscale-Zeilen aus
  dem Report ins Inventar; Erreichbarkeit nimmt die Tailnet-IP, wenn LAN und Name nicht gehen (echter TCP-Port);
  OAuth-Token per POST mit Secret aus dem Tresor; Geräteliste; Zuordnung über den Geräteschlüssel; Freigabe und
  Entfernen mit den richtigen Adressen; Geräte ohne Thin-Client-Tag werden nicht angefasst (kein API-Aufruf);
  mehrdeutiger Name ohne Zuordnung; Headscale (API-Key, `/api/v1/node`, keine Freigabe); fehlende Felder in der
  Antwort; erzeugte Regeln sind gültiges HuJSON; das Secret steht nirgends außerhalb des Tresors.
- Feldnamen und Adressen der APIs aus den Quellen geprüft (Tailscale-Go-Client `devices.go`, Headscale
  `hscontrol/api/v1/nodes.go`, v0.29.8) und aus der Doku (OAuth-Token, Recht `devices:core`).
- Fenster echt gestartet (unsichtbar): Reiter Thin Clients mit den neuen Knöpfen, Reiter Einstellungen mit dem
  Tailnet-Bereich.

  ![ThinClientManager v0.8.1: Einstellungen, Bereich Tailnet](bilder/manager-tailnet.png)

- **Gegen das echte Tailscale (2026-12-25, Test-Tailnet, OAuth-Client, VM aus dem v0.8.0-Test):** Funktionen des
  ThinClientManagers mit einem eigenen Test-Tresor. Secret im Tresor, Token per OAuth geholt (1 Stunde gültig).
  Report-Ordner (Kopie) übernommen; das Gerät wird über den Geräteschlüssel aus dem Report gefunden (getaggt,
  freigegeben, online). Erreichbarkeit: LAN-Adresse ungültig gesetzt, die Tailnet-IP wird genommen. Status-Abfrage
  und SSH als `admin` über die Tailnet-IP mit Schlüssel und known_hosts aus dem Tresor: geht. „Im Tailnet freigeben“:
  API-Aufruf ohne Fehler, im Inventar vermerkt. „Aus Tailnet entfernen“: Gerät aus der Geräteliste verschwunden,
  Port 22 über die Tailnet-IP danach nicht mehr erreichbar, erneute Abfrage meldet „nicht im Tailnet gefunden“,
  Protokoll und Inventar mit Zeitstempel. Die vorhandenen Tailnet-Regeln (nur `tcp:22` von Admins zu
  `tag:thinclient`) gelten.
- **v0.8.2, Warnung zu den Rechten des OAuth-Clients:** `Test-Manager.ps1` (4 neue Prüfungen): `devices:core` ohne
  Warnung, `all` und zusätzliche Rechte warnen, nur Lesen warnt, leer warnt nicht; die Warnung steht im Log, das
  Secret nicht. Mit dem echten Token des Test-Tailnets (Scope `all`) kommt die Warnung.
- **v0.8.3, Tempo:** `tests/Bench-Manager.ps1` mit 200 erzeugten Geräten, Median, Windows PowerShell 5.1, lokale
  Platte, v0.8.2 → v0.8.3: ein ausgeschaltetes Gerät prüfen 4188 → 1517 ms, 50 Geräte 4624 → 1608 ms, Inventar
  963 → 652 ms, neue Reports suchen 1772 → 625 ms, Prüfsummen (800 Dateien) 511 → 219 ms, Abgleich ohne Änderung
  1246 → 651 ms, erster Abgleich 6770 → 3874 ms (Einzelmessung). `Test-Manager.ps1`: 6 neue Prüfungen (Vorrang der
  Adressen, ein Zeitlimit, Report-Felder). **Nicht geprüft:** Abgleich über ein echtes Netzlaufwerk, Einfrieren
  bei weggefallenem Netzlaufwerk (nur der Code ist geprüft), echte Thin Clients.
- **Noch nicht geprüft:** Freigabe eines wartenden Geräts (im Test-Tailnet ist die Geräte-Freigabe aus, das Gerät war
  schon freigegeben), Headscale, die Dialoge durch einen Menschen.

### Tresor, Inventar, Übernahme vom Stick (v0.6.0)

- Windows 11 Pro, Windows PowerShell 5.1 und PowerShell 7, Benutzer **ohne** Adminrechte, PC ohne
  installierte Visual-C++-Laufzeit.
- KeePassXC 2.8.0 von GitHub geladen, Prüfsumme geprüft, Laufzeit-DLLs aus dem beiliegenden
  Microsoft-Paket entpackt (Signatur geprüft); `keepassxc-cli` läuft danach ohne Installation.
- Tresor in einem Pfad mit Leerzeichen angelegt, Master-Passwort mit Umlauten und Leerzeichen.
  Während aller Tresor-Aufrufe die Prozessliste mitgelesen: das Master-Passwort steht in keiner
  Kommandozeile, in keiner Datei unter `data\` und `%TEMP%` und nicht im Log.
- Übernahme von Kopien echter Reports dreier Test-VMs: Schlüssel im Tresor byte-gleich, Fingerprint
  wie `ssh-keygen -l`, danach auf der Kopie gelöscht, `UEBERNOMMEN.txt` geschrieben.
- Fehlerfälle (automatisch): Tresor gesperrt, beschädigtes Zurücklesen, Schlüssel passt nicht zum
  Report, gleicher Name mit anderer MAC, älterer Report. Jedes Mal blieb der Stick unverändert.
- Gegen eine laufende Test-VM: **Status abfragen** (8 s, alle Felder gefüllt) und **Logs holen**
  (1 s). Ausgeschaltetes Gerät bzw. Adresse ohne Gerät: Meldung nach 6–7 s, letzter Stand bleibt.
  Danach kein `tc-key-`-Ordner mehr im Temp-Ordner.
- Master-Passwort geändert: das alte öffnet nicht mehr, das neue schon, Schlüssel weiter lesbar.
- **Nicht geprüft:** das interaktive SSH-Fenster mit Schlüssel aus dem Tresor von Hand (nur
  automatisch nachgebildet), die Fenster zum Entsperren durch einen Menschen, Win32-OpenSSH auf einem
  PC ohne eingebautes SSH.

![ThinClientManager v0.6.0: Inventar mit Beispielgeräten und Tresor-Einstellungen](bilder/manager-tresor.png)

### ThinClientManager am Windows-PC (v0.5.0)

- Windows 11 Pro, Windows PowerShell 5.1 und PowerShell 7, Benutzer **ohne** Adminrechte.
- Fenster gestartet (unsichtbar, alle fünf Reiter als Bild gespeichert): ohne Adminrechte, keine
  Abfrage, Log in `data\logs`. Mit angeschlossenem Test-Stick zeigt der Reiter Sticks den Stick, der
  Reiter Thin Clients die 9 Geräte aus dessen `reports\`.
- `Start.cmd` vom lokalen Ordner (mit Leerzeichen) und vom UNC-Pfad (`\\localhost\…`): entsperrt
  `app\`, startet `app\ThinClientManager.ps1`. Mit „AllSigned“: Meldung, nichts entsperrt.
- Hilfsprozess für Adminrechte **ohne** UAC-Abfrage nachgebildet (gleicher Weg, nur ohne „Als
  Administrator“): Log und Fortschritt kommen im Fenster an, Fehler wird gemeldet, Auftragsordner
  danach gelöscht, kein Klartext-Passwort im Auftrag.
- Selbstaktualisierung aus einem zentralen Ordner und aus einer ZIP mit Prüfsumme; falsche oder
  fehlende Prüfsumme abgelehnt, `app\` unverändert.
- **Nicht geprüft:** die echte UAC-Abfrage, der Bau eines Sticks über den ThinClientManager und eine
  Installation damit, die Aktionen im Reiter Thin Clients gegen ein laufendes Gerät (sie rufen dieselben
  Fenster wie die Übersicht auf, die seit v0.3.9 am Gerät getestet sind).

![ThinClientManager: Reiter Verbindungen und Thin Clients mit Beispieldaten](bilder/manager.png)

### Ältere Läufe (v0.1.x, UEFI + Secure Boot)

- Komplette Installation vom damaligen GPT-Stick, Report, Ausschalten, Erststart bis zum Kiosk.
- Sprache Deutsch und Zeitzone Europe/Berlin im installierten System.
- Stick-Bau mit Umlaut im Windows-Benutzernamen (nur als automatischer Test).

## Automatische Tests

Laufen ohne Thin Client und ohne Adminrechte, unter Windows mit Git Bash:

- `tests/Test-BuildFunctions.ps1`: Stick-Bau-Funktionen in PowerShell 5.1 und 7 (Passwort-Hash,
  Partitionstabelle, Startsektoren, Konfiguration). Mit `-Online` zusätzlich die Downloads.
- `tests/Test-ConnectCmd.ps1`: SSH-Verbindung per `connect.cmd`.
- `tests/Test-Uebersicht.ps1`: Übersichtsseite (Auswertung der Reports, Schutz vor fremden Seiten,
  keine Schlüssel ausliefern, Knöpfe, Erreichbarkeit, echter Serverstart nur auf 127.0.0.1).
- `tests/Test-StartCmd.ps1`: `Stick-erstellen.cmd` mit echtem cmd.exe (entsperrt heruntergeladene
  Dateien, startet das Skript, zeigt bei Fehler den Hinweis auf die Doku).
- `tests/test-late-sim.sh`, `test-install-end.sh`, `test-diag-logs.sh`, `test-hostname.sh`:
  Installationsskripte mit nachgebildetem System (UEFI und BIOS, Nur-Lesen, Terminal-Sperre, Fehlerfälle).
- `tests/test-helpers.sh`: Auswahl der Zielplatte (welche Platte gelöscht wird), die Umschalter
  am Gerät (Nur-Lesen, Terminal-Sperre, Speichern im Nur-Lesen-Modus), die Cisco-Installation
  (Paketformate, nur VPN-Modul), die Monitor-Anordnung sowie Fortschrittsanzeige und Update-Sperre.
- `tests/test-kiosk.sh`: Kiosk-Ablauf (Warten, Anmeldung, Fehlermeldungen, Cisco simuliert) und die
  RDP-Werkzeuge am Gerät (`thinclient-rdpcert`, `thinclient-rdp`, auch im Nur-Lesen-Modus),
  dazu mehrere Verbindungen mit Auswahlliste.
- `tests/test-vnc.sh`: Fernwartung am Gerät (`thinclient-vnc`: Schalter, Zustimmung, Server nur auf
  127.0.0.1, Ende der Sitzung), mit Attrappen für zenity und den VNC-Server.
- `tests/test-wipe-confirm.sh`: Rückfrage vor dem Löschen (leere/nicht leere Platte, Code richtig,
  falsch, leer, Zeit abgelaufen, keine Tastatur, „NEU INSTALLIEREN“, abgewählt; nie Exit 0 ohne Code).
- `tests/Test-StickVerwalten.ps1`: Stick verwalten (Einstellungen lesen und schreiben, Passwörter
  behalten, Sicherung verschlüsseln und prüfen, Aktualisieren nur mit Prüfsumme).
- `tests/Test-Manager.ps1`: ThinClientManager (Verbindungen ohne Passwörter, Prüfregeln, Auswahl für
  den Stick, Übernahme vom Stick, Adminrechte nur über den Hilfsprozess und ohne Klartext-Passwörter,
  Rechte des Auftragsordners, Selbstaktualisierung mit Prüfsumme, `Start.cmd`, Start ohne Adminrechte
  und vom UNC-Pfad). `Test-BuildFunctions.ps1` prüft zusätzlich, dass das Fenster einen neuen Stick baut.
- `tests/Test-Readme.ps1` und `tests/Test-PrivateData.ps1`: Regeln für README und GitHub.

## Nicht getestet

- Echte Thin-Client-Hardware (alle Installationen liefen in VMs).
- Cisco Secure Client VPN mit echtem VPN (nur simuliert).
- Zwei Monitore.
- Menüpunkt „NEU INSTALLIEREN“ im Legacy-BIOS-Menü.
- NVMe- oder eMMC-Platten im Legacy-BIOS-Modus.
- Die Hyper-V-Anleitung in [VM-TEST.md](VM-TEST.md).
- Remmina mit „Passwort speichern“.
