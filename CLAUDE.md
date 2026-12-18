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
  Gleiche Regeln für den **Tailscale-Auth-Key** (Fernzugang ab v0.8.0, nur wenn gewählt; Auftraggeber 2026-12-18
  nach Hinweis auf das Risiko): Klartext in `autoinstall\tailscale-authkey`, auf dem Gerät nur bis zur Anmeldung
  (`/etc/thinclient/tailscale-authkey`, 0600 root), an `tailscale up` nur als `--auth-key=file:`.
- Nach jedem Arbeitsschritt `docs/STATUS.md` aktualisieren.
- Commits: Autor ist `thefrozn`. Remote: `github.com/thefrozn/xubuntu-thinclient-builder` (öffentlich).
- `gh` liegt unter `C:\Program Files\GitHub CLI\gh.exe`, falls es nicht im PATH ist.
- Textersetzungen per PowerShell: `„` und `“` gelten dort als Anführungszeichen und `$1` in
  doppelt gequoteten Strings als Variable. Für Doku-Änderungen das Edit-Tool nehmen.
- Benutzer-Doku: `README.md` ist das Schaufenster (Regeln in `docs/GITHUB-RULES.md`), die Doku-Startseite ist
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
- **README, Doku, Bilder, Vorlagen, Repo-Kopf:** Regeln in `docs/GITHUB-RULES.md` (EN: `docs/en/GITHUB-RULES.md`),
  Abschnitt B mit den Entscheidungen des Auftraggebers. Hauptsprache Deutsch (`README.md`, `docs/*.md`),
  Englisch in `README.en.md` und `docs/en/`; Doku-Änderungen immer in beiden Sprachen. `tests/Test-Readme.ps1` prüft das README.
