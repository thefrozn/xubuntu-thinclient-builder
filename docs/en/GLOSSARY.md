# Glossary

[Deutsch](../GLOSSAR.md)

New terms are added here first.

- **admin / user:** The two accounts on the thin client. `admin` is the maintenance account with
  administrator rights (SSH with a key only). `user` logs on automatically and has no administrator rights.
- **Audit log (`audit.log`) (Protokoll):** From v0.7.0, the file in the central folder that records who
  (Windows user, computer) did what in the ThinClientManager and when. No passwords.
- **Auth key (Tailscale) (Auth-Key):** Key with which a device joins the tailnet without a browser login.
  From v0.8.0 for remote access; carries the tag `tag:thinclient`, should expire soon and not be "pre-approved".
- **Autoinstall:** The unattended installation of Ubuntu/Xubuntu. It reads its settings from a file
  on the stick and asks no questions.
- **Automatic RDP logon (Automatische RDP-Anmeldung):** Optional. The thin client connects without a
  logon window, using a stored Windows password. Convenient, but the password is on the stick and on the device.
- **Backup (`.tcbak`) (Sicherung):** Encrypted file with the settings, reports and SSH keys of a
  stick. It is created in "Stick verwalten" (manage the stick) and opened with its own password. From
  v0.7.0 there is also a backup of the ThinClientManager's data (connections, inventory, vault, settings)
  in the **Backup** tab.
- **Boot mode (Bootmodus):** Whether the computer was started via UEFI or via legacy BIOS. The thin client is
  installed in the same mode in which it was started from the stick.
- **Central folder (Zentraler Ordner):** Network drive that is entered in the ThinClientManager. It fetches
  new versions from there; from v0.7.0 it also syncs connections, inventory and vault with it (**sync**).
- **Conflict (Konflikt):** From v0.7.0: the same file was changed locally and in the central folder.
  Both versions are kept; you decide in the **Backup** tab which one applies.
- **Device approval (Geräte-Freigabe):** Tailnet setting. A newly joined device is reachable only after an admin
  approves it in the console ("Approve").
- **Cisco Secure Client:** VPN program from Cisco. Optional; your IT provides the package.
- **connect.cmd:** File in the report folder on the stick. A double-click opens an SSH connection
  as `admin` to the device.
- **Connection (ThinClientManager) (Verbindung):** A stored RDP connection (name, server, domain,
  logon type, optionally Cisco). The Windows password for automatic logon is stored only in the vault.
  When you build a stick, you tick the connections you want.
- **Diagnostic logs (Diagnose-Logs):** The folder `logs\` in the report folder. Only for troubleshooting.
- **Domain (Domäne):** The company's Windows logon domain, e.g. `FIRMA`. It is sent along with the RDP
  logon.
- **Execution policy (Ausführungsrichtlinie):** Windows rule that decides which PowerShell scripts may
  run. `RemoteSigned`: scripts from the internet only if signed or unblocked. `AllSigned`: only
  signed scripts. If set by Group Policy, it takes precedence over `-ExecutionPolicy Bypass`.
- **Headscale:** Free self-hosted server that does the coordination of Tailscale. Instead of tailscale.com you enter
  its address (`https://...`) when building the stick.
- **FreeRDP / Remmina:** Two RDP programs on Linux. The default is FreeRDP.
- **GRUB:** The boot loader that starts Linux. For legacy BIOS, the stick contains GNU GRUB 2.12.
- **Import from stick (Vom Stick übernehmen):** From v0.6.0: the ThinClientManager fetches new reports from the stick into the inventory and
  the private key into the vault; only after a successful check is the key deleted from the stick.
- **Inventory (Inventar):** From v0.6.0, the list of thin clients in the ThinClientManager: per device one file
  `data\clients\<gerät>.json` (hardware, IP, MAC, version, options, last status) and one folder with
  report and logs. Without private keys and passwords.
- **KeePassXC:** Free password manager. The vault is a KeePassXC file; the ThinClientManager
  uses its command-line program `keepassxc-cli`.
- **Kiosk:** After starting, the thin client shows only the logon to the office PC, nothing else.
- **Legacy BIOS (Legacy-BIOS):** The older firmware of PCs, before UEFI. Also called "CSM" or "Legacy".
- **Lock (`sync.lock`) (Sperre):** From v0.7.0, the file in the central folder while someone is syncing.
  It names user, computer and time; after 10 minutes it counts as orphaned and is removed.
- **Manage the stick (Stick verwalten):** `Stick-verwalten.cmd` on the stick. Change settings, apply updates,
  back up, restore, or rebuild with a new Xubuntu, without starting from scratch.
- **Master password (Master-Passwort):** The one password with which the vault is encrypted. It is not
  stored anywhere and cannot be recovered.
- **MBR:** The partition table of the stick. It works with UEFI and legacy BIOS.
- **NLA (Network Level Authentication):** On Windows RDP servers, the logon is checked before
  the session starts. The thin client then reports a wrong password itself.
- **OAuth client (Tailscale) (OAuth-Client):** Access for programs to the Tailscale API, with client ID and secret
  and only the chosen scopes. The ThinClientManager needs "Devices: Core" to approve and remove thin clients. The
  secret is kept only in the vault.
- **Office PC (Firmen-PC):** The computer or server on which the work is done. The thin client only shows its
  screen.
- **Overview page (Übersichtsseite):** `Thin-Clients-Uebersicht.cmd` on the stick. Shows all installed devices in the
  browser, with connect, log and updates by click. Runs only on your own PC.
- **Progress screen (Fortschrittsanzeige):** Screen "THIN CLIENT WIRD INSTALLIERT" (thin client is being
  installed) during the installation, with step 1 to 6, elapsed time and device name. The report follows.
- **RDP (Remote Desktop Protocol):** The Windows protocol for remote logon to the office PC.
- **Read-only mode (Nur-Lesen-Modus):** Changes on the thin client go to RAM and are gone after a restart.
- **Remote support (Fernwartung):** From v0.4.3, you can view and control the screen of a thin client from
  Windows (button **Bildschirm** (screen) on the overview page). Default: on, the user must consent every time.
- **Remote access (Tailscale) (Fernzugang):** From v0.8.0, optional (default off): the thin client joins the tailnet
  and is reachable for the admins from anywhere via SSH, also at a customer site. Only port 22 comes in from the tailnet.
- **Report:** Summary of an installation (hardware, network, fingerprints), on the screen
  and on the stick under `reports\<gerätename>\`.
- **Secure Boot:** UEFI feature that only starts signed boot loaders. The stick starts with it.
- **Selection list (Auswahlliste):** From v0.4.1, appears on the thin client before every logon if several
  RDP connections are set up ("Mit welchem PC verbinden?" (Which PC do you want to connect to?)).
- **Server certificate (RDP) (Server-Zertifikat):** ID of the office PC. The thin client remembers it on the first
  connection and asks if it changes. The check can be switched off (insecure: then it
  goes unnoticed if another device pretends to be the office PC, "man-in-the-middle").
- **SSH:** Encrypted remote access to the command line of the thin client.
- **Stick partitions (Stick-Partitionen):** `TCBOOT` (hidden, boot files) and `TCDATA` (visible, configuration and
  reports).
- **Tag (Tailscale):** Label of a device in the tailnet, e.g. `tag:thinclient`. The tailnet rules allow access by
  tags. A tagged device belongs to no person.
- **Tailnet:** The private network of all devices that belong to your account at Tailscale (or Headscale).
- **Tailscale:** Service for a private network over WireGuard. Devices connect directly and encrypted, also behind
  routers without port forwarding.
- **Terminal lock (Terminal-Sperre):** `user` cannot open a terminal, `admin` can.
- **Thin client:** A small, usually old PC that serves only as a screen for the office PC.
- **thinclient-rdp:** Tool on the thin client that changes the RDP settings (button **RDP** on the
  overview page).
- **ThinClientManager:** From v0.5.0, the portable management tool (folder `ThinClientManager`, start
  with `Start.cmd`). Tabs Sticks, Thin Clients, Verbindungen (connections), Backup, Einstellungen (settings). See
  [Manual](MANUAL.md#thinclientmanager-management-tool).
- **UEFI:** The modern firmware of PCs, successor of the BIOS.
- **Vault (Tresor):** From v0.6.0, the encrypted file `data\tresor.kdbx` of the ThinClientManager with the
  private SSH keys of the thin clients and passwords. It opens only with the master password.
- **VNC:** Method to transmit a screen over the network and control it remotely. Used here only through
  an SSH tunnel (server TigerVNC on the thin client, viewer TigerVNC on Windows).
- **Wipe confirmation (Rückfrage vor dem Löschen):** From v0.4.5 (default on). If there is already something on the disk, the
  stick only wipes it after a random four-digit code is typed in on the device; otherwise it switches off.
- **Xubuntu:** An Ubuntu variant with the lightweight Xfce desktop. It is installed on the thin
  client.
