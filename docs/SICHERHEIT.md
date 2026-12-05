# Sicherheitshinweise

| Risiko | Was das bedeutet | Was du tun solltest |
|---|---|---|
| **Der Stick löscht jeden Rechner**, von dem er bootet | Nach 15 Sekunden Warnung (ohne Eingabe) wird die größte interne Platte **vollständig gelöscht**. Das passiert auch an einem fremden PC, an dem versehentlich vom Stick gestartet wird. | Stick deutlich beschriften („LÖSCHT PC!“), wegschließen, nicht verleihen. Abbrechen geht nur durch **Ausschalten** während des Countdowns. |
| **Private SSH-Schlüssel auf dem Stick** | Unter `reports\<gerätename>\admin_ed25519` liegt pro Gerät der Schlüssel für `admin` (mit Adminrechten). Wer den Stick hat, kommt als Admin auf alle installierten Thin Clients (im selben Netz). | Schlüssel nach der Installation an einen sicheren Ort verschieben (z. B. Passwort-Tresor) und vom Stick löschen. FAT32 kennt keine Dateirechte. |
| Passwort-Hashes auf dem Stick | `admin` und `user` liegen nur als SHA-512-crypt-Hash vor (100 000 Runden). Ein Hash lässt sich aber offline angreifen. | Lange Passwörter verwenden (≥ 12 Zeichen). |
| Diagnose-Logs (`logs\`) | Vor dem Speichern werden Passwort-Hashes, private Schlüssel und Passwort-/Token-Felder herausgefiltert. Danach prüft eine Suche (grep) alle Dateien noch einmal; eine Datei mit Treffer wird gelöscht. Das Ergebnis steht in `logs\PRUEFUNG-GEHEIMNISSE.txt`. Die Logs enthalten aber Hardware- und Netzwerkdaten (IP, MAC, Seriennummern). | Nach erfolgreicher Installation `logs\` löschen. |
| `connect.cmd` | Kopiert den Schlüssel in einen Ordner `%TEMP%\tc-ssh-<Zufallszahl>`, nur für dich lesbar, und löscht ihn nach dem Ende von SSH immer, auch bei Fehlern. Wird das Fenster hart geschlossen, räumt der nächste Start die Reste weg. | — |
| Endlos-Neuinstallation | Bleibt der Stick nach der Installation stecken und steht USB in der Bootreihenfolge vorn, würde er wieder installieren. | Ist in der GUI standardmäßig abgesichert: Ein bereits installierter Thin Client startet von der internen Platte. Eine Neuinstallation muss man im Menü ausdrücklich wählen. |
| RDP-Zertifikat | FreeRDP nutzt `/cert:tofu`: Das erste Server-Zertifikat wird gemerkt, Änderungen werden abgelehnt. | Bei einem neuen Server-Zertifikat `~/.config/freerdp/server/*` des Benutzers `user` löschen. |

Weitere Sicherheitsentscheidungen (SSH nur mit Schlüssel, kein Root-Login, automatische
Sicherheitsupdates, Prüfungen mit Abbruch): [ARCHITEKTUR.md](ARCHITEKTUR.md).
