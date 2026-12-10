# xubuntu-thinclient-builder

Ein USB-Stick macht alte PCs vollautomatisch zu RDP-Arbeitsplätzen für den Firmen-PC.

[![Release](https://img.shields.io/github/v/release/thefrozn/xubuntu-thinclient-builder?include_prereleases&label=Release)](https://github.com/thefrozn/xubuntu-thinclient-builder/releases)
[![Lizenz: ELv2](https://img.shields.io/badge/Lizenz-ELv2-blue)](LICENSE)

[Installieren](docs/INSTALLATION.md) · [Doku](docs/README.md) · [Hilfe bei Problemen](docs/FEHLERBEHEBUNG.md) · [Changelog](CHANGELOG.md)

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/bilder/anmeldung.png">
  <img src="docs/bilder/anmeldung.gif" width="960" alt="Thin Client nach dem Einschalten: Der Anmeldedialog „Firmen-PC“ erscheint von selbst, Benutzername und Passwort werden eingegeben, nach Enter öffnet sich der Windows-Desktop im Vollbild.">
</picture>

Neu in v0.2.0: Der Stick startet jetzt auch auf alten PCs ohne UEFI. [Changelog](CHANGELOG.md)

## Ausprobieren

Du brauchst einen Windows-PC mit Adminrechten, einen USB-Stick ab 8 GB und einen Thin Client mit
LAN-Kabel. Lade die [neueste Version](https://github.com/thefrozn/xubuntu-thinclient-builder/releases/latest)
als ZIP herunter, entpacke sie und starte im entpackten Ordner:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Build-ThinClientStick.ps1
```

**Achtung:** Der Stick löscht jeden Rechner, von dem er startet. Nach einer Installation liegen
private Admin-Schlüssel auf dem Stick. Bewahre ihn sicher auf.

Weitere Wege: siehe [Installation](docs/INSTALLATION.md)

## Was es kann

- Deine Nutzer landen nach dem Einschalten automatisch in der RDP-Anmeldung am Firmen-PC, im Vollbild (Windows mit NLA oder xrdp).
- Dein Stick ist unter Windows in wenigen Minuten gebaut, mit einem einzigen Fenster.
- Dein Thin Client installiert sich allein, ohne Fragen und ohne Eingaben.
- Deine alten Geräte laufen mit, ob mit UEFI, Secure Boot oder Legacy-BIOS.
- Dein Kiosk bleibt aufgeräumt: kein Terminal für Nutzer, auf Wunsch ein Nur-Lesen-Modus.
- Dein Stick sammelt für jedes Gerät einen Report und einen SSH-Zugang per Doppelklick.
- Deine fertigen Geräte sind vor einer versehentlichen Neuinstallation geschützt.
- Dein VPN mit Cisco Secure Client startet auf Wunsch vor der Anmeldung (noch ungetestet).

## Mehr erfahren

- **Loslegen:** [Installation](docs/INSTALLATION.md) · [Test in einer VM](docs/VM-TEST.md)
- **Aufgaben lösen:** [Handbuch](docs/HANDBUCH.md) · [Fehlerbehebung](docs/FEHLERBEHEBUNG.md)
- **Nachschlagen:** [Glossar](docs/GLOSSAR.md) · [Changelog](CHANGELOG.md)
- **Verstehen:** [Tests](docs/TESTS.md) · [Funktionsweise](docs/ARCHITEKTUR.md) · [Sicherheit](docs/SICHERHEIT.md) · [Projektstand](docs/STATUS.md)

## Mitmachen, Unterstützen, Lizenz

- Mitmachen: Fehler und Ideen bitte als [Issue](https://github.com/thefrozn/xubuntu-thinclient-builder/issues) melden.
- Unterstützen: Ein [Stern auf GitHub](https://github.com/thefrozn/xubuntu-thinclient-builder) hilft anderen, das Projekt zu finden.
- Lizenz: [Elastic License 2.0](LICENSE), fremde Bestandteile in [LIZENZEN.md](LIZENZEN.md).
