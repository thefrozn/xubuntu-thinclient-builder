# Architektur und Design-Entscheidungen

[English](en/ARCHITECTURE.md)

## Projektstruktur

```
ThinClientManager.ps1            Verwaltungstool (ab v0.5.0): Reiter Sticks, Thin Clients, Verbindungen,
                                 Backup, Einstellungen; lädt Build-ThinClientStick.ps1 -Library und die
                                 Übersicht als Funktionsbibliotheken (nichts doppelt)
Build-ThinClientStick.ps1        Stick-Erstellung (GUI, Download, Partitionierung, Hashes)
src/manager/Start.cmd            Startdatei des ThinClientManager (→ Wurzel des Release-Ordners)
src/autoinstall/autoinstall.yaml Autoinstall-Vorlage (Subiquity)
src/grub/grub.cfg                GRUB-Vorlage für UEFI UND Legacy-BIOS (Timeout 0, Kernel-Parameter,
                                 Schutz vor Neuinstallation)
src/grub/grub-bios.cfg           BIOS-GRUB → lädt per configfile die gemeinsame grub.cfg
src/grub/grub-bios-early.cfg     in core.img eingebettet: findet diesen Stick, setzt $prefix
src/payload/scripts/             early.sh (Platte, Hostname, Countdown), late.sh (Einrichtung, Report),
                                 progress.sh (Fortschrittsanzeige, Update-Sperre), thinclient-rdp
                                 (RDP am Gerät), error.sh (Fehlerfall), install-cisco.sh, common.sh (gemeinsame
                                 Funktionen: Logging, Diagnose-Logs, Stick-Prüfung, connect.cmd)
src/payload/kiosk/               kiosk.sh ([VPN →] RDP-Schleife), displays.sh, Firmen-PC.desktop
src/payload/xfconf/              Xfce-Einstellungen (kein Bildschirmschoner/Standby)
src/windows/                     Thin-Clients-Uebersicht.cmd/.ps1 (Übersichtsseite; .cmd → TCDATA,
                                 .ps1 → TCDATA\payload\windows; Windows-Dateien, CRLF, nur ASCII),
                                 Stick-verwalten.cmd (→ TCDATA, startet TCDATA\builder\ mit -Manage)
tests/                           Test-BuildFunctions.ps1, Test-ConnectCmd.ps1, Test-Manager.ps1, Test-StickVerwalten.ps1, Test-Uebersicht.ps1, test-diag-logs.sh,
                                 test-helpers.sh, test-hostname.sh, test-install-end.sh, test-kiosk.sh, test-vnc.sh, test-wipe-confirm.sh,
                                 test-late-sim.sh (alle ohne Admin/Root lauffähig, siehe VM-TEST.md)
docs/                            Anforderungen, Recherche (geprüfte Fakten), Architektur, Status,
                                 Fehlerbehebung, Sicherheit, VM-Test
```

## ThinClientManager (ab v0.5.0)

Release-ZIP (gebaut von `tools/New-ReleaseZip.ps1`):

```
ThinClientManager/Start.cmd      ASCII/CRLF; AllSigned-Prüfung, Unblock-File nur in app\, startet
                                 app\ThinClientManager.ps1 (-STA, Fenster ohne Konsole)
ThinClientManager/app/           Programm = Repo-Inhalt (ohne tests/ und interne Doku)
ThinClientManager/tools/         zur Laufzeit geladen: Xubuntu-ISO, GRUB, VNC-Viewer, KeePassXC, ggf. OpenSSH
                                 (feste SHA-256)
ThinClientManager/data/          connections.json, cisco\, logs\, clients\ (Inventar), clients-archiv\,
                                 tresor.kdbx (ab v0.6.0)
ThinClientManager/settings.json  SyncPath (zentraler Ordner), CheckUpdatesOnStart
```

- **Portabel:** `Get-TcPortableRoot` erkennt `app\` mit `Start.cmd` daneben. Dann gehen Cache und Logs
  nach `tools\` bzw. `data\logs\` statt nach `%LOCALAPPDATA%`. Keine Registry. Aus dem Git-Ordner
  gestartet (Entwicklung) liegen die Daten unter `%LOCALAPPDATA%\xubuntu-thinclient-builder\manager`.
- **Gemeinsamer Code:** `ThinClientManager.ps1` lädt `Build-ThinClientStick.ps1 -Library` und
  `Thin-Clients-Uebersicht.ps1` per Dot-Sourcing. Der Reiter Sticks ist `Show-TcManageGui -Container`
  (die Bedienelemente liegen in `$script:TcMg`, weil Ereignisse nach dem Ende der Funktion laufen); ein
  neuer Stick ist `Show-TcGui -Preset` mit den gewählten Verbindungen. `Stick-verwalten.cmd` und die
  Übersicht auf dem Stick bleiben und nutzen dieselben Funktionen.
- **Verbindungen:** `data\connections.json` (`Format = 1`), Felder Name, Server, Domain, Login, User,
  CertIgnore, CiscoEnabled, VpnAddress, CiscoPackage, CiscoProfile. Kein Passwortfeld
  (`Save-TcmConnections` verweigert es). Geprüft mit `Test-TcConfig` (gleiche Regeln wie der Stick-Bau).
  Cisco gilt fürs ganze Gerät: Gewählte Verbindungen mit unterschiedlichem Cisco werden abgelehnt.
  Cisco-Dateien liegen in `data\cisco\` und werden relativ gespeichert.
- **Schreiben ohne halbe Dateien:** erst `<datei>.tmp-<PID>`, dann `File.Replace`/`Move`.
- **Adminrechte nur zum Schreiben:** Die Fenster laufen ohne Adminrechte (nur `-NoGui` und `-ApplyTo`
  fordern sie beim Start an). `Invoke-TcBuild`, `Invoke-TcStickUpdate`, `Invoke-TcRebuild`,
  `Invoke-TcBuildFromBackup` und das Anwenden einer neuen Version prüfen `Test-TcAdmin` und rufen sonst
  `Invoke-TcElevated` auf:
  1. Auftragsordner `%TEMP%\tc-admin-<guid>` (ACL: Benutzer + Administratoren, nicht vererbt).
  2. `job.xml` (Clixml) mit Aufruf, Argumenten und Pfaden; Konfiguration über `ConvertTo-TcWorkerCfg`:
     `admin`/`user` als SHA-512-crypt-Hash, Windows-Passwort der automatischen Anmeldung Base64, kein
     Klartext. Netzlaufwerke werden zu UNC-Pfaden (die erhöhte Sitzung kennt sie nicht).
  3. `powershell.exe -File Build-ThinClientStick.ps1 -Worker <ordner>` mit `-Verb RunAs`, verborgen.
     Der Hilfsprozess führt den Aufruf im bekannten Runspace aus und schreibt `log.txt`,
     `progress.txt` und am Ende `result.xml`.
  4. Der Aufrufer liest Log und Fortschritt alle 300 ms in `$script:TcSync` (das Fenster bleibt
     aktuell), übernimmt Ergebnis oder Fehler und löscht den Ordner.
  UAC abgelehnt → „Adminrechte wurden nicht erteilt – am Stick wurde nichts geändert.“
  Testschalter: `TC_ELEVATE_TEST=1` (ohne RunAs), `TC_TEST_ADMIN`.
- **Selbstaktualisierung:** `Find-TcmUpdate` vergleicht `Get-TcVersion` mit
  `<SyncPath>\ThinClientManager\app\Build-ThinClientStick.ps1` und (beim Knopf oder ohne zentralen
  Ordner) mit dem neuesten GitHub-Release. GitHub: `Save-TcRelease` (gemeinsam mit „Nach Updates
  suchen“) lädt die ZIP, prüft die SHA-256 aus der GitHub-API (Pflicht) und entpackt. `Install-TcmApp`
  kopiert nach `app.neu`, prüft die Version, benennt `app` → `app.alt` und `app.neu` → `app` um,
  ersetzt `Start.cmd` und löscht `app.alt`. `data\`, `tools\`, `settings.json` bleiben. Danach Neustart.
- **Thin Clients:** Liste = Inventar (`data\clients\`) plus Reports angeschlossener Sticks, die noch
  nicht übernommen sind (`Get-TcClients` der Übersicht). Erreichbarkeit (`Test-TcReach`, 1,5 s) und
  Aktionen (`Start-TcRunner`) nur auf Knopfdruck.

### Tresor, Inventar, Import (ab v0.6.0)

- **Werkzeuge:** `$script:TcmTools` (Name, Version, URL, SHA-256, Zielordner). `Get-TcmTool` lädt über
  `Save-TcRelease` (dieselbe Prüfsummen-Logik wie die Updates) nach `tools\<name>-<version>\`.
  KeePassXC 2.8.0 braucht die Visual-C++-Laufzeit: `Add-TcmVcRuntime` sucht in `vc_redist.x64.exe` die
  eingebetteten CAB-Archive (Signatur `MSCF`), entpackt sie mit `expand.exe` (auch verschachtelt) und
  legt die `*_amd64`-DLLs neben `keepassxc-cli.exe`, nur bei gültiger Microsoft-Signatur. SSH:
  `ssh.exe` aus Windows, sonst Win32-OpenSSH (`Get-TcmSshDir`).
- **Tresor:** `data\tresor.kdbx`, nur Master-Passwort. `Invoke-TcmKpx` startet `keepassxc-cli` mit
  umgeleiteter Standardeingabe; Geheimnisse (SecureString) gehen zeilenweise als UTF-8 über stdin, nie
  als Argument. Das Master-Passwort liegt als SecureString in `$script:TcmVault` (nur im Speicher).
  Aufbau: `ThinClients/<gerät>` (Benutzer `admin`, Passwort falls eingetragen, Notizen = Fingerprints,
  Anhänge `admin_ed25519` und `known_hosts`), `ThinClients/<gerät> (user)`, `Verbindungen/<name>`
  (`/` → `_`). Anhänge werden über eine Datei im privaten Temp-Ordner exportiert, nicht über stdout:
  Windows würde dort LF in CRLF ändern. Master-Passwort ändern: `db-edit -p` (aktuelles, neues,
  neues), danach Gegenprobe.
- **Inventar:** `data\clients\<gerät>.json` (`Format = 1`: Hostname, IP, MAC, NIC, Hardware, OS,
  Bootmodus, Version, Build, InstalledAt, Result, Options, Fingerprints, KeyInVault, KeyFingerprint,
  Imported, Status, LastCheck, LastLogs) und `data\clients\<gerät>\` mit Report, Status, Logs,
  `known_hosts`, öffentlichem Schlüssel. `Save-TcmInventory` lehnt Felder mit „Password“/„PrivateKey“ ab.
- **Import** (`Find-TcmNewReports`, `Import-TcmReport`): neu = privater Schlüssel auf dem Stick oder
  Report neuer als das Inventar. Ablauf: Report lesen → Abgleich (gleicher Name mit anderer MAC oder
  älterer Report → Abbruch) → bei Neuinstallation alter Stand nach `clients-archiv\` → Dateien und JSON
  ins Inventar → Fingerprint des Stick-Schlüssels gegen den Report (`Get-TcmKeyFingerprint` liest den
  öffentlichen Teil aus dem OpenSSH-Format, Ergebnis wie `ssh-keygen -l`) → Eintrag und Anhänge in den
  Tresor → Anhang zurückexportieren, SHA-256 und Fingerprint vergleichen → erst dann
  `Remove-TcmSecretFile` (Zufallsdaten, WriteThrough, löschen) für `admin_ed25519` und `connect.cmd`,
  `UEBERNOMMEN.txt` anlegen. Jeder Fehler vorher: nichts gelöscht. Der Report-Ordner bleibt, damit der
  Stick den Gerätenamen nicht erneut vergibt.
- **Neue Sticks erkennen:** Ein Timer (3 s) vergleicht die Laufwerksliste; ändert sie sich, wird
  `Find-TcmNewReports` aufgerufen und einmal gefragt (eine abgelehnte Auswahl wird nicht erneut angeboten).
- **SSH aus dem Tresor:** `New-TcmKeyDir` → `%TEMP%\tc-key-<guid>\<gerät>\` (ACL nur Benutzer) mit
  Schlüssel und `known_hosts`. Fenster: `Start-TcRunner -RemoveDir`; die Übersicht löscht den Ordner am
  Ende, der Manager zusätzlich, sobald der Prozess beendet ist (Timer, beim Schließen, beim nächsten
  Start Reste älter als 12 h). Status/Logs: `Invoke-TcmSsh` (BatchMode, ConnectTimeout 5 s,
  StrictHostKeyChecking, HostKeyAlias = Gerätename, Gesamtzeit 40/90 s, keine Wiederholung) mit einem
  Skript ohne sudo; Ausgabe `TCSTAT name=wert` → `Status` mit Zeitstempel. Fehlschlag → nur `LastCheck`.

### Zentraler Ordner, Abgleich, Sicherung (ab v0.7.0)

- **Aufbau des zentralen Ordners:** `data\` (gleiche Struktur wie lokal: `connections.json`,
  `clients\`, `cisco\`, `tresor.kdbx`), `sync.lock`, `audit.log`, `sicherungen\`. Lokal dazu
  `data\sync-state.json` (SHA-256 je Datei beim letzten Abgleich und der Pfad des zentralen Ordners),
  `data\sync-konflikte.json`, `data\konflikte\`, `data\audit-pending.log`.
- **Erreichbarkeit:** `Test-TcmPathReachable` prüft den Pfad in einem eigenen Runspace mit 5 s
  Zeitlimit; ein nicht verbundenes Netzlaufwerk blockiert das Fenster nicht. Nicht erreichbar →
  Abbruch vor jeder Änderung.
- **Sperre:** `Enter-TcmLock` legt `sync.lock` mit `FileMode.CreateNew` an (atomar, auch über SMB);
  Inhalt JSON mit Benutzer, Rechner, Zeit (UTC), Token, PID. Belegt: bis 15 s warten, dann Meldung mit
  Benutzer und Uhrzeit. Älter als 10 min: verwaist; sie wird per Umbenennen entfernt (nur einer
  gewinnt) und neu gesetzt. `Exit-TcmLock` löscht nur mit dem eigenen Token.
- **Schreiben:** `Copy-TcmFileAtomic`: Temp-Datei neben dem Ziel (`<datei>.tmp-<zufall>`), dann
  `File.Replace` bzw. `File.Move`. Andere sehen nie eine halbe Datei.
- **Abgleich** (`Invoke-TcmSync`, Drei-Wege-Vergleich je Datei mit dem Stand aus `sync-state.json`):
  gleich → nichts; nur lokal geändert → hochladen (gelöscht → zentral löschen); nur zentral geändert →
  holen (bzw. lokal löschen); beide geändert oder ohne gemeinsamen Stand verschieden → **Konflikt**:
  lokale Datei bleibt, zentrale Kopie nach `data\konflikte\<pfad>.zentral`, Eintrag in
  `sync-konflikte.json`, der Stand dieser Datei bleibt unverändert (der nächste Abgleich meldet sie
  wieder). Gelöscht auf der einen, geändert auf der anderen Seite → die geänderte bleibt.
  `Resolve-TcmConflict` setzt den Stand so, dass der nächste Abgleich in die gewählte Richtung geht.
  Abgeglichen werden `connections.json`, `clients\**`, `cisco\**`; nicht `settings.json`, Logs,
  Temp- und Konfliktdateien.
- **Tresor** (`Invoke-TcmVaultSync`): nur auf einer Seite → kopieren; gleich → nichts; gesperrt →
  nicht abgeglichen (Meldung). Sonst Kopie des zentralen Tresors in `data\`, `keepassxc-cli merge -s
  lokal kopie`, lokale Datei zur Probe öffnen, dann nach zentral kopieren. Verschiedene
  Master-Passwörter: der Merker `data\tresor-master-geaendert.txt` (ohne Geheimnis, von
  `Set-TcmVaultMaster` angelegt) entscheidet. Mit Merker gilt das lokale (neue) Passwort: altes
  zentrales abfragen, `merge lokal zentral`. Ohne Merker gilt das zentrale: neues abfragen,
  `merge zentral lokal`, Ergebnis lokal übernehmen. Passwörter gehen wie immer nur über stdin.
- **Protokoll:** `Write-TcmAudit` hängt eine JSON-Zeile (Zeit, Benutzer, Rechner, Aktion, Objekt) an
  `data\audit-pending.log`; beim Abgleich wird sie unter der Sperre an `audit.log` angehängt. Aufrufe:
  Verbindungen speichern, Tresor-Eintrag, Master-Passwort, Import, Verbinden, Status, Logs, Abgleich,
  Konflikt, Sicherung, Wiederherstellung.
- **Automatische Sicherungen:** `New-TcmCentralSnapshot` nach jedem Abgleich mit Änderungen (und wenn
  noch keine da ist): ZIP des zentralen `data\` nach `sicherungen\tcm-<zeit>-<benutzer>.zip`
  (Temp-Name, dann umbenennen), danach bleiben die neuesten 30.
- **Sicherung der Daten** (`Save-TcmBackup`, `Get-TcmRestorePreview`, `Restore-TcmBackup`): ZIP im
  Speicher mit `manager.txt` (Kennung), `settings.json`, `data/connections.json`, `data/clients/**`,
  `data/cisco/**`, `data/tresor.kdbx`, verschlüsselt mit `Protect-TcBytes` (dasselbe Format wie die
  Stick-Sicherung). Nach dem Schreiben wird die Datei zur Probe entschlüsselt. Beim Lesen sind nur
  diese Namen erlaubt (`Test-TcmBackupEntryName`, kein `..`); eine Stick-Sicherung wird abgelehnt. Die
  Vorschau vergleicht SHA-256 je Datei (neu / ersetzt / gleich). Vor dem Zurückspielen wird der
  aktuelle Stand nach `data\vor-wiederherstellung-<zeit>.zip` gesichert; geschrieben wird je Datei per
  Temp-Datei und Ersetzen. Nichts wird gelöscht.

## Stick-Layout (MBR, seit v0.2.0; vorher GPT)

| Bereich | Typ | Dateisystem | Label | Inhalt |
|---|---|---|---|---|
| Sektor 0 (MBR) | – | – | – | GRUB-Startcode `boot.img` (Legacy-BIOS), Partitionstabelle, Datenträger-ID |
| Sektor 1 bis 1 MiB | – | – | – | GRUB `core.img` (ca. 33 KB, Legacy-BIOS) |
| Partition 1 (ab 1 MiB, **aktiv**) | `0xEF` (EFI System) | FAT32 | `TCBOOT` | Vollständiger ISO-Inhalt, eigene `boot/grub/grub.cfg`, `/autoinstall.yaml` (vom Mechanismus vorgegeben), `/tcbios` (GRUB-Module für BIOS, Lizenz) |
| Partition 2 | `0x0C` (FAT32 LBA) | FAT32 (max. 32 GB) | `TCDATA` | `/autoinstall` (Konfiguration), `/payload` (Skripte; Cisco-Paket und Profil nur mit Cisco), `/reports`, `/builder` (Kopie des Builders, seit v0.4.0), `Thin-Clients-Uebersicht.cmd`, `Stick-verwalten.cmd` |

**Warum MBR?** Ein Legacy-BIOS startet nur den Code im MBR; GPT-Datenträger kann es nicht starten.
UEFI-Firmware liest FAT32 auf MBR genauso wie auf GPT (Wechselmedien: `\EFI\BOOT\BOOTX64.EFI`).
Ein Stick für beide Modi ist deshalb MBR. Partition 1 hat den MBR-Typ `0xEF` (EFI-Systempartition,
wie vorher der GPT-Typ) und das Boot-Flag „aktiv“ – manche BIOS starten nur Datenträger mit aktiver
Partition. Windows blendet `0xEF` aus, sichtbar bleibt nur `TCDATA`.
`diskpart active` lehnt Wechselmedien ab; das Skript nimmt `Set-Partition -IsActive` und setzt das
Flag notfalls selbst im MBR (Byte `0x1BE`). Ergebnis im Test (virtueller USB-Stick): `Set-Partition` reicht.

**Warum zwei Partitionen?**
- Casper hängt das Boot-Medium unter `/cdrom` nur lesend ein, weil die Squashfs-Dateien darauf in
  Benutzung sind. Man könnte es zwar mit `remount,rw` beschreibbar machen, aber vor dem Neustart
  nicht sauber aushängen.
- Eine eigene Daten-Partition können wir frei rw einhängen und am Ende **sauber mit `umount`
  aushängen**, wie in der Anforderung verlangt.
- In Windows erscheint nur `TCDATA` mit Laufwerksbuchstaben, weil die ESP versteckt ist.
  Reports und `connect.cmd` sind also direkt erreichbar.
  Mehrere Partitionen auf Wechseldatenträgern unterstützt Windows ab 10 1703.
- **Warum FAT32 für TCDATA statt exFAT?** FAT32 kann jeder Kernel und jedes initrd sicher.
  Ob das exFAT-Modul im Live-System vorhanden ist, ist nicht geprüft.
  Windows `Format-Volume` formatiert FAT32 nur bis 32 GB, deshalb wird TCDATA höchstens 32 GB groß.

**Secure Boot:** Wir kopieren `EFI/boot/bootx64.efi` (shim, mit Microsoft UEFI CA signiert),
`grubx64.efi` (signiert von Canonical) und `mmx64.efi` unverändert. Das ist dieselbe Methode wie
der „ISO-Modus“ von Rufus. Das signierte GRUB findet seine Partition über `/.disk/info` und lädt
dann `/boot/grub/grub.cfg`. Diese Datei ist **nicht** signiert und darf geändert werden.
Für UEFI wird kein Fremdtool gebraucht. Am UEFI-Weg ändert der BIOS-Start nichts außer der
Partitionstabelle (im Test mit Secure Boot bestätigt, siehe STATUS.md).

## Legacy-BIOS-Start (seit v0.2.0)

**Ablauf:** BIOS → MBR (`boot.img`) → `core.img` (Sektor 1 ff.) → eingebettete Konfiguration sucht
`/.disk/tcboot-<Build-ID>` (genau dieser Stick, unabhängig von der BIOS-Laufwerksnummer) und setzt
`prefix=($root)/tcbios/grub` → `normal` → `/tcbios/grub/grub.cfg` → `configfile /boot/grub/grub.cfg`.
Ab hier ist alles wie bei UEFI: **dieselbe Datei**, dieselben Kernel-Parameter, derselbe Schutz.
Unterschiede innerhalb der gemeinsamen `grub.cfg` nur über `$grub_platform`:
- `pc`: `insmod part_gpt part_msdos ext2` (für die Marker-Suche; im signierten UEFI-GRUB fest
  eingebaut), kein `loadfont` (Textmodus).
- „Vom internen Datenträger starten“: UEFI `exit 1` (zurück zur Firmware, wie bisher), BIOS
  `set root=hdN` + `chainloader +1` auf die Platte, auf der der Marker gefunden wurde (`regexp` holt
  `hdN` aus z. B. `hd1,gpt2`). Startet den Bootloader des installierten Systems (grub-pc).
  `root` muss vorher auf die Platte zeigen: `chainloader` übergibt in DL die BIOS-Laufwerksnummer von
  `$root`, nicht die des Datei-Arguments (GRUB 2.12, `grub-core/loader/i386/pc/chainloader.c`:
  `drive = grub_get_root_biosnumber ()`). Mit `chainloader (hdN)+1` und `root` auf dem Stick las der
  Startcode der Platte vom Stick und blieb stehen (Proxmox-Test 2026-12-09).

**Gewählt: GNU GRUB 2.12 aus dem offiziellen Windows-Paket** (`grub-2.12-for-windows.zip`,
ftp.gnu.org). Das Build-Skript lädt es selbst, prüft eine fest hinterlegte SHA256-Prüfsumme
(`e98bf808…fdea9bd`; die GPG-Signatur des GRUB-Maintainers wurde bei der Festlegung geprüft) und
cacht es wie das ISO. Daraus: `grub-mkimage.exe` baut `core.img` (Module `biosdisk part_msdos fat
search` + eingebettete Konfiguration), `grub-bios-setup.exe` schreibt `boot.img` in den MBR (die
Partitionstabelle bleibt) und `core.img` in die Lücke vor Partition 1. Danach liest das Skript die
Sektoren zurück und prüft sie (`Test-TcBiosBootSectors`: Startcode, Zeiger auf Sektor 1, Blockliste,
core.img Byte für Byte, Partitionstabelle unverändert), nach dem Setzen des Typs `0xEF` noch einmal.
Kein Linux, kein WSL; Rohzugriff auf den Datenträger per `CreateFile` (nur der ausgewählte Stick).

Warum nicht …
- **syslinux (für Windows):** wäre ebenfalls schlank, kann aber keine Dateien auf ext4-Platten
  suchen. Der Schutz vor Endlos-Neuinstallation (Marker auf der internen Platte) wäre im BIOS-Weg
  nicht möglich gewesen, und die Kernel-Parameter hätten in einer zweiten Datei (`syslinux.cfg`)
  gestanden. Mit GRUB gibt es genau eine Konfiguration.
- **GRUB 2.14** (gleiche Version wie Ubuntu 26.04): Im offiziellen `grub-2.14-for-windows.zip`
  lehnt `grub-mkimage` das `i386-pc/kernel.img` ab („miscompiled: its start address is 0x0 instead
  of 0x9000“, am 2026-12-09 geprüft). 2.12 funktioniert. Die Version spielt keine Rolle: Der BIOS-GRUB
  bringt seine eigenen Module mit (`/tcbios/grub/i386-pc`) und startet nur den Installer-Kernel.
- **GRUB-Dateien aus dem ISO:** Das ISO enthält Module (`boot/grub/i386-pc`), aber weder
  `kernel.img`/`boot.img` noch ein Windows-Programm, das daraus `core.img` bauen könnte. Das Paket
  `grub-pc-bin` im ISO-Pool ist zstd-komprimiert, und `grub-mkimage` gibt es nur als Linux-Programm.
- **`grub-install.exe`:** erledigt dasselbe, leitet aber Gerät und Präfix selbst aus dem
  Windows-Laufwerk ab. Die Einzelschritte sind besser kontrollierbar und prüfbar.

**Lizenz:** GRUB ist GPL-3.0-or-later. Es liegt **nicht** im Repository (keine Vermischung mit dem
Projekt-Code); das Build-Skript lädt es zur Laufzeit. Auf den Stick kommen die unveränderten Module,
das daraus gebaute `core.img`, der GPL-Text (`tcbios/COPYING-GRUB.txt`, ebenfalls mit fester
Prüfsumme von gnu.org) und ein Hinweis auf Herkunft und Quellcode (`tcbios/LIESMICH-GRUB.txt`,
`grub-2.12.tar.xz` auf ftp.gnu.org). GRUB ist ein eigenständiges Programm neben unserem Code
(„aggregate“ im Sinne der GPL); die Projektlizenz gilt nur für unseren eigenen Code.
Eine juristische Prüfung ist das nicht.

**Zielsystem:** Subiquity/curtin erkennt den Modus selbst und richtet das Zielsystem passend ein:
UEFI → GPT mit ESP und signiertem GRUB/shim (im Test gesehen), Legacy-BIOS → laut Subiquity GPT mit
1-MiB-`bios_grub`-Partition und `grub-pc` (im BIOS-Test noch zu bestätigen; `grub-pc` liegt im
ISO-Pool). Wir geben das Layout nicht vor (`layout: direct`).
`early.sh` schreibt den Modus ins Log (`/sys/firmware/efi` vorhanden? SecureBoot-Variable),
`late.sh` prüft, dass das passende Bootloader-Paket installiert ist (sonst Warnung), und schreibt
die Report-Zeile „Bootmodus“.

**Grenzen:** 512-Byte-Sektoren nötig (sonst bricht der Bau vor dem Löschen ab). Im BIOS-Modus
sieht GRUB nur Platten, die das BIOS anbietet (alte BIOS ohne NVMe-Unterstützung: Schutz greift
nicht, solche Geräte per UEFI installieren). Ein per UEFI installierter Thin Client, der den Stick
im BIOS-Modus startet, findet zwar den Marker, hat aber keinen BIOS-Startcode (Schutz-MBR mit
Signatur, ohne Code): Der Menüpunkt „vom internen Datenträger starten“ bleibt dann mit schwarzem
Bildschirm hängen. Es wird nichts gelöscht; ausschalten, Stick ziehen, im UEFI-Modus starten.

**FAT32-Grenze (4 GB pro Datei):** Das 26.04-ISO verwendet mehrschichtige Squashfs-Dateien.
Das Build-Skript prüft **vor** dem Löschen des Sticks die Größe jeder Datei im eingebundenen ISO.
Ist eine Datei ≥ 4 GiB, bricht es mit einer Erklärung ab. Eine Aufteilung ist bei Squashfs nicht
möglich, und NTFS/exFAT können wir unter Secure Boot nicht sicher lesen. Ergebnis für 26.04.1:
siehe STATUS.md.

## Boot-Ablauf
1. UEFI → shim → GRUB → unser `grub.cfg` (`timeout=0`, `timeout_style=hidden`).
   Legacy-BIOS → GRUB aus `/tcbios` → dieselbe `grub.cfg` (siehe „Legacy-BIOS-Start“).
   Kernel-Parameter: `autoinstall noprompt` (vor `---`).
   - `autoinstall` unterdrückt die Bestätigungsabfrage (siehe RECHERCHE.md).
   - `noprompt` unterdrückt die Casper-Abfrage „Medium entfernen und Enter drücken“ beim Neustart.
   - Parameter **vor** `---` werden nicht ins installierte System übernommen.
2. **Schutz vor Endlosschleife** (zusätzlich, abschaltbar in der GUI):
   - Nach der Installation startet der Rechner neu. Ist USB in der Bootreihenfolge vorn und der
     Stick steckt noch, würde er sich erneut löschen.
   - Deshalb sucht `grub.cfg` auf allen Platten nach `/etc/thinclient-builder.installed`.
   - Gefunden: Menü mit 10 s Timeout, Standard ist „Vom internen Datenträger starten“ (UEFI: `exit`,
     zurück zur Firmware; BIOS: `chainloader` auf die Platte mit dem Marker). „NEU INSTALLIEREN“
     muss man ausdrücklich wählen. Gilt in beiden Modi, weil beide dieselbe `grub.cfg` lesen.
   - Nicht gefunden: kein Menü, sofort Autoinstall, wie gefordert.
3. Subiquity liest `/autoinstall.yaml` von der Wurzel des Mediums.
4. **early-commands** hängen TCDATA unter `/run/tcdata` ein und rufen `payload/scripts/early.sh` auf:
   - Hardware erkennen, Hostnamen bilden (eindeutig gegenüber `/reports`), Ordner reservieren.
   - Zielplatte bestimmen: größte Platte, kein USB, nicht entfernbar, kein SD, nicht das Boot-Medium.
   - **Rückfrage vor dem Löschen (ab v0.4.5)**, direkt nach der Wahl der Zielplatte und vor der
     Reservierung des Report-Ordners: `disk_content` prüft mit `wipefs` (Kennungen der Platte selbst,
     z. B. `gpt`, `PMBR`) und `lsblk` (Partitionen), ob etwas auf der Platte liegt. Ist sie nicht leer
     und `TC_WIPE_CONFIRM` nicht `false`, zeigt `confirm_wipe` auf VT 8 den Inhalt und einen
     vierstelligen Zufallscode (Ziffern, weil die Konsole beim Start oft US-Tastatur hat). Leere
     Eingaben zählen nicht (klemmende Enter-Taste), nach drei falschen Codes oder 10 Minuten:
     `abort_no_wipe` vermerkt den Abbruch in `reports/abgebrochen.txt`, zeigt „ABGEBROCHEN – ES WURDE
     NICHTS GELÖSCHT“ und schaltet aus; `early.sh` endet nie mit Exit 0, sodass Subiquity nichts
     löscht. Keine Rückfrage bei leerer Platte, bei abgewählter Option und nach „NEU INSTALLIEREN“
     im GRUB-Menü: Dieser Eintrag setzt `tc.reinstall=1` (vor `---`, also nicht im installierten
     System), die Wahl war schon bewusst (Rückmeldung 2026-12-18). Nach richtigem Code entfällt der
     15-s-Countdown. Verworfen: Abfrage in GRUB (kein Zufall, kein Blick auf die Platte, `read` im
     signierten Ubuntu-GRUB nicht geprüft) und ein Wort statt Ziffern (Tastaturbelegung).
   - Platzhalter in `/autoinstall.yaml` ersetzen. Subiquity liest die Datei danach neu ein (dokumentiert).
   - 15-s-Warnung mit Countdown auf einer Text-Konsole (VT) in großer Schrift.
     Danach bleibt VT 8 sichtbar: `progress.sh` läuft losgelöst vom Installer (eigene Sitzung, alle
     geerbten Dateideskriptoren zu, sonst wartet Subiquity auf sie) und zeichnet alle 3 s Schritt
     1–6. Quelle ist die letzte `start: subiquity/Install/install/...`-Zeile im Installer-Log bzw.
     die letzte Schrittzeile von `late.sh`. `vt_begin`/`vt_begin_fit` (Report, Fehler) beenden sie.
5. Subiquity installiert (Layout `direct` = Standardlayout des Desktop-Installers), lädt Pakete und
   (nur mit `TC_INSTALL_UPDATES=true`) Updates. Subiquity kennt keinen Schalter „keine Updates“
   (`updates` nur `security`/`all`); es ruft in postinstall `unattended-upgrades` im Zielsystem auf.
   Für „Updates später“ legt `progress.sh` ab Schritt 4 (System kopiert) die Datei
   `/target/etc/apt/apt.conf.d/99thinclient-skip-install-updates` mit
   `Unattended-Upgrade::Package-Blacklist { ".*"; };` an. `late.sh` löscht sie als Erstes und bricht
   ab, wenn das nicht geht. Wird sie nie gesetzt, laufen die Updates wie bisher (Report sagt es).
6. **late-commands** rufen `payload/scripts/late.sh` auf: Benutzer anlegen, SSH, Cisco (optional),
   Kiosk, Xfce-Einstellungen, Report → `sync` → **Stick prüfen** → `status.txt` → Stick aushängen
   → Report **10 Minuten** auf VT 8
   (Countdown, beliebige Taste beendet vorzeitig) → **Ausschalten** (`systemctl poweroff`).
   - Ausgeschaltet wird **in late.sh selbst**, nicht vom Installer. So kann der Installer die
     Anzeige nicht vorzeitig beenden, und das Verhalten hängt nicht davon ab, ob
     `shutdown: poweroff` auf dem Desktop-Installer greift (dazu gibt es Berichte, dass nicht).
     `shutdown: poweroff` steht trotzdem in `autoinstall.yaml`, falls late.sh vorher zurückkehrt.
   - **Abbruch** (`die` → Exit 1 → error-commands → `error.sh`) bei: `sshd -t` schlägt fehl;
     `authorized_keys` fehlt/leer/ohne neuen Schlüssel, nicht `admin 600`; `.ssh` nicht
     `admin 700`; Benutzer-Endkontrolle (admin fehlt, kein sudo, Hash falsch, tcsetup existiert
     noch). Besitzer/Rechte werden per `stat` **im Zielsystem** geprüft, weil nur dessen
     `/etc/passwd` den Namen `admin` kennt. `die` schreibt den Grund nach
     `/run/tc/fail-reason`; `error.sh` übernimmt ihn in `status.txt`, einen Kurz-`report.txt`
     und auf den Bildschirm.
   - **Stick-Prüfung** vor dem Aushängen: `sync`, Seiten-Cache verwerfen (`drop_caches`, damit
     wirklich vom Stick gelesen wird), dann `report.txt`, `admin_ed25519`, `admin_ed25519.pub`,
     `known_hosts`, `connect.cmd` auf „vorhanden und nicht leer“ prüfen, den privaten Schlüssel
     per SHA-256 mit dem Original (Prüfsumme vor `shred` gemerkt). Ergebnis in `status.txt` und
     Log. Fehler brechen **nicht** ab (das System ist fertig installiert), sondern erzeugen eine rote
     ACHTUNG-Zeile auf dem Abschlussbildschirm.
   - Aushängen mit bis zu 5 Versuchen (je 2 s Pause + `sync`). `umount -l` nur als letzte
     Notlösung, dann ACHTUNG-Zeile „Report evtl. unvollständig, Stick prüfen“.
   - Der Report wird vor dem Aushängen nach `/run/tc` (RAM) kopiert und von dort angezeigt.
   - Merker `/run/tc/install-complete`: Beendet der Shutdown den Installer, sieht Subiquity das
     evtl. als Fehler und startet error-commands. `error.sh` tut dann nichts (sonst würde es den
     Stick erneut einhängen und „FEHLGESCHLAGEN“ schreiben).
   - Kernel-Parameter `consoleblank=0`, damit die Konsole in den 10 Minuten nicht dunkel wird.
   - Tastendrücke aus der Installationszeit werden vor dem Countdown verworfen.
   - Hängt das reguläre Ausschalten, folgt nach 90 s `poweroff -f`, dann SysRq.
7. **error-commands** rufen `payload/scripts/error.sh` auf: Logs auf den Stick kopieren und den
   Fehler am Bildschirm anzeigen.

## Diagnose-Logs (`reports/<hostname>/logs/`)
- Entstehen **immer**: `late.sh` sammelt sie nach dem Report (vor der Stick-Prüfung), `error.sh`
  im Fehlerfall, auch wenn die Installation vor `late.sh` abbricht. `error.sh` hängt TCDATA dafür
  bei Bedarf neu ein (Label `TCDATA`). Steht der Hostname noch nicht fest:
  `reports/_unbekannt-<JJJJMMTT-hhmmss>/logs/`.
- Verbose-Modus (`tc_script_init` in `common.sh`) für early/late/error: eigenes Log je Skript in
  `/run/tc/logs` (RAM) mit Zeitstempel; `step` schreibt „SCHRITT START/ENDE (Exit, Dauer)“,
  `run`/`try` jeden Befehl mit Ausgabe und Exit-Code; ein EXIT-Trap schreibt das Skript-Ende mit
  Exit-Code. Zusätzlich Bash-Trace (`set -x`, `BASH_XTRACEFD`) in `<skript>.trace.log`;
  Zeitstempel `EPOCHREALTIME`, weil `date` im PS4 pro Zeile einen Prozess starten würde.
  `install-cisco.sh` loggt mit Zeitstempel und Trace auf stdout/stderr; `late.sh` speichert das
  als `install-cisco.log`.
- `die` merkt Grund und Schritt (`/run/tc/fail-reason`, `fail-step`) → `FEHLER.txt` (oberste
  Datei; alles andere liegt in Unterordnern) mit den letzten 200 Zeilen des fehlgeschlagenen Skripts
  bzw. des Subiquity-Logs, wenn der Installer selbst abbrach.
- Geheimnisse: `sanitize_log` filtert **vor** dem Kopieren (private Schlüssel-Blöcke, crypt-Hashes
  `$1$`, `$5$`, `$6$`, `$y$` usw., Werte hinter password/passwd/hashed_passwd/secret/token). `check_secrets`
  prüft **danach** per grep (Hash-Muster, BEGIN … PRIVATE KEY, exakte Hashes aus der Konfiguration,
  Inhalt des neuen Admin-Schlüssels) und löscht Dateien mit Treffer. Ergebnis:
  `logs/PRUEFUNG-GEHEIMNISSE.txt` und Log. Während des Sammelns ist der Trace aus.
- Installer-Dateinamen werden FAT-tauglich gemacht (`:*?"<>|\` → `_`), Binärdateien nur aufgelistet.

## Benutzer
- `identity` erstellt `tcsetup`, weil `admin` reserviert ist. `late.sh` benennt ihn in `admin` um.
  `admin` hat sudo.
- Timing: `late.sh` prüft bis zu 10-mal im Abstand von 3 s. `tcsetup` da → umbenennen; nur
  `admin` da → war schon umbenannt; beide da → Abbruch; keiner da → Fallback `useradd admin`.
  Danach wird der admin-Hash immer (erneut) gesetzt und eine Endkontrolle gemacht (admin existiert,
  in `sudo`, Hash in `/etc/shadow` = `TC_ADMIN_HASH`, `tcsetup` existiert nicht). Sonst Abbruch.
- `user` legt `late.sh` per `useradd` an (Gruppen audio, video, plugdev; kein sudo).
- Passwörter liegen nur als SHA-512-crypt vor (`$6$rounds=...$salt$hash`).
  Der Hash wird in PowerShell per C#-Implementierung berechnet und gegen die offiziellen
  Testvektoren geprüft.

## Kiosk (Zielsystem)
- LightDM-Autologin für `user` (`/etc/lightdm/lightdm.conf.d/50-thinclient.conf`).
- XDG-Autostart `/etc/xdg/autostart/thinclient-kiosk.desktop` startet
  `/usr/local/lib/thinclient/kiosk.sh`, aber nur für `user`.
- Kiosk-Schleife: Monitore erweitern → Verbindung vorbereiten → RDP starten → nach Ende von vorn.
  - **Mit Cisco** (`TC_CISCO_ENABLED=true` in `/etc/thinclient/thinclient.conf`): VPN verbunden?
    Falls nicht, `vpnui` starten und warten (`vpn state`).
  - **Ohne Cisco:** warten, bis eine Standardroute existiert (Netzwerk/DHCP) und der RDP-Server
    per TCP antwortet (Bash `/dev/tcp`, 3 s pro Versuch; Port 3389 oder aus `server:port`).
    Hinweisfenster per `zenity --progress`. Nach 180 s Meldung „nicht erreichbar“, dann neuer Versuch.
- **Cisco optional:** Die Entscheidung trifft `cisco_plan` in `common.sh`: installiert wird nur bei
  `TC_CISCO_ENABLED=true` **und** wenn Paket und Profil auf dem Stick liegen. Fehlen sie, gibt es
  eine deutliche Warnung in Log und Report, die Installation läuft weiter. Ohne Cisco werden weder
  `install-cisco.sh` noch der Wiederholungsdienst noch Cisco-Benutzereinstellungen angelegt.
- FreeRDP: Zugangsdaten per `zenity --password --username` (Server im Fenstertitel). Nicht
  `--forms`: Dort schickt Enter den Dialog nicht ab (zenity 4.2.1, im Test bestätigt); im
  Passwortfeld von `--password` schon. Die Ausgabe `benutzer|passwort` wird am ersten `|` getrennt.
  Direkt vor dem Start wird der Server noch einmal per TCP geprüft. Ist er weg, startet `xfreerdp3`
  gar nicht erst (sonst bis zu ~1 min ohne Rückmeldung): In der Schleife kommt sofort wieder
  „Warte auf Firmen-PC“, mit Cisco oder über das Desktop-Symbol eine Meldung. Die Argumente gehen
  per `/args-from:fd:3` (Pipe) an `xfreerdp3`, damit das Passwort nicht in der Prozessliste steht;
  stdin ist `/dev/null`. Nicht `/args-from:stdin`: FreeRDP schließt den Strom danach, und die
  Rückfrage bei geändertem Zertifikat hing endlos (VM-Test 2026-12-14). Mit `/dev/null` liest sie
  sofort EOF und lehnt ab; `kiosk.sh` erkennt „Certificate for … has changed“ in der Ausgabe und
  fragt per Dialog, ob das neue Zertifikat angenommen wird (dann wird
  `~/.config/freerdp/server/<host>_<port>.pem` gelöscht und neu verbunden).
  Optionen `/multimon /f /cert:tofu`.
- Zertifikat nicht prüfen (optional, `TC_RDP_CERT_IGNORE=true` in `/etc/thinclient/thinclient.conf`,
  aus `RdpCertIgnore` im Stick-Bau): FreeRDP bekommt `/cert:ignore` statt `/cert:tofu` (FreeRDP
  3.33.1 `tls.c`: Prüfung übersprungen, nichts gespeichert, keine Rückfrage), Remmina `cert_ignore=1`
  im Profil (Remmina `rdp_plugin.c` setzt damit `FreeRDP_IgnoreCertificate`). Umschalten am Gerät:
  `/usr/local/sbin/thinclient-rdpcert check|ignore|status`. Es ändert nur diese Zeile, im
  Nur-Lesen-Modus zusätzlich auf der echten Platte (`/run/rootfsbase`, kurz `remount,rw`, wie
  `thinclient-persist`). Der Kiosk liest die Datei beim Start der Sitzung.
- Alle RDP-Werte ändert `/usr/local/sbin/thinclient-rdp` (ab v0.4.0) nach demselben Muster:
  Prüfregeln wie `Test-TcConfig`, Zeile `KEY=%q` ersetzen, im Nur-Lesen-Modus auch unter
  `/run/rootfsbase`. Das Passwort für `auto` liest es verdeckt zweimal ein und schreibt es Base64-kodiert
  nach `rdp-autologin` (0640 root:user); kein `set -x`. Die Übersicht (Knopf **RDP**) bettet das
  Werkzeug aus `payload\windows\` bzw. `payload\scripts\` Base64-kodiert in ihr Menü-Skript ein und
  ruft es per `sudo bash <tempdatei>` auf; so geht es auch auf Geräten ohne das Werkzeug.
- **Mehrere Verbindungen (ab v0.4.1):** Verbindung 1 bleibt in `TC_RDP_*` (alte Geräte und Sticks
  unverändert lesbar), dazu `TC_RDP_NAME` und `TC_RDP_COUNT` (1–9), weitere als `TC_RDP<n>_NAME|SERVER|
  DOMAIN|LOGIN|USER|CERT_IGNORE`. Passwort je Verbindung in `rdp-autologin` bzw. `rdp-autologin-<n>`,
  gemerkter Benutzer in `rdp-benutzer` bzw. `rdp-benutzer-<n>`, Sperre der automatischen Anmeldung
  ebenfalls je Verbindung. `kiosk.sh` zeigt bei mehr als einer Verbindung vor jeder Anmeldung
  `zenity --list` und lädt dann die Werte der gewählten Verbindung nach `TC_RDP_*` (`use_connection`);
  der restliche Ablauf ist unverändert. Die Rückfrage nach dem Abmelden bei automatischer Anmeldung
  entfällt dann, weil die Liste diese Rolle übernimmt. Im Builder: `RdpName`, `RdpExtra` (Liste mit
  denselben Feldnamen wie Verbindung 1), einheitlich gelesen über `Get-TcRdpConnections`.
  `thinclient-rdp remove` lässt die folgenden Verbindungen aufrücken (samt Passwortdatei).
  `thinclient-rdpcert` schaltet weiterhin nur Verbindung 1 (`thinclient-rdp -n N set cert` für alle).
- Remmina: Profil mit leerem Benutzer/Passwort, Remmina fragt selbst nach.
- Desktop-Verknüpfung „Firmen-PC“: wird beim Login in `$(xdg-user-dir DESKTOP)` angelegt
  (bei deutscher Sprache „Schreibtisch“) und per `gio`-Checksumme als vertrauenswürdig markiert.
  Das ist nur innerhalb der Sitzung möglich.

## Terminal-Sperre (Standard an)
- `src/payload/scripts/thinclient-terminal.sh` → `/usr/local/sbin/thinclient-terminal`, aufgerufen von
  `late.sh` bei `TC_LOCK_TERMINAL=true` (fehlt der Wert: an).
- Gesperrt werden die Programmdateien selbst (`dpkg-statoverride`, `0750 root:sudo`): bekannte
  Terminals unter `/usr/bin` und das Ziel der Alternative `x-terminal-emulator`. Das wirkt für jeden Weg
  (Strg+Alt+T, Menü, Thunar, Whisker „!“) und bleibt bei Paket-Updates erhalten. Ein Abfangen nur des
  Tastenkürzels würde die anderen Wege offen lassen.
- Menüeinträge dieser Programme werden für `user` per `Hidden=true` in
  `~/.local/share/applications` ausgeblendet.
- Kontrolle: `runuser -u user -- test -x <programm>` muss scheitern, sonst Warnung im Report.
## Nur-Lesen-Modus (optional, Standard aus)
- `src/payload/scripts/thinclient-persist.sh` → `/usr/local/sbin/thinclient-persist` (immer installiert,
  sudoers: `user` darf es nur ohne Argumente starten, Datei mit `visudo -cf` geprüft). `kiosk.sh` ruft es
  nach erfolgreicher RDP-Anmeldung auf, wenn `rd.overlay` aktiv ist. Es hängt `/run/rootfsbase` kurz
  beschreibbar ein (wie `thinclient-readonly` für grubenv) und kopiert **als `user`** nur
  `~/.config/thinclient/rdp-benutzer` und `~/.config/freerdp/server/*.pem` auf die Platte.
- `src/payload/scripts/thinclient-readonly.sh` liegt auf jedem Gerät als
  `/usr/local/sbin/thinclient-readonly`. Erst `on` ändert etwas am System; `late.sh` ruft es nur bei
  `TC_READONLY=true` auf. Scheitert es oder gab es einen Cisco-Fehler (Nachinstallation braucht ein
  beschreibbares System), bleibt das Gerät beschreibbar, mit Warnung im Report.
- Technik: dracut-Modul `overlayfs` (in `dracut-core`, kein Zusatzpaket), Kernel-Parameter
  `rd.overlay=tmpfs:size=50%`. Das Paket `overlayroot` ist unter dracut nur noch ein Alias dafür und
  wertet `/etc/overlayroot.conf` nicht aus.
- Schalter: `tc_readonly` in `/boot/grub/grubenv`. `/etc/grub.d/06_thinclient_readonly` setzt daraus
  `$tc_overlay`, das in `GRUB_CMDLINE_LINUX_DEFAULT` steht. Umschalten braucht kein `update-grub`, und
  der Wiederherstellungs-Eintrag startet immer beschreibbar.
- `have_grubenv` wird im Nur-Lesen-Modus geleert. Sonst speichert GRUB bei jedem Start `recordfail`,
  das System kann es nicht löschen, und das Menü käme jedes Mal für 30 s.
- Im Nur-Lesen-Modus übersprungen (`ConditionKernelCommandLine=!rd.overlay`): apt-/fwupd-Timer, snapd
  (würden den RAM füllen), Swap-Datei (geht nicht auf overlayfs), `/boot/efi` (läge nicht unter der
  Schreibschicht).
- Legacy-BIOS: gleiche Technik ohne Änderung. `grub-pc` liest `/boot/grub/grubenv` und
  `/etc/grub.d` genauso wie GRUB unter UEFI; `boot-efi.mount` gibt es dort nicht, der Drop-in dafür
  wird von systemd ignoriert. Die Terminal-Sperre hängt nicht vom Bootmodus ab.
- Die Maschinen-ID wird vorab fest erzeugt, sonst wäre jeder Start ein „erster Start“.

## Fernwartung (VNC, ab v0.4.3, Standard an mit Zustimmung)
- Paket `tigervnc-scraping-server` (universe) wird immer installiert, damit sich die Fernwartung später
  ohne Internet einschalten lässt. `X0tigervnc` überträgt die vorhandene X-Sitzung `:0` (Kiosk läuft
  unter X11), es startet keinen eigenen Desktop.
- Schalter `TC_VNC` / `TC_VNC_CONSENT` in `thinclient.conf` (fehlen sie, gilt beides als an).
  `thinclient-vnc` (`src/payload/scripts/thinclient-vnc.sh` → `/usr/local/sbin/thinclient-vnc`) setzt sie,
  im Nur-Lesen-Modus auch auf der Platte (wie `thinclient-rdp`).
- Kein Dienst: `thinclient-vnc session` startet den Server nur für eine Sitzung, als `user` mit dessen
  `.Xauthority`, nur auf `127.0.0.1`, ohne VNC-Passwort (`-SecurityTypes None`), mit
  `-MaxDisconnectionTime 60` und `-AcceptSetDesktopSize=0` (sonst stellt der Viewer die Auflösung des Thin Clients auf seine Fenstergröße um und sie bleibt so; am Gerät gesehen, der Viewer startet zusätzlich mit `-RemoteResize=0`). Zustimmung per zenity (60 s), Hinweis als kritische Desktop-Meldung (`notify-send -u critical` auf dem Session-Bus von `user`, läuft nicht ab, ist über Vollbild-FreeRDP sichtbar; am Ende per `gdbus` CloseNotification geschlossen; `zenity --notification` endet sofort und zeigte nichts),
  Protokoll per `logger -t thinclient-vnc`. Enter, Ende von SSH oder Ende des Servers beendet alles.
- Windows: Knopf **Bildschirm** → `ssh -L <freier Port>:127.0.0.1:5900` mit eingebettetem
  `thinclient-vnc`. Ein unsichtbarer Wächter wartet auf die VNC-Begrüßung (`RFB `) am lokalen Port und
  startet dann den TigerVNC-Viewer. Der Viewer liegt nicht im Repository und nicht auf dem Stick
  (Lizenz/Größe); er wird beim ersten Gebrauch geladen und gegen eine feste SHA-256 geprüft.
- Verworfen: x11vnc (älter, weniger gepflegt), VNC-Passwort (wäre ein weiteres Geheimnis auf Stick und
  Gerät, ohne Mehrwert gegenüber dem SSH-Tunnel), dauerhaft laufender Dienst.

## Fernzugang über Tailscale (ab v0.8.0, Standard aus)
- Schalter `TC_TAILSCALE`, `TC_TAILSCALE_SERVER` (leer = tailscale.com, sonst Headscale) und `TC_TAILSCALE_TAGS`
  in `thinclient.conf`. Der Auth-Key liegt nur in `autoinstall\tailscale-authkey` auf dem Stick und wird nie in
  eine Variable gelesen; `tailscale up` bekommt ihn als `--auth-key=file:<pfad>`.
- `late.sh`: Paketquelle `pkgs.tailscale.com/stable/ubuntu` (deb822, `Signed-By`), Signaturschlüssel mit fester
  SHA-256 (Fingerprint `2596A99EAAB33821893C0A79458CA832957F5868`), Paket `tailscale`, dazu `nftables`.
  `unattended-upgrades` bekommt den Ursprung `origin=Tailscale`.
- Anmeldung schon bei der Installation: `tailscaled` aus dem Zielsystem läuft kurz im Live-System im
  Userspace-Netz (`--tun=userspace-networking`, ohne tun), Zustand direkt nach `/var/lib/tailscale` im
  Zielsystem, eigener Socket. So stehen Tailnet-IP und Geräteschlüssel (`nodekey:`) im Report. Zustand
  `Running` oder `NeedsMachineAuth` (wartet auf Freigabe) gilt als angemeldet.
- Klappt das nicht: Key nach `/etc/thinclient/tailscale-authkey` (0600 root), Dienst `thinclient-tailscale-join`
  versucht es bei jedem Start (alle 2 Minuten bei Fehler) und löscht den Key nach der Anmeldung, im
  Nur-Lesen-Modus auch auf der Platte (samt `/var/lib/tailscale`).
- `tailscale up` mit `--advertise-tags`, `--accept-routes=false`, `--accept-dns=false`, `--ssh=false`: Netz und DNS
  des Kunden bleiben unberührt, kein Tailscale SSH (eigenes `sshd` mit Schlüssel).
- Firewall: Dienst `thinclient-tailscale-fw` lädt `/etc/thinclient/tailscale.nft` (eigene Tabelle
  `inet thinclient_tailscale`, Hook input): Von `tailscale0` nur `tcp dport 22` und Antworten, alles andere
  verworfen. Drop-in für `tailscaled`: `Requires=`/`After=` Firewall, `ExecCondition=thinclient-tailscale enabled`
  (läuft nur bei `TC_TAILSCALE=true`). `thinclient-tailscale off` setzt den Schalter (im Nur-Lesen-Modus auch auf der
  Platte) und hält den Dienst an, ohne `tailscale down` (das bliebe gespeichert).
- Werte aus der Antwort des Koordinationsservers (Name, IP, Zustand) werden auf harmlose Zeichen gekürzt und
  ohne `eval` übernommen.
- Verworfen: Tailscale SSH (zweiter Zugang neben den eigenen Schlüsseln), Key auf dem Gerät behalten,
  statische Binärdateien ohne Paketquelle (keine automatischen Updates), Freigabe der Geräte per API im
  ThinClientManager in v0.8.0 (bräuchte ein mächtiges API-Geheimnis; geplant für v0.8.1 mit OAuth-Client nur mit Recht „Geräte“).

### Tailnet im ThinClientManager (ab v0.8.1)
- Einstellungen in `settings.json` unter `Tailnet` (Server, Tags, Client-ID, Zugriff für). Secret bzw. API-Key im
  Tresor (`Tailnet/API-Zugang`, Gruppe wird in älteren Tresoren beim ersten Speichern angelegt).
- Tailscale: OAuth-Client gegen Token tauschen (`POST https://api.tailscale.com/api/v2/oauth/token`,
  `client_credentials`, Token 1 Stunde, nur im Speicher), Geräte `GET /api/v2/tailnet/-/devices`, Freigabe
  `POST /api/v2/device/<nodeId>/authorized` mit `{"authorized":true}`, Entfernen `DELETE /api/v2/device/<nodeId>`.
  Benötigtes Recht: `devices:core` (verlangt beim Anlegen Tags).
- Headscale: API-Key als `Bearer`, Geräte `GET /api/v1/node`, Entfernen `DELETE /api/v1/node/<id>`. Kein
  Freigabe-Schritt (mit Auth-Key angemeldete Geräte sind sofort drin).
- Alle Aufrufe laufen über `Invoke-TcmTailnetApi` (Zeitlimit 20 s, keine Wiederholung, verständliche Meldung bei
  401/403/404); die Tests ersetzen genau diese Funktion.
- Zuordnung Inventar → Tailnet: Geräteschlüssel aus dem Report (`Tailnet-Geraet`), sonst Tailnet-IP, sonst
  Name (nur bei genau einem Treffer). Freigeben und Entfernen nur bei Geräten mit einem eingestellten Tag.
  Ergebnis mit Zeitstempel im Inventar unter `Tailnet`; die Angaben aus dem Report unter `TailnetReport`.
- Erreichbarkeit (`Test-TcReach`, gemeinsam mit der Übersichtsseite): LAN-IP, dann Name, dann Tailnet-IP
  (`TailnetIp` aus dem Report bzw. aus der letzten Tailnet-Abfrage). `Status abfragen` speichert eine Tailnet-IP
  nicht als LAN-IP.
- Regeln: `New-TcmTailnetPolicy` erzeugt HuJSON aus den Tags (Tailscale mit `ssh` und `tests`, Headscale ohne,
  weil Headscale kein `autogroup:admin` kennt und `tests` nicht geprüft ist).

## Sicherheitsentscheidungen
- `known_hosts` mit dem echten Host-Key wird in den Report-Ordner geschrieben. `connect.cmd` nutzt
  ihn, dadurch ist der erste Verbindungsaufbau bereits verifiziert. Trotzdem steht wie verlangt
  `accept-new` drin.
- `connect.cmd` (erzeugt von `write_connect_cmd` in `common.sh`): Schlüssel in einen eindeutigen
  Ordner `%TEMP%\tc-ssh-<Zufall>`, ACL per `icacls` nur Lesen für den aktuellen Benutzer
  (Vererbung entfernt). Nach `ssh` wird der Ordner immer gelöscht (Fehlercode wird vorher
  gemerkt und am Ende weitergegeben). Beim Start werden alte `tc-ssh-*`-Ordner entfernt; das
  deckt den Fall ab, dass das Fenster hart geschlossen wurde (Batch kennt kein `finally`).
- Übersichtsseite (`src/windows/Thin-Clients-Uebersicht.ps1`): eigener kleiner HTTP-Server auf
  `TcpListener` an 127.0.0.1 mit zufälligem Port (Bordmittel, ohne Adminrechte getestet). Liest `reports\` bei jeder Anfrage neu. Schutz: Zufallsschlüssel
  (48 Hex) in der URL, Aktionen nur per POST mit Kopf `X-Tc-Token` (fremde Seiten bräuchten dafür
  eine CORS-Freigabe), Host-Kopf muss `127.0.0.1:<port>` sein (DNS-Rebinding), CSP ohne fremde
  Quellen, Dateien nur unter `logs\`. Verbinden/Updates öffnen ein eigenes PowerShell-Fenster
  (`-Run`), das den Schlüssel wie `connect.cmd` in `%TEMP%\tc-ssh-<GUID>` legt und `ssh` mit
  `HostKeyAlias=<gerätename>` und `StrictHostKeyChecking=yes` startet: Der Host-Schlüssel wird damit
  auch bei neuer IP gegen `known_hosts` vom Stick geprüft. Das Update-Skript geht Base64-kodiert
  über die SSH-Befehlszeile (keine Quoting-Probleme), verweigert bei aktivem `rd.overlay` und
  fragt vor dem Neustart. Erreichbarkeit: parallele TCP-Verbindung zu Port 22, erst IP, dann Name.
- „Stick verwalten“ (v0.4.0, `-Manage`): Neubau und Verwalten schreiben die Stick-Dateien mit denselben
  Funktionen (`Write-TcBootFiles`, `Write-TcDataFiles`). Einstellungen kommen aus `thinclient.conf`
  (`Read-TcStickSettings`); Passwörter bleiben Hashes, leere Felder behalten den bisherigen Hash. Build-ID,
  ISO-Inhalt und Legacy-BIOS-Start bleiben, damit GRUB den Stick weiter über `.disk/tcboot-<Build-ID>`
  findet. Die versteckte Boot-Partition bekommt kurz einen Laufwerksbuchstaben (erst
  `Add-PartitionAccessPath`, sonst Typ vorübergehend `0x0C` wie beim Bau); geschrieben wird nur, wenn
  dort die Markierung mit der Build-ID des Sticks liegt. Danach Typ zurück auf `0xEF` und Prüfung, dass
  GRUB-Startcode und Boot-Flag im MBR unverändert sind. Skript-Ordner werden vor dem Kopieren geleert
  (`late.sh` installiert jedes `thinclient-*.sh`).
- Aktualisieren: neuestes Release per GitHub-API, ZIP nur mit passender SHA-256 aus dem Feld `digest`
  (fehlt es, Abbruch). Dann schreibt der **neue** Builder den Stick mit `-ApplyTo <Laufwerk>` und den
  Einstellungen vom Stick. `-ApplyTo` ist damit eine Schnittstelle zwischen Versionen und muss erhalten
  bleiben.
- Sicherung `.tcbak`: ZIP im Speicher, dann `TCBAK1` | Runden (Int32) | Salt (16) | IV (16) |
  AES-256-CBC | HMAC-SHA256 über alles davor. Schlüssel (64 Byte, je 32 für AES und HMAC) per PBKDF2-SHA256
  (`Rfc2898DeriveBytes`, 600 000 Runden). Entschlüsselt wird erst nach geprüftem HMAC; beim Entpacken
  sind nur feste Pfade erlaubt (`autoinstall/thinclient.conf`, `autoinstall/rdp-autologin`, `reports/…`,
  `payload/cisco/<Datei>`), Konfiguration und RDP-Passwort werden nicht als Datei abgelegt.
- sshd-Drop-in `00-thinclient.conf`: Der Name beginnt mit 00, weil bei sshd der erste Wert gewinnt
  und z. B. `50-cloud-init.conf` sonst Vorrang hätte.
- cloud-init (falls im Zielsystem vorhanden): `ssh_deletekeys: false`. Sonst würden die Host-Keys
  beim ersten Boot neu erzeugt, und der Fingerprint im Report wäre falsch.
- Werte aus der GUI werden per Regex auf erlaubte Zeichen geprüft und in Shell-Konfigurationen
  sicher gequotet (Schutz vor Injection).
- Alle Textdateien für Linux werden mit LF geschrieben (`.gitattributes` plus Normalisierung im
  Build-Skript).
