# How it works

[Deutsch](../ARCHITEKTUR.md)

## Project structure

```
ThinClientManager.ps1            Management tool (from v0.5.0): tabs Sticks, Thin Clients, Verbindungen,
                                 Backup, Einstellungen; loads Build-ThinClientStick.ps1 -Library and the
                                 overview page as function libraries (nothing duplicated)
Build-ThinClientStick.ps1        Stick creation (GUI, download, partitioning, hashes)
src/manager/Start.cmd            Start file of the ThinClientManager (→ root of the release folder)
src/autoinstall/autoinstall.yaml Autoinstall template (Subiquity)
src/grub/grub.cfg                GRUB template for UEFI AND legacy BIOS (timeout 0, kernel parameters,
                                 reinstall protection)
src/grub/grub-bios.cfg           BIOS GRUB → loads the shared grub.cfg via configfile
src/grub/grub-bios-early.cfg     embedded in core.img: finds this stick, sets $prefix
src/payload/scripts/             early.sh (disk, hostname, countdown), late.sh (setup, report),
                                 progress.sh (progress display, update block), thinclient-rdp
                                 (RDP on the device), error.sh (failure case), install-cisco.sh, common.sh (shared
                                 functions: logging, diagnostic logs, stick check, connect.cmd)
src/payload/kiosk/               kiosk.sh ([VPN →] RDP loop), displays.sh, Firmen-PC.desktop
src/payload/xfconf/              Xfce settings (no screensaver/standby)
src/windows/                     Thin-Clients-Uebersicht.cmd/.ps1 (overview page; .cmd → TCDATA,
                                 .ps1 → TCDATA\payload\windows; Windows files, CRLF, ASCII only),
                                 Stick-verwalten.cmd (→ TCDATA, starts TCDATA\builder\ with -Manage)
tests/                           Test-BuildFunctions.ps1, Test-ConnectCmd.ps1, Test-Manager.ps1, Test-StickVerwalten.ps1, Test-Uebersicht.ps1, test-diag-logs.sh,
                                 test-helpers.sh, test-hostname.sh, test-install-end.sh, test-kiosk.sh, test-vnc.sh, test-wipe-confirm.sh,
                                 test-late-sim.sh (all run without admin/root, see VM-TEST.md)
docs/                            Requirements, research (verified facts), architecture, status,
                                 troubleshooting, security, VM test
```

## ThinClientManager (from v0.5.0)

Release ZIP (built by `tools/New-ReleaseZip.ps1`):

```
ThinClientManager/Start.cmd      ASCII/CRLF; AllSigned check, Unblock-File only in app\, starts
                                 app\ThinClientManager.ps1 (-STA, window without console)
ThinClientManager/app/           Program = repo content (without tests/ and internal docs)
ThinClientManager/tools/         loaded at runtime: Xubuntu ISO, GRUB, VNC viewer, KeePassXC, OpenSSH if needed
                                 (fixed SHA-256)
ThinClientManager/data/          connections.json, cisco\, logs\, clients\ (inventory), clients-archiv\,
                                 tresor.kdbx (from v0.6.0)
ThinClientManager/settings.json  SyncPath (central folder), CheckUpdatesOnStart
```

- **Portable:** `Get-TcPortableRoot` detects `app\` with `Start.cmd` next to it. Then cache and logs
  go to `tools\` and `data\logs\` instead of `%LOCALAPPDATA%`. No registry. When started from the Git
  folder (development), the data is under `%LOCALAPPDATA%\xubuntu-thinclient-builder\manager`.
- **Shared code:** `ThinClientManager.ps1` loads `Build-ThinClientStick.ps1 -Library` and
  `Thin-Clients-Uebersicht.ps1` via dot-sourcing. The Sticks tab is `Show-TcManageGui -Container`
  (the controls are in `$script:TcMg`, because events run after the function has ended); a
  new stick is `Show-TcGui -Preset` with the selected connections. `Stick-verwalten.cmd` and the
  overview page on the stick stay and use the same functions.
- **Connections:** `data\connections.json` (`Format = 1`), fields Name, Server, Domain, Login, User,
  CertIgnore, CiscoEnabled, VpnAddress, CiscoPackage, CiscoProfile. No password field
  (`Save-TcmConnections` refuses it). Checked with `Test-TcConfig` (same rules as building the stick).
  Cisco applies to the whole device: selected connections with different Cisco settings are rejected.
  Cisco files are in `data\cisco\` and are saved with relative paths.
- **Writing without half-written files:** first `<datei>.tmp-<PID>`, then `File.Replace`/`Move`.
- **Administrator rights only for writing:** The windows run without administrator rights (only `-NoGui` and
  `-ApplyTo` request them at start). `Invoke-TcBuild`, `Invoke-TcStickUpdate`, `Invoke-TcRebuild`,
  `Invoke-TcBuildFromBackup` and applying a new version check `Test-TcAdmin` and otherwise call
  `Invoke-TcElevated`:
  1. Job folder `%TEMP%\tc-admin-<guid>` (ACL: user + Administrators, not inherited).
  2. `job.xml` (Clixml) with call, arguments and paths; configuration via `ConvertTo-TcWorkerCfg`:
     `admin`/`user` as SHA-512-crypt hash, Windows password for automatic logon as Base64, no
     plain text. Network drives become UNC paths (the elevated session does not know them).
  3. `powershell.exe -File Build-ThinClientStick.ps1 -Worker <ordner>` with `-Verb RunAs`, hidden.
     The helper process runs the call in the known runspace and writes `log.txt`,
     `progress.txt` and at the end `result.xml`.
  4. The caller reads log and progress every 300 ms into `$script:TcSync` (the window stays
     up to date), takes over the result or error and deletes the folder.
  UAC declined → "Adminrechte wurden nicht erteilt – am Stick wurde nichts geändert." (Administrator rights
  were not granted – nothing was changed on the stick.)
  Test switches: `TC_ELEVATE_TEST=1` (without RunAs), `TC_TEST_ADMIN`.
- **Self-update:** `Find-TcmUpdate` compares `Get-TcVersion` with
  `<SyncPath>\ThinClientManager\app\Build-ThinClientStick.ps1` and (on the button, or without a central
  folder) with the latest GitHub release. GitHub: `Save-TcRelease` (shared with "Nach Updates
  suchen" (check for updates)) downloads the ZIP, checks the SHA-256 from the GitHub API (mandatory) and
  unpacks it. `Install-TcmApp` copies to `app.neu`, checks the version, renames `app` → `app.alt` and
  `app.neu` → `app`, replaces `Start.cmd` and deletes `app.alt`. `data\`, `tools\`, `settings.json` stay.
  Then restart.
- **Thin clients:** list = inventory (`data\clients\`) plus reports of connected sticks that are not yet
  imported (`Get-TcClients` of the overview page). Reachability (`Test-TcReach`, 1.5 s) and
  actions (`Start-TcRunner`) only at the push of a button.

### Vault, inventory, import (from v0.6.0)

- **Tools:** `$script:TcmTools` (name, version, URL, SHA-256, target folder). `Get-TcmTool` downloads via
  `Save-TcRelease` (the same checksum logic as the updates) to `tools\<name>-<version>\`.
  KeePassXC 2.8.0 needs the Visual C++ runtime: `Add-TcmVcRuntime` searches `vc_redist.x64.exe` for the
  embedded CAB archives (signature `MSCF`), unpacks them with `expand.exe` (nested ones too) and
  puts the `*_amd64` DLLs next to `keepassxc-cli.exe`, only with a valid Microsoft signature. SSH:
  `ssh.exe` from Windows, otherwise Win32-OpenSSH (`Get-TcmSshDir`).
- **Vault:** `data\tresor.kdbx`, master password only. `Invoke-TcmKpx` starts `keepassxc-cli` with
  redirected standard input; secrets (SecureString) go line by line as UTF-8 via stdin, never
  as an argument. The master password is kept as a SecureString in `$script:TcmVault` (in memory only).
  Structure: `ThinClients/<gerät>` (user `admin`, password if entered, notes = fingerprints,
  attachments `admin_ed25519` and `known_hosts`), `ThinClients/<gerät> (user)`, `Verbindungen/<name>`
  (`/` → `_`). Attachments are exported via a file in the private temp folder, not via stdout:
  Windows would change LF to CRLF there. Changing the master password: `db-edit -p` (current, new,
  new), then a cross-check.
- **Inventory:** `data\clients\<gerät>.json` (`Format = 1`: Hostname, IP, MAC, NIC, Hardware, OS,
  Bootmodus, Version, Build, InstalledAt, Result, Options, Fingerprints, KeyInVault, KeyFingerprint,
  Imported, Status, LastCheck, LastLogs) and `data\clients\<gerät>\` with report, status, logs,
  `known_hosts`, public key. `Save-TcmInventory` rejects fields with "Password"/"PrivateKey".
- **Import** (`Find-TcmNewReports`, `Import-TcmReport`): new = private key on the stick or
  report newer than the inventory. Steps: read report → compare (same name with a different MAC or
  older report → abort) → on reinstallation, old state to `clients-archiv\` → files and JSON
  into the inventory → fingerprint of the stick key against the report (`Get-TcmKeyFingerprint` reads the
  public part from the OpenSSH format, result like `ssh-keygen -l`) → entry and attachments into the
  vault → export the attachment back, compare SHA-256 and fingerprint → only then
  `Remove-TcmSecretFile` (random data, WriteThrough, delete) for `admin_ed25519` and `connect.cmd`,
  create `UEBERNOMMEN.txt`. Any error before that: nothing deleted. The report folder stays, so the
  stick does not assign the device name again.
- **Detecting new sticks:** A timer (3 s) compares the drive list; if it changes,
  `Find-TcmNewReports` is called and asks once (a declined selection is not offered again).
- **SSH from the vault:** `New-TcmKeyDir` → `%TEMP%\tc-key-<guid>\<gerät>\` (ACL user only) with
  key and `known_hosts`. Window: `Start-TcRunner -RemoveDir`; the overview page deletes the folder at the
  end, the manager does too as soon as the process has ended (timer, on closing, on the next
  start leftovers older than 12 h). Status/logs: `Invoke-TcmSsh` (BatchMode, ConnectTimeout 5 s,
  StrictHostKeyChecking, HostKeyAlias = device name, total time 40/90 s, no retry) with a
  script without sudo; output `TCSTAT name=wert` → `Status` with timestamp. Failure → only `LastCheck`.

### Central folder, sync, backup (from v0.7.0)

- **Layout of the central folder:** `data\` (same structure as locally: `connections.json`,
  `clients\`, `cisco\`, `tresor.kdbx`), `sync.lock`, `audit.log`, `sicherungen\`. Locally in addition
  `data\sync-state.json` (SHA-256 per file at the last sync and the path of the central folder),
  `data\sync-konflikte.json`, `data\konflikte\`, `data\audit-pending.log`.
- **Reachability:** `Test-TcmPathReachable` checks the path in its own runspace with a 5 s time limit;
  a disconnected network drive does not block the window. Not reachable → abort before any change.
- **Lock:** `Enter-TcmLock` creates `sync.lock` with `FileMode.CreateNew` (atomic, also over SMB);
  content JSON with user, computer, time (UTC), token, PID. Taken: wait up to 15 s, then a message
  with user and time. Older than 10 min: orphaned; it is removed by renaming it (only one wins) and
  set again. `Exit-TcmLock` deletes only with its own token.
- **Writing:** `Copy-TcmFileAtomic`: temporary file next to the target (`<file>.tmp-<random>`), then
  `File.Replace` or `File.Move`. Others never see half a file.
- **Sync** (`Invoke-TcmSync`, three-way comparison per file with the state from `sync-state.json`):
  equal → nothing; changed locally only → upload (deleted → delete centrally); changed centrally only
  → fetch (or delete locally); changed on both sides, or different without a common state →
  **conflict**: the local file stays, the central copy goes to `data\konflikte\<path>.zentral`, an
  entry in `sync-konflikte.json`, the state of this file stays unchanged (the next sync reports it
  again). Deleted on one side, changed on the other → the changed one stays. `Resolve-TcmConflict`
  sets the state so that the next sync goes in the chosen direction. Synced: `connections.json`,
  `clients\**`, `cisco\**`; not `settings.json`, logs, temporary and conflict files.
- **Vault** (`Invoke-TcmVaultSync`): only on one side → copy; equal → nothing; locked → not synced
  (message). Otherwise a copy of the central vault in `data\`, `keepassxc-cli merge -s local copy`,
  open the local file as a check, then copy it to the central folder. Different master passwords: the
  marker `data\tresor-master-geaendert.txt` (no secret, created by `Set-TcmVaultMaster`) decides. With
  the marker the local (new) password applies: ask for the old central one, `merge local central`.
  Without the marker the central one applies: ask for the new one, `merge central local`, take the
  result locally. As always, passwords go only via stdin.
- **Audit log:** `Write-TcmAudit` appends a JSON line (time, user, computer, action, object) to
  `data\audit-pending.log`; at the sync it is appended to `audit.log` under the lock. Callers: saving
  connections, vault entry, master password, import, connect, status, logs, sync, conflict, backup,
  restore.
- **Automatic backups:** `New-TcmCentralSnapshot` after every sync with changes (and if there is none
  yet): ZIP of the central `data\` to `sicherungen\tcm-<time>-<user>.zip` (temporary name, then
  rename), after that the newest 30 are kept.
- **Backing up the data** (`Save-TcmBackup`, `Get-TcmRestorePreview`, `Restore-TcmBackup`): ZIP in
  memory with `manager.txt` (marker), `settings.json`, `data/connections.json`, `data/clients/**`,
  `data/cisco/**`, `data/tresor.kdbx`, encrypted with `Protect-TcBytes` (the same format as the stick
  backup). After writing, the file is decrypted as a check. When reading, only these names are allowed
  (`Test-TcmBackupEntryName`, no `..`); a stick backup is rejected. The preview compares SHA-256 per
  file (new / replaced / equal). Before restoring, the current state is saved to
  `data\vor-wiederherstellung-<time>.zip`; each file is written via a temporary file and replace.
  Nothing is deleted.

## Stick layout (MBR, since v0.2.0; GPT before)

| Area | Type | File system | Label | Content |
|---|---|---|---|---|
| Sector 0 (MBR) | – | – | – | GRUB boot code `boot.img` (legacy BIOS), partition table, disk ID |
| Sector 1 to 1 MiB | – | – | – | GRUB `core.img` (approx. 33 KB, legacy BIOS) |
| Partition 1 (from 1 MiB, **active**) | `0xEF` (EFI System) | FAT32 | `TCBOOT` | Complete ISO content, own `boot/grub/grub.cfg`, `/autoinstall.yaml` (required by the mechanism), `/tcbios` (GRUB modules for BIOS, license) |
| Partition 2 | `0x0C` (FAT32 LBA) | FAT32 (max. 32 GB) | `TCDATA` | `/autoinstall` (configuration), `/payload` (scripts; Cisco package and profile only with Cisco), `/reports`, `/builder` (copy of the builder, since v0.4.0), `Thin-Clients-Uebersicht.cmd`, `Stick-verwalten.cmd` |

**Why MBR?** A legacy BIOS only starts the code in the MBR; it cannot boot GPT disks.
UEFI firmware reads FAT32 on MBR just as on GPT (removable media: `\EFI\BOOT\BOOTX64.EFI`).
So a stick for both modes is MBR. Partition 1 has the MBR type `0xEF` (EFI system partition,
like the GPT type before) and the boot flag "active" – some BIOSes only boot disks with an active
partition. Windows hides `0xEF`; only `TCDATA` stays visible.
`diskpart active` refuses removable media; the script uses `Set-Partition -IsActive` and, if needed, sets the
flag itself in the MBR (byte `0x1BE`). Result in the test (virtual USB stick): `Set-Partition` is enough.

**Why two partitions?**
- Casper mounts the boot medium under `/cdrom` read-only, because the squashfs files on it are in
  use. You could make it writable with `remount,rw`, but you could not unmount it cleanly
  before the reboot.
- We can mount a separate data partition rw freely and at the end **unmount it cleanly with
  `umount`**, as the requirements demand.
- In Windows only `TCDATA` appears with a drive letter, because the ESP is hidden.
  So reports and `connect.cmd` are directly accessible.
  Windows supports multiple partitions on removable media from 10 1703.
- **Why FAT32 for TCDATA instead of exFAT?** Every kernel and every initrd can handle FAT32 reliably.
  Whether the exFAT module is present in the live system has not been checked.
  Windows `Format-Volume` formats FAT32 only up to 32 GB, so TCDATA is at most 32 GB.

**Secure Boot:** We copy `EFI/boot/bootx64.efi` (shim, signed with the Microsoft UEFI CA),
`grubx64.efi` (signed by Canonical) and `mmx64.efi` unchanged. This is the same method as
Rufus's "ISO mode". The signed GRUB finds its partition via `/.disk/info` and then loads
`/boot/grub/grub.cfg`. This file is **not** signed and may be changed.
No third-party tool is needed for UEFI. The BIOS boot changes nothing in the UEFI path except the
partition table (confirmed in the test with Secure Boot, see STATUS.md).

## Legacy BIOS boot (since v0.2.0)

**Sequence:** BIOS → MBR (`boot.img`) → `core.img` (sector 1 onwards) → embedded configuration searches for
`/.disk/tcboot-<Build-ID>` (exactly this stick, independent of the BIOS drive number) and sets
`prefix=($root)/tcbios/grub` → `normal` → `/tcbios/grub/grub.cfg` → `configfile /boot/grub/grub.cfg`.
From here everything is as with UEFI: **the same file**, the same kernel parameters, the same protection.
Differences within the shared `grub.cfg` only via `$grub_platform`:
- `pc`: `insmod part_gpt part_msdos ext2` (for the marker search; built into the signed UEFI GRUB),
  no `loadfont` (text mode).
- "Vom internen Datenträger starten" (boot from internal disk): UEFI `exit 1` (back to the firmware, as before), BIOS
  `set root=hdN` + `chainloader +1` on the disk where the marker was found (`regexp` extracts
  `hdN` from e.g. `hd1,gpt2`). Starts the boot loader of the installed system (grub-pc).
  `root` must point to the disk first: `chainloader` passes in DL the BIOS drive number of
  `$root`, not that of the file argument (GRUB 2.12, `grub-core/loader/i386/pc/chainloader.c`:
  `drive = grub_get_root_biosnumber ()`). With `chainloader (hdN)+1` and `root` on the stick, the
  disk's boot code read from the stick and stopped (Proxmox test 2026-12-09).

**Chosen: GNU GRUB 2.12 from the official Windows package** (`grub-2.12-for-windows.zip`,
ftp.gnu.org). The build script downloads it itself, checks a fixed SHA256 checksum
(`e98bf808…fdea9bd`; the GPG signature of the GRUB maintainer was checked when it was fixed) and
caches it like the ISO. From it: `grub-mkimage.exe` builds `core.img` (modules `biosdisk part_msdos fat
search` + embedded configuration), `grub-bios-setup.exe` writes `boot.img` into the MBR (the
partition table stays) and `core.img` into the gap before partition 1. Then the script reads the
sectors back and checks them (`Test-TcBiosBootSectors`: boot code, pointer to sector 1, block list,
core.img byte by byte, partition table unchanged), and once more after setting the type `0xEF`.
No Linux, no WSL; raw access to the disk via `CreateFile` (only the selected stick).

Why not …
- **syslinux (for Windows):** would also be lean, but cannot search for files on ext4 disks.
  The protection against endless reinstallation (marker on the internal disk) would not have been
  possible in the BIOS path, and the kernel parameters would have been in a second file (`syslinux.cfg`).
  With GRUB there is exactly one configuration.
- **GRUB 2.14** (same version as Ubuntu 26.04): In the official `grub-2.14-for-windows.zip`,
  `grub-mkimage` rejects `i386-pc/kernel.img` ("miscompiled: its start address is 0x0 instead
  of 0x9000", checked on 2026-12-09). 2.12 works. The version does not matter: the BIOS GRUB
  brings its own modules (`/tcbios/grub/i386-pc`) and only starts the installer kernel.
- **GRUB files from the ISO:** The ISO contains modules (`boot/grub/i386-pc`), but neither
  `kernel.img`/`boot.img` nor a Windows program that could build `core.img` from them. The package
  `grub-pc-bin` in the ISO pool is zstd-compressed, and `grub-mkimage` exists only as a Linux program.
- **`grub-install.exe`:** does the same, but derives device and prefix itself from the
  Windows drive. The individual steps are easier to control and check.

**License:** GRUB is GPL-3.0-or-later. It is **not** in the repository (no mixing with the
project code); the build script downloads it at runtime. The stick gets the unchanged modules,
the `core.img` built from them, the GPL text (`tcbios/COPYING-GRUB.txt`, also with a fixed
checksum from gnu.org) and a note on origin and source code (`tcbios/LIESMICH-GRUB.txt`,
`grub-2.12.tar.xz` on ftp.gnu.org). GRUB is a separate program next to our code
("aggregate" in the sense of the GPL); the project license applies only to our own code.
This is not a legal review.

**Target system:** Subiquity/curtin detects the mode itself and sets up the target system to match:
UEFI → GPT with ESP and signed GRUB/shim (seen in the test), legacy BIOS → according to Subiquity GPT with
a 1 MiB `bios_grub` partition and `grub-pc` (still to be confirmed in the BIOS test; `grub-pc` is in the
ISO pool). We do not prescribe the layout (`layout: direct`).
`early.sh` writes the mode to the log (`/sys/firmware/efi` present? SecureBoot variable),
`late.sh` checks that the matching boot loader package is installed (otherwise a warning) and writes
the report line "Bootmodus" (boot mode).

**Limits:** 512-byte sectors required (otherwise the build aborts before wiping). In BIOS mode
GRUB only sees disks that the BIOS offers (old BIOSes without NVMe support: the protection does not
work, install such devices via UEFI). A thin client installed via UEFI that boots the stick
in BIOS mode does find the marker, but has no BIOS boot code (protective MBR with
signature, without code): the menu item "vom internen Datenträger starten" then hangs with a black
screen. Nothing is deleted; switch off, pull the stick, boot in UEFI mode.

**FAT32 limit (4 GB per file):** The 26.04 ISO uses layered squashfs files.
The build script checks the size of every file in the mounted ISO **before** wiping the stick.
If a file is ≥ 4 GiB, it aborts with an explanation. Splitting is not possible with squashfs,
and we cannot read NTFS/exFAT reliably under Secure Boot. Result for 26.04.1:
see STATUS.md.

## Boot sequence
1. UEFI → shim → GRUB → our `grub.cfg` (`timeout=0`, `timeout_style=hidden`).
   Legacy BIOS → GRUB from `/tcbios` → the same `grub.cfg` (see "Legacy BIOS boot").
   Kernel parameters: `autoinstall noprompt` (before `---`).
   - `autoinstall` suppresses the confirmation prompt (see RECHERCHE.md).
   - `noprompt` suppresses the Casper prompt "remove the medium and press Enter" at reboot.
   - Parameters **before** `---` are not carried over into the installed system.
2. **Protection against an endless loop** (additional, can be switched off in the GUI):
   - After the installation the computer reboots. If USB is first in the boot order and the
     stick is still plugged in, it would wipe itself again.
   - So `grub.cfg` searches all disks for `/etc/thinclient-builder.installed`.
   - Found: menu with a 10 s timeout, default is "Vom internen Datenträger starten" (UEFI: `exit`,
     back to the firmware; BIOS: `chainloader` on the disk with the marker). "NEU INSTALLIEREN" (REINSTALL)
     must be chosen explicitly. Applies in both modes, because both read the same `grub.cfg`.
   - Not found: no menu, autoinstall immediately, as required.
3. Subiquity reads `/autoinstall.yaml` from the root of the medium.
4. **early-commands** mount TCDATA under `/run/tcdata` and call `payload/scripts/early.sh`:
   - Detect hardware, build the hostname (unique compared to `/reports`), reserve the folder.
   - Determine the target disk: largest disk, no USB, not removable, no SD, not the boot medium.
   - **Wipe confirmation (from v0.4.5)**, directly after choosing the target disk and before
     reserving the report folder: `disk_content` checks with `wipefs` (signatures of the disk itself,
     e.g. `gpt`, `PMBR`) and `lsblk` (partitions) whether there is anything on the disk. If it is not empty
     and `TC_WIPE_CONFIRM` is not `false`, `confirm_wipe` shows the content on VT 8 and a
     four-digit random code (digits, because the console often has a US keyboard at boot). Empty
     entries do not count (stuck Enter key); after three wrong codes or 10 minutes:
     `abort_no_wipe` records the abort in `reports/abgebrochen.txt`, shows "ABGEBROCHEN – ES WURDE
     NICHTS GELÖSCHT" (ABORTED – NOTHING WAS DELETED) and switches off; `early.sh` never ends with exit 0,
     so Subiquity deletes nothing. No confirmation with an empty disk, with the option deselected, and after
     "NEU INSTALLIEREN" in the GRUB menu: this entry sets `tc.reinstall=1` (before `---`, so not in the installed
     system); the choice was already deliberate (feedback 2026-12-18). After the correct code the
     15 s countdown is skipped. Rejected: a prompt in GRUB (no randomness, no look at the disk, `read` in
     the signed Ubuntu GRUB not checked) and a word instead of digits (keyboard layout).
   - Replace placeholders in `/autoinstall.yaml`. Subiquity then reads the file again (documented).
   - 15 s warning with countdown on a text console (VT) in a large font.
     After that VT 8 stays visible: `progress.sh` runs detached from the installer (own session, all
     inherited file descriptors closed, otherwise Subiquity waits for them) and draws steps
     1–6 every 3 s. The source is the last `start: subiquity/Install/install/...` line in the installer log or
     the last step line of `late.sh`. `vt_begin`/`vt_begin_fit` (report, error) end it.
5. Subiquity installs (layout `direct` = default layout of the desktop installer), downloads packages and
   (only with `TC_INSTALL_UPDATES=true`) updates. Subiquity has no "no updates" switch
   (`updates` only `security`/`all`); in postinstall it calls `unattended-upgrades` in the target system.
   For "updates later", `progress.sh` creates the file
   `/target/etc/apt/apt.conf.d/99thinclient-skip-install-updates` from step 4 (system copied) with
   `Unattended-Upgrade::Package-Blacklist { ".*"; };`. `late.sh` deletes it first thing and aborts
   if that fails. If it is never set, the updates run as before (the report says so).
6. **late-commands** call `payload/scripts/late.sh`: create users, SSH, Cisco (optional),
   kiosk, Xfce settings, report → `sync` → **check stick** → `status.txt` → unmount stick
   → report for **10 minutes** on VT 8
   (countdown, any key ends it early) → **power off** (`systemctl poweroff`).
   - Power off happens **in late.sh itself**, not by the installer. This way the installer cannot end the
     display early, and the behaviour does not depend on whether
     `shutdown: poweroff` works on the desktop installer (there are reports that it does not).
     `shutdown: poweroff` is still in `autoinstall.yaml`, in case late.sh returns before that.
   - **Abort** (`die` → exit 1 → error-commands → `error.sh`) when: `sshd -t` fails;
     `authorized_keys` missing/empty/without the new key, not `admin 600`; `.ssh` not
     `admin 700`; final user check (admin missing, no sudo, wrong hash, tcsetup still
     exists). Owner/permissions are checked via `stat` **in the target system**, because only its
     `/etc/passwd` knows the name `admin`. `die` writes the reason to
     `/run/tc/fail-reason`; `error.sh` puts it into `status.txt`, a short `report.txt`
     and on the screen.
   - **Stick check** before unmounting: `sync`, drop the page cache (`drop_caches`, so that it
     really reads from the stick), then check `report.txt`, `admin_ed25519`, `admin_ed25519.pub`,
     `known_hosts`, `connect.cmd` for "present and not empty", and the private key
     by SHA-256 against the original (checksum remembered before `shred`). Result in `status.txt` and
     log. Errors do **not** abort (the system is fully installed), but produce a red
     ACHTUNG (WARNING) line on the final screen.
   - Unmount with up to 5 attempts (2 s pause + `sync` each). `umount -l` only as a last
     resort, then the ACHTUNG line "Report evtl. unvollständig, Stick prüfen" (report may be incomplete, check stick).
   - The report is copied to `/run/tc` (RAM) before unmounting and shown from there.
   - Flag `/run/tc/install-complete`: if the shutdown ends the installer, Subiquity may see that
     as an error and start error-commands. `error.sh` then does nothing (otherwise it would mount the
     stick again and write "FEHLGESCHLAGEN" (FAILED)).
   - Kernel parameter `consoleblank=0`, so that the console does not go dark during the 10 minutes.
   - Key presses from the installation time are discarded before the countdown.
   - If the regular power off hangs, `poweroff -f` follows after 90 s, then SysRq.
7. **error-commands** call `payload/scripts/error.sh`: copy logs to the stick and show the
   error on the screen.

## Diagnostic logs (`reports/<hostname>/logs/`)
- Are **always** created: `late.sh` collects them after the report (before the stick check), `error.sh`
  in the failure case, even if the installation aborts before `late.sh`. For this, `error.sh` remounts TCDATA
  if needed (label `TCDATA`). If the hostname is not yet known:
  `reports/_unbekannt-<JJJJMMTT-hhmmss>/logs/`.
- Verbose mode (`tc_script_init` in `common.sh`) for early/late/error: a separate log per script in
  `/run/tc/logs` (RAM) with timestamps; `step` writes "SCHRITT START/ENDE (Exit, Dauer)",
  `run`/`try` every command with output and exit code; an EXIT trap writes the end of the script with
  exit code. In addition a Bash trace (`set -x`, `BASH_XTRACEFD`) in `<skript>.trace.log`;
  timestamp `EPOCHREALTIME`, because `date` in PS4 would start a process per line.
  `install-cisco.sh` logs with timestamp and trace to stdout/stderr; `late.sh` saves that
  as `install-cisco.log`.
- `die` remembers reason and step (`/run/tc/fail-reason`, `fail-step`) → `FEHLER.txt` (top-level
  file; everything else is in subfolders) with the last 200 lines of the failed script
  or of the Subiquity log, if the installer itself aborted.
- Secrets: `sanitize_log` filters **before** copying (private key blocks, crypt hashes
  `$1$`, `$5$`, `$6$`, `$y$` etc., values after password/passwd/hashed_passwd/secret/token). `check_secrets`
  checks **afterwards** via grep (hash patterns, BEGIN … PRIVATE KEY, exact hashes from the configuration,
  content of the new admin key) and deletes files with a match. Result:
  `logs/PRUEFUNG-GEHEIMNISSE.txt` and log. The trace is off while collecting.
- Installer file names are made FAT-safe (`:*?"<>|\` → `_`), binary files are only listed.

## Users
- `identity` creates `tcsetup`, because `admin` is reserved. `late.sh` renames it to `admin`.
  `admin` has sudo.
- Timing: `late.sh` checks up to 10 times at 3 s intervals. `tcsetup` present → rename; only
  `admin` present → was already renamed; both present → abort; neither present → fallback `useradd admin`.
  After that the admin hash is always (re)set and a final check is done (admin exists,
  in `sudo`, hash in `/etc/shadow` = `TC_ADMIN_HASH`, `tcsetup` does not exist). Otherwise abort.
- `late.sh` creates `user` via `useradd` (groups audio, video, plugdev; no sudo).
- Passwords exist only as SHA-512-crypt (`$6$rounds=...$salt$hash`).
  The hash is computed in PowerShell by a C# implementation and checked against the official
  test vectors.

## Kiosk (target system)
- LightDM autologin for `user` (`/etc/lightdm/lightdm.conf.d/50-thinclient.conf`).
- XDG autostart `/etc/xdg/autostart/thinclient-kiosk.desktop` starts
  `/usr/local/lib/thinclient/kiosk.sh`, but only for `user`.
- Kiosk loop: extend monitors → prepare connection → start RDP → start over when it ends.
  - **With Cisco** (`TC_CISCO_ENABLED=true` in `/etc/thinclient/thinclient.conf`): VPN connected?
    If not, start `vpnui` and wait (`vpn state`).
  - **Without Cisco:** wait until a default route exists (network/DHCP) and the RDP server
    answers via TCP (Bash `/dev/tcp`, 3 s per attempt; port 3389 or from `server:port`).
    Notice window via `zenity --progress`. After 180 s the message "nicht erreichbar" (not reachable), then a new attempt.
- **Cisco optional:** The decision is made by `cisco_plan` in `common.sh`: it is only installed with
  `TC_CISCO_ENABLED=true` **and** if package and profile are on the stick. If they are missing, there is
  a clear warning in log and report, and the installation continues. Without Cisco, neither
  `install-cisco.sh` nor the retry service nor Cisco user settings are created.
- FreeRDP: credentials via `zenity --password --username` (server in the window title). Not
  `--forms`: there Enter does not submit the dialog (zenity 4.2.1, confirmed in the test); in the
  password field of `--password` it does. The output `benutzer|passwort` is split at the first `|`.
  Directly before the start the server is checked once more via TCP. If it is gone, `xfreerdp3`
  is not started at all (otherwise up to ~1 min without feedback): in the loop
  "Warte auf Firmen-PC" (waiting for office PC) appears again immediately; with Cisco or via the desktop icon, a message.
  The arguments go to `xfreerdp3` via `/args-from:fd:3` (pipe), so that the password does not appear in the
  process list; stdin is `/dev/null`. Not `/args-from:stdin`: FreeRDP closes the stream afterwards, and the
  prompt for a changed certificate hung forever (VM test 2026-12-14). With `/dev/null` it reads
  EOF immediately and declines; `kiosk.sh` detects "Certificate for … has changed" in the output and
  asks via a dialog whether the new certificate is accepted (then
  `~/.config/freerdp/server/<host>_<port>.pem` is deleted and it reconnects).
  Options `/multimon /f /cert:tofu`.
- Do not check the certificate (optional, `TC_RDP_CERT_IGNORE=true` in `/etc/thinclient/thinclient.conf`,
  from `RdpCertIgnore` when building the stick): FreeRDP gets `/cert:ignore` instead of `/cert:tofu` (FreeRDP
  3.33.1 `tls.c`: check skipped, nothing saved, no prompt), Remmina `cert_ignore=1`
  in the profile (Remmina `rdp_plugin.c` uses it to set `FreeRDP_IgnoreCertificate`). Switching on the device:
  `/usr/local/sbin/thinclient-rdpcert check|ignore|status`. It changes only this line, in
  read-only mode also on the real disk (`/run/rootfsbase`, briefly `remount,rw`, like
  `thinclient-persist`). The kiosk reads the file at the start of the session.
- `/usr/local/sbin/thinclient-rdp` (from v0.4.0) changes all RDP values following the same pattern:
  check rules like `Test-TcConfig`, replace line `KEY=%q`, in read-only mode also under
  `/run/rootfsbase`. It reads the password for `auto` hidden, twice, and writes it Base64-encoded
  to `rdp-autologin` (0640 root:user); no `set -x`. The overview page (button **RDP**) embeds the
  tool from `payload\windows\` or `payload\scripts\` Base64-encoded in its menu script and
  calls it via `sudo bash <tempdatei>`; this way it also works on devices without the tool.
- **Multiple connections (from v0.4.1):** Connection 1 stays in `TC_RDP_*` (old devices and sticks
  remain readable unchanged), plus `TC_RDP_NAME` and `TC_RDP_COUNT` (1–9), further ones as `TC_RDP<n>_NAME|SERVER|
  DOMAIN|LOGIN|USER|CERT_IGNORE`. Password per connection in `rdp-autologin` or `rdp-autologin-<n>`,
  remembered user in `rdp-benutzer` or `rdp-benutzer-<n>`, the block on automatic logon
  per connection as well. With more than one connection, `kiosk.sh` shows
  `zenity --list` before every logon and then loads the values of the chosen connection into `TC_RDP_*` (`use_connection`);
  the rest of the sequence is unchanged. The prompt after logging off with automatic logon
  is then dropped, because the list takes over this role. In the builder: `RdpName`, `RdpExtra` (list with
  the same field names as connection 1), read uniformly via `Get-TcRdpConnections`.
  `thinclient-rdp remove` moves the following connections up (including the password file).
  `thinclient-rdpcert` still switches only connection 1 (`thinclient-rdp -n N set cert` for all).
- Remmina: profile with empty user/password, Remmina asks itself.
- Desktop shortcut "Firmen-PC": is created at login in `$(xdg-user-dir DESKTOP)`
  (with German language "Schreibtisch") and marked as trusted via a `gio` checksum.
  This is only possible within the session.

## Terminal lock (default on)
- `src/payload/scripts/thinclient-terminal.sh` → `/usr/local/sbin/thinclient-terminal`, called by
  `late.sh` with `TC_LOCK_TERMINAL=true` (if the value is missing: on).
- The program files themselves are locked (`dpkg-statoverride`, `0750 root:sudo`): known
  terminals under `/usr/bin` and the target of the alternative `x-terminal-emulator`. This works for every way
  (Ctrl+Alt+T, menu, Thunar, Whisker "!") and survives package updates. Intercepting only the
  keyboard shortcut would leave the other ways open.
- Menu entries of these programs are hidden for `user` via `Hidden=true` in
  `~/.local/share/applications`.
- Check: `runuser -u user -- test -x <programm>` must fail, otherwise a warning in the report.
## Read-only mode (optional, default off)
- `src/payload/scripts/thinclient-persist.sh` → `/usr/local/sbin/thinclient-persist` (always installed,
  sudoers: `user` may only start it without arguments, file checked with `visudo -cf`). `kiosk.sh` calls it
  after a successful RDP logon if `rd.overlay` is active. It briefly mounts `/run/rootfsbase`
  writable (like `thinclient-readonly` for grubenv) and copies **as `user`** only
  `~/.config/thinclient/rdp-benutzer` and `~/.config/freerdp/server/*.pem` to the disk.
- `src/payload/scripts/thinclient-readonly.sh` is on every device as
  `/usr/local/sbin/thinclient-readonly`. Only `on` changes anything on the system; `late.sh` calls it only with
  `TC_READONLY=true`. If it fails or there was a Cisco error (later installation needs a
  writable system), the device stays writable, with a warning in the report.
- Technique: dracut module `overlayfs` (in `dracut-core`, no extra package), kernel parameter
  `rd.overlay=tmpfs:size=50%`. Under dracut the package `overlayroot` is only an alias for it and
  does not evaluate `/etc/overlayroot.conf`.
- Switch: `tc_readonly` in `/boot/grub/grubenv`. `/etc/grub.d/06_thinclient_readonly` sets
  `$tc_overlay` from it, which is in `GRUB_CMDLINE_LINUX_DEFAULT`. Switching needs no `update-grub`, and
  the recovery entry always boots writable.
- `have_grubenv` is emptied in read-only mode. Otherwise GRUB saves `recordfail` at every boot,
  the system cannot delete it, and the menu would appear for 30 s every time.
- Skipped in read-only mode (`ConditionKernelCommandLine=!rd.overlay`): apt/fwupd timers, snapd
  (would fill the RAM), swap file (does not work on overlayfs), `/boot/efi` (would not be under the
  write layer).
- Legacy BIOS: same technique without changes. `grub-pc` reads `/boot/grub/grubenv` and
  `/etc/grub.d` just like GRUB under UEFI; `boot-efi.mount` does not exist there, and systemd ignores
  the drop-in for it. The terminal lock does not depend on the boot mode.
- The machine ID is generated permanently in advance, otherwise every boot would be a "first boot".

## Remote support (VNC, from v0.4.3, default on with consent)
- The package `tigervnc-scraping-server` (universe) is always installed, so that remote support can be
  switched on later without internet. `X0tigervnc` transmits the existing X session `:0` (the kiosk runs
  under X11); it does not start its own desktop.
- Switches `TC_VNC` / `TC_VNC_CONSENT` in `thinclient.conf` (if they are missing, both count as on).
  `thinclient-vnc` (`src/payload/scripts/thinclient-vnc.sh` → `/usr/local/sbin/thinclient-vnc`) sets them,
  in read-only mode also on the disk (like `thinclient-rdp`).
- No service: `thinclient-vnc session` starts the server only for one session, as `user` with its
  `.Xauthority`, only on `127.0.0.1`, without a VNC password (`-SecurityTypes None`), with
  `-MaxDisconnectionTime 60` and `-AcceptSetDesktopSize=0` (otherwise the viewer sets the thin client's resolution to its window size and it stays that way; seen on the device, the viewer also starts with `-RemoteResize=0`). Consent via zenity (60 s), notice as a critical desktop notification (`notify-send -u critical` on the session bus of `user`, does not expire, is visible over full-screen FreeRDP; closed at the end via `gdbus` CloseNotification; `zenity --notification` ends immediately and showed nothing),
  logging via `logger -t thinclient-vnc`. Enter, end of SSH or end of the server ends everything.
- Windows: button **Bildschirm** (screen) → `ssh -L <freier Port>:127.0.0.1:5900` with embedded
  `thinclient-vnc`. An invisible watcher waits for the VNC greeting (`RFB `) on the local port and
  then starts the TigerVNC viewer. The viewer is not in the repository and not on the stick
  (license/size); it is downloaded on first use and checked against a fixed SHA-256.
- Rejected: x11vnc (older, less maintained), VNC password (would be another secret on the stick and
  device, with no benefit over the SSH tunnel), a permanently running service.

## Remote access via Tailscale (from v0.8.0, default off)
- Switches `TC_TAILSCALE`, `TC_TAILSCALE_SERVER` (empty = tailscale.com, otherwise Headscale) and `TC_TAILSCALE_TAGS`
  in `thinclient.conf`. The auth key is only in `autoinstall\tailscale-authkey` on the stick and is never read into a
  variable; `tailscale up` gets it as `--auth-key=file:<path>`.
- `late.sh`: package source `pkgs.tailscale.com/stable/ubuntu` (deb822, `Signed-By`), signing key with a fixed
  SHA-256 (fingerprint `2596A99EAAB33821893C0A79458CA832957F5868`), package `tailscale`, plus `nftables`.
  `unattended-upgrades` gets the origin `origin=Tailscale`.
- Joining during the installation already: `tailscaled` from the target system runs briefly in the live system
  with userspace networking (`--tun=userspace-networking`, no tun), state directly in `/var/lib/tailscale` of the
  target system, socket of its own. So the tailnet IP and device key (`nodekey:`) appear in the report. State
  `Running` or `NeedsMachineAuth` (waiting for approval) counts as joined.
- If that fails: key to `/etc/thinclient/tailscale-authkey` (0600 root), service `thinclient-tailscale-join`
  tries at every start (every 2 minutes on failure) and deletes the key after joining, in read-only mode
  also on the disk (including `/var/lib/tailscale`).
- `tailscale up` with `--advertise-tags`, `--accept-routes=false`, `--accept-dns=false`, `--ssh=false`: the customer's
  network and DNS stay untouched, no Tailscale SSH (own `sshd` with key).
- Firewall: service `thinclient-tailscale-fw` loads `/etc/thinclient/tailscale.nft` (table of its own
  `inet thinclient_tailscale`, input hook): from `tailscale0` only `tcp dport 22` and replies, everything else
  dropped. Drop-in for `tailscaled`: `Requires=`/`After=` firewall, `ExecCondition=thinclient-tailscale enabled`
  (runs only with `TC_TAILSCALE=true`). `thinclient-tailscale off` sets the switch (in read-only mode also on the
  disk) and stops the service, without `tailscale down` (that would be stored).
- Values from the coordination server's answer (name, IP, state) are cut to harmless characters and taken
  over without `eval`.
- Rejected: Tailscale SSH (a second access next to our own keys), keeping the key on the device, static
  binaries without a package source (no automatic updates), approving devices via API in the ThinClientManager
  in v0.8.0 (would need a powerful API secret; planned for v0.8.1 with an OAuth client with the "devices" scope only).

### Tailnet in the ThinClientManager (from v0.8.1)
- Settings in `settings.json` under `Tailnet` (server, tags, client ID, access for). Secret or API key in the vault
  (`Tailnet/API-Zugang`; in older vaults the group is created on the first save).
- Tailscale: exchange the OAuth client for a token (`POST https://api.tailscale.com/api/v2/oauth/token`,
  `client_credentials`, token valid 1 hour, memory only), devices `GET /api/v2/tailnet/-/devices`, approval
  `POST /api/v2/device/<nodeId>/authorized` with `{"authorized":true}`, removal `DELETE /api/v2/device/<nodeId>`.
  Required scope: `devices:core` (requires tags when it is created).
- Headscale: API key as `Bearer`, devices `GET /api/v1/node`, removal `DELETE /api/v1/node/<id>`. No approval
  step (devices joined with an auth key are in at once).
- All calls go through `Invoke-TcmTailnetApi` (time limit 20 s, no retry, clear message for 401/403/404); the
  tests replace exactly this function.
- Matching inventory → tailnet: node key from the report (`Tailnet-Geraet`), otherwise tailnet IP, otherwise name
  (only with exactly one match). Approve and remove only for devices with a configured tag. Result with timestamp
  in the inventory under `Tailnet`; the values from the report under `TailnetReport`.
- Reachability (`Test-TcReach`, shared with the overview page): LAN IP, then name, then tailnet IP (`TailnetIp`
  from the report or from the last tailnet lookup). `Status abfragen` (query status) does not store a tailnet IP
  as the LAN IP.
- Rules: `New-TcmTailnetPolicy` creates HuJSON from the tags (Tailscale with `ssh` and `tests`, Headscale without,
  because Headscale does not know `autogroup:admin` and `tests` is not checked).

## Security decisions
- `known_hosts` with the real host key is written to the report folder. `connect.cmd` uses
  it, so the first connection is already verified. Nevertheless, as required,
  `accept-new` is in it.
- `connect.cmd` (created by `write_connect_cmd` in `common.sh`): key into a unique
  folder `%TEMP%\tc-ssh-<Zufall>`, ACL via `icacls` read-only for the current user
  (inheritance removed). After `ssh` the folder is always deleted (the error code is
  remembered before and passed on at the end). At start, old `tc-ssh-*` folders are removed; this
  covers the case that the window was closed hard (batch has no `finally`).
- Overview page (`src/windows/Thin-Clients-Uebersicht.ps1`): own small HTTP server on
  `TcpListener` at 127.0.0.1 with a random port (built-in tools, tested without administrator rights). Reads `reports\` again on every request. Protection: random key
  (48 hex) in the URL, actions only via POST with the header `X-Tc-Token` (other sites would need
  a CORS permission for that), Host header must be `127.0.0.1:<port>` (DNS rebinding), CSP without external
  sources, files only under `logs\`. Connect/updates open a separate PowerShell window
  (`-Run`), which puts the key into `%TEMP%\tc-ssh-<GUID>` like `connect.cmd` and starts `ssh` with
  `HostKeyAlias=<gerätename>` and `StrictHostKeyChecking=yes`: this way the host key is checked against
  `known_hosts` from the stick even with a new IP. The update script goes Base64-encoded
  over the SSH command line (no quoting problems), refuses when `rd.overlay` is active and
  asks before the reboot. Reachability: parallel TCP connection to port 22, first IP, then name.
- "Stick verwalten" (manage stick) (v0.4.0, `-Manage`): rebuilding and managing write the stick files with the same
  functions (`Write-TcBootFiles`, `Write-TcDataFiles`). Settings come from `thinclient.conf`
  (`Read-TcStickSettings`); passwords stay hashes, empty fields keep the previous hash. Build ID,
  ISO content and legacy BIOS boot stay, so that GRUB still finds the stick via `.disk/tcboot-<Build-ID>`.
  The hidden boot partition briefly gets a drive letter (first
  `Add-PartitionAccessPath`, otherwise type temporarily `0x0C` as during the build); it only writes if
  the marker with the stick's build ID is there. Then type back to `0xEF` and a check that
  GRUB boot code and boot flag in the MBR are unchanged. Script folders are emptied before copying
  (`late.sh` installs every `thinclient-*.sh`).
- Updating: latest release via the GitHub API, ZIP only with a matching SHA-256 from the `digest` field
  (if it is missing, abort). Then the **new** builder writes the stick with `-ApplyTo <Laufwerk>` and the
  settings from the stick. `-ApplyTo` is therefore an interface between versions and must be kept.
- Backup `.tcbak`: ZIP in memory, then `TCBAK1` | rounds (Int32) | salt (16) | IV (16) |
  AES-256-CBC | HMAC-SHA256 over everything before it. Key (64 bytes, 32 each for AES and HMAC) via PBKDF2-SHA256
  (`Rfc2898DeriveBytes`, 600 000 rounds). Decryption happens only after the HMAC is verified; when unpacking
  only fixed paths are allowed (`autoinstall/thinclient.conf`, `autoinstall/rdp-autologin`, `reports/…`,
  `payload/cisco/<Datei>`); configuration and RDP password are not stored as files.
- sshd drop-in `00-thinclient.conf`: the name starts with 00, because with sshd the first value wins
  and e.g. `50-cloud-init.conf` would otherwise take precedence.
- cloud-init (if present in the target system): `ssh_deletekeys: false`. Otherwise the host keys
  would be regenerated at first boot, and the fingerprint in the report would be wrong.
- Values from the GUI are checked by regex for allowed characters and quoted safely in shell
  configurations (protection against injection).
- All text files for Linux are written with LF (`.gitattributes` plus normalisation in the
  build script).
