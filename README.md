<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/bilder/logo-dunkel.svg">
  <img src="docs/bilder/logo-hell.svg" width="96" alt="Logo: ein USB-Stick, ein gepunkteter Weg und ein Bildschirm">
</picture>

# xubuntu-thinclient-builder

Ein USB-Stick macht alte PCs vollautomatisch zu RDP-Arbeitsplätzen für den Firmen-PC.

[![Release](https://img.shields.io/github/v/release/thefrozn/xubuntu-thinclient-builder?include_prereleases&label=Release)](https://github.com/thefrozn/xubuntu-thinclient-builder/releases)
[![Tests](https://github.com/thefrozn/xubuntu-thinclient-builder/actions/workflows/tests.yml/badge.svg)](https://github.com/thefrozn/xubuntu-thinclient-builder/actions/workflows/tests.yml)
[![Lizenz: PolyForm Internal Use](https://img.shields.io/badge/Lizenz-PolyForm%20Internal%20Use-blue)](LICENSING.md)

[Installieren](docs/INSTALLATION.md) · [Doku](docs/README.md) · [English](README.en.md)

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/bilder/hauptbild-v0.7.0.jpg">
  <img src="docs/bilder/hauptbild-v0.7.0.webp" width="960" alt="Ein Thin-Client-Arbeitsplatz: Monitor, daneben das kleine Thin-Client-Gerät. Auf dem Monitor läuft der Ablauf: Xubuntu startet, die Anmeldung am Firmen-PC läuft ohne Eingabe („Willkommen, Max Muster“), dann erscheint der Windows-Desktop im Vollbild.">
</picture>

Neu in v0.7.0: Mehrere Mitarbeiter gleichen Inventar, Verbindungen und Tresor über einen zentralen Ordner ab, Konflikte werden angezeigt statt überschrieben. [Changelog](CHANGELOG.md)

## Ausprobieren

Öffne die Eingabeaufforderung (`cmd`), füge diese Zeile ein und drücke Enter. Sie lädt die neueste Version,
prüft die Prüfsumme und startet den **ThinClientManager**:

```
powershell -c "[Net.ServicePointManager]::SecurityProtocol='Tls12'; irm https://raw.githubusercontent.com/thefrozn/xubuntu-thinclient-builder/main/schnellstart.ps1 | iex"
```

**Achtung:** Der Stick löscht Rechner, von denen er startet. Nach einer Installation liegen private
Admin-Schlüssel auf dem Stick. Bewahre ihn sicher auf.

Weitere Wege: siehe [Installation](docs/INSTALLATION.md)

## Was es kann

- Nach dem Einschalten öffnet sich direkt die RDP-Anmeldung am Firmen-PC im Vollbild; auf Wunsch meldet sich das Gerät allein an.
- Den Stick baust du unter Windows in wenigen Minuten in einem Fenster; später änderst, aktualisierst und sicherst du ihn.
- Der Thin Client installiert sich allein, auch auf alten Geräten mit UEFI, Secure Boot oder Legacy-BIOS.
- Bevor der Stick einen Rechner mit Daten löscht, fragt er einen Code ab.
- Der Kiosk bleibt aufgeräumt: kein Terminal für Nutzer, auf Wunsch Nur-Lesen-Modus.
- Der ThinClientManager zeigt Sticks, Geräte und Verbindungen in einem portablen Fenster: SSH, Updates und Fernwartung per Klick.
- SSH-Schlüssel und Passwörter liegen in einem verschlüsselten Tresor statt auf dem Stick; ein Team teilt ihn über ein Netzlaufwerk.
- Cisco Secure Client startet auf Wunsch vor der Anmeldung (noch ungetestet).

## Galerie

<table>
<tr>
<td width="50%"><picture><source media="(prefers-reduced-motion: reduce)" srcset="docs/bilder/anmeldung-remmina.png"><img src="docs/bilder/anmeldung-remmina.webp" alt="Mit Remmina statt FreeRDP: Thin Client einschalten, Remmina fragt nach dem Zertifikat, der Benutzername max ist vorgegeben, nur das Passwort wird eingegeben, dann öffnet sich der Windows-Desktop im Vollbild."></picture><br>Mit Remmina: nur das Passwort eintippen.</td>
<td width="50%"><a href="docs/INSTALLATION.md"><img src="docs/bilder/installation.png" alt="Die Einrichtung in vier Schritten: Fenster am Windows-PC, Stick wird erstellt, Thin Client installiert sich vom Stick, danach erscheint beim Einschalten die RDP-Anmeldung."></a><br>Die ganze Einrichtung (Animation in der Installation).</td>
</tr>
<tr>
<td><img src="docs/bilder/galerie-auswahlliste.png" alt="Bildschirm des Thin Client nach dem Einschalten: Fenster „Verbindung wählen“ mit der Frage „Mit welchem PC verbinden?“ und zwei RDP-Verbindungen."><br>Mehrere Verbindungen: Auswahl beim Start.</td>
<td><img src="docs/bilder/galerie-manager.png" alt="Zwei Reiter des ThinClientManager: links Verbindungen mit der Liste Buchhaltung, Lager und Labor; rechts Thin Clients mit drei Geräten und den Knöpfen SSH als admin, Updates, Nur-Lesen-Modus, RDP-Einstellungen und Bildschirm."><br>Verwalten im ThinClientManager (`Start.cmd`).</td>
</tr>
</table>

## Mehr erfahren

- **Loslegen:** [Installation](docs/INSTALLATION.md) · [Test in einer VM](docs/VM-TEST.md)
- **Aufgaben lösen:** [Handbuch](docs/HANDBUCH.md) · [Fehlerbehebung](docs/FEHLERBEHEBUNG.md)
- **Nachschlagen:** [Glossar](docs/GLOSSAR.md) · [Changelog](CHANGELOG.md)
- **Verstehen:** [Tests](docs/TESTS.md) · [Funktionsweise](docs/ARCHITEKTUR.md) · [Sicherheit](docs/SICHERHEIT.md) · [Projektstand](docs/STATUS.md)

## Mitmachen, Unterstützen, Lizenz

- Mitmachen: Fehler und Ideen bitte als [Issue](https://github.com/thefrozn/xubuntu-thinclient-builder/issues) melden; für Pull Requests siehe [CONTRIBUTING.md](CONTRIBUTING.md).
- Unterstützen: Ein [Stern auf GitHub](https://github.com/thefrozn/xubuntu-thinclient-builder) hilft anderen, das Projekt zu finden.
- Lizenz: Source Available, kostenlos für dich selbst, privat oder im eigenen Unternehmen ([PolyForm Internal Use 1.0.0](LICENSE) plus Privat-Erlaubnis, Einzelheiten in [LICENSING.md](LICENSING.md)); fremde Bestandteile in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
