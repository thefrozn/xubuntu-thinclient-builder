# xubuntu-thinclient-builder

Ein USB-Stick macht alte PCs vollautomatisch zu RDP-Arbeitsplätzen für den Firmen-PC.

[![Release](https://img.shields.io/github/v/release/thefrozn/xubuntu-thinclient-builder?include_prereleases&label=Release)](https://github.com/thefrozn/xubuntu-thinclient-builder/releases)
[![Lizenz: PolyForm Internal Use](https://img.shields.io/badge/Lizenz-PolyForm%20Internal%20Use-blue)](LICENSING.md)

[Installieren](docs/INSTALLATION.md) · [Doku](docs/README.md) · [Hilfe bei Problemen](docs/FEHLERBEHEBUNG.md) · [Changelog](CHANGELOG.md)

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/bilder/anmeldung.png">
  <img src="docs/bilder/anmeldung.gif" width="960" alt="Ablauf in drei Schritten: 1. Thin Client einschalten, Xubuntu startet. 2. Der Thin Client meldet sich ohne Eingabe am Firmen-PC an (Windows zeigt „Willkommen, Max Muster“). 3. Der Windows-Desktop öffnet sich im Vollbild.">
</picture>

Neu in v0.5.0: Der ThinClientManager bündelt Sticks, Thin Clients und Verbindungen in einem portablen Fenster, ohne Adminrechte zum Starten. [Changelog](CHANGELOG.md)

## Ausprobieren

Du brauchst einen Windows-PC (Adminrechte nur zum Schreiben auf den Stick), einen USB-Stick ab 8 GB
und einen Thin Client mit LAN-Kabel. Öffne die Eingabeaufforderung oder PowerShell, füge diese Zeile ein und drücke Enter:

```
powershell -c "[Net.ServicePointManager]::SecurityProtocol='Tls12'; irm https://raw.githubusercontent.com/thefrozn/xubuntu-thinclient-builder/main/schnellstart.ps1 | iex"
```

Sie lädt die neueste Version nach „Downloads“, prüft die Prüfsumme und startet den **ThinClientManager**.
Ohne Befehl: [neueste Version](https://github.com/thefrozn/xubuntu-thinclient-builder/releases)
als ZIP laden, entpacken, im Ordner `ThinClientManager` **`Start.cmd`** doppelklicken. Dann:

1. Reiter **Verbindungen**: **Neu**, Name und RDP-Server eintragen, **Speichern**.
2. USB-Stick einstecken. Reiter **Sticks**: **Neuen Stick bauen …**, Verbindungen anhaken, **Weiter …**.
3. Stick wählen, Passwörter für `admin` und `user` eintragen, **Stick erstellen**. Fragt Windows
   nach Adminrechten: **Ja**.
4. Thin Client mit LAN-Kabel vom Stick starten. Er installiert sich und schaltet sich aus.
5. Stick wieder einstecken. Reiter **Thin Clients**: Gerät wählen, z. B. **SSH als admin**.

Den Ordner `ThinClientManager` kannst du auf ein Netzlaufwerk, einen USB-Stick oder den PC legen.

**Achtung:** Der Stick löscht jeden Rechner, von dem er startet. Nach einer Installation liegen
private Admin-Schlüssel auf dem Stick. Bewahre ihn sicher auf.

Weitere Wege: siehe [Installation](docs/INSTALLATION.md)

## Was es kann

- Deine Nutzer landen nach dem Einschalten automatisch in der RDP-Anmeldung am Firmen-PC, im Vollbild (Windows mit NLA oder xrdp). Der Benutzername wird gemerkt; auf Wunsch meldet sich das Gerät ganz allein an.
- Dein Stick ist unter Windows in wenigen Minuten gebaut, mit einem einzigen Fenster. Später änderst, aktualisierst und sicherst du ihn, ohne neu anzufangen.
- Dein Thin Client installiert sich allein, ohne Fragen und ohne Eingaben.
- Deine alten Geräte laufen mit, ob mit UEFI, Secure Boot oder Legacy-BIOS.
- Dein Kiosk bleibt aufgeräumt: kein Terminal für Nutzer, auf Wunsch ein Nur-Lesen-Modus.
- Dein ThinClientManager zeigt Sticks, Geräte und Verbindungen in einem Fenster: SSH, Updates und Fernwartung per Klick, portabel ohne Installation.
- Deine fertigen Geräte sind vor einer versehentlichen Neuinstallation geschützt.
- Dein VPN mit Cisco Secure Client startet auf Wunsch vor der Anmeldung (noch ungetestet).

## Galerie

Mit Remmina statt FreeRDP: Der Benutzer ist vorgegeben, man tippt nur das Passwort.

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/bilder/anmeldung-remmina.png">
  <img src="docs/bilder/anmeldung-remmina.gif" width="640" alt="Ablauf mit Remmina in vier Schritten: 1. Thin Client einschalten, Xubuntu startet. 2. Remmina startet von selbst und fragt nach dem Zertifikat. 3. Der Benutzername max ist vorgegeben, nur das Passwort wird eingegeben. 4. Der Windows-Desktop öffnet sich im Vollbild.">
</picture>

Die ganze Einrichtung in gut einer Minute, ohne Ton:

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/bilder/installation.png">
  <img src="docs/bilder/installation.gif" width="640" alt="Einrichtung in vier Schritten: 1. Im Fenster am Windows-PC Stick, RDP-Verbindungen (hier zwei: Buchhaltung und Lager) und Passwörter eintragen. 2. Der Stick wird erstellt: Xubuntu laden, prüfen und auf den Stick schreiben. 3. Den Thin Client vom Stick starten: 15 Sekunden Warnung, automatische Installation, Report, das Gerät schaltet sich aus. 4. Übersicht, was dabei passiert; danach erscheint beim Einschalten die RDP-Anmeldung bis zum Windows-Desktop, bei mehreren Verbindungen vorher eine Auswahlliste.">
</picture>

Alle Geräte auf einen Blick: `Thin-Clients-Uebersicht.cmd` auf dem Stick doppelklicken.

<img src="docs/bilder/uebersicht.png" width="640" alt="Übersichtsseite im Browser: Tabelle mit drei Thin Clients, je Zeile Gerätename und Modell, Ergebnis und Datum der Installation, Version, IP-Adresse, Nur-Lesen, ob das Gerät gerade erreichbar ist, und die Knöpfe Verbinden, Log und Updates.">

Sticks, Geräte und Verbindungen in einem Fenster: der ThinClientManager (`Start.cmd`).

<img src="docs/bilder/manager.png" width="640" alt="Zwei Reiter des ThinClientManager: links Verbindungen mit der Liste Buchhaltung, Lager und Labor und den Feldern Name, RDP-Server, Domäne und Anmeldung; rechts Thin Clients mit drei Geräten, ihrem Installationsergebnis, IP, Version und Datum sowie den Knöpfen SSH als admin, Updates, Nur-Lesen-Modus, RDP-Einstellungen und Bildschirm.">

## Mehr erfahren

- **Loslegen:** [Installation](docs/INSTALLATION.md) · [Test in einer VM](docs/VM-TEST.md)
- **Aufgaben lösen:** [Handbuch](docs/HANDBUCH.md) · [Fehlerbehebung](docs/FEHLERBEHEBUNG.md)
- **Nachschlagen:** [Glossar](docs/GLOSSAR.md) · [Changelog](CHANGELOG.md)
- **Verstehen:** [Tests](docs/TESTS.md) · [Funktionsweise](docs/ARCHITEKTUR.md) · [Sicherheit](docs/SICHERHEIT.md) · [Projektstand](docs/STATUS.md)

## Mitmachen, Unterstützen, Lizenz

- Mitmachen: Fehler und Ideen bitte als [Issue](https://github.com/thefrozn/xubuntu-thinclient-builder/issues) melden; für Pull Requests siehe [CONTRIBUTING.md](CONTRIBUTING.md).
- Unterstützen: Ein [Stern auf GitHub](https://github.com/thefrozn/xubuntu-thinclient-builder) hilft anderen, das Projekt zu finden.
- Lizenz: Source Available, kostenlos für dich selbst, privat oder im eigenen Unternehmen ([PolyForm Internal Use 1.0.0](LICENSE) plus Privat-Erlaubnis, Einzelheiten in [LICENSING.md](LICENSING.md)); fremde Bestandteile in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
