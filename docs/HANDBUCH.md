# Handbuch

[English](en/MANUAL.md)

Betrieb und Wartung eines installierten Thin Clients. Installation: [INSTALLATION.md](INSTALLATION.md).

## Anmeldung am Firmen-PC

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="bilder/anmeldung.png">
  <img src="bilder/anmeldung.webp" width="960" alt="Ablauf in drei Schritten: 1. Thin Client einschalten, Xubuntu startet. 2. Der Thin Client meldet sich ohne Eingabe am Firmen-PC an (Windows zeigt „Willkommen, Max Muster“). 3. Der Windows-Desktop öffnet sich im Vollbild.">
</picture>

Automatische Anmeldung mit FreeRDP: einschalten, und der Windows-Desktop öffnet sich ohne Eingabe.

- **Ohne VPN:** Das Fenster „Warte auf Firmen-PC …“ erscheint, bis der RDP-Server antwortet. Dann
  kommt die Anmeldung. Enter im Passwortfeld verbindet.
- **Mit VPN:** Das Cisco-Fenster erscheint (Passwort, ggf. zweiter Faktor). Sobald das VPN steht,
  kommt die Anmeldung.
- Nach dem Abmelden startet die Anmeldung von vorn. Das Symbol **„Firmen-PC“** auf dem Desktop
  startet sie von Hand.
- Wie die Anmeldung aussieht, legst du beim Stick-Bau unter **„RDP-Anmeldung“** fest:
  - **Benutzername und Passwort eingeben:** jedes Mal beides.
  - **Benutzername merken** (Standard): Das erste Mal beides; danach steht der Benutzer im
    Fenstertitel („Anmelden als …“), und man gibt nur das Passwort ein. Gemerkt wird erst nach
    einer erfolgreichen Anmeldung. **„Anderer Benutzer“** öffnet wieder das Fenster mit beiden
    Feldern. Das gilt ab v0.3.7 auch im Nur-Lesen-Modus.
  - **Benutzername fest:** wie „merken“, aber immer derselbe Benutzer aus dem Stick-Bau.
  - **Automatisch anmelden:** Kein Fenster; das Gerät verbindet sich nach dem Einschalten selbst.
    Nach dem Abmelden fragt es „Die Verbindung zum Firmen-PC wurde beendet.“ und verbindet erst
    nach Klick auf **„Verbinden“**. Schlägt die automatische Anmeldung fehl, erscheint eine Meldung
    und bis zum nächsten Neustart das normale Anmeldefenster. Risiken: [SICHERHEIT.md](SICHERHEIT.md).
  - Mit **Remmina** gibt es nur „eingeben“ und „Benutzername fest“ (Remmina hat ein eigenes
    Anmeldefenster).
- Antwortet der Server 3 Minuten lang nicht, erscheint „Der Firmen-PC (…) ist nicht erreichbar.“
  Danach wird automatisch erneut versucht.

## Reports auf dem Stick

Auf dem Stick liegt für jedes Gerät ein Ordner `reports\<gerätename>\`. Der Gerätename hat die Form
`hersteller-cpu-RAMg-PLATTEg-MAC4`, z. B. `dell-n5105-8g-64g-a1b2`.

| Datei | Inhalt |
|---|---|
| `report.txt` | Hardware, IP, MAC, Seriennummer, Bootmodus, Fingerabdrücke, Versionen |
| `status.txt` | „ERFOLGREICH“ oder „FEHLGESCHLAGEN“ mit Grund, dazu die Prüfung der Dateien auf dem Stick |
| `connect.cmd` | SSH-Verbindung zum Gerät als `admin`, per Doppelklick |
| `admin_ed25519`, `known_hosts` | privater SSH-Schlüssel und Fingerabdruck des Geräts (für `connect.cmd`) |
| `logs\` | Diagnose-Logs, nur für die Fehlersuche. Nach Erfolg kann der Ordner gelöscht werden. |

## ThinClientManager (Verwaltungstool)

Ab v0.5.0 bündelt der ThinClientManager alles in einem Fenster: Sticks bauen und verwalten,
installierte Thin Clients, RDP-Verbindungen. Er ist **portabel**: keine Installation, keine
Registry, zum Starten keine Adminrechte.

![ThinClientManager: Reiter Verbindungen und Thin Clients](bilder/manager.png)

**Starten:**

1. Die ZIP der [neuesten Version](https://github.com/thefrozn/xubuntu-thinclient-builder/releases)
   entpacken. Darin liegt der Ordner `ThinClientManager`:

   | Ordner/Datei | Inhalt |
   |---|---|
   | `Start.cmd` | Start per Doppelklick |
   | `app\` | das Programm (wird bei einer neuen Version ersetzt) |
   | `tools\` | zur Laufzeit geladene Werkzeuge (VNC-Viewer, KeePassXC, ggf. OpenSSH) und das Xubuntu-Abbild |
   | `data\` | deine Daten: Verbindungen, Cisco-Dateien, Inventar (`clients\`), Tresor (`tresor.kdbx`), Logs. **Mitsichern.** |
   | `settings.json` | Einstellungen, z. B. der zentrale Ordner |

2. Den Ordner dorthin legen, wo du ihn brauchst: auf den PC, einen USB-Stick oder ein Netzlaufwerk
   (`\\server\freigabe\...` geht direkt).
3. **`Start.cmd` doppelklicken.** Erlaubt eine Gruppenrichtlinie nur signierte Skripte, erscheint
   eine Meldung, siehe [Windows blockiert das Skript](INSTALLATION.md#windows-blockiert-das-skript).

**Reiter Verbindungen:** RDP-Verbindungen für neue Sticks.

1. **Neu** klicken. **Name** (so erscheint die Verbindung im Menü des Thin Clients), **RDP-Server**,
   bei Bedarf **Windows-Domäne**, **Anmeldung** und **Benutzername** eintragen.
2. Nur wenn der Server nur über VPN erreichbar ist: **Vorher Cisco Secure Client VPN verbinden**,
   VPN-Adresse eintragen, Paket und Profil wählen. Die Dateien werden nach `data\cisco\` kopiert.
3. **Speichern.** Fehler stehen rot unter den Feldern (gleiche Regeln wie beim Stick-Bau).
4. **Vom Stick übernehmen …** liest die Verbindungen aller angeschlossenen Sticks ein. Schon
   vorhandene werden übersprungen.

In `connections.json` stehen **nie** Passwörter. Bei **automatischer Anmeldung** kannst du das
Windows-Passwort im Feld **Windows-Passwort** eintragen; es kommt nur in den [Tresor](#tresor).
Beim Stick-Bau wird es von dort vorbelegt. Ohne Eintrag fragt das Fenster zum Stick-Bau danach. Auf
dem Stick und den Geräten liegt es dann lesbar (siehe [Sicherheit](SICHERHEIT.md)).

**Reiter Sticks:** oben **Neuen Stick bauen …**, darunter dieselben Knöpfe wie in
[Stick verwalten](#stick-verwalten).

1. USB-Stick einstecken, **Neuen Stick bauen …** klicken.
2. Die Verbindungen anhaken, die auf den Stick sollen (höchstens 9). Die erste angehakte ist die
   Hauptverbindung. **Weiter …**. Ist eine automatische Anmeldung dabei, kommt eine Warnung.
3. Es öffnet sich das bekannte Fenster, vorbelegt mit den Verbindungen. Stick wählen, Löschen
   bestätigen, Passwörter für `admin` und `user` eintragen, **Stick erstellen**.
4. **Windows fragt jetzt nach Adminrechten:** **Ja**. Nur dieser Schritt läuft mit Adminrechten.

**Reiter Thin Clients:** alle Geräte aus dem Inventar (Quelle „Inventar“) und von angeschlossenen
Sticks („Stick (neu)“ = noch nicht übernommen), mit Suche. Nichts wird im Hintergrund abgefragt.

- **Vom Stick übernehmen …** holt neue Reports ins Inventar, siehe [Vom Stick übernehmen](#vom-stick-übernehmen).
- **Erreichbarkeit prüfen** testet den SSH-Port aller Geräte einmal kurz.
- **SSH als admin**, **Updates**, **Nur-Lesen-Modus**, **RDP-Einstellungen**, **Bildschirm
  (Fernwartung)** öffnen dieselben Fenster wie die Knöpfe der [Übersicht](#übersicht-aller-thin-clients).
  Bei Geräten aus dem Inventar kommt der Schlüssel aus dem Tresor (in einen eigenen Temp-Ordner,
  danach gelöscht). Vorher wird das Gerät kurz geprüft; ist es nicht erreichbar (z. B. weil du in
  einem anderen Netz bist), kommt eine Meldung mit dem letzten bekannten Stand.
- **Status abfragen** (nur Inventar): Laufzeit, letzter Start, System, offene Updates, Platte,
  Nur-Lesen-Modus, Terminal-Sperre, Cisco, Fernwartung. Das Ergebnis steht mit Datum im Inventar und
  unten im Fenster. Nicht erreichbar: Meldung nach wenigen Sekunden, der letzte Stand bleibt.
- **Logs holen** (nur Inventar): Systemjournal, Update-Verlauf, Plattenplatz als
  `data\clients\<gerät>\logs-<zeit>.txt`.
- **Report öffnen**, **Ordner öffnen**.
- **Passwörter …**: `admin`- und `user`-Passwort des Geräts im Tresor eintragen, wenn du sie kennst.
  Das ändert nichts am Gerät. **admin-Passwort kopieren** legt es für 30 Sekunden in die
  Zwischenablage (z. B. für `sudo` im SSH-Fenster).

**Reiter Backup:** Stick sichern und Sicherung zurückspielen (wie in „Stick verwalten“), die Daten des
ThinClientManager sichern und wiederherstellen, und der Abgleich mit dem zentralen Ordner, siehe
[Sicherung der Daten](#sicherung-der-daten) und [Zentraler Ordner](#zentraler-ordner-mehrere-mitarbeiter).

### Tresor

Ab v0.6.0 liegen die privaten SSH-Schlüssel der Thin Clients und Passwörter in einem **Tresor**: der
KeePassXC-Datei `data\tresor.kdbx`, verschlüsselt mit einem **Master-Passwort** (ohne
Schlüsseldatei). Du kannst sie auch mit [KeePassXC](https://keepassxc.org) öffnen.

![ThinClientManager: Inventar und Tresor (Beispieldaten)](bilder/manager-tresor.png)

1. Beim ersten Bedarf (oder **Einstellungen → Entsperren / anlegen …**) lädt der ThinClientManager
   einmal KeePassXC 2.8.0 (ca. 70 MB) nach `tools\`, mit fester Prüfsumme.
2. **Tresor anlegen:** Master-Passwort zweimal eingeben, mindestens 12 Zeichen. **Gut aufbewahren:**
   Ohne das Passwort sind Schlüssel und Passwörter verloren.
3. Bei jedem Start fragt der ThinClientManager nach dem Master-Passwort. **Abbrechen** geht auch;
   dann funktionieren nur die Teile ohne Tresor.
4. **Sperren** vergisst das Passwort sofort, beim Beenden sowieso.
5. **Master-Passwort ändern …**: aktuelles und neues eingeben. Danach gilt nur noch das neue.

Im Tresor steht je Thin Client ein Eintrag `ThinClients/<gerät>` (privater Schlüssel und
`known_hosts` als Anhang, Fingerprints in den Notizen, `admin`-Passwort falls eingetragen), dazu
`ThinClients/<gerät> (user)` und `Verbindungen/<name>`, falls eingetragen.

Wann das Master-Passwort zu wechseln ist, steht in [Sicherheit](SICHERHEIT.md#tresor-und-master-passwort).

### Vom Stick übernehmen

Der Stick sammelt nach jeder Installation einen Report mit privatem SSH-Schlüssel. Der
ThinClientManager holt das ins **Inventar** und den Schlüssel in den Tresor:

1. Stick einstecken. Der ThinClientManager erkennt neue Reports und fragt **Jetzt ins Inventar
   übernehmen?** (oder: **Thin Clients → Vom Stick übernehmen …**).
2. Ist der Tresor gesperrt, fragt er nach dem Master-Passwort.
3. Je Report: Inventar-Eintrag `data\clients\<gerät>.json` (Hardware, IP, MAC, Version, Optionen,
   Bootmodus, Datum) und Report und Logs in `data\clients\<gerät>\`. Der Schlüssel kommt in den
   Tresor und wird **zur Prüfung zurückgelesen** (Inhalt und Fingerprint, auch gegen den Report).
4. **Erst danach** werden `admin_ed25519` und `connect.cmd` auf dem Stick überschrieben und
   gelöscht. Im Report-Ordner liegt dann `UEBERNOMMEN.txt`. Schlägt etwas fehl, wird auf dem Stick
   nichts gelöscht, und du bekommst eine Meldung.

Abgelehnt wird ein Report, wenn es schon ein Gerät gleichen Namens mit anderer MAC-Adresse gibt oder
wenn der Report älter ist als der im Inventar. Bei einer Neuinstallation (neuerer Report, gleiche MAC)
wandert der alte Stand nach `data\clients-archiv\`. Nach dem Übernehmen verbindet nur noch der
ThinClientManager; `connect.cmd` und die Übersicht auf dem Stick haben keinen Schlüssel mehr.

### Zentraler Ordner (mehrere Mitarbeiter)

Ab v0.7.0 können mehrere Mitarbeiter mit denselben Daten arbeiten. Jeder hat seine eigene Kopie des
ThinClientManager und arbeitet darauf, auch ohne Netz. Abgeglichen wird über einen **zentralen
Ordner** auf einem Netzlaufwerk.

1. **Einstellungen → Zentraler Ordner:** Pfad eintragen, z. B. `\\server\freigabe\thinclients`,
   **Speichern**. Alle Mitarbeiter tragen denselben Pfad ein.
2. **Backup → Jetzt synchronisieren.** Beim ersten Mal lädt der Erste seine Daten hoch, die anderen
   holen sie.
3. Ist **Beim Start und beim Beenden fragen** angehakt (Standard), fragt der ThinClientManager beim
   Start und beim Beenden, ob er abgleichen soll.

![ThinClientManager: Reiter Backup mit Abgleich und einem Konflikt (Beispieldaten)](bilder/manager-abgleich.png)

Was abgeglichen wird:

- **Verbindungen, Inventar, Cisco-Dateien:** Datei für Datei. Wurde eine Datei nur auf einer Seite
  geändert (oder gelöscht), gilt diese Seite.
- **Konflikt:** Wurde dieselbe Datei auf beiden Seiten geändert, bleibt die lokale Version aktiv,
  die zentrale liegt in `data\konflikte\`, und der Konflikt steht im Reiter **Backup**. Nichts wird
  still überschrieben. Datei wählen und **Lokale Version behalten** oder **Zentrale Version
  übernehmen**; **Beide Dateien zeigen** öffnet beide im Editor.
- **Tresor:** wird zusammengeführt (KeePassXC merge), in beide Richtungen. Dazu muss er entsperrt
  sein; sonst bleibt er unverändert, und die Meldung sagt das. Hat jemand das Master-Passwort
  geändert, fragt der ThinClientManager beim nächsten Abgleich nach dem neuen (bzw. beim Ändernden
  nach dem alten). Danach gilt überall das neue.

Damit sich zwei Mitarbeiter nicht gegenseitig stören, setzt der Abgleich im zentralen Ordner eine
**Sperre** (`sync.lock` mit Benutzer, Rechner und Zeit). Ist sie belegt, kommt die Meldung, wer gerade
abgleicht; ist sie älter als 10 Minuten (z. B. nach einem Absturz), wird sie entfernt. Dateien werden
erst unter einem Temp-Namen geschrieben und dann umbenannt.

Im zentralen Ordner liegen außerdem:

- `audit.log`: wer (Windows-Benutzer, Rechner) wann was gemacht hat: Abgleich, Import vom Stick,
  Verbindungen gespeichert, Tresor-Einträge, Verbinden, Status, Logs, Sicherungen. Ohne Passwörter.
  Ohne Netz werden die Zeilen lokal gesammelt und beim nächsten Abgleich angehängt.
- `sicherungen\`: nach jedem Abgleich mit Änderungen eine Kopie des zentralen Stands
  (`tcm-<zeit>-<benutzer>.zip`). Die letzten 30 bleiben.

### Sicherung der Daten

**Backup → Daten sichern …** schreibt eine verschlüsselte `.tcbak`-Datei mit Verbindungen, Inventar
(mit Reports und Logs), Cisco-Dateien, Tresor und Einstellungen. Verschlüsselt wird wie bei der
Stick-Sicherung mit einem eigenen Passwort (mindestens 12 Zeichen); der Tresor darin bleibt zusätzlich
mit dem Master-Passwort geschützt.

**Backup → Daten wiederherstellen …**: Datei wählen, Passwort eingeben. Eine Vorschau zeigt, welche
Dateien **ersetzt** werden, welche **neu** sind und welche gleich bleiben. Erst nach **Ja** wird
zurückgespielt. Vorher sichert der ThinClientManager den aktuellen Stand nach
`data\vor-wiederherstellung-<zeit>.zip`. Dateien, die nicht in der Sicherung sind, bleiben.

**Reiter Einstellungen:**

- **Zentraler Ordner:** ein Netzlaufwerk für alle Mitarbeiter, z. B. `\\server\freigabe\thinclients`.
  Dorthin werden die Daten abgeglichen (siehe oben). Liegt dort ein `ThinClientManager\app` in
  neuerer Version, bietet der ThinClientManager beim Start an, sich zu aktualisieren.
- **Nach neuer Version suchen:** erst der zentrale Ordner, dann GitHub. Von GitHub wird nur eine
  Datei mit passender SHA-256-Prüfsumme übernommen. Ersetzt wird nur `app\`; `data\`, `tools\` und
  `settings.json` bleiben. Danach startet der ThinClientManager neu.

`Stick-verwalten.cmd` und `Thin-Clients-Uebersicht.cmd` auf dem Stick funktionieren weiter, z. B.
vor Ort ohne den ThinClientManager. Sie benutzen denselben Programmcode.

## Übersicht aller Thin Clients

Doppelklicke auf dem Stick ganz oben `Thin-Clients-Uebersicht.cmd`. Im Browser öffnet sich eine Liste
aller Geräte, für die unter `reports\` ein Login liegt:

![Übersicht der installierten Thin Clients](bilder/uebersicht.png)

| Spalte / Knopf | Bedeutung |
|---|---|
| Installation | Ergebnis (erfolgreich, mit Warnungen, fehlgeschlagen) und Datum |
| Version | Version des Builders, mit dem installiert wurde |
| IP-Adresse | IP am Installationstag (kann sich per DHCP ändern) |
| Nur-Lesen | Stand am Installationstag (den aktuellen zeigt der Knopf **Nur-Lesen**) |
| Erreichbar | Wird beim Öffnen geprüft (SSH-Port 22): erst die IP, dann der Gerätename |
| **Verbinden** | SSH-Fenster als `admin`, wie `connect.cmd` |
| **Log** | Report, Status und alle Diagnose-Logs im Browser |
| **Updates** | SSH-Fenster, das alle Updates einspielt und danach einen Neustart anbietet. Fragt nach dem Passwort von `admin`. Ist der Nur-Lesen-Modus an, bietet es zuerst an, ihn auszuschalten und neu zu starten (siehe unten). |
| **Nur-Lesen** | SSH-Fenster: zeigt den Modus jetzt und beim nächsten Start, `e` schaltet ein, `a` aus. **Wirkt erst nach einem Neustart**, den das Fenster danach anbietet. |
| **RDP** | SSH-Fenster mit Menü: RDP-Server, Domäne, Anmeldeart, Benutzername, Passwort für die automatische Anmeldung speichern oder löschen, Zertifikat prüfen, Programm (FreeRDP/Remmina). Wirkt nach einem Neustart. Im Nur-Lesen-Modus wird direkt auf die Platte geschrieben; Nur-Lesen bleibt an. |
| **Bildschirm** | Fernwartung: SSH-Fenster mit Tunnel; nach Zustimmung des Benutzers öffnet sich der Viewer mit dem Bildschirm des Thin Clients. Im Menü auch Fernwartung und Zustimmung ein/aus. Siehe [Fernwartung](#fernwartung-bildschirm-ansehen). |

- Die Seite läuft nur auf deinem PC, nicht im Netz. Das schwarze Fenster offen lassen; Schließen
  beendet die Übersicht.
- Sicherheitsupdates spielen die Geräte ohne Nur-Lesen-Modus ohnehin täglich selbst ein. Der Knopf ist
  für „jetzt sofort, alles, mit Neustart“.
- **Updates bei Geräten im Nur-Lesen-Modus:** 1. **Updates** klicken und das Ausschalten bestätigen,
  das Gerät startet neu. 2. Nach dem Neustart noch einmal **Updates**. 3. Mit **Nur-Lesen** und `e`
  wieder einschalten und neu starten.
- **Nach einer Installation ohne Updates** (Standard, siehe [Installation](INSTALLATION.md)): einmal
  **Updates** klicken. Geräte ohne Nur-Lesen-Modus holen die Sicherheitsupdates sonst innerhalb eines
  Tages selbst, Geräte im Nur-Lesen-Modus nie.
- Verbinden und Updates prüfen den Fingerabdruck des Geräts (aus `known_hosts` auf dem Stick), auch
  wenn sich die IP geändert hat. Passt er nicht, bricht SSH ab: Dann wurde das Gerät neu installiert
  oder unter der Adresse antwortet ein anderes.
- **Mehrere Sticks:** Die `reports`-Ordner, `Thin-Clients-Uebersicht.cmd` und `payload\windows\` in
  einen gemeinsamen Ordner kopieren und die `.cmd` dort starten.
- Geräte ohne Login (fehlgeschlagene Installationen) stehen unter der Liste, mit Link zum Log.

## Stick verwalten

Einstellungen ändern, auf eine neue Version bringen, sichern: Dafür musst du den Stick nicht neu
erstellen. Doppelklicke auf dem Stick `Stick-verwalten.cmd` oder nimm im ThinClientManager den
Reiter **Sticks**. Es startet die Kopie des Programms, die im Ordner `builder\` auf dem Stick liegt,
und funktioniert auch ohne Internet. Ab v0.5.0 fragt Windows erst nach Adminrechten, wenn etwas auf
den Stick geschrieben wird (Speichern, Aktualisieren, Wiederherstellen, Neu bauen).

![Fenster „Thin-Client-Stick verwalten“](bilder/stick-verwalten.png)

| Knopf | Was passiert |
|---|---|
| **Einstellungen ändern** | Das bekannte Fenster, vorbelegt mit den Einstellungen des Sticks. Passwortfelder leer lassen = das bisherige Passwort bleibt. Nichts wird gelöscht. |
| **Nach Updates suchen** | Fragt GitHub nach einer neuen Version und cdimage.ubuntu.com nach einem neuen Xubuntu. Eine neue Version wird geladen, die Prüfsumme geprüft, dann schreibt die neue Version Skripte und Einstellungen auf den Stick. |
| **Sichern** | Verschlüsselte Datei (`.tcbak`) mit Einstellungen, `reports\` samt SSH-Schlüsseln und Cisco-Dateien. Du vergibst ein Passwort (mindestens 12 Zeichen); ohne dieses Passwort ist die Sicherung nicht lesbar. |
| **Wiederherstellen** | Spielt eine Sicherung auf den Stick: Einstellungen werden ersetzt, Reports ergänzt. |
| **Neu bauen** | **Löscht den Stick** und schreibt ihn mit dem neuesten Xubuntu neu. Einstellungen und Reports bleiben. |

- Änderungen gelten nur für **künftige Installationen**. Bereits installierte Thin Clients bleiben,
  wie sie sind. Für sie gibt es die [Übersicht](#übersicht-aller-thin-clients) (Updates) und SSH.
- Das Xubuntu auf dem Stick bleibt bei allem außer „Neu bauen“ unverändert.
- **Sticks aus v0.3.9 oder älter** haben noch kein `Stick-verwalten.cmd`. Neueste Version laden und
  im ThinClientManager den Reiter **Sticks** nehmen (oder `app\Stick-erstellen.cmd` starten und oben
  **„Vorhandenen Stick verwalten …“** wählen). Danach liegen Programm und `Stick-verwalten.cmd` auf
  dem Stick.
- **Neuer Stick aus einer Sicherung** (z. B. Stick verloren): `app\Stick-erstellen.cmd` (oder im
  ThinClientManager **Neuen Stick bauen …**), oben **„Aus Sicherung laden …“**. Das Fenster wird mit den Einstellungen aus der Sicherung gefüllt;
  nach dem Bau landen die Reports auf dem neuen Stick.
- Sicherung nicht auf dem Stick selbst ablegen, sondern z. B. in einem Passwort-Tresor oder auf
  einem Firmenlaufwerk.

## Per SSH verbinden

SSH ist ein Fernzugang zur Kommandozeile des Geräts. Stecke den Stick an deinen Windows-PC und
doppelklicke `reports\<gerätename>\connect.cmd`. Das braucht den OpenSSH-Client, der ab Windows 10
Version 1809 dabei ist. Fehlt er, in PowerShell als Administrator:

```powershell
Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0
```

## Terminal-Sperre

Standardmäßig darf nur `admin` Terminal-Programme starten. Umschalten geht als `admin` jederzeit:
`sudo thinclient-terminal unlock` (freigeben), `sudo thinclient-terminal lock` (sperren),
`thinclient-terminal status`. Ist der Nur-Lesen-Modus an, vorher ausschalten und neu starten, sonst
ist die Änderung nach dem Neustart weg.

## Zertifikat des RDP-Servers

Standardmäßig merkt sich der Thin Client beim ersten Verbinden das Zertifikat des Firmen-PCs. Ändert
es sich, fragt er „Das Sicherheitszertifikat des Firmen-PCs hat sich geändert.“ Wer diese Frage
nicht will, kann die Prüfung beim Stick-Bau abschalten („Zertifikat des RDP-Servers nicht prüfen“)
oder später als `admin`:

| Befehl | Wirkung |
|---|---|
| `thinclient-rdpcert status` | zeigt, ob geprüft wird |
| `sudo thinclient-rdpcert ignore` | Zertifikat **nicht** prüfen (unsicher, siehe [Sicherheit](SICHERHEIT.md)) |
| `sudo thinclient-rdpcert check` | wieder prüfen (Standard) |

Die Änderung wirkt ab dem nächsten Neustart. Sie bleibt auch im Nur-Lesen-Modus erhalten.

## RDP-Einstellungen ändern

Am einfachsten über die [Übersicht](#übersicht-aller-thin-clients), Knopf **RDP**. Per SSH als `admin`
geht dasselbe mit `thinclient-rdp`:

| Befehl | Wirkung |
|---|---|
| `thinclient-rdp status` | zeigt alle RDP-Einstellungen |
| `sudo thinclient-rdp set server firmen-pc.local:3390` | RDP-Server (optional mit Port) |
| `sudo thinclient-rdp set domain FIRMA` | Domäne (`-` = keine) |
| `sudo thinclient-rdp set login remember` | `manual`, `remember`, `fixed` oder `auto` |
| `sudo thinclient-rdp set user 'FIRMA\max'` | Benutzername für `fixed`/`auto` |
| `sudo thinclient-rdp password` | Windows-Passwort für `auto` speichern (zweimal eingeben) |
| `sudo thinclient-rdp password-remove` | gespeichertes Passwort löschen |
| `sudo thinclient-rdp set cert check` | Zertifikat prüfen (`ignore` = nicht prüfen, unsicher) |
| `sudo thinclient-rdp set client freerdp` | Programm (`remmina` nur mit `manual`/`fixed`) |

Wirkt ab dem nächsten Neustart (oder `user` ab- und wieder anmelden). Im Nur-Lesen-Modus schreibt
das Werkzeug zusätzlich auf die echte Platte; die Änderung bleibt also erhalten, ohne Nur-Lesen
auszuschalten. Die Übersicht schickt das Werkzeug selbst mit, deshalb geht der Knopf auch bei
Geräten, die vor v0.4.0 installiert wurden.

## Mehrere RDP-Verbindungen

Ab v0.4.1 kann ein Thin Client bis zu 9 RDP-Verbindungen kennen, z. B. „Buchhaltung“ und „Lager“.
Dann erscheint nach dem Start und nach jedem Abmelden eine Liste „Mit welchem PC verbinden?“.
Doppelklick oder **Verbinden** startet die gewählte Verbindung. Mit nur einer Verbindung gibt es
keine Liste.

Jede Verbindung hat eigene Werte: Name in der Liste, Server, Domäne, Anmeldeart, Benutzer,
Passwort für die automatische Anmeldung und Zertifikatsprüfung. Das Programm (FreeRDP oder Remmina)
gilt für alle.

**Beim Stick-Bau:** Im Abschnitt „2. Verbindung“ wählt **Verbindung** aus, welche gerade bearbeitet
wird. **Neu** legt eine weitere an, **Entfernen** löscht die gewählte. Verbindung 1 steht in der Liste
oben.

**Am installierten Gerät:** Knopf **RDP** der Übersicht (`w` = andere Verbindung, `n` = neue,
`x` = löschen, `9` = Name) oder per SSH:

| Befehl | Wirkung |
|---|---|
| `thinclient-rdp list` | alle Verbindungen mit Nummer, Name und Server |
| `sudo thinclient-rdp add lager-pc.local Lager` | neue Verbindung (Name optional) |
| `sudo thinclient-rdp -n 2 set login fixed` | Einstellung von Verbindung 2 ändern (alle `set` wie oben) |
| `sudo thinclient-rdp -n 2 set name Lager` | Name in der Liste (`-` = Standardname) |
| `sudo thinclient-rdp -n 2 password` | Passwort für die automatische Anmeldung von Verbindung 2 |
| `sudo thinclient-rdp -n 2 remove` | Verbindung 2 löschen, die folgenden rücken auf |

Neue Verbindungen am Gerät gehen nur bei Thin Clients, die ab v0.4.1 installiert wurden; ältere
kennen die Liste nicht (dann mit einem aktuellen Stick neu installieren). Mit automatischer
Anmeldung bei mehreren Verbindungen liegt **jedes** dieser Windows-Passwörter auf dem Gerät, siehe
[Sicherheit](SICHERHEIT.md).

## Nur-Lesen-Modus

Die Platte des Thin Clients wird nur gelesen. Alle Änderungen landen im RAM und sind nach einem
Neustart weg. Das Gerät verträgt so auch hartes Ausschalten besser. Empfohlen sind mindestens 4 GB RAM.

Umschalten geht jederzeit als `admin`, auch wenn der Haken beim Stick-Bau fehlte. Es wirkt ab dem
nächsten Start:

| Befehl | Wirkung |
|---|---|
| `thinclient-readonly status` | zeigt den Modus jetzt und beim nächsten Start |
| `sudo thinclient-readonly on` | Nur-Lesen-Modus einschalten |
| `sudo thinclient-readonly off` | ausschalten, z. B. für Wartung |

Bequemer geht beides über die [Übersicht](#übersicht-aller-thin-clients) (Knöpfe **Nur-Lesen** und
**Updates**).

**Updates einspielen (am besten jeden Monat):**

1. `sudo thinclient-readonly off`, dann `sudo reboot`
2. `sudo apt update && sudo apt full-upgrade`
3. `sudo thinclient-readonly on`, dann `sudo reboot`

Auch weg nach jedem Neustart: WLAN-Zugänge und Monitor-Einstellungen. Erhalten bleiben (ab v0.3.7) der
gemerkte RDP-Benutzername und das Zertifikat des RDP-Servers: Nach jeder erfolgreichen Anmeldung
schreibt das Hilfsprogramm `thinclient-persist` beides auf die Platte. Firefox und andere Snap-Programme stehen in diesem Modus nicht zur Verfügung.

## Fernwartung (Bildschirm ansehen)

Ab v0.4.3 kannst du von Windows aus den Bildschirm eines Thin Clients sehen und bedienen, z. B. um
einem Benutzer zu helfen. Das ist standardmäßig **an**. Der Benutzer am Thin Client muss jedes Mal
**zustimmen** (Fenster „Erlauben / Ablehnen“, nach 60 Sekunden ohne Antwort gilt Ablehnen). Beides
wählst du beim Stick-Bau und kannst es später ändern.

So geht es:

1. In der [Übersicht](#übersicht-aller-thin-clients) beim Gerät auf **Bildschirm** klicken.
2. Im Fenster das Passwort von `admin` eingeben (für sudo), dann Enter.
3. Der Benutzer stimmt zu. Der Viewer (TigerVNC) öffnet sich von selbst. Liegt er hinter anderen
   Fenstern, in der Taskleiste anklicken.
4. Fertig: Viewer schließen (die Sitzung endet wenige Sekunden später) oder im Fenster Enter drücken.
   Danach `0` beendet das Menü.

Solange jemand zuschaut, zeigt der Thin Client einen Hinweis „Fernwartung aktiv“. Die Verbindung läuft
nur durch den SSH-Tunnel: Der VNC-Server lauscht nur auf dem Gerät selbst (`127.0.0.1`) und läuft nur
während einer Sitzung. Den Viewer lädt die Übersicht beim ersten Mal von SourceForge (ca. 24 MB) und
startet ihn nur, wenn die SHA-256-Prüfsumme stimmt.

Im selben Menü schaltest du die Fernwartung ein oder aus (`e`) und die Zustimmung (`z`). Am Gerät
geht es als `admin`:

| Befehl | Wirkung |
|---|---|
| `sudo thinclient-vnc status` | zeigt, ob Fernwartung und Zustimmung an sind |
| `sudo thinclient-vnc on` / `off` | Fernwartung erlauben / verbieten |
| `sudo thinclient-vnc consent on` / `off` | Zustimmung verlangen / nicht verlangen |

Über **Stick verwalten** änderst du die Vorgabe für künftige Installationen. Auf Geräten, die mit
einer älteren Version installiert wurden, fehlt der VNC-Server (Paket `tigervnc-scraping-server`);
das Menü bietet dann an, ihn zu installieren (nicht im Nur-Lesen-Modus).

## Fernzugang über Tailscale (Thin Clients beim Kunden)

Ab v0.8.0 kann sich ein Thin Client auf Wunsch in deinem **Tailnet** anmelden, also im privaten Netz
von [Tailscale](https://tailscale.com) oder deines eigenen [Headscale](https://headscale.net)-Servers.
Du erreichst ihn dann von deinem Admin-Notebook aus überall per SSH: Übersicht, Verbinden, Logs und
Fernwartung funktionieren, auch wenn er beim Kunden hinter einem Router steht. Beim Kunden ist keine
Portfreigabe nötig; der Thin Client baut die Verbindung selbst nach außen auf.

Standardmäßig ist das **aus**. Vom Tailnet aus kommt nur **SSH (Port 22)** an den Thin Client. Das gilt
auch, wenn die Regeln im Tailnet mehr erlauben würden: Eine eigene Firewall-Regel auf dem Gerät verwirft
alles andere. RDP zum Firmen-PC und das Netz des Kunden laufen weiter wie bisher, nicht über das Tailnet.

### Einmalig im Tailnet einrichten

1. Dein Admin-Notebook ins Tailnet bringen: [Tailscale für Windows](https://tailscale.com/download/windows)
   installieren und mit deinem Konto anmelden. Es bleibt ein **persönliches** Gerät, ohne Tag.
2. In der Tailscale-Konsole unter **Access controls** die Regeln eintragen (Vorlage unten). Sie erlauben
   den Admins des Tailnets nur SSH zu den Thin Clients. Die Thin Clients selbst erreichen im Tailnet
   nichts, auch einander nicht.
3. Unter **Settings → Device approval** die Geräte-Freigabe einschalten (falls dein Tarif sie hat). Dann
   ist ein neuer Thin Client erst erreichbar, wenn du ihn in der Konsole freigibst.
4. Unter **Settings → Keys → Generate auth key** einen Key anlegen: **Reusable** an, **Pre-approved** aus,
   **Tags** `tag:thinclient`, Ablauf so kurz wie möglich (z. B. 7 Tage).

Vorlage für die Regeln (den ganzen bisherigen Inhalt ersetzen):

```jsonc
{
    "tagOwners": {
        "tag:thinclient": ["autogroup:admin"],
    },
    "grants": [
        // Admins -> Thin Clients: nur SSH (Fernwartung laeuft durch den SSH-Tunnel)
        {"src": ["autogroup:admin"], "dst": ["tag:thinclient"], "ip": ["tcp:22"]},
        // Jeder Benutzer -> seine eigenen Geraete
        {"src": ["autogroup:member"], "dst": ["autogroup:self"], "ip": ["*"]},
    ],
    "ssh": [
        {"action": "check", "src": ["autogroup:member"], "dst": ["autogroup:self"], "users": ["autogroup:nonroot", "root"]},
    ],
    "tests": [
        {"src": "tag:thinclient", "deny": ["tag:thinclient:22", "tag:thinclient:5900"]},
    ],
}
```

Je Kunde kannst du einen eigenen Tag anlegen (z. B. `tag:tc-kunde-a`, unter `tagOwners` eintragen) und
ihn beim Stick-Bau zusätzlich angeben. Ab v0.8.1 erzeugt der ThinClientManager die Regeln passend zu
deinen Tags (siehe unten). **Headscale:** kennt `grants`, aber kein `autogroup:admin`; dort
`autogroup:member` oder eine Gruppe mit euren Benutzern nehmen. Der ThinClientManager erzeugt für
Headscale eine Fassung ohne `tests` und `ssh` (mit Headscale noch nicht ausprobiert).

### Stick bauen

1. Im Stick-Fenster den Haken **Fernzugang über Tailscale/Headscale** setzen.
2. Im Dialog: **Server** leer lassen (tailscale.com) oder die Adresse deines Headscale-Servers
   (`https://headscale.example.com`), **Tags** (Standard `tag:thinclient`) und den **Auth-Key** eingeben.
3. Stick wie gewohnt bauen.

> **Achtung:** Der Auth-Key liegt lesbar auf dem Stick (`autoinstall\tailscale-authkey`). Wer ihn hat,
> kann bis zum Ablauf Geräte mit diesem Tag in deinem Tailnet anmelden. Diese Geräte bekommen keinen
> Zugriff auf etwas, sie sind nur erreichbar. Mit der Geräte-Freigabe kommt ohne dich ohnehin keines
> herein. Nach der letzten Installation den Key in der Konsole widerrufen.

### Nach der Installation

- Der Thin Client meldet sich schon während der Installation an. Im Report stehen **Tailnet-IP**,
  **Tailnet-Name** und der Geräteschlüssel (`nodekey:...`).
- Mit Geräte-Freigabe steht er in der Konsole unter **Machines** als „Needs approval“. Vergleiche Name
  und Geräteschlüssel mit dem Report, dann **Approve**.
- Klappt die Anmeldung bei der Installation nicht (z. B. kein Internet), versucht der Thin Client es bei
  jedem Start erneut, bis es klappt. Bis dahin liegt der Key auf dem Gerät (nur für root lesbar); danach
  wird er gelöscht.
- Den Kunden darüber informieren, dass ein Fernzugang besteht.

Am Gerät geht es als `admin`:

| Befehl | Wirkung |
|---|---|
| `sudo thinclient-tailscale status` | zeigt, ob der Fernzugang an ist, Tailnet-IP, Freigabe |
| `sudo thinclient-tailscale off` / `on` | Fernzugang abschalten / wieder einschalten (bleibt nach Neustart, auch im Nur-Lesen-Modus) |
| `sudo thinclient-tailscale join <datei>` | mit einem neuen Auth-Key aus einer Datei anmelden (z. B. nach Löschen in der Konsole) |

Ein Gerät, das du in der Konsole löschst, ist sofort nicht mehr erreichbar. Um es wieder aufzunehmen,
brauchst du einen neuen Key (`join`) oder eine Neuinstallation.

### Im ThinClientManager (ab v0.8.1)

Freigeben, Entfernen und die Regeln gehen auch direkt im ThinClientManager, ohne die Konsole.

**Einmalig: Zugang eintragen.**

1. **Tailscale:** In der Konsole unter **Settings → Trust credentials** einen **OAuth-Client** anlegen.
   Recht **Devices: Core** mit Lesen und Schreiben, Tags: die Tags deiner Thin Clients (z. B.
   `tag:thinclient`). Client-ID und Secret notieren; das Secret zeigt Tailscale nur einmal.
   **Headscale:** auf dem Server `headscale apikeys create` ausführen.
2. Im ThinClientManager, Reiter **Einstellungen → Tailnet (Fernzugang)**: **Server** leer lassen
   (Tailscale) oder `https://headscale.example.com`, **Tags** wie beim Stick-Bau, die **OAuth-Client-ID**
   (nur Tailscale) und das **Secret** bzw. den **API-Key**. Dann **Speichern**.
   Das Secret kommt nur in den Tresor (Eintrag `Tailnet/API-Zugang`), nie in `settings.json`.
3. **Testen** zeigt, wie viele Geräte im Tailnet sind und wie viele auf Freigabe warten. Ab v0.8.2 warnt
   **Testen** (und **Tailnet: Status**), wenn der OAuth-Client mehr Rechte hat als **Devices: Core**,
   zum Beispiel `all`. Dann einen neuen Client nur mit Devices: Core anlegen und den alten löschen.

> **Achtung, Headscale:** Ein API-Key von Headscale hat volle Admin-Rechte über den ganzen Server. Er liegt
> nur im Tresor, aber wer den Tresor öffnen kann, kann damit alles in Headscale ändern. Den Key mit kurzer
> Laufzeit anlegen (`--expiration`) und bei Bedarf mit `headscale apikeys expire` sperren.

**Regeln erzeugen.** **Einstellungen → Tailnet-Regeln erzeugen …** zeigt die Regeln für deine Tags. Unter
**Zugriff für** steht, wer per SSH auf die Thin Clients darf (Standard: `autogroup:admin` bei Tailscale,
`autogroup:member` bei Headscale; auch `group:name` oder eine Anmeldung). **In die Zwischenablage**,
dann **Admin-Konsole öffnen** und dort den ganzen Inhalt ersetzen. Bei Headscale gehört der Text in die
Policy-Datei des Servers.

**Thin Clients im Tailnet.** Im Reiter **Thin Clients** ein Gerät aus dem Inventar wählen:

| Knopf | Wirkung |
|---|---|
| **Tailnet: Status** | sucht das Gerät im Tailnet und zeigt Name, IP, Tags, Freigabe und online/offline |
| **Im Tailnet freigeben** | gibt ein wartendes Gerät frei (nur Tailscale; bei Headscale sind Geräte sofort drin) |
| **Aus Tailnet entfernen** | löscht das Gerät aus dem Tailnet; wieder hinein nur mit neuem Key oder Neuinstallation |

- Das Gerät wird über den **Geräteschlüssel aus dem Report** zugeordnet, sonst über die Tailnet-IP oder
  den Namen. Klappt die Zuordnung nur über den Namen, sagt die Rückfrage das deutlich; dann genau prüfen.
- Freigeben und Entfernen gehen **nur bei Geräten mit einem deiner Tags**. Dein Notebook oder andere
  persönliche Geräte kann der ThinClientManager so nicht entfernen.
- Jede Abfrage, Freigabe und Entfernung steht mit Zeit und Windows-Benutzer im Protokoll.
- **Verbinden, Status und Logs** nehmen automatisch die Tailnet-IP, wenn das Gerät im LAN und unter seinem
  Namen nicht erreichbar ist. Der Host-Schlüssel wird wie immer gegen den Tresor geprüft.
- **Status abfragen** zeigt zusätzlich die Zeile **Tailscale** (an/aus, Zustand, Tailnet-IP).
- Die Übersichtsseite zeigt die Tailnet-IP unter der IP-Adresse und nutzt sie ebenfalls, wenn das LAN
  nicht geht.

## Neu installieren

Startet ein schon installierter Thin Client vom Stick, erscheint das Menü „Thin Client ist bereits
installiert“. Nach 10 Sekunden startet er von der internen Platte. Für eine Neuinstallation
„NEU INSTALLIEREN“ wählen. **Das löscht das Gerät.** Ein Code wird dann nicht mehr abgefragt, die
Wahl im Menü gilt als Bestätigung; es bleibt die 15-Sekunden-Warnung.

Ohne den Schutz (beim Stick-Bau abgewählt) gibt es kein Menü. Dann fragt der Stick einen
vierstelligen Code ab, weil die Platte nicht leer ist (siehe [Installation](INSTALLATION.md#c-thin-client-installieren)).

## Admin-Passwort vergessen

Das Passwort von `admin` brauchst du für Updates, RDP-Änderungen und die Fernwartung (sudo). Es liegt
nur als Hash auf dem Stick und lässt sich **nicht zurückholen**. Der SSH-Schlüssel allein hilft nicht:
Um das Passwort zu ändern, verlangt Linux das alte.

- **Stick:** „Stick verwalten“ → „Einstellungen ändern“ → im Feld „Passwort ‚admin‘“ ein neues
  eintragen (das alte wird nicht abgefragt) → speichern. Es gilt für alle Geräte, die **danach**
  installiert werden.
- **Bereits installierte Thin Clients:** mit dem Stick neu installieren („NEU INSTALLIEREN“ im
  Startmenü). Report und Schlüssel werden dabei neu erzeugt.
- Für Geübte gibt es den üblichen Linux-Weg über das GRUB-Startmenü (Wiederherstellungsmodus,
  dort `passwd admin`). **Den haben wir nicht getestet.** Das Menü ist versteckt; es erscheint, wenn
  man beim Start im richtigen Moment Esc (UEFI) bzw. Umschalt (BIOS) drückt. Im Nur-Lesen-Modus
  wäre die Änderung nach dem nächsten Neustart wieder weg.

## Sicherheit

- **Der Stick löscht jeden Rechner, von dem er bootet**, auch einen fremden PC. Seit v0.4.5 aber
  nur nach Eingabe eines Codes, wenn schon etwas auf der Platte liegt (Standard).
- **Auf dem Stick liegen private Schlüssel** (`admin_ed25519`). Bewahre den Stick sicher auf und
  verschiebe die Schlüssel am besten in einen Passwort-Tresor.

Mehr: [SICHERHEIT.md](SICHERHEIT.md)
