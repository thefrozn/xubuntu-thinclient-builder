# Installation

[English](en/INSTALLATION.md)

Vom Download bis zum fertigen Thin Client. Begriffe: [Glossar](GLOSSAR.md).

Der ganze Ablauf in gut einer Minute (ohne Ton):

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="bilder/installation.png">
  <img src="bilder/installation.gif" width="640" alt="Einrichtung in vier Schritten: Einstellungen im Fenster am Windows-PC, Stick erstellen, Thin Client vom Stick installieren (15 Sekunden Warnung, automatische Installation, Report, Ausschalten), Übersicht über alle Änderungen und danach die RDP-Anmeldung, bei mehreren Verbindungen mit Auswahlliste.">
</picture>

## Was du brauchst

- Windows-10/11-PC mit Internet. Adminrechte nur für das Schreiben auf den Stick (Windows fragt
  dann); Starten und Verwalten geht ohne.
- USB-Stick mit mindestens **8 GB**. **Alles darauf wird gelöscht.**
- Thin Client mit **UEFI oder Legacy-BIOS** (Secure Boot darf an sein) und LAN-Kabel. Installiert
  wird auf die größte interne Platte (mindestens 16 GB), im selben Modus, in dem der Thin Client vom
  Stick gestartet ist.
- Adresse deines RDP-Servers (z. B. `rds01.firma.local`) und den Namen der Windows-Domäne
  (z. B. `FIRMA`)
- Nur mit VPN: das Cisco-Secure-Client-Paket für Linux (`.tar.gz` oder `.deb`), das VPN-Profil
  (`.xml`) und die VPN-Adresse. Das bekommst du von deiner IT.

## A) Herunterladen

### Schnellweg: ein Befehl

Öffne die **Eingabeaufforderung** (`cmd`) oder **Windows PowerShell**, füge diese Zeile ein und drücke Enter:

```
powershell -c "[Net.ServicePointManager]::SecurityProtocol='Tls12'; irm https://raw.githubusercontent.com/thefrozn/xubuntu-thinclient-builder/main/schnellstart.ps1 | iex"
```

Sie lädt die neueste Version nach „Downloads“, prüft die Prüfsumme und startet den **ThinClientManager**.

Bis v0.6.0 brach der Befehl in **PowerShell 7** (z. B. im Windows-Terminal) mit „Get-FileHash … wurde nicht …
erkannt“ ab. Ab v0.7.0 ist das behoben. Tritt es doch auf: die Eingabeaufforderung nehmen (Windows-Taste, `cmd`,
Enter) oder Weg 1 unten.

Danach im ThinClientManager:

1. Reiter **Verbindungen**: **Neu**, Name und RDP-Server eintragen, **Speichern**.
2. USB-Stick einstecken. Reiter **Sticks**: **Neuen Stick bauen …**, Verbindungen anhaken, **Weiter …**.
3. Stick wählen, Passwörter für `admin` und `user` eintragen, **Stick erstellen**. Fragt Windows
   nach Adminrechten: **Ja**.
4. Thin Client mit LAN-Kabel vom Stick starten. Er installiert sich und schaltet sich aus.
5. Stick wieder einstecken. Reiter **Thin Clients**: Gerät wählen, z. B. **SSH als admin**.

Den Ordner `ThinClientManager` kannst du auf ein Netzlaufwerk, einen USB-Stick oder den PC legen.
Einzelheiten zu jedem Schritt stehen unten und im [Handbuch](HANDBUCH.md#thinclientmanager-verwaltungstool).

### Andere Wege

Weg 1 (empfohlen): Öffne die [neueste Version](https://github.com/thefrozn/xubuntu-thinclient-builder/releases/latest)
und lade unter „Assets“ die Datei **`xubuntu-thinclient-builder-v….zip`** herunter.

1. Rechtsklick auf die ZIP → **„Eigenschaften“** → unten **„Zulassen“** anhaken → **OK**. Dann
   fragt Windows beim Start nicht nach. (Fehlt das Feld, ist nichts zu tun.)
2. Rechtsklick auf die ZIP → **„Alle extrahieren…“**.

Weg 2: Auf der Projektseite **„Code“** → **„Download ZIP“** lädt den neuesten Entwicklungsstand
(nicht immer getestet).

Weg 3, mit Git:

```powershell
git clone https://github.com/thefrozn/xubuntu-thinclient-builder.git
```

## B) Stick bauen

1. Stecke den USB-Stick ein.
2. Öffne den entpackten Ordner so weit, bis du den Ordner **`ThinClientManager`** mit der Datei
   **`Start.cmd`** siehst. Den Ordner kannst du auch auf ein Netzlaufwerk oder einen USB-Stick legen.
3. **Doppelklick** auf `Start.cmd`. Ein schwarzes Fenster erscheint kurz; es entsperrt die
   heruntergeladenen Dateien und startet den **ThinClientManager** (ohne Adminrechte).
   Im Reiter **Sticks** auf **„Neuen Stick bauen …“** klicken. Hast du im Reiter **Verbindungen**
   schon Verbindungen angelegt, hakst du sie an und klickst **„Weiter …“**; sonst öffnet sich das
   leere Fenster. Mehr zum ThinClientManager: [Handbuch](HANDBUCH.md#thinclientmanager-verwaltungstool).
   - **Ohne ThinClientManager:** `ThinClientManager\app\Stick-erstellen.cmd` doppelklicken. Das
     öffnet direkt das Fenster aus Schritt 5.
   - **Schnellstart ohne Download per Hand:** Eingabeaufforderung oder PowerShell öffnen, diese
     Zeile einfügen, Enter. Sie lädt die neueste Version nach „Downloads“ (eigener Ordner je
     Version), prüft die SHA-256-Prüfsumme von GitHub und startet den ThinClientManager
     ([was sie genau tut](../schnellstart.ps1)):
     `powershell -c "[Net.ServicePointManager]::SecurityProtocol='Tls12'; irm https://raw.githubusercontent.com/thefrozn/xubuntu-thinclient-builder/main/schnellstart.ps1 | iex"`
   - Meldet das Fenster „nur DIGITAL SIGNIERTE PowerShell-Skripte“, erlaubt eine
     Gruppenrichtlinie (meist auf Firmen-PCs) nur signierte Skripte. Weiter unter
     [Windows blockiert das Skript](#windows-blockiert-das-skript).
   - Ohne Startdatei (z. B. aus `git clone`): In der Adressleiste des Explorers `powershell` tippen,
     **Enter**, dann
     `powershell -NoProfile -ExecutionPolicy Bypass -File .\Build-ThinClientStick.ps1`.
     `-ExecutionPolicy Bypass` erlaubt das Skript nur für diesen einen Start.
4. Es öffnet sich **„Xubuntu Thin-Client-Stick erstellen“**. Adminrechte braucht es erst in
   Schritt 6.
5. Fülle das Fenster aus:

   | Feld | Was hinein gehört |
   |---|---|
   | **1. USB-Stick** | dein Stick, erkennbar an Name und Größe (z. B. „SanDisk … (28,7 GB)“). Steckt er erst seit eben, klicke „Aktualisieren“. |
   | „Auch externe USB-Festplatten anzeigen“ | nur anhaken, wenn dein Stick nicht in der Liste steht. Dann **genau** auf Name und Größe achten. |
   | „Ich bestätige: ALLE DATEN … GELÖSCHT“ | anhaken. Ohne diesen Haken baut das Skript nichts. |
   | **Verbindung** | meist nur eine. Mit **Neu** legst du weitere an (z. B. Buchhaltung und Lager); die Felder darunter gelten für die gewählte Verbindung. Bei mehreren zeigt der Thin Client vor jeder Anmeldung eine Auswahlliste, siehe [Handbuch](HANDBUCH.md#mehrere-rdp-verbindungen). |
   | **RDP-Server** / **Name** | Name oder IP des RDP-Servers, optional mit Port (`server:3390`). „Name“ ist nur für die Auswahlliste und darf leer bleiben. |
   | **Windows-Domäne** | z. B. `FIRMA`. Darf leer bleiben, wenn ihr keine Domäne nutzt. |
   | **RDP-Client (Autostart)** | „FreeRDP“ lassen. „Remmina“ ist ein anderes RDP-Programm mit derselben Aufgabe. |
   | **RDP-Anmeldung** | „Benutzername merken“ lassen (empfohlen): Danach gibt man nur noch das Passwort ein. „Benutzername fest vorgeben“: für Geräte, die immer dieselbe Person nutzt. **„Automatisch anmelden“** speichert das Windows-Passwort auf Stick und Gerät, siehe [Sicherheit](SICHERHEIT.md). Details: [Handbuch](HANDBUCH.md#anmeldung-am-firmen-pc). |
   | **RDP-Benutzername / Passwort** | Nur bei „fest“ bzw. „automatisch“. Benutzername z. B. `max`, `FIRMA\max` oder `max@example.com`. |
   | **Zertifikat des RDP-Servers nicht prüfen** | nicht anhaken (empfohlen). Mit Haken fragt der Thin Client nie nach einem geänderten Zertifikat, merkt aber auch nicht, wenn sich ein anderes Gerät als Firmen-PC ausgibt. Nur im geschützten Firmennetz oder über VPN. Lässt sich später umschalten, siehe [Handbuch](HANDBUCH.md#zertifikat-des-rdp-servers). |
   | **Passwort „admin“** | Wartungskonto mit Adminrechten, mindestens 8 Zeichen, zweimal eingeben. **Gut aufbewahren:** Es lässt sich nicht aus dem Stick auslesen, und du brauchst es für Updates, RDP-Änderungen und die Fernwartung. Vergessen: siehe [Handbuch](HANDBUCH.md#admin-passwort-vergessen). |
   | **Passwort „user“** | Konto, das sich automatisch anmeldet, mindestens 8 Zeichen, zweimal eingeben |
   | **Cisco Secure Client VPN installieren** | nur anhaken, wenn der RDP-Server nur über VPN erreichbar ist |
   | VPN-Adresse / Linux-Paket / VPN-Profil | nur mit Haken: Adresse eintippen, Paket und Profil per „Auswählen …“ wählen |
   | **Schutz: bereits installierte … nicht erneut installieren** | angehakt lassen. Dann startet ein schon installierter Thin Client die Installation nicht noch einmal. |
   | **Ist die Platte nicht leer: … Zufallscode eintippen lassen** | angehakt lassen (Standard). Liegt schon etwas auf der Platte (z. B. Windows), löscht der Stick erst, wenn am Gerät ein vierstelliger Code eingetippt wird; sonst schaltet er nach 10 Minuten aus, ohne zu löschen. Leere Platten und „NEU INSTALLIEREN“ im Startmenü laufen ohne Code durch. Nur abwählen, wenn viele Geräte ohne Aufsicht installiert werden. |
   | **Terminal sperren** | angehakt lassen. Dann kann der Kiosk-Benutzer `user` kein Terminal öffnen. |
   | **Updates schon bei der Installation einspielen** | ohne Haken (Standard) geht die Installation ca. 7 Minuten schneller; die Updates kommen danach über die Übersicht (Knopf „Updates“), bei Geräten ohne Nur-Lesen-Modus die Sicherheitsupdates auch von selbst. **Mit Nur-Lesen-Modus** anhaken oder direkt nach der Installation „Updates“ klicken, sonst fehlen Sicherheitsupdates. |
   | **Nur-Lesen-Modus** | nur anhaken, wenn jeder Neustart den Ausgangszustand herstellen soll. **Dann gibt es keine automatischen Updates.** Siehe [Handbuch](HANDBUCH.md#nur-lesen-modus). |
   | **Fernwartung** | angehakt (Standard): Du kannst über die Übersicht (Knopf „Bildschirm“) den Bildschirm des Thin Clients ansehen und bedienen. Siehe [Handbuch](HANDBUCH.md#fernwartung-bildschirm-ansehen). |
   | **Benutzer muss jedes Mal zustimmen** | angehakt lassen (Standard). Ohne Haken kann der Bildschirm ohne Rückfrage angesehen werden; der Benutzer sieht dann nur einen Hinweis. |

6. Klicke **„Stick erstellen“** und bestätige das Löschen. Windows fragt jetzt, ob die App
   Änderungen vornehmen darf: **„Ja“**. Nur das Schreiben auf den Stick läuft mit Adminrechten.
   Beim ersten Mal lädt das Skript Xubuntu (ca. 5 GB) und GRUB für alte
   BIOS-Geräte (ca. 12 MB) herunter und prüft beide Dateien. Am Ende erscheint die **„Zusammenfassung“**.
7. Klicke **„OK“** und **„Schließen“**. Wirf den Stick über **„Hardware sicher entfernen“** aus.

Beschrifte den Stick, z. B. mit **„LÖSCHT PC!“**.

Ohne Fenster, mit Konfigurationsdatei: `-NoGui -ConfigFile <datei.json>`, Beispiel in
[tests/example-config.json](../tests/example-config.json).

## C) Thin Client installieren

1. Stecke **LAN-Kabel** und **Stick** in den Thin Client. Die Installation braucht Internet.
2. Schalte ihn ein und drücke sofort mehrmals die Taste für das **Boot-Menü**:

   | Hersteller | Taste |
   |---|---|
   | Dell | F12 |
   | HP | F9 (bei manchen Modellen erst Esc, dann F9) |
   | Lenovo | F12 |
   | Fujitsu | F12 |
   | IGEL | F12 (Intel-Geräte: F10). Klappt das nicht: Entf drücken und im UEFI „USB Boot“ einschalten. |

3. Wähle den USB-Stick. Steht er zweimal da (einmal mit „UEFI“), nimm den UEFI-Eintrag. Alte Geräte
   ohne UEFI starten den Stick im Legacy-BIOS-Modus.
4. **Ist die Platte leer**, erscheint ein **roter Bildschirm mit 15-Sekunden-Countdown**. Er zeigt das
   Gerät und die Platte, die gelöscht wird. **Wer jetzt nicht ausschaltet (Einschaltknopf lange
   drücken), löscht die Platte.**
   **Liegt schon etwas auf der Platte** (z. B. Windows), erscheint stattdessen **„ACHTUNG – DIESE
   PLATTE IST NICHT LEER“** mit dem Inhalt der Platte und einem vierstelligen Code. Nur wenn dieser
   Rechner gelöscht werden soll: Code mit den Zifferntasten oben eintippen und Enter drücken. Dann
   beginnt die Installation sofort. Bei dreimal falschem Code oder nach 10 Minuten ohne Eingabe
   schaltet sich der Rechner aus, **ohne etwas zu löschen** (vermerkt in `reports\abgebrochen.txt`).

   <img src="bilder/test-loeschen-code.png" width="640" alt="Roter Hinweis: Diese Platte ist nicht leer. Darunter Platte, Größe und Partitionen, ein vierstelliger Code in einem blauen Feld und die Zeile Code mit Eingabemarke.">

5. Warte. Die Installation läuft allein, ca. 15 Minuten, mit Updates ca. 20–40 Minuten. Der
   Bildschirm **„THIN CLIENT WIRD INSTALLIERT“** zeigt Schritt (1 bis 6), Laufzeit und Gerätename.
   Nichts drücken.
6. Am Ende steht 10 Minuten lang der **Report** am Bildschirm, dann **schaltet sich das Gerät aus**.
   Mit einer beliebigen Taste geht es sofort.
7. Ziehe den Stick erst ab, wenn das Gerät **aus** ist. Dann schalte es wieder ein.

Ein roter Bildschirm **„INSTALLATION FEHLGESCHLAGEN“** nennt den Grund und den Ordner mit den Logs
auf dem Stick. Siehe [Fehlerbehebung](FEHLERBEHEBUNG.md).

## D) Fertig

Nach dem Einschalten startet die Anmeldung am Firmen-PC von selbst. Wie es weitergeht (Reports,
SSH-Zugang, Wartung): [Handbuch](HANDBUCH.md).

## Windows blockiert das Skript

Meldung: „Die Datei … Build-ThinClientStick.ps1 kann nicht geladen werden … ist nicht digital
signiert.“ Das Projekt ist (noch) nicht digital signiert. Normalerweise reicht `-ExecutionPolicy Bypass`,
aber eine **Gruppenrichtlinie** hat Vorrang davor. Welche gilt, zeigt:

```powershell
Get-ExecutionPolicy -List
```

Entscheidend sind die Zeilen `MachinePolicy` und `UserPolicy`:

- **`RemoteSigned`:** Gesperrt sind nur Dateien mit dem Vermerk „aus dem Internet“, den die ZIP an
  alle entpackten Dateien weitergibt. Im Projektordner entsperren und erneut starten:
  ```powershell
  Get-ChildItem -Recurse | Unblock-File
  ```
  Oder vor dem Entpacken: Rechtsklick auf die ZIP → **Eigenschaften** → **„Zulassen“** anhaken → OK.
- **`AllSigned`:** Es laufen nur signierte Skripte. Diese Vorgabe kommt von deiner IT; bitte nicht
  umgehen. Entweder gibt die IT das Skript frei (z. B. signiert sie es mit dem Firmenzertifikat),
  oder du baust den Stick an einem Rechner ohne diese Richtlinie. Der fertige Stick funktioniert
  überall.
- **Nichts davon** (`Undefined`): Dann blockiert etwas anderes, z. B. App Control oder AppLocker.
  Auch das ist eine Vorgabe der IT.
