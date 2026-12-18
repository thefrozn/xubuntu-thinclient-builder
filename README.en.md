<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/bilder/logo-dunkel.svg">
  <img src="docs/bilder/logo-hell.svg" width="96" alt="Logo: a USB stick, a dotted path and a screen">
</picture>

# xubuntu-thinclient-builder

One USB stick turns old PCs into RDP workstations for your office PC.

[![Release](https://img.shields.io/github/v/release/thefrozn/xubuntu-thinclient-builder?include_prereleases&label=Release)](https://github.com/thefrozn/xubuntu-thinclient-builder/releases)
[![Tests](https://github.com/thefrozn/xubuntu-thinclient-builder/actions/workflows/tests.yml/badge.svg)](https://github.com/thefrozn/xubuntu-thinclient-builder/actions/workflows/tests.yml)
[![License: PolyForm Internal Use](https://img.shields.io/badge/License-PolyForm%20Internal%20Use-blue)](LICENSING.md)

[Install](docs/en/INSTALLATION.md) · [Docs](docs/en/README.md) · [Deutsch](README.md)

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/bilder/hauptbild-v0.7.0.jpg">
  <img src="docs/bilder/hauptbild-v0.7.0.webp" width="960" alt="A thin client workstation: a monitor with the small thin client device next to it. The monitor shows the flow: Xubuntu starts, the logon to the office PC runs without input ("Willkommen, Max Muster", welcome), then the Windows desktop appears full screen.">
</picture>

New in v0.7.0: several staff members sync inventory, connections and vault through a central folder; conflicts are shown instead of overwritten. [Changelog](CHANGELOG.md)

## Try it

Open the Command Prompt (`cmd`), paste this line and press Enter. It downloads the newest version, verifies the
checksum and starts the **ThinClientManager**:

```
powershell -c "[Net.ServicePointManager]::SecurityProtocol='Tls12'; irm https://raw.githubusercontent.com/thefrozn/xubuntu-thinclient-builder/main/schnellstart.ps1 | iex"
```

**Warning:** the stick wipes computers that boot from it. After an installation, private admin keys are on
the stick. Keep it safe.

Other ways: see [Installation](docs/en/INSTALLATION.md)

## What it does

- After power-on, the RDP logon to the office PC opens full screen right away; optionally the device logs on by itself.
- You build the stick on Windows in a few minutes in one window; later you change, update and back it up.
- The thin client installs itself, also on old devices with UEFI, Secure Boot or legacy BIOS.
- Before the stick wipes a computer that holds data, it asks for a code.
- The kiosk stays tidy: no terminal for users, optional read-only mode.
- The ThinClientManager shows sticks, devices and connections in one portable window: SSH, updates and remote support with one click.
- SSH keys and passwords are kept in an encrypted vault instead of on the stick; a team shares it through a network drive.
- Cisco Secure Client optionally starts before the logon (not tested yet).

## Gallery

<table>
<tr>
<td width="50%"><picture><source media="(prefers-reduced-motion: reduce)" srcset="docs/bilder/anmeldung-remmina.png"><img src="docs/bilder/anmeldung-remmina.webp" alt="With Remmina instead of FreeRDP: switch on the thin client, Remmina asks about the certificate, the user name max is preset, only the password is typed, then the Windows desktop opens full screen."></picture><br>With Remmina: just type the password.</td>
<td width="50%"><a href="docs/en/INSTALLATION.md"><img src="docs/bilder/installation.png" alt="The setup in four steps: window on the Windows PC, the stick is created, the thin client installs itself from the stick, afterwards the RDP logon appears at power-on."></a><br>The whole setup (animation in the installation guide).</td>
</tr>
<tr>
<td><img src="docs/bilder/galerie-auswahlliste.png" alt="Thin client screen after power-on: window „Verbindung wählen“ (choose connection) asking „Mit welchem PC verbinden?“ (which PC to connect to?) with two RDP connections."><br>Several connections: choose at start.</td>
<td><img src="docs/bilder/galerie-manager.png" alt="Two tabs of the ThinClientManager: on the left connections with the list Buchhaltung, Lager and Labor; on the right thin clients with three devices and the buttons SSH als admin, Updates, Nur-Lesen-Modus, RDP-Einstellungen and Bildschirm."><br>Managing in the ThinClientManager (`Start.cmd`).</td>
</tr>
</table>

## Learn more

- **Get started:** [Installation](docs/en/INSTALLATION.md) · [Test in a VM](docs/en/VM-TEST.md)
- **Solve tasks:** [Manual](docs/en/MANUAL.md) · [Troubleshooting](docs/en/TROUBLESHOOTING.md)
- **Look up:** [Glossary](docs/en/GLOSSARY.md) · [Changelog](CHANGELOG.md) (German)
- **Understand:** [Tests](docs/en/TESTS.md) · [How it works](docs/en/ARCHITECTURE.md) · [Security](docs/en/SECURITY.md) · [Project status](docs/STATUS.md) (German)

## Contributing, support, license

- Contributing: please report bugs and ideas as an [issue](https://github.com/thefrozn/xubuntu-thinclient-builder/issues); for pull requests see [CONTRIBUTING.md](CONTRIBUTING.md).
- Support: a [star on GitHub](https://github.com/thefrozn/xubuntu-thinclient-builder) helps others find the project.
- License: source available, free for yourself, privately or in your own company ([PolyForm Internal Use 1.0.0](LICENSE) plus a permission for personal use, details in [LICENSING.md](LICENSING.md)); third-party components in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
