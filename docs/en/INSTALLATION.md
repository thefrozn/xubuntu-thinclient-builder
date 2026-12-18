# Installation

[Deutsch](../INSTALLATION.md)

From the download to the finished thin client. Terms: [Glossary](GLOSSARY.md).

The whole process in just over a minute (no sound):

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="../bilder/installation.png">
  <img src="../bilder/installation.gif" width="640" alt="Setup in four steps: settings in the window on the Windows PC, build the stick, install the thin client from the stick (15-second warning, automatic installation, report, power off), overview page of all changes and then the RDP logon, with a selection list if there are several connections.">
</picture>

## What you need

- A Windows 10/11 PC with internet. Administrator rights only for writing to the stick (Windows
  asks then); starting and managing work without them.
- A USB stick with at least **8 GB**. **Everything on it is deleted.**
- A thin client with **UEFI or legacy BIOS** (Secure Boot may be on) and a LAN cable. The system is
  installed on the largest internal disk (at least 16 GB), in the same mode in which the thin client
  started from the stick.
- The address of your RDP server (e.g. `rds01.firma.local`) and the name of the Windows domain
  (e.g. `FIRMA`)
- Only with VPN: the Cisco Secure Client package for Linux (`.tar.gz` or `.deb`), the VPN profile
  (`.xml`) and the VPN address. You get these from your IT.

## A) Download

### Quick way: one command

Open the **Command Prompt** (`cmd`) or **Windows PowerShell**, paste this line and press Enter:

```
powershell -c "[Net.ServicePointManager]::SecurityProtocol='Tls12'; irm https://raw.githubusercontent.com/thefrozn/xubuntu-thinclient-builder/main/schnellstart.ps1 | iex"
```

It downloads the newest version to "Downloads", verifies the checksum and starts the **ThinClientManager**.

Up to v0.6.0 the command stopped in **PowerShell 7** (for example in Windows Terminal) with "Get-FileHash … is not
recognized". This is fixed from v0.7.0. If it still happens: use the Command Prompt instead (Windows key, `cmd`,
Enter) or way 1 below.

Then, in the ThinClientManager:

1. Tab **Verbindungen** (connections): **Neu** (new), enter a name and the RDP server, **Speichern** (save).
2. Plug in the USB stick. Tab **Sticks**: **Neuen Stick bauen …** (build new stick), tick the connections,
   **Weiter …** (next).
3. Choose the stick, enter passwords for `admin` and `user`, **Stick erstellen** (create stick). If Windows asks
   for administrator rights: **Ja** (yes).
4. Start the thin client from the stick with a LAN cable. It installs itself and switches off.
5. Plug the stick back in. Tab **Thin Clients**: choose the device, for example **SSH als admin** (SSH as admin).

You can put the `ThinClientManager` folder on a network drive, a USB stick or the PC.
Details for each step are below and in the [manual](MANUAL.md#thinclientmanager-management-tool).

### Other ways

Way 1 (recommended): Open the [latest version](https://github.com/thefrozn/xubuntu-thinclient-builder/releases/latest)
and under "Assets" download the file **`xubuntu-thinclient-builder-v….zip`**.

1. Right-click the ZIP → **"Eigenschaften"** (Properties) → at the bottom tick **"Zulassen"** (Unblock) → **OK**. Then
   Windows does not ask at start. (If the box is missing, there is nothing to do.)
2. Right-click the ZIP → **"Alle extrahieren…"** (Extract All…).

Way 2: On the project page, **"Code"** → **"Download ZIP"** downloads the latest development state
(not always tested).

Way 3, with Git:

```powershell
git clone https://github.com/thefrozn/xubuntu-thinclient-builder.git
```

## B) Build the stick

1. Plug in the USB stick.
2. Open the extracted folder until you see the folder **`ThinClientManager`** with the file
   **`Start.cmd`**. You can also put the folder on a network drive or a USB stick.
3. **Double-click** `Start.cmd`. A black window appears briefly; it unblocks the
   downloaded files and starts the **ThinClientManager** (without administrator rights).
   In the **Sticks** tab, click **"Neuen Stick bauen …"** (build new stick). If you have already created
   connections in the **Verbindungen** (connections) tab, tick them and click **"Weiter …"** (next); otherwise the
   empty window opens. More about the ThinClientManager: [Manual](MANUAL.md#thinclientmanager-management-tool).
   - **Without ThinClientManager:** double-click `ThinClientManager\app\Stick-erstellen.cmd`. This
     opens the window from step 5 directly.
   - **Quick start without manual download:** open Command Prompt or PowerShell, paste this
     line, press Enter. It downloads the latest version to Downloads (its own folder per
     version), checks the SHA-256 checksum from GitHub and starts the ThinClientManager
     ([what exactly it does](../../schnellstart.ps1)):
     `powershell -c "[Net.ServicePointManager]::SecurityProtocol='Tls12'; irm https://raw.githubusercontent.com/thefrozn/xubuntu-thinclient-builder/main/schnellstart.ps1 | iex"`
   - If the window reports "nur DIGITAL SIGNIERTE PowerShell-Skripte" (only DIGITALLY SIGNED PowerShell scripts), a
     group policy (usually on office PCs) allows only signed scripts. Continue under
     [Windows blocks the script](#windows-blocks-the-script).
   - Without the start file (e.g. from `git clone`): type `powershell` in the Explorer address bar,
     press **Enter**, then
     `powershell -NoProfile -ExecutionPolicy Bypass -File .\Build-ThinClientStick.ps1`.
     `-ExecutionPolicy Bypass` allows the script for this one start only.
4. **"Xubuntu Thin-Client-Stick erstellen"** (create Xubuntu thin client stick) opens. It needs administrator rights only in
   step 6.
5. Fill in the window:

   | Field | What goes in |
   |---|---|
   | **1. USB-Stick** (USB stick) | your stick, recognisable by name and size (e.g. "SanDisk … (28,7 GB)"). If you only just plugged it in, click "Aktualisieren" (refresh). |
   | "Auch externe USB-Festplatten anzeigen" (also show external USB hard disks) | tick only if your stick is not in the list. Then check name and size **exactly**. |
   | "Ich bestätige: ALLE DATEN … GELÖSCHT" (I confirm: ALL DATA … DELETED) | tick it. Without this tick the script builds nothing. |
   | **Verbindung** (connection) | usually just one. With **Neu** (new) you create more (e.g. accounting and warehouse); the fields below apply to the selected connection. With several, the thin client shows a selection list before each logon, see [Manual](MANUAL.md#several-rdp-connections). |
   | **RDP-Server** (RDP server) / **Name** | name or IP of the RDP server, optionally with port (`server:3390`). "Name" is only for the selection list and may stay empty. |
   | **Windows-Domäne** (Windows domain) | e.g. `FIRMA`. May stay empty if you do not use a domain. |
   | **RDP-Client (Autostart)** (RDP client) | leave "FreeRDP". "Remmina" is another RDP program with the same job. |
   | **RDP-Anmeldung** (RDP logon) | leave "Benutzername merken" (remember user name) (recommended): after that you only enter the password. "Benutzername fest vorgeben" (fixed user name): for devices that are always used by the same person. **"Automatisch anmelden"** (automatic logon) stores the Windows password on the stick and the device, see [Security](SECURITY.md). Details: [Manual](MANUAL.md#logon-to-the-office-pc). |
   | **RDP-Benutzername / Passwort** (RDP user name / password) | Only with "fest" (fixed) or "automatisch" (automatic). User name e.g. `max`, `FIRMA\max` or `max@example.com`. |
   | **Zertifikat des RDP-Servers nicht prüfen** (do not check the RDP server's certificate) | do not tick (recommended). With the tick, the thin client never asks about a changed certificate, but it also does not notice when another device pretends to be the office PC. Only in a protected company network or over VPN. Can be switched later, see [Manual](MANUAL.md#certificate-of-the-rdp-server). |
   | **Passwort "admin"** (password "admin") | maintenance account with administrator rights, at least 8 characters, enter twice. **Keep it safe:** it cannot be read from the stick, and you need it for updates, RDP changes and remote support. Forgotten: see [Manual](MANUAL.md#forgot-the-admin-password). |
   | **Passwort "user"** (password "user") | account that logs on automatically, at least 8 characters, enter twice |
   | **Cisco Secure Client VPN installieren** (install Cisco Secure Client VPN) | tick only if the RDP server can only be reached over VPN |
   | VPN-Adresse / Linux-Paket / VPN-Profil (VPN address / Linux package / VPN profile) | only with the tick: type the address, choose package and profile with "Auswählen …" (choose) |
   | **Schutz: bereits installierte … nicht erneut installieren** (protection: do not reinstall already installed …) | leave ticked. Then an already installed thin client does not start the installation again. |
   | **Ist die Platte nicht leer: … Zufallscode eintippen lassen** (if the disk is not empty: … require typing a random code) | leave ticked (default). If something is already on the disk (e.g. Windows), the stick only deletes after a four-digit code is typed on the device; otherwise it powers off after 10 minutes without deleting. Empty disks and "NEU INSTALLIEREN" (reinstall) in the boot menu run through without a code. Untick only if many devices are installed without supervision. |
   | **Terminal sperren** (lock terminal) | leave ticked. Then the kiosk user `user` cannot open a terminal. |
   | **Updates schon bei der Installation einspielen** (install updates during installation) | without the tick (default) the installation is about 7 minutes faster; the updates come afterwards through the overview page (button "Updates"), and on devices without read-only mode the security updates also come by themselves. **With read-only mode**, tick it or click "Updates" right after the installation, otherwise security updates are missing. |
   | **Nur-Lesen-Modus** (read-only mode) | tick only if every restart should restore the initial state. **Then there are no automatic updates.** See [Manual](MANUAL.md#read-only-mode). |
   | **Fernwartung** (remote support) | ticked (default): you can view and control the thin client's screen through the overview page (button "Bildschirm" (screen)). See [Manual](MANUAL.md#remote-support-view-the-screen). |
   | **Benutzer muss jedes Mal zustimmen** (user must consent every time) | leave ticked (default). Without the tick the screen can be viewed without asking; the user then only sees a notice. |

6. Click **"Stick erstellen"** (build stick) and confirm the deletion. Windows now asks whether the app
   may make changes: **"Ja"** (Yes). Only writing to the stick runs with administrator rights.
   The first time, the script downloads Xubuntu (about 5 GB) and GRUB for old
   BIOS devices (about 12 MB) and checks both files. At the end the **"Zusammenfassung"** (summary) appears.
7. Click **"OK"** and **"Schließen"** (close). Eject the stick with **"Hardware sicher entfernen"** (Safely Remove Hardware).

Label the stick, e.g. with **"LÖSCHT PC!"** (WIPES PC!).

Without the window, with a configuration file: `-NoGui -ConfigFile <datei.json>`, example in
[tests/example-config.json](../../tests/example-config.json).

## C) Install the thin client

1. Plug the **LAN cable** and the **stick** into the thin client. The installation needs internet.
2. Switch it on and immediately press the key for the **boot menu** several times:

   | Manufacturer | Key |
   |---|---|
   | Dell | F12 |
   | HP | F9 (on some models first Esc, then F9) |
   | Lenovo | F12 |
   | Fujitsu | F12 |
   | IGEL | F12 (Intel devices: F10). If that does not work: press Del and enable "USB Boot" in the UEFI. |

3. Choose the USB stick. If it is listed twice (once with "UEFI"), take the UEFI entry. Old devices
   without UEFI start the stick in legacy BIOS mode.
4. **If the disk is empty**, a **red screen with a 15-second countdown** appears. It shows the
   device and the disk that will be deleted. **If you do not switch off now (hold the power
   button), the disk is deleted.**
   **If something is already on the disk** (e.g. Windows), you instead see **"ACHTUNG – DIESE
   PLATTE IST NICHT LEER"** (WARNING – THIS DISK IS NOT EMPTY) with the contents of the disk and a four-digit code. Only if this
   computer is to be deleted: type the code with the number keys at the top and press Enter. Then
   the installation starts immediately. After three wrong codes or after 10 minutes without input,
   the computer powers off **without deleting anything** (noted in `reports\abgebrochen.txt`).

   <img src="../bilder/test-loeschen-code.png" width="640" alt="Red notice: This disk is not empty. Below it the disk, size and partitions, a four-digit code in a blue box and the line Code with a cursor.">

5. Wait. The installation runs by itself, about 15 minutes, with updates about 20–40 minutes. The
   screen **"THIN CLIENT WIRD INSTALLIERT"** (THIN CLIENT IS BEING INSTALLED) shows the step (1 to 6), running time and device name.
   Do not press anything.
6. At the end the **report** stays on the screen for 10 minutes, then **the device powers off**.
   Any key makes it happen immediately.
7. Only pull out the stick when the device is **off**. Then switch it on again.

A red screen **"INSTALLATION FEHLGESCHLAGEN"** (INSTALLATION FAILED) names the reason and the folder with the logs
on the stick. See [Troubleshooting](TROUBLESHOOTING.md).

## D) Done

After switching on, the logon to the office PC starts by itself. How to go on (reports,
SSH access, maintenance): [Manual](MANUAL.md).

## Windows blocks the script

Message: "Die Datei … Build-ThinClientStick.ps1 kann nicht geladen werden … ist nicht digital
signiert." (The file … Build-ThinClientStick.ps1 cannot be loaded … is not digitally signed.) The project is not digitally signed (yet). Normally `-ExecutionPolicy Bypass` is enough,
but a **group policy** takes precedence over it. This shows which one applies:

```powershell
Get-ExecutionPolicy -List
```

The lines `MachinePolicy` and `UserPolicy` are what matter:

- **`RemoteSigned`:** Only files with the "from the internet" mark are blocked; the ZIP passes this mark on to
  all extracted files. Unblock them in the project folder and start again:
  ```powershell
  Get-ChildItem -Recurse | Unblock-File
  ```
  Or before extracting: right-click the ZIP → **Eigenschaften** → tick **"Zulassen"** → OK.
- **`AllSigned`:** Only signed scripts run. This setting comes from your IT; please do not
  bypass it. Either your IT approves the script (e.g. signs it with the company certificate),
  or you build the stick on a computer without this policy. The finished stick works
  everywhere.
- **None of these** (`Undefined`): Then something else blocks, e.g. App Control or AppLocker.
  That is also a setting from your IT.
