# Fehlerbehebung

[English](en/TROUBLESHOOTING.md)

## Zuerst: Logs auf dem Stick

Jede Installation, ob erfolgreich oder nicht, legt auf dem Stick (Laufwerk `TCDATA`) einen Ordner an:

- `reports\<gerätename>\`, oder
- `reports\_unbekannt-<Datum-Uhrzeit>\`, wenn der Fehler so früh kam, dass der Gerätename noch nicht
  feststand.

| Datei / Ordner | Inhalt |
|---|---|
| `status.txt` | Ergebnis: `ERFOLGREICH`, `ERFOLGREICH MIT WARNUNGEN`, `INSTALLIERT, ABER DATEIEN AUF DEM STICK UNVOLLSTAENDIG` oder `FEHLGESCHLAGEN` mit Grund. Bei Erfolg folgt die Stick-Prüfung je Datei (`ok`, `FEHLT`, `LEER`, `PRUEFSUMME FALSCH`). |
| `report.txt` | Hardware, Netzwerk, Versionen, Warnungen. Bei einem Fehler ein Kurzreport mit Grund. |
| `install.log` | Gesamt-Log aller Schritte |
| `logs\FEHLER.txt` | **nur bei Fehler:** fehlgeschlagener Schritt, Grund, letzte 200 Logzeilen. **Hier anfangen.** |
| `logs\skripte\` | ausführliche Logs der Installationsskripte (`early`, `late`, `error`, `install-cisco`): jeder Schritt mit Start, Ende und Exit-Code. Die `*.trace.log` enthalten jede ausgeführte Zeile; der Zeitstempel dort zählt Sekunden seit 1970. |
| `logs\installer\` | alle Logs des Ubuntu-Installers (Subiquity, curtin, cloud-init) |
| `logs\system\` | Systemprotokoll (`journal.log`), Kernel (`dmesg.log`), Platten (`lsblk`, `blkid`), Netzwerk (`ip-a`), Hardware (`lspci`, `lsusb`, `cpuinfo`, `free`), Bootmodus (`bootmodus.txt`, bei UEFI auch `efibootmgr.txt`) |
| `logs\PRUEFUNG-GEHEIMNISSE.txt` | Ergebnis der Suche nach Passwort-Hashes und Schlüsseln in den Logs |

Nach einer erfolgreichen Installation kann `logs\` gelöscht werden.

## Häufige Probleme

| Problem | Ursache / Lösung |
|---|---|
| Abbruch „Diese Implementation ist nicht Teil der FIPS-überprüften kryptographischen Algorithmen“ | Auf dem PC ist der FIPS-Modus eingeschaltet (Firmenrichtlinie). Bis v0.3.1 hat das Skript an einer Stelle MD5 benutzt, das im FIPS-Modus verboten ist. Ab v0.3.2 behoben, einfach die neue Version nehmen (Schnellstart-Zeile lädt sie). |
| „… kann nicht geladen werden … ist nicht digital signiert“ | Eine Gruppenrichtlinie legt die Ausführungsrichtlinie fest und hat Vorrang vor `-ExecutionPolicy Bypass`. Lösung je nach Richtlinie: [Windows blockiert das Skript](INSTALLATION.md#windows-blockiert-das-skript). |
| ThinClientManager: „Der Ordner app fehlt neben Start.cmd“ | Die ZIP wurde nicht vollständig entpackt oder `Start.cmd` allein kopiert. Den ganzen Ordner `ThinClientManager` (mit `app`, `tools`, `data`) verwenden. |
| ThinClientManager startet nicht, kein Fenster | Log in `ThinClientManager\data\logs\manager-*.log` lesen. Startet er vom Netzlaufwerk nicht, aber lokal schon, blockiert vermutlich eine Richtlinie Skripte aus dem Netz: Ordner lokal kopieren oder die IT fragen. |
| „Adminrechte wurden nicht erteilt – am Stick wurde nichts geändert.“ | Die Windows-Abfrage wurde mit „Nein“ beantwortet oder konnte nicht erscheinen. Erneut klicken und mit „Ja“ bestätigen. Ohne Adminkonto: die Anmeldedaten eines Administrators eingeben (die IT). |
| „Der Vorgang mit Adminrechten endete ohne Ergebnis.“ | Der Hilfsprozess wurde unterbrochen. Details im Log (`data\logs` bzw. `%LOCALAPPDATA%\xubuntu-thinclient-builder\logs`). Bestätigt ein **anderes** Adminkonto die Abfrage und liegt das Programm auf einem Netzlaufwerk, braucht dieses Konto Lesezugriff auf die Freigabe. |
| ThinClientManager: „… ist gerade nicht erreichbar“ | Das Gerät ist aus, hat eine neue IP oder du bist in einem anderen Netz (z. B. VPN). Der Text nennt den letzten bekannten Stand (Report bzw. letzter Status). Erneut versuchen, wenn das Gerät läuft. |
| ThinClientManager: „Master-Passwort falsch“ | Groß-/Kleinschreibung und Tastaturbelegung prüfen. Das Master-Passwort lässt sich nicht zurückholen; ohne es sind die Schlüssel im Tresor verloren (Geräte dann neu installieren). |
| ThinClientManager: „KeePassXC konnte nicht geladen werden“ | Der PC kommt nicht an github.com oder die Prüfsumme passt nicht (dann wird nichts entpackt). Netz bzw. Proxy prüfen und erneut versuchen. Ohne Internet: `tools\keepassxc-2.8.0\` von einem anderen ThinClientManager gleicher Version kopieren. |
| Vom Stick übernehmen: „Pruefung fehlgeschlagen … Nichts geloescht“ | Der Schlüssel ließ sich nicht fehlerfrei in den Tresor schreiben (z. B. Datei gesperrt, voll). Auf dem Stick ist nichts gelöscht. Ursache im Log `data\logs\manager-*.log` ansehen und erneut übernehmen. |
| Vom Stick übernehmen: „… mit anderer MAC-Adresse“ | Zwei verschiedene Geräte haben denselben Namen (z. B. von zwei Sticks). Nichts übernommen. Report-Ordner prüfen; im Zweifel das alte Gerät aus `data\clients\` entfernen und erneut übernehmen. |
| Synchronisieren: „Zentraler Ordner nicht erreichbar“ | Netzlaufwerk nicht verbunden, kein VPN oder Pfad falsch (Einstellungen). Es wurde nichts geändert; du arbeitest lokal weiter und gleichst später ab. |
| Synchronisieren: „Der zentrale Ordner ist gerade gesperrt: …“ | Ein Kollege gleicht gerade ab (Name und Uhrzeit stehen in der Meldung). Kurz warten und erneut versuchen. Eine Sperre, die älter als 10 Minuten ist (Absturz, Netz weg), entfernt der ThinClientManager selbst. |
| Synchronisieren: „Konflikte: …“ | Dieselbe Datei wurde bei dir und im zentralen Ordner geändert. Nichts überschrieben. Reiter **Backup**: Konflikt wählen, **Beide Dateien zeigen**, dann **Lokale Version behalten** oder **Zentrale Version übernehmen**, danach erneut abgleichen. |
| Synchronisieren: „Tresor: NICHT abgeglichen: Tresor gesperrt“ | Der Tresor war beim Abgleich gesperrt. Einstellungen → **Entsperren**, dann erneut synchronisieren. |
| Synchronisieren fragt nach dem neuen (oder alten) Master-Passwort | Jemand hat das Master-Passwort geändert (bzw. du selbst, dann wird das alte des zentralen Tresors gebraucht). Nach der Eingabe gilt überall das neue. |
| Daten wiederherstellen: „Keine Sicherung des ThinClientManager“ | Die Datei ist eine Stick-Sicherung. Diese im Reiter **Sticks** (bzw. Backup → **Sicherung auf Stick zurückspielen**) verwenden. |
| Vom Stick übernehmen: „… aelter als der im Inventar“ | Das Gerät wurde seitdem neu installiert. Der alte Schlüssel gilt nicht mehr; den Report-Ordner auf dem Stick löschen. |
| Status abfragen: „Der Host-Schluessel stimmt nicht“ | Unter der Adresse antwortet ein anderes Gerät, oder das Gerät wurde neu installiert und der neue Report ist noch nicht übernommen. Neuen Report vom Stick übernehmen. |
| Status abfragen: „Anmeldung abgelehnt“ | Der Schlüssel im Tresor passt nicht mehr (Gerät neu installiert). Neuen Report übernehmen. |
| ThinClientManager: „Selbstaktualisierung nur im portablen Ordner“ | Er läuft aus dem Git-Ordner (Entwicklung). Die Release-ZIP verwenden. |
| ThinClientManager: Aktualisieren meldet „Umbenennen fehlgeschlagen“ | Eine Datei in `app\` ist geöffnet (z. B. im Editor) oder ein zweiter ThinClientManager läuft aus demselben Ordner. Alles schließen und erneut versuchen; die alte Fassung bleibt bis dahin aktiv. |
| Stick erscheint nicht in der Liste | Es werden nur USB-Wechseldatenträger angezeigt. Manche Sticks melden sich als Festplatte: dann „Auch externe USB-Festplatten anzeigen“ anhaken und **genau** prüfen. |
| „Stick zu klein: mindestens … GB noetig.“ | Größeren Stick nehmen (mindestens 8 GB). |
| Download bricht ab | Einfach erneut starten. Der Download wird fortgesetzt (`.part`-Datei im Cache: beim ThinClientManager `ThinClientManager\tools`, sonst `%LOCALAPPDATA%\xubuntu-thinclient-builder\cache`). |
| „SHA256 stimmt nicht“ | Die Datei war beschädigt und wurde gelöscht. Erneut starten. |
| Thin Client startet nicht vom Stick | Im UEFI/BIOS „USB Boot“ einschalten. Der Stick startet per UEFI (mit oder ohne Secure Boot) und per Legacy-BIOS. Secure Boot darf an bleiben, muss aber die „Microsoft UEFI CA“ (Drittanbieter) erlauben. Bei Lenovo/HP heißt das oft „Allow 3rd party UEFI CA“. |
| Stick wird im BIOS (Legacy) nicht angezeigt | Im BIOS „USB Boot“/„USB Legacy Support“ einschalten; manche Geräte zeigen USB-Sticks als „USB-HDD“ oder unter „Hard Disk“ → Reihenfolge der Festplatten. Bei UEFI-Firmware mit CSM: entweder CSM einschalten (dann erscheint der Stick ohne „UEFI“-Zusatz) oder einfach den UEFI-Eintrag nehmen. Hilft nichts: Stick neu bauen und im Build-Log nach „Legacy-BIOS: MBR-Startcode und core.img … ok“ suchen (`TCDATA\autoinstall\build.log`). |
| Legacy-BIOS: Schwarzer Bildschirm mit `grub rescue>` oder `error: file not found` | GRUB findet seine Dateien nicht (Stick beschädigt oder unvollständig kopiert). Stick neu bauen. Die Dateien liegen auf der versteckten Partition `TCBOOT` unter `tcbios\grub\`. |
| Installiert, aber startet nur im anderen Modus | Der Thin Client wird im Modus installiert, in dem er vom Stick gestartet ist (Report-Zeile „Bootmodus“). Wurde z. B. per Legacy-BIOS installiert, muss die Firmware auch danach im BIOS-/CSM-Modus starten. Sonst im gewünschten Modus erneut vom Stick starten und neu installieren. |
| Legacy-BIOS: „bereits installiert“ wird nicht erkannt | Der Schutz sucht die Markerdatei auf allen Platten, die das BIOS anbietet. NVMe- oder eMMC-Platten ohne BIOS-Unterstützung sieht GRUB im Legacy-Modus nicht. Solche Geräte per UEFI installieren. |
| Roter Bildschirm „INSTALLATION FEHLGESCHLAGEN“ | Der **Grund** steht am Bildschirm, in `status.txt`, `report.txt` und `logs\FEHLER.txt`. Häufig fehlt das Netzwerk (Kabel/DHCP) oder es gibt keine interne Platte ≥ 16 GB. Abgebrochen wird außerdem, wenn die SSH-Konfiguration ungültig ist (`sshd -t`), `authorized_keys`/`.ssh` von `admin` falsche Rechte haben oder `admin` nicht korrekt angelegt ist (sudo, Passwort-Hash, Hilfsbenutzer `tcsetup` noch vorhanden). |
| „Stick (TCDATA) nicht beschreibbar - Logs konnten NICHT gesichert werden.“ | Der Stick wurde während der Installation abgezogen oder ist defekt. Stick neu bauen. |
| „Thin Client ist bereits installiert …“ | Das ist der Schutz gegen Endlos-Neuinstallation. Für eine Neuinstallation im Menü „NEU INSTALLIEREN“ wählen. |
| „ACHTUNG – DIESE PLATTE IST NICHT LEER“ mit Code | Ab v0.4.5: Auf der Platte liegt schon etwas (z. B. Windows). Soll der Rechner gelöscht werden, den angezeigten Code mit den **Zifferntasten oben** eintippen (der Ziffernblock geht nur mit eingeschaltetem Num-Lock) und Enter drücken. Sonst nichts tun: Nach 10 Minuten schaltet er sich aus, ohne zu löschen. |
| „ABGEBROCHEN – ES WURDE NICHTS GELÖSCHT“ | Code dreimal falsch oder 10 Minuten keine Eingabe. Die Platte ist unverändert, vermerkt in `reports\abgebrochen.txt` auf dem Stick (Zeit in UTC). Stick abziehen; zum Installieren neu starten und den neuen Code eingeben. |
| `admin`-Passwort vergessen (sudo fragt bei Updates, RDP oder Bildschirm) | Lässt sich nicht aus dem Stick zurückholen. Neues Passwort über „Stick verwalten“ setzen und das Gerät neu installieren, siehe [Handbuch](HANDBUCH.md#admin-passwort-vergessen). |
| „Automatische Anmeldung fehlgeschlagen (Code …)“ | Meist wurde das Windows-Passwort geändert oder das Konto ist gesperrt. Das Gerät versucht es bis zum nächsten Neustart nicht wieder und zeigt das Anmeldefenster. Dauerhaft lösen: per SSH als `admin` das neue Passwort hinterlegen (es wird nicht angezeigt und landet nicht im Verlauf): `read -rsp 'Neues Windows-Passwort: ' p; printf '%s' "$p" \| base64 \| sudo tee /etc/thinclient/rdp-autologin >/dev/null; unset p`, danach neu starten. Für neue Geräte den Stick mit dem neuen Passwort bauen. |
| Falscher Benutzer steht im Titel („Anmelden als …“) | **„Anderer Benutzer“** klicken und Benutzername und Passwort eingeben. Nach der erfolgreichen Anmeldung merkt sich das Gerät den neuen Namen. |
| „Der Firmen-PC (…) ist nicht erreichbar.“ | LAN-Kabel prüfen. Ist der RDP-Server nur per VPN erreichbar, den Stick mit Cisco neu bauen. Es wird automatisch erneut versucht. |
| „Das Sicherheitszertifikat des Firmen-PCs hat sich geändert.“ | Windows hat sein RDP-Zertifikat erneuert (normal, kommt von Zeit zu Zeit vor) oder ein anderes Gerät gibt sich als Firmen-PC aus. Im Zweifel bei der IT nachfragen, dann „Neues Zertifikat annehmen“. Mit „Abbrechen“ gibt es keine Verbindung. Kommt die Frage im geschützten Netz ständig, lässt sich die Prüfung abschalten (unsicher): `sudo thinclient-rdpcert ignore`, siehe [Handbuch](HANDBUCH.md#zertifikat-des-rdp-servers). |
| „Verbindung fehlgeschlagen (Code …). Benutzername/Passwort prüfen.“ | Die Verbindung brach in den ersten 20 s ab, meist wegen falschem Benutzername oder Passwort (Windows-Server mit NLA prüfen das vor der Sitzung). Die Anmeldung erscheint danach von selbst wieder. Sonst als `admin` das Log lesen: `sudo less /home/user/.cache/thinclient-kiosk.log`. |
| „ACHTUNG: … Report evtl. unvollständig, Stick prüfen“ | Stick an Windows anstecken und `reports\<gerätename>\status.txt` lesen. Fehlt der private Schlüssel oder ist er beschädigt, ist SSH-Zugang nur nach Neuinstallation möglich. Wurde nur „lazy“ (notfalls) ausgehängt, den Stick unter Windows prüfen lassen (Eigenschaften → Tools → Prüfen). |
| Gerät bleibt nach der Installation an | Der Report steht 10 Minuten am Bildschirm, danach schaltet das Gerät aus. Mit einem Tastendruck geht es sofort. |
| Cisco-Fenster erscheint nicht | `report.txt` → Zeile „Cisco VPN“ prüfen. „nicht gewählt“: Der Stick wurde ohne Cisco gebaut. „Fehler (Installation fehlgeschlagen …)“: Der Dienst `thinclient-cisco-retry` wiederholt die Installation beim nächsten Start; Log auf dem Stick: `logs\skripte\install-cisco.log`, auf dem Gerät: `journalctl -u thinclient-cisco-retry`. „Fehler (… fehlt auf dem Stick)“: Stick neu bauen. |
| VPN verbindet nicht automatisch | Einmal im Cisco-Fenster auf „Connect“ klicken. Ob `AutoConnectOnStart` unter Linux greift, hängt vom VPN-Profil ab (siehe [RECHERCHE.md](RECHERCHE.md)). |
| „Der Firmen-PC (…) ist nicht erreichbar.“ (ohne Cisco) | Netzwerkkabel und DHCP prüfen. Ist der RDP-Server aus dem LAN direkt erreichbar (Port 3389 bzw. der Port aus `server:port`)? Falls er nur per VPN erreichbar ist, den Stick mit Cisco bauen. Es wird automatisch erneut versucht. |
| Monitore in falscher Reihenfolge | Die Reihenfolge folgt den Anschlüssen (z. B. DP-1 links, DP-2 rechts). Kabel tauschen. |
| SSH: „Permission denied“ | Läuft `connect.cmd` vom Stick des richtigen Geräts? IP geändert (DHCP)? Dann `TC_IP` oben in `connect.cmd` anpassen. |
| `connect.cmd`: „OpenSSH-Client fehlt“ | PowerShell als Administrator: `Add-WindowsCapability -Online -Name OpenSSH.Client~~~~0.0.1.0` |
| `connect.cmd`: „Temporaerer Schluessel konnte nicht geloescht werden“ | Den genannten Ordner `%TEMP%\tc-ssh-…` von Hand löschen. Der nächste Start von `connect.cmd` versucht es ebenfalls. |
| Log des Kiosks | Auf dem Thin Client: `/home/user/.cache/thinclient-kiosk.log` |
| Strg+Alt+T meldet „Fehler beim Starten“ | Die Terminal-Sperre ist an (gewollt). Als `admin` freigeben: `sudo thinclient-terminal unlock`. |
| Änderungen sind nach dem Neustart weg | Der Nur-Lesen-Modus ist an. `thinclient-readonly status` zeigt es. Für Änderungen: `sudo thinclient-readonly off`, neu starten. |
| Report: „NUR-LESEN-MODUS NICHT EINGESCHALTET“ | Das Gerät läuft normal beschreibbar. Grund in `logs\skripte\late.log`. Nach der Korrektur auf dem Gerät `sudo thinclient-readonly on` ausführen. |
| Report: „Tailscale: WARTET AUF FREIGABE“ | Gewollt bei Geräte-Freigabe. In der Tailscale-Konsole unter **Machines** das Gerät mit Name und `nodekey` aus dem Report vergleichen, dann **Approve**. |
| Report: „Tailscale: … Anmeldung beim ersten Start“ | Bei der Installation kam der Thin Client nicht ins Tailnet (Internet, Key abgelaufen?). Er versucht es bei jedem Start erneut. Am Gerät: `sudo thinclient-tailscale status`, Log: `journalctl -u thinclient-tailscale-join`. Key abgelaufen: neuen Key in eine Datei legen, `sudo thinclient-tailscale join <datei>`. |
| Report: „TAILSCALE GEWAEHLT, ABER …“ / „FEHLER bei der Installation“ | Paketquelle oder Signaturschlüssel nicht erreichbar oder Prüfsumme falsch. Gerät läuft ohne Fernzugang. Grund in `logs\skripte\late.log` und `tailscale-install.log`. |
| Thin Client im Tailnet, aber SSH geht nicht | Tailnet-Regeln prüfen (`tcp:22` von deinem Konto zu `tag:thinclient`), Gerät freigegeben? Hat das Admin-Notebook Tailscale an? Am Gerät: `sudo thinclient-tailscale status`, `sudo nft list table inet thinclient_tailscale`. |
| ThinClientManager, Tailnet: „Zugang abgelehnt (401)“ | Client-ID oder Secret falsch bzw. OAuth-Client gelöscht (Headscale: API-Key abgelaufen). Unter **Einstellungen → Tailnet** neu eintragen, **Speichern**, **Testen**. |
| ThinClientManager, Tailnet: „Keine Berechtigung (403)“ | Dem OAuth-Client fehlt das Recht **Devices: Core** mit Schreiben, oder er hat nicht die Tags der Thin Clients. In der Konsole einen neuen OAuth-Client mit diesem Recht und den Tags anlegen. |
| ThinClientManager, Tailnet: „Der OAuth-Client hat mehr Rechte als nötig“ | Der Client hat mehr als **Devices: Core**, zum Beispiel `all`. Es geht trotzdem, aber wer das Secret hat, kann auch Regeln, Schlüssel und Benutzer ändern. In der Konsole einen neuen OAuth-Client nur mit **Devices: Core** (Schreiben) und den Tags anlegen, unter **Einstellungen → Tailnet** eintragen, den alten Client löschen. |
| ThinClientManager, Tailnet: „darf Geräte nur lesen“ | Der Client hat nur **Devices: Core** mit Lesen. Freigeben und Entfernen schlagen fehl. Neuen Client mit Schreiben anlegen. |
| ThinClientManager, Tailnet: „nicht im Tailnet gefunden“ | Gerät nie angemeldet, schon entfernt oder neu installiert (neuer Geräteschlüssel; Report neu übernehmen). Unter **Tags** in den Einstellungen dieselben Tags wie beim Stick-Bau eintragen. |
| ThinClientManager, Tailnet: „trägt keinen der Tags“ | Schutz: Geräte ohne einen der eingestellten Tags werden weder freigegeben noch entfernt. Tags in den Einstellungen prüfen; persönliche Geräte in der Konsole selbst verwalten. |

## Betrieb im Detail

- Der Thin Client meldet `user` automatisch an.
- **Mit Cisco:** Das Cisco-Fenster öffnet sich (Passwort/2FA). Sobald das VPN steht, startet der
  RDP-Client.
- **Ohne Cisco:** Ein Hinweisfenster zeigt „Warte auf Netzwerk …“ bzw. „Warte auf Firmen-PC …“,
  bis der RDP-Server antwortet. Nach 3 Minuten ohne Antwort kommt eine Meldung, danach ein neuer
  Versuch.
- Der RDP-Client läuft im Vollbild über alle Monitore. Bei FreeRDP fragt ein Fenster nach
  Benutzername und Passwort, Remmina fragt selbst.
- Nach dem Abmelden oder Abbrechen startet die Anmeldung von vorn. Das Symbol „Firmen-PC“ auf dem
  Desktop startet die Verbindung von Hand.
- Sicherheitsupdates werden automatisch installiert (`unattended-upgrades`).

## Aufbau des Sticks

Partitionstabelle: MBR (damit auch Legacy-BIOS startet). Der GRUB-Startcode für den BIOS-Start liegt
im MBR und im freien Bereich zwischen MBR und erster Partition (bis 1 MiB).

| Partition | Inhalt |
|---|---|
| `TCBOOT` (FAT32, aktiv, Typ EFI) | Xubuntu-ISO-Inhalt, angepasste `boot/grub/grub.cfg` (gilt für UEFI und BIOS), `autoinstall.yaml`, `tcbios\` (GRUB für Legacy-BIOS). Unter Windows ausgeblendet. |
| `TCDATA` (FAT32) | `autoinstall\` (Konfiguration), `payload\` (Skripte, ggf. Cisco), `reports\` (Ergebnisse). Unter Windows sichtbar. |
