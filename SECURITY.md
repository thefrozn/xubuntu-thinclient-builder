# Sicherheit / Security

[Deutsch](#deutsch) · [English](#english)

## Deutsch

### Eine Lücke melden

Bitte **nicht** als öffentliches Issue. Melde Sicherheitslücken nur über
[Private vulnerability reporting](https://github.com/thefrozn/xubuntu-thinclient-builder/security/advisories/new)
(Reiter **Security** → **Report a vulnerability**). Schreib keine Passwörter, Schlüssel oder internen Adressen in die
Meldung. Behobene Lücken werden als GitHub Security Advisory veröffentlicht, ohne Angriffswege.

### Unterstützte Versionen

Alle Versionen sind Vorabversionen. Korrekturen kommen nur in die jeweils neueste Version
([Releases](https://github.com/thefrozn/xubuntu-thinclient-builder/releases)). Ältere Versionen werden nicht
nachgebessert.

### Offene Ports eines installierten Thin Client

Geprüft am 2026-12-18 an einem mit v0.4.5 installierten Gerät (`ss -tuln`).

| Port | Dienst | Erreichbar | Anmeldung | Verschlüsselt |
|---|---|---|---|---|
| 22/tcp | SSH (OpenSSH) | Netzwerk | nur Schlüssel, nur Konto `admin`, kein Passwort, kein root | ja |
| 5353/udp | mDNS (Avahi, Xubuntu-Standard) | Netzwerk | keine (gibt den Gerätenamen im LAN bekannt) | nein |
| 5900/tcp | VNC (nur während einer Fernwartung) | nur das Gerät selbst (127.0.0.1) | kein eigenes Passwort; während der Sitzung für jedes Konto auf dem Gerät erreichbar, von außen nur durch den SSH-Tunnel als `admin` | über SSH |
| 22/tcp über `tailscale0` (nur mit Fernzugang, ab v0.8.0) | SSH wie oben, aus dem Tailnet | Geräte im Tailnet, die die Tailnet-Regeln zulassen | wie SSH oben | ja (WireGuard und SSH) |
| 631/tcp | Druckdienst (CUPS) | nur das Gerät selbst | – | – |
| 53, 323, 546 | Namensauflösung, Zeit, DHCPv6 (Systemdienste) | nur das Gerät selbst bzw. Client | – | – |

Mit Fernzugang über Tailscale (Standard aus) verwirft eine Firewall-Regel auf dem Gerät alles, was aus dem
Tailnet kommt, außer SSH. Tailscale selbst öffnet einen UDP-Port für direkte Verbindungen (Standard 41641);
darüber läuft nur verschlüsselter WireGuard-Verkehr von Geräten des Tailnets.

Ausgehend: RDP zum Firmen-PC (TLS, auf Windows mit NLA), auf Wunsch Cisco Secure Client, auf Wunsch Tailscale.
Der Admin-PC öffnet keine Ports; der ThinClientManager verbindet sich nur auf Knopfdruck per SSH.

### Wie Geheimnisse gespeichert werden

- **Passwörter für `admin` und `user`:** nur als SHA-512-crypt-Hash auf dem Stick und dem Gerät.
- **Automatische RDP-Anmeldung (nur wenn gewählt):** das Windows-Passwort Base64-kodiert (nicht verschlüsselt) auf
  dem Stick und auf dem Gerät (`/etc/thinclient/rdp-autologin`, nur root und `user` lesbar).
- **SSH-Schlüssel für `admin`:** nach der Installation auf dem Stick unter `reports\<gerät>\`. Mit dem
  ThinClientManager kommen sie in den Tresor und werden vom Stick gelöscht.
- **Tresor:** KeePassXC-Datei (`data\tresor.kdbx`) mit Master-Passwort. Das Master-Passwort steht nur im
  Arbeitsspeicher.
- **Tailscale-Auth-Key (nur mit Fernzugang):** im Klartext auf dem Stick (`autoinstall\tailscale-authkey`). Auf dem
  Gerät nur, bis die Anmeldung im Tailnet geklappt hat (nur root lesbar), danach gelöscht. Nie in `thinclient.conf`,
  nie auf einer Kommandozeile.
- **Tailnet-Zugang des ThinClientManager (ab v0.8.1):** OAuth-Client-Secret (Tailscale) bzw. API-Key (Headscale) nur im
  Tresor; die Client-ID steht in `settings.json`. Das Token von Tailscale gilt eine Stunde und bleibt im Speicher.

Alle bekannten Risiken und Schutzmaßnahmen: [docs/SICHERHEIT.md](docs/SICHERHEIT.md).

## English

### Reporting a vulnerability

Please do **not** open a public issue. Report vulnerabilities only through
[private vulnerability reporting](https://github.com/thefrozn/xubuntu-thinclient-builder/security/advisories/new)
(tab **Security** → **Report a vulnerability**). Do not put passwords, keys or internal addresses in the report.
Fixed vulnerabilities are published as a GitHub Security Advisory, without attack paths.

### Supported versions

All versions are pre-releases. Fixes go into the newest version only
([Releases](https://github.com/thefrozn/xubuntu-thinclient-builder/releases)). Older versions are not patched.

### Open ports of an installed thin client

Checked on 2026-12-18 on a device installed with v0.4.5 (`ss -tuln`).

| Port | Service | Reachable from | Authentication | Encrypted |
|---|---|---|---|---|
| 22/tcp | SSH (OpenSSH) | network | key only, `admin` account only, no password, no root | yes |
| 5353/udp | mDNS (Avahi, Xubuntu default) | network | none (announces the device name on the LAN) | no |
| 5900/tcp | VNC (only during a remote support session) | the device itself only (127.0.0.1) | no password of its own; during the session reachable for every account on the device, from outside only through the SSH tunnel as `admin` | via SSH |
| 22/tcp via `tailscale0` (remote access only, from v0.8.0) | SSH as above, from the tailnet | devices in the tailnet that the tailnet rules allow | as SSH above | yes (WireGuard and SSH) |
| 631/tcp | printing service (CUPS) | the device itself only | – | – |
| 53, 323, 546 | name resolution, time, DHCPv6 (system services) | the device itself or client only | – | – |

With remote access via Tailscale (off by default) a firewall rule on the device drops everything coming from the
tailnet except SSH. Tailscale itself opens a UDP port for direct connections (default 41641); only encrypted
WireGuard traffic from devices of the tailnet runs over it.

Outgoing: RDP to the office PC (TLS, with NLA on Windows), optionally Cisco Secure Client, optionally Tailscale.
The admin PC opens no ports; the ThinClientManager connects via SSH only when you click a button.

### How secrets are stored

- **Passwords for `admin` and `user`:** only as SHA-512-crypt hashes on the stick and the device.
- **Automatic RDP logon (only if chosen):** the Windows password Base64-encoded (not encrypted) on the stick and on
  the device (`/etc/thinclient/rdp-autologin`, readable by root and `user` only).
- **SSH keys for `admin`:** after installation on the stick under `reports\<device>\`. The ThinClientManager moves
  them into the vault and deletes them from the stick.
- **Vault:** KeePassXC file (`data\tresor.kdbx`) with a master password. The master password is kept in memory only.
- **Tailscale auth key (remote access only):** in plain text on the stick (`autoinstall\tailscale-authkey`). On the
  device only until joining the tailnet has worked (readable for root only), then deleted. Never in `thinclient.conf`,
  never on a command line.
- **Tailnet access of the ThinClientManager (from v0.8.1):** OAuth client secret (Tailscale) or API key (Headscale) only
  in the vault; the client ID is in `settings.json`. The Tailscale token is valid for one hour and stays in memory.

All known risks and safeguards: [docs/en/SECURITY.md](docs/en/SECURITY.md).
