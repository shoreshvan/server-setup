<div align="center">

# Server Setup Toolkit

**One interactive Bash tool to prepare, secure and run Ubuntu / Debian VPN servers.**<br>
Remnawave panel, node, subscription page, Nginx + SSL, firewall, SSH, backups, monitoring, Telegram bot and web cabinet, all from a tabbed terminal UI or a single command.

![Platform](https://img.shields.io/badge/platform-Ubuntu%20%7C%20Debian-E95420?style=flat-square)
![Shell](https://img.shields.io/badge/shell-bash%204.4%2B-4EAA25?style=flat-square)
![Install](https://img.shields.io/badge/install-one%20line-2f81f7?style=flat-square)
![Docs](https://img.shields.io/badge/docs-English%20%7C%20%D9%81%D8%A7%D8%B1%D8%B3%DB%8C-8957e5?style=flat-square)

**English** &nbsp;|&nbsp; [فارسی](README.fa.md)

</div>

---

## Contents

1. [Overview](#1-overview)
2. [Requirements](#2-requirements)
3. [Quick start](#3-quick-start)
4. [Installation methods](#4-installation-methods)
5. [Updating, rolling back, uninstalling](#5-updating-rolling-back-uninstalling)
6. [Using the interface](#6-using-the-interface)
7. [Step-by-step scenarios](#7-step-by-step-scenarios)
8. [Feature reference](#8-feature-reference)
9. [Domains and certificates](#9-domains-and-certificates)
10. [Doctor and dry-run](#10-doctor-and-dry-run)
11. [bedolaga-bot and Cabinet](#11-bedolaga-bot-and-cabinet)
12. [Command-line reference](#12-command-line-reference)
13. [Files, paths and timers](#13-files-paths-and-timers)
14. [Environment variables](#14-environment-variables)
15. [Security of the tool itself](#15-security-of-the-tool-itself)
16. [Troubleshooting](#16-troubleshooting)
17. [Honest limitations](#17-honest-limitations)
18. [FAQ](#18-faq)
19. [For developers](#19-for-developers)

---

## 1. Overview

**What it is.** A single Bash file (`server-setup.sh`) that shows a tabbed menu (keyboard and mouse). Everything you can do in the menu can also be done with one command, so timers, cron jobs and scripts can use it too.

**Design principles**

| Principle | What it means |
|---|---|
| **Every risky change can be undone** | Firewall and SSH changes arm an automatic rollback timer. If you do not confirm from a *new* login, the previous settings come back by themselves. |
| **Back up before changing** | Files are copied to `<name>.bak-<time>` before they are edited. |
| **Everything optional is off** | Each feature writes its own small file, and its *Undo / Turn off* item removes exactly that file. |
| **No secrets on the command line** | Tokens and passwords never appear in `ps`; they travel through stdin or root-only files (mode 600). |

**What it is not.** It does not replace knowing how your server works. All automated tests ran against simulated tools; read [Honest limitations](#17-honest-limitations) before using it on a production server.

**Highlights**

- Remnawave **panel, node, subscription page, Nginx + SSL** as guided tasks with a live progress view
- **UFW, SSH hardening, Fail2ban, CrowdSec**, 2FA, torrent blocking, kernel hardening, security score
- **Encrypted backups** with verification, retention rules, remote upload and all-or-nothing restore
- **Monitoring** with a live dashboard, 15 checks, Telegram / ntfy / Discord / webhook / e-mail / heartbeat alerts, daily and weekly reports
- **Domain or IP certificates** (Let's Encrypt short-lived IP certificates are supported)
- **`--doctor`**: a read-only diagnosis of the whole server, and **`--dry-run`**: a preview mode
- **bedolaga-bot** and its web **Cabinet**, installed on the same server as the panel
- **Self-update** with checksum and syntax checks and one-step roll-back

---

## 2. Requirements

| Item | Details |
|---|---|
| OS | Ubuntu or Debian. Most features work only on this family; on other systems only a small part is active. |
| Access | `root` or `sudo` (a normal user is re-run through `sudo` automatically). |
| Bash | 4.4 or newer (present on every current Ubuntu/Debian). |
| Base tools | `curl`, `sha256sum`, `tar`, `awk`, `sed` (usually pre-installed). |
| Terminal | UTF-8, 60 columns or wider. A plain terminal (`TERM=linux`) switches to ASCII automatically. |
| Internet | For packages, Docker, SSL and updates. |
| Domains | For the panel, subscription page and (optionally) nodes. Every domain needs an `A` record pointing to that server. |

---

## 3. Quick start

Run this **as root** on a Debian/Ubuntu server. Replace `USER` with your GitHub user name. The command asks for a read-only token, installs `curl` if it is missing and works in `sh`, `dash` and `bash`:

```sh
command -v curl >/dev/null 2>&1 || { apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq curl ca-certificates; }; printf 'GitHub Token: '; stty -echo 2>/dev/null; read -r T; stty echo 2>/dev/null; printf '\n'; T=$(printf %s "$T" | tr -d ' \r\t'); B=https://raw.githubusercontent.com/USER/server-setup/main; printf 'header = "Authorization: token %s"\n' "$T" | curl -K - -fsSL "$B/install.sh" | SS_TOKEN="$T" SS_BASE="$B" bash && PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin" server-setup; unset T
```

- The token is typed at a hidden prompt. It is not stored in shell history and not visible in `ps`.
- Not root? Run `sudo -i` first, then paste the command.
- If your shell is `fish` or `csh`, type `bash` first.
- **Public repository?** No token is needed, see [method B](#method-b-public-github-repository).

After installation, start the tool any time with:

```bash
sudo server-setup
```

> **Giving the command to someone else?** Create a *fine-grained* token for this repository only (never a classic token), one token per person with a short expiry (1 to 3 days), and revoke it after installation. After revoking, `--self-update` stops working on that server until a new token is saved with `sudo server-setup --set-update-token`. Until then the person can read the whole repository.

---

## 4. Installation methods

The tool reads from an **update source**: an `https://` address that serves `server-setup.sh`, with `server-setup.sh.sha256` next to it. The installer (`install.sh`) fetches both, **verifies the checksum and the syntax**, and installs only if both are correct.

> A checksum only protects against damaged or partial downloads. If the host itself is compromised, both files come from there. Keep the files somewhere you control, such as your own private repository.

### Method A: private GitHub repository (recommended)

**1. Create the repository.** On GitHub: *New repository*, a name such as `server-setup`, **Private**. Then upload the package files (`server-setup.sh`, `server-setup.sh.sha256`, `install.sh`, `release.sh`, `README.md`, `.github/workflows/check.yml`), either with *Add file → Upload files* in the browser, or:

```bash
mkdir server-setup && cd server-setup
# put the package files here
git init -b main
git add -A
git commit -m "v2.6.0"
git remote add origin git@github.com:USER/server-setup.git
git push -u origin main
```

**2. Create a read-only token** so servers can read the private repository:

1. GitHub → *Settings → Developer settings → Personal access tokens → **Fine-grained tokens** → Generate new token*
2. *Repository access*: **Only select repositories**, choose this one
3. *Permissions → Repository permissions → **Contents: Read-only***. No other permission.
4. Set an expiry and copy the token (it is shown only once)

**3. Install on each server** with the [one-line command](#3-quick-start). It:

- downloads `server-setup.sh` and `.sha256` and compares them
- installs the `server-setup` command into `/usr/local/sbin`
- saves the update source in `/etc/server-setup`
- stores the token root-only in `/etc/server-setup/update.token` (mode 600)

<details>
<summary>The older, longer form (token visible on the command line, not recommended)</summary>

```bash
curl -fsSL -H "Authorization: token TOKEN" \
  https://raw.githubusercontent.com/USER/server-setup/main/install.sh \
  | sudo SS_TOKEN=TOKEN SS_BASE=https://raw.githubusercontent.com/USER/server-setup/main bash
```
</details>

### Method B: public GitHub repository

No token is needed:

```bash
curl -fsSL https://raw.githubusercontent.com/USER/server-setup/main/install.sh \
  | sudo SS_BASE=https://raw.githubusercontent.com/USER/server-setup/main bash
```

A public repository means everybody can read your script.

### Method C: any other HTTPS host

Any host that serves the two files over HTTPS works (your own Nginx, S3, GitLab, ...):

```
https://files.example.com/tools/server-setup.sh
https://files.example.com/tools/server-setup.sh.sha256
```

```bash
curl -fsSL https://files.example.com/tools/install.sh | sudo SS_BASE=https://files.example.com/tools bash
# or, after downloading install.sh by hand:
sudo bash install.sh https://files.example.com/tools
```

Change the source later with **More → Toolkit → Set update source**, or:

```bash
sudo server-setup --set-update-url https://files.example.com/tools/server-setup.sh
echo 'TOKEN' | sudo server-setup --set-update-token     # private sources only; read from stdin
```

### Method D: no repository and no hosting

Just copy the file to the server:

```bash
# from your computer
scp server-setup.sh root@SERVER_IP:/root/

# on the server
sudo bash /root/server-setup.sh               # run only
sudo bash /root/server-setup.sh --install     # install the `server-setup` command (needed for timers)
sudo server-setup
```

If trailing spaces or Windows line endings (CR) came in through copy and paste, the script detects it, runs a clean temporary copy and prints the permanent fix: `sed -i 's/[[:space:]]*$//' /root/server-setup.sh`.

To update, copy the new file again and re-run `--install`. If you manage several servers under **Remnawave → Servers (fleet)**, *Open the toolkit on a server* and *Update all servers* send the script over `scp` for you.

---

## 5. Updating, rolling back, uninstalling

**Update** (after you have pushed a new version to your repository):

```bash
sudo server-setup --check-update     # only looks, installs nothing
sudo server-setup --self-update      # installs; a copy of the current version is kept first
```

Or from the menu: **More → Toolkit → Check for a new version / Install the new version**. There is no hidden automatic update; it happens only when you ask for it.

**Roll back.** A copy is saved in `/var/lib/server-setup/script-backups` before every update. Use **More → Toolkit → Roll back to an earlier version**.

**Uninstall** the tool (your settings and backups are not touched):

```bash
sudo rm -f /usr/local/sbin/server-setup
sudo rm -rf /usr/local/lib/server-setup
for t in backup monitor report reboot; do
  sudo systemctl disable --now server-setup-$t.timer 2>/dev/null
  sudo rm -f /etc/systemd/system/server-setup-$t.{timer,service}
done
sudo systemctl daemon-reload
```

**Publishing a new version** (for you, the maintainer):

```bash
./release.sh 2.6.1
git add -A && git commit -m "v2.6.1" && git push
```

`release.sh` checks the syntax, rejects CRLF line endings, runs `shellcheck` if installed, sets `VERSION` and rebuilds `server-setup.sh.sha256`. **If the checksum is not updated, the installer reports `CHECKSUM MISMATCH` and installs nothing.** `.github/workflows/check.yml` runs the same checks on every push.

---

## 6. Using the interface

```bash
sudo server-setup
```

The top of the screen is a **status header**: OS, kernel, IP, load, uptime and three bars for CPU / RAM / disk (green under 60%, yellow up to 85%, red above). Below it are status lights for Docker, UFW, SSH, Fail2ban, panel, Nginx, subscription page and node.

Under that are the **tabs**: `System · Remnawave · Security · Backup · Monitor · Manage · More`. Every item has a **status badge**:

| Badge | Meaning |
|---|---|
| green ● | active / healthy |
| yellow ● | active but incomplete, or needs attention |
| red ● | problem (for example an open alert) |
| grey ○ | off / not installed |

**Keys**

| Key | Action |
|---|---|
| `←` `→` / `Tab` / `Shift+Tab` | switch tabs |
| `↑` `↓` / `k` `j` | move in a list |
| `Enter` | select |
| `1` … `9` | jump to a numbered item (numbers are per tab) |
| mouse | click a tab or item; wheel scrolls (can be turned off in *Display settings*) |
| `y` / `n` / `←` `→` | answer yes/no questions |
| `Space` / `a` | tick one option / all |
| `q` / `Esc` | go back, or quit on the main screen |
| `?` | key help |
| `Ctrl+C` | interrupt the running task |

**Progress.** Every multi-step task (Docker install, updates, ...) shows a live progress bar with `[2/8]` steps, elapsed time and the log. The full log is in `/var/log/server-setup.log` (**More → View log**).

**Terminal size and symbols.** The screen re-flows when you resize the terminal and reduces effects on slow SSH links. `NO_COLOR=1` turns colour off. If the symbols `●━╸` look broken, use **More → Display settings** (glyph test, dark/light theme, mouse) or set `SERVER_SETUP_ASCII=1`.

---

## 7. Step-by-step scenarios

### 7.1 A panel server from scratch

1. **DNS:** `A` records for the panel domain (`panel.example.com`) and the subscription domain (`sub.example.com`) pointing to the server IP.
2. `sudo server-setup` → **More → System check**: shows prerequisite problems (disk, RAM, clock, ports).
3. **System → Update & upgrade system**, then **Install Docker** (or **More → Run full setup** for both at once).
4. **System → System tools**: sudo user, timezone, swap, BBR.
5. **Security → SSH & Fail2ban**: *Harden SSH* first (make sure you have an SSH key), then *Install & configure Fail2ban*.
6. **Security → Firewall (UFW) → Secure setup**.
7. **Remnawave → Remnawave Panel**: enter the domain (or press Enter to do it later).
8. **Remnawave → Nginx Proxy + SSL**: certificate with acme.sh and Nginx on 443 with the "protected panel" configuration.
9. Open the panel in a browser and create the first admin account.
10. **Remnawave → Subscription Page**: subscription domain and an API token (panel: *Settings → API Tokens*).
11. **Backup → Settings → Encryption**: turn it on and keep the key safe; **Backup → Schedule → Every day**.
12. **Monitor → Telegram** (or another channel) and **Monitor → Schedule → Every 5 minutes**.

### 7.2 A node server from scratch

1. Steps 3 to 6 above (update, Docker, SSH, Fail2ban).
2. **Remnawave → Remnawave Node**: in the panel fill in *Nodes → Management → +*, press *Copy docker-compose.yml*, and paste it into the tool. It can also get an SSL certificate for the node and opens the node API port **only for the panel IP** in UFW.
3. **Security → Firewall → Secure setup**: detects the node and asks for the panel IP; add your Xray ports under *Extra public ports* (for example `443 2053`).
4. Optional: **Remnawave → Reality & selfsteal** to choose a good `dest` or build a cover site.
5. From the panel server, add the node under **Servers (fleet)** to see its state in one place.

**Shortcut for a new node:** on the panel server, *Servers (fleet) → Add a server*, then *Prepare a new node server*. It runs update, Docker, UFW (SSH port kept, 443 open, node port only for the panel IP) and Fail2ban remotely. *This part was tested only with a simulated SSH; try it on a test server first.*

### 7.3 Moving the panel to a new server

Full guide: **Remnawave → Reachability & migration → Migration guide**. In short: encrypted backup on the old server → prepare the new server (update, Docker, firewall, SSH) → copy the backup and **Backup → Restore** → switch DNS → on **every node** run *Change the panel IP on this node* → confirm with **Panel API → Show the nodes** (all must be connected).

---

## 8. Feature reference

For each item: **what it does**, **how to turn it on**, **which file it writes** and **how to undo it**.

### System tab

| Item | What it does |
|---|---|
| **Update & upgrade system** | Refreshes the package lists and installs all updates; tells you if a reboot is needed. dpkg and `needrestart` questions are answered automatically (your current config files are kept). If another `apt` holds the lock, it waits up to 5 minutes. |
| **Install Docker** | Adds the official Docker repository and installs Engine, CLI, containerd, buildx and compose. Optional: add a user to the `docker` group and run `hello-world`. A stale Docker apt source for the wrong distribution is moved aside automatically. |
| **Login banner (MOTD)** | After an SSH login shows a short summary (host, uptime, load, RAM, disk, running containers, "reboot required"). File: `/etc/update-motd.d/99-server-setup` (Ubuntu) or `/etc/profile.d/99-server-setup-motd.sh` (Debian). Undo: *Undo*. |
| **Scheduled reboot** | A systemd timer that reboots at a chosen hour (nightly or weekly) **only if a reboot is needed**. Users are cut for about a minute. Files: `server-setup-reboot.{service,timer}`. |
| **Speed & network** | Eight items: connection capacity (conntrack, file limits sized by RAM), zram, vnstat traffic statistics with a monthly quota, speed/latency/MTU test, DNS resolvers, IPv6 switch, weekly TRIM, disk clean-up. |
| **Speed profiles & latency** | Network profiles (*Balanced*, *Low latency*, *High throughput*), manual values (`cc`, `qdisc`, `tfo`, `lowat`, `bufmax`, `mtuprobe`, ...) and a latency monitor with a live graph. Everything goes into one file, `/etc/sysctl.d/99-zz-server-setup-tune.conf`, applied without a reboot. Every value is validated; on failure the previous file is restored. |
| **Security & speed checklist** | A live list of what matters for security, speed and ping, with the menu path that fixes each missing item (`--checklist`). |
| **System tools** | sudo user, timezone and NTP, swap file, network tuning (BBR), OS security updates (**off by default**), Docker log limits, Docker housekeeping timer, journal size limit. |

Commands: `server-setup --speedtest`, `--traffic`, `--latency`, `--checklist`.

### Remnawave tab

| Item | What it does |
|---|---|
| **Remnawave Panel** | Creates `/opt/remnawave` with compose and `.env`, generates all secrets and the database password, sets domains and starts the stack (panel + PostgreSQL + Valkey). Without a domain the panel listens only on `127.0.0.1:3000`. If old files exist, **new** secrets are generated (the old ones become `.bak-<time>`). |
| **Nginx Proxy + SSL** | Issues a certificate with acme.sh, runs Nginx on 443 with the "protected panel" configuration and sets up automatic renewal. Asks whether to open the needed ports in UFW. See [Domains and certificates](#9-domains-and-certificates). |
| **Subscription Page** | Runs the subscription page on a separate domain (must differ from the panel domain), gets its own certificate, adds it to Nginx and points the panel's `SUB_PUBLIC_DOMAIN` to it. Needs an API token. |
| **Remnawave Node** | For the **node server**. Takes the compose file copied from the panel, installs it in `/opt/remnanode`, optionally adds a certificate in `/opt/remnanode/tls`, and opens the node API port only for the panel IP. |
| **Domains & SSL (add later)** | Change the panel domain without reinstalling, add SSL to an existing node, see all domains and certificates, choose the validation method. |
| **Reality & selfsteal** | *Reality & SNI check* tests a candidate `dest` from this server (TLS 1.3, HTTP/2, handshake time, CDN signatures, certificate age) or scans a built-in list. *Selfsteal site* runs a convincing cover website (three templates) on `127.0.0.1:<port>` in a container. |
| **Servers (fleet)** | Manage several servers over SSH from one place: add (a dedicated `ed25519` key is created), live status table, open the toolkit remotely, prepare a new node, update all, forget a server. |
| **Panel API (read-only)** | Reads the node list (connected / DISCONNECTED / disabled, Xray state, online users) and user counters. Never writes to the panel. Feeds the `nodes` monitoring check. |
| **Reachability & migration** | *Port reachability* (listening? allowed by UFW? open from several countries via check-host.net), the migration guide, and *Change the panel IP on this node*. |

### Security tab

| Item | What it does |
|---|---|
| **Firewall (UFW)** | *Secure setup*: default deny, protected SSH (only your IPs, rate-limited), public ports, and **closing the Docker bypass** (a port published with `-p 8080:80` stays reachable even if UFW blocks it). Applied with the rollback timer. *Rules by hand*: add, quick-add, delete, default policies, logging, ping, turn on, reset. A rule that would close SSH for everyone is refused. |
| **SSH & Fail2ban** | *Harden SSH* (keys only, root by key only, brute-force limits, no X11/agent forwarding, optional port change with the old port kept until you confirm). *SSH settings by hand* (every sshd option with validation, written to a separate file that wins over the preset). Fail2ban with three levels (Balanced / Strict / Paranoid), manual values, whitelist, ban/unban and jails. |
| **SSH keys** | List keys with fingerprints, add and remove. The last key cannot be removed (lock-out protection). |
| **Hardening & intrusion protection** | SSH only from my IPs (UFW allow-list), **SSH two-factor (TOTP)**, panel login protection (Fail2ban jail), **torrent blocking**, kernel hardening, full **CrowdSec** menu, Lynis and ClamAV scanners (only when you run them). Dangerous changes go through the *change guard*: files are backed up, a 2-minute rollback timer starts, and the change stays only if confirmed from a fresh login. |
| **Audit & extra tools** | Security score (`--security-score`), exposure report (`--exposure`), auditd rules, rkhunter on demand. |

### Backup tab

**What is backed up** (selectable): `db` (PostgreSQL dump), `panel` (`.env` and compose), `nginx` (config and certificates), `sub`, `node`, `acme`. Each backup is `srvbk-<host>-<time>.tar.gz` (`.enc` when encrypted) with a `.sha256` and a plain `.info`. Default folder: `/var/backups/server-setup`.

**Integrity:** archive checksum, compression CRC, per-file `SHA256SUMS` and `pg_restore --list` for the dump.

| Item | What it does |
|---|---|
| **Backup now** | A full, verified backup; optionally sent to an SSH server and/or Telegram; success or failure is reported on every notification channel. `--backup` |
| **Restore** | From this server, an SSH server or any file. A **safety snapshot** of the current state is taken first; database restore is all-or-nothing. Encrypted backups need the key from the source server. `--restore FILE [--components db,panel,...] [--key-file F] --yes` |
| **Backups** | List with date, size and encryption; verify (quick or `--deep`), details, delete. |
| **Schedule** | Every day / twice a day / weekly at a chosen hour; failures are reported. |
| **Settings** | Folder, content, retention (default 7 daily, 4 weekly, 3 monthly), encryption, Telegram, SSH server. |

**Encryption:** `openssl AES-256-CBC` with PBKDF2 (600,000 rounds) and a random key in `/etc/server-setup/backup.key`. **Strongly recommended.** Keep a copy of the key *outside* this server; without it an encrypted backup cannot be restored.

> A backup you have never restored is not a backup. Run `--verify --deep` now and then, and practise a restore on a test server at least once.

### Monitor tab

| Item | What it does |
|---|---|
| **Live dashboard** | Four views: Overview (CPU total and per core, RAM, swap, disks, network, with trend graphs), Processes, Disks & network, Containers. `Tab` switches, `p` pauses, `q` quits. `--stats` prints one snapshot. |
| **Check now** | Runs every enabled check once; sends and changes nothing. |
| **Schedule** | Timer every 1, 5 (recommended), 15 or 30 minutes. One alert, then a *recovered* message; an open alert is repeated by the reminder interval (default 24 h). |
| **Telegram** | Create a bot with @BotFather and paste the token. The tool verifies it with `getMe`, shows the @username and **finds the chat id automatically** (private chat, group or channel). |
| **Checks & thresholds** | Fifteen checks (see below) and their thresholds, stored in `/etc/server-setup/monitor.conf`. |
| **Recent alerts** | Latest alerts and recoveries. |
| **Notification channels** | Telegram plus **ntfy**, **Discord**, generic **webhook**, **e-mail (SMTP)** and a **heartbeat** (dead-man switch for healthchecks.io / Uptime Kuma). If one channel fails the others still receive; a retry happens only if **all** fail. |
| **Daily / weekly report** | A status summary at a chosen hour: CPU, RAM, disks, network, containers, traffic, failed SSH logins, Fail2ban bans, upgradable packages, last backup. `--report [daily\|weekly] [--print]` |
| **Connections per client** | Established connections by client IP with a bar; warns when one address holds more than 40% of them. |

**Checks:** `containers`, `docker`, `disk` (85%), `memory` (under 10% free), `load` (above 2 per core, three times in a row), `certs` (under 14 days), `ssh`, `bans`, `reboot`, `backup` (failed or older than 48 h), `traffic` (80% / 100% of the monthly quota), `temp` (85 °C), `inodes` (90%), `conns` (sudden drop), `nodes` (a node lost contact with the panel).

### Manage tab

| Item | What it does |
|---|---|
| **Status overview** | State, health and image of every component; Docker and disk summary. `--status` |
| **Updates** | *Check* compares image digests with the registry and pulls nothing (`--check-updates`). *Update components* backs up first and rolls back automatically on failure (`--update [panel nginx sub node] [--no-backup] [--no-rollback] --yes`). *Roll back* restores the images from before the last update (`--rollback <component> --yes`). |
| **Start · stop · restart** | Safe order: panel first on start, panel last on stop. |
| **Logs** | Last lines or live follow for any container of the stack. |
| **Resources & disk** | CPU, memory and network per container; Docker disk use and what can be reclaimed. |
| **Uninstall a component** | Backup first, then stop and remove. Data volumes stay unless you pass `--volumes`; files go to a recycle folder. |
| **bedolaga-bot** | The Remnawave Telegram bot and its web Cabinet, see [section 11](#11-bedolaga-bot-and-cabinet). |

### More tab

| Item | What it does |
|---|---|
| **Run full setup** | System update and Docker install in one progress view. |
| **Doctor (full diagnosis)** | A read-only report of the whole server, see [section 10](#10-doctor-and-dry-run). |
| **System check** | OS, root, disk, RAM, DNS, internet, clock, pending reboot, free ports, Docker state; tells you what to fix before you start. |
| **Toolkit: install & update** | Check for and install a new version (download, sha256 + syntax check, rollback copy, restart), roll back, set the update source, install to the system, toolkit information. |
| **View log** | Last lines of `/var/log/server-setup.log`. |
| **Display settings** | Colour theme, glyph test, mouse, dark/light. |

---

## 9. Domains and certificates

Wherever a certificate is needed (panel Nginx, node, panel domain change, panel install) the tool asks: **a domain** (recommended) or **this server's IP address**.

### How a domain certificate is validated

Up to version 2.5 domain certificates used TLS-ALPN on port 8443 only. Certificate authorities validate TLS-ALPN on port **443**, so that worked only if 443 reached 8443. Since 2.6.0 there are three modes:

| Mode | Behaviour |
|---|---|
| `auto` (default) | `http-01` on port **80** first. If port 80 is busy or the attempt fails, TLS-ALPN on 8443. Only one of the two ports has to be free. |
| `http` | `http-01` on port 80 only (needs `socat`). Supported by every CA and the most dependable. |
| `alpn` | The old behaviour: port 8443 only. |

- UFW: `auto` offers to open 80 and 8443, `http` only 80, `alpn` only 8443.
- Renewal repeats the method the certificate was issued with (acme.sh remembers it). To change the method of an existing certificate, issue it again.
- IP certificates ignore this setting (always `http-01` on port 80).
- Set it in **Domains & SSL → Validation method** or with `server-setup --acme-mode [auto|http|alpn]`. It is stored as `acme_mode` in `/etc/server-setup/main.conf`; the environment variable `ACME_MODE` takes precedence.
- *Not tested against a real CA.* If 8443 gave you trouble before, try `http` or `auto` and read the `--doctor` output.

### SSL for an IP address

Since January 2026 Let's Encrypt can issue certificates for **IP addresses**. With an IP:

| Topic | Behaviour |
|---|---|
| CA and profile | Let's Encrypt only, the `shortlived` profile (`--server letsencrypt --certificate-profile shortlived`). |
| Lifetime and renewal | About **6 days**; acme.sh renews every 3 to 4 days (`--days 3`, daily cron). Nginx or the node is reloaded after each renewal. |
| Validation | `http-01` on port **80** (with `socat`). Port 80 must stay free and open. UFW opens 80 and 443, not 8443. |
| Accepted IPs | Public IPv4 only; private and reserved ranges (10/8, 172.16/12, 192.168/16, 127/8, CGNAT, 169.254/16, ...) are refused. The IP is detected from the internet and can be edited; a NAT warning appears if the IP is not on a network card. |
| Old acme.sh | If it does not know `--certificate-profile`, `acme.sh --upgrade` is run first. |

**Panel Nginx with an IP.** Clients send no host name (SNI) for an IP, so the panel site becomes `default_server` and the "reject unknown host names" block is **removed**: anyone opening `https://IP/` sees the panel login page. OCSP stapling is removed too. Only **one** site can live on the bare IP; the subscription page, cabinet and webhook always need domains.

**Node with an IP.** The certificate in `/opt/remnanode/tls` carries the IP in its SAN; clients must connect to the IP itself so the name matches.

**Status.** *Domains & certificates* shows IP certificates as "IP cert (short-lived)" with days left (yellow under 1 day, red when expired).

---

## 10. Doctor and dry-run

### Doctor (`--doctor`)

A **read-only** report of the whole server. It changes nothing and prints no secrets. Every line is `[ OK ]`, `[WARN]` or `[FAIL]`, and every problem comes with the way to fix it.

| Section | What it checks |
|---|---|
| System | CPU load, memory and swap, disk and inodes, pending reboot, clock, failed units, out-of-memory kills in 7 days |
| Network | resolver, HTTPS to GitHub, public IPv4, IPv6 |
| Docker | daemon, compose plugin, stale apt source (404), valid `daemon.json`, container log size limits, dangling images |
| Containers | every container (unhealthy, crash loop, exited, restart count) and containers that should exist because their folder is installed |
| Nginx | `nginx -t` in the live container, site mode (protected / IP) |
| Certificates | days left for each certificate, renewal cron, cron service |
| Domain names | each domain's `A` record against this server's IP (panel, subscription, cabinet, webhook, node) |
| Firewall and ports | UFW active, SSH lock-out risk, public listeners, exposed databases or Docker API |
| Services | ssh, docker, fail2ban, crowdsec, cron, chrony |
| Logs | journal errors and failed SSH logins in the last 24 hours |
| Backups, alerts, secrets | age of the newest backup, timers, notification channel, mode 600 on secret files |

```bash
sudo server-setup --doctor            # on screen
sudo server-setup --doctor --save     # also writes /var/lib/server-setup/doctor-<time>.txt (no colours; safe to attach to a bug report)
sudo server-setup --doctor --offline  # skip the internet and DNS tests
```

Exit code: `0` all good, `1` warnings only, `2` problems (handy for cron or scripts). In the menu: **More → Doctor**. When you report a bug, include the output of `--doctor --save`.

### Dry-run (`--dry-run`)

A preview: **no step is executed**, steps are only listed.

```bash
sudo server-setup --dry-run              # the menu; install tasks only list their steps
sudo server-setup --dry-run --doctor     # read-only commands run normally
```

- Steps (Docker install, panel, Nginx + SSL, subscription, node, domains, system update, full setup) appear as `[dry-run] [3/8] ...  (not executed)`. Questions are still asked so you can see the path, but the "installed" summary and log following are skipped.
- Settings are not saved.
- System-changing commands (`apt-get`, `dpkg`, `systemctl start/stop/restart/enable`, `ufw`, `docker run/exec/compose up`, `sysctl -w`, `crontab`, `git clone`, user creation, reboot) only print when called outside a step; their read-only forms (`ufw status`, `docker ps`, `systemctl is-active`) run normally.
- In the **menu** only the install tasks are open (Update, Docker, Panel, Nginx, Subscription, Node, Domains, Full setup, System check, Doctor). Other items (SSH, UFW, keys, backup, bedolaga, ...) change settings directly and answer "no preview".
- On the **command line** only read-only commands work (`--status`, `--doctor`, `--exposure`, `--checklist`, `--list-backups`, `--verify`, ...). Any other command (for example `--restore`, `--update`) says it has no preview and does **nothing**.
- *Limitation:* plain file writes made outside a step (`cp`, `mv`, `sed -i`, `>`) are not guarded, which is why the menu is limited. The tool's own config and log folders may still be created. Dry-run does not replace testing on a VM.
- `SS_DRY=1` is the same as `--dry-run`.

---

## 11. bedolaga-bot and Cabinet

### bedolaga-bot (Manage → bedolaga-bot)

Installs and manages the [Remnawave bot](https://github.com/shoreshvan/Remnawave-Bot) next to the panel, following the same order you would use by hand. The badge shows `not installed`, `installed, not started`, `running` or another container state.

**Guided install**

1. **Prerequisites:** offers to install Docker (with compose) and git if missing.
2. **Clone:** default `https://github.com/shoreshvan/Remnawave-Bot.git` into `/opt/bedolaga-bot` (both can be changed; `https://` only). A non-empty folder that is not a clone is left untouched.
3. **Folders:** `./logs ./data ./data/backups ./data/referral_qr` with `chmod 755` and `chown 1000:1000` (plus `./uploads` and `./locales`, which compose mounts).
4. **`cp .env.example .env`:** only if `.env` does not exist; an existing file is never overwritten. Mode 600.
5. **Settings wizard** instead of `nano .env`: `BOT_TOKEN` (hidden input), `ADMIN_IDS`, `BOT_RUN_MODE`, `WEBHOOK_URL`, `WEBHOOK_PATH`, `WEBHOOK_SECRET_TOKEN` (generated), `WEB_API_*`, `REMNAWAVE_API_URL`, `REMNAWAVE_API_KEY`. Values are validated and secrets are never printed in full; keys the wizard does not know stay untouched.
6. **Start:** `docker compose -f docker-compose.local.yml up -d --build`, then offers the logs.

| Item | What it does |
|---|---|
| Status | Folder, git version, containers and a `/health` test (the token goes to curl through stdin). `--bedolaga` |
| Cabinet (web) | The web Cabinet submenu (below). |
| Edit .env by hand | Set, search, disable or reset any of the roughly 500 keys of `.env.example`, open an editor (invalid lines are checked) and restore from the last 10 `.env.bak-*`. Secret values are masked. |
| Start · stop · restart | Build and start, restart, **Apply .env changes**, stop, down. ⚠ `docker compose restart` does **not** re-read `.env`; after editing it use *Apply .env changes* (recreates the bot container). |
| Logs | Live follow, last 200 lines, bot service only. |
| Update | `git fetch` → show new commits → confirm → back up `.env` → `git pull --ff-only` → rebuild. Warns if the PostgreSQL volume is version 15 (run `make pg-upgrade` first). |
| Webhook & reverse proxy | What Telegram sees (`getWebhookInfo`), an Nginx block to copy, **Create the Nginx site for me** (certificate + server block in the panel's Nginx, tested before applying), local Web API test. |
| Backup | `.env` + `data` + `uploads` + `locales` and a `pg_dump` in `/var/lib/server-setup/bedolaga-backups` (mode 700/600). |
| Remove | Takes the containers down; data volumes are deleted only if you type `DELETE`. |

**Webhook and domain.** In webhook mode the bot uses its Web API server, bound to `127.0.0.1` only. Point a `hooks...` domain to this server, then *Create the Nginx site for me* gets the certificate, adds a server block (all paths to `remnawave_bot:PORT` on `remnawave-network`) to the panel's Nginx, tests it in a throw-away container and rebuilds Nginx only if the test passes (a few seconds of panel downtime). The sites are restored automatically if you reinstall the panel's Nginx.

**Security warning.** With `WEB_API_BIND=0.0.0.0` Docker bypasses UFW and the Web API becomes public. The wizard and the status page warn about this.

### Cabinet (Manage → bedolaga-bot → Cabinet)

Installs the [bedolaga-cabinet](https://github.com/BEDOLAGA-DEV/bedolaga-cabinet) web interface, **option B** of its documentation (build from source). Panel, bot and cabinet are all on **one server**; the panel's Nginx (`remnawave-nginx`) serves the cabinet files and forwards `/api/*` to the bot.

```
browser → remnawave-nginx → /api/* → remnawave_bot:8080
                          → /*     → /srv/cabinet   (static files)
```

| Step | What happens |
|---|---|
| Prerequisites | The bot must be installed (version ≥ v3.33.0). Docker and git are installed if missing. Warns when RAM is under 1.5 GB (the Node build needs memory). |
| Questions | Cabinet repository (default: the official one; **any `https://` URL, for example your own fork**), source folder (`/opt/bedolaga-cabinet`), served folder (`/srv/cabinet`), bot username (suggested from Telegram), name and logo, cabinet domain, whether the bot's mini-app button should open the cabinet. |
| 1 | `git clone` the cabinet repository |
| 2 | `cp .env.example .env`, then set `VITE_API_URL=/api`, `VITE_TELEGRAM_BOT_USERNAME`, `VITE_APP_NAME`, `VITE_APP_LOGO` |
| 3 | `docker compose build cabinet-frontend` (a few minutes) |
| 4 | `docker compose create` → `docker cp cabinet_frontend:/usr/share/nginx/html/. ./cabinet-dist/` → `docker compose rm -sf` |
| 5 | Copy `cabinet-dist` to `/srv/cabinet` (a non-empty folder not created by this tool is refused) |
| 6 | SSL certificate, server block in `nginx.conf`, certificate and `/srv/cabinet` mounts in compose, test in a throw-away container, rebuild Nginx |
| 7 | Bot `.env`: `CABINET_ENABLED=true`, `CABINET_URL`, `CABINET_ALLOWED_ORIGINS`, `CABINET_JWT_SECRET` (random, only if empty), optional `MINIAPP_CUSTOM_URL`; then the bot container is recreated |
| Finish | Live checks of `https://domain/` and `/api/cabinet/branding`, and a BotFather reminder |

**One manual step remains:** in @BotFather set *Bot Settings → Domain* to the cabinet domain, otherwise Telegram login does not work.

| Item | What it does |
|---|---|
| Status | Repository, version, published files and build time, VITE values, Nginx site and certificate expiry, the bot's `CABINET_*` (secrets masked), live check. 502/504 means the bot is down or not on `remnawave-network`; 404 means `CABINET_ENABLED` is off or the bot was not recreated after the `.env` change. `--cabinet` |
| Update & rebuild | `git pull --ff-only` and rebuild, or rebuild only. Published files are replaced only after a successful build. |
| Branding & bot username | Change VITE values and rebuild. |
| Nginx site & SSL | Create or change the site, print the block for another Nginx, remove the site. |
| Bot settings | Show `CABINET_*`, re-apply, new JWT secret (everyone is logged out). |
| Remove | Removes the server block, certificate and published files; the source folder only after confirmation. |

**Nginx change safety.** Every change sits between `# >>> server-setup bedolaga ... >>>` markers, `nginx.conf` and compose are copied first, the result is tested with `nginx -t` in a throw-away container, and the files are restored on failure. The bot address is resolved at request time (`resolver 127.0.0.11`), so if the bot container is down the panel's Nginx still starts and only `/api` returns 502.

---

## 12. Command-line reference

Run as `sudo server-setup <command>`. Commands work without a terminal (for cron and timers).

| Command | What it does |
|---|---|
| *(none)* | interactive menu |
| `--help` / `--version` | help / version |
| `--dry-run` | preview mode (with the menu or a read-only command) |
| `--doctor [--save] [--offline]` | read-only diagnosis; exit code 0/1/2 |
| `--acme-mode [auto\|http\|alpn]` | how domain certificates are validated (no argument: show) |
| `--install` | install the `server-setup` command |
| `--check-update` / `--self-update [--force] [--yes]` | check for / install a new version of the tool |
| `--set-update-url URL` | save the update source |
| `--set-update-token` | save the token of a private source (from stdin) |
| `--backup [--quiet] [--no-upload]` | back up now |
| `--list-backups` | list backups |
| `--verify [FILE\|latest] [--deep]` | verify a backup |
| `--restore FILE [--components ...] [--key-file F] --yes` | restore |
| `--prune-backups` | apply retention rules |
| `--status` | component status |
| `--check-updates` | check for new images |
| `--update [components] [--no-backup] [--no-rollback] --yes` | update components |
| `--rollback <component> --yes` | roll an image back |
| `--start` / `--stop` / `--restart` | control components |
| `--uninstall <component> [--volumes] [--no-backup] --yes` | remove a component |
| `--docker-prune` | Docker clean-up (weekly timer) |
| `--monitor-check` | run the checks (called by the timer) |
| `--monitor-test` | test Telegram message |
| `--security-score` | security score |
| `--exposure` | exposed-ports report |
| `--stats` | one-shot CPU / RAM / disk / network numbers |
| `--motd` | short summary for the login banner |
| `--torrent-block on\|off\|status` | torrent blocking |
| `--harden-kernel on\|off\|status` | kernel hardening |
| `--report [daily\|weekly] [--print]` | send or print a report |
| `--notify-test` | test every notification channel |
| `--speedtest` | speed, latency, MTU |
| `--latency` | ping, jitter and loss to the gateway and public resolvers |
| `--checklist` | security and speed checklist with live status |
| `--traffic` | this month's traffic |
| `--reality-check HOST[:PORT]` | check a Reality `dest` |
| `--fleet-status` | status table of the fleet |
| `--panel-nodes` | panel nodes (needs an API token) |
| `--bedolaga` | bedolaga-bot status |
| `--cabinet` | web cabinet status |

---

## 13. Files, paths and timers

| Path | What |
|---|---|
| `/usr/local/sbin/server-setup` | the installed command (link to the file below) |
| `/usr/local/lib/server-setup/server-setup.sh` | the installed script |
| `/var/log/server-setup.log` | full log |
| `~/.config/server-setup/ui.conf` | appearance settings |

**Settings and secrets**: `/etc/server-setup/` (folder 700, files 600): `backup.conf`, `backup.key`, `monitor.conf`, `notify.conf`, `main.conf`, `update.token`, `vpn.conf`, `panel-api.token`, `fleet.list`, `fleet_ed25519(.pub)`, `fail2ban.conf`, `crowdsec.conf`, `ssh.conf`, `tune.conf`, `bedolaga.conf`.

**State**: `/var/lib/server-setup/`: `monitor.state`, `monitor.log`, `backup.last`, `script-backups/`, `h2/` (change-guard files and allow-list), `rollback/`, `removed/` (recycle folder), `docker-stale-repos/`, `doctor-*.txt`.

**Applications**: `/opt/remnawave` (panel), `/opt/remnawave/nginx`, `/opt/remnawave/subscription`, `/opt/remnanode` (node, `tls/`), `/opt/selfsteal` (cover site), `/opt/bedolaga-bot`, `/opt/bedolaga-cabinet`, `/srv/cabinet`. **Backups**: `/var/backups/server-setup`, `/var/lib/server-setup/bedolaga-backups`.

**systemd timers** (only when you enable them): `server-setup-backup`, `server-setup-monitor`, `server-setup-report`, `server-setup-reboot` and the weekly Docker clean-up.

**System files the tool writes** (each separate and removable): `/etc/sysctl.d/99-server-setup-capacity.conf`, `96-server-setup-ipv6.conf`, `98-server-setup-hardening.conf`, `99-zz-server-setup-tune.conf`, `/etc/systemd/system.conf.d/90-server-setup-limits.conf`, `/etc/security/limits.d/90-server-setup.conf`, `/etc/systemd/resolved.conf.d/90-server-setup.conf`, `/etc/default/zramswap`, `/etc/fail2ban/filter.d/server-setup-panel.conf`, `/etc/fail2ban/jail.d/server-setup-panel.local`, `/etc/fail2ban/jail.d/zz-server-setup-custom.local`, `/etc/ssh/sshd_config.d/00-manual-server-setup.conf`, `/etc/ssh/sshd_config.d/01-server-setup-2fa.conf`, `/etc/crowdsec/parsers/s02-enrich/server-setup-whitelist.yaml`, `/etc/crowdsec/acquis.d/server-setup-*.yaml`, `/etc/update-motd.d/99-server-setup`.

---

## 14. Environment variables

| Variable | Effect |
|---|---|
| `NO_COLOR=1` | turn colour off |
| `SERVER_SETUP_ASCII=1` | ASCII symbols only (plain terminals) |
| `SERVER_SETUP_BG=light\|dark` | force a light or dark background instead of auto-detection |
| `SS_BASE`, `SS_TOKEN` | `install.sh` only: update source and token |
| `ACME_MODE=auto\|http\|alpn` | domain certificate validation method (overrides the saved setting) |
| `SS_DRY=1` | same as `--dry-run` |
| `DR_OFFLINE=1` | same as `--doctor --offline` |
| `SERVER_SETUP_LOG`, `SERVER_SETUP_ETC`, `SERVER_SETUP_STATE`, `SERVER_SETUP_LIB`, `SERVER_SETUP_BIN`, `SERVER_SETUP_UNITS`, `SERVER_SETUP_RUN` | relocate paths (for tests or non-standard installs) |

---

## 15. Security of the tool itself

- **Secrets:** tokens (GitHub, Telegram, panel API, webhooks, SMTP) live in `/etc/server-setup` with mode 600 and reach `curl` through stdin or a file; they do not appear in `ps` or shell history.
- **Make the GitHub token read-only and limited to this one repository.** If it leaks, revoke it on GitHub immediately.
- **Telegram token leaked?** Replace it in BotFather with `/revoke` and enter it again in the tool. Never paste full `curl` output that contains a token into a chat or forum.
- **Fleet key:** created only for this tool. If you "forget" a server, its public key stays on that server; remove it from `authorized_keys` there to cut access.
- **Backups contain panel secrets and keys.** Turn encryption on and keep the key separately.
- **Running a downloaded script with `| bash`:** read it first, or save it and run it afterwards.

---

## 16. Troubleshooting

**I locked myself out (SSH or firewall).** If you did not confirm, the rollback timer restores the previous settings after a few minutes; wait. Worst case, log in through the provider's web console (VNC/KVM): `ufw disable`, and restore the `.bak-*` files next to the SSH files. If the host has a cloud firewall, open the new SSH port there too.

**An update stalls.** The tool answers dpkg and `needrestart` questions automatically and closes stdin. It waits only when a program really holds the apt locks (up to 5 minutes). To see the holder: `fuser -v /var/lib/dpkg/lock-frontend`.

**Telegram sends nothing.**
1. Is the token right? (The tool calls `getMe` and shows the @username.)
2. Did you send `/start` to that bot? For a channel the bot must be an admin and you must post a message.
3. `{"ok":true,"result":[]}` means the bot has received nothing yet, or you opened a different bot. The API URL must have `bot` before the token (`/bot<TOKEN>/getMe`).
4. If a webhook is set, `getUpdates` does not work; the tool detects this.

**`CHECKSUM MISMATCH` during install.** `server-setup.sh.sha256` does not match the file: run `./release.sh X.Y.Z` on your computer and push both files. If GitHub serves a stale cache, wait a few minutes.

**`Download failed` on a private repository.** No token, a token without *Contents: Read-only*, or a token limited to another repository.

**A certificate is not issued.** For a domain: the `A` record must point to this server and at least one of ports **80** or **8443** must be open and free (the default `auto` tries 80 first; the CA reaches only 80 and 443 from outside). If 8443 gets stuck: `sudo server-setup --acme-mode http`. For an IP: port **80** must be open and free (UFW and the cloud firewall). Run `sudo server-setup --doctor` first: it shows DNS, ports, UFW and the renewal cron together.

**The panel cannot reach the database after a reinstall.** The old volume holds the old password; remove the volume with `--volumes` when uninstalling, or restore the previous `.env` (`.bak`).

**A node shows `DISCONNECTED` in the panel.** The node API port (usually 2222) must be open **only for the panel IP**: run `ufw status` on the node. If the panel IP changed: *Reachability & migration → Change the panel IP*. Use *Port reachability* to check that the port is open from outside.

**Broken symbols.** Use a monospace font with Unicode coverage (JetBrains Mono, Cascadia, Fira Code), or set `SERVER_SETUP_ASCII=1`.

**`server-setup` is not found.** Run `sudo bash server-setup.sh --install` (or *More → Toolkit → Install to the system*).

**A timer does not run.** `systemctl list-timers 'server-setup-*'` and `journalctl -u server-setup-monitor.service -n 50`.

---

## 17. Honest limitations

- **Tests ran on simulations.** Thousands of automated checks ran against fake tools (fake `docker`, `ufw`, `acme.sh`, ...), not on a real server. Try the tool on a test VM and run `shellcheck` before using it on a sensitive server.
- **Most environment-dependent parts:** remote fleet management over SSH, preparing a remote node, the panel API (paths vary between versions), CrowdSec, the internet reachability check (depends on check-host.net) and the Selfsteal template with Nginx in Docker.
- **Speed profiles** only set common, well-known kernel values. Real improvement depends on the route, the data centre and the protocol; measure with the latency monitor and the speed test before and after. No setting replaces choosing a data centre close to your users.
- **Manual SSH / UFW / Fail2ban / CrowdSec menus** validate each change and roll back on error, but option names and the output of `cscli`, `ufw` and `fail2ban-client` differ slightly between versions.
- **bedolaga-bot and Cabinet** were not tested on real Docker or a real server (only with fake git, docker and curl). Domain, DNS, certificate and the webhook vhost need your attention; the BotFather domain is manual. The default repository is your fork (`shoreshvan`); the upstream one is `BEDOLAGA-DEV/remnawave-bedolaga-telegram-bot` and its keys or compose files may differ. Building the Cabinet on a low-memory server can fail.
- **IP certificates (Let's Encrypt short-lived)** were tested only with a fake acme.sh. A 6-day lifetime means a long cron outage or a closed port 80 can end in an expired certificate.
- **Domain validation modes `auto` / `http`** are untested against a real CA. They assume port 80 is reachable from the internet and not blocked by a firewall or the provider.
- **Doctor and dry-run** were tested with fake commands only. Doctor's verdicts depend on the output of system tools (`ss`, `docker ps`, `systemctl`) and a line may be graded wrongly on another distribution or version. Dry-run contains the usual state-changing commands, not every file write.
- **Torrent blocking** works by string matching and cannot see encrypted traffic.
- **Debian / Ubuntu only** for most features.
- **Connections and other checks** use general default thresholds; tune them for your own traffic.
- **Nothing replaces an off-site backup and knowing what you are doing.**

---

## 18. FAQ

**Does it update by itself?** No. Only when you run `--self-update` or use the menu. (OS security updates are separate and off by default.)

**Can I use it without Remnawave?** Yes. The System, Security, Backup, Monitor and More tabs are independent. Remnawave features need a panel or node to be installed.

**Can I switch to another repository?** Yes: `server-setup --set-update-url ...` and `--set-update-token`.

**How do I update many servers at once?** **Remnawave → Servers (fleet) → Update all servers.**

**Same settings on several servers?** Settings are per server (`/etc/server-setup`). To share them, copy `monitor.conf` or `notify.conf` yourself.

**Which file did the tool change?** See [Files, paths and timers](#13-files-paths-and-timers) and the `.bak-<time>` files next to each changed file.

---

## 19. For developers

The code is split into modules between `#<<MODULE:name>>` and `#<<END:name>>` markers inside the single file. Adding a feature takes three steps:

```bash
# 1) the work function
task_myfeature() { section "Title"; steps_begin 2; run "Step one" cmd1; run "Step two" cmd2; finish $?; }

# 2) put it in the menu (a new tab is created automatically)
#    register_task "Tab" id "Label" "tip1;tip2;tip3" function [badge_function] [pause 1|0]
register_module_myfeature() {
  register_task "System" myfeature "My feature" "what it does;how;limits" task_myfeature
  # 3) optional: a command-line flag
  register_cli --my-cmd cli_myfeature "one line of help"
}
```

Ready-made helpers: `sub_menu`, `choose`, `ask_line` / `ask_secret` / `confirm`, `cfg_get` / `cfg_set` / `cfg_del` (key=value settings), `run` (one step with progress), `pm_install`, `safety_arm` / `safety_disarm` (rollback timer), `h2_guard_begin` … `h2_guard_confirm` for risky changes, and `mon_report` / `mon_event` / `notify_all` for notifications.

Before releasing: `bash -n server-setup.sh`, `shellcheck -S warning server-setup.sh`, then `./release.sh X.Y.Z`. Release notes for every version are in [`RELEASE_NOTES.md`](RELEASE_NOTES.md).

---

<div align="center">

Server Setup Toolkit · English &nbsp;|&nbsp; [فارسی](README.fa.md)

</div>
