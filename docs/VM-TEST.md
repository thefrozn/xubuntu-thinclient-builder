# Test in einer virtuellen Maschine (Hyper-V)

[English](en/VM-TEST.md)

Damit kannst du den Stick ohne echten Thin Client ausprobieren. Statt eines USB-Sticks baut das
Skript eine virtuelle Platte (VHDX). Kein physischer Datenträger wird angefasst.

**Voraussetzung:** Hyper-V gibt es nur in **Windows 10/11 Pro, Enterprise oder Education**, nicht in
Windows Home. Du brauchst Adminrechte.

## 1. Hyper-V einschalten (einmalig)

PowerShell als Administrator öffnen (Rechtsklick auf Start → „Terminal (Administrator)“) und:

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All
```

Danach Windows neu starten.

## 2. „Stick“ als VHDX bauen

Im Projektordner (siehe README, Schritt B) statt des normalen Befehls:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Build-ThinClientStick.ps1 -VhdxPath C:\HyperV\tc-stick.vhdx
```

Es öffnet sich das normale Fenster. Die Stick-Auswahl zeigt „TESTMODUS: VHDX …“.

## 3. VM anlegen und starten

PowerShell als Administrator:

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

Das legt eine VM der Generation 2 an (UEFI, Secure Boot mit „Microsoft UEFI CA“, 4 GB RAM,
64-GB-Zielplatte), hängt die Stick-VHDX an und startet von ihr.

## 4. Was du sehen solltest

1. Kein GRUB-Menü. Der Live-Desktop startet, der Installer läuft von selbst. Nach dem Countdown
   steht „THIN CLIENT WIRD INSTALLIERT“ mit Schritt 1 bis 6 am Bildschirm.
2. Der rote Countdown nennt als Zielplatte `/dev/sda` (64 GB). Die Stick-VHDX wird als Boot-Medium
   erkannt und ausgeschlossen.
3. Nach der Installation steht der Report mit Countdown (10:00) am Bildschirm, darunter
   „Stick-Pruefung: OK“ und „Stick sauber ausgehaengt.“, **ohne** rote ACHTUNG-Zeile.
4. Eine Taste drücken: Die VM muss sich sofort **ausschalten** (Zustand „Aus“, kein Neustart).
5. VM wieder starten (Stick-VHDX noch eingebunden). Jetzt muss das Menü „Thin Client ist bereits
   installiert …“ kommen und nach 10 s von der Platte starten. Das testet den Schutz.
6. Danach folgen die automatische Anmeldung und, je nach Variante, das Cisco-Fenster oder
   „Warte auf Firmen-PC …“, dann die RDP-Anmeldung.
7. Reports ansehen: VM ausschalten, `C:\HyperV\tc-stick.vhdx` im Explorer doppelklicken → Laufwerk
   `TCDATA` → `reports\<gerätename>\`. `status.txt` muss „ERFOLGREICH“ und „Stick-Pruefung: OK“
   enthalten, `logs\` die Ordner `skripte`, `installer`, `system`.

## 5. Legacy-BIOS testen (Hyper-V Generation 1)

Eine VM der Generation 1 startet mit klassischem BIOS. Dieselbe Stick-VHDX hängt dort als erste
IDE-Platte (von ihr startet das BIOS), die Zielplatte als zweite:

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

Erwartet wird dasselbe wie oben, mit zwei Unterschieden: Der Report zeigt „Bootmodus : Legacy-BIOS“,
und beim zweiten Start kommt das Menü „bereits installiert“ aus dem BIOS-GRUB (Textmodus); nach 10 s
startet die zweite Platte. Nicht beide VMs gleichzeitig mit derselben Stick-VHDX starten.
(Diese Anleitung ist noch nicht in Hyper-V ausprobiert. Stand des BIOS-Tests: siehe STATUS.md.)

Ohne echtes Cisco-Paket teste am einfachsten die Variante **ohne Cisco**. Wer die Cisco-Logik
trotzdem prüfen will, kann eine beliebige Datei mit passender Endung angeben. Der Report meldet dann
„Cisco VPN: Fehler (Installation fehlgeschlagen …)“, alles andere lässt sich trotzdem prüfen.
Zwei Monitore lassen sich in Hyper-V nicht realistisch testen.

Welche Punkte noch per VM-Test bestätigt werden müssen, steht in [RECHERCHE.md](RECHERCHE.md)
(Abschnitt „Offen“).

## Automatische Tests (ohne VM, ohne Adminrechte)

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-BuildFunctions.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-ConnectCmd.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-StartCmd.ps1
```

In Git Bash:

```bash
for t in tests/test-*.sh; do bash "$t" || echo "FEHLER in $t"; done
```
