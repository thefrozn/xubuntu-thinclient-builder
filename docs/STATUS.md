# Projektstatus / Übergabe

> **Für die nächste Sitzung:** Zuerst diese Datei lesen. Danach `ANFORDERUNGEN.md` (Auftrag),
> `RECHERCHE.md` (geprüfte Fakten und offene Punkte) und `ARCHITEKTUR.md` (Entscheidungen).
> Nach jedem Arbeitsschritt diese Datei aktualisieren.

Letzte Aktualisierung: 2026-12-29 (v0.8.3: Tempo)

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

- [ ] **v0.2.0: Legacy-BIOS zusätzlich zu UEFI** (2026-12-09, Auftrag wörtlich in ANFORDERUNGEN.md,
      Nachtrag 4; Begründung der Technik in ARCHITEKTUR.md „Legacy-BIOS-Start“).
      - Stick: MBR statt GPT, Partition 1 aktiv (Typ 0xEF) ab 1 MiB, Partition 2 0x0C. BIOS-Start mit
        GNU GRUB 2.12 (offizielles Windows-Paket, SHA256 fest im Skript, Cache), `core.img` vor
        Partition 1, Module in `TCBOOT\tcbios`. **Eine** `grub.cfg` für beide Wege (BIOS lädt sie per
        `configfile`), Schutz vor Neuinstallation im BIOS per `chainloader`. GRUB 2.14-for-windows ist
        unbrauchbar (`kernel.img` „miscompiled“).
      - Skripte: `boot_mode` (common.sh) → Log (early.sh), Report-Zeile „Bootmodus“ (late.sh, error.sh),
        `logs/system/bootmodus.txt` + `efibootmgr.txt`; late.sh prüft das passende Bootloader-Paket
        (grub-pc bzw. grub-efi-amd64-signed) → sonst Warnung. thinclient-readonly/-terminal: keine
        Änderung nötig (grubenv, /etc/grub.d gelten für grub-pc genauso).
      - Version 0.2.0 (`Get-TcVersion`, GUI-Titel, Build-Log, Zusammenfassung, `TC_BUILDER_VERSION`, Report).
      - Tests: test-late-sim.sh 374 OK (neu: UEFI an/aus, BIOS mit Nur-Lesen + Terminal-Sperre,
        fehlender Bootloader), Test-BuildFunctions.ps1 62 OK in PS 5.1 und 7 (neu: MBR-Tabelle,
        Sektorprüfung mit 7 Fehlerfällen, gemeinsame grub.cfg, echtes core.img mit -Online).
      - Proxmox: Stick-Bau ok (96 s; Set-Partition setzt „aktiv“, grub-bios-setup ohne Warnung,
        Sektoren zurückgelesen ok, MBR nach Typwechsel ok). **UEFI + Secure Boot ohne Rückschritt:**
        komplette Installation vom MBR-Stick (ca. 15 min), Report „Bootmodus : UEFI (Secure Boot an)“,
        Nur-Lesen EIN, Terminal gesperrt, keine Warnungen, Stick-Prüfung OK; Log „Bootloader: GRUB fuer
        UEFI ist installiert“, `bootmodus.txt`/`efibootmgr.txt` vorhanden (Ubuntu-Eintrag shimx64.efi).
        Zweiter Start mit Stick: Menü „bereits installiert“, nach Timeout startet die interne Platte
        (Kiosk-Dialog „Firmen-PC“). Alle Testsuiten grün (PS 5.1 + 7, Bash).
      - **RDP-Test gegen echtes Ziel** (2026-12-09, VM `rdp`: Debian 13, xrdp 0.10.1, TLS, kein NLA;
        Stick neu gebaut mit RDP-Server 192.0.2.58, Domäne TEST, FreeRDP, Installation per UEFI+SB ok):
        - ok: automatischer Aufruf nach dem Login (Server erkannt → Anmeldedialog), Anmeldung mit Domäne
          TEST (xrdp ignoriert sie), Vollbild 1280×800, Zertifikat per `/cert:tofu` ohne Rückfrage,
          deutsche Tastatur kommt an (0x407 → `layout: de`), Abmelden auf dem Server → Anmeldedialog
          sofort wieder, Server aus → „Warte auf Firmen-PC“ → Server wieder an → Anmeldedialog von selbst
          (ca. 50 s).
        - **Befunde:** (1) Enter im Passwortfeld schickt den Dialog nicht ab, nur Klick auf „Verbinden“.
          (2) Server weg beim Klick auf „Verbinden“: ca. 50 s leerer Desktop ohne Rückmeldung, keine
          Fehlermeldung (Regel „nur wenn < 20 s“), dann erst „Warte auf Firmen-PC“. (3) Falsches Passwort
          bei xrdp: xrdp zeigt eigene Fehlermeldung + eigenes Login, „Cancel“ → zurück zum Kiosk-Dialog
          (bei Windows mit NLA anders, dort noch ungetestet). (4) Meldung „nicht erreichbar“ nach 180 s
          nicht im Bild erwischt.
        - Nicht getestet: Remmina-Variante, Windows-RDP-Server mit NLA, Cisco.
      - **Korrektur Befunde 1+2** (kiosk.sh, Auftrag „ja leg los“): Anmeldedialog jetzt
        `zenity --password --username` (Enter im Passwortfeld verbindet; laut zenity-4.2.1-Quelltext
        kann `--forms` das nicht), Server im Titel, Trennung am ersten `|`. Vor `xfreerdp3` neue
        TCP-Prüfung: Server weg → kein Start, Schleife zeigt sofort „Warte auf Firmen-PC“; mit Cisco
        oder Desktop-Symbol Meldung „nicht erreichbar“. test-kiosk.sh: 4 neue Fälle, alle grün.
        Echttest in der VM (neuer Stick, Installation UEFI+SB, 2026-12-09 19:30): Dialog mit Titel
        „Firmen-PC: 192.0.2.58“ (Text auf Deutsch von zenity), **Enter verbindet** → xrdp-Sitzung;
        Server aus bei offenem Dialog → nach Enter in ca. 10 s „Warte auf Firmen-PC“ (vorher ca. 55 s
        nichts); Server wieder an → Dialog kommt von selbst. Domäne steht nicht mehr im Dialog
        (geht weiter per `/d:` mit). Meldungen für Cisco/Desktop-Symbol nur simuliert.
      - **BIOS-Test** (2026-12-09, Test-VM per Firmware-Umschaltung auf SeaBIOS, Stick
        20261209-191039-14f095):
        - ok: SeaBIOS startet vom MBR-Stick (GRUB 2.12 i386-pc → gemeinsame grub.cfg → Live-Kernel),
          Autoinstall komplett (ca. 17 min, `cpu-limit fast`), Report „Bootmodus : Legacy-BIOS“, Nur-Lesen
          EIN, Terminal gesperrt, keine Warnungen, Stick-Prüfung OK, Ausschalten nach dem Countdown.
          Start ohne Stick: grub-pc von der Platte → Kiosk-Dialog → RDP-Sitzung (xrdp) ok.
        - **Befund:** Start mit Stick: Menü „bereits installiert“ erscheint, nach 10 s hängt
          „vom internen Datenträger starten“ (schwarzer Bildschirm, 0 % CPU). Ursache laut GRUB-2.12-
          Quelltext: `chainloader` übergibt in DL die BIOS-Nummer von `$root` (= Stick), nicht die des
          Arguments `(hdN)+1`. **Korrigiert:** `set root=${tc_disk}` + `chainloader +1` (grub.cfg,
          Test-BuildFunctions.ps1 angepasst, PS 5.1 + 7 grün).
        - **Nachtest ok** (Stick 20261209-214428-3a03f9, installiertes System behalten): Menü „bereits
          installiert“ → nach 10 s startet die interne Platte (grub-pc → Kiosk „Warte auf Firmen-PC“,
          ca. 20 s nach dem Menü).
        - Nicht geprüft: Diagnose-Logs der BIOS-Installation (`bootmodus.txt`, Log „Bootloader:
          grub-pc …“) – beim Neubau des Sticks gelöscht, vorher nicht gelesen. Der Report am Bildschirm
          zeigte keine Warnung (die Bootloader-Prüfung hätte eine erzeugt). Menüpunkt „NEU INSTALLIEREN“
          im BIOS nicht getestet (gleicher Kernel-Aufruf wie der Erststart).
      - **Windows-RDP mit NLA** (2026-12-09, nach dem Release v0.2.0; Windows-Test-VM: Windows 11 Pro,
        192.0.2.59, NLA an, SecurityLayer 2/TLS; Stick 20261209-230816-8c099d mit RDP-Server .59,
        Domäne TESTPC, FreeRDP; Installation im Legacy-BIOS-Modus):
        - BIOS-Logs jetzt gelesen: `bootmodus.txt` „Legacy-BIOS“, late.log „Bootloader: grub-pc
          (Legacy-BIOS) ist installiert“, Partitionierung GPT + `bios_grub`, keine Warnungen,
          Geheimnis-Prüfung OK.
        - ok: falsches Passwort → Meldung „Verbindung fehlgeschlagen (Code 134). Benutzername/Passwort
          prüfen.“, danach Anmeldedialog von selbst (Befund 3 bei NLA damit geklärt); richtiges
          Passwort → Windows-Sitzung im Vollbild (Zertifikat per `/cert:tofu`, NLA mit Domäne),
          Maus ok, deutsche Tastatur ok („Yz-Test“), Abmelden auf dem Server → Dialog sofort wieder.
        - ok (Befund 4): Server aus → „Warte auf Firmen-PC“, nach ca. 190 s Meldung „Der Firmen-PC
          (…) ist nicht erreichbar. Bitte Netzwerkkabel prüfen. Es wird automatisch erneut versucht.“
          (20 s), dann ca. 15 s leerer Desktop (Pause vor dem nächsten Versuch), dann wieder
          „Warte auf Firmen-PC“.
        - Die Test-Konfiguration zeigt jetzt auf den Windows-Server (für das xrdp-Ziel zurückstellen).
      - **Remmina** (2026-12-10, Windows-Ziel mit NLA, Installation per UEFI + Secure Boot, Nur-Lesen EIN;
        Report ohne Warnung, „Bootloader: GRUB fuer UEFI ist installiert“):
        - ok: Remmina startet nach dem Login von selbst im Vollbild; eigene Anmeldemaske mit
          vorbelegter Domäne, Enter schickt ab; falsches Passwort → Windows lehnt ab (Ereignis 4625),
          Remmina fragt still erneut (Benutzername bleibt, keine Fehlermeldung); richtiges Passwort →
          Windows-Sitzung, Maus und deutsche Tastatur ok; Abmelden auf dem Server → Anmeldung sofort
          wieder; „Schließen“ → Remmina-Meldung „Kann zum RDP-Server … nicht verbinden“ → danach
          Anmeldung wieder (Kiosk-Schleife).
        - Unterschiede zu FreeRDP: Remmina fragt beim ersten Verbinden nach jedem Start, ob das
          Zertifikat angenommen wird (im Nur-Lesen-Modus also nach jedem Neustart); oben steht die
          schmale Remmina-Werkzeugleiste und verdeckt Meldungen teilweise; Schalter „Passwort
          speichern“ ist sichtbar (nicht geprüft, wo Remmina das Passwort dann ablegt). FreeRDP bleibt
          die Empfehlung.

## GitHub-Regeln umgesetzt (2026-12-10)
- Auftrag: allgemeine GitHub-Regeln übernehmen, soweit passend (Logo, Live-Demo, zweite Sprache,
  Galerie zurückgestellt). Regeln in CLAUDE.md.
- **Historie umgeschrieben** (Auftraggeber: „ja schreib die historie um“): E-Mail-Adresse, Heimnetz-IPs,
  lokale Pfade und Namen der Testumgebung aus allen 16 Commits entfernt bzw. verallgemeinert
  (IPs → 192.0.2.x), Autor/Committer/Tagger → GitHub-noreply-Adresse; `main` und alle 4 Tags per
  Force-Push ersetzt, Releases hängen weiter an ihren Tags. Alte Commits können auf GitHub per SHA
  noch eine Weile abrufbar sein (endgültig nur über den GitHub-Support löschbar).
- Neu: `LIZENZEN.md`, `CHANGELOG.md`, `docs/README.md` (Doku-Startseite, 4 Gruppen),
  `docs/INSTALLATION.md`, `docs/HANDBUCH.md`, `docs/GLOSSAR.md`; README neu (246 Wörter statt 1666),
  GitHub-About = Nutzensatz. FEHLERBEHEBUNG.md: zwei Meldungen ergänzt.
- Neu: `tests/Test-Readme.ps1` (Regeln, Links, „Neu in“ gegen `Get-TcVersion`, `-Online`: About) und
  `tests/Test-PrivateData.ps1` (lokale Wortliste, E-Mails, echte Schlüssel; `-Staged`, `-MessageFile`,
  `-History`, `-Online`), lokale Hooks pre-commit/commit-msg. Positiv- und Negativtests in PS 5.1 + 7.
- **Tests-Seite** `docs/TESTS.md` (Auftrag 2026-12-10): Konstellationen in Stichpunkten, verlinkt unter
  „Mehr erfahren → Verstehen“; Release-Text v0.2.0 ergänzt. Künftig je Konstellation ein Screenshot.
- **Hauptbild** (Auftrag 2026-12-10: „bewegtes bild von der anmeldung auf den windows desktop“):
  `docs/bilder/anmeldung.gif` (9 s, 97 KB, 960×540) + Standbild `anmeldung.png` per `<picture>` mit
  `prefers-reduced-motion`. Aufgenommen mit neuer Installation (UEFI + Secure Boot, FreeRDP), Server als
  Name `firmen-pc.local` (mDNS funktioniert), Windows-Testziel vorübergehend umbenannt, Konto „Max Muster“,
  einfarbiger Hintergrund. Rechte: LIZENZEN.md „Bilder in der Doku“ (Xubuntu-Hintergrund CC BY-SA 3.0).
  Test-Readme.ps1 prüft Lage, 16:9, < 5 MB, ≤ 10 s, Standbild, Alternativtext.
- **Skript blockiert auf Firmen-PC** (Rückmeldung 2026-12-10: „… ist nicht digital signiert“ trotz
  `-ExecutionPolicy Bypass`): Gruppenrichtlinie hat Vorrang (about_Execution_Policies). Doku:
  INSTALLATION.md „Windows blockiert das Skript“, FEHLERBEHEBUNG.md, GLOSSAR.md.
  **Offen: Signieren** (Entscheidung Auftraggeber). Nur `Build-ThinClientStick.ps1` muss signiert
  werden (startet sich selbst als Admin neu, lädt keine anderen .ps1). Geprüft 2026-12-10:
  SignPath Foundation nur für OSI-Lizenzen (ELv2 nicht); Microsoft Artifact Signing für
  Einzelpersonen nur USA/Kanada; OV-Zertifikat z. B. Certum (Standard ab 139 €/Jahr, „Open Source“
  ab 25 €, Bedingungen ungeprüft), Schlüssel seit 2023-06 nur auf Hardware/Cloud-HSM, max. 460 Tage.
  Achtung: .ps1 liegen im Repo mit LF und werden beim Auschecken CRLF – signierte Datei deshalb als
  Release-Anhang (ZIP) ausliefern, nicht über „Source code (zip)“. Mit Zeitstempel signieren.
- **v0.2.1** (Auftraggeber 2026-12-10: Vorschläge 1–3 „ja klingt gut“, Thin Client unverändert):
  - `Stick erstellen.cmd` (Doppelklick): `Unblock-File` über den Ordner, dann das Skript; bei
    Exit-Code ≠ 0 Hinweis auf INSTALLATION.md. Umgeht `AllSigned` bewusst nicht (dort Exit-Code 1
    geprüft). Test: `tests/Test-StartCmd.ps1` (echtes cmd.exe, Zone.Identifier, Ordner mit Leerzeichen).
  - `tools/New-ReleaseZip.ps1`: Download-Datei `xubuntu-thinclient-builder-v<Version>.zip` per
    `git archive` (ohne Tests und interne Projektdateien), prüft Pflichtdateien und Zeilenenden.
  - Hauptbild neu: ab dem Einschalten (Xubuntu-Startbild, nicht das Logo der Testumgebung), mit
    Untertiteln 1–4, 143 KB. Antwort an den Auftraggeber: Die RDP-Anmeldung **erscheint** automatisch,
    Benutzername/Passwort tippt der Mitarbeiter (bewusst nicht gespeichert).
  - Backup der alten Historie im Scratchpad gelöscht (Auftraggeber: „ja“).
  - (siehe unten: v0.3.0)
  - Stick-Bau aus der entpackten Release-ZIP (mit Zone.Identifier, entsperrt per Startdatei-Zeile)
    erfolgreich, Version 0.2.1 auf dem Stick. **Veröffentlicht** als Vorabversion mit Anhang
    `xubuntu-thinclient-builder-v0.2.1.zip`. Hinweis: `releases/latest` führt zur Release-Liste,
    solange alle Versionen Vorabversionen sind (GitHub kennt dann kein „Latest“).
- **v0.3.0: RDP-Anmeldung wählbar** (Auftraggeber 2026-12-10: „mach option 1,2 und 3 wählbar bei
  der installations stick erstellung“, nach Hinweis auf das Risiko von Option 3):
  `RdpLogin` manual | remember (Standard, mit Remmina manual) | fixed | auto, `RdpUser`, `RdpPassword`.
  - zenity 4.2.1 kann kein Feld vorbelegen (Quellcode geprüft) → bekannter Benutzer im Titel,
    `zenity --password --extra-button="Anderer Benutzer"`; im VM-Test bestätigt (Knopf, Enter = Verbinden).
  - Passwort (auto): Base64 in `autoinstall\rdp-autologin` → `/etc/thinclient/rdp-autologin`
    (0640 root:user), nie in thinclient.conf/Shell-Variablen (Bash-Trace); check_secrets sucht es
    (klar + Base64), leere Musterzeilen werden entfernt (sonst löscht grep -F alle Logs; Test mit Gegenprobe).
  - Auto: nach Fehlschlag nur 1 Versuch bis Neustart (`$XDG_RUNTIME_DIR/thinclient-auto-aus`), nach
    Abmelden Rückfrage „Verbinden“ (`thinclient-auto-pause`). Gemerkter Name: `~/.config/thinclient/rdp-benutzer`
    (im Nur-Lesen-Modus nach Neustart weg).
  - Remmina: nur manual/fixed (Benutzer im Profil). GUI schaltet Felder um; Warnung bei „automatisch“.
  - VM-Test (UEFI, FreeRDP, Windows NLA, auto): siehe TESTS.md. Dabei gefunden: leeres Passwort hat
    verbunden (Fehlversuch → Kontosperre) → behoben, nur automatisch getestet.
  - Lehre: `sed -i` in Git Bash macht aus CRLF-Dateien LF → für .ps1 nur PowerShell/Edit-Tool.
  - Offen: Release v0.3.0 (Freigabe Auftraggeber), Screenshot mit Platzhaltern.

## Nächster Schritt
0. **v0.2.0 veröffentlicht** (2026-12-09, Vorabversion, Auftraggeber: „ja raus damit“):
   https://github.com/thefrozn/xubuntu-thinclient-builder/releases/tag/v0.2.0
   BIOS-Test bestanden inkl. chainloader-Nachtest und Logs. Windows-RDP mit NLA bestanden
   (FreeRDP und Remmina). Offen: wo Remmina bei „Passwort speichern“ das Passwort ablegt.
   **Cisco VPN: kein Test geplant** (Auftraggeber 2026-12-09: „lass den test mit cisco vpn komplett
   weg ... bleibt untestet ist eh nur noch optional“). Die Cisco-Funktion bleibt drin, ist aber nur
   per Simulation (test-kiosk.sh, test-late-sim.sh) geprüft, nie mit echtem VPN.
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
- **v0.3.1: Schnellstart** (Auftraggeber 2026-12-10: „der aufruf muss passen, einfach und quick start
  … cmd/powershell öffnen und go?“; Anlass: Foto „nicht digital signiert“ beim direkten `-File`-Aufruf):
  - `Stick erstellen.cmd` → `Stick-erstellen.cmd` (ohne Leerzeichen). Prüft vorher MachinePolicy/UserPolicy:
    bei `AllSigned` verständliche Meldung, Exit 3, nichts entsperrt (Richtlinie wird nicht umgangen).
    Testschalter `TCSTART_TEST_POLICY`.
  - `schnellstart.ps1` (Repo-Wurzel, nur ASCII, per `irm | iex`): neuestes Release (auch Vorabversion)
    über die API, ZIP nach `%USERPROFILE%\Downloads`, SHA-256 gegen GitHubs `digest`, entpacken, Startdatei.
    Lehre: `Invoke-RestMethod` gibt ein JSON-Array als EIN Pipeline-Objekt → erst zuweisen.
  - Startzeile in cmd und PowerShell identisch geprüft. Lokal mit v0.3.0-ZIP getestet (PS 5.1/7).
  - GIFs neu (siehe unten).
  - **Fehler beim Auftraggeber (Foto):** `irm … | iex` brach ab („Ausdruck nach ',' fehlt“). Ursache: BOM in
    schnellstart.ps1 → `irm` liefert U+FEFF vor `#` → erste Zeile kein Kommentar. Mein Test hatte mit
    `Get-Content -Raw` gearbeitet, das den BOM entfernt. Behoben: Datei ohne BOM; Test führt den Kopf per
    Invoke-Expression wie `irm` aus (Gegenprobe mit BOM schlägt fehl). Lehre: Download-Wege echt testen.
- **GIFs neu** (Auftraggeber 2026-12-10: „mach das gif … neu mit auto rdp login … mach ein zweites mit
  remina“): Hauptbild `anmeldung.gif` = FreeRDP + automatische Anmeldung (einschalten → „Willkommen,
  Max Muster“ → Desktop, ohne Eingabe). Galerie: `anmeldung-remmina.gif` (Benutzer fest, Zertifikatsfrage,
  nur Passwort). Windows-Testziel: FIRMEN-PC, Konto max/„Max Muster“ (Zufallspasswort, nur DPAPI lokal),
  einfarbig, DisableLogonBackgroundImage; Wetter-Widget zeigte echtes Ortswetter → Paket WebExperience
  entfernt (Richtlinie Dsh und TaskbarDa sind geschützt). Erste Anmeldung öffnet Startmenü mit Fremdlogos →
  immer erst die zweite Anmeldung aufnehmen. Lehre: Fertig-Datei vor `schtasks /run` löschen, sonst
  liest die Warteschleife die alte (ein Stick wurde mit alter Konfiguration gebaut).
- **v0.3.2: FIPS** (Rückmeldung 2026-12-10, Foto: Abbruch „Ausnahme beim Aufrufen von .ctor … nicht Teil
  der FIPS-überprüften kryptographischen Algorithmen“ bei „Schreibe GRUB- und Autoinstall-Konfiguration“):
  `Get-FileHash -Algorithm MD5` für md5sum.txt. Jetzt: Zeile `./boot/grub/grub.cfg` aus md5sum.txt
  entfernen (`Remove-TcMd5Entry`), kein MD5. Test-BuildFunctions verbietet MD5/SHA1/RIPEMD im Build-Skript
  und Schnellstart. Echt geprüft auf der Windows-Test-VM mit `FipsAlgorithmPolicy=1` (danach Snapshot zurück):
  MD5 wirft genau die Meldung; SHA-512-crypt (Drepper-Testvektor), Salt, SHA-256 laufen.
  - Installationstest v0.3.2 (UEFI + Secure Boot): erfolgreich. `casper-md5check` meldet `skip`, die
    Medienprüfung läuft beim Autoinstall gar nicht → gekürzte md5sum.txt ohne Wirkung. TESTS.md nachgetragen.
- **v0.3.3** (Rückmeldung 2026-12-10, Foto: „Remove-TcMd5Entry wurde nicht … erkannt“ im Fenster-Modus):
  Der GUI-Bau läuft in einem eigenen Runspace, Funktionen kommen per Namensfilter mit
  (`^(Get|Set|New|…)-Tc`) – „Remove“ fehlte. Filter jetzt `^[A-Za-z]+-Tc`; Test-BuildFunctions prüft per
  AST, dass jede aufgerufene Tc-Funktion durch den Filter kommt (Gegenprobe mit altem Filter: FAIL).
  Lehre: Meine Bau-Tests laufen mit -NoGui; der Fenster-Weg braucht eigene Prüfung.
- **v0.3.4:** v0.3.3 war unlesbar – mein Kommentar stand mitten in der Pipeline-Zeile (`… } # … | ForEach-Object`)
  und schnitt den Rest ab. Test-BuildFunctions lädt Funktionen per AST und ignorierte Parse-Fehler → nicht
  bemerkt. Jetzt: Test parst jede .ps1 im Repo (Gegenprobe: FAIL). v0.3.3-Release als defekt markiert.
  Lehre: Nach jeder Ersetzung per Skript Parser laufen lassen; vor Releases `-SelfTest` starten.
- **v0.3.5:** `Start-TcBuildRunspace` (gemeinsam für Fenster und `-NoGui` mit `TC_BUILD_VIA_RUNSPACE=1`).
  Testbau über diesen Weg + Installation: ERFOLGREICH (Report-Ordner `…-2`). Zwei Läufe davor hatte ich zu
  früh abgebrochen: Installation dauerte ~29 min, Live-Desktop zwischendurch ist normal, `cpu-status`
  zeigte durchgehend 0 % (unzuverlässig). Lehre: auf „stopped“ warten (≥ 35 min), Reports liegen je Lauf
  in eigenem Ordner (`<host>-1`, `-2`).
- **FIPS-Vollbau (2026-12-10):** v0.3.5 auf der Windows-Test-VM mit `FipsAlgorithmPolicy=1` (MD5 in neuem Prozess
  gesperrt): ZIP wie Schnellstart geladen, Bau per `TC_BUILD_VIA_RUNSPACE=1 -NoGui -VhdxPath` (Stick ist an diese
  VM nicht anhängbar). 2× rc=0: Cache-ISO und frischer Download (SHA-256 unter FIPS). Hashes aus
  Klartext-Testpasswörtern unter FIPS erzeugt, kein Klartext auf TCBOOT/TCDATA. Schnellstart lädt und
  parst unter FIPS. Danach Snapshot zurück. Lehre: FIPS-Registry wirkt erst in neuen Prozessen.
- **FIPS auf der Bau-VM selbst (2026-12-10, vom Auftraggeber eingeschaltet, nicht ausschalten):** v0.3.5 mit
  `TC_BUILD_VIA_RUNSPACE=1` per geplanter Aufgabe auf den echten Stick: rc=0; Installation UEFI+SB ERFOLGREICH
  (28 min), Stick-/Geheimnis-Prüfung OK. Zweiter Bau mit gelöschtem Cache (ISO + GRUB + GPL frisch, SHA-256): rc=0.
  Alle 5 Testskripte + SelfTest in PS 5.1 unter FIPS OK; MD5/SHA1Managed nachweislich gesperrt. Nichts gescheitert.
  Foto des Auftraggebers (Remove-TcMd5Entry) war noch v0.3.2 – behoben seit v0.3.4.
- **Installations-GIF (2026-12-11):** `docs/bilder/installation.gif` (68 s, 960x540, 0,6 MB) + Standbild
  `installation.png`, in README-Galerie und INSTALLATION.md. Fenster per DrawToBitmap mit Platzhaltern gerendert
  (Inhalt in Panel, da Fenster > Bildschirmhöhe), Log-Zeilen aus echtem Lauf (Datenträgername neutral);
  Thin-Client-Bilder aus Testläufen, Hostname/Platte/Report-Mitte abgedeckt; Anmeldeszene aus altem GIF.
  Skripte nur im Scratchpad (render-gui.ps1, compose.ps1). Offen: Kiosk-Problem am echten Thin Client
  (Anmeldung als admin, kein RDP) – warte auf status.txt/report.txt und Terminal-Ausgabe.
- **Lizenzumstellung (2026-12-13, Branch `lizenz-polyform`, NICHT veröffentlicht):** Auftrag des Nutzers über eine
  andere Sitzung: ab v0.3.6 PolyForm Internal Use 1.0.0 + Privat-Erlaubnis, bis v0.3.5 ELv2 (alte Tags/Releases
  unverändert). LICENSE = Required Notice + Originaltext von polyformproject.org (byte-gleich geprüft);
  LICENSING.md, CLA.md, CONTRIBUTING.md aus thefrozn/.github/templates (E-Mail bleibt Platzhalter);
  LIZENZEN.md → THIRD_PARTY_NOTICES.md (Bilder CC BY-SA 3.0, GRUB/Xubuntu nur geladen); .github/FUNDING.yml;
  README-Badge/Lizenzzeile, Version 0.3.6. Veröffentlichen erst nach ausdrücklicher Freigabe.
- **v0.3.6 veröffentlicht (2026-12-13, Freigabe des Nutzers):** Branch nach main (fast-forward), Push, Release
  v0.3.6 (Vorabversion, ZIP). Datenschutzprüfung `-History -Online` OK; Schnellstart-Weg lädt v0.3.6, SHA-256 passt.
- **Code-Prüfung RDP-Strecke (2026-12-13, noch nicht behoben):** (1) LightDM ohne
  `logind-check-graphical=true` – möglicher Grund für Anmeldemaske statt Autologin auf echter Hardware
  (unbewiesen, lightdm.log vom Gerät fehlt); (2) Autologin wird nach dem Schreiben nicht geprüft, Report
  sagt trotzdem „Autologin“; (3) FreeRDP `/cert:tofu` + `/args-from:stdin`: neues Server-Zertifikat →
  Rückfrage liest EOF → jede Verbindung scheitert, Auto-Modus meldet fälschlich „Passwort geändert?“;
  (4) Remmina + fester Benutzer `FIRMA\max`: Backslash in .remmina nicht maskiert (GKeyFile);
  (5) `RdpClient: "Remmina"` (Großschreibung, JSON) → Remmina installiert, Kiosk ruft xfreerdp3;
  (6) Cisco gewählt, Paket fehlt → Kiosk wartet endlos auf VPN; (7) Nur-Lesen + „Benutzername merken“
  merkt nichts über Neustart; (8) Nur-Lesen setzt TOFU-Zertifikat bei jedem Start zurück.
  Verdacht Feldgerät außerdem: halb gebauter v0.3.2-Stick (grub.cfg geschrieben, autoinstall.yaml/TCDATA fehlen).
- **v0.3.7 in Arbeit (2026-12-14, Freigabe des Nutzers „Ok“ für Beheben + VM-Test + Release):**
  Prüfpunkt (1) war falsch: `logind-check-graphical` ist in lightdm 1.32 standardmäßig an (src/lightdm.c),
  nichts geändert. Behoben: (2) LightDM-Kontrolle per `lightdm --show-config` + Abbruch ohne Sitzung;
  (3) geändertes Zertifikat → Dialog „Neues Zertifikat annehmen“; (4) Remmina `FIRMA\max` → domain/username;
  (5) RdpClient klein; (6) Cisco fehlt → Kiosk ohne VPN; (7)+(8) neues `thinclient-persist` (sudo nur für
  user, ohne Argumente) speichert im Nur-Lesen-Modus Name + Zertifikat auf die Platte.
  VM-Test 1 (Nur-Lesen, Benutzername merken, Windows-Ziel): Installation ERFOLGREICH ohne Warnung,
  LightDM-Kontrolle ok, visudo ok, Autologin + Kiosk ok, Name nach Neustart noch da. Zertifikatswechsel:
  Kiosk HING – FreeRDP schließt stdin nach `/args-from:stdin` (fclose in args_from_fp), Rückfrage pollt
  fremden fd. Fix: `/args-from:fd:3` + stdin `/dev/null`. VM-Test 2 läuft.
  VM-Test 2 (neu installiert, fd:3): Installation ohne Warnung, Verbindung ok, Name nach Neustart da,
  Zertifikatswechsel → Dialog erscheint (altes Zertifikat hat Neustart im Nur-Lesen-Modus überstanden),
  „Annehmen“ → verbunden. Alle Shell- und PowerShell-Tests grün. VMs aus, Windows-Ziel auf „clean“.
- **v0.3.7 veröffentlicht (2026-12-14):** Push, Release v0.3.7 (Vorabversion, ZIP 54 Dateien), Release-Text-Prüfung OK, neuestes Release laut API = v0.3.7, SHA-256 des ZIPs stimmt. Offen: Feldgerät des Nutzers (Fotos status.txt/report.txt, lightdm.log).
- **Neue Option „Zertifikat des RDP-Servers nicht prüfen“ (2026-12-14, Wunsch des Nutzers, noch nicht veröffentlicht):**
  `RdpCertIgnore` (GUI-Haken mit Warnung, JSON) → `TC_RDP_CERT_IGNORE` in thinclient.conf (Stick und Ziel) →
  FreeRDP `/cert:ignore` bzw. Remmina `cert_ignore=1` (beides im Quelltext geprüft: FreeRDP 3.33.1 tls.c,
  Remmina rdp_plugin.c). Nachträglich umschaltbar: neues `thinclient-rdpcert status|check|ignore` (root;
  im Nur-Lesen-Modus auch auf /run/rootfsbase). Report, Zusammenfassung, Build-Log zeigen die Einstellung.
  Tests ergänzt (test-kiosk, test-late-sim, Test-BuildFunctions); Doku: INSTALLATION, HANDBUCH, SICHERHEIT,
  FEHLERBEHEBUNG, ARCHITEKTUR, GLOSSAR, CHANGELOG („Unveröffentlicht“). Veralteter Handbuch-Satz („Nur-Lesen
  vergisst den Namen“) korrigiert.
- **v0.3.8 (2026-12-14, Freigabe des Nutzers „Ok“ für VM-Test + Release):** Version 0.3.8. VM-Test A (UEFI+SB,
  FreeRDP, Nur-Lesen, merken, Windows-Ziel, RdpCertIgnore): Installation ohne Warnung, Report-Zeile „RDP-Zertifikat:
  wird NICHT geprueft“, Verbindung ok; Windows-Zertifikat neu erzeugt → erneute Verbindung ohne Rückfrage.
  VM-Test B (Remmina, eingeben, RdpCertIgnore): Verbindung ohne Zertifikatsfrage. `thinclient-rdpcert` am Gerät
  nicht getestet (kein admin-Zugang ohne SSH-Schlüssel vom Stick), nur automatisch. VMs aus, Windows-Ziel zurückgesetzt,
  Test-Konfiguration zurück auf v0.3.7-Stand (FreeRDP, Nur-Lesen, ohne RdpCertIgnore).
- **v0.3.8 veröffentlicht (2026-12-14):** Commit 159e638, Release v0.3.8 (Vorabversion, ZIP 56 Dateien, SHA-256 laut API = lokal), Release-Text-Prüfung `-Online` OK, Schnellstart nimmt das neueste Release. Offen: Feldgerät des Nutzers (Fotos status.txt/report.txt, lightdm.log).
- **Testlücken-Prüfung (2026-12-14, Wunsch des Nutzers „teste alles nochmal im Detail … Test-Lücken“):** alle
  bestehenden Tests grün (late-sim 440, kiosk 104, diag-logs 76, install-end 49, hostname 16 OK; PS-Tests,
  SelfTest, PrivateData -History). Lücken gefunden und geschlossen mit neuem `tests/test-helpers.sh` (141 OK):
  Zielplatten-Auswahl aus early.sh (USB/Boot-Stick/SD/eMMC-Boot/<16 GB/ro/removable/versteckt/größte), Logik von
  thinclient-readonly, -terminal, -persist, install-cisco.sh (Formate, nur vpn+core, Version, Fehler) und
  displays.sh. Test-BuildFunctions: Stick-Auswahl im Fenster (Get-TcUsbDisks mit Attrappen), Copy-TcLfFile,
  „late.sh installiert jedes thinclient-*.sh“. Fehlerproben (absichtlich eingebaute Fehler) werden erkannt.
  Restlücken: Symlink-Schutz von thinclient-persist nur unter Linux prüfbar (Git Bash: SKIP); GUI-Bedienung,
  echte Platten-/Downloadfunktionen nur im VM-Test. Hinweis: thinclient-readonly prüft das Schreiben des
  GRUB-Snippets nicht (in der Praxis existiert /etc/grub.d immer) – nicht geändert. Committet und gepusht (Freigabe „Ok“).
- **LICENSING.md Kontaktadresse (2026-12-17, Wunsch des Nutzers, „so geschrieben, dass man es als Mensch lesen muss“):**
  unkenntlich geschrieben eingetragen (DE/EN). Test-PrivateData: Ausnahme nur für wörtlich gelistete Zeilen aus der
  LOKALEN Liste `.git/info/erlaubte-zeilen.txt`; git-Ausgabe als UTF-8 (sonst Vergleich aus Git Bash falsch).
  Commit cde38f9, gepusht.
- **v0.3.9 Übersichtsseite (2026-12-17, in Arbeit, Freigabe „ok“ inkl. VM-Test und Release):**
  `src/windows/Thin-Clients-Uebersicht.cmd` (→ TCDATA) + `.ps1` (→ TCDATA\payload\windows; CRLF, ASCII).
  TcpListener 127.0.0.1, Zufallsschlüssel, POST + X-Tc-Token, Host-Prüfung, CSP; Spalten Installation/Version/IP/
  Nur-Lesen/Erreichbar (Port 22 parallel, IP dann Name); Knöpfe Verbinden (SSH, HostKeyAlias + StrictHostKeyChecking=yes),
  Log (report/status + logs\), Updates (apt full-upgrade, verweigert bei rd.overlay, fragt vor Neustart; sudo-Passwort
  von admin). Test-Uebersicht.ps1 (PS 5.1 + 7), Fehlerproben 7/8 erkannt (8. = doppelter Pfadschutz). Bild
  docs/bilder/uebersicht.png aus Demo-Daten (Edge headless, subst T:). Nutzer erlaubt für diesen Test SSH in die
  VM „test“ über die Knöpfe der Übersicht. Test-Konfiguration vorübergehend: ReadOnlyMode false, neues
  Zufalls-Testpasswort für admin (nur als Hash in der Test-Konfiguration; Klartext nur in der Scratchpad-Datei) – Backup
  der Original-Konfiguration im Scratchpad, nach dem Test zurück.
  Firewall-Abfrage „Windows PowerShell 5.1“ auf dem Desktop gesehen: vermutlich durch die Fehlerprobe
  „lauscht auf allen Adressen“ (IPAddress::Any) ausgelöst; nicht weggeklickt (Entscheidung des Nutzers).
- **Plan nach v0.3.9 (Nutzer 2026-12-17 „ok“):**
  1. v0.4.0 „Stick verwalten“: `Stick-verwalten.cmd` auf TCDATA öffnet Builder im Verwaltungsmodus: Aktualisieren
     (neuestes Release von GitHub, Prüfsumme; Reports/Schlüssel/Einstellungen bleiben), Einstellungen ändern
     (vorbelegt vom Stick, Passwörter bleiben ohne Neueingabe), Sichern (verschlüsselt, enthält Schlüssel),
     Wiederherstellen/Neubau aus Sicherung; neue Xubuntu-Version → Neubau mit Einstellungen anbieten; Builder-Kopie
     auf dem Stick (offline). Gilt nur für künftige Installationen.
  2. v0.4.1 Bildschirmfreigabe: x11vnc nur auf localhost, durch SSH getunnelt, Knopf „Bildschirm“ in der Übersicht;
     Viewer prüfen, sonst TigerVNC-Viewer (Einzeldatei, Prüfsumme, ohne Admin) nachladen; beim Stick-Bau wählbar:
     an/aus, „Nutzer muss zustimmen“; Standard: Maus und Tastatur übernehmen (Nutzer 2026-12-17: „nur zusehen ist müll“), „nur zusehen“ nur als zusätzliche Option; sparsame Darstellung (wenige
     Farben, starke Kompression); sichtbarer Hinweis am Gerät, solange jemand zusieht.
- **v0.3.9 VM-Test (2026-12-17):** UEFI+SB, FreeRDP, Nur-Lesen aus. Stick-Bau rc=0 (Uebersicht.cmd auf TCDATA,
  .ps1 in payload\windows, Hash identisch), Installation ERFOLGREICH (Builder v0.3.9). Übersicht vom Stick gestartet
  (Browser, 1 Gerät, erreichbar). Verbinden: SSH ohne Host-Key-Rückfrage, temporärer Schlüssel gelöscht. Updates:
  sudo-Passwort, apt ok (alter Kernel entfernt), „j“ → Neustart → Kiosk. Danach am Gerät `thinclient-readonly on`
  + Neustart (damit am Gerät getestet) → Updates verweigert (Code 3). Log-Seite ok. Korrektur danach: „1 Gerät“
  (Singular). Bilder: docs/bilder/uebersicht.png (Demo), test-uebersicht.png (echter Lauf, IP/Name ersetzt).
  Aufgeräumt: VM zurückgesetzt, Stick abgezogen, Test-Konfiguration zurück (Nur-Lesen an, altes Passwort),
  Testpasswort und Report-Kopie gelöscht. Firewall-Abfrage auf dem Desktop weiter offen (Nutzer entscheidet).
- **v0.3.9 veröffentlicht (2026-12-17, Nutzer: „jetzt releasen, Testergebnisse nachreichen“):** Commit 7c20bed,
  Release v0.3.9 (Vorabversion, ZIP 61 Dateien, SHA-256 laut API = lokal). Test-PrivateData `-History`: erlaubte
  Zeilen (lokale Liste) gelten jetzt auch im Verlauf (vorher meldete jeder Stand ab cde38f9 die Kontaktzeile);
  `-History -Online` danach OK. Shell-Tests vor dem Release: diag-logs 76, helpers 141, hostname 16,
  install-end 49, kiosk 104 OK; late-sim 440 OK (nach dem Release fertig).
- **v0.4.0 „Stick verwalten“ (2026-12-17, Nutzer „ja leg los“), Stand: Code + Tests + Doku fertig, VM-Test offen, nicht committet.**
  - Builder: `-Manage [-DataRoot]` (Fenster `Show-TcManageGui`: Einstellungen ändern, Nach Updates suchen,
    Sichern, Wiederherstellen, Neu bauen), `-ApplyTo <Laufwerk>` (ohne Fenster, Schnittstelle zwischen Versionen,
    nur mit Adminrechten). Build-Fenster: Knöpfe „Vorhandenen Stick verwalten …“, „Aus Sicherung laden …“;
    `Show-TcGui -Stick` = Einstellungen ändern (vorbelegt, leere Passwortfelder behalten Hash/RDP-Base64).
  - Gemeinsam für Bau und Verwalten: `Write-TcBootFiles`, `Write-TcDataFiles` (Skript-Ordner vorher geleert,
    Cisco behalten/ersetzen/entfernen, `builder\`-Kopie, `Stick-verwalten.cmd`), `Read-TcStickSettings`,
    `Get-TcCfgHashes`. Boot-Partition: `Mount-TcBootPartition` (Add-PartitionAccessPath, sonst Typ 0x0C +
    assign; Markierung tcboot-<Build-ID> Pflicht), `Dismount-TcBootPartition` (Typ zurück 0xEF, MBR-Prüfung).
  - Sicherung `.tcbak`: AES-256-CBC + HMAC-SHA256, PBKDF2-SHA256 600 000 Runden, feste Pfadliste.
  - Bau vom Ziel-Stick (builder\ auf dem Stick): Programm wird vor dem Löschen nach %TEMP% kopiert.
  - Tests: neu `tests/Test-StickVerwalten.ps1` (87 OK, PS 5.1 + 7); Test-BuildFunctions (Version 0.4.0),
    Test-Uebersicht (Kopierprüfung angepasst), Readme, PrivateData, StartCmd, ConnectCmd grün.
  - Echter v0.3.9-Stick (ohne Admin geprüft): Einstellungen richtig gelesen, Sicherung byte-gleich zurück (39 Dateien).
  - Bild `docs/bilder/stick-verwalten.png` (Platzhalter, per DrawToBitmap gerendert). Doku: HANDBUCH, SICHERHEIT,
    GLOSSAR, ARCHITEKTUR, CHANGELOG, README (Neu-Zeile, „Was es kann“ Zeile 2 erweitert, Galerie 4. Bild).
  - Fehler von mir: `sed -i` auf tools/New-ReleaseZip.ps1 (CRLF→LF) – sofort repariert (BOM+CRLF, nur Zielzeile geändert).
  - **Offen:** VM-Test mit Adminrechten. Dafür ein Testskript der lokalen Testumgebung (Modi apply|settings|restore|rebuild,
    rebuild mit der Programmkopie auf dem Stick) geschrieben; das Einhängen in die geplante Aufgabe
    wurde von der Rechteprüfung blockiert → Nutzer muss es erlauben. Test-Stick am Windows-PC (v0.3.9-Stand).
    Danach: apply (v0.3.9 → v0.4.0), settings, restore, rebuild, Installation vom verwalteten Stick, TESTS.md,
    Release; Update-TcBuilder erst nach dem v0.4.0-Release prüfbar (direkt aufrufen).
- **v0.4.0 erweitert und getestet (2026-12-17, Nutzer im Lauf: Anzeige, „Updates später“ als Standard, Nur-Lesen
  und RDP über die Übersicht; „mach einen Pre-Release und reiche die Tests nach … das machen wir jetzt immer so“):**
  - VM-Test Stick verwalten (per geplanter Aufgabe der lokalen Testumgebung, Nutzer „ok“): apply
    (v0.3.9 → v0.4.0), settings, restore, rebuild (vom Programm auf dem Stick, 39 Reports per Prüfsumme gleich),
    inspect – alle rc=0, MBR OK. Fehler gefunden und behoben: Boot-Partition behielt Laufwerksbuchstaben
    (diskpart `remove … noerr` ohne Wirkung) → `Dismount-TcBootPartition` neu, `Mount` blendet auch vorhandene aus.
  - Installation vom verwalteten Stick (UEFI+SB): Report Builder v0.4.0, Einstellung angekommen.
  - Neu: Fortschrittsanzeige (`progress.sh`, VT 8, Schritt 1–6 aus dem Subiquity-Log) statt Live-Desktop.
    Fehler am Gerät gefunden (Nutzer): Drehzeichen „\“ + `%b` zeigte `\033[K` → `printf %s`, Test ergänzt.
  - Neu: `TC_INSTALL_UPDATES` (Builder-Haken, Standard aus; alte Sticks ohne Schlüssel = true). Sperre per
    `Unattended-Upgrade::Package-Blacklist ".*"` in /target ab Schritt 4, `late.sh` entfernt sie zuerst.
    VM: 13 statt 18,5 min, Update-Schritt 3 s. Belege in RECHERCHE.md.
  - Neu: Übersicht Knöpfe **Nur-Lesen** und **RDP**; **Updates** bei Nur-Lesen bietet Ausschalten + Neustart an.
    `thinclient-rdp` (am Gerät, schreibt im Nur-Lesen-Modus auch auf /run/rootfsbase; Nutzer wählte „direkt, 1 Neustart“).
  - Doku: HANDBUCH, INSTALLATION, SICHERHEIT, GLOSSAR, ARCHITEKTUR, RECHERCHE, VM-TEST, CHANGELOG, TESTS (Bild
    test-fortschritt.png, Name ersetzt).
  - **Offen (nach dem Pre-Release nachreichen):** Knöpfe RDP und Nur-Lesen am echten Gerät (VM test), Update-TcBuilder
    gegen das Release. **Nächstes Release v0.4.1: mehrere RDP-Verbindungen zur Auswahl** (Nutzer-Wunsch), danach VNC.
- **v0.4.0 Pre-Release veröffentlicht (2026-12-17), Tests nachgereicht:** Commit 09a8705, Release v0.4.0
  (Vorabversion; GitHub antwortete zweimal mit HTTP 500, Entwurf danach vervollständigt, ZIP 66 Dateien,
  SHA-256 laut API = lokal). VM-Test der Übersichts-Knöpfe am frisch installierten Gerät (Installation 15 min,
  ohne Updates): RDP (automatische Anmeldung → Windows-Sitzung ohne Dialog), Nur-Lesen an, RDP bei Nur-Lesen
  (bleibt nach Neustart, auch in /run/rootfsbase), Updates bei Nur-Lesen (n/j), Updates 391 Pakete, Nur-Lesen
  wieder an → alles OK. Erkenntnis für Testtreiber: sudo verwirft vorab getippte Eingaben (TCSAFLUSH), Zeilen
  deshalb einzeln mit Pause schicken. Admin-Testpasswort auf dem Stick danach durch den Original-Hash ersetzt.
  Offen: Update-TcBuilder gegen das Release; v0.4.1 mehrere RDP-Verbindungen; danach VNC.
- **Nach Updates suchen gegen das Release v0.4.0 geprüft (2026-12-17, ohne Adminrechte):** Get-TcUpdateInfo meldet
  „aktuell“ (Programm v0.4.0) bzw. „-> NEUER“ (simuliert v0.3.9); Download der Release-ZIP, SHA-256 = API-Digest,
  manipulierte Datei erkannt, SelfTest des heruntergeladenen Builders rc=0. Der Schreibschritt (-ApplyTo als Admin)
  ist derselbe Code wie im VM-Test „apply“; ein eigener Admin-Modus dafür wurde nicht angelegt (bräuchte OK des
  Nutzers). Testreste (Sicherungsdateien, Passwortdateien) gelöscht. Auf dem Stick liegt noch der Report-Ordner
  des abgebrochenen Laufs (-2, Status LAEUFT) – Nutzer entscheidet.
- **v0.4.1 „Mehrere RDP-Verbindungen“ – Entscheidungen des Nutzers (2026-12-17):**
  Auswahl: „Liste vor jeder Anmeldung“ (nach Start und nach jedem Abmelden; bei nur einer Verbindung keine Liste).
  Je Verbindung: „Alles inkl. mehrerer Passwörter“ (Name, Server, Domäne, Anmeldeart, Benutzer, Zertifikat,
  automatische Anmeldung mit eigenem Passwort je Verbindung; Risiko: mehrere Windows-Passwörter Base64 am Gerät).
  Report-Ordner des abgebrochenen Testlaufs (-2) auf dem Stick gelöscht (Nutzer „Ok“).
- **v0.4.1 „Mehrere RDP-Verbindungen“ umgesetzt (2026-12-17):**
  - Gerät: `kiosk.sh` (choose_connection/use_connection, zenity --list, Dateien je Verbindung), `late.sh`
    (TC_RDP_NAME/COUNT/TC_RDP<n>_* ins Ziel, rdp-autologin-<n>, Report-Zeilen), `common.sh` (check_secrets
    sucht alle rdp-autologin*), `thinclient-persist` (rdp-benutzer-<n>), `thinclient-rdp` (list, add, -n N,
    remove mit Aufrücken, set name; client-Prüfung über alle Verbindungen).
  - Builder: Get-TcRdpExtra/Get-TcRdpConnections/New-TcRdpConnLines, Test-TcConfig je Verbindung („Verbindung n: …“,
    bei einer Verbindung Meldungen wie bisher), Get-TcCfgHashes (Base64 je Verbindung), Write-TcDataFiles
    (rdp-autologin-<n>), Read-TcStickSettings (-ExtraB64), Sicherung (rdp-autologin-[2-9]), Fenster: Auswahl
    Verbindung + Neu/Entfernen + Name, Info im Verwaltungsfenster. Version 0.4.1.
  - **Fehler aus v0.4.0 behoben:** Fenster „Einstellungen ändern“/„Aus Sicherung laden“ übernahm die bisherigen
    Hashes nicht ($script:TcKeep gesetzt, aber nie benutzt) → `Merge-TcKeptSecrets`, Test ergänzt.
  - Übersicht: RDP-Menü mit w/n/x/9; neue Verbindung nur, wenn der Kiosk des Geräts TC_RDP_COUNT kennt.
  - Tests: kiosk 200 (+60), late-sim 473 (+21), StickVerwalten +31, Uebersicht +5.
  - Fehler von mir: perl-Ersetzung beschädigte thinclient-persist.sh (aus Git wiederhergestellt);
    `sed -i` auf Build-ThinClientStick.ps1 (Regelverstoß) – BOM geprüft, Zeilenenden auf CRLF normalisiert.
  - **Offen (nach dem Pre-Release):** VM-Test mit 2 Verbindungen (Liste, auto je Verbindung, Nur-Lesen),
    Screenshot der Auswahlliste.
- **v0.4.1 Pre-Release veröffentlicht (2026-12-17), VM-Test nachgereicht:** Stick per Einstellungen ändern auf
  2 Verbindungen (1 merken, 2 automatisch), Installation 16 min, Report mit beiden. Auswahlliste erscheint,
  Verbindung 2 ohne Dialog in Windows, nach Abmelden Liste wieder, Verbindung 1 Anmeldedialog mit Namen im
  Titel, Abbrechen → Liste. Screenshot docs/bilder/test-auswahlliste.png (IP ersetzt). VMs gestoppt.
  Nicht am Gerät getestet: Nur-Lesen mit mehreren Verbindungen, Knopf RDP mit w/n/x.
  Test-Stick danach wieder auf 1 Verbindung (Benutzername merken), rdp-autologin-2 gelöscht.
- **installation.gif neu (2026-12-17):** 78 s, 960x540, 0,54 MB. Fenster v0.4.1 gerendert (zwei Verbindungen
  Buchhaltung/Lager mit Neu), Log-Zeilen wie 2026-12-11 (nur Versionszeile v0.4.1), Fortschrittsanzeige
  (test-fortschritt.png) statt alter Installationsansicht, „ca. 15 Minuten“, Ablaufbild mit Auswahlliste, am Ende
  Auswahlliste aus dem v0.4.1-Test (Zeilen mit Platzhaltern überdeckt). Standbild installation.png = Ablaufbild.
  Skripte im Scratchpad: gif\render-gui2.ps1, gif\compose2.ps1. Nächster Schritt: Nur-Lesen mit mehreren
  Verbindungen am Gerät, dann VNC.
- **Nur-Lesen mit mehreren Verbindungen am Gerät getestet (2026-12-17), zwei Fehler gefunden → v0.4.2:**
  (1) Knopf RDP der Übersicht: ssh-Befehlszeile > 32767 Zeichen (Werkzeug eingebettet, doppelt Base64) →
  ssh startet nicht. Behoben mit New-TcRemoteCommand (gzip + Base64, jetzt ca. 13 600 Zeichen), Test auf
  < 20 000 Zeichen. (2) thinclient-rdp remove/add: gemerkter Benutzer (~user/.config/thinclient/rdp-benutzer[-n])
  blieb liegen und rückte nicht mit → shift_file/ufile, im Nur-Lesen auch unter /run/rootfsbase; 6 neue Kiosk-Tests.
  Am Gerät nach der Korrektur bestätigt. Bild docs/bilder/test-nurlesen-gemerkt.png (IP/Benutzer ersetzt).
  Test-Stick zurückgesetzt (Original-Admin-Hash geprüft, 1 Verbindung, Nur-Lesen aus), Testpasswort gelöscht,
  VMs gestoppt. Nächster Schritt: VNC.
- **Fernwartung (VNC) umgesetzt, v0.4.3 (2026-12-17):** Auftraggeber: „VNC standardmäßig an und Nutzer muss
  zustimmen auch standardmäßig an aber alles wählbar und im Nachhinein änderbar über die Verwaltung“.
  Neu: src/payload/scripts/thinclient-vnc.sh (status/on/off/consent/session; X0tigervnc aus
  tigervnc-scraping-server nur auf 127.0.0.1, ohne VNC-Passwort, nur je Sitzung; Zustimmung per zenity 60 s,
  Hinweis per zenity-Benachrichtigung, Protokoll logger -t thinclient-vnc). conf TC_VNC/TC_VNC_CONSENT (fehlt =
  an), Builder-GUI zwei Haken, Stick verwalten, Paket immer installiert, late.sh installiert Werkzeug + Report-Zeile.
  Übersicht: Knopf „Bildschirm“ (Aktion screen): ssh -L <freier Port>:127.0.0.1:5900, Wächter startet den
  TigerVNC-Viewer 1.16.2 sobald „RFB “ antwortet; Viewer wird von SourceForge geladen, SHA-256 fest
  (58396D99…FAD9, Authenticode gültig). Tests: test-vnc.sh 53, late-sim (4 Fälle), StickVerwalten, Uebersicht.
  **Am Gerät noch nicht getestet** (nachreichen): Zustimmungsfenster und Hinweis über Vollbild-FreeRDP,
  Viewer-Verbindung, Ende beim Schließen, Nachinstallation auf v0.4.2-Gerät.
- **Fernwartung am Gerät getestet (2026-12-17), drei Fehler → v0.4.4:** Stick (Test-Admin-Passwort) mit v0.4.3,
  Test-VM frisch installiert, Windows-Sitzung im Vollbild, Knopf Bildschirm per Testtreiber (knopf-test.ps1 -Action
  screen, gleiche Skripte/Tunnel/Wächter). OK: Viewer-Download mit SHA-256, Zustimmungsfenster über Vollbild-RDP,
  Tunnel (eine Verbindung von 127.0.0.1, Server nur localhost), Ablehnen, z/e im Menü, Journal-Einträge.
  Behoben: (1) Viewer stellte Auflösung auf 800x600 (X0tigervnc nimmt SetDesktopSize an) → Server
  -AcceptSetDesktopSize=0, Viewer -RemoteResize=0. (2) zenity --notification endet sofort, kein Hinweis →
  notify-send -p -u critical auf dem Session-Bus von user, Ende per gdbus CloseNotification. (3) Viewer schließen
  → Wächter startete ihn neu, Sitzung lief weiter (Prüfverbindungen setzten auch MaxDisconnectionTime zurück) →
  thinclient-vnc erkennt geschlossenen Viewer (ss, 2 Prüfungen da / 3 weg), Wächter pausiert 12 s. Alles danach am
  Gerät bestätigt. Bilder test-vnc-zustimmung.jpg / test-vnc-aktiv.jpg (Ausschnitt ohne Leisten = ohne IP/Wetter).
  Nicht am Gerät: ohne Zustimmung, Nachinstallation auf älterem Gerät. Viewer kommt unter Windows evtl. nicht nach vorn.
- **v0.4.4 als Pre-Release veröffentlicht (2026-12-17):** Commit e84acc1, ZIP sha256 ceecfe92…970f (71 Dateien),
  Digest auf GitHub geprüft, Test-PrivateData -History -Online OK. v0.4.3-Release-Text mit „Bekannte Fehler“ → v0.4.4.
  Test-Stick zurückgesetzt (Original-Admin-Hash geprüft, Stand v0.4.4, 1 Verbindung, Nur-Lesen aus, VNC an mit
  Zustimmung), Testpasswort gelöscht, Test-VMs gestoppt. Nächster Schritt: Feld-Thin-Client (Fotos vom
  Auftraggeber abwarten).
- **v0.4.5 Rückfrage vor dem Löschen (2026-12-18):** Anlass: Auftraggeber fand an der Test-VM das
  admin-Passwort nicht (VM war noch mit dem Zufalls-Testpasswort installiert – Fehler im Aufräumen nach v0.4.4)
  und: „beim deployment also stick bleibt im rechner stecken … wir müssen auf eine benutzer eingabe warten“.
  Entscheidungen Auftraggeber: Code nur, wenn die Platte nicht leer ist; Standard an, wählbar beim Bau und in
  „Stick verwalten“; nach „NEU INSTALLIEREN“ im GRUB-Menü kein zweites Mal fragen; Schutz für installierte Geräte
  bleibt Standard an. Umgesetzt: common.sh disk_content/reinstall_chosen/tc_random_code/confirm_wipe/abort_no_wipe,
  early.sh Block „Zielplatte pruefen“ (vor Hostname-Reservierung, nie Exit 0 ohne Code), grub.cfg
  tc.reinstall=1 nur im NEU-INSTALLIEREN-Eintrag, conf TC_WIPE_CONFIRM (WipeConfirm, Test-TcFlagOn), GUI-Haken mit
  Warnung beim Abwählen, Hinweis zum admin-Passwort unter den Passwortfeldern. Tests: test-wipe-confirm.sh (43),
  StickVerwalten 3d, BuildFunctions (grub). VM-Test: Code-Abfrage, Enter zählt nicht, 3x falsch → Abbruch,
  ausgeschaltet, Platte unverändert, Vermerk abgebrochen.txt; richtiger Code → Installation ohne Countdown.
  Kein GRUB-Passwort am Gerät; Startmenü über die Testumgebung nicht erreichbar (GRUB-Weg nicht getestet, so dokumentiert).
  Danach: Auftraggeber-Paket „portables Verwaltungstool“ (3 Phasen) – vorher Versionsnummern klären.
  Zweiter VM-Lauf: Schutz wieder an, GRUB-Menü → NEU INSTALLIEREN → kein Code, Countdown, ERFOLGREICH. Test-Stick:
  v0.4.5, Schutz an, Rückfrage an, Original-Admin-Hash (Gerät damit installiert), abgebrochen.txt gelöscht,
  Test-VMs aus.
- **v0.4.5 als Pre-Release veröffentlicht (2026-12-18):** Commit 6745784, ZIP sha256 baf8e550…172f (72 Dateien),
  Digest auf GitHub geprüft, Test-PrivateData -History -Online OK. Nächster Schritt: Auftraggeber-Paket
  „portables Verwaltungstool“ (3 Phasen); zuerst Bestand lesen und Versionsnummern klären (v0.4.0 ist vergeben).
- **v0.5.0 ThinClientManager, Phase 1 (2026-12-18):** Auftrag „portables Verwaltungstool“ in 3 Phasen, nach
  jeder Phase Tests, Doku, STATUS, Pre-Release, Bericht, dann STOPP bis OK. Entscheidungen Auftraggeber:
  Versionen Phase 1 = v0.5.0, Phase 2 = v0.6.0 (Tresor, Inventar, Import, SSH), Phase 3 = v0.7.0 (Sync,
  Backup); Stick-verwalten.cmd und Übersicht auf dem Stick bleiben, gleicher Code. THIRD-PARTY: bestehende
  THIRD_PARTY_NOTICES.md weitergeführt (keine zweite Datei). Umgesetzt:
  - `ThinClientManager.ps1` (Reiter Sticks = Show-TcManageGui -Container, Thin Clients = Reports der Sticks
    + Start-TcRunner, Verbindungen = data\connections.json ohne Passwörter, Backup, Einstellungen =
    settings.json + Selbstaktualisierung zentral/GitHub mit Save-TcRelease), `src/manager/Start.cmd`.
  - Build-Skript: `-Library`, `-Worker`, Test-TcAdmin, Invoke-TcElevated/Invoke-TcWorker (Auftrag ohne
    Klartext via ConvertTo-TcWorkerCfg, Ordner nur Benutzer+Admins), Hooks in Invoke-TcBuild/-StickUpdate/
    -Rebuild/-BuildFromBackup und Update-TcBuilder; Fenster ohne Selbst-Erhöhung; portable Pfade (tools\,
    data\logs); Show-TcGui -Preset.
  - **Fehler gefunden und behoben:** seit v0.4.0 fehlten im Fenster die Zweige für einen NEUEN Stick (und aus
    Sicherung) – Klick auf „Stick erstellen“ startete nichts (nur `$Stick`-Zweig). Test ergänzt.
  - Release-ZIP jetzt `ThinClientManager\{Start.cmd,app,tools,data}`; schnellstart entpackt je Version in
    eigenen Ordner und startet Start.cmd.
  - Tests: Test-Manager.ps1 (76 OK, auch UNC über \\localhost\C$), alle anderen grün (PS 5.1 und 7).
  - Nicht geprüft: echte UAC-Abfrage, Stick-Bau über den Manager, Installation damit (Auftraggeber bitten).
- **v0.5.0 als Pre-Release veröffentlicht (2026-12-18):** Commits f20fadc + 1494eec (PSModulePath-Fix für .cmd aus
  PowerShell 7), ZIP sha256 f0022239…5633 (79 Dateien, Ordner ThinClientManager\), Digest auf GitHub geprüft,
  Test-PrivateData -History -Online OK. Live gegen GitHub: Save-TcRelease lädt v0.5.0, Prüfsumme OK, app\ erkannt.
  **STOPP: Auf OK des Auftraggebers warten**, dann Phase 2 (v0.6.0). Offen bis dahin: echte UAC-Abfrage und
  Stick-Bau über den ThinClientManager (Auftraggeber bitten oder gemeinsam testen).
- **v0.6.0 ThinClientManager, Phase 2 (2026-12-18, OK des Auftraggebers: „ok“):** Tresor (KeePassXC 2.8.0,
  keepassxc-cli, Master-Passwort nur per stdin, VC-Laufzeit aus vc_redist.x64.exe entpackt, weil auf dem PC
  nicht installiert und ohne Adminrechte), Inventar `data\clients\`, Import vom Stick mit Prüfung vor dem
  Löschen, Status/Logs per SSH (Schlüssel aus dem Tresor in `%TEMP%\tc-key-<guid>`), Passwörter je Gerät,
  Verbindungs-Passwort im Tresor. Win32-OpenSSH 10.4.0.0p1 als Ersatz, wenn ssh.exe fehlt.
  Tests: Test-Manager Abschnitte 8–12 (122 OK). Gegen Test-VM geprüft: Status (8 s), Logs (1 s), nicht
  erreichbar (6 s). Nicht geprüft: interaktives SSH-Fenster aus dem Tresor von Hand, Entsperr-Dialoge durch
  einen Menschen, Win32-OpenSSH-Fallback auf einem PC ohne OpenSSH.
  Achtung: Der echte Test-Stick (F:) hat Reports mit privaten Schlüsseln; startet der Auftraggeber den
  ThinClientManager, bietet er die Übernahme an (dann werden die Schlüssel auf dem Stick gelöscht).
  Doku-Bild `docs/bilder/manager-tresor.png` aus Beispieldaten (über `subst T:` erzeugt, kein lokaler Pfad).
  **Veröffentlicht als Pre-Release v0.6.0** (Commit 807b6bf, ZIP sha256 abfc32c4…8706, 80 Dateien, Digest auf GitHub
  geprüft, Test-PrivateData -History -Online OK).
  Danach: **STOPP**, Bericht, auf OK für Phase 3 (v0.7.0) warten. Anschließend wartet der Auftrag
  „GitHub-Auftritt nach Standard – nicht destruktiv“ (Schritt 1 Bestandsaufnahme, dann Haltepunkt; keine
  Version, kein Release in diesem Auftrag).
- **GitHub-Auftritt (2026-12-18, ohne Version):** Schritt 1 Bestandsaufnahme erledigt; Entscheidungen des Auftraggebers
  in `docs/GITHUB-RULES.md` Abschnitt B (Hauptsprache Deutsch, Englisch in `README.en.md` und `docs/en/`, ganze
  Benutzer-Doku zweisprachig außer STATUS/ANFORDERUNGEN/RECHERCHE; Nutzensatz A; Logo zurückgestellt; 3 Links;
  Warnzeile bleibt; keine Discussions; Wiki aus, Website, Topics). Schritt 2 (Regeln, CONTRIBUTING, CLAUDE.md) erledigt.
  Weiter: Schritt 3 Doku (Übersetzung, SECURITY.md, VERSION, Glossar EN), Schritt 4 README und Bilder (Haltepunkt
  vor dem Hauptbild), Schritt 5 Vorlagen und Test, Schritt 6 Repo-Kopf. Danach Phase 3 (v0.7.0) nach OK.
  Schritt 3 erledigt: ganze Benutzer-Doku englisch unter `docs/en/` (Startseite, Installation, VM-Test, Handbuch→MANUAL,
  Fehlerbehebung→TROUBLESHOOTING, Glossar→GLOSSARY, Architektur→ARCHITECTURE, Sicherheit→SECURITY, Tests), deutsche Seiten
  mit Link „English“; neue `SECURITY.md` (Meldeweg, Versionen, Ports an der Test-VM mit `ss -tuln` geprüft: 22/tcp SSH,
  5353/udp mDNS im Netz, sonst nur lokal) und `VERSION`; Schnellweg (ein Befehl) aus dem README in INSTALLATION.md.
  **Anleitungsfehler (gemeldet, Code nicht geändert):** Der Ein-Befehl-Weg bricht in PowerShell 7 ab („Get-FileHash
  nicht erkannt“, PSModulePath von pwsh wird an powershell.exe 5.1 vererbt). In der Anleitung vermerkt; Codekorrektur in
  `schnellstart.ps1` mit v0.7.0. Aus cmd/Windows PowerShell in leerem Benutzerordner geprüft: Download, Prüfsumme,
  Entpacken, ThinClientManager startet. Frischer Klon: Test-BuildFunctions/ConnectCmd/StartCmd grün. Nicht prüfbar hier:
  Hyper-V-Befehle aus VM-TEST.md, Stick-Bau mit Adminrechten.
  Schritt 4 (ohne Hauptbild): `README.md` (DE) und `README.en.md` (EN) nach Regel 2: 3 Links (Installation · Doku ·
  Sprache), Warnzeile, 8 neue Punkte, Galerie 2x2 mit 960x540 (Remmina als WebP, Einrichtung als Standbild mit Link zur
  78-s-Animation in der Installation, Auswahlliste, ThinClientManager); Übersichtsseite nur noch im Handbuch.
  Bildwerkzeug `tools/medien/New-Galerie.ps1` (libwebp 1.6.0 zur Laufzeit, SHA-256 fest, Google-Signatur geprüft).
  Hauptbild vorerst die bisherige Anmeldung (jetzt WebP). **Haltepunkt Hauptbild:** alle gefundenen freien Raumfotos
  zeigen Marken (Apple, Dell); Auftraggeber entscheidet: Logo überdecken, eigenes Foto oder ohne Raumfoto.
  Schritt 5: Issue-Formulare `fehler.yml`/`wunsch.yml`/`config.yml` (zweisprachig, Warnung vor Geheimnissen), PR-Vorlage,
  `tests/Test-Readme.ps1` prüft jetzt beide READMEs (mit Erlaubnis des Auftraggebers umgebaut), neuer Workflow
  `.github/workflows/tests.yml` (Windows, nur Lesen, README-Test), Tests-Badge.
  Schritt 6: Repo-Kopf gesetzt (Website = docs/README.md, 9 Topics, Wiki aus; Beschreibung unverändert = Nutzensatz A;
  Discussions bleiben aus; Private vulnerability reporting war schon an). Social Preview `tools/medien/social-preview.png`
  (1280x640, `New-SocialPreview.ps1`) muss der Auftraggeber in Settings → Social preview hochladen (keine API).
  Workflow Tests auf GitHub grün. Offen: Hauptbild (Entscheidung Raumfoto), danach Phase 3 (v0.7.0) inkl. Korrektur
  `schnellstart.ps1` für PowerShell 7.
  Logo: Entwurf C „Vom Stick zum Gerät“ gewählt (2026-12-18), `docs/bilder/logo-hell.svg`/`logo-dunkel.svg` oben in
  beiden READMEs; Test-Readme prüft es; Social Preview mit Logo neu erzeugt (Hochladen durch den Auftraggeber).
  Hauptbild (2026-12-18): Variante V2 freigegeben, `docs/bilder/hauptbild-v0.6.0.jpg` (Raumfoto CC0 „Clean minimalist
  office“, Apple-Logo überdeckt, Screenshot `anmeldung.png`), Prüfwerte `docs/bilder/v0.6.0-pruefung.json`, Quelle in
  `docs/bilder/LIZENZEN.md` und THIRD_PARTY_NOTICES. Werkzeug `tools/medien/New-Hauptbild.ps1`. Regel „Logos immer
  überdecken“ in GITHUB-RULES (DE/EN). Bisherige Anmelde-Animation ins Handbuch (DE/EN) verschoben. Offen: Winter-Foto
  ohne Marken mit ≥ 40 % Bildschirmanteil fehlt noch (V1 hatte 38 %).
  Hauptbild neu (2026-12-18, Auftraggeber: „realistische Thin-Client-Bilder“, „v2 nah“, „das gif laufen … vom boot bis
  zum desktop“, „windows logos müssen weg … verpixeln“, Animation als Grundregel je Release): Foto CC0 „NComputing L300
  thin client“, Logos an Monitor/Tastatur/Maus/Gerät überdeckt; im Monitor `anmeldung.gif` mit verpixelten Windows-
  und Xubuntu-Logos. `hauptbild-v0.6.0.webp` (8,8 s) + Standbild `.jpg`; iMac-Bild ersetzt. Test-Readme prüft
  „Hauptbild ist animiert“. Regeln (DE/EN) ergänzt.
- **v0.7.0 (2026-12-18), Phase 3 des Verwaltungstools:** zentraler Ordner (`settings.json` SyncPath), Abgleich
  `Invoke-TcmSync` (Drei-Wege je Datei mit `data\sync-state.json`, Konflikte → `data\konflikte\` +
  `sync-konflikte.json`, nie still überschreiben), Sperre `sync.lock` (CreateNew, Benutzer/Rechner/Zeit/Token,
  verwaist nach 10 min), Schreiben per Temp-Datei + Umbenennen, Tresor `keepassxc-cli merge` in beide Richtungen
  (Master-Passwort-Wechsel über Merker `tresor-master-geaendert.txt`), Protokoll `audit.log` (über
  `audit-pending.log`), automatische Sicherungen `sicherungen\tcm-*.zip` (30), Sicherung/Wiederherstellung der
  Manager-Daten als `.tcbak` mit Vorschau. UI im Reiter Backup, Abfrage beim Start/Beenden (abschaltbar).
  `schnellstart.ps1`: Modulpfad von 5.1 setzen, SHA-256 per .NET (Original-Fehler hier nicht nachstellbar).
  Beim Bildschirmfoto gefundener Fehler behoben: `$K`/`$k` (PowerShell unterscheidet nicht) → Konfliktliste brach ab;
  Test „Fenster mit offenem Konflikt“ ergänzt. Tests: Test-Manager 172 OK (PS 5.1 und 7), alle anderen grün, Abgleich
  auch über `\\localhost\…`. Hauptbild `hauptbild-v0.7.0.webp`/`.jpg` (gleiches Motiv, Regel: animiert), v0.6.0 bleibt
  (letzte vier). Doku DE/EN: Handbuch/Manual, Architektur, Sicherheit, Fehlerbehebung, Glossar, Tests, Installation.
  Nicht geprüft: zwei echte PCs an Server-Netzlaufwerk, Netzabbruch während des Abgleichs, Dialoge von Hand.
  **Veröffentlicht als Pre-Release v0.7.0** (Commit d28e9d3, ZIP sha256 13255fb4…3e38, 106 Dateien, Digest auf GitHub
  geprüft, Test-PrivateData -History -Online und -Online OK). alle 8 Shell-Tests grün (late-sim lief bis kurz nach dem Release; src/ seit
  v0.6.0 unverändert). Danach: **STOPP**, Bericht an den Auftraggeber, auf OK warten.
- **v0.8.0 Fernzugang über Tailscale/Headscale (2026-12-18, Auftraggeber: Vorschlag „passt default aus und auf
  wunsch an“, Freigabe der Geräte später über den Manager).** Thin Client meldet sich auf Wunsch mit Tag
  (`tag:thinclient`, optional Kunden-Tag) im Tailnet an; aus dem Tailnet nur TCP 22 (eigene nft-Tabelle
  `inet thinclient_tailscale`, `tailscaled` nur mit Firewall und nur bei `TC_TAILSCALE=true`). Paketquelle
  pkgs.tailscale.com (resolute vorhanden, geprüft), Signaturschlüssel SHA-256 fest (Fingerprint 2596A99E…957F5868,
  gleich für noble/resolute), `unattended-upgrades` mit `origin=Tailscale`. Anmeldung schon in `late.sh` mit
  `tailscaled --tun=userspace-networking` aus dem Zielsystem (Zustand nach `/var/lib/tailscale`), sonst Dienst
  `thinclient-tailscale-join` beim Start. Key nur als Datei (`--auth-key=file:`, mit `tailscale up --help` 1.106.6
  geprüft), nach Anmeldung gelöscht; Diagnose-Logs filtern `tskey-`. Neues Skript `thinclient-tailscale`
  (status/on/off/join/enabled/info, Nur-Lesen-Modus berücksichtigt, Server-Antworten ohne eval). Stick-Fenster:
  Haken + Dialog „Tailnet …“ (Server, Tags, Key, Warnung), Sicherung/Wiederherstellung/Einstellungen ändern mit Key.
  Tests: test-tailscale.sh 52 OK (neu), test-diag-logs 77 OK, Test-StickVerwalten (neue Tailscale-Prüfungen) und alle
  anderen PS-Tests grün. Doku DE/EN: Handbuch (mit Regel-Vorlage), Sicherheit + Port-Tabelle, Architektur,
  Fehlerbehebung, Glossar, CHANGELOG, CLAUDE.md (Key-Regel). Tailnet-Regeln für den Auftraggeber lokal in
  einer eigenen Datei neben dem Repo (nicht im Repo). Admin-PC: Tailscale 1.106.6 per winget installiert und
  angemeldet (persönliches Gerät, ohne Tag).
  **Offen:** VM-Test mit Test-Tailnet (Key liegt lokal außerhalb des Repos; Erlaubnis des Auftraggebers für
  Test-Stick/Neuinstallation steht aus), Device approval im Tarif (Antwort steht aus), Headscale ungetestet.
  **Nächste Stufe v0.8.1:** ThinClientManager: Tailnet-Adresse im Inventar, Verbinden über Tailnet, Freigeben/Entfernen
  per OAuth-Client (nur Recht „Geräte“, im Tresor), Tailnet-Regeln erzeugen und kopieren.
  **Veröffentlicht als Pre-Release v0.8.0** (Commit 39378b9, ZIP sha256 10d956d7…cde97, 110 Dateien, Digest auf GitHub
  geprüft, Test-PrivateData -History -Online und -Online OK, alle 9 Shell-Tests und alle PS-Tests grün).
  **VM-Test v0.8.0 (2026-12-18, Erlaubnis des Auftraggebers):** Test-Stick mit Tailscale (tailscale.com, tag:thinclient,
  Nur-Lesen an, UEFI+SB) gebaut, VM aus „clean“ installiert. Report: „an, verbunden“ mit Tailnet-IP/Name/nodekey. Nach
  Start von Platte: Gerät im Tailnet (tagged-devices), SSH admin über Tailnet-IP mit Stick-Schlüssel und known_hosts OK,
  tailscaled + Firewall aktiv, Join-Dienst inaktiv, Key auf dem Gerät weg, nur Port 22 offen. Test-VM installiert mit
  Original-Hashes, danach gestoppt; sie ist noch im Tailnet (Auftraggeber kann sie entfernen oder für v0.8.1 lassen).
  Testkonfiguration ohne Key zurückgesetzt; der Key liegt weiter auf dem Test-Stick (gewollt). Offen: Geräte-Freigabe
  (Auftraggeber sieht nach), on/off am Gerät (braucht sudo-Passwort), Headscale.
- **v0.8.1 Tailnet im ThinClientManager (2026-12-18, Auftraggeber: Freigabe über die Verwaltungskonsole, Regeln
  „muss natürlich auch in den manager“).** Einstellungen → Tailnet: Server (leer = Tailscale), Tags, OAuth-Client-ID,
  Secret/API-Key (nur im Tresor, Eintrag `Tailnet/API-Zugang`; fehlende Gruppe wird angelegt). Reiter Thin Clients:
  „Tailnet: Status“, „Im Tailnet freigeben“, „Aus Tailnet entfernen“ (Zuordnung über nodekey aus dem Report, sonst
  Tailnet-IP, sonst eindeutiger Name; nur Geräte mit einem der Tags; Rückfrage; Protokoll). „Tailnet-Regeln erzeugen“
  (HuJSON aus den Tags, Zwischenablage, Konsole öffnen; Headscale ohne tests/ssh, autogroup:member). Erreichbarkeit
  (gemeinsam mit der Übersichtsseite): LAN-IP, Name, dann Tailnet-IP; Status-Skript mit Zeile Tailscale; Status
  speichert keine Tailnet-IP als LAN-IP. API geprüft: Tailscale-Go-Client devices.go (nodeId, nodeKey, authorized,
  addresses, tags; POST device/{id}/authorized {"authorized":true}; DELETE device/{id}), OAuth-Token
  api/v2/oauth/token (client_credentials, 1 h), Recht devices:core; Headscale v0.29.8 nodes.go (GET/DELETE
  /api/v1/node[/{nodeId}], Felder id, givenName, ipAddresses, nodeKey, online, tags), keine Freigabe, kein
  autogroup:admin. Tests: Test-Manager 201 OK (Abschnitt 10b, 29 neu, API-Attrappe), alle PS-Tests grün (auch PS 7).
  Nebenbei: Steuerzeichen in TESTS.md (DE/EN, v0.8.0-Eintrag, `t/`a aus PowerShell) korrigiert. Hauptbild v0.8.1.
  **Offen:** echter Test gegen Tailscale-API (OAuth-Client vom Auftraggeber nötig), Headscale, Geräte-Freigabe.
  **Veröffentlicht als Pre-Release v0.8.1** (Commit 37a223c, ZIP sha256 219217c9…de22d, 115 Dateien, Digest auf GitHub
  geprüft, Test-PrivateData -History -Online und -Online OK). Shell-Tests nicht neu gelaufen (src/payload unverändert).
  **Live-Test v0.8.1 gegen Tailscale (2026-12-25, Auftraggeber: „Die Tailscale Instanz ist für dich zum Testen“):**
  OAuth-Client lokal außerhalb des Repos (Datei mit `client-id:`/`client-secret:`). Test-Tresor im Scratchpad,
  Report-Ordner als Kopie importiert (Stick unverändert). Gefunden über nodekey, Erreichbarkeit über Tailnet-IP,
  Status + SSH über Tailnet OK, Freigeben (API OK), Entfernen OK (Gerät weg, Port 22 zu, Abfrage „nicht gefunden“).
  Test-VM danach gestoppt; sie ist nicht mehr im Tailnet (Auth-Key vom Stick ist im Tailnet nicht mehr gelistet,
  ein erneuter Join braucht einen neuen Key). Geräte-Freigabe im Test-Tailnet: aus (per API gelesen).
  **Befund:** Der OAuth-Client des Auftraggebers hat Scope `all` statt nur `devices:core` (Token-Antwort). Der
  Manager prüft den Scope nicht. Vorschlag an den Auftraggeber: Client mit nur Devices: Core neu anlegen; optional
  Warnung im Manager bei zu weitem Scope.
  **Offen:** Freigabe eines wartenden Geräts, Headscale, Screenshot für diesen Test.
- **v0.8.2 Warnung zu den Rechten des OAuth-Clients (2026-12-25, Auftraggeber: „mach was nötig ist und Sinn
  macht“).** `Get-TcmTailnetToken` merkt sich `scope` aus der Token-Antwort (`$script:TcmTailnetScope`),
  `Get-TcmTailnetScopeWarning`: mehr als `devices:core`/`devices:core:read` (z. B. `all`) → Warnung „mehr Rechte als
  nötig“, nur `:read` → „darf Geräte nur lesen“, leer → nichts. Warnung im Log (WARN), bei „Testen“ (Meldung +
  Dialog) und in „Tailnet: Status“/Rückfragen. Headscale ohne Scope-Prüfung. Test-Manager +4 Prüfungen, alle
  PS-Tests grün (5.1, Test-Manager auch 7), echtes Token (Scope `all`) → Warnung. Doku DE/EN: Handbuch,
  Fehlerbehebung (2 Zeilen), TESTS, CHANGELOG, README „Neu in v0.8.2“. Hauptbild v0.8.2, v0.6.0 entfernt (letzte 4:
  v0.7.0, v0.8.0, v0.8.1, v0.8.2), LIZENZEN.md auf alle Hauptbilder erweitert.
  **Veröffentlicht als Pre-Release v0.8.2** (Commit e66de98, ZIP sha256 6164922c…f50a6, 115 Dateien, Digest auf GitHub
  geprüft, Test-PrivateData -History -Online und -Online OK). Shell-Tests nicht neu gelaufen (src/payload unverändert).
  **Entscheidung Auftraggeber (2026-12-26):** Der OAuth-Client mit Scope `all` bleibt; das Test-Tailnet ist nur für
  Tests da. Die Manager-Warnung erscheint dort deshalb bei jedem Test, das ist erwartet. Für echte Kunden-Tailnets
  bleibt die Empfehlung: nur Devices: Core (Write) mit dem Thin-Client-Tag.
- **v0.8.3 Tempo (2026-12-29, Auftraggeber: Performance-Engpässe suchen, beheben, messen).** Datenbank und
  Web-Frontend gibt es nicht; geprüft wurden die Entsprechungen. Geändert: `Test-TcReach` (alle Adressen parallel,
  Vorrang bleibt), `Get-TcFields` ersetzt `Get-TcField` (Report einmal zerlegen), `Get-TcmFileHash`,
  `Copy-TcmFileAtomic`, Laufwerks-Timer ohne Netzlaufwerke, ZIP ohne Test-Screenshots und alte Hauptbilder.
  Gemessen und unauffällig gelassen: Tresor-Aufruf (77 ms), Suchfeld (69 ms bei 200 Geräten), Fensterstart, Handles.
  Bewusst nicht geändert: Der Abgleich liest weiter jede zentrale Datei für die Prüfsumme (Zeitstempel-Cache wäre
  schneller, könnte aber Änderungen übersehen); Status, Logs und Abgleich laufen im Fenster-Thread (blockieren kurz).
  Messwerte in TESTS.md, Werkzeug `tests/Bench-Manager.ps1`. Hauptbild v0.8.3, v0.7.0 entfernt.
  **Veröffentlicht als Pre-Release v0.8.3** (Commit b8c6efd, ZIP sha256 c506d688…cbd32, 96 Dateien, 2,2 MB, Digest auf
  GitHub geprüft, Test-PrivateData OK). Shell-Tests nicht neu gelaufen (src/payload unverändert).
