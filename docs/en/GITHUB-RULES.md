# Rules for the GitHub presence

[Deutsch](../GITHUB-RULES.md)

These rules apply to the README, documentation, guides, images, templates and the repository header. For code
they apply only from now on (rule 14). Section A contains the rules, section B the adjustments for this project.
Where the two disagree, section B applies.

## A. Rules

### 0. Principle

- The README is the shop window, not the manual: one promise, one image, try it right away, a short list,
  everything else in the documentation.
- Role models: successful self-hosting projects (Uptime Kuma, Immich, Homepage).
- Short sentences, no marketing tone, no superlatives.
- Clear within 10 seconds: what is it, what does it do for me, how do I try it.

### 1. Repository header

- Description = exactly the benefit sentence from the README.
- Website = live demo or documentation page.
- 5–10 topics, real search terms only, no version numbers.
- Social preview 1280 x 640 px, no version reference: logo and benefit sentence on the left, the real product on
  the right. No third-party logos, no "open source" if the license is not OSI-approved.
- Discussions for questions, Issues for bugs, wiki off.

### 2. README – fixed order

1. Logo (light/dark via `<picture>`).
2. One sentence, at most 15 words, benefit for the reader, no jargon.
3. At most three badges: release, tests, license.
4. Exactly four links: demo (if any) · installation · documentation · second language.
5. Main image, below it one line "New in vX.Y: <one sentence>" linking to the CHANGELOG; replaced with every
   release, never extended.
6. "Try it": exactly one install command, below it one line "Other ways: see Installation".
7. "What it does": at most 8 points, one line each, benefit first.
8. Gallery: at most 4 images, 2x2, same format.
9. "Learn more": links into the documentation, grouped as in rule 5.
10. Contributing, support, license: one line each with a link.

Limits: at most 800 words per language (excluding code and alt texts), at most 10 headings, 2 levels. No tables
except the gallery, no legal texts, test reports or measurements. New features only if a first-time visitor
would judge the project differently without them; they then replace a point.

### 3. Images

- 16:9, same colour scheme, alt text in every language.
- At most one admin/settings image in the gallery.
- Loops at most 10 s and under 5 MB, animated as WebP in `<picture>`, still image for `prefers-reduced-motion`.
- Real product only, no invented features, no placeholders, no error messages, no empty elements. Well-kept,
  realistic sample data, stored once in the repository.

### 4. Main image per release

- Every release gets a new main image; the README structure stays the same. If the release brings something
  visible, the image shows exactly that.
- For products with a screen: screenshot placed in perspective into a real room photo, rooms in rotation, season
  according to the release date through light and room, no holiday motifs. Product ≥ 40 % of the image width,
  photo enlarged at most 1.25x, smallest text ≥ 1.5 % of the image height.
- Real, freely licensed photos only (CC0, Unsplash, Pexels), source and license in a LIZENZEN.md, no AI photos,
  no people, no brands.
- Automatic check (brightness, legibility, distortion < 2 %, 16:9, 1600 px, JPG < 400 KB, WebP ≤ 3 MB, seamless
  loop), values in `<version>-pruefung.json`. Tool not part of the product.
- Three variants, take the best; approval the first time and after a rule change. Only the last four main images
  stay in the repository.

### 5. Documentation (Diátaxis)

`docs/README.md` with exactly four groups: Get started (installation, first start, tour) · Solve tasks
(manual/FAQ, how-tos) · Look up (API, formats, glossary, hardware, all features, CHANGELOG) · Understand (how it
works, rules, tests, security, legal). New terms go into the glossary first.

### 6. Language

English and German with the same content, the same order and the same images. CHANGELOG in English, optionally
one German line per point. Terms from the glossary.

### 7. Root files

README.md, README.de.md, CHANGELOG.md, LICENSE, LICENSING.md, THIRD_PARTY_NOTICES.md, SECURITY.md,
CONTRIBUTING.md, CLA.md (only if needed, established template), VERSION, `.github/`. Nothing else loose.

### 8. CHANGELOG

Newest at the top, `## vX.Y.Z (YYYY-MM-DD)`. Each point starts in bold with what changes, then the benefit and an
honest state ("untested" is said). Security release: first line "Security release – please update." plus a link
to the advisory, without attack paths.

### 9. Releases

SemVer. Pure documentation changes get no version. The release script checks, tags, builds, signs, uploads and
verifies. SHA-256, signature, SBOM; private key never in the repository. Large media never in Git or the package:
a separate release asset as a pre-release, size and SHA-256 fixed in the code.

### 10. Security

SECURITY.md: reports only via private vulnerability reporting; supported versions; table of all ports with
authentication and whether encrypted; how secrets are stored. Fixed vulnerabilities as a GitHub Security Advisory
without file names and attack paths. Audit and review reports with findings never in the public repository. Issue
templates warn against posting secrets.

### 11. Contributions and templates

CONTRIBUTING: goals, applicable rules, no secrets, small PRs, own code only, third-party code with source and a
compatible license, test command. Issue forms in both languages (bug: version required, installation type,
hardware, what happens/what was expected, logs; feature request). PR template: what and why, checklist (tests
green, glossary, docs in the same commit, no secrets).

### 12. Enforcement

Tests on every push and PR with minimal permissions. A test checks both READMEs (word count, headings, badges,
order, "New in" with the current version, links and images exist). A test is never made green by changing the
expected result.

### 13. License

LICENSE unchanged, LICENSING.md explains it in simple words (EN/DE). Only established licenses and templates.
Third-party media with source, author and license per file.

### 14. Code (from now on, not retroactive)

New code changes follow: terms from the glossary, docs in the same commit, no secrets, tests. Existing code is not
rebuilt, renamed or moved because of these rules.

## B. Adjustments for this project

Decided by the project owner on 2026-12-18 unless stated otherwise.

### Language and file names (rules 5, 6 and 7)

- **The main language is German.** `README.md` and `docs/*.md` are German and stay at their paths (old links from
  releases keep working). English is in `README.en.md` and `docs/en/`. The documentation start pages are
  `docs/README.md` (DE) and `docs/en/README.md` (EN); the glossary is `docs/GLOSSAR.md` (DE) and
  `docs/en/GLOSSARY.md` (EN).
- The whole user documentation is bilingual. Only the working files `docs/STATUS.md`, `docs/ANFORDERUNGEN.md`
  and `docs/RECHERCHE.md` stay German; the English start page marks them as such.
- Root files that contain both languages in one file stay one file: `LICENSING.md`, `CONTRIBUTING.md`,
  `SECURITY.md`, `THIRD_PARTY_NOTICES.md`.
- German pages are named like the existing ones (UPPERCASE.md, German), English pages in English.
- A documentation change is made in both languages in the same commit.
- **CHANGELOG:** existing entries stay as they are (German). New entries: German, with one English line per point.

### README (rules 1 and 2)

- **Benefit sentence:** "Ein USB-Stick macht alte PCs vollautomatisch zu RDP-Arbeitsplätzen für den Firmen-PC."
  It is also the GitHub description. Exception to "no jargon": "RDP" must be in the sentence (project owner
  2026-12-10). English version: "One USB stick turns old PCs into RDP workstations for your office PC."
- **Logo:** design C "from stick to device" (project owner 2026-12-18): stick, dotted path, screen.
  `docs/bilder/logo-hell.svg` and `docs/bilder/logo-dunkel.svg`, slate `#1E2430`, accent `#2BB3A3` (dark
  `#3FD0BF`). The project name stays below it as the heading. No third-party logo.
- **Link line:** there is no demo, so three links: installation · documentation · second language.
- **Try it:** below the command there is an additional warning line (the stick wipes computers, private keys on
  the stick). Whoever runs the command must know this first.
- **Discussions:** off. Questions and bugs come in as issues.
- No version history in the README either; it belongs in the CHANGELOG.

### Images (rules 3 and 4)

- Placeholders only in images: `firmen-pc.local`, `example.com`, `192.0.2.x`, "Max Muster", devices such as
  `tc-buero-03`. Sample data and image tools live under `tools/medien/` (not in the release ZIP, not in the
  product).
- Windows test target before recording: plain background, no weather widget (shows real local weather), no
  first-logon start menu.
- Thin client images from test runs only with device and network data covered.
- Record the main image again when the dialog shown changes visibly.
- **Brand logos in room photos are always covered** (project owner 2026-12-18: "always cover logos, important so
  that no licence issues come up"), even small or blurred ones. The edit is noted in `docs/bilder/LIZENZEN.md`.
  Tool: `tools/medien/New-Hauptbild.ps1` (photos loaded at run time with a fixed SHA-256).
- **The main image is always animated** (project owner 2026-12-18, basic rule for every release): the monitor in the
  room photo plays the flow from switching on to the desktop, not a static picture. Windows and Xubuntu logos on the
  screen are pixelated. Animated WebP plus a JPG still for reduced motion.
- **Realistic device:** the room photo shows a real thin client workstation (ordinary monitor, small device or old
  office PC), not an iMac or another device nobody uses as a thin client (project owner 2026-12-18). Authenticity
  comes before the season from rule 4 when no free photo of that season fits.
- Until v0.6.0: main image `docs/bilder/anmeldung.gif`, FreeRDP with automatic logon up to the Windows desktop
  (project owner 2026-12-10); gallery with `anmeldung-remmina.gif` (Remmina, fixed user) and `installation.gif`
  (the whole setup in about one minute, project owner 2026-12-11; also in INSTALLATION.md).

### Tests page

`docs/TESTS.md` is extended after every test run: the setup as bullet points, one screenshot per setup in
`docs/bilder/` (16:9, no private data). The release text is updated along with it.

### Nothing private (since 2026-12-10)

Not in commit messages, issues and release texts either: no passwords, keys, email addresses, internal IPs, host
names, local paths or names of the test environment. Examples only with placeholders. `tests/Test-PrivateData.ps1`
checks against a local list; before releases also with `-History -Online`.

### License

PolyForm Internal Use 1.0.0 with a permission for personal use. Write "source available", never "open source".
The explanation in `LICENSING.md`, `CONTRIBUTING.md` and `CLA.md` of what needs a separate license stays.

### Root (rule 7)

Also allowed: the program files the product starts directly (`Build-ThinClientStick.ps1`, `ThinClientManager.ps1`,
`Stick-erstellen.cmd`, `schnellstart.ps1`, whose address is in the install command) as well as `.gitattributes`,
`.gitignore` and `CLAUDE.md` (notes for AI assistants).

### Not implemented yet (rule 9)

The release script (`tools/New-ReleaseZip.ps1`) creates SHA-256 checksums, but no signature and no SBOM yet. That
is a change to the build and comes with a later release.
