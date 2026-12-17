# Handbuch

Betrieb und Wartung eines installierten Thin Clients. Installation: [INSTALLATION.md](INSTALLATION.md).

## Anmeldung am Firmen-PC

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

## Übersicht aller Thin Clients

Doppelklicke auf dem Stick ganz oben `Thin-Clients-Uebersicht.cmd`. Im Browser öffnet sich eine Liste
aller Geräte, für die unter `reports\` ein Login liegt:

![Übersicht der installierten Thin Clients](bilder/uebersicht.png)

| Spalte / Knopf | Bedeutung |
|---|---|
| Installation | Ergebnis (erfolgreich, mit Warnungen, fehlgeschlagen) und Datum |
| Version | Version des Builders, mit dem installiert wurde |
| IP-Adresse | IP am Installationstag (kann sich per DHCP ändern) |
| Nur-Lesen | Stand am Installationstag |
| Erreichbar | Wird beim Öffnen geprüft (SSH-Port 22): erst die IP, dann der Gerätename |
| **Verbinden** | SSH-Fenster als `admin`, wie `connect.cmd` |
| **Log** | Report, Status und alle Diagnose-Logs im Browser |
| **Updates** | SSH-Fenster, das alle Updates einspielt und danach einen Neustart anbietet. Fragt nach dem Passwort von `admin`. Bei Geräten im Nur-Lesen-Modus gesperrt. |

- Die Seite läuft nur auf deinem PC, nicht im Netz. Das schwarze Fenster offen lassen; Schließen
  beendet die Übersicht.
- Sicherheitsupdates spielen die Geräte ohne Nur-Lesen-Modus ohnehin täglich selbst ein. Der Knopf ist
  für „jetzt sofort, alles, mit Neustart“.
- Verbinden und Updates prüfen den Fingerabdruck des Geräts (aus `known_hosts` auf dem Stick), auch
  wenn sich die IP geändert hat. Passt er nicht, bricht SSH ab: Dann wurde das Gerät neu installiert
  oder unter der Adresse antwortet ein anderes.
- **Mehrere Sticks:** Die `reports`-Ordner, `Thin-Clients-Uebersicht.cmd` und `payload\windows\` in
  einen gemeinsamen Ordner kopieren und die `.cmd` dort starten.
- Geräte ohne Login (fehlgeschlagene Installationen) stehen unter der Liste, mit Link zum Log.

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

**Updates einspielen (am besten jeden Monat):**

1. `sudo thinclient-readonly off`, dann `sudo reboot`
2. `sudo apt update && sudo apt full-upgrade`
3. `sudo thinclient-readonly on`, dann `sudo reboot`

Auch weg nach jedem Neustart: WLAN-Zugänge und Monitor-Einstellungen. Erhalten bleiben (ab v0.3.7) der
gemerkte RDP-Benutzername und das Zertifikat des RDP-Servers: Nach jeder erfolgreichen Anmeldung
schreibt das Hilfsprogramm `thinclient-persist` beides auf die Platte. Firefox und andere Snap-Programme stehen in diesem Modus nicht zur Verfügung.

## Neu installieren

Startet ein schon installierter Thin Client vom Stick, erscheint das Menü „Thin Client ist bereits
installiert“. Nach 10 Sekunden startet er von der internen Platte. Für eine Neuinstallation
„NEU INSTALLIEREN“ wählen. **Das löscht das Gerät.**

## Sicherheit

- **Der Stick löscht jeden Rechner, von dem er bootet**, auch einen fremden PC.
- **Auf dem Stick liegen private Schlüssel** (`admin_ed25519`). Bewahre den Stick sicher auf und
  verschiebe die Schlüssel am besten in einen Passwort-Tresor.

Mehr: [SICHERHEIT.md](SICHERHEIT.md)
