# xubuntu-thinclient-builder

Ein PowerShell-Skript erstellt unter Windows einen USB-Stick. Startet ein Thin Client von diesem
Stick, wird er **ohne Rückfrage** mit **Xubuntu LTS** installiert und eingerichtet. Danach läuft er
als Kiosk:

> Einschalten → automatische Anmeldung → (optional) **Cisco Secure Client** (VPN, inkl. Passwort/2FA) →
> **RDP-Sitzung** im Vollbild über alle Monitore → nach dem Abmelden startet die Anmeldung neu.

**Zwei Varianten**, wählbar per Haken „Cisco Secure Client VPN installieren“ (Standard: **aus**):

| | Mit Cisco | Ohne Cisco (Standard) |
|---|---|---|
| Auf dem Stick | Cisco-Paket, VPN-Profil, VPN-Adresse | nichts davon |
| Nach dem Auto-Login | Cisco-Fenster → warten bis VPN verbunden → RDP | warten, bis Netzwerk steht und der RDP-Server auf TCP 3389 antwortet → RDP |
| Kommt keine Verbindung zustande | Cisco-Fenster bleibt offen bzw. öffnet sich erneut | nach 3 Minuten Meldung „nicht erreichbar“, dann automatisch neuer Versuch |
| Report | `Cisco VPN: installiert`, VPN-Adresse, Version | `Cisco VPN: nicht gewählt` |

In beiden Varianten startet die RDP-Verbindung nach Abmeldung oder Abbruch neu, und das Symbol
„Firmen-PC“ funktioniert.

Getestete Basis: **Xubuntu 26.04.1 LTS**. Das Skript ermittelt automatisch die jeweils neueste LTS.

---

## ⚠️ Sicherheitshinweise – bitte zuerst lesen

| Risiko | Was das bedeutet | Was du tun solltest |
|---|---|---|
| **Der Stick löscht jeden Rechner**, von dem er bootet | Nach 15 Sekunden Warnung (ohne Eingabe) wird die größte interne Platte **vollständig gelöscht**. Das passiert auch an einem fremden PC, an dem versehentlich vom Stick gestartet wird. | Stick deutlich beschriften („LÖSCHT PC!“), wegschließen, nicht verleihen. Abbrechen geht nur durch **Ausschalten** während des Countdowns. |
| **Private SSH-Schlüssel auf dem Stick** | Unter `reports\<hostname>\admin_ed25519` liegt pro Gerät der Schlüssel für `admin` (mit **sudo**). Wer den Stick hat, hat Root-Zugriff auf alle installierten Thin Clients (im selben Netz). | Schlüssel nach der Installation an einen sicheren Ort verschieben (z. B. Passwort-Tresor) und vom Stick löschen. FAT32 kennt keine Dateirechte. |
| Passwort-Hashes auf dem Stick | `admin` und `user` liegen nur als SHA-512-crypt-Hash vor (100 000 Runden), aber ein Hash lässt sich offline angreifen. | Lange Passwörter verwenden (≥ 12 Zeichen). |
| Endlos-Neuinstallation | Bleibt der Stick nach der Installation stecken und steht USB in der Bootreihenfolge vorn, würde er wieder installieren. | Ist in der GUI standardmäßig abgesichert: Ein bereits installierter Thin Client bootet von der internen Platte. Eine Neuinstallation muss man im Menü ausdrücklich wählen. |
| RDP-Zertifikat | FreeRDP nutzt `/cert:tofu`: Das erste Server-Zertifikat wird gemerkt, Änderungen werden abgelehnt. | Bei einem neuen Server-Zertifikat `~/.config/freerdp/server/*` des Benutzers `user` löschen. |

---

## 1. Stick bauen (Windows 10/11)

**Voraussetzungen:** USB-Stick mit mindestens **8 GB** und Internet. Nur für die Variante mit VPN:
Cisco-Secure-Client-Paket für Linux (`…-predeploy-k9.tar.gz` oder `.deb`) und das VPN-Profil
(`.xml`) deiner Firma.

1. Repository herunterladen (grüner Button „Code“ → „Download ZIP“) und entpacken.
2. `Build-ThinClientStick.ps1` per Rechtsklick → **„Mit PowerShell ausführen“** starten.
   Oder in PowerShell:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\Build-ThinClientStick.ps1
   ```
   Das Skript fordert selbst Adminrechte an.
3. Im Fenster ausfüllen: Stick, RDP-Server, Domäne, RDP-Client (FreeRDP/Remmina) und die
   Passwörter für `admin` und `user`. **Optional** den Haken „Cisco Secure Client VPN installieren“
   setzen. Erst dann sind VPN-Adresse, Cisco-Paket und VPN-Profil aktiv und Pflichtfelder.
   Dann **„Stick erstellen“**.
4. Das Skript lädt das ISO (≈ 5 GB) beim ersten Mal herunter, prüft es per SHA256 und legt es
   im Cache unter `%LOCALAPPDATA%\xubuntu-thinclient-builder\cache` ab. Danach richtet es den Stick
   ein. Am Ende erscheint eine Zusammenfassung.

Es werden nur Windows-Bordmittel verwendet: Storage-Cmdlets, `Mount-DiskImage`, `robocopy`,
`diskpart` und WinForms. Fremdtools sind nicht nötig.

**Aufbau des Sticks**

| Partition | Inhalt |
|---|---|
| `TCBOOT` (FAT32, EFI) | ISO-Inhalt, angepasste `boot/grub/grub.cfg`, `autoinstall.yaml`. Unter Windows ausgeblendet. |
| `TCDATA` (FAT32) | `autoinstall\` (Konfiguration), `payload\` (Cisco, Skripte), `reports\` (Ergebnisse). Unter Windows sichtbar. |

## 2. Thin Client installieren

1. **Netzwerkkabel** anschließen. Die Installation braucht Internet (DHCP).
2. Im BIOS/UEFI vom Stick starten (meist F12, F9 oder F10). Secure Boot darf aktiv bleiben.
3. Es gibt kein Menü. Nach dem Start erscheint ein **roter Countdown (15 s)** mit Hostname,
   Zielplatte und Größe. **Wer jetzt nicht ausschaltet, löscht die Platte.**
4. Die Installation läuft automatisch (je nach Internetverbindung ca. 15–40 Minuten).
5. Am Ende werden Report und Schlüssel auf den Stick geschrieben und der Stick wird sauber
   ausgehängt. Danach steht der **Report 10 Minuten** mit Countdown am Bildschirm:
   *„Installation abgeschlossen. Gerät schaltet sich aus. Stick abziehen, dann einschalten.“*
   Danach **schaltet sich der Rechner aus** (kein Neustart). Ein **beliebiger Tastendruck**
   schaltet sofort aus. Den Stick erst abziehen, wenn das Gerät aus ist, dann wieder einschalten.
6. Auf dem Stick liegt danach unter `reports\<hostname>\`:
   - `report.txt`: Hardware, IP, MAC, Seriennummer, Fingerprints, Versionen
   - `connect.cmd`: **Doppelklick** öffnet eine SSH-Verbindung als `admin` (Windows-OpenSSH)
   - `admin_ed25519`, `known_hosts`, `install.log`, `status.txt`

**Hostname:** `hersteller-cpu-RAMg-PLATTEg-MAC4`, z. B. `dell-n5105-8g-64g-a1b2`. Ist der Name in
`reports\` schon vorhanden, wird `-1` … `-9`, dann `-0` angehängt.

## 3. Betrieb

- Der Thin Client meldet `user` automatisch an.
- **Mit Cisco:** Es öffnet sich das **Cisco-Fenster** (Passwort/2FA). Sobald das VPN steht, startet
  der RDP-Client.
- **Ohne Cisco:** Ein Hinweisfenster zeigt „Warte auf Netzwerk …“ bzw. „Warte auf Firmen-PC …“,
  bis der RDP-Server auf Port 3389 antwortet (bzw. auf dem Port aus `server:port`). Dann startet
  der RDP-Client.
- Der **RDP-Client** läuft im Vollbild über alle Monitore. Bei FreeRDP fragt ein Fenster nach
  Benutzername und Passwort, Remmina fragt selbst.
- Nach dem Abmelden oder Abbrechen startet die Anmeldung von vorn. Das Symbol **„Firmen-PC“** auf
  dem Desktop startet die Verbindung manuell.
- Sicherheitsupdates werden automatisch installiert (`unattended-upgrades`).

## 4. Fehlerbehebung

| Problem | Ursache / Lösung |
|---|---|
| Stick erscheint nicht in der Liste | Es werden nur USB-Wechseldatenträger angezeigt. Manche Sticks melden sich als Festplatte: dann „Auch externe USB-Festplatten anzeigen“ aktivieren und **genau** prüfen. |
| Download bricht ab | Einfach erneut starten. Der Download wird fortgesetzt (`.part` im Cache). |
| „SHA256 stimmt nicht“ | Die Datei war beschädigt und wurde gelöscht. Erneut starten. |
| Thin Client bootet nicht vom Stick | Im UEFI „USB Boot“ aktivieren, den CSM/Legacy-Modus **aus**. Secure Boot muss die „Microsoft UEFI CA“ (Drittanbieter) erlauben. Bei Lenovo/HP heißt das oft „Allow 3rd party UEFI CA“. |
| Roter Bildschirm „INSTALLATION FEHLGESCHLAGEN“ | Die Logs liegen auf dem Stick unter `reports\<hostname>\install.log` und `installer-logs\`. Häufig fehlt das Netzwerk (Kabel/DHCP) oder es ist keine interne Platte ≥ 16 GB vorhanden. |
| „Bereits installiert – vom internen Datenträger starten“ | Das ist der Schutz gegen Endlos-Neuinstallation. Für eine Neuinstallation im Menü „NEU INSTALLIEREN“ wählen. |
| Cisco-Fenster erscheint nicht | `report.txt` → Zeile „Cisco VPN“ prüfen. „nicht gewählt“: Der Stick wurde ohne Cisco gebaut. „Fehler (Installation fehlgeschlagen …)“: Der Dienst `thinclient-cisco-retry` wiederholt die Installation beim nächsten Start, Log: `journalctl -u thinclient-cisco-retry`. „Fehler (… fehlt auf dem Stick)“: Stick neu bauen. |
| „Firmen-PC ist nicht erreichbar“ (ohne Cisco) | Netzwerkkabel und DHCP prüfen. Ist der RDP-Server aus dem LAN direkt erreichbar (Port 3389)? Falls er nur per VPN erreichbar ist, den Stick mit Cisco bauen. Es wird automatisch erneut versucht. |
| Gerät bleibt nach der Installation an | Der Report steht 10 Minuten am Bildschirm, danach schaltet das Gerät aus. Mit einem Tastendruck geht es sofort. |
| VPN verbindet nicht automatisch | Einmal im Cisco-Fenster auf „Connect“ klicken. Ob `AutoConnectOnStart` unter Linux greift, hängt vom VPN-Profil ab (siehe `docs/RECHERCHE.md`). |
| Monitore in falscher Reihenfolge | Die Reihenfolge folgt den Anschlüssen (z. B. DP-1 links, DP-2 rechts). Kabel tauschen. |
| SSH: „Permission denied“ | Läuft `connect.cmd` vom Stick des richtigen Geräts? IP geändert (DHCP)? Dann `TC_IP` in `connect.cmd` anpassen. |
| Log des Kiosks | Auf dem Thin Client: `/home/user/.cache/thinclient-kiosk.log` |

## 5. Test in einer VM (Hyper-V, Generation 2, Secure Boot)

```powershell
# 1. Hyper-V aktivieren (einmalig, als Admin, danach Neustart)
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All

# 2. "Stick" als VHDX bauen (kein USB-Stick nötig). Es öffnet sich die normale GUI.
.\Build-ThinClientStick.ps1 -VhdxPath C:\HyperV\tc-stick.vhdx

# 3. VM anlegen: Gen 2, Secure Boot mit "Microsoft UEFI CA", 4 GB RAM, 64-GB-Zielplatte
New-VM -Name TC-Test -Generation 2 -MemoryStartupBytes 4GB -SwitchName 'Default Switch' `
       -NewVHDPath C:\HyperV\tc-disk.vhdx -NewVHDSizeBytes 64GB
Set-VMMemory   TC-Test -DynamicMemoryEnabled $false
Set-VMProcessor TC-Test -Count 2
Set-VMFirmware TC-Test -EnableSecureBoot On -SecureBootTemplate MicrosoftUEFICertificateAuthority
Add-VMHardDiskDrive TC-Test -Path C:\HyperV\tc-stick.vhdx
Set-VMFirmware TC-Test -FirstBootDevice (Get-VMHardDiskDrive TC-Test | Where-Object Path -like '*tc-stick*')

# 4. Starten und zusehen
Start-VM TC-Test; vmconnect.exe localhost TC-Test
```

**Was du sehen solltest:**
1. Kein GRUB-Menü. Der Live-Desktop startet, der Installer läuft von selbst.
2. Der rote Countdown nennt als Zielplatte `/dev/sda` (64 GB). Die Stick-VHDX wird als Boot-Medium
   erkannt und ausgeschlossen.
3. Nach der Installation steht der Report mit Countdown (10:00) am Bildschirm. Eine Taste drücken:
   Die VM muss sich sofort **ausschalten** (Zustand „Aus“, kein Neustart).
4. VM wieder starten (Stick-VHDX noch eingebunden). Jetzt muss das Menü **„bereits installiert“**
   kommen und nach 10 s von der Platte booten. Das testet den Schutz.
5. Danach folgen Autologin und, je nach Variante, das Cisco-Fenster oder „Warte auf Firmen-PC …“,
   dann der RDP-Dialog.
6. Reports ansehen: VM ausschalten, `tc-stick.vhdx` im Explorer doppelklicken → Laufwerk `TCDATA`.

Ohne echtes Cisco-Paket am einfachsten die Variante **ohne Cisco** testen. Wer die Cisco-Logik
trotzdem prüfen will, kann eine beliebige Datei mit passender Endung angeben. Der Report meldet
dann „Cisco VPN: Fehler (Installation fehlgeschlagen …)“, alles andere lässt sich trotzdem prüfen.
Zwei Monitore lassen sich in Hyper-V nicht realistisch testen.

## Projektstruktur

```
Build-ThinClientStick.ps1        Stick-Erstellung (GUI, Download, Partitionierung, Hashes)
src/autoinstall/autoinstall.yaml Autoinstall-Vorlage (Subiquity)
src/grub/grub.cfg                GRUB-Vorlage (Timeout 0, Schutz vor Neuinstallation)
src/payload/scripts/             early.sh (Platte, Hostname, Countdown), late.sh (Einrichtung, Report),
                                 error.sh, install-cisco.sh, common.sh
src/payload/kiosk/               kiosk.sh ([VPN →] RDP-Schleife), displays.sh, Firmen-PC.desktop
src/payload/xfconf/              Xfce-Einstellungen (kein Bildschirmschoner/Standby)
tests/                           Test-BuildFunctions.ps1, test-hostname.sh, test-install-end.sh,
                                 test-kiosk.sh, test-late-sim.sh (alle ohne Admin/Root lauffähig)
docs/                            Anforderungen, Recherche (geprüfte Fakten), Architektur, Status
```

Wie Autoinstall bei Xubuntu 26.04 funktioniert und welche Punkte noch per VM-Test bestätigt werden
müssen, steht in [`docs/RECHERCHE.md`](docs/RECHERCHE.md). Die Design-Entscheidungen stehen in
[`docs/ARCHITEKTUR.md`](docs/ARCHITEKTUR.md).
