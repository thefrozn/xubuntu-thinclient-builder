# Lizenzen und fremde Bestandteile

## Dieses Projekt

Copyright (c) 2026 thefrozn. Lizenziert unter der [Elastic License 2.0](LICENSE) (ELv2).

- **Erlaubt:** kostenlos nutzen (auch in Firmen), kopieren, ändern und weitergeben. Der Lizenztext
  muss dabei bleiben, Änderungen müssen gekennzeichnet sein.
- **Nicht erlaubt:** die Software Dritten als gehosteten oder verwalteten Dienst (z. B. Online-Dienst)
  anbieten.

Verbindlich ist nur der englische Text in [LICENSE](LICENSE).

## Fremde Bestandteile

Das Repository enthält keine fremden Dateien. Das Skript lädt oder installiert beim Bau des Sticks
bzw. bei der Installation:

| Bestandteil | Quelle | Lizenz | Wo |
|---|---|---|---|
| Xubuntu 26.04 LTS (ISO) | cdimage.ubuntu.com (Xubuntu-Projekt) | überwiegend freie Lizenzen (GPL, LGPL, MIT u. a.), je Paket in `/usr/share/doc/*/copyright` | Stick, Thin Client |
| GNU GRUB 2.12 für Windows | ftp.gnu.org | GPL-3.0-or-later | Stick (`tcbios\`, unverändert, mit Lizenztext und Quellcode-Hinweis) |
| FreeRDP | Ubuntu-Paketquellen | Apache-2.0 | Thin Client |
| Remmina | Ubuntu-Paketquellen | GPL-2.0-or-later | Thin Client |
| zenity | Ubuntu-Paketquellen | LGPL-2.1-or-later | Thin Client |
| Cisco Secure Client (optional) | stellt der Nutzer bereit (von Cisco) | proprietär, Cisco-Lizenz | Thin Client; wird nie ins Repository eingecheckt |

## Bilder in der Doku

`docs/bilder/` enthält Bildschirmfotos aus der Testumgebung, selbst aufgenommen. Die Namen darin
(„Firmen-PC“, `firmen-pc.local`, „Max Muster“) sind Platzhalter.

- **Xubuntu-Hintergrundbild** (sichtbar hinter dem Anmeldedialog): aus dem Paket `xubuntu-wallpapers`
  (Quellpaket `xubuntu-artwork` 26.04.1), Lizenz CC BY-SA 3.0, © 2006–2008 Jozsef Mak,
  2009–2024 Pasi Lallinaho, 2010–2011 Simon Steinbeiß. Die Bildschirmfotos stehen deshalb
  ebenfalls unter CC BY-SA 3.0 (<https://creativecommons.org/licenses/by-sa/3.0/>).
- **Windows-Oberfläche** (Anmeldebildschirm, Taskleiste): Microsoft Corporation, gezeigt nur zur
  Darstellung der Verbindung; einfarbiger Hintergrund ohne Microsoft-Hintergrundbild.

## Marken

Xubuntu und Ubuntu sind Marken von Canonical Ltd. Cisco und Cisco Secure Client sind Marken von
Cisco Systems, Inc. Windows ist eine Marke der Microsoft Corporation. Dieses Projekt ist mit keinem
dieser Unternehmen verbunden.
