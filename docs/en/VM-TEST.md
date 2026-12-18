# Test in a virtual machine

[Deutsch](../VM-TEST.md)

With this you can try the stick without a real thin client. Instead of a USB stick, the
script builds a virtual disk (VHDX). No physical drive is touched.

**Requirement:** Hyper-V is only available in **Windows 10/11 Pro, Enterprise or Education**, not in
Windows Home. You need administrator rights.

## 1. Turn on Hyper-V (once)

Open PowerShell as administrator (right-click Start → "Terminal (Administrator)") and run:

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All
```

Then restart Windows.

## 2. Build the "stick" as a VHDX

In the project folder (see README, step B), instead of the normal command:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Build-ThinClientStick.ps1 -VhdxPath C:\HyperV\tc-stick.vhdx
```

The normal window opens. The stick selection shows "TESTMODUS: VHDX …" (TEST MODE: VHDX …).

## 3. Create and start the VM

PowerShell as administrator:

```powershell
New-VM -Name TC-Test -Generation 2 -MemoryStartupBytes 4GB -SwitchName 'Default Switch' `
       -NewVHDPath C:\HyperV\tc-disk.vhdx -NewVHDSizeBytes 64GB
Set-VMMemory   TC-Test -DynamicMemoryEnabled $false
Set-VMProcessor TC-Test -Count 2
Set-VMFirmware TC-Test -EnableSecureBoot On -SecureBootTemplate MicrosoftUEFICertificateAuthority
Add-VMHardDiskDrive TC-Test -Path C:\HyperV\tc-stick.vhdx
Set-VMFirmware TC-Test -FirstBootDevice (Get-VMHardDiskDrive TC-Test | Where-Object Path -like '*tc-stick*')
Start-VM TC-Test; vmconnect.exe localhost TC-Test
```

This creates a generation 2 VM (UEFI, Secure Boot with "Microsoft UEFI CA", 4 GB RAM,
64 GB target disk), attaches the stick VHDX and starts from it.

## 4. What you should see

1. No GRUB menu. The live desktop starts, the installer runs by itself. After the countdown,
   "THIN CLIENT WIRD INSTALLIERT" (THIN CLIENT IS BEING INSTALLED) with step 1 to 6 is on the screen.
2. The red countdown names `/dev/sda` (64 GB) as the target disk. The stick VHDX is recognised as the boot medium
   and excluded.
3. After the installation, the report with a countdown (10:00) is on the screen, below it
   "Stick-Pruefung: OK" (stick check: OK) and "Stick sauber ausgehaengt." (stick cleanly unmounted), **without** a red ACHTUNG (WARNING) line.
4. Press a key: the VM must **power off** immediately (state "Aus" (Off), no restart).
5. Start the VM again (stick VHDX still attached). Now the menu "Thin Client ist bereits
   installiert …" (thin client is already installed …) must appear and start from the disk after 10 s. This tests the reinstall protection.
6. Then follow the automatic logon and, depending on the variant, the Cisco window or
   "Warte auf Firmen-PC …" (waiting for office PC …), then the RDP logon.
7. View the reports: power off the VM, double-click `C:\HyperV\tc-stick.vhdx` in Explorer → drive
   `TCDATA` → `reports\<gerätename>\`. `status.txt` must contain "ERFOLGREICH" (SUCCESSFUL) and "Stick-Pruefung: OK",
   `logs\` the folders `skripte`, `installer`, `system`.

## 5. Test legacy BIOS (Hyper-V generation 1)

A generation 1 VM starts with a classic BIOS. The same stick VHDX is attached there as the first
IDE disk (the BIOS starts from it), the target disk as the second:

```powershell
New-VM -Name TC-Test-BIOS -Generation 1 -MemoryStartupBytes 4GB -SwitchName 'Default Switch'
Set-VMMemory   TC-Test-BIOS -DynamicMemoryEnabled $false
Set-VMProcessor TC-Test-BIOS -Count 2
Add-VMHardDiskDrive TC-Test-BIOS -ControllerType IDE -ControllerNumber 0 -ControllerLocation 0 -Path C:\HyperV\tc-stick.vhdx
New-VHD C:\HyperV\tc-disk-bios.vhdx -SizeBytes 64GB -Dynamic | Out-Null
Add-VMHardDiskDrive TC-Test-BIOS -ControllerType IDE -ControllerNumber 0 -ControllerLocation 1 -Path C:\HyperV\tc-disk-bios.vhdx
Set-VMBios TC-Test-BIOS -StartupOrder @('IDE', 'CD', 'LegacyNetworkAdapter', 'Floppy')
Start-VM TC-Test-BIOS; vmconnect.exe localhost TC-Test-BIOS
```

Expect the same as above, with two differences: the report shows "Bootmodus : Legacy-BIOS" (boot mode: legacy BIOS),
and on the second start the "bereits installiert" (already installed) menu comes from the BIOS GRUB (text mode); after 10 s
the second disk starts. Do not start both VMs at the same time with the same stick VHDX.
(This guide has not yet been tried in Hyper-V. Status of the BIOS test: see STATUS.md (German).)

Without a real Cisco package, the easiest is to test the variant **without Cisco**. If you still want to check
the Cisco logic, you can give any file with a matching extension. The report then says
"Cisco VPN: Fehler (Installation fehlgeschlagen …)" (Cisco VPN: error (installation failed …)), everything else can still be checked.
Two monitors cannot be tested realistically in Hyper-V.

Which points still need to be confirmed by a VM test is listed in [RECHERCHE.md (German)](../RECHERCHE.md)
(section "Offen" (open)).

## Automatic tests (without VM, without administrator rights)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-BuildFunctions.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-ConnectCmd.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-StartCmd.ps1
```

In Git Bash:

```bash
for t in tests/test-*.sh; do bash "$t" || echo "FEHLER in $t"; done
```
