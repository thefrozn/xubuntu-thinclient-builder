# Troubleshooting

[Deutsch](../FEHLERBEHEBUNG.md)

## First: logs on the stick

Every installation, successful or not, creates a folder on the stick (drive `TCDATA`):

- `reports\<gerätename>\`, or
- `reports\_unbekannt-<Datum-Uhrzeit>\`, if the error came so early that the device name was not yet
  known.

| File / folder | Content |
|---|---|
| `status.txt` | Result: `ERFOLGREICH`, `ERFOLGREICH MIT WARNUNGEN`, `INSTALLIERT, ABER DATEIEN AUF DEM STICK UNVOLLSTAENDIG` or `FEHLGESCHLAGEN` with the reason. On success, the stick check follows for each file (`ok`, `FEHLT`, `LEER`, `PRUEFSUMME FALSCH`). |
| `report.txt` | Hardware, network, versions, warnings. On an error, a short report with the reason. |
| `install.log` | Full log of all steps |
| `logs\FEHLER.txt` | **only on error:** failed step, reason, last 200 log lines. **Start here.** |
| `logs\skripte\` | detailed logs of the installation scripts (`early`, `late`, `error`, `install-cisco`): each step with start, end and exit code. The `*.trace.log` files contain every executed line; the timestamp there counts seconds since 1970. |
| `logs\installer\` | all logs of the Ubuntu installer (Subiquity, curtin, cloud-init) |
| `logs\system\` | system log (`journal.log`), kernel (`dmesg.log`), disks (`lsblk`, `blkid`), network (`ip-a`), hardware (`lspci`, `lsusb`, `cpuinfo`, `free`), boot mode (`bootmodus.txt`, on UEFI also `efibootmgr.txt`) |
| `logs\PRUEFUNG-GEHEIMNISSE.txt` | Result of the search for password hashes and keys in the logs |

After a successful installation you can delete `logs\`.

## Common problems

| Problem | Cause / solution |
|---|---|
| Abort "Diese Implementation ist nicht Teil der FIPS-überprüften kryptographischen Algorithmen" (This implementation is not part of the FIPS-validated cryptographic algorithms) | FIPS mode is switched on on the PC (company policy). Up to v0.3.1 the script used MD5 in one place, which is forbidden in FIPS mode. Fixed from v0.3.2; just use the new version (the quick start line downloads it). |
| "… kann nicht geladen werden … ist nicht digital signiert" (… cannot be loaded … is not digitally signed) | A group policy sets the execution policy and takes precedence over `-ExecutionPolicy Bypass`. Solution depending on the policy: [Windows blocks the script](INSTALLATION.md#windows-blocks-the-script). |
| ThinClientManager: "Der Ordner app fehlt neben Start.cmd" (The folder app is missing next to Start.cmd) | The ZIP was not fully extracted, or `Start.cmd` was copied on its own. Use the whole `ThinClientManager` folder (with `app`, `tools`, `data`). |
| ThinClientManager does not start, no window | Read the log in `ThinClientManager\data\logs\manager-*.log`. If it does not start from the network drive but does start locally, a policy probably blocks scripts from the network: copy the folder locally or ask IT. |
| "Adminrechte wurden nicht erteilt – am Stick wurde nichts geändert." (Administrator rights were not granted – nothing was changed on the stick.) | The Windows prompt was answered with "Nein" (No) or could not appear. Click again and confirm with "Ja" (Yes). Without an administrator account: enter the credentials of an administrator (IT). |
| "Der Vorgang mit Adminrechten endete ohne Ergebnis." (The operation with administrator rights ended without a result.) | The helper process was interrupted. Details in the log (`data\logs` or `%LOCALAPPDATA%\xubuntu-thinclient-builder\logs`). If a **different** administrator account confirms the prompt and the program is on a network drive, that account needs read access to the share. |
| ThinClientManager: "… ist gerade nicht erreichbar" (… is not reachable right now) | The device is off, has a new IP, or you are in a different network (e.g. VPN). The text names the last known state (report or last status). Try again when the device is running. |
| ThinClientManager: "Master-Passwort falsch" (master password wrong) | Check upper/lower case and keyboard layout. The master password cannot be recovered; without it the keys in the vault are lost (then reinstall the devices). |
| ThinClientManager: "KeePassXC konnte nicht geladen werden" (KeePassXC could not be downloaded) | The PC cannot reach github.com, or the checksum does not match (then nothing is extracted). Check network or proxy and try again. Without internet: copy `tools\keepassxc-2.8.0\` from another ThinClientManager of the same version. |
| **Vom Stick übernehmen** (import from stick): "Pruefung fehlgeschlagen … Nichts geloescht" (check failed … nothing deleted) | The key could not be written to the vault without errors (e.g. file locked, disk full). Nothing was deleted on the stick. Look at the cause in the log `data\logs\manager-*.log` and import again. |
| **Vom Stick übernehmen**: "… mit anderer MAC-Adresse" (… with a different MAC address) | Two different devices have the same name (e.g. from two sticks). Nothing imported. Check the report folder; if in doubt, remove the old device from `data\clients\` and import again. |
| Sync: "Zentraler Ordner nicht erreichbar" (central folder not reachable) | Network drive not connected, no VPN, or wrong path (settings). Nothing was changed; keep working locally and sync later. |
| Sync: "Der zentrale Ordner ist gerade gesperrt: …" (the central folder is locked) | A colleague is syncing right now (name and time are in the message). Wait a moment and try again. A lock older than 10 minutes (crash, network gone) is removed by the ThinClientManager itself. |
| Sync: "Konflikte: …" (conflicts) | The same file was changed by you and in the central folder. Nothing was overwritten. Tab **Backup**: choose the conflict, **Beide Dateien zeigen** (show both files), then **Lokale Version behalten** (keep local) or **Zentrale Version übernehmen** (take central), then sync again. |
| Sync: "Tresor: NICHT abgeglichen: Tresor gesperrt" (vault not synced: locked) | The vault was locked during the sync. Settings → **Entsperren** (unlock), then sync again. |
| Sync asks for the new (or old) master password | Someone changed the master password (or you did; then the old one of the central vault is needed). After entering it, the new one applies everywhere. |
| Restore data: "Keine Sicherung des ThinClientManager" (not a ThinClientManager backup) | The file is a stick backup. Use it in the **Sticks** tab (or Backup → **Sicherung auf Stick zurückspielen** (restore to stick)). |
| **Vom Stick übernehmen**: "… aelter als der im Inventar" (… older than the one in the inventory) | The device has been reinstalled since then. The old key is no longer valid; delete the report folder on the stick. |
| Query status: "Der Host-Schluessel stimmt nicht" (The host key does not match) | A different device answers at the address, or the device was reinstalled and the new report has not been imported yet. Import the new report from the stick. |
| Query status: "Anmeldung abgelehnt" (logon rejected) | The key in the vault no longer matches (device reinstalled). Import the new report. |
| ThinClientManager: "Selbstaktualisierung nur im portablen Ordner" (Self-update only in the portable folder) | It runs from the Git folder (development). Use the release ZIP. |
| ThinClientManager: update reports "Umbenennen fehlgeschlagen" (rename failed) | A file in `app\` is open (e.g. in an editor), or a second ThinClientManager is running from the same folder. Close everything and try again; the old version stays active until then. |
| Stick does not appear in the list | Only removable USB drives are shown. Some sticks report themselves as a hard disk: then tick **Auch externe USB-Festplatten anzeigen** (also show external USB hard disks) and check **very carefully**. |
| "Stick zu klein: mindestens … GB noetig." (Stick too small: at least … GB needed.) | Use a larger stick (at least 8 GB). |
| Download aborts | Just start again. The download resumes (`.part` file in the cache: for ThinClientManager `ThinClientManager\tools`, otherwise `%LOCALAPPDATA%\xubuntu-thinclient-builder\cache`). |
| "SHA256 stimmt nicht" (SHA256 does not match) | The file was damaged and has been deleted. Start again. |
| Thin client does not start from the stick | Switch on "USB Boot" in UEFI/BIOS. The stick starts via UEFI (with or without Secure Boot) and via legacy BIOS. Secure Boot can stay on, but must allow the "Microsoft UEFI CA" (third party). On Lenovo/HP this is often called "Allow 3rd party UEFI CA". |
| Stick is not shown in the BIOS (legacy) | Switch on "USB Boot"/"USB Legacy Support" in the BIOS; some devices show USB sticks as "USB-HDD" or under "Hard Disk" → order of the hard disks. On UEFI firmware with CSM: either switch on CSM (then the stick appears without the "UEFI" suffix) or just pick the UEFI entry. If nothing helps: rebuild the stick and search the build log for "Legacy-BIOS: MBR-Startcode und core.img … ok" (`TCDATA\autoinstall\build.log`). |
| Legacy BIOS: black screen with `grub rescue>` or `error: file not found` | GRUB cannot find its files (stick damaged or incompletely copied). Rebuild the stick. The files are on the hidden partition `TCBOOT` under `tcbios\grub\`. |
| Installed, but only starts in the other mode | The thin client is installed in the mode in which it started from the stick (report line "Bootmodus" (boot mode)). If, for example, it was installed via legacy BIOS, the firmware must also start in BIOS/CSM mode afterwards. Otherwise start from the stick again in the desired mode and reinstall. |
| Legacy BIOS: "bereits installiert" (already installed) is not detected | The protection searches for the marker file on all disks that the BIOS offers. GRUB in legacy mode does not see NVMe or eMMC disks without BIOS support. Install such devices via UEFI. |
| Red screen "INSTALLATION FEHLGESCHLAGEN" (installation failed) | The **reason** is shown on the screen, in `status.txt`, `report.txt` and `logs\FEHLER.txt`. Often the network is missing (cable/DHCP) or there is no internal disk ≥ 16 GB. The installation is also aborted if the SSH configuration is invalid (`sshd -t`), `authorized_keys`/`.ssh` of `admin` have wrong permissions, or `admin` was not set up correctly (sudo, password hash, helper user `tcsetup` still present). |
| "Stick (TCDATA) nicht beschreibbar - Logs konnten NICHT gesichert werden." (Stick (TCDATA) not writable - logs could NOT be saved.) | The stick was pulled out during the installation or is defective. Rebuild the stick. |
| "Thin Client ist bereits installiert …" (Thin client is already installed …) | This is the protection against endless reinstallation. For a reinstallation, choose **NEU INSTALLIEREN** (reinstall) in the menu. |
| "ACHTUNG – DIESE PLATTE IST NICHT LEER" (WARNING – THIS DISK IS NOT EMPTY) with code | From v0.4.5: there is already something on the disk (e.g. Windows). If the computer is to be wiped, type the displayed code with the **number keys at the top** (the numeric keypad only works with Num Lock on) and press Enter. Otherwise do nothing: after 10 minutes it switches off without wiping. |
| "ABGEBROCHEN – ES WURDE NICHTS GELÖSCHT" (CANCELLED – NOTHING WAS WIPED) | Code wrong three times, or no input for 10 minutes. The disk is unchanged; this is noted in `reports\abgebrochen.txt` on the stick (time in UTC). Pull out the stick; to install, restart and enter the new code. |
| Forgot the `admin` password (sudo asks during updates, RDP or screen) | It cannot be recovered from the stick. Set a new password via **Stick verwalten** (manage the stick) and reinstall the device, see [Manual](MANUAL.md#forgot-the-admin-password). |
| "Automatische Anmeldung fehlgeschlagen (Code …)" (Automatic logon failed (code …)) | Usually the Windows password was changed or the account is locked. The device does not try again until the next restart and shows the logon window. Permanent fix: via SSH as `admin`, store the new password (it is not displayed and does not end up in the history): `read -rsp 'Neues Windows-Passwort: ' p; printf '%s' "$p" \| base64 \| sudo tee /etc/thinclient/rdp-autologin >/dev/null; unset p`, then restart. For new devices, build the stick with the new password. |
| Wrong user shown in the title ("Anmelden als …" (Log on as …)) | Click **"Anderer Benutzer"** (other user) and enter user name and password. After the successful logon the device remembers the new name. |
| "Der Firmen-PC (…) ist nicht erreichbar." (The office PC (…) is not reachable.) | Check the LAN cable. If the RDP server can only be reached via VPN, rebuild the stick with Cisco. It retries automatically. |
| "Das Sicherheitszertifikat des Firmen-PCs hat sich geändert." (The security certificate of the office PC has changed.) | Windows has renewed its RDP certificate (normal, happens from time to time), or another device pretends to be the office PC. If in doubt, ask IT, then **Neues Zertifikat annehmen** (accept new certificate). With **Abbrechen** (cancel) there is no connection. If the question keeps coming up in a protected network, you can switch the check off (insecure): `sudo thinclient-rdpcert ignore`, see [Manual](MANUAL.md#certificate-of-the-rdp-server). |
| "Verbindung fehlgeschlagen (Code …). Benutzername/Passwort prüfen." (Connection failed (code …). Check user name/password.) | The connection dropped within the first 20 s, usually because of a wrong user name or password (Windows servers with NLA check this before the session). The logon then appears again by itself. Otherwise read the log as `admin`: `sudo less /home/user/.cache/thinclient-kiosk.log`. |
| "ACHTUNG: … Report evtl. unvollständig, Stick prüfen" (WARNING: … report possibly incomplete, check stick) | Plug the stick into Windows and read `reports\<gerätename>\status.txt`. If the private key is missing or damaged, SSH access is only possible after a reinstallation. If it was only unmounted "lazy" (as a fallback), let Windows check the stick (Properties → Tools → Check). |
| Device stays on after the installation | The report stays on the screen for 10 minutes, then the device switches off. A key press does it immediately. |
| Cisco window does not appear | Check `report.txt` → line "Cisco VPN". "nicht gewählt" (not selected): the stick was built without Cisco. "Fehler (Installation fehlgeschlagen …)" (error (installation failed …)): the service `thinclient-cisco-retry` repeats the installation at the next start; log on the stick: `logs\skripte\install-cisco.log`, on the device: `journalctl -u thinclient-cisco-retry`. "Fehler (… fehlt auf dem Stick)" (error (… missing on the stick)): rebuild the stick. |
| VPN does not connect automatically | Click "Connect" once in the Cisco window. Whether `AutoConnectOnStart` takes effect under Linux depends on the VPN profile (see [RECHERCHE.md (German)](../RECHERCHE.md)). |
| "Der Firmen-PC (…) ist nicht erreichbar." (without Cisco) | Check network cable and DHCP. Can the RDP server be reached directly from the LAN (port 3389 or the port from `server:port`)? If it can only be reached via VPN, build the stick with Cisco. It retries automatically. |
| Monitors in the wrong order | The order follows the connectors (e.g. DP-1 left, DP-2 right). Swap the cables. |
| SSH: "Permission denied" | Is `connect.cmd` running from the stick of the right device? IP changed (DHCP)? Then adjust `TC_IP` at the top of `connect.cmd`. |
| `connect.cmd`: "OpenSSH-Client fehlt" (OpenSSH client missing) | PowerShell as administrator: `Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0` |
| `connect.cmd`: "Temporaerer Schluessel konnte nicht geloescht werden" (Temporary key could not be deleted) | Delete the named folder `%TEMP%\tc-ssh-…` by hand. The next start of `connect.cmd` also tries it. |
| Kiosk log | On the thin client: `/home/user/.cache/thinclient-kiosk.log` |
| Ctrl+Alt+T reports "Fehler beim Starten" (error while starting) | The terminal lock is on (intended). Unlock as `admin`: `sudo thinclient-terminal unlock`. |
| Changes are gone after a restart | Read-only mode is on. `thinclient-readonly status` shows it. To make changes: `sudo thinclient-readonly off`, restart. |
| Report: "NUR-LESEN-MODUS NICHT EINGESCHALTET" (READ-ONLY MODE NOT SWITCHED ON) | The device runs normally writable. Reason in `logs\skripte\late.log`. After the fix, run `sudo thinclient-readonly on` on the device. |
| Report: "Tailscale: WARTET AUF FREIGABE" (waiting for approval) | Intended with device approval. In the Tailscale console under **Machines** compare the device with name and `nodekey` from the report, then **Approve**. |
| Report: "Tailscale: … Anmeldung beim ersten Start" (join at first start) | During installation the thin client did not get into the tailnet (internet, key expired?). It tries again at every start. On the device: `sudo thinclient-tailscale status`, log: `journalctl -u thinclient-tailscale-join`. Key expired: put a new key in a file, `sudo thinclient-tailscale join <file>`. |
| Report: "TAILSCALE GEWAEHLT, ABER …" / "FEHLER bei der Installation" (error during installation) | Package source or signing key not reachable or wrong checksum. The device runs without remote access. Reason in `logs\skripte\late.log` and `tailscale-install.log`. |
| Thin client is in the tailnet, but SSH does not work | Check the tailnet rules (`tcp:22` from your account to `tag:thinclient`), device approved? Is Tailscale on on the admin notebook? On the device: `sudo thinclient-tailscale status`, `sudo nft list table inet thinclient_tailscale`. |
| ThinClientManager, tailnet: "Zugang abgelehnt (401)" (access denied) | Client ID or secret wrong, or OAuth client deleted (Headscale: API key expired). Enter it again under **Einstellungen → Tailnet** (Settings → Tailnet), **Speichern** (Save), **Testen** (Test). |
| ThinClientManager, tailnet: "Keine Berechtigung (403)" (no permission) | The OAuth client lacks the scope **Devices: Core** with write, or it does not have the thin clients' tags. Create a new OAuth client with this scope and the tags in the console. |
| ThinClientManager, tailnet: "Der OAuth-Client hat mehr Rechte als nötig" (the OAuth client has more rights than needed) | The client has more than **Devices: Core**, for example `all`. It still works, but whoever has the secret can also change rules, keys and users. In the console create a new OAuth client with **Devices: Core** (write) and the tags only, enter it under **Einstellungen → Tailnet** (Settings → Tailnet), delete the old client. |
| ThinClientManager, tailnet: "darf Geräte nur lesen" (may only read devices) | The client has **Devices: Core** with read only. Approve and remove fail. Create a new client with write. |
| ThinClientManager, tailnet: "nicht im Tailnet gefunden" (not found in the tailnet) | Device never joined, already removed or reinstalled (new node key; import the report again). Under **Tags** in the settings enter the same tags as when building the stick. |
| ThinClientManager, tailnet: "trägt keinen der Tags" (has none of the tags) | Safeguard: devices without one of the configured tags are neither approved nor removed. Check the tags in the settings; manage personal devices in the console yourself. |

## Operation in detail

- The thin client logs on `user` automatically.
- **With Cisco:** The Cisco window opens (password/2FA). As soon as the VPN is up, the
  RDP client starts.
- **Without Cisco:** A notice window shows "Warte auf Netzwerk …" (waiting for network …) or "Warte auf Firmen-PC …" (waiting for office PC …),
  until the RDP server answers. After 3 minutes without an answer a message appears, then a new
  attempt.
- The RDP client runs full screen across all monitors. With FreeRDP a window asks for
  user name and password; Remmina asks itself.
- After logging off or cancelling, the logon starts again from the beginning. The "Firmen-PC" (office PC) icon on the
  desktop starts the connection by hand.
- Security updates are installed automatically (`unattended-upgrades`).

## Layout of the stick

Partition table: MBR (so that legacy BIOS also boots). The GRUB boot code for the BIOS start is
in the MBR and in the free area between the MBR and the first partition (up to 1 MiB).

| Partition | Content |
|---|---|
| `TCBOOT` (FAT32, active, type EFI) | Xubuntu ISO content, adapted `boot/grub/grub.cfg` (applies to UEFI and BIOS), `autoinstall.yaml`, `tcbios\` (GRUB for legacy BIOS). Hidden under Windows. |
| `TCDATA` (FAT32) | `autoinstall\` (configuration), `payload\` (scripts, Cisco if selected), `reports\` (results). Visible under Windows. |
