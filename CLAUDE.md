# CLAUDE.md – Hinweise für KI-Assistenten

Projekt: **xubuntu-thinclient-builder**. Ein PowerShell-Skript erstellt einen USB-Stick, der
Thin Clients vollautomatisch mit Xubuntu LTS installiert (Kiosk: optional Cisco VPN → RDP;
am Ende der Installation schaltet sich das Gerät aus).

**Bevor du weiterarbeitest, lies `docs/STATUS.md`.** Dort stehen Fortschritt, nächster Schritt und
Umgebungsdetails.

- Auftrag (Original): `docs/ANFORDERUNGEN.md`
- Geprüfte Fakten und offene Punkte: `docs/RECHERCHE.md`. Keine Annahmen treffen: Was dort als
  „offen“ markiert ist, gilt als unbewiesen.
- Design-Entscheidungen: `docs/ARCHITEKTUR.md`

## Regeln
- Sprache gegenüber dem Auftraggeber: Deutsch.
- `Build-ThinClientStick.ps1` muss mit **Windows PowerShell 5.1** laufen (kein `??`, kein `?.`,
  kein Ternary) und als **UTF-8 mit BOM** gespeichert sein, sonst sind die Umlaute kaputt.
  **Ausnahme:** `schnellstart.ps1` ist reines ASCII **ohne BOM**. Sie läuft per `irm | iex`; ein BOM
  käme als U+FEFF an, und die erste Kommentarzeile wäre kein Kommentar mehr (Test-StartCmd prüft das).
- Alles, was auf Linux läuft (`src/**`), muss **LF**-Zeilenenden haben. Das ist in
  `.gitattributes` festgelegt, und das Build-Skript normalisiert zusätzlich.
- Passwörter nie im Klartext auf den Stick, nur SHA-512-crypt. **Einzige Ausnahme:** die
  automatische RDP-Anmeldung (Auftraggeber 2026-12-10: „mach option 1,2 und 3 wählbar“, nach
  Hinweis auf das Risiko). Nur wenn ausdrücklich gewählt; Windows-Passwort Base64 in
  `autoinstall\rdp-autologin` bzw. `/etc/thinclient/rdp-autologin` (0640 root:user), nie in
  `thinclient.conf` und nie in einer Shell-Variable der Installationsskripte (Bash-Trace).
- Nach jedem Arbeitsschritt `docs/STATUS.md` aktualisieren.
- Commits: Autor ist `thefrozn`. Remote: `github.com/thefrozn/xubuntu-thinclient-builder` (öffentlich).
- `gh` liegt unter `C:\Program Files\GitHub CLI\gh.exe`, falls es nicht im PATH ist.
- Textersetzungen per PowerShell: `„` und `“` gelten dort als Anführungszeichen und `$1` in
  doppelt gequoteten Strings als Variable. Für Doku-Änderungen das Edit-Tool nehmen.
- Benutzer-Doku: `README.md` ist das Schaufenster (Regeln unten), die Doku-Startseite ist
  `docs/README.md` mit vier Gruppen: Loslegen, Aufgaben lösen, Nachschlagen, Verstehen.
  Neue Begriffe zuerst in `docs/GLOSSAR.md`. Neue Seiten wie die bestehenden benennen (GROSS.md).

## GitHub-Regeln (Auftraggeber 2026-12-10)
- **Nichts Privates auf GitHub**, auch nicht in Commit-Nachrichten, Issues und Release-Texten:
  keine Passwörter, Schlüssel, E-Mail-Adressen, internen IPs, Hostnamen, lokalen Pfade oder Namen
  der Testumgebung. Beispiele nur mit Platzhaltern (`192.0.2.x`, `firma.local`, `example.com`).
  `tests/Test-PrivateData.ps1` prüft gegen die lokale Liste `.git/info/verbotene-woerter.txt`; die
  Git-Hooks `pre-commit`/`commit-msg` (lokal in `.git/hooks`) rufen es auf. Vor Releases zusätzlich
  `-History -Online`. Commit-E-Mail: die GitHub-noreply-Adresse (lokal in `.git/config`).
- Lizenz ab v0.3.6: PolyForm Internal Use 1.0.0 + Privat-Erlaubnis (`LICENSE`, `LICENSING.md`; bis v0.3.5
  ELv2, alte Releases nie ändern). „Source Available“ schreiben, nie „Open Source“. Fremde Dateien und
  Bildrechte nur mit Quelle und Lizenz in `THIRD_PARTY_NOTICES.md`. Änderungen je Version in `CHANGELOG.md`.
- **README** (geprüft von `tests/Test-Readme.ps1`): Titel → Nutzensatz ≤ 15 Wörter (= GitHub-About;
  Ausnahme vom „ohne Technikbegriffe“: „RDP“ muss drinstehen, Auftraggeber 2026-12-10: „es muss auf
  die erste github page mit drauf das es um rdp anmeldungen geht die automatisierbar sind“)
  → ≤ 3 Badges (Release, Tests, Lizenz) → genau 4 Links → eine Zeile „Neu in vX.Y: …“ mit
  Changelog-Link (bei jedem Release ersetzen) → Ausprobieren (genau ein Befehl + „Weitere Wege“)
  → Was es kann (≤ 8 Zeilen, Nutzen zuerst, Liste wird nie länger) → Mehr erfahren → Mitmachen,
  Unterstützen, Lizenz. ≤ 800 Wörter, ≤ 10 Überschriften, 2 Ebenen, keine Tabellen, kein Werbeton.
  Keine Rechtstexte, Testberichte, Messwerte oder Versionsgeschichte im README.
- **Hauptbild** (Auftraggeber 2026-12-10): unter der Linkzeile ein `<picture>` mit Animation
  `docs/bilder/anmeldung.gif` (FreeRDP mit automatischer Anmeldung bis Windows-Desktop; Auftraggeber
  2026-12-10: „mach das gif … neu mit auto rdp login“) und Standbild für reduzierte
  Bewegung; 16:9, ≤ 10 s, < 5 MB, Alternativtext. Nur Platzhalter im Bild (`firmen-pc.local`,
  „Max Muster“). Neu aufnehmen, wenn sich der Dialog sichtbar ändert.
- **Tests-Seite** `docs/TESTS.md`: nach jedem Testlauf ergänzen (Konstellation in Stichpunkten, je
  Konstellation ein Screenshot in `docs/bilder/`, 16:9, ohne private Daten), Release-Text mitziehen.
- Zurückgestellt, bis es sie gibt: Logo (hell/dunkel) ganz oben, Live-Demo-Link, zweite Sprache
  (dann alle Fassungen gleich).
- **Galerie** (seit 2026-12-10): zwischen „Was es kann“ und „Mehr erfahren“, ≤ 4 Bilder, 16:9, nur
  Platzhalter; jetzt `anmeldung-remmina.gif` (Remmina, Benutzer fest) und `installation.gif` (Ablauf
  in ~1 Minute, Auftraggeber 2026-12-11; auch in INSTALLATION.md: Fenster mit Platzhaltern gerendert,
  Thin-Client-Bilder aus Testläufen mit abgedeckten Geräte-/Netzwerkdaten, Schema, Anmeldung). Windows-Testziel vor Aufnahmen:
  einfarbiger Hintergrund, kein Wetter-Widget (zeigt echtes Ortswetter), kein Startmenü der Erstanmeldung.
