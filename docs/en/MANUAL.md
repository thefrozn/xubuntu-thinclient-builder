# Manual

[Deutsch](../HANDBUCH.md)

Operating and maintaining an installed thin client. Installation: [INSTALLATION.md](INSTALLATION.md).

## Logon to the office PC

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="../bilder/anmeldung.png">
  <img src="../bilder/anmeldung.webp" width="960" alt="Flow in three steps: 1. Switch on the thin client, Xubuntu starts. 2. The thin client logs on to the office PC without any input (Windows shows „Willkommen, Max Muster“, welcome). 3. The Windows desktop opens full screen.">
</picture>

Automatic logon with FreeRDP: switch on, and the Windows desktop opens without any input.

- **Without VPN:** The window "Warte auf Firmen-PC …" (waiting for office PC …) appears until the RDP server
  answers. Then the logon comes. Enter in the password field connects.
- **With VPN:** The Cisco window appears (password, possibly a second factor). As soon as the VPN is up,
  the logon comes.
- After you log off, the logon starts again. The **"Firmen-PC"** (office PC) icon on the desktop
  starts it by hand.
- You choose what the logon looks like when you build the stick, under **"RDP-Anmeldung"** (RDP logon):
  - **Benutzername und Passwort eingeben** (enter user name and password): both every time.
  - **Benutzername merken** (remember user name) (default): The first time both; after that the user is shown in the
    window title ("Anmelden als …" (log on as …)), and you only enter the password. The name is only remembered after
    a successful logon. **"Anderer Benutzer"** (other user) opens the window with both
    fields again. From v0.3.7 this also works in read-only mode.
  - **Benutzername fest** (fixed user name): like "merken", but always the same user from building the stick.
  - **Automatisch anmelden** (log on automatically): No window; the device connects by itself after you switch it on.
    After you log off, it asks "Die Verbindung zum Firmen-PC wurde beendet." (the connection to the office PC
    was ended.) and only connects after you click **"Verbinden"** (connect). If the automatic logon fails, a message
    appears, and until the next restart the normal logon window. Risks: [SECURITY.md](SECURITY.md).
  - With **Remmina** there is only "eingeben" and "Benutzername fest" (Remmina has its own
    logon window).
- If the server does not answer for 3 minutes, "Der Firmen-PC (…) ist nicht erreichbar." (the office PC (…) cannot be
  reached.) appears. After that it tries again automatically.

## Reports on the stick

On the stick there is a folder `reports\<gerätename>\` for each device. The device name has the form
`hersteller-cpu-RAMg-PLATTEg-MAC4`, e.g. `dell-n5105-8g-64g-a1b2`.

| File | Content |
|---|---|
| `report.txt` | Hardware, IP, MAC, serial number, boot mode, fingerprints, versions |
| `status.txt` | "ERFOLGREICH" (successful) or "FEHLGESCHLAGEN" (failed) with the reason, plus the check of the files on the stick |
| `connect.cmd` | SSH connection to the device as `admin`, by double-click |
| `admin_ed25519`, `known_hosts` | private SSH key and fingerprint of the device (for `connect.cmd`) |
| `logs\` | Diagnostic logs, only for troubleshooting. After success you can delete the folder. |

## ThinClientManager (management tool)

From v0.5.0 the ThinClientManager puts everything in one window: build and manage sticks,
installed thin clients, RDP connections. It is **portable**: no installation, no
registry, no administrator rights to start it.

![ThinClientManager: Connections and Thin Clients tabs](../bilder/manager.png)

**Starting:**

1. Unzip the ZIP of the [latest version](https://github.com/thefrozn/xubuntu-thinclient-builder/releases).
   It contains the folder `ThinClientManager`:

   | Folder/file | Content |
   |---|---|
   | `Start.cmd` | Start by double-click |
   | `app\` | the program (replaced by a new version) |
   | `tools\` | tools loaded at run time (VNC viewer, KeePassXC, possibly OpenSSH) and the Xubuntu image |
   | `data\` | your data: connections, Cisco files, inventory (`clients\`), vault (`tresor.kdbx`), logs. **Back it up too.** |
   | `settings.json` | Settings, e.g. the central folder |

2. Put the folder where you need it: on the PC, a USB stick or a network drive
   (`\\server\freigabe\...` works directly).
3. **Double-click `Start.cmd`.** If a group policy only allows signed scripts, a message
   appears, see [Windows blocks the script](INSTALLATION.md#windows-blocks-the-script).

**Tab Verbindungen** (connections): RDP connections for new sticks.

1. Click **Neu** (new). Enter **Name** (this is how the connection appears in the thin client's menu), **RDP-Server**
   (RDP server), if needed **Windows-Domäne** (Windows domain), **Anmeldung** (logon) and **Benutzername** (user name).
2. Only if the server can only be reached over VPN: **Vorher Cisco Secure Client VPN verbinden** (connect Cisco
   Secure Client VPN first), enter the VPN address, choose package and profile. The files are copied to `data\cisco\`.
3. **Speichern** (save). Errors are shown in red below the fields (same rules as when building the stick).
4. **Vom Stick übernehmen …** (import from stick …) reads the connections of all connected sticks. Existing ones
   are skipped.

`connections.json` **never** contains passwords. With **automatic logon** you can enter the
Windows password in the field **Windows-Passwort** (Windows password); it only goes into the [vault](#vault).
When you build the stick, it is pre-filled from there. Without an entry, the window for building the stick asks for it. On
the stick and the devices it is then stored readable (see [Security](SECURITY.md)).

**Tab Sticks:** at the top **Neuen Stick bauen …** (build new stick …), below it the same buttons as in
[Manage the stick](#manage-the-stick).

1. Plug in the USB stick, click **Neuen Stick bauen …**.
2. Tick the connections that should go on the stick (at most 9). The first ticked one is the
   main connection. **Weiter …** (next …). If an automatic logon is among them, a warning comes.
3. The familiar window opens, pre-filled with the connections. Choose the stick, confirm the wipe,
   enter the passwords for `admin` and `user`, **Stick erstellen** (create stick).
4. **Windows now asks for administrator rights:** **Ja** (yes). Only this step runs with administrator rights.

**Tab Thin Clients:** all devices from the inventory (source "Inventar" (inventory)) and from connected
sticks ("Stick (neu)" (stick (new)) = not imported yet), with search. Nothing is queried in the background.

- **Vom Stick übernehmen …** brings new reports into the inventory, see [Import from stick](#import-from-stick).
- **Erreichbarkeit prüfen** (check reachability) tests the SSH port of all devices once, briefly.
- **SSH als admin** (SSH as admin), **Updates**, **Nur-Lesen-Modus** (read-only mode), **RDP-Einstellungen**
  (RDP settings), **Bildschirm (Fernwartung)** (screen (remote support)) open the same windows as the buttons of the
  [overview page](#overview-page-of-all-thin-clients).
  For devices from the inventory, the key comes from the vault (into its own temp folder,
  deleted afterwards). First the device is checked briefly; if it cannot be reached (e.g. because you are in
  another network), a message with the last known state comes.
- **Status abfragen** (query status) (inventory only): uptime, last start, system, pending updates, disk,
  read-only mode, terminal lock, Cisco, remote support. The result is stored with the date in the inventory and
  shown at the bottom of the window. Cannot be reached: message after a few seconds, the last state stays.
- **Logs holen** (fetch logs) (inventory only): system journal, update history, disk space as
  `data\clients\<gerät>\logs-<zeit>.txt`.
- **Report öffnen** (open report), **Ordner öffnen** (open folder).
- **Passwörter …** (passwords …): enter the device's `admin` and `user` password in the vault if you know them.
  This changes nothing on the device. **admin-Passwort kopieren** (copy admin password) puts it on the clipboard
  for 30 seconds (e.g. for `sudo` in the SSH window).

**Tab Backup:** back up the stick and restore a backup (as in "Stick verwalten" (manage the stick)), back up and
restore the ThinClientManager's data, and sync with the central folder, see [Backing up the data](#backing-up-the-data)
and [Central folder](#central-folder-several-staff-members).

### Vault

From v0.6.0 the private SSH keys of the thin clients and passwords are stored in a **vault**: the
KeePassXC file `data\tresor.kdbx`, encrypted with a **master password** (without a
key file). You can also open it with [KeePassXC](https://keepassxc.org).

![ThinClientManager: inventory and vault (sample data)](../bilder/manager-tresor.png)

1. The first time it is needed (or **Einstellungen → Entsperren / anlegen …** (settings → unlock / create …)), the
   ThinClientManager downloads KeePassXC 2.8.0 (about 70 MB) once to `tools\`, with a fixed checksum.
2. **Tresor anlegen** (create vault): enter the master password twice, at least 12 characters. **Keep it safe:**
   Without the password, keys and passwords are lost.
3. At every start the ThinClientManager asks for the master password. **Abbrechen** (cancel) also works;
   then only the parts without the vault work.
4. **Sperren** (lock) forgets the password at once, and on exit anyway.
5. **Master-Passwort ändern …** (change master password …): enter the current and the new one. After that only the new one is valid.

For each thin client the vault has an entry `ThinClients/<gerät>` (private key and
`known_hosts` as attachment, fingerprints in the notes, `admin` password if entered), plus
`ThinClients/<gerät> (user)` and `Verbindungen/<name>`, if entered.

When to change the master password is described in [Security](SECURITY.md#vault-and-master-password).

### Import from stick

After each installation the stick collects a report with a private SSH key. The
ThinClientManager brings it into the **inventory** and the key into the vault:

1. Plug in the stick. The ThinClientManager detects new reports and asks **Jetzt ins Inventar
   übernehmen?** (import into the inventory now?) (or: **Thin Clients → Vom Stick übernehmen …**).
2. If the vault is locked, it asks for the master password.
3. For each report: inventory entry `data\clients\<gerät>.json` (hardware, IP, MAC, version, options,
   boot mode, date) and report and logs in `data\clients\<gerät>\`. The key goes into the
   vault and is **read back to check it** (content and fingerprint, also against the report).
4. **Only after that** are `admin_ed25519` and `connect.cmd` on the stick overwritten and
   deleted. The report folder then contains `UEBERNOMMEN.txt`. If something fails, nothing is deleted
   on the stick, and you get a message.

A report is rejected if there is already a device with the same name and a different MAC address, or
if the report is older than the one in the inventory. On a reinstallation (newer report, same MAC)
the old state moves to `data\clients-archiv\`. After the import only the
ThinClientManager connects; `connect.cmd` and the overview page on the stick no longer have a key.

### Central folder (several staff members)

From v0.7.0 several staff members can work with the same data. Each has their own copy of the
ThinClientManager and works on it, also without a network. Data is synced through a **central
folder** on a network drive.

1. **Einstellungen → Zentraler Ordner** (settings → central folder): enter the path, e.g.
   `\\server\freigabe\thinclients`, **Speichern** (save). All staff members enter the same path.
2. **Backup → Jetzt synchronisieren** (sync now). The first time, the first person uploads their data
   and the others fetch it.
3. If **Beim Start und beim Beenden fragen** (ask at start and exit) is ticked (default), the
   ThinClientManager asks at start and at exit whether to sync.

![ThinClientManager: Backup tab with sync and a conflict (example data)](../bilder/manager-abgleich.png)

What is synced:

- **Connections, inventory, Cisco files:** file by file. If a file was changed (or deleted) on one side
  only, that side wins.
- **Conflict:** if the same file was changed on both sides, the local version stays active, the
  central one is kept in `data\konflikte\`, and the conflict is listed in the **Backup** tab. Nothing
  is overwritten silently. Choose the file and **Lokale Version behalten** (keep local version) or
  **Zentrale Version übernehmen** (take central version); **Beide Dateien zeigen** (show both files)
  opens both in Notepad.
- **Vault:** merged (KeePassXC merge) in both directions. It must be unlocked for this; otherwise it
  stays unchanged and the message says so. If someone changed the master password, the
  ThinClientManager asks for the new one at the next sync (or, for the person who changed it, for the
  old one). After that the new one applies everywhere.

So that two staff members do not get in each other's way, the sync sets a **lock** in the central
folder (`sync.lock` with user, computer and time). If it is taken, a message says who is syncing; if
it is older than 10 minutes (e.g. after a crash), it is removed. Files are first written under a
temporary name and then renamed.

The central folder also contains:

- `audit.log`: who (Windows user, computer) did what and when: sync, import from stick, connections
  saved, vault entries, connect, status, logs, backups. No passwords. Without a network the lines are
  collected locally and appended at the next sync.
- `sicherungen\` (backups): after every sync with changes a copy of the central state
  (`tcm-<time>-<user>.zip`). The last 30 are kept.

### Backing up the data

**Backup → Daten sichern …** (back up data) writes an encrypted `.tcbak` file with connections,
inventory (with reports and logs), Cisco files, vault and settings. It is encrypted like the stick
backup, with its own password (at least 12 characters); the vault inside stays protected by the master
password as well.

**Backup → Daten wiederherstellen …** (restore data): choose the file, enter the password. A preview
shows which files will be **ersetzt** (replaced), which are **neu** (new) and which stay the same. Only
after **Ja** (yes) is the backup restored. Before that the ThinClientManager saves the current state to
`data\vor-wiederherstellung-<time>.zip`. Files that are not in the backup stay.

**Tab Einstellungen** (settings):

- **Zentraler Ordner** (central folder): a network drive for all staff, e.g. `\\server\freigabe\thinclients`.
  Data is synced there (see above). If it contains a newer version of `ThinClientManager\app`, the
  ThinClientManager offers at start to update itself.
- **Nach neuer Version suchen** (check for new version): first the central folder, then GitHub. From GitHub only a
  file with a matching SHA-256 checksum is taken. Only `app\` is replaced; `data\`, `tools\` and
  `settings.json` stay. After that the ThinClientManager restarts.

`Stick-verwalten.cmd` and `Thin-Clients-Uebersicht.cmd` on the stick keep working, e.g.
on site without the ThinClientManager. They use the same program code.

## Overview page of all thin clients

On the stick, double-click `Thin-Clients-Uebersicht.cmd` at the very top. A list of
all devices that have a login under `reports\` opens in the browser:

![Overview page of the installed thin clients](../bilder/uebersicht.png)

| Column / button | Meaning |
|---|---|
| Installation | Result (successful, with warnings, failed) and date |
| Version | Version of the builder used for the installation |
| IP-Adresse | IP on the day of installation (can change through DHCP) |
| Nur-Lesen | State on the day of installation (the button **Nur-Lesen** (read-only) shows the current one) |
| Erreichbar | Checked when the page opens (SSH port 22): first the IP, then the device name |
| **Verbinden** | SSH window as `admin`, like `connect.cmd` |
| **Log** | Report, status and all diagnostic logs in the browser |
| **Updates** | SSH window that installs all updates and then offers a restart. Asks for the password of `admin`. If read-only mode is on, it first offers to switch it off and restart (see below). |
| **Nur-Lesen** | SSH window: shows the mode now and at the next start, `e` switches it on, `a` off. **Only takes effect after a restart**, which the window then offers. |
| **RDP** | SSH window with a menu: RDP server, domain, logon type, user name, save or delete the password for automatic logon, check certificate, program (FreeRDP/Remmina). Takes effect after a restart. In read-only mode it writes directly to the disk; read-only stays on. |
| **Bildschirm** (screen) | Remote support: SSH window with a tunnel; after the user's consent, the viewer opens with the thin client's screen. The menu also switches remote support and consent on/off. See [Remote support](#remote-support-view-the-screen). |

- The page only runs on your PC, not on the network. Leave the black window open; closing it
  ends the overview page.
- Devices without read-only mode install security updates by themselves every day anyway. The button is
  for "right now, everything, with restart".
- **Updates on devices in read-only mode:** 1. Click **Updates** and confirm switching it off,
  the device restarts. 2. After the restart, **Updates** once more. 3. Switch it back on with **Nur-Lesen** and `e`
  and restart.
- **After an installation without updates** (default, see [Installation](INSTALLATION.md)): click
  **Updates** once. Otherwise devices without read-only mode get the security updates by themselves within a
  day, devices in read-only mode never.
- Verbinden and Updates check the device's fingerprint (from `known_hosts` on the stick), even
  if the IP has changed. If it does not match, SSH stops: then the device was reinstalled
  or a different one answers at that address.
- **Several sticks:** Copy the `reports` folders, `Thin-Clients-Uebersicht.cmd` and `payload\windows\` into
  a shared folder and start the `.cmd` there.
- Devices without a login (failed installations) are listed below the list, with a link to the log.

## Manage the stick

Change settings, bring it to a new version, back it up: for this you do not need to build the stick
again. On the stick, double-click `Stick-verwalten.cmd` or use the tab **Sticks** in the ThinClientManager.
This starts the copy of the program that is in the folder `builder\` on the stick,
and it also works without internet. From v0.5.0 Windows only asks for administrator rights when something is written
to the stick (save, update, restore, rebuild).

![Window "Thin-Client-Stick verwalten" (manage thin client stick)](../bilder/stick-verwalten.png)

| Button | What happens |
|---|---|
| **Einstellungen ändern** (change settings) | The familiar window, pre-filled with the stick's settings. Leave password fields empty = the previous password stays. Nothing is deleted. |
| **Nach Updates suchen** (check for updates) | Asks GitHub for a new version and cdimage.ubuntu.com for a new Xubuntu. A new version is downloaded, the checksum is checked, then the new version writes scripts and settings to the stick. |
| **Sichern** (back up) | Encrypted file (`.tcbak`) with settings, `reports\` including SSH keys, and Cisco files. You set a password (at least 12 characters); without this password the backup cannot be read. |
| **Wiederherstellen** (restore) | Puts a backup on the stick: settings are replaced, reports are added. |
| **Neu bauen** (rebuild) | **Wipes the stick** and writes it again with the latest Xubuntu. Settings and reports stay. |

- Changes only apply to **future installations**. Thin clients that are already installed stay
  as they are. For them there is the [overview page](#overview-page-of-all-thin-clients) (updates) and SSH.
- The Xubuntu on the stick stays unchanged for everything except "Neu bauen".
- **Sticks from v0.3.9 or older** do not have `Stick-verwalten.cmd` yet. Download the latest version and
  use the tab **Sticks** in the ThinClientManager (or start `app\Stick-erstellen.cmd` and choose
  **"Vorhandenen Stick verwalten …"** (manage existing stick …) at the top). After that the program and `Stick-verwalten.cmd` are on
  the stick.
- **New stick from a backup** (e.g. stick lost): `app\Stick-erstellen.cmd` (or in the
  ThinClientManager **Neuen Stick bauen …**), at the top **"Aus Sicherung laden …"** (load from backup …). The window is filled with the settings from the backup;
  after building, the reports end up on the new stick.
- Do not store the backup on the stick itself, but e.g. in a password vault or on
  a company drive.

## Connect via SSH

SSH is remote access to the device's command line. Plug the stick into your Windows PC and
double-click `reports\<gerätename>\connect.cmd`. This needs the OpenSSH client, which is included from Windows 10
version 1809. If it is missing, in PowerShell as administrator:

```powershell
Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0
```

## Terminal lock

By default only `admin` may start terminal programs. As `admin` you can switch this at any time:
`sudo thinclient-terminal unlock` (allow), `sudo thinclient-terminal lock` (lock),
`thinclient-terminal status`. If read-only mode is on, switch it off and restart first, otherwise
the change is gone after the restart.

## Certificate of the RDP server

By default the thin client remembers the office PC's certificate on the first connection. If
it changes, it asks "Das Sicherheitszertifikat des Firmen-PCs hat sich geändert." (the security certificate of
the office PC has changed.) If you do not want this question, you can switch the check off when you build the stick
("Zertifikat des RDP-Servers nicht prüfen" (do not check the RDP server's certificate))
or later as `admin`:

| Command | Effect |
|---|---|
| `thinclient-rdpcert status` | shows whether it is checked |
| `sudo thinclient-rdpcert ignore` | do **not** check the certificate (insecure, see [Security](SECURITY.md)) |
| `sudo thinclient-rdpcert check` | check again (default) |

The change takes effect from the next restart. It is also kept in read-only mode.

## Change RDP settings

The easiest way is the [overview page](#overview-page-of-all-thin-clients), button **RDP**. Via SSH as `admin`
you do the same with `thinclient-rdp`:

| Command | Effect |
|---|---|
| `thinclient-rdp status` | shows all RDP settings |
| `sudo thinclient-rdp set server firmen-pc.local:3390` | RDP server (optionally with port) |
| `sudo thinclient-rdp set domain FIRMA` | domain (`-` = none) |
| `sudo thinclient-rdp set login remember` | `manual`, `remember`, `fixed` or `auto` |
| `sudo thinclient-rdp set user 'FIRMA\max'` | user name for `fixed`/`auto` |
| `sudo thinclient-rdp password` | save the Windows password for `auto` (enter it twice) |
| `sudo thinclient-rdp password-remove` | delete the saved password |
| `sudo thinclient-rdp set cert check` | check the certificate (`ignore` = do not check, insecure) |
| `sudo thinclient-rdp set client freerdp` | program (`remmina` only with `manual`/`fixed`) |

Takes effect from the next restart (or when `user` logs off and on again). In read-only mode
the tool also writes to the real disk; so the change is kept without switching read-only mode
off. The overview page brings the tool along itself, so the button also works on
devices that were installed before v0.4.0.

## Several RDP connections

From v0.4.1 a thin client can know up to 9 RDP connections, e.g. "Buchhaltung" (accounting) and "Lager" (warehouse).
Then after the start and after each logoff a list "Mit welchem PC verbinden?" (which PC do you want to connect to?) appears.
Double-click or **Verbinden** starts the chosen connection. With only one connection there is
no list.

Each connection has its own values: name in the list, server, domain, logon type, user,
password for automatic logon, and certificate check. The program (FreeRDP or Remmina)
applies to all.

**When building the stick:** In the section "2. Verbindung" (2. connection), **Verbindung** (connection) chooses which one is being
edited. **Neu** adds another one, **Entfernen** (remove) deletes the chosen one. Connection 1 is at the top of the
list.

**On the installed device:** button **RDP** of the overview page (`w` = other connection, `n` = new,
`x` = delete, `9` = name) or via SSH:

| Command | Effect |
|---|---|
| `thinclient-rdp list` | all connections with number, name and server |
| `sudo thinclient-rdp add lager-pc.local Lager` | new connection (name optional) |
| `sudo thinclient-rdp -n 2 set login fixed` | change a setting of connection 2 (all `set` as above) |
| `sudo thinclient-rdp -n 2 set name Lager` | name in the list (`-` = default name) |
| `sudo thinclient-rdp -n 2 password` | password for the automatic logon of connection 2 |
| `sudo thinclient-rdp -n 2 remove` | delete connection 2, the following ones move up |

New connections on the device only work on thin clients installed from v0.4.1; older ones
do not know the list (then reinstall with a current stick). With automatic
logon on several connections, **each** of these Windows passwords is stored on the device, see
[Security](SECURITY.md).

## Read-only mode

The thin client's disk is only read. All changes go to RAM and are gone after a
restart. This way the device also copes better with being switched off hard. At least 4 GB RAM is recommended.

As `admin` you can switch it at any time, even if the box was not ticked when the stick was built. It takes effect from the
next start:

| Command | Effect |
|---|---|
| `thinclient-readonly status` | shows the mode now and at the next start |
| `sudo thinclient-readonly on` | switch read-only mode on |
| `sudo thinclient-readonly off` | switch it off, e.g. for maintenance |

Both are easier via the [overview page](#overview-page-of-all-thin-clients) (buttons **Nur-Lesen** and
**Updates**).

**Installing updates (best every month):**

1. `sudo thinclient-readonly off`, then `sudo reboot`
2. `sudo apt update && sudo apt full-upgrade`
3. `sudo thinclient-readonly on`, then `sudo reboot`

Also gone after each restart: Wi-Fi access and monitor settings. Kept (from v0.3.7) are the
remembered RDP user name and the RDP server's certificate: after each successful logon
the helper program `thinclient-persist` writes both to the disk. Firefox and other snap programs are not available in this mode.

## Remote support (view the screen)

From v0.4.3 you can see and control a thin client's screen from Windows, e.g. to
help a user. This is **on** by default. The user at the thin client must **consent** every time
(window "Erlauben / Ablehnen" (allow / deny); after 60 seconds without an answer it counts as deny). You choose both
when you build the stick and can change them later.

How it works:

1. On the [overview page](#overview-page-of-all-thin-clients), click **Bildschirm** for the device.
2. In the window, enter the password of `admin` (for sudo), then Enter.
3. The user consents. The viewer (TigerVNC) opens by itself. If it is behind other
   windows, click it in the taskbar.
4. Done: close the viewer (the session ends a few seconds later) or press Enter in the window.
   After that `0` ends the menu.

While someone is watching, the thin client shows a notice "Fernwartung aktiv" (remote support active). The connection only runs
through the SSH tunnel: the VNC server only listens on the device itself (`127.0.0.1`) and only runs
during a session. The overview page downloads the viewer from SourceForge the first time (about 24 MB) and
only starts it if the SHA-256 checksum matches.

In the same menu you switch remote support on or off (`e`) and consent (`z`). On the device
as `admin`:

| Command | Effect |
|---|---|
| `sudo thinclient-vnc status` | shows whether remote support and consent are on |
| `sudo thinclient-vnc on` / `off` | allow / forbid remote support |
| `sudo thinclient-vnc consent on` / `off` | require / do not require consent |

With **Stick verwalten** you change the default for future installations. On devices that were installed with
an older version, the VNC server (package `tigervnc-scraping-server`) is missing;
the menu then offers to install it (not in read-only mode).

## Remote access via Tailscale (thin clients at a customer site)

From v0.8.0 a thin client can, if you want, join your **tailnet**, the private network of
[Tailscale](https://tailscale.com) or of your own [Headscale](https://headscale.net) server.
You can then reach it from your admin notebook anywhere via SSH: overview page, connect, logs and
remote support work even when it sits behind a router at a customer site. The customer needs no port
forwarding; the thin client opens the connection outwards itself.

This is **off** by default. From the tailnet only **SSH (port 22)** reaches the thin client. This also
applies when the tailnet rules would allow more: a firewall rule of its own on the device drops
everything else. RDP to the office PC and the customer's network keep working as before, not through the tailnet.

### Set up the tailnet once

1. Bring your admin notebook into the tailnet: install [Tailscale for Windows](https://tailscale.com/download/windows)
   and log in with your account. It stays a **personal** device, without a tag.
2. In the Tailscale console under **Access controls** enter the rules (template below). They allow
   the tailnet admins only SSH to the thin clients. The thin clients themselves reach nothing in the
   tailnet, not even each other.
3. Under **Settings → Device approval** turn on device approval (if your plan has it). A new thin client
   is then reachable only after you approve it in the console.
4. Under **Settings → Keys → Generate auth key** create a key: **Reusable** on, **Pre-approved** off,
   **Tags** `tag:thinclient`, expiry as short as possible (e.g. 7 days).

Template for the rules (replace the entire previous content):

```jsonc
{
    "tagOwners": {
        "tag:thinclient": ["autogroup:admin"],
    },
    "grants": [
        // Admins -> thin clients: SSH only (remote support runs through the SSH tunnel)
        {"src": ["autogroup:admin"], "dst": ["tag:thinclient"], "ip": ["tcp:22"]},
        // Every user -> their own devices
        {"src": ["autogroup:member"], "dst": ["autogroup:self"], "ip": ["*"]},
    ],
    "ssh": [
        {"action": "check", "src": ["autogroup:member"], "dst": ["autogroup:self"], "users": ["autogroup:nonroot", "root"]},
    ],
    "tests": [
        {"src": "tag:thinclient", "deny": ["tag:thinclient:22", "tag:thinclient:5900"]},
    ],
}
```

You can create a tag of its own per customer (e.g. `tag:tc-customer-a`, add it under `tagOwners`) and
enter it as well when building the stick. From v0.8.1 the ThinClientManager creates the rules to match
your tags (see below). **Headscale:** knows `grants` but not `autogroup:admin`; use `autogroup:member`
or a group with your users there. For Headscale the ThinClientManager creates a version without `tests`
and `ssh` (not yet tried with Headscale).

### Build the stick

1. In the stick window tick **Fernzugang über Tailscale/Headscale** (remote access).
2. In the dialog: leave **Server** empty (tailscale.com) or enter the address of your Headscale server
   (`https://headscale.example.com`), the **Tags** (default `tag:thinclient`) and the **Auth key**.
3. Build the stick as usual.

> **Warning:** The auth key is stored readable on the stick (`autoinstall\tailscale-authkey`). Whoever has
> it can register devices with this tag in your tailnet until it expires. Those devices get access to
> nothing, they are only reachable. With device approval none gets in without you anyway. After the last
> installation revoke the key in the console.

### After the installation

- The thin client joins during the installation already. The report shows the **tailnet IP**,
  the **tailnet name** and the device key (`nodekey:...`).
- With device approval it appears in the console under **Machines** as "Needs approval". Compare name
  and device key with the report, then **Approve**.
- If joining fails during installation (e.g. no internet), the thin client tries again at every start
  until it works. Until then the key stays on the device (readable for root only); afterwards it is deleted.
- Tell the customer that remote access exists.

On the device, as `admin`:

| Command | Effect |
|---|---|
| `sudo thinclient-tailscale status` | shows whether remote access is on, tailnet IP, approval |
| `sudo thinclient-tailscale off` / `on` | turn remote access off / on again (survives a restart, also in read-only mode) |
| `sudo thinclient-tailscale join <file>` | join with a new auth key from a file (e.g. after deleting it in the console) |

A device you delete in the console is unreachable at once. To add it again you need a new key (`join`)
or a reinstallation.

### In the ThinClientManager (from v0.8.1)

You can also approve and remove devices and create the rules directly in the ThinClientManager, without
the console.

**Once: enter the access.**

1. **Tailscale:** in the console under **Settings → Trust credentials** create an **OAuth client**.
   Scope **Devices: Core** with read and write, tags: the tags of your thin clients (e.g.
   `tag:thinclient`). Note the client ID and secret; Tailscale shows the secret only once.
   **Headscale:** run `headscale apikeys create` on the server.
2. In the ThinClientManager, tab **Einstellungen → Tailnet (Fernzugang)** (Settings → Tailnet, remote
   access): leave **Server** empty (Tailscale) or enter `https://headscale.example.com`, **Tags** as when
   building the stick, the **OAuth-Client-ID** (Tailscale only) and the **Secret / API-Key**. Then
   **Speichern** (Save). The secret goes only into the vault (entry `Tailnet/API-Zugang`), never into
   `settings.json`.
3. **Testen** (Test) shows how many devices are in the tailnet and how many are waiting for approval. From
   v0.8.2, **Testen** (and **Tailnet: Status**) warns if the OAuth client has more rights than **Devices: Core**,
   for example `all`. Then create a new client with Devices: Core only and delete the old one.

> **Caution, Headscale:** a Headscale API key has full admin rights over the whole server. It is kept only
> in the vault, but whoever can open the vault can change everything in Headscale with it. Create the key
> with a short lifetime (`--expiration`) and revoke it with `headscale apikeys expire` when needed.

**Create the rules.** **Einstellungen → Tailnet-Regeln erzeugen …** (create tailnet rules) shows the rules
for your tags. **Zugriff für** (access for) says who may reach the thin clients by SSH (default:
`autogroup:admin` for Tailscale, `autogroup:member` for Headscale; also `group:name` or a login). Click
**In die Zwischenablage** (copy), then **Admin-Konsole öffnen** (open admin console) and replace the whole
content there. For Headscale the text goes into the server's policy file.

**Thin clients in the tailnet.** In the **Thin Clients** tab choose a device from the inventory:

| Button | Effect |
|---|---|
| **Tailnet: Status** | looks up the device in the tailnet and shows name, IP, tags, approval and online/offline |
| **Im Tailnet freigeben** (approve) | approves a waiting device (Tailscale only; in Headscale devices are in at once) |
| **Aus Tailnet entfernen** (remove) | deletes the device from the tailnet; back in only with a new key or a reinstallation |

- The device is matched by the **node key from the report**, otherwise by the tailnet IP or the name. If it
  matches only by name, the confirmation says so clearly; check carefully then.
- Approve and remove work **only for devices with one of your tags**. This way the ThinClientManager cannot
  remove your notebook or other personal devices.
- Every lookup, approval and removal is in the audit log with time and Windows user.
- **Connect, status and logs** use the tailnet IP automatically if the device cannot be reached in the LAN
  or by its name. The host key is checked against the vault as always.
- **Status abfragen** (query status) also shows the line **Tailscale** (on/off, state, tailnet IP).
- The overview page shows the tailnet IP below the IP address and uses it as well if the LAN does not work.

## Reinstall

If a thin client that is already installed starts from the stick, the menu "Thin Client ist bereits
installiert" (thin client is already installed) appears. After 10 seconds it starts from the internal disk. For a reinstallation
choose "NEU INSTALLIEREN" (reinstall). **This wipes the device.** A code is then no longer asked for; the
choice in the menu counts as confirmation; the 15-second warning remains.

Without the protection (deselected when building the stick) there is no menu. Then the stick asks for a
four-digit code because the disk is not empty (see [Installation](INSTALLATION.md#c-install-the-thin-client)).

## Forgot the admin password

You need the password of `admin` for updates, RDP changes and remote support (sudo). It is only
stored as a hash on the stick and **cannot be recovered**. The SSH key alone does not help:
to change the password, Linux asks for the old one.

- **Stick:** "Stick verwalten" → "Einstellungen ändern" → enter a new one in the field "Passwort 'admin'" (password
  'admin') (the old one is not asked for) → save. It applies to all devices installed
  **after that**.
- **Thin clients already installed:** reinstall with the stick ("NEU INSTALLIEREN" in the
  start menu). Report and key are created anew.
- For experienced users there is the usual Linux way via the GRUB start menu (recovery mode,
  there `passwd admin`). **We have not tested it.** The menu is hidden; it appears if
  you press Esc (UEFI) or Shift (BIOS) at the right moment during start. In read-only mode
  the change would be gone again after the next restart.

## Security

- **The stick wipes every computer it boots from**, including someone else's PC. Since v0.4.5, however,
  only after a code is entered if there is already something on the disk (default).
- **There are private keys on the stick** (`admin_ed25519`). Keep the stick safe and
  preferably move the keys into a password vault.

More: [SECURITY.md](SECURITY.md)
