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
- Alles, was auf Linux läuft (`src/**`), muss **LF**-Zeilenenden haben. Das ist in
  `.gitattributes` festgelegt, und das Build-Skript normalisiert zusätzlich.
- Passwörter nie im Klartext auf den Stick, nur SHA-512-crypt.
- Nach jedem Arbeitsschritt `docs/STATUS.md` aktualisieren.
- Commits: Autor ist `thefrozn`. Remote: `github.com/thefrozn/xubuntu-thinclient-builder` (öffentlich).
- `gh` liegt unter `C:\Program Files\GitHub CLI\gh.exe`, falls es nicht im PATH ist.
- Textersetzungen per PowerShell: `„` und `“` gelten dort als Anführungszeichen und `$1` in
  doppelt gequoteten Strings als Variable. Für Doku-Änderungen das Edit-Tool nehmen.
- Benutzer-Doku: `README.md` (kurz), Details in `docs/FEHLERBEHEBUNG.md`, `docs/VM-TEST.md`,
  `docs/SICHERHEIT.md`.
