# Tests

[Deutsch](../TESTS.md)

What is tested, in which setup, and what is not. As of: v0.3.2 (December 2026).
Terms: [Glossary](GLOSSARY.md).

**Important:** All installation tests ran in virtual machines. v0.3.2 has not yet been tested on real
thin client hardware.

## Test environment

- **Thin client:** virtual machine (QEMU/KVM under Proxmox), 2 cores, 4 GB RAM, 32 GB disk,
  network via DHCP.
- **Firmware:** either UEFI (OVMF) with Secure Boot and the Microsoft keys, or
  legacy BIOS (SeaBIOS).
- **Stick:** virtual 16 GB USB stick (USB 3, removable media), built under Windows 11 Pro with
  Windows PowerShell 5.1.
- **RDP target Linux:** Debian 13 with Xfce and xrdp 0.10.1 (TLS, without NLA).
- **RDP target Windows:** Windows 11 Pro with NLA (TLS), local account with domain = computer name.
- All tests in fast mode (full CPU). There are no measurements on weak hardware.

## Tested setups

### UEFI + Secure Boot · FreeRDP · Linux server (xrdp)

- The stick boots with Secure Boot, a warning with a 15-second countdown appears.
- The installation runs through on its own (about 15–17 min), report with "UEFI (Secure Boot an)" (UEFI, Secure
  Boot on), no warnings, stick check OK, then the device switches off.
- After switching on, the logon dialog appears on its own; Enter in the password field connects.
- Session in full screen, the certificate is remembered without a prompt, the German keyboard layout arrives.
- Log off on the server → logon dialog appears again immediately.
- Server off → "Warte auf Firmen-PC" (waiting for office PC); server back → logon dialog on its own (about 50 s).
- Server gone when clicking "Verbinden" (connect) → after about 10 s "Warte auf Firmen-PC".
- Second boot with the stick plugged in → menu "bereits installiert" (already installed), then the internal disk boots.

### Legacy BIOS · FreeRDP · Linux server (xrdp)

- The BIOS boots from the stick (GRUB 2.12), the installation runs through on its own.
- Report "Bootmodus: Legacy-BIOS" (boot mode: legacy BIOS), log "grub-pc ist installiert" (grub-pc is
  installed), disk GPT with BIOS boot partition.
- Boot from the disk → kiosk → RDP session.
- Second boot with the stick plugged in → menu "bereits installiert" → after 10 s the internal
  disk boots. (A bug was found here, fixed and retested.)

### Legacy BIOS · FreeRDP · Windows 11 with NLA

- Wrong password → message "Verbindung fehlgeschlagen … Benutzername/Passwort prüfen" (connection failed …
  check user name/password), then the logon dialog on its own.
- Correct password → Windows session in full screen, mouse and German keyboard work.
- Log off on the server → logon dialog appears again immediately.
- Server off → "Warte auf Firmen-PC", after about 3 min "Der Firmen-PC … ist nicht erreichbar" (the office
  PC … cannot be reached), then a new attempt automatically.

### UEFI + Secure Boot · FreeRDP · Windows 11 with NLA, server name via mDNS

![Windows desktop in full screen on the thin client after logon with FreeRDP](../bilder/test-uefi-freerdp-windows.png)

- Server entered as a name instead of an IP (`firmen-pc.local`, resolved via mDNS in the local network).
- Installation without warnings, report "UEFI (Secure Boot an)".
- The logon dialog appears on its own, Enter connects, Windows session in full screen.
- You can see the flow in the picture on the [start page](../../README.md).

### UEFI + Secure Boot · FreeRDP · Windows 11 with NLA · automatic logon (v0.3.0)

- Installation without warnings, report "RDP-Anmeldung: AUTOMATISCH als …" (RDP logon: AUTOMATIC as …). The
  Windows password is in no log and no report, neither on the stick nor on the PC (searched in plain text and
  Base64-encoded), the secrets check reports "OK".
- After switching on, the device connects without a logon window.
- Log off on the server → prompt "Die Verbindung zum Firmen-PC wurde beendet." (The connection to the office PC
  was closed.) with "Verbinden".
- Password changed on the server → **one** failed attempt, message "Automatische Anmeldung
  fehlgeschlagen" (automatic logon failed), then the window "Anmelden als …" (log on as …) with only one
  password field.
- In this window: Enter connects; wrong password → message; "Anderer Benutzer" (other user) opens the
  window with user name and password; logon with it succeeds.
- Found and fixed: a click on "Verbinden" without a password caused a failed attempt
  (counts towards the account lockout). Now it does not connect without a password (automatic test; not yet
  retested on the device).
- "Benutzername merken" (remember user name) is only tested automatically (same windows as above).
- Second run with placeholders (`firmen-pc.local`, account "Max Muster"): switch on the device →
  Windows desktop without a single input.

![Automatic logon: Windows shows "Willkommen, Max Muster" (welcome), without input on the thin client](../bilder/anmeldung.png)

### UEFI + Secure Boot · Remmina · Windows 11 with NLA

- Remmina starts on its own in full screen after login, its own logon form with the domain filled in.
- Wrong password → Remmina asks again (without an error message).
- Correct password → Windows session, mouse and German keyboard work.
- Log off or "Schließen" (close) → logon starts over.
- Difference to FreeRDP: Remmina asks about the server certificate once after every restart.
- v0.3.1, "Benutzername fest" (fixed user name) (`max`, server `firmen-pc.local`): Remmina shows the user
  filled in, type the password, Enter → Windows desktop.

![Remmina: user max preset, only enter the password](../bilder/anmeldung-remmina.png)

### Building the stick in FIPS mode (v0.3.2)

- Windows VM with FIPS mode switched on (`FipsAlgorithmPolicy`): the code up to v0.3.1 aborts with
  "nicht Teil der FIPS-überprüften kryptographischen Algorithmen" (not part of the FIPS-validated cryptographic
  algorithms) (MD5), as reported on an office PC.
- Working under FIPS: password hash SHA-512-crypt (official test vector), random salt, SHA-256 check.
- Stick built with v0.3.2 and installed (UEFI + Secure Boot): installation successful, stick check OK.
  The installer's media check reports `skip`; so the shortened checksum list does no harm.
- Complete build with v0.3.5 under FIPS (Windows VM, `FipsAlgorithmPolicy=1`, MD5 verifiably blocked):
  release ZIP downloaded from GitHub (SHA-256 checked), build via the window route onto a virtual disk
  (`-VhdxPath`, because the test stick cannot be attached to this VM). Successful twice: once
  with the ISO from the cache, once with a fresh ISO download and SHA-256 check. Password hashes created under
  FIPS, no plain text on the disk, boot sectors checked.
- This virtual disk was not booted; the installation with identical code is tested above.
- **Real stick under FIPS (v0.3.5):** The build VM itself ran in FIPS mode (MD5 and SHA1Managed in
  Windows PowerShell 5.1 verifiably blocked). Build via the window route onto the test stick: successful.
  Installation from it (UEFI + Secure Boot): SUCCESSFUL after 28 minutes, stick check OK, no secrets
  in the logs. Second build with an empty cache: ISO, GRUB package and GPL text freshly downloaded and
  checked with SHA-256, successful. All automatic tests and the self-test pass under FIPS.
- **Nothing failed** under FIPS. Under Windows the builder only uses SHA-256, SHA-512 and the
  Windows random number generator; MD5 and SHA-1 do not occur (automatic test).

### Building the stick via the window route (v0.3.4/v0.3.5)

- The build ran in the same background runspace as in the window (test switch `TC_BUILD_VIA_RUNSPACE=1`),
  also past the point where v0.3.2 aborted in the window.
- Installation from the stick (UEFI + Secure Boot): successful, stick check OK, secrets check OK.
  Duration this time about 29 minutes; during the installation the live desktop is visible at times.
- New automatic tests: every PowerShell file without syntax errors; the background build receives every
  function it needs (both with a counter-check).

### Read-only mode and terminal lock (UEFI + Secure Boot)

- Disk write-protected, test file gone after restart, switching off and on by command with restart.
- `user` gets "Keine Berechtigung" (no permission) for the terminal, `admin` may start terminals.
- No failed system service.

### UEFI + Secure Boot · FreeRDP · Windows 11 with NLA · read-only mode · certificate change (v0.3.7)

- Installation without warning; new check of the automatic logon (LightDM) and of the sudo permission
  for `thinclient-persist` passed.
- First boot: automatic logon, kiosk, connection via the new route (`/args-from:fd:3`).
- "Benutzername merken" in read-only mode: name still there after restart.
- Windows creates a new RDP certificate, thin client restarted: the question "Sicherheitszertifikat
  hat sich geändert" (security certificate has changed) appears (the old certificate survived the restart).
  After "Annehmen" (accept) it connects again.
- The first run with `/args-from:stdin` hung at this point without a message; fixed afterwards and
  installed again.

![Question about a changed server certificate](../bilder/test-zertifikat-geaendert.png)

### UEFI + Secure Boot · FreeRDP and Remmina · Windows 11 with NLA · do not check certificate (v0.3.8)

- Stick with "Zertifikat des RDP-Servers nicht prüfen" (do not check the RDP server's certificate): summary,
  build log and report point out the risk, the installation ran through without warning.
- FreeRDP, read-only mode, "Benutzername merken": first connection without a prompt. Then
  Windows creates a new RDP certificate. After logging off, the thin client still connects immediately, without
  a question about the certificate (picture).
- Remmina, enter user name and password: Remmina connects without the usual
  certificate question on the first connection.
- The switch `thinclient-rdpcert` on the device is so far only covered by the automatic tests.

![Logon again after certificate change, without a prompt](../bilder/test-zertifikat-nicht-pruefen.png)

### UEFI + Secure Boot · overview page on the Windows PC (v0.3.9)

- Stick built, thin client installed (read-only off), then `Thin-Clients-Uebersicht.cmd`
  started directly from the stick: the browser opens the list with the device, version, date and
  "erreichbar: ja" (reachable: yes) (picture, IP and device name replaced by placeholders).
- **Verbinden** (connect): SSH window as `admin`, without a prompt about the host key (checked via the
  device name). After closing, the temporary key is deleted.
- **Updates:** asks for the password of `admin`, installs the updates, cleans up old kernels and
  asks about the restart. After "j" (y) the device restarts and is back in the kiosk.
- Afterwards on the device `sudo thinclient-readonly on` and restart (so `thinclient-readonly`
  is also tested on the device): **Updates** then refuses with a notice ("Nur-Lesen-Modus ist eingeschaltet",
  read-only mode is switched on).
- **Log:** shows status, report and the list of diagnostic logs.
- Whether Windows shows a firewall prompt when the overview starts could not be clarified
  for sure in this run (an open prompt from an earlier test was already on the screen).

![Overview page with the installed test thin client](../bilder/test-uebersicht.png)

### UEFI + Secure Boot · manage the stick · progress display · updates later (v0.4.0)

- **Stick verwalten** (manage the stick) on a stick from v0.3.9 (on the Windows PC, program as administrator):
  - "Vorhandenen Stick verwalten" (manage existing stick) → updated to v0.4.0: `builder\` and
    `Stick-verwalten.cmd` are on the stick, SSH keys and reports unchanged, boot area (MBR) unchanged.
  - **Einstellungen ändern** (change settings) (protection and terminal lock off): afterwards this is in the
    configuration and in the stick's boot menu; the boot partition is hidden again.
  - **Sichern** (back up) and **Wiederherstellen** (restore): all 39 files (reports, keys, settings)
    restored byte-identical; a wrong password and a modified backup are detected.
  - **Neu bauen** (rebuild) from the program on the stick itself: stick wiped and rewritten with Xubuntu 26.04.1,
    all 39 report files restored unchanged (checksums compared), no leftovers in the
    temp folder.
- Installation from the managed stick: report "Builder v0.4.0", the changed setting (terminal
  allowed) has arrived, stick check OK, device switches off.
- **Progress display:** after the countdown, "THIN CLIENT WIRD INSTALLIERT" (thin client is being installed)
  appears with step 1–6, running time and device name; the installation runs through without hangs, at the end
  the report comes.
- **Updates later** (new default): installation 13 instead of 18.5 minutes (2 cores, 4 GB). The
  update step takes 3 seconds, the lock is removed again afterwards, the report says "Updates:
  NICHT bei der Installation" (updates: NOT during installation).
- **Buttons of the overview on the installed device** (Windows 11 with NLA as office PC):
  - **RDP**, read-only off: user set, logon type "automatisch" (automatic), password saved
    (two different entries are rejected), restart → the device is in the Windows session without a
    dialog.
  - Switch **Nur-Lesen** (read-only) on → after the restart the system runs as an overlay.
  - **RDP** with read-only on: a notice appears, logon type back to "Benutzername merken",
    password deleted, restart → both are kept (also on the real disk), read-only
    stays on, the logon dialog appears again.
  - **Updates** with read-only on: "n" changes nothing; "j" switches read-only off and restarts.
    Then **Updates**: 391 packages updated, old kernel removed (about 9 min). Then
    **Nur-Lesen** on again → new kernel, overlay active, no updates pending, kiosk starts.

![Progress display during the installation (device name replaced by a placeholder)](../bilder/test-fortschritt.png)

### UEFI + Secure Boot · FreeRDP · Windows 11 with NLA · two RDP connections (v0.4.1)

- Stick switched to two connections with **Einstellungen ändern**: 1 = "Windows (eingeben)"
  (Windows, enter) (remember user name), 2 = "Windows automatisch" (automatic logon with a test account). The
  summary names both, the warning about the saved password comes for connection 2.
- Installation 16 minutes (2 cores, 4 GB, updates later). The report names "RDP-Verbindungen: 2"
  (RDP connections: 2) with both names.
- First boot: **selection list** "Mit welchem PC verbinden?" (which PC to connect to?) with both connections.
  - "Windows automatisch" → into the Windows session without a dialog.
  - Logged off in Windows → the list appears again.
  - "Windows (eingeben)" → logon dialog with the name of the connection in the title.
  - **Abbrechen** (cancel) in the logon dialog → back to the list.
![Selection list with two RDP connections (server address replaced by a placeholder)](../bilder/test-auswahlliste.png)

### UEFI + Secure Boot · FreeRDP · Windows 11 with NLA · several RDP connections · read-only mode (v0.4.1/v0.4.2)

- Stick with two connections and read-only from the installation on. Installation 12.5 minutes, report:
  "Nur-Lesen-Modus: EIN" (read-only mode: ON) and both connections.
- The selection list also appears with read-only active. The automatic logon (connection 2)
  leads into the Windows session without a dialog.
- Button **RDP** of the overview (via SSH as `admin`):
  - `n` creates connection 3, then domain and "Benutzername merken" for connection 3 (`w` → 3).
    After the restart it is in the list, read-only stays on.
  - Logon via connection 3, logged off in Windows: the user name is then also on the
    real disk. After the restart connection 3 only asks for the password.
  - `x` deletes connection 3; this too is kept after the restart.
- **Found during this and fixed in v0.4.2:**
  - In v0.4.1 the RDP button did not start because the command line was too long.
  - The remembered name of a deleted connection was left behind.
  - Checked on the device after the fix: creating and deleting a new connection 3 removes the old
    name, also under `/run/rootfsbase`.

![Connection 3 after the restart in read-only mode: only the password (address and user replaced by placeholders)](../bilder/test-nurlesen-gemerkt.png)

### UEFI + Secure Boot · FreeRDP · Windows 11 with NLA · remote support with consent (v0.4.3/v0.4.4)

- Stick with v0.4.3 freshly installed (about 13 min). Report: "Fernwartung (VNC) : an, Benutzer muss
  jedes Mal zustimmen" (remote support (VNC): on, user must consent every time), no warning, VNC server installed.
- A Windows session runs in full screen on the thin client. Button **Bildschirm** (screen) (test driver with the
  same script, tunnel and watchdog as the overview):
  - The first time, the overview downloads the viewer; the checksum matches.
  - The window "Fernwartung – Erlauben?" (remote support – allow?) appears **above** the full-screen session.
  - After "Erlauben" (allow) the viewer opens. On the device there is exactly one connection from `127.0.0.1`.
    The server only listens on localhost.
  - "Ablehnen" (decline) ends without a server; the system log names consent, start, end and refusal.
- Menu: `z` (with warning and prompt) switches consent off and on again. `e` switches
  remote support off; then "Bildschirm" refuses and offers to switch it on.
- **Found during this and fixed in v0.4.4:**
  - The viewer set the thin client's resolution to 800x600, and it stayed that way. Now the
    server refuses size changes, and the viewer does not request any. Checked on the device afterwards: the
    resolution stays at 1280x800.
  - The notice "Fernwartung aktiv" (remote support active) did not appear because `zenity --notification` exits
    immediately. Now it is a message that does not expire. Checked on the device: it is visible above the
    full-screen session and disappears when the session ends.
  - Closing the viewer did not end the session: the viewer came back immediately. Now the
    session ends a few seconds after closing. Checked on the device: no new viewer, notice gone.
- Not checked on the device (only simulated): remote support without consent and installing the
  VNC server later on an older device. Under Windows the viewer does not always appear in the foreground;
  then click it in the taskbar.

!["Fernwartung – Erlauben?" prompt above the Windows session in full screen](../bilder/test-vnc-zustimmung.jpg)

![During remote support: notice "Fernwartung aktiv" at the top right](../bilder/test-vnc-aktiv.jpg)

### UEFI + Secure Boot · wipe confirmation (v0.4.5)

- Stick updated to v0.4.5 via "Stick verwalten", for the test the protection for already
  installed thin clients off, confirmation on. Test VM with an installed thin client (disk not empty).
- Boot from the stick: instead of the countdown, "ACHTUNG – DIESE PLATTE IST NICHT LEER" (warning – this disk is
  not empty) appears with disk, size, partition table, both partitions and a four-digit code.
  - Only Enter: does not count as an attempt. Wrong code twice: "Falscher Code (2 von 3 Versuchen)"
    (wrong code, 2 of 3 attempts), the code stays the same.
  - Third wrong code: "ABGEBROCHEN – ES WURDE NICHTS GELÖSCHT" (aborted – nothing was deleted), the VM switches
    off. On the stick the note is in `reports\abgebrochen.txt`, no report folder was created.
    After that the VM boots without the stick into the kiosk as before: the disk is unchanged.
  - New boot, correct code: the installation starts immediately, without the 15-second countdown, and
    runs through successfully (about 14 min).
- Then protection on again: boot from the stick shows the menu "Thin Client ist bereits installiert" (thin client
  is already installed). "NEU INSTALLIEREN" (reinstall) selected: no code (log: "Im Startmenue NEU INSTALLIEREN
  gewaehlt – keine weitere Rueckfrage" (REINSTALL selected in boot menu – no further prompt)), 15-second
  countdown, installation successful.
- Installed device: no GRUB password set (`/etc/default/grub`, `/etc/grub.d`). The
  hidden boot menu could not be opened via the test environment (keys arrive too late); the
  route for resetting the password via GRUB is therefore **not tested**.

!["ACHTUNG – DIESE PLATTE IST NICHT LEER" with the disk contents and a four-digit code](../bilder/test-loeschen-code.png)

### Central folder, sync, backup (v0.7.0)

- Windows 11 Pro, Windows PowerShell 5.1 and PowerShell 7, user **without** administrator rights. Two
  "staff members" as two data folders on one PC, central folder locally and via the network share
  `\\localhost\…` (SMB).
- Sync: upload, fetch, change and delete arrive at the other side; syncing again changes nothing. The
  same file changed or newly created on both sides: conflict, both versions are kept, and syncing
  again does not overwrite anything either. Both resolutions (keep local, take central) checked.
  Folder not reachable: message, nothing changed.
- Lock: second attempt locked (message names the user), someone else's lock stays, an orphaned one
  (30 min old) is taken over. **Two real processes at the same time** each increment a counter 25
  times under the lock: result 50, nothing lost.
- Vault merge with the real `keepassxc-cli`: only local or only central → copied; entries from both
  sides arrive everywhere; a locked vault is not synced (message). Master password changed by A: A is
  asked for the old one, after that the new one applies centrally; B (old password) is asked for the
  new one, a wrong one is rejected, after that B has all entries and the new password.
- Audit log `audit.log` with Windows user, computer and actions; no passwords in the central folder,
  the audit log or the sync files. Automatic backups: of 36, the newest 30 are kept.
- Backing up the data: short password rejected, file encrypted, wrong password → error; preview
  (replaced / new / equal) is correct; restoring brings back the old state, later files stay, previous
  state saved; a backup with `../` in a path is rejected.
- Window started with an open conflict (Backup tab, see picture). Found and fixed in doing so: the
  conflict list stopped with an error dialog.
- `schnellstart.ps1` in Windows PowerShell 5.1 started from PowerShell 7 (module path inherited):
  checksum and extraction work. The original error could not be reproduced on this PC; the fix sets
  the module path like `Start.cmd` and no longer needs `Get-FileHash`.
- **Not checked:** two real PCs on a real network drive of a server, slow or dropping network
  connections during the sync, the dialogs (question at start/exit, password prompt during the sync,
  restore preview) by a human.

![ThinClientManager v0.7.0: Backup tab with a conflict (example data)](../bilder/manager-abgleich.png)

### Remote access via Tailscale (v0.8.0)

- Shell test `tests/test-tailscale.sh` (52 checks) with a stand-in for `tailscale`: on/off (kept on the disk in
  read-only mode), joining with pending approval and with a Headscale server, key only as `--auth-key=file:`
  (never on the command line, not in output and log), key deleted after joining, kept after a failure; tags and
  servers with special characters rejected; server answers containing `$(...)` are not executed.
- `test-diag-logs.sh`: `tskey-...` is removed from the diagnostic logs.
- `Test-StickVerwalten.ps1`: off by default, key never in `thinclient.conf`, file on the stick, warning in
  `LIESMICH.txt`, reading from the stick, backup and restore with key, unticking deletes it; invalid input rejected.
- Package source `pkgs.tailscale.com/stable/ubuntu` for 26.04 (`resolute`) and the fingerprint of the signing key
  checked by hand. Tailscale for Windows installed and logged in on the admin PC.
- **On the device (VM, UEFI + Secure Boot, read-only mode on, tailscale.com, tailnet without device approval):**
  joined during the installation already, the report shows "Tailscale: an, verbunden" (on, connected) with tailnet IP,
  name and device key. After restarting from the disk, the device is visible in the tailnet as a tagged device
  (`tag:thinclient`). SSH as `admin` with the key from the stick over the tailnet IP: works, host key matches
  known_hosts from the report. `tailscaled` and the firewall rule run, the join service does not start (no key
  left), the key is deleted on the device. From the tailnet only port 22 is reachable (5900, 3389, 80, 631 closed;
  ping does not arrive).

  ![Report excerpt: Tailscale on, connected; tailnet address, device key and IP covered](../bilder/report-tailscale.png)

- **Not yet checked:** device approval (waiting state), joining at first start after a failure,
  `thinclient-tailscale on/off` on the device, the firewall rule on its own (the tailnet rules allow only port 22
  anyway), Headscale.

### Tailnet in the ThinClientManager (v0.8.1)

- `Test-Manager.ps1`, section 10b (29 checks), the API is replaced by a dummy: Tailscale lines from the report into
  the inventory; reachability uses the tailnet IP if LAN and name fail (real TCP port); OAuth token via POST with the
  secret from the vault; device list; matching by node key; approve and remove with the right addresses; devices
  without a thin client tag are not touched (no API call); ambiguous name without a match; Headscale (API key,
  `/api/v1/node`, no approval); missing fields in the answer; generated rules are valid HuJSON; the secret appears
  nowhere outside the vault.
- Field names and addresses of the APIs checked in the sources (Tailscale Go client `devices.go`, Headscale
  `hscontrol/api/v1/nodes.go`, v0.29.8) and in the docs (OAuth token, scope `devices:core`).
- Window really started (invisibly): tab Thin Clients with the new buttons, tab Einstellungen (settings) with the
  tailnet section.

  ![ThinClientManager v0.8.1: settings, tailnet section](../bilder/manager-tailnet.png)

- **Against the real Tailscale (2026-12-25, test tailnet, OAuth client, VM from the v0.8.0 test):** functions of the
  ThinClientManager with a separate test vault. Secret in the vault, token fetched via OAuth (valid for 1 hour).
  Report folder (a copy) imported; the device is found by the node key from the report (tagged, approved, online).
  Reachability: LAN address set to an invalid one, the tailnet IP is used. Status query and SSH as `admin` over the
  tailnet IP with key and known_hosts from the vault: works. "Im Tailnet freigeben" (approve in tailnet): API call
  without errors, noted in the inventory. "Aus Tailnet entfernen" (remove from tailnet): device gone from the device
  list, port 22 over the tailnet IP no longer reachable afterwards, a new query reports "not found in the tailnet",
  log and inventory with timestamp. The existing tailnet rules (only `tcp:22` from admins to `tag:thinclient`) apply.
- **v0.8.2, warning about the rights of the OAuth client:** `Test-Manager.ps1` (4 new checks): `devices:core` without
  a warning, `all` and additional rights warn, read only warns, empty does not warn; the warning is in the log, the
  secret is not. With the real token of the test tailnet (scope `all`) the warning appears.
- **v0.8.3, speed:** `tests/Bench-Manager.ps1` with 200 generated devices, median, Windows PowerShell 5.1, local disk,
  v0.8.2 → v0.8.3: checking one switched-off device 4188 → 1517 ms, 50 devices 4624 → 1608 ms, inventory
  963 → 652 ms, looking for new reports 1772 → 625 ms, checksums (800 files) 511 → 219 ms, sync without changes
  1246 → 651 ms, first sync 6770 → 3874 ms (single run). `Test-Manager.ps1`: 6 new checks (address priority, one
  time limit, report fields). **Not checked:** sync over a real network drive, freezing when a network drive is gone
  (only the code is checked), real thin clients.
- **Not yet checked:** approving a waiting device (device approval is off in the test tailnet, the device was
  already approved), Headscale, the dialogs by a human.

### Vault, inventory, import from stick (v0.6.0)

- Windows 11 Pro, Windows PowerShell 5.1 and PowerShell 7, user **without** administrator rights, PC without
  an installed Visual C++ runtime.
- KeePassXC 2.8.0 downloaded from GitHub, checksum checked, runtime DLLs extracted from the included
  Microsoft package (signature checked); `keepassxc-cli` then runs without installation.
- Vault created in a path with spaces, master password with umlauts and spaces.
  The process list was read along during all vault calls: the master password is in no
  command line, in no file under `data\` and `%TEMP%` and not in the log.
- Import from copies of real reports of three test VMs: keys in the vault byte-identical, fingerprint
  as `ssh-keygen -l`, then deleted on the copy, `UEBERNOMMEN.txt` written.
- Error cases (automatic): vault locked, corrupt read-back, key does not match the
  report, same name with a different MAC, older report. Each time the stick stayed unchanged.
- Against a running test VM: **Status abfragen** (query status) (8 s, all fields filled) and **Logs holen**
  (fetch logs) (1 s). Switched-off device or address without a device: message after 6–7 s, last state stays.
  Afterwards no `tc-key-` folder left in the temp folder.
- Master password changed: the old one no longer opens, the new one does, keys still readable.
- **Not checked:** the interactive SSH window with a key from the vault by hand (only
  simulated automatically), the windows for unlocking by a human, Win32-OpenSSH on a
  PC without built-in SSH.

![ThinClientManager v0.6.0: inventory with example devices and vault settings](../bilder/manager-tresor.png)

### ThinClientManager on the Windows PC (v0.5.0)

- Windows 11 Pro, Windows PowerShell 5.1 and PowerShell 7, user **without** administrator rights.
- Window started (invisible, all five tabs saved as a picture): without administrator rights, no
  prompt, log in `data\logs`. With the test stick connected, the Sticks tab shows the stick, the
  Thin Clients tab the 9 devices from its `reports\`.
- `Start.cmd` from the local folder (with spaces) and from the UNC path (`\\localhost\…`): unblocks
  `app\`, starts `app\ThinClientManager.ps1`. With "AllSigned": message, nothing unblocked.
- Helper process for administrator rights simulated **without** UAC prompt (same route, only without "Als
  Administrator" (as administrator)): log and progress arrive in the window, an error is reported, job folder
  deleted afterwards, no plain-text password in the job.
- Self-update from a central folder and from a ZIP with checksum; wrong or
  missing checksum rejected, `app\` unchanged.
- **Not checked:** the real UAC prompt, building a stick via the ThinClientManager and an
  installation with it, the actions in the Thin Clients tab against a running device (they call the same
  windows as the overview, which have been tested on the device since v0.3.9).

![ThinClientManager: Connections and Thin Clients tabs with example data](../bilder/manager.png)

### Older runs (v0.1.x, UEFI + Secure Boot)

- Complete installation from the GPT stick of that time, report, switching off, first boot up to the kiosk.
- Language German and time zone Europe/Berlin in the installed system.
- Building the stick with an umlaut in the Windows user name (only as an automatic test).

## Automatic tests

Run without a thin client and without administrator rights, under Windows with Git Bash:

- `tests/Test-BuildFunctions.ps1`: stick build functions in PowerShell 5.1 and 7 (password hash,
  partition table, boot sectors, configuration). With `-Online` also the downloads.
- `tests/Test-ConnectCmd.ps1`: SSH connection via `connect.cmd`.
- `tests/Test-Uebersicht.ps1`: overview page (evaluation of the reports, protection against foreign pages,
  never serving keys, buttons, reachability, real server start only on 127.0.0.1).
- `tests/Test-StartCmd.ps1`: `Stick-erstellen.cmd` with real cmd.exe (unblocks downloaded
  files, starts the script, shows the pointer to the docs on error).
- `tests/test-late-sim.sh`, `test-install-end.sh`, `test-diag-logs.sh`, `test-hostname.sh`:
  installation scripts with a simulated system (UEFI and BIOS, read-only, terminal lock, error cases).
- `tests/test-helpers.sh`: selection of the target disk (which disk gets wiped), the switches
  on the device (read-only, terminal lock, saving in read-only mode), the Cisco installation
  (package formats, VPN module only), the monitor arrangement as well as progress display and update lock.
- `tests/test-kiosk.sh`: kiosk flow (waiting, logon, error messages, Cisco simulated) and the
  RDP tools on the device (`thinclient-rdpcert`, `thinclient-rdp`, also in read-only mode),
  plus several connections with a selection list.
- `tests/test-vnc.sh`: remote support on the device (`thinclient-vnc`: switch, consent, server only on
  127.0.0.1, end of the session), with dummies for zenity and the VNC server.
- `tests/test-wipe-confirm.sh`: wipe confirmation (empty/non-empty disk, code correct,
  wrong, empty, time expired, no keyboard, "NEU INSTALLIEREN", deselected; never exit 0 without a code).
- `tests/Test-StickVerwalten.ps1`: manage the stick (read and write settings, keep
  passwords, encrypt and check backup, update only with checksum).
- `tests/Test-Manager.ps1`: ThinClientManager (connections without passwords, validation rules, selection for
  the stick, import from stick, administrator rights only via the helper process and without plain-text passwords,
  permissions of the job folder, self-update with checksum, `Start.cmd`, start without administrator rights
  and from the UNC path). `Test-BuildFunctions.ps1` also checks that the window builds a new stick.
- `tests/Test-Readme.ps1` and `tests/Test-PrivateData.ps1`: rules for README and GitHub.

## Not tested

- Real thin client hardware (all installations ran in VMs).
- Cisco Secure Client VPN with a real VPN (only simulated).
- Two monitors.
- Menu item "NEU INSTALLIEREN" in the legacy BIOS menu.
- NVMe or eMMC disks in legacy BIOS mode.
- The Hyper-V guide in [VM-TEST.md](VM-TEST.md).
- Remmina with "Passwort speichern" (save password).
