# xubuntu-thinclient-builder

Ein USB-Stick, der Thin Clients vollautomatisch zu RDP-Arbeitsplätzen macht.

- Stick unter Windows per Klick bauen
- Einstecken, einschalten, fertig: keine Fragen, keine Eingaben
- Startet direkt in die RDP-Anmeldung, im Vollbild auf zwei Monitoren
- Optional mit Cisco VPN (bisher nicht mit echtem VPN getestet)

**Stick bauen → Thin Client booten → ausschalten lassen → einschalten → RDP**

---

## Was du brauchst

- Windows-10/11-PC mit Adminrechten und Internet
- USB-Stick mit mindestens **8 GB**. **Alles darauf wird gelöscht.**
- Thin Client mit **UEFI oder Legacy-BIOS** (moderne oder alte Firmware; Secure Boot darf an sein)
  und LAN-Kabel. Installiert wird auf die größte interne Platte (mindestens 16 GB), im selben Modus,
  in dem der Thin Client vom Stick gestartet ist.
- Adresse deines RDP-Servers (z. B. `rds01.firma.local`) und den Namen der Windows-Domäne
  (z. B. `FIRMA`)
- Nur mit VPN: das Cisco-Secure-Client-Paket für Linux (`.tar.gz` oder `.deb`), das VPN-Profil
  (`.xml`) und die VPN-Adresse. Das bekommst du von deiner IT.

## Schritt für Schritt

### A) Herunterladen

1. Öffne https://github.com/thefrozn/xubuntu-thinclient-builder im Browser.
2. Klicke auf den grünen Button **„Code“**, dann auf **„Download ZIP“**.
3. Öffne deinen Download-Ordner. Rechtsklick auf `xubuntu-thinclient-builder-main.zip` →
   **„Alle extrahieren…“** → **„Extrahieren“**. Ein Explorer-Fenster mit dem entpackten Ordner geht auf.

Oder, falls du Git hast:

```powershell
git clone https://github.com/thefrozn/xubuntu-thinclient-builder.git
```

### B) Stick bauen

1. Stecke den USB-Stick ein.
2. Öffne den entpackten Ordner so weit, bis du die Datei `Build-ThinClientStick.ps1` siehst.
3. Klicke oben in die Adressleiste des Explorers, tippe `powershell` und drücke **Enter**.
   Ein PowerShell-Fenster öffnet sich in diesem Ordner.
4. Kopiere diesen Befehl hinein und drücke **Enter**:
   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\Build-ThinClientStick.ps1
   ```
   `-ExecutionPolicy Bypass` erlaubt das Skript nur für diesen einen Start. Deshalb kommt keine
   Sicherheitsabfrage zu Skripten aus dem Internet.
5. Windows fragt: *„Möchten Sie zulassen, dass durch diese App Änderungen an Ihrem Gerät
   vorgenommen werden?“* Klicke **„Ja“**. Das Skript braucht Adminrechte, um den Stick einzurichten.
   Danach öffnet sich das Fenster **„Xubuntu Thin-Client-Stick erstellen“**.
6. Fülle das Fenster aus:

   | Feld | Was hinein gehört |
   |---|---|
   | **1. USB-Stick** | dein Stick, erkennbar an Name und Größe (z. B. „SanDisk … (28,7 GB)“). Steckt er erst seit eben, klicke „Aktualisieren“. |
   | „Auch externe USB-Festplatten anzeigen“ | nur anhaken, wenn dein Stick nicht in der Liste steht. Dann **genau** auf Name und Größe achten. |
   | „Ich bestätige: ALLE DATEN … GELÖSCHT“ | anhaken. Ohne diesen Haken baut das Skript nichts. |
   | **RDP-Server** | Name oder IP des RDP-Servers, optional mit Port (`server:3390`) |
   | **Windows-Domäne** | z. B. `FIRMA`. Darf leer bleiben, wenn ihr keine Domäne nutzt. |
   | **RDP-Client (Autostart)** | „FreeRDP“ lassen. „Remmina“ ist ein anderes RDP-Programm mit derselben Aufgabe. |
   | **Passwort „admin“** | Wartungskonto mit Adminrechten, mindestens 8 Zeichen, zweimal eingeben |
   | **Passwort „user“** | Konto, das sich automatisch anmeldet, mindestens 8 Zeichen, zweimal eingeben |
   | **Cisco Secure Client VPN installieren** | nur anhaken, wenn der RDP-Server nur über VPN erreichbar ist. Ohne Haken bleiben die drei Felder darunter grau. |
   | VPN-Adresse / Linux-Paket / VPN-Profil | nur mit Haken: Adresse eintippen, Paket und Profil per „Auswählen …“ wählen |
   | **Schutz: bereits installierte … nicht erneut installieren** | angehakt lassen. Dann startet ein schon installierter Thin Client die Installation nicht noch einmal. |
   | **Terminal sperren** | angehakt lassen. Dann kann der Kiosk-Benutzer `user` kein Terminal öffnen, auch nicht mit Strg+Alt+T. `admin` darf es weiterhin. |
   | **Nur-Lesen-Modus** | nur anhaken, wenn jeder Neustart den Thin Client in den Ausgangszustand zurücksetzen soll. **Dann gibt es keine automatischen Updates.** Siehe [Nur-Lesen-Modus](#nur-lesen-modus-optional). |

7. Klicke **„Stick erstellen“**. Beim ersten Mal lädt das Skript Xubuntu (ca. 5 GB) und den
   Bootloader GRUB für alte BIOS-Geräte (ca. 12 MB) herunter und prüft beide Dateien. Danach wird
   der Stick beschrieben. Der Balken zeigt den Fortschritt.
   Am Ende erscheint das Fenster **„Zusammenfassung“**.
8. Klicke **„OK“** und dann **„Schließen“**.
9. Klicke unten rechts in der Taskleiste auf das USB-Symbol **„Hardware sicher entfernen und Medium
   auswerfen“**, wähle deinen Stick und ziehe ihn erst dann ab.

Beschrifte den Stick, z. B. mit **„LÖSCHT PC!“**.

### C) Thin Client installieren

1. Stecke das **LAN-Kabel** und den **Stick** in den Thin Client. Die Installation braucht Internet.
2. Schalte ihn ein und drücke sofort mehrmals die Taste für das **Boot-Menü**:

   | Hersteller | Taste |
   |---|---|
   | Dell | F12 |
   | HP | F9 (bei manchen Modellen erst Esc, dann F9) |
   | Lenovo | F12 |
   | Fujitsu | F12 |
   | IGEL | F12 (Intel-Geräte: F10). Klappt das nicht: Entf drücken und im UEFI „USB Boot“ einschalten. |

3. Wähle im Boot-Menü den USB-Stick. Steht er zweimal da (einmal mit „UEFI“), nimm den
   UEFI-Eintrag. Alte Geräte ohne UEFI starten den Stick im Legacy-BIOS-Modus, auch das geht.
4. Nach dem Start erscheint ein **roter Bildschirm mit 15-Sekunden-Countdown**. Er zeigt den Namen
   des Geräts und die Platte, die gelöscht wird. **Wer jetzt nicht ausschaltet (Einschaltknopf lange
   drücken), löscht die Platte.** Wenn du nichts tust, läuft die Installation.
5. Warte. Die Installation läuft allein, je nach Internet ca. 15–40 Minuten. Du siehst dabei den
   Xubuntu-Desktop, aber **kein Installer-Fenster**. Das ist normal: Installiert wird im Hintergrund.
   Nichts anklicken.
6. Am Ende steht 10 Minuten lang der **Report** mit Countdown am Bildschirm:
   *„Installation abgeschlossen. Gerät schaltet sich aus. Stick abziehen, dann einschalten.“*
   Danach **schaltet sich das Gerät aus**. Mit einer beliebigen Taste geht es sofort.
7. Ziehe den Stick erst ab, wenn das Gerät **aus** ist. Dann schalte es wieder ein.

Ein roter Bildschirm **„INSTALLATION FEHLGESCHLAGEN“** nennt den Grund und den Ordner mit den Logs
auf dem Stick. Siehe [Wenn etwas nicht klappt](#wenn-etwas-nicht-klappt).

### D) Fertig

Nach dem Einschalten meldet sich der Thin Client automatisch an:

- **Ohne VPN:** Das Fenster „Warte auf Firmen-PC …“ erscheint, bis der RDP-Server antwortet. Dann
  kommt die RDP-Anmeldung.
- **Mit VPN:** Das Cisco-Fenster erscheint (Passwort, ggf. zweiter Faktor). Sobald das VPN steht,
  kommt die RDP-Anmeldung.
- Nach dem Abmelden startet die Anmeldung von vorn. Das Symbol **„Firmen-PC“** auf dem Desktop
  startet sie von Hand.

Auf dem Stick liegt für jedes Gerät ein Ordner `reports\<gerätename>\`. Der Gerätename hat die Form
`hersteller-cpu-RAMg-PLATTEg-MAC4`, z. B. `dell-n5105-8g-64g-a1b2`. Darin liegen:

| Datei | Inhalt |
|---|---|
| `report.txt` | Hardware, IP, MAC, Seriennummer, Fingerabdrücke, Versionen |
| `status.txt` | „ERFOLGREICH“ oder „FEHLGESCHLAGEN“ mit Grund, dazu die Prüfung der Dateien auf dem Stick |
| `connect.cmd` | SSH-Verbindung zum Gerät als `admin`, per Doppelklick |
| `admin_ed25519`, `known_hosts` | privater SSH-Schlüssel und Fingerabdruck des Geräts (für `connect.cmd`) |
| `logs\` | Diagnose-Logs, nur für die Fehlersuche |

**Per SSH verbinden:** SSH ist ein Fernzugang zur Kommandozeile des Geräts. Stecke den Stick an
deinen Windows-PC und doppelklicke `reports\<gerätename>\connect.cmd`. Das braucht den
OpenSSH-Client, der ab Windows 10 Version 1809 dabei ist. Fehlt er, öffne PowerShell als
Administrator (Rechtsklick auf Start → „Terminal (Administrator)“, unter Windows 10 „Windows
PowerShell (Administrator)“) und führe aus:

```powershell
Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0
```

### Terminal-Sperre

Standardmäßig darf nur `admin` Terminal-Programme starten. Umschalten geht als `admin` jederzeit:
`sudo thinclient-terminal unlock` (freigeben), `sudo thinclient-terminal lock` (sperren),
`thinclient-terminal status`. Ist der Nur-Lesen-Modus an, vorher ausschalten und neu starten, sonst
ist die Änderung nach dem Neustart weg.

### Nur-Lesen-Modus (optional)

Die Platte des Thin Clients wird nur gelesen. Alle Änderungen landen im RAM und sind nach einem
Neustart weg. Das Gerät verträgt so auch hartes Ausschalten besser. Empfohlen sind mindestens 4 GB RAM.

Umschalten geht jederzeit als `admin` (per `connect.cmd`), auch wenn der Haken beim Stick-Bau fehlte.
Es wirkt ab dem nächsten Start:

| Befehl | Wirkung |
|---|---|
| `thinclient-readonly status` | zeigt den Modus jetzt und beim nächsten Start |
| `sudo thinclient-readonly on` | Nur-Lesen-Modus einschalten |
| `sudo thinclient-readonly off` | ausschalten, z. B. für Wartung |

**Updates einspielen (am besten jeden Monat):**

1. `sudo thinclient-readonly off`, dann `sudo reboot`
2. `sudo apt update && sudo apt full-upgrade`
3. `sudo thinclient-readonly on`, dann `sudo reboot`

Auch weg nach jedem Neustart: WLAN-Zugänge, Monitor-Einstellungen und das gemerkte Zertifikat des
RDP-Servers. Firefox und andere Snap-Programme stehen in diesem Modus nicht zur Verfügung.

## Wichtig

- **Der Stick löscht jeden Rechner, von dem er bootet**, auch einen fremden PC. Abbrechen geht nur
  durch Ausschalten während des 15-Sekunden-Countdowns.
- **Auf dem Stick liegen private Schlüssel** (`admin_ed25519`). Damit kommt man als Admin auf die
  Geräte. Bewahre den Stick sicher auf und verschiebe die Schlüssel am besten in einen
  Passwort-Tresor.
- Der Ordner `logs\` ist nur für die Fehlersuche. Nach einer erfolgreichen Installation kannst du ihn
  löschen. Passwörter und Schlüssel werden vor dem Speichern herausgefiltert.

Mehr dazu: [docs/SICHERHEIT.md](docs/SICHERHEIT.md)

## Wenn etwas nicht klappt

| Problem | Lösung |
|---|---|
| Stick steht nicht in der Liste | „Aktualisieren“ klicken. Sonst „Auch externe USB-Festplatten anzeigen“ anhaken und genau prüfen. |
| Thin Client startet nicht vom Stick | Im UEFI/BIOS „USB Boot“ einschalten. Bei Secure Boot die „Microsoft UEFI CA“ bzw. „3rd party UEFI CA“ erlauben. Details: [FEHLERBEHEBUNG.md](docs/FEHLERBEHEBUNG.md). |
| Roter Bildschirm „INSTALLATION FEHLGESCHLAGEN“ | Der Grund steht am Bildschirm. Die Logs liegen auf dem Stick unter `reports\<gerätename>\logs\`, zuerst `FEHLER.txt` lesen. Häufig fehlt das LAN-Kabel oder eine interne Platte ≥ 16 GB. |
| „Der Firmen-PC (…) ist nicht erreichbar.“ | LAN-Kabel prüfen. Ist der RDP-Server nur per VPN erreichbar, baue den Stick mit Cisco neu. |
| Menü „Thin Client ist bereits installiert …“ beim Booten vom Stick | Das ist der Schutz. Für eine Neuinstallation im Menü „NEU INSTALLIEREN“ wählen. |

Alles Weitere: [docs/FEHLERBEHEBUNG.md](docs/FEHLERBEHEBUNG.md)

---

- **VM-Test** ohne echten Thin Client (Hyper-V, braucht Windows Pro oder Enterprise): [docs/VM-TEST.md](docs/VM-TEST.md)
- **Projektstruktur und Technik:** [docs/ARCHITEKTUR.md](docs/ARCHITEKTUR.md)

## Lizenz

Copyright (c) 2026 thefrozn. Lizenziert unter der [Elastic License 2.0](LICENSE) (ELv2).

- **Erlaubt:** kostenlos nutzen (auch in Firmen), kopieren, ändern und weitergeben. Der Lizenztext muss
  dabei bleiben, Änderungen müssen gekennzeichnet sein.
- **Nicht erlaubt:** die Software Dritten als gehosteten oder verwalteten Dienst (z. B. Online-Dienst)
  anbieten.

Verbindlich ist nur der englische Text in [LICENSE](LICENSE). Xubuntu, FreeRDP, Remmina und Cisco Secure
Client gehören nicht zu diesem Projekt und haben eigene Lizenzen. Für den Legacy-BIOS-Start lädt das
Skript GNU GRUB 2.12 (GPL-3.0) von ftp.gnu.org und legt es mit Lizenztext und Quellcode-Hinweis auf
den Stick (`tcbios\`, Module unverändert); im Repository ist GRUB nicht enthalten.
