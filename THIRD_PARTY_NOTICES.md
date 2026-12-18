# Fremde Bestandteile / Third-party notices

xubuntu-thinclient-builder selbst steht ab v0.3.6 unter der PolyForm Internal Use License 1.0.0 mit zusätzlicher
Erlaubnis für private Nutzung (siehe [LICENSING.md](LICENSING.md)); Versionen bis v0.3.5 bleiben unter der
Elastic License 2.0. Die folgenden Bestandteile stammen von Dritten und stehen unter ihren eigenen Lizenzen; deren
Copyright- und Lizenzhinweise bleiben unverändert erhalten.

xubuntu-thinclient-builder itself is licensed from v0.3.6 under the PolyForm Internal Use License 1.0.0 with an
additional permission for personal use (see [LICENSING.md](LICENSING.md)); versions up to v0.3.5 stay under the
Elastic License 2.0. The following components come from third parties and are licensed under their own terms;
their copyright and license notices are kept unchanged.

## Im Repository enthalten / Included in this repository

Das Repository enthält keinen fremden Code. Enthalten sind nur Bildschirmfotos, auf denen fremde Werke zu sehen
sind. / The repository contains no third-party code, only screenshots that show third-party works.

| Bestandteil / Component | Version | Urheber / Copyright | Lizenz / License | Ort im Repo / Location |
|---|---|---|---|---|
| Xubuntu-Hintergrundbild / Xubuntu wallpaper (Paket `xubuntu-wallpapers`, Quellpaket `xubuntu-artwork`), sichtbar in den Bildschirmfotos / visible in the screenshots | 26.04.1 | © 2006–2008 Jozsef Mak, 2009–2024 Pasi Lallinaho, 2010–2011 Simon Steinbeiß | CC BY-SA 3.0 (<https://creativecommons.org/licenses/by-sa/3.0/>) | `docs/bilder/` |
| Foto „An NComputing L300 thin client“ im Hauptbild / photo in the main image (Marken-Logos überdeckt / brand logos covered) | – | Raysonho @ Open Grid Scheduler / Grid Engine | CC0 1.0 (<https://creativecommons.org/publicdomain/zero/1.0/>) | `docs/bilder/hauptbild-v0.6.0.webp` und `.jpg`, Details in `docs/bilder/LIZENZEN.md` |

Die Bildschirmfotos in `docs/bilder/` sind selbst aufgenommen und stehen wegen des Hintergrundbilds unter
CC BY-SA 3.0, nicht unter der Projektlizenz. Die Namen darin („Firmen-PC“, `firmen-pc.local`, „Max Muster“) sind
Platzhalter. Die Windows-Oberfläche (Anmeldebildschirm, Taskleiste) gehört der Microsoft Corporation und ist nur zur
Darstellung der Verbindung zu sehen, mit einfarbigem Hintergrund ohne Microsoft-Hintergrundbild.

The screenshots in `docs/bilder/` were taken by the author and, because of the wallpaper, are licensed under
CC BY-SA 3.0, not under the project license. The Windows user interface belongs to Microsoft Corporation and is
shown only to illustrate the connection.

## Nur heruntergeladen, nicht enthalten / Downloaded at build or install time, not included

Alles hier wird erst zur Laufzeit von der genannten offiziellen Quelle geladen, geprüft (Windows-Werkzeuge gegen
eine fest hinterlegte SHA-256-Prüfsumme, Xubuntu gegen die `SHA256SUMS` von Ubuntu, Pakete über apt) und als
eigenständiges Programm aufgerufen. Der ThinClientManager (ab v0.5.0) legt die Windows-Werkzeuge in seinen Ordner
`tools\`. Diese Datei ist die Liste der fremden Werkzeuge („THIRD-PARTY“).
/ Everything here is downloaded at runtime from the official source, verified (Windows tools against a fixed
SHA-256, Xubuntu against Ubuntu's `SHA256SUMS`, packages via apt) and run as a separate program. The
ThinClientManager (v0.5.0+) stores Windows tools in its `tools\` folder.

| Bestandteil / Component | Quelle / Source | Lizenz / License | Wo / Where |
|---|---|---|---|
| Xubuntu 26.04 LTS (ISO) | cdimage.ubuntu.com (Xubuntu-Projekt) | überwiegend freie Lizenzen (GPL, LGPL, MIT u. a.), je Paket in `/usr/share/doc/*/copyright` / mostly free licenses, per package | Stick, Thin Client |
| GNU GRUB 2.12 für Windows | ftp.gnu.org | GPL-3.0-or-later | Stick (`tcbios\`, unverändert, mit Lizenztext und Quellcode-Hinweis / unchanged, with license text and source notice) |
| FreeRDP | Ubuntu-Paketquellen / Ubuntu archive | Apache-2.0 | Thin Client |
| Remmina | Ubuntu-Paketquellen / Ubuntu archive | GPL-2.0-or-later | Thin Client |
| zenity | Ubuntu-Paketquellen / Ubuntu archive | LGPL-2.1-or-later | Thin Client |
| TigerVNC-Server (`tigervnc-scraping-server`) | Ubuntu-Paketquellen / Ubuntu archive | GPL-2.0-or-later | Thin Client (Fernwartung / remote support) |
| TigerVNC-Viewer 1.16.2 (`vncviewer64-1.16.2.exe`) | sourceforge.net/projects/tigervnc (TigerVNC-Projekt), SHA-256 fest hinterlegt / pinned | GPL-2.0-or-later | Windows, erst beim ersten Klick auf **Bildschirm** in `%LOCALAPPDATA%\xubuntu-thinclient-builder\cache` geladen, unverändert / downloaded on first use, unchanged |
| KeePassXC 2.8.0 (`KeePassXC-2.8.0-x64.zip`, darin `keepassxc-cli.exe`) | github.com/keepassxreboot/keepassxc (Release 2.8.0), SHA-256 fest hinterlegt / pinned | GPL-2.0 oder / or GPL-3.0 (Bestandteile teils andere freie Lizenzen, siehe Paket) | Windows, ThinClientManager ab v0.6.0: beim ersten Öffnen des Tresors nach `tools\` geladen, als eigenes Programm aufgerufen, unverändert / downloaded on first vault use, run as a separate program, unchanged |
| Microsoft Visual C++ Redistributable (DLLs aus dem KeePassXC beiliegenden `vc_redist.x64.exe`) | im KeePassXC-Paket (gleiche Prüfsumme) / inside the KeePassXC package | Microsoft-Softwarelizenzbedingungen für Visual C++ Redistributable / Microsoft license terms | Windows: nur die von Microsoft signierten DLLs werden entpackt (nicht installiert) und neben `keepassxc-cli.exe` gelegt, unverändert / extracted (not installed), Microsoft-signed only, unchanged |
| Win32-OpenSSH 10.4.0.0p1 (`OpenSSH-Win64.zip`) | github.com/PowerShell/Win32-OpenSSH, SHA-256 fest hinterlegt / pinned | BSD-artige OpenSSH-Lizenz / OpenSSH license (BSD-style) | Windows, nur wenn `ssh.exe` in Windows fehlt: nach `tools\` geladen, unverändert / only if Windows has no ssh.exe, unchanged |
| Cisco Secure Client (optional) | stellt der Nutzer bereit / provided by the user (Cisco) | proprietär, Cisco-Lizenz / proprietary | Thin Client; nie im Repository / never in the repository |

## Marken / Trademarks

Xubuntu und Ubuntu sind Marken von Canonical Ltd. Cisco und Cisco Secure Client sind Marken von Cisco Systems, Inc.
Windows ist eine Marke der Microsoft Corporation. Dieses Projekt ist mit keinem dieser Unternehmen verbunden.

Xubuntu and Ubuntu are trademarks of Canonical Ltd. Cisco and Cisco Secure Client are trademarks of Cisco Systems,
Inc. Windows is a trademark of Microsoft Corporation. This project is not affiliated with any of these companies.
