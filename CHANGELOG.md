# Changelog

Alle Versionen sind Vorabversionen. Downloads: [Releases](https://github.com/thefrozn/xubuntu-thinclient-builder/releases).

## v0.8.3 (2026-12-29)

Tempo: ThinClientManager und Übersichtsseite warten weniger. Keine neuen Funktionen.

- **Erreichbarkeit:** LAN-IP, Gerätename und Tailnet-IP werden gleichzeitig geprüft statt nacheinander. Ein
  ausgeschaltetes Gerät kostet noch etwa 1,5 s statt 4,2 s. Der Vorrang bleibt: LAN-IP, dann Name, dann Tailnet-IP.
- **Inventar und Reports:** Mit 200 Geräten lädt das Inventar in etwa 0,65 s statt 0,96 s, die Suche nach neuen
  Reports dauert 0,6 s statt 1,8 s.
- **Abgleich mit dem zentralen Ordner:** etwa doppelt so schnell (gemessen mit 800 Dateien auf lokaler Platte).
- **Behoben:** Der Manager fragte alle 3 Sekunden auch Netzlaufwerke ab. Ein nicht erreichbarer Server konnte das
  Fenster dadurch einfrieren lassen.
- **Kleinerer Download:** Die Beleg-Screenshots der Tests und alte Hauptbilder sind nicht mehr in der ZIP-Datei, sie
  stehen auf GitHub.
- Neu für Entwickler: `tests/Bench-Manager.ps1` misst diese Wege.

## v0.8.2 (2026-12-25)

Tailnet-Zugang gegen das echte Tailscale getestet, Warnung bei zu weiten Rechten.

- **Neu: Warnung zu den Rechten des OAuth-Clients.** Hat der Client mehr als „Devices: Core“ (zum Beispiel „all“),
  warnen „Testen“ unter Einstellungen → Tailnet und „Tailnet: Status“. Die Warnung steht auch im Log. Darf der Client
  Geräte nur lesen, sagt der Manager, dass Freigeben und Entfernen nicht gehen.
- **Getestet gegen das echte Tailscale** (Test-Tailnet, OAuth-Client): Gerät über den Geräteschlüssel aus dem
  Report finden, Status und SSH über die Tailnet-IP, Freigeben, Entfernen. Noch **ungetestet**: Freigabe eines
  wartenden Geräts, Headscale.

## v0.8.1 (2026-12-18)

Fernzugang im ThinClientManager: Thin Clients im Tailnet finden, freigeben und entfernen.

- **Neu: Tailnet-Zugang** unter Einstellungen → Tailnet. Tailscale über einen OAuth-Client nur mit dem Recht
  „Devices: Core“, Headscale über einen API-Key. Secret bzw. Key liegen nur im Tresor.
- **Neu im Reiter Thin Clients:** „Tailnet: Status“, „Im Tailnet freigeben“ und „Aus Tailnet entfernen“. Das Gerät
  wird über den Geräteschlüssel aus dem Report zugeordnet. Freigeben und Entfernen gehen nur bei Geräten mit einem
  der Thin-Client-Tags, mit Rückfrage und Eintrag im Protokoll.
- **Neu: Tailnet-Regeln erzeugen** passend zu den Tags, zum Kopieren in die Admin-Konsole (oder die Policy-Datei
  von Headscale).
- **Verbinden über das Tailnet:** Verbinden, Status, Logs und die Übersichtsseite nehmen automatisch die
  Tailnet-IP, wenn das Gerät im LAN nicht erreichbar ist. „Status abfragen“ zeigt den Tailscale-Zustand.
- Getestet mit ersetzter API (Tailscale und Headscale) und am echten Fenster. Noch **ungetestet**: gegen das echte
  Tailscale-API mit einem OAuth-Client, Headscale.

## v0.8.0 (2026-12-18)

Fernzugang zu Thin Clients beim Kunden über Tailscale oder Headscale (nächste Stufe: v0.8.1 im ThinClientManager).

- **Neu: Fernzugang über Tailscale/Headscale** (Stick-Fenster, Standard aus). Der Thin Client meldet sich
  bei der Installation mit einem Tag (Standard `tag:thinclient`) im Tailnet an. Admins erreichen ihn dann von
  überall per SSH: Übersicht, Verbinden, Logs und Fernwartung, ohne Portfreigabe beim Kunden.
- **Nur SSH aus dem Tailnet:** Eine eigene Firewall-Regel auf dem Gerät verwirft alles außer Port 22, auch wenn
  die Regeln im Tailnet mehr erlauben. Keine fremden Routen, kein fremdes DNS, kein Tailscale SSH.
- **Freigabe:** Mit Geräte-Freigabe im Tailnet wartet ein neuer Thin Client, bis du ihn in der Konsole freigibst.
  Der Report nennt Tailnet-IP, Tailnet-Name und Geräteschlüssel zum Vergleichen.
- **Auth-Key:** liegt lesbar auf dem Stick (Warnung im Fenster, im Log und in `LIESMICH.txt`), auf dem Gerät nur
  bis zur Anmeldung, nie in `thinclient.conf` und nie auf einer Kommandozeile. Diagnose-Logs filtern ihn heraus.
- **Am Gerät:** `sudo thinclient-tailscale status | on | off | join <datei>`, auch im Nur-Lesen-Modus.
- **Updates:** Tailscale kommt aus der offiziellen Paketquelle (Signaturschlüssel mit fester Prüfsumme) und wird
  automatisch aktualisiert.
- Vorlage für die Tailnet-Regeln im Handbuch.
- Getestet mit Attrappen (Shell- und PowerShell-Tests) und in der Test-VM mit tailscale.com: Anmeldung bei der
  Installation, SSH über das Tailnet, nur Port 22 erreichbar, Key auf dem Gerät gelöscht. Noch **ungetestet**:
  Geräte-Freigabe, on/off am Gerät, Headscale.

## v0.7.0 (2026-12-18)

Dritte Stufe des Verwaltungstools: mehrere Mitarbeiter, zentraler Ordner, Sicherung.

- **Neu: Abgleich mit einem zentralen Ordner.** Jeder arbeitet auf seiner eigenen Kopie, auch ohne
  Netz; **Backup → Jetzt synchronisieren** gleicht Verbindungen, Inventar und Cisco-Dateien Datei für
  Datei mit einem Netzlaufwerk ab. Auf Wunsch fragt der ThinClientManager beim Start und Beenden.
- **Konflikte werden angezeigt, nicht überschrieben.** Wurde dieselbe Datei auf beiden Seiten
  geändert, bleiben beide Versionen; im Reiter Backup wird entschieden, welche gilt.
- **Tresor zusammenführen** (KeePassXC merge) in beide Richtungen, auch nach einem Wechsel des
  Master-Passworts (dann wird einmal nach dem neuen bzw. alten gefragt).
- **Sperre** im zentralen Ordner mit Benutzer und Zeit; verwaiste Sperren (über 10 Minuten) werden
  erkannt. Geschrieben wird immer erst in eine Temp-Datei, dann umbenannt.
- **Protokoll** `audit.log` im zentralen Ordner: wer hat wann was gemacht (ohne Geheimnisse).
- **Sicherung der Daten:** Verbindungen, Inventar, Tresor und Einstellungen als verschlüsselte
  `.tcbak`; Wiederherstellen mit Vorschau und Bestätigung. Dazu automatische Sicherungen im
  zentralen Ordner nach jedem Abgleich mit Änderungen (die letzten 30).
- **Behoben:** Der Ein-Befehl-Weg (`schnellstart.ps1`) brach in PowerShell 7 ab.
- Getestet auf einem PC mit zwei Datenordnern, lokal und über eine SMB-Freigabe, mit zwei Prozessen
  gleichzeitig. Nicht getestet: zwei echte PCs an einem Server-Netzlaufwerk und Netzabbrüche während
  des Abgleichs.

## v0.6.0 (2026-12-18)

Zweite Stufe des Verwaltungstools (nächste: v0.7.0 zentraler Abgleich und Sicherung).

- **Neu: Tresor.** Private SSH-Schlüssel der Thin Clients und Passwörter liegen in einer
  KeePassXC-Datei (`data\tresor.kdbx`) mit Master-Passwort. Das Master-Passwort steht nur im
  Arbeitsspeicher und geht nie auf Platte, ins Log oder auf die Kommandozeile (automatisch geprüft).
  KeePassXC 2.8.0 wird beim ersten Bedarf mit fester Prüfsumme geladen. **Master-Passwort ändern**
  unter Einstellungen.
- **Neu: Inventar.** Je Thin Client eine Datei `data\clients\<gerät>.json` mit Hardware, IP, MAC,
  Version, Optionen, Bootmodus und letztem Status; Report und Logs daneben. Keine Datenbank.
- **Neu: Vom Stick übernehmen.** Steckt ein Stick mit neuen Reports, bietet der ThinClientManager an,
  sie ins Inventar und den Schlüssel in den Tresor zu übernehmen. Erst wenn der Schlüssel aus dem
  Tresor zurückgelesen und geprüft ist, wird er auf dem Stick überschrieben und gelöscht (auf Flash
  ohne Garantie, siehe Sicherheit). Bei jedem Fehler bleibt der Stick unverändert.
- **Reiter Thin Clients:** Verbinden mit dem Schlüssel aus dem Tresor (eigener Temp-Ordner, danach
  gelöscht), **Status abfragen** (Laufzeit, Version, offene Updates, Platte, Nur-Lesen, Terminal-Sperre,
  Cisco, Fernwartung, letzter Start) und **Logs holen**, alles nur auf Knopfdruck mit kurzem Timeout.
  Nicht erreichbar: kurze Meldung, der letzte Stand mit Datum bleibt. **Passwörter …** speichert
  `admin`-/`user`-Passwort eines Geräts im Tresor.
- **Verbindungen:** Das Windows-Passwort der automatischen Anmeldung kann im Tresor stehen und wird
  beim Stick-Bau vorbelegt.
- Getestet gegen eine Test-VM: Status und Logs. Nicht am Gerät getestet: das SSH-Fenster mit Schlüssel
  aus dem Tresor (nur automatisch nachgebildet) und Win32-OpenSSH auf einem PC ohne eingebautes SSH.

## v0.5.0 (2026-12-18)

Erste Stufe des Verwaltungstools (weitere Stufen: v0.6.0 Tresor, Inventar, Import vom Stick; v0.7.0
zentraler Abgleich und Sicherung).

- **Neu: ThinClientManager.** Portables Fenster mit den Reitern Sticks, Thin Clients, Verbindungen,
  Backup und Einstellungen. Start per Doppelklick auf `ThinClientManager\Start.cmd`, ohne
  Installation und ohne Adminrechte, auch vom Netzlaufwerk oder USB-Stick. Die ZIP enthält jetzt den
  Ordner `ThinClientManager` (mit `app`, `tools`, `data`); `Stick-erstellen.cmd` liegt in `app`.
- **Reiter Verbindungen:** RDP-Verbindungen anlegen, ändern, löschen und von einem Stick übernehmen,
  gespeichert ohne Passwörter. Beim Bau eines neuen Sticks wählst du sie per Häkchen aus; bei
  automatischer Anmeldung kommt vorher eine deutliche Warnung.
- **Reiter Sticks und Thin Clients:** „Stick verwalten“ und die Übersicht aller Geräte im selben
  Fenster. Erreichbarkeit und Aktionen nur auf Knopfdruck.
- **Adminrechte nur noch zum Schreiben auf den Stick.** Fenster, Downloads und Einstellungen laufen
  ohne; Windows fragt erst beim Klick auf „Stick erstellen“ (bzw. Speichern, Wiederherstellen, Neu
  bauen). Der Hilfsprozess bekommt keine Klartext-Passwörter.
- **Selbstaktualisierung:** Der ThinClientManager vergleicht seine Version mit dem zentralen Ordner
  (Einstellungen) bzw. GitHub und aktualisiert sich nach Rückfrage; GitHub-Downloads nur mit
  passender SHA-256-Prüfsumme. Daten und Einstellungen bleiben.
- **Fehler behoben:** Seit v0.4.0 baute das Fenster „Stick erstellen“ keinen **neuen** Stick (auch
  nicht aus einer Sicherung); nur „Einstellungen ändern“ funktionierte. Der Weg ohne Fenster
  (`-NoGui`) war nicht betroffen.
- Schnellstart startet jetzt den ThinClientManager und entpackt jede Version in einen eigenen Ordner.
- **Fehler behoben:** Aus PowerShell 7 heraus gestartet, konnten `Stick-erstellen.cmd` (und jetzt
  `Start.cmd`) die Richtlinie „AllSigned“ nicht prüfen. Per Doppelklick war das nicht betroffen.

## v0.4.5 (2026-12-18)

- **Neu: Rückfrage vor dem Löschen** (Standard an). Liegt auf der Platte schon etwas, z. B. Windows
  auf einem PC, in dem der Stick vergessen wurde, zeigt der Stick den Inhalt der Platte und löscht
  erst, wenn ein vierstelliger Zufallscode eingetippt wird. Ohne Eingabe schaltet er nach 10 Minuten
  aus, ohne zu löschen. Leere Platten und „NEU INSTALLIEREN“ im Startmenü laufen weiter ohne Code.
  Abwählbar beim Stick-Bau und über „Stick verwalten“. Wirkt nach „Stick verwalten → Aktualisieren“.
- Hinweis beim Stick-Bau: Das `admin`-Passwort lässt sich nicht aus dem Stick auslesen. Neuer
  Handbuch-Abschnitt „Admin-Passwort vergessen“.
- Sicherheitshinweise ergänzt: Wer vor dem Thin Client sitzt, kann Root werden (kein GRUB-Passwort,
  keine Plattenverschlüsselung).

## v0.4.4 (2026-12-17)

Korrekturen an der Fernwartung, gefunden beim Gerätetest von v0.4.3:

- **Fehler behoben:** Der Viewer stellte die Bildschirmauflösung des Thin Clients um (z. B. auf
  800x600), und sie blieb auch nach der Sitzung so. Jetzt bleibt sie unverändert.
- **Fehler behoben:** Der Hinweis „Fernwartung aktiv“ erschien nicht. Jetzt steht während der ganzen
  Sitzung oben rechts eine Meldung, auch über der RDP-Sitzung im Vollbild.
- **Fehler behoben:** Nach dem Schließen des Viewers öffnete er sich sofort wieder, die Sitzung lief
  weiter. Jetzt endet sie wenige Sekunden nach dem Schließen.
- Wirkt, sobald die Übersicht von einem aktualisierten Stick läuft (sie bringt `thinclient-vnc` mit);
  ein Neuinstallieren der Geräte ist nicht nötig.

## v0.4.3 (2026-12-17)

- **Neu: Fernwartung.** Über den Knopf **Bildschirm** der Übersicht siehst und bedienst du den
  Bildschirm eines Thin Clients (VNC, nur durch den SSH-Tunnel, ohne offenen Port im Netz).
  Standardmäßig an; der Benutzer muss jedes Mal zustimmen. Beides ist beim Stick-Bau wählbar und
  später änderbar (Stick verwalten, Menü des Knopfs, `sudo thinclient-vnc`). Der Viewer (TigerVNC)
  wird beim ersten Gebrauch geladen und per SHA-256 geprüft. Für schon installierte Geräte bietet das
  Menü an, den VNC-Server nachzuinstallieren.


- **Fehler behoben:** Der Knopf **RDP** der Übersichtsseite startete in v0.4.1 nicht. Das Fenster ging
  auf, aber die Verbindung kam nicht zustande, weil die Befehlszeile für Windows zu lang war. Die
  Übersicht schickt ihre Skripte jetzt komprimiert.
- **Fehler behoben:** Beim Löschen einer RDP-Verbindung (`thinclient-rdp remove`, Knopf RDP → `x`)
  blieb ihr gemerkter Benutzername liegen und rückte nicht mit auf. Eine später neu angelegte
  Verbindung konnte so einen fremden Benutzernamen vorschlagen. Jetzt wandert er mit bzw. wird
  gelöscht, im Nur-Lesen-Modus auch auf der Platte. Wirkt, sobald die Übersicht von einem
  aktualisierten Stick läuft; ein Neuinstallieren der Geräte ist nicht nötig.

## v0.4.1 (2026-12-17)

- **Neu: mehrere RDP-Verbindungen.** Bis zu 9 Verbindungen, jede mit eigenem Namen, Server, Domäne,
  Anmeldeart, Benutzer, Passwort für die automatische Anmeldung und Zertifikatsprüfung. Am Thin Client
  erscheint vor jeder Anmeldung eine Auswahlliste („Mit welchem PC verbinden?“); bei nur einer Verbindung
  bleibt alles wie bisher. Im Fenster zum Stick-Bau: **Verbindung** mit **Neu** und **Entfernen**. Siehe
  [Handbuch](docs/HANDBUCH.md#mehrere-rdp-verbindungen).
- Übersichtsseite, Knopf **RDP**: Verbindung wechseln, neu anlegen, umbenennen und löschen. Am Gerät:
  `thinclient-rdp list`, `add`, `-n N …`, `remove`. Neue Verbindungen gehen nur bei Geräten, die ab
  v0.4.1 installiert wurden (ältere Kiosks kennen die Liste nicht).
- **Fehler behoben:** „Einstellungen ändern“ und „Aus Sicherung laden“ verlangten trotz des Hinweises
  „leer lassen = bisheriges Passwort bleibt“ neue Passwörter für `admin` und `user` (seit v0.4.0).

## v0.4.0 (2026-12-17)

- **Neu: Stick verwalten.** `Stick-verwalten.cmd` auf dem Stick öffnet ein Fenster mit fünf Aufgaben:
  **Einstellungen ändern** (vorbelegt, Passwörter bleiben ohne Neueingabe), **Nach Updates suchen**
  (neue Version von GitHub mit Prüfsumme, neues Xubuntu), **Sichern** (verschlüsselte `.tcbak`-Datei mit
  Einstellungen, Reports und SSH-Schlüsseln), **Wiederherstellen** und **Neu bauen** (neuestes Xubuntu,
  Einstellungen und Reports bleiben). Nichts davon ändert bereits installierte Thin Clients. Siehe
  [Handbuch](docs/HANDBUCH.md#stick-verwalten) und [Sicherheit](docs/SICHERHEIT.md).
- Der Stick enthält jetzt eine Kopie des Programms (`builder\`), damit das Verwalten auch ohne Internet
  geht.
- Im Fenster zum Stick-Bau: **„Vorhandenen Stick verwalten …“** (auch für Sticks aus v0.3.9 und älter)
  und **„Aus Sicherung laden …“** (neuer Stick mit Einstellungen und Reports aus einer Sicherung).
- Beim Schreiben werden alte Skripte vorher entfernt, damit keine Datei einer älteren Version mit
  installiert wird.
- **Neu: Fortschrittsanzeige während der Installation.** Statt des Xubuntu-Desktops steht nach dem
  Countdown „THIN CLIENT WIRD INSTALLIERT“ mit Schritt (1 bis 6), Laufzeit und Gerätename am Bildschirm.
- **Updates erst nach der Installation (neuer Standard).** Die Installation dauert dadurch ca. 13 statt
  ca. 19 Minuten (Testgerät). Neuer Haken „Updates schon bei der Installation einspielen“ für das alte
  Verhalten. Sticks, die mit älteren Versionen gebaut wurden, behalten das alte Verhalten, bis man es
  unter „Einstellungen ändern“ umstellt. Wichtig für den Nur-Lesen-Modus, siehe
  [Sicherheit](docs/SICHERHEIT.md).
- Übersichtsseite: neuer Knopf **RDP**. Er ändert am installierten Gerät Server, Domäne, Anmeldeart,
  Benutzer, das Passwort für die automatische Anmeldung, die Zertifikatsprüfung und das Programm. Das
  geht auch im Nur-Lesen-Modus (direkt auf die Platte) und bei Geräten aus älteren Versionen. Am
  Gerät: `thinclient-rdp`.
- Übersichtsseite: neuer Knopf **Nur-Lesen** (ein/aus, wirkt nach einem Neustart). **Updates** geht
  jetzt auch bei Geräten im Nur-Lesen-Modus: Das Fenster bietet an, ihn auszuschalten und neu zu starten.

## v0.3.9 (2026-12-17)

- **Neu: Übersicht aller installierten Thin Clients.** `Thin-Clients-Uebersicht.cmd` auf dem Stick
  doppelklicken: Im Browser stehen alle Geräte mit Login unter `reports\`, mit Ergebnis, Datum,
  Version, IP, Nur-Lesen und ob sie gerade erreichbar sind. Knöpfe: **Verbinden** (SSH als admin),
  **Log** (Report und Diagnose-Logs), **Updates** (alle Updates jetzt, danach Neustart auf Wunsch;
  gesperrt im Nur-Lesen-Modus). Läuft nur auf dem eigenen PC, ohne Adminrechte, siehe
  [Handbuch](docs/HANDBUCH.md#übersicht-aller-thin-clients) und [Sicherheit](docs/SICHERHEIT.md).
  Ältere Reports werden mit angezeigt; die Datei selbst kommt mit einem neu gebauten Stick.
- Neue Tests für die Auswahl der Zielplatte, die Umschalter am Gerät, die Cisco-Installation und die
  Monitor-Anordnung.
- Kontaktadresse in [LICENSING.md](LICENSING.md).

## v0.3.8 (2026-12-14)

- **Neu: Zertifikat des RDP-Servers wahlweise nicht prüfen.** Haken im Builder-Fenster bzw.
  `"RdpCertIgnore": true` in der JSON-Datei, später umschaltbar mit `sudo thinclient-rdpcert ignore|check`.
  Standard bleibt: prüfen. Unsicher, nur im geschützten Netz oder über VPN, siehe
  [Sicherheit](docs/SICHERHEIT.md).
- Handbuch: Der gemerkte Benutzername bleibt seit v0.3.7 auch im Nur-Lesen-Modus erhalten (Text war veraltet).

## v0.3.7 (2026-12-13)

Korrekturen aus einer Prüfung der RDP-Strecke:
- **Geändertes Server-Zertifikat (FreeRDP):** Erneuert Windows sein RDP-Zertifikat, schlug bisher jede
  Verbindung fehl, mit der falschen Meldung „Benutzername/Passwort prüfen“; die automatische Anmeldung
  schaltete sich ab. Jetzt fragt der Thin Client, ob das neue Zertifikat angenommen werden soll.
- **Automatische Anmeldung am Thin Client wird geprüft:** Fehlt die Xfce-Sitzung oder überschreibt eine
  andere LightDM-Datei die Einstellung, bricht die Installation mit klarer Meldung ab, statt
  „ERFOLGREICH“ zu melden.
- **Nur-Lesen-Modus:** Gemerkter RDP-Benutzername und angenommenes Server-Zertifikat bleiben jetzt über
  einen Neustart erhalten (neues Hilfsprogramm `thinclient-persist`). Vorher waren beide nach jedem
  Start weg, und das erste Verbinden vertraute jedem Zertifikat.
- **Remmina mit festem Benutzer `FIRMA\max`:** Der Benutzer wurde nicht vorbelegt (Backslash im Profil).
  Jetzt werden Domäne und Benutzer getrennt eingetragen.
- **Cisco gewählt, Paket fehlt auf dem Stick:** Der Kiosk wartete endlos auf das VPN. Jetzt verbindet er
  RDP ohne VPN; der Report warnt deutlich.
- **`"RdpClient": "Remmina"` in einer Konfigurationsdatei** (Großschreibung): Der Kiosk rief FreeRDP auf,
  das nicht installiert war. Der Wert wird jetzt klein geschrieben.

## v0.3.6 (2026-12-13)

- **Neue Lizenz:** Ab dieser Version gilt die PolyForm Internal Use License 1.0.0 mit zusätzlicher Erlaubnis
  für private Nutzung („Source Available“, nicht Open Source): kostenlos für dich selbst, privat oder im eigenen
  Unternehmen; Weitergabe, Verkauf und Dienstleistungen für andere brauchen eine kommerzielle Lizenz. Siehe
  [LICENSING.md](LICENSING.md). Versionen bis v0.3.5 bleiben unter der Elastic License 2.0.
- Fremde Bestandteile und Bildrechte stehen jetzt in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)
  (vorher `LIZENZEN.md`). Neu: [CONTRIBUTING.md](CONTRIBUTING.md) und [CLA.md](CLA.md) für Beiträge.
- Doku: Installations-Video (GIF) in README und Installationsanleitung.

## v0.3.5 (2026-12-10)

- Intern: Der Hintergrund-Bau des Fensters ist eine eigene Funktion. Der automatische Testbau kann
  denselben Weg gehen, damit wird der Bau im Fenster jetzt mitgetestet (Installation erfolgreich).

## v0.3.4 (2026-12-10)

- **Behoben:** v0.3.3 startete gar nicht (Syntaxfehler durch einen Kommentar mitten in einer Zeile).
  Ein Test prüft jetzt jede PowerShell-Datei auf Syntaxfehler.

## v0.3.3 (2026-12-10) – defekt, nicht verwenden

- **Behoben:** Im Fenster brach der Stick-Bau mit v0.3.2 ab („Die Benennung 'Remove-TcMd5Entry' wurde nicht
  … erkannt“). Der Bau läuft im Hintergrund und bekam die neue Funktion nicht mit. Ein Test prüft
  jetzt, dass dort jede benötigte Funktion ankommt.

## v0.3.2 (2026-12-10)

- **Behoben:** Auf PCs mit FIPS-Modus (Firmenrichtlinie) brach der Stick-Bau bei „Schreibe GRUB- und
  Autoinstall-Konfiguration“ ab („nicht Teil der FIPS-überprüften … Algorithmen“). Das Skript
  benutzt kein MD5 mehr; unter FIPS getestet.
- Hauptbild neu: automatische Anmeldung ohne Eingabe. Neu im README: Galerie mit der Anmeldung über
  Remmina (Benutzer vorgegeben).

## v0.3.1 (2026-12-10)

- **Neu:** Schnellstart mit einer Zeile in Eingabeaufforderung oder PowerShell: lädt die neueste
  Version, prüft die SHA-256-Prüfsumme und startet den Stick-Bau (`schnellstart.ps1`).
- Startdatei heißt jetzt `Stick-erstellen.cmd` (ohne Leerzeichen, in PowerShell `.\Stick-erstellen.cmd`).
  Erlaubt eine Gruppenrichtlinie nur signierte Skripte, erklärt sie das verständlich, statt den
  roten PowerShell-Fehler zu zeigen.

## v0.3.0 (2026-12-10)

- **Neu:** Beim Stick-Bau wählbar, wie die RDP-Anmeldung aussieht (nur FreeRDP; Remmina: eingeben
  oder fest):
  - **Benutzername merken** (neuer Standard): Danach gibt man nur noch das Passwort ein.
    „Anderer Benutzer“ wechselt den Benutzer.
  - **Benutzername fest vorgeben:** immer derselbe Benutzer, nur Passwort eingeben.
  - **Automatisch anmelden:** ohne Anmeldefenster. Das Windows-Passwort wird dafür auf Stick und
    Gerät gespeichert (Warnung im Stick-Bau, in LIESMICH.txt und im Report). Nach einem
    Fehlschlag nur ein Versuch, damit das Konto nicht gesperrt wird.
- Der Report zeigt die gewählte RDP-Anmeldung.

## v0.2.1 (2026-12-10)

- **Neu:** `Stick erstellen.cmd` startet den Stick-Bau per Doppelklick und entsperrt vorher die
  heruntergeladenen Dateien. Blockiert eine Firmenrichtlinie das Skript, zeigt es, wo es Hilfe gibt.
- **Neu:** Eigene Download-Datei `xubuntu-thinclient-builder-v0.2.1.zip` im Release, nur mit dem,
  was man zum Bauen braucht.
- **Doku:** Hilfe, wenn Windows das Skript blockiert („nicht digital signiert“); Testübersicht.
- Thin Client und Installation unverändert gegenüber v0.2.0.

## v0.2.0 (2026-12-09)

- **Neu:** Der Stick startet auch auf alten Geräten ohne UEFI (Legacy-BIOS). UEFI mit und ohne
  Secure Boot geht wie bisher. Der Thin Client wird im selben Modus installiert.
- **Neu:** Der Report zeigt den Bootmodus und prüft den passenden Bootloader.
- **Verbessert:** Im Anmeldedialog verbindet Enter im Passwortfeld. Der Server steht im Titel.
- **Verbessert:** Ist der Firmen-PC beim Verbinden weg, erscheint nach etwa 10 s „Warte auf
  Firmen-PC“ statt fast einer Minute ohne Rückmeldung.

## v0.1.2 (2026-12-09)

- **Neu:** Terminal-Sperre (Standard an): Der Kiosk-Benutzer kann kein Terminal öffnen.
- **Neu:** Nur-Lesen-Modus (Standard aus): Änderungen sind nach einem Neustart weg. Ohne
  automatische Sicherheitsupdates.
- **Neu:** Lizenz Elastic License 2.0.

## v0.1.1 (2026-12-05)

- **Behoben:** Stick-Bau brach ab, wenn der Windows-Benutzername einen Umlaut hat.
- **Behoben:** Das installierte System lief auf UTC und Englisch statt Europe/Berlin und Deutsch.

## v0.1.0 (2026-12-05)

- Erste Vorabversion: Stick-Bau unter Windows, vollautomatische Installation von Xubuntu 26.04 LTS,
  Kiosk mit RDP (FreeRDP oder Remmina) und optional Cisco VPN, Report und SSH-Zugang je Gerät.
