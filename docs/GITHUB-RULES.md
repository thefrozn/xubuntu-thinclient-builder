# Regeln für den GitHub-Auftritt

[English](en/GITHUB-RULES.md)

Diese Regeln gelten für README, Doku, Anleitungen, Bilder, Vorlagen und den Repo-Kopf. Für Code gelten sie
nur künftig (Regel 14). Abschnitt A enthält die Regeln, Abschnitt B die Anpassungen für dieses Projekt.
Wo sich beide widersprechen, gilt Abschnitt B.

## A. Regeln

### 0. Grundsatz

- Das README ist das Schaufenster, nicht das Handbuch: ein Versprechen, ein Bild, sofort ausprobieren, eine
  kurze Liste, alles andere in der Doku.
- Vorbild: erfolgreiche Self-Hosting-Projekte (Uptime Kuma, Immich, Homepage).
- Kurze Sätze, kein Werbeton, keine Superlative.
- In 10 Sekunden klar: Was ist das, was bringt es mir, wie probiere ich es aus.

### 1. Repo-Kopf

- Beschreibung = exakt der Nutzen-Satz aus dem README.
- Website = Live-Demo oder Doku-Seite.
- Topics 5–10, nur echte Suchbegriffe, keine Versionsnummern.
- Social Preview 1280 x 640 px, ohne Versionsbezug: Logo und Nutzen-Satz links, echtes Produkt rechts. Keine
  fremden Logos, kein „open source“, wenn die Lizenz nicht OSI ist.
- Discussions für Fragen, Issues für Fehler, Wiki aus.

### 2. README – feste Reihenfolge

1. Logo (hell/dunkel per `<picture>`).
2. Ein Satz, höchstens 15 Wörter, Nutzen für den Leser, kein Fachbegriff.
3. Höchstens drei Badges: Release, Tests, Lizenz.
4. Genau vier Links: Demo (falls vorhanden) · Installation · Doku · zweite Sprache.
5. Hauptbild, darunter eine Zeile „Neu in vX.Y: <ein Satz>“ mit Link zum CHANGELOG; wird pro Release ersetzt,
   nie verlängert.
6. „Ausprobieren“: genau ein Installationsbefehl, darunter eine Zeile „Weitere Wege: siehe Installation“.
7. „Was es kann“: höchstens 8 Punkte, je eine Zeile, Nutzen zuerst.
8. Galerie: höchstens 4 Bilder, 2x2, gleiches Format.
9. „Mehr erfahren“: Links in die Doku, gruppiert wie Regel 5.
10. Mitmachen, Support, Lizenz: je eine Zeile mit Link.

Grenzen: höchstens 800 Wörter je Sprache (ohne Code und Alt-Texte), höchstens 10 Überschriften, 2 Ebenen.
Keine Tabellen außer Galerie, keine Rechtstexte, Testberichte, Messwerte. Neue Funktionen nur, wenn ein
Erstbesucher das Projekt ohne sie anders beurteilen würde; dann ersetzen sie einen Punkt.

### 3. Bilder

- 16:9, gleiche Farbwelt, Alt-Text in jeder Sprache.
- Höchstens ein Admin-/Einstellungsbild in der Galerie.
- Loops höchstens 10 s und unter 5 MB, animiert als WebP in `<picture>`, bei `prefers-reduced-motion` Standbild.
- Nur echtes Produkt, keine erfundenen Funktionen, keine Platzhalter, keine Fehlermeldungen, keine leeren
  Elemente. Gepflegte, realistische Beispieldaten, einmal fest im Repo.

### 4. Hauptbild pro Release

- Jedes Release ein neues Hauptbild; README-Struktur bleibt gleich. Bringt das Release etwas Sichtbares, zeigt
  das Bild genau das.
- Bei Produkten mit Bildschirm: Screenshot perspektivisch in ein echtes Raumfoto, Räume reihum, Jahreszeit nach
  Release-Datum über Licht und Raum, keine Feiertagsmotive. Produkt ≥ 40 % der Bildbreite, Foto höchstens 1,25x
  vergrößert, kleinste Schrift ≥ 1,5 % der Bildhöhe.
- Fotos nur echt und frei lizenziert (CC0, Unsplash, Pexels), Quelle und Lizenz in einer LIZENZEN.md, keine
  KI-Fotos, keine Personen, keine Marken.
- Automatische Prüfung (Helligkeit, Lesbarkeit, Verzerrung < 2 %, 16:9, 1600 px, JPG < 400 KB, WebP ≤ 3 MB,
  Loop nahtlos), Werte in `<version>-pruefung.json`. Werkzeug nicht im Produkt.
- Drei Varianten, beste nehmen; erstes Mal und nach Regeländerung Freigabe. Nur die letzten vier Hauptbilder
  bleiben im Repo.

### 5. Doku (Diátaxis)

`docs/README.md` mit genau vier Gruppen: Loslegen (Installation, erster Start, Tour) · Aufgaben lösen
(Handbuch/FAQ, Anleitungen) · Nachschlagen (API, Formate, Glossar, Hardware, alle Funktionen, CHANGELOG) ·
Verstehen (wie es funktioniert, Regeln, Tests, Sicherheit, Rechtliches). Neue Begriffe zuerst ins Glossar.

### 6. Sprache

Englisch und Deutsch mit gleichem Inhalt, gleicher Reihenfolge, gleichen Bildern. CHANGELOG englisch, optional
eine deutsche Zeile je Punkt. Begriffe aus dem Glossar.

### 7. Wurzeldateien

README.md, README.de.md, CHANGELOG.md, LICENSE, LICENSING.md, THIRD_PARTY_NOTICES.md, SECURITY.md,
CONTRIBUTING.md, CLA.md (nur bei Bedarf, etablierte Vorlage), VERSION, `.github/`. Sonst nichts Loses.

### 8. CHANGELOG

Neueste oben, `## vX.Y.Z (JJJJ-MM-TT)`. Je Punkt fett, was sich ändert, dann Nutzen und ehrlicher Stand
(„ungetestet“ wird gesagt). Sicherheitsrelease: erste Zeile „Security release – please update.“ plus Link zur
Advisory, ohne Angriffswege.

### 9. Releases

SemVer. Reine Doku-Änderungen ohne Version. Release-Skript prüft, taggt, baut, signiert, lädt hoch, prüft gegen.
SHA-256, Signatur, SBOM; privater Schlüssel nie im Repo. Große Medien nie im Git oder Paket: eigenes
Release-Asset als Vorabversion, Größe und SHA-256 fest im Code.

### 10. Sicherheit

SECURITY.md: Meldung nur über Private vulnerability reporting; unterstützte Versionen; Tabelle aller Ports mit
Anmeldung und ob verschlüsselt; wie Geheimnisse gespeichert werden. Behobene Lücken als GitHub Security Advisory
ohne Dateinamen und Angriffswege. Audit- und Prüfberichte mit Funden nie ins öffentliche Repo. Issue-Vorlagen
warnen vor dem Posten von Geheimnissen.

### 11. Beiträge und Vorlagen

CONTRIBUTING: Ziele, geltende Regeln, keine Geheimnisse, kleine PRs, nur eigener Code, Fremdcode mit Quelle und
kompatibler Lizenz, Testbefehl. Issue-Formulare zweisprachig (Fehler: Version Pflicht, Installationsart,
Hardware, was passiert/erwartet, Logs; Wunsch). PR-Vorlage: Was und warum, Checkliste (Tests grün, Glossar, Doku
im selben Commit, keine Geheimnisse).

### 12. Durchsetzung

Tests bei jedem Push und PR mit minimalen Rechten. Ein Test prüft beide READMEs (Wortzahl, Überschriften,
Badges, Reihenfolge, „Neu in“ mit aktueller Version, Links und Bilder existieren). Ein Test wird nie grün, indem
man das erwartete Ergebnis ändert.

### 13. Lizenz

LICENSE unverändert, LICENSING.md erklärt sie einfach (EN/DE). Nur etablierte Lizenzen und Vorlagen. Medien
Dritter mit Quelle, Urheber, Lizenz je Datei.

### 14. Code (künftig, nicht rückwirkend)

Neue Änderungen am Code beachten: Begriffe aus dem Glossar, Doku im selben Commit, keine Geheimnisse, Tests.
Bestehender Code wird wegen dieser Regeln nicht umgebaut, umbenannt oder verschoben.

## B. Anpassungen für dieses Projekt

Vom Auftraggeber am 2026-12-18 entschieden, sofern nicht anders angegeben.

### Sprache und Dateinamen (zu Regel 5, 6 und 7)

- **Hauptsprache ist Deutsch.** `README.md` und `docs/*.md` sind deutsch und bleiben an ihren Pfaden (alte Links
  aus Releases bleiben gültig). Englisch steht in `README.en.md` und `docs/en/`. Die Doku-Startseiten sind
  `docs/README.md` (DE) und `docs/en/README.md` (EN); das Glossar `docs/GLOSSAR.md` (DE) und
  `docs/en/GLOSSARY.md` (EN).
- Zweisprachig ist die ganze Benutzer-Doku. Nur Deutsch bleiben die Arbeitsdateien `docs/STATUS.md`,
  `docs/ANFORDERUNGEN.md` und `docs/RECHERCHE.md`; die englische Startseite kennzeichnet sie so.
- Wurzeldateien, die beide Sprachen in einer Datei enthalten, bleiben eine Datei: `LICENSING.md`,
  `CONTRIBUTING.md`, `SECURITY.md`, `THIRD_PARTY_NOTICES.md`.
- Deutsche Seiten heißen wie die bestehenden (GROSS.md, deutsch), englische Seiten englisch.
- Eine Änderung an der Doku wird im selben Commit in beiden Sprachen gemacht.
- **CHANGELOG:** Die bisherigen Einträge bleiben, wie sie sind (deutsch). Neue Einträge: deutsch, je Punkt mit
  einer englischen Zeile.

### README (zu Regel 1 und 2)

- **Nutzen-Satz:** „Ein USB-Stick macht alte PCs vollautomatisch zu RDP-Arbeitsplätzen für den Firmen-PC.“ Er ist
  auch die GitHub-Beschreibung. Ausnahme vom „kein Fachbegriff“: „RDP“ muss im Satz stehen (Auftraggeber
  2026-12-10). Englische Fassung: „One USB stick turns old PCs into RDP workstations for your office PC.“
- **Logo:** Entwurf C „Vom Stick zum Gerät“ (Auftraggeber 2026-12-18): Stick, gepunkteter Weg, Bildschirm.
  `docs/bilder/logo-hell.svg` und `docs/bilder/logo-dunkel.svg`, Schiefer `#1E2430`, Akzent `#2BB3A3` (dunkel
  `#3FD0BF`). Darunter bleibt der Projektname als Überschrift. Kein fremdes Logo.
- **Linkzeile:** Es gibt keine Demo, daher drei Links: Installation · Doku · zweite Sprache.
- **Ausprobieren:** Unter dem Befehl steht zusätzlich eine Warnzeile (Stick löscht Rechner, private Schlüssel auf
  dem Stick). Wer den Befehl ausführt, muss das vorher wissen.
- **Discussions:** aus. Fragen und Fehler kommen als Issue.
- Auch keine Versionsgeschichte im README; die steht im CHANGELOG.

### Bilder (zu Regel 3 und 4)

- Nur Platzhalter im Bild: `firmen-pc.local`, `example.com`, `192.0.2.x`, „Max Muster“, Geräte wie `tc-buero-03`.
  Beispieldaten und Bildwerkzeuge liegen unter `tools/medien/` (nicht in der Release-ZIP, nicht im Produkt).
- Windows-Testziel vor Aufnahmen: einfarbiger Hintergrund, kein Wetter-Widget (zeigt echtes Ortswetter), kein
  Startmenü der Erstanmeldung.
- Thin-Client-Bilder aus Testläufen nur mit abgedeckten Geräte- und Netzwerkdaten.
- Hauptbild neu aufnehmen, wenn sich der gezeigte Dialog sichtbar ändert.
- **Marken-Logos in Raumfotos werden immer überdeckt** (Auftraggeber 2026-12-18: „logos immer überdecken, wichtig
  damit keine lizenz geschichten aufkommen“), auch kleine oder unscharfe. Die Bearbeitung steht in
  `docs/bilder/LIZENZEN.md`. Werkzeug: `tools/medien/New-Hauptbild.ps1` (Fotos zur Laufzeit mit fester SHA-256).
- **Hauptbild ist immer animiert** (Auftraggeber 2026-12-18, Grundregel für jedes Release): Im Monitor des Raumfotos
  läuft der Ablauf vom Einschalten bis zum Desktop, kein starres Bild. Windows- und Xubuntu-Logos im Bildschirm werden
  verpixelt. Animiertes WebP plus JPG-Standbild für reduzierte Bewegung.
- **Realistisches Gerät:** Das Raumfoto zeigt einen echten Thin-Client-Arbeitsplatz (normaler Monitor, kleines
  Gerät oder alter Büro-PC), keinen iMac oder anderes Gerät, das niemand als Thin Client nutzt (Auftraggeber 2026-12-18).
  Echtheit geht vor der Jahreszeit aus Regel 4, wenn kein passendes Foto der Jahreszeit frei verfügbar ist.
- Bisher (bis v0.6.0): Hauptbild `docs/bilder/anmeldung.gif`, FreeRDP mit automatischer Anmeldung bis zum
  Windows-Desktop (Auftraggeber 2026-12-10: „mach das gif … neu mit auto rdp login“); Galerie mit
  `anmeldung-remmina.gif` (Remmina, Benutzer fest) und `installation.gif` (Ablauf in gut einer Minute,
  Auftraggeber 2026-12-11; auch in INSTALLATION.md).

### Tests-Seite

`docs/TESTS.md` wird nach jedem Testlauf ergänzt: Konstellation in Stichpunkten, je Konstellation ein Screenshot in
`docs/bilder/` (16:9, ohne private Daten). Der Release-Text wird mitgezogen.

### Nichts Privates (seit 2026-12-10)

Auch nicht in Commit-Nachrichten, Issues und Release-Texten: keine Passwörter, Schlüssel, E-Mail-Adressen,
internen IPs, Hostnamen, lokalen Pfade oder Namen der Testumgebung. Beispiele nur mit Platzhaltern.
`tests/Test-PrivateData.ps1` prüft gegen eine lokale Liste; vor Releases zusätzlich mit `-History -Online`.

### Lizenz

PolyForm Internal Use 1.0.0 mit Privat-Erlaubnis. „Source Available“ schreiben, nie „Open Source“. Die Erklärung in
`LICENSING.md`, `CONTRIBUTING.md` und `CLA.md`, wofür eine eigene Lizenz nötig ist, bleibt.

### Wurzel (zu Regel 7)

Zusätzlich erlaubt: die Programmdateien, die das Produkt direkt startet (`Build-ThinClientStick.ps1`,
`ThinClientManager.ps1`, `Stick-erstellen.cmd`, `schnellstart.ps1`, dessen Adresse im Installationsbefehl steht)
sowie `.gitattributes`, `.gitignore` und `CLAUDE.md` (Hinweise für KI-Assistenten).

### Noch nicht umgesetzt (zu Regel 9)

Das Release-Skript (`tools/New-ReleaseZip.ps1`) erzeugt SHA-256-Prüfsummen, aber noch keine Signatur und keine
SBOM. Das ist eine Änderung am Build und kommt mit einem späteren Release.
