# Projektstatus / Übergabe

> **Für die nächste Sitzung:** Zuerst diese Datei lesen. Danach `ANFORDERUNGEN.md` (Auftrag),
> `RECHERCHE.md` (geprüfte Fakten und offene Punkte) und `ARCHITEKTUR.md` (Entscheidungen).
> Nach jedem Arbeitsschritt diese Datei aktualisieren.

Letzte Aktualisierung: 2026-12-04

## Umgebung (Rechner des Auftraggebers)
- Windows 11 Pro, PowerShell 7.7 (das Skript muss trotzdem unter 5.1 laufen), Git 2.56.
- GitHub CLI: `C:\Program Files\GitHub CLI\gh.exe`, angemeldet als **thefrozn**.
  Git-Identität: `thefrozn` (E-Mail: GitHub-noreply-Adresse).
- **Kein** Hyper-V aktiv, **kein** WSL, die Claude-Sitzung läuft **ohne** Adminrechte.
  Einen VM-Test muss der Auftraggeber freigeben: Hyper-V aktivieren (Neustart) und das Skript als
  Admin ausführen.
- ISO-Cache: `%LOCALAPPDATA%\xubuntu-thinclient-builder\cache\`

## Fortschritt
- [x] Recherche Xubuntu 26.04.1 / Autoinstall (→ RECHERCHE.md)
- [x] Architektur festgelegt (→ ARCHITEKTUR.md)
- [x] `src/autoinstall/autoinstall.yaml` (Vorlage)
- [x] `src/grub/grub.cfg` (Vorlage, inkl. Schutz vor Endlos-Neuinstallation)
- [x] `src/payload/scripts/common.sh`, `early.sh`, `late.sh`, `error.sh`, `install-cisco.sh` (`bash -n` OK)
- [x] `src/payload/kiosk/*` (kiosk.sh, displays.sh, Firmen-PC.desktop) + `src/payload/xfconf/*.xml`
- [x] `tests/test-hostname.sh`: CPU-/Plattengrößen-Logik, alle Tests grün.
      Ein Fehler wurde dabei behoben: Der erste Treffer innerhalb von 8 % gewann, jetzt gewinnt der nächstliegende.
- [x] `Build-ThinClientStick.ps1` (GUI, Download/Cache/SHA256, Partitionierung, Kopieren, Hash, `-VhdxPath`-Testmodus, `-NoGui`)
- [x] SHA-512-crypt: alle 5 offiziellen Drepper-Testvektoren OK, in PS 5.1 **und** PS 7 (`-SelfTest`)
- [x] Parser PS 5.1 + 7: 0 Fehler. `bash -n`: OK. `tests/Test-BuildFunctions.ps1 -Online`: alle Tests grün.
      YAML-Parser-Test übersprungen, weil hier kein Python vorhanden ist.
- [x] README.md (deutsch), `.gitattributes`, `.gitignore`
- [x] GitHub-Repo https://github.com/thefrozn/xubuntu-thinclient-builder (öffentlich) angelegt und gepusht
- [ ] **Echter Stick-Build** (braucht Admin und einen USB-Stick). Ungetestet sind: Partitionierung,
      robocopy, ESP-Markierung per diskpart.
- [ ] **VM-Test** (Hyper-V Gen2, Secure Boot „Microsoft UEFI CA“) → Anleitung in README Abschnitt 5
- [ ] Offene Punkte aus RECHERCHE.md im VM-Test abhaken
- [ ] Optional: LICENSE (Auftraggeber fragen, z. B. MIT)

## Nächster Schritt
Der Code ist auf GitHub. Danach braucht der Auftraggeber Hyper-V (Admin + Neustart), dann folgt der VM-Test
nach README Abschnitt 5. Beim Test besonders auf die offenen Punkte in RECHERCHE.md achten.

## Unabhängiges Code-Review (2026-12-04): umgesetzt
- **late.sh:** Fehlt der identity-Benutzer im Zielsystem (älteres Subiquity-Verhalten), wird `admin`
  direkt mit `TC_ADMIN_HASH` angelegt. cloud-init im Ziel wird deaktiviert
  (`/etc/cloud/cloud-init.disabled`), damit `tcsetup` nicht erneut angelegt wird.
  **Im VM-Test prüfen:** Existiert `tcsetup` zum Zeitpunkt der late-commands?
- Die Skripte laufen jetzt aus `/run/tc/scripts` (RAM-Kopie), sonst hält bash den Stick offen
  und `umount` scheitert. Ausgehängt werden alle Einhängepunkte des Geräts (falls die Live-Sitzung
  ihn automatisch eingehängt hat).
- PowerShell: TLS 1.2 für PS 5.1; relative Pfade werden **vor** der Rechteanhebung absolut gemacht;
  `-NoExit` bei `-NoGui`; Prüfung auf fehlenden Laufwerksbuchstaben; HTTP 416 bei `.part`;
  ein bereits eingebundenes ISO wird nicht ausgehängt; Standardwerte für das `-NoGui`-JSON.
- Cisco `.deb`: Es wird nur noch `cisco-secure-client-vpn`/`-core` installiert, nicht alle Module.
- NVMe-Multipath: Versteckte Einträge (`nvme0c0n1`) werden ignoriert.
- `xargs` zum Trimmen ersetzt (scheiterte an Anführungszeichen in DMI-Strings).
- Report-Anzeige: Die Schriftgröße passt sich an, damit alles auf den Bildschirm passt. Der Report
  wird einmal gezeichnet, danach ändert sich nur die Countdown-Zeile.
- `connect.cmd`: `UserKnownHostsFile` korrekt gequotet (Pfade mit Leerzeichen).

## Beim Testen gefundene und behobene Fehler
- `nominal_gb`: 128 GB wurde zu 120. Jetzt gewinnt die nächstliegende Handelsgröße.
- `autoinstall.yaml`: Der Kommentar enthielt „@@“, und die Platzhalterprüfung hätte jeden Build abgebrochen.
- Cache-ISO: Die SHA256-Prüfung dauerte unter PS 5.1 rund 6 Minuten. Jetzt gibt es einen
  Schnellpfad über eine `.sha256`-Datei mit Größe und Zeitstempel.
- `install-cisco.sh`: `yes | vpn_install.sh` unter `pipefail` hätte durch SIGPIPE einen
  falschen Fehler gemeldet.

## Notizen
- ISO 26.04.1 liegt im Cache, SHA256 geprüft (`0CD5160F…E43D`).
- `Mount-DiskImage` funktioniert auch **ohne** Adminrechte.
- **Größte Datei:** `casper/minimal.standard.squashfs` mit 1984 MB. Es gibt **keine** Datei > 4 GB,
  FAT32 ist also unproblematisch. Die Prüfung bleibt trotzdem im Skript, falls künftige ISOs größer werden.
- `casper/install-sources.yaml` enthält die IDs `xubuntu-desktop-minimal` (default: false) und
  **`xubuntu-desktop`** (default: true). Kernel-Default: `linux-generic`.
- Original `boot/grub/grub.cfg`: `linux /casper/vmlinuz --- quiet splash`.
  Es gibt außerdem „safe graphics“ (`nomodeset`), „Boot from next volume“ (`exit 1`) und `fwsetup`.
- `md5sum.txt` im ISO enthält auch `boot/grub/grub.cfg`. Das Build-Skript trägt dort die neue
  MD5-Summe ein, damit die Casper-Integritätsprüfung nicht anschlägt.
