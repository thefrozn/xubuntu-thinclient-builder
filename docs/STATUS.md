# Projektstatus / Übergabe

> **Für die nächste Sitzung:** Zuerst diese Datei lesen. Danach `ANFORDERUNGEN.md` (Auftrag),
> `RECHERCHE.md` (geprüfte Fakten und offene Punkte) und `ARCHITEKTUR.md` (Entscheidungen).
> Nach jedem Arbeitsschritt diese Datei aktualisieren.

Letzte Aktualisierung: 2026-12-09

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
- [x] **Nachkorrektur 2026-12-05** (Auftrag wörtlich in ANFORDERUNGEN.md, Nachtrag):
      Cisco optional (Checkbox, Standard aus) und Ausschalten statt Neustart (Report 10 min,
      Taste = sofort aus). Getestet: siehe Abschnitt „Nachkorrektur“ unten. Committet und gepusht
      als `c8243f2`.
- [x] **Nachkorrektur 2 (2026-12-05)** (wörtlich in ANFORDERUNGEN.md, Nachtrag 2): SSH-Kontrolle
      mit Abbruch, Stick-Prüfung vor dem Aushängen, `connect.cmd` mit eigenem Temp-Ordner,
      tcsetup-Timing. Siehe Abschnitt „Nachkorrektur 2“.
- [x] **Nachkorrektur 3 (2026-12-05)** (wörtlich in ANFORDERUNGEN.md, Nachtrag 3): Diagnose-Logs
      immer auf dem Stick (`logs/`), README komplett neu, Auslagerung nach
      `docs/FEHLERBEHEBUNG.md`, `docs/VM-TEST.md`, `docs/SICHERHEIT.md`. Siehe Abschnitt
      „Nachkorrektur 3“.
- [x] Nachkorrekturen 2 und 3 committet und gepusht (2026-12-05).
- [x] **Echter Stick-Build (2026-12-05)** auf der Proxmox-Testumgebung (virtueller 16-GB-USB-Stick,
      Wechselmedium, lokale Anleitung der Testumgebung). Drei Fehler gefunden und behoben:
      1. `Initialize-Disk -PartitionStyle GPT` scheitert bei Wechselmedien (Windows meldet sie leer als
         MBR statt RAW) → Partitionieren jetzt komplett per diskpart.
      2. Direkt nach `clean` lehnt diskpart `convert gpt` ab („Datenträger ist MBR-formiert“), wenn der
         Stick vorher GPT war → getrennte Läufe: leeren, neu einlesen, umwandeln (bis 4 Versuche).
      3. robocopy übernimmt das Schreibschutz-Attribut trotz `/A-:RSH` → `grub.cfg` nicht
         schreibbar → Attribut nach dem Kopieren entfernen.
      Danach Build ok (ca. 1 min mit ISO im Cache), Secure Boot bootet, Warnung mit Countdown erscheint.
- [x] **Funktionstest 1** (`cpu-limit fast`, 2026-12-05): Installation ok in ca. 16 min, kein
      Installer-Fenster sichtbar (läuft im Hintergrund), Report 10 min, Taste schaltet aus, Erststart
      bis Kiosk-Fenster ca. 25 s, status.txt ERFOLGREICH, Stick-Prüfung OK, logs/ 2,4 MB,
      Geheimnis-Prüfung OK. **Fehler:** Zeitzone UTC und Oberfläche Englisch (cloud-init abgeschaltet)
      → in `late.sh` behoben, Nachtest folgt. Kosmetik: Host-Key-Kommentar `root@xubuntu`,
      early.sh loggt in UTC. Kopie des Reports (ohne privaten Schlüssel): lokale Kopie beim Auftraggeber.
- [x] **Funktionstest 2** (v0.1.1, 2026-12-05): Sprache Deutsch („Persönlicher Ordner“, „Papierkorb“)
      und Uhrzeit korrekt (MEZ) – Korrektur bestätigt. Report, Stick-Prüfung OK, Taste schaltet aus.
      Bootzeit nach Neustart: Desktop nach ca. 48 s, Kiosk-Fenster nach ca. 60 s
      (`systemd-analyze`: Kernel 0,7 s + initrd 13 s + Userspace 19,9 s; Lauf 1: ca. 25 s – Ursache
      des Unterschieds offen, Host-CPU-Messung `cpu-status` meldete immer 0 %).
      **Neu gefunden:** Strg+Alt+T öffnet im Kiosk ein Terminal für `user` (ohne Adminrechte).
- Langsame Tests (`realistic`) entfallen auf Wunsch des Auftraggebers; nur noch Schnelltests.
- Testumgebung: eine geplante Aufgabe baut den Test-Stick ohne UAC
  (lokaler Testordner). Nach Projektende löschen: die geplante Aufgabe entfernen.
- [ ] Offene Punkte aus RECHERCHE.md im VM-Test abhaken
- [x] LICENSE: Elastic License 2.0 (Wunsch des Auftraggebers, 2026-12-06). v0.1.0 und v0.1.1 enthalten noch keine Lizenzdatei.
- [x] **Terminal-Sperre** (2026-12-09, wählbar, Standard an): `thinclient-terminal lock|unlock|status`. VM-Test (frische Installation mit Sperre + Nur-Lesen-Modus):
      Report „gesperrt“ und „EIN“; gesperrt wurden xfce4-terminal(.wrapper), xterm, uxterm, lxterm,
      koi8rxterm (`0750 root:sudo`). `admin` startet xterm, `user` bekommt „Keine Berechtigung“.
      Strg+Alt+T öffnet nur noch die Xfce-Auswahl „Bevorzugtes Terminal“, ohne Terminal in der Liste.
      Kein fehlgeschlagener Dienst, `is-system-running` = running (bestätigt die GRUB-Korrektur).
      Nicht geprüft: das Ausblenden im Anwendungsmenü (Menü ließ sich per Fernsteuerung nicht öffnen).
- [x] **Nur-Lesen-Modus** (2026-12-09, wählbar, Standard aus): Checkbox / `ReadOnlyMode`,
      `thinclient-readonly on|off|status` auf dem Gerät (→ ARCHITEKTUR.md). VM-Test ok: Installation mit
      Haken, Kiosk startet, Platte `ro`, Testdatei nach Neustart weg, off/on mit Neustart, im
      Wartungsmodus alles normal. RAM: ca. 2,9 von 3,8 GB verfügbar, Systemstart laut `systemd-analyze` 5,8 s.
      Die zwei GRUB-Dienste in `SKIP_UNITS` kamen nach der Testinstallation dazu; ihre Wirkung wurde in
      der VM mit von Hand kopierten Drop-ins geprüft. Offen: Test mit Cisco und echtem RDP-Server.

## Nächster Schritt
1. Nachkorrekturen 1–3 und die Build-Korrekturen sind gepusht (Pre-Release v0.1.0).
2. Funktionstest in der Proxmox-Testumgebung abschließen, dann Performancetest. Beim Test besonders auf die offenen Punkte in
   RECHERCHE.md achten (3a–3d: 10-Minuten-Anzeige, Tastendruck, poweroff; 14–16: tcsetup-Zeitpunkt,
   `stat` im Zielsystem, Stick-Prüfung; 17: Diagnose-Logs).

## Nachkorrektur 3 (2026-12-05): Diagnose-Logs, README neu
- `common.sh`: `tc_script_init` (Verbose-Log je Skript in `/run/tc/logs`, Bash-Trace mit
  `EPOCHREALTIME`, EXIT-Trap mit Exit-Code), `step`/`step_end` (Start/Ende/Exit/Dauer),
  `run`/`try` loggen Ausgabe und Exit-Code, `die` merkt zusätzlich `fail-step`. Neu: `sanitize_log`,
  `diag_cmd`, `write_fehler_txt`, `check_secrets`, `collect_diag_logs`. Countdown nutzt `$SECONDS`
  (vorher zwei `date`-Aufrufe: unter Last zeigte er 9:59 statt 10:00).
- `early.sh`/`late.sh`: `tc_script_init` + `step` statt `log "--- … ---"`. `late.sh` sammelt `logs/`
  nach dem Report; `install-cisco.sh` schreibt nach `logs/skripte/install-cisco.log`. Report-Zeile:
  `logs/` kann nach Erfolg gelöscht werden. Der alte Ordner `installer-logs/` entfällt.
- `error.sh`: neu strukturiert. Stick bei Bedarf neu einhängen, `_unbekannt-<Datum-Uhrzeit>`,
  `collect_diag_logs … fehler`, Bildschirm nennt `reports/<…>/logs/` und „Zuerst FEHLER.txt“.
- `install-cisco.sh`: Zeitstempel, Trace, START/ENDE mit Exit-Code.
- Neue Test-Hooks: `TC_INSTALLER_LOGDIR`, `TC_VARLOG`.
- Tests: neu `tests/test-diag-logs.sh` (72 Prüfungen: Filter, Sammeln, grep-Nachprüfung, Abbruch in
  early.sh mit Neu-Einhängen); `test-late-sim.sh` prüft `logs/` in allen 20 Szenarien.
- README komplett neu (Hero, Was du brauchst, Schritte A–D, Wichtig, 5 Probleme, Links).
  Boot-Menü-Tasten per Websuche geprüft (IGEL-KB: F12 allgemein, F10 Intel, F9 HP; UD3: Entf →
  UEFI → USB Boot). Ausgelagert: `docs/FEHLERBEHEBUNG.md`, `docs/VM-TEST.md`, `docs/SICHERHEIT.md`;
  Projektstruktur nach `docs/ARCHITEKTUR.md`.

## Nachkorrektur 2 (2026-12-05): SSH-Kontrolle, Stick-Prüfung, connect.cmd, tcsetup
- `common.sh`: `die` schreibt den Grund nach `/run/tc/fail-reason`. Neu: `verify_stick_files`
  (Dateien vorhanden/nicht leer, SHA-256 des privaten Schlüssels), `write_connect_cmd`
  (vorher Heredoc in late.sh), `final_screen_and_poweroff` mit optionaler roter ACHTUNG-Zeile.
- `late.sh`:
  - Benutzer: bis 10 × 3 s auf tcsetup/admin prüfen → umbenennen / schon umbenannt / Konflikt
    (Abbruch) / Fallback `useradd`. Hash immer setzen, dann Endkontrolle (admin, sudo, Hash,
    kein tcsetup) → sonst Abbruch.
  - SSH: `sshd -t` fehlgeschlagen → Abbruch mit erster Fehlerzeile. `authorized_keys` (nicht
    leer, enthält den Schlüssel, `admin 600`) und `.ssh` (`admin 700`) per `stat` im
    Zielsystem → sonst Abbruch.
  - Ende: `sync` → `drop_caches` → `verify_stick_files` → `status.txt` (Ergebnis + je Datei)
    → `sync` → bis 5 Aushänge-Versuche → `umount -l` nur als Notlösung mit ACHTUNG-Zeile.
- `error.sh`: Grund in `status.txt`, Kurz-`report.txt` und am Bildschirm (rot).
- `connect.cmd`: `%TEMP%\tc-ssh-<Zufall>`, alte `tc-ssh-*` beim Start löschen, Ordner nach
  ssh immer löschen, Exit-Code von ssh wird weitergegeben, icacls nur aktueller Benutzer (Lesen).
- Neue Test-Hooks (nur Umgebungsvariable): `TC_USER_TRIES`, `TC_USER_STEP`, `TC_UMOUNT_TRIES`.
- Tests (alle grün): `test-late-sim.sh` (19 Szenarien, u. a. sshd -t, Rechte, tcsetup
  später/fehlt/umbenannt/Konflikt, Hash/sudo falsch, Datei fehlt, Schlüssel beschädigt,
  Aushängen mit Wiederholung und lazy), `test-install-end.sh` (verify_stick_files, Warnzeile,
  fail-reason), **neu** `Test-ConnectCmd.ps1` (echtes cmd.exe mit ssh-Attrappe: Fehlercode,
  Aufräumen, alte Reste, ACL, fehlender Schlüssel; braucht Windows PowerShell 5.1).

## Nachkorrektur 2026-12-05: Cisco optional + Ausschalten
- GUI: Checkbox „Cisco Secure Client VPN installieren“ (Standard aus). VPN-Adresse, Paket und
  Profil sind nur mit Haken aktiv und werden nur dann geprüft (`Test-TcCiscoEnabled`). Die
  VPN-Adresse ist dafür von Abschnitt 2 nach Abschnitt 4 gewandert.
- `thinclient.conf` (jetzt aus `New-TcConfText`): `TC_CISCO_ENABLED='true'|'false'`. Ohne Cisco
  bleiben VPN-Adresse, Paket und Profil leer, und `payload\cisco` wird nicht angelegt.
- `-NoGui`-JSON: `CiscoEnabled` fehlt → false, mit Warnung, falls Cisco-Felder gesetzt sind.
- `late.sh`: `cisco_plan` (common.sh) → skip/install/missing. Report-Zeilen über `cisco_report_lines`.
  Ende: Report kopieren → Merker `install-complete` → aushängen → `final_screen_and_poweroff`
  (common.sh). Der 120-s-Reboot-Timer ist entfernt.
- `autoinstall.yaml`: `shutdown: poweroff`. `grub.cfg`: `consoleblank=0`.
- `kiosk.sh`: `prepare_connection` = `ensure_vpn` (Cisco) oder `wait_for_rdp` (ohne).
- Test-Hooks (nur per Umgebungsvariable, im Live-/Zielsystem nicht gesetzt): `TC_RUN`, `TC_DATA`,
  `TC_TARGET`, `TC_TTY`, `TC_TTY_IN`, `TC_FINAL_SECONDS`, `TC_TEST_POWEROFF_FILE`,
  `TC_KIOSK_CONF`, `TC_KIOSK_LIB`, `TC_KIOSK_CISCO_BASE`, `TC_RDP_WAIT`, `TC_RDP_RETRY`.
- Tests (alle grün, Git Bash / PS 5.1 + 7): `tests/test-install-end.sh`, `tests/test-kiosk.sh`
  (inkl. echtem TCP-Listener), `tests/test-late-sim.sh` (late.sh komplett mit Attrappen, 4 Varianten),
  `tests/Test-BuildFunctions.ps1` (neu: Cisco an/aus, thinclient.conf PowerShell → Bash).
  Die GUI wurde unsichtbar aufgebaut und gerendert: Felder ausgegraut/aktiv korrekt.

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
