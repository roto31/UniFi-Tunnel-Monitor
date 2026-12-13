# Setup & installation

[← Hub](README.md)

## Prerequisites

- macOS 14 (Sonoma) or later for the menu bar app (dashboard + optional widget).
- macOS 12+ for the LaunchDaemon scripts.
- Homebrew `jq` (installer can install it).
- SMTP account with submission on port 587 (iCloud, Gmail app password, etc.).
- Optional: sibling gateway monitor for email dedup ([../architecture.md](../architecture.md)).

Replace placeholders below with values from [../../PLACEHOLDERS.md](../../PLACEHOLDERS.md).

---

## Installation paths

### Path A — Recommended (signed `.pkg`)

1. Download `Tunnel-Monitor-<version>.pkg` from [Releases](https://github.com/roto31/UniFi-Tunnel-Monitor/releases).
2. Run the installer (admin password).
3. Open `/Applications/Tunnel Monitor.app`.
4. On first launch, complete the guided **Configuration** pane (info popovers + GitHub/wiki links), then the optional **No-IP** pane (Skip is OK).
5. Later: **Setup…** reopens config; **No-IP…** reopens the updater pane. Menu bar: **Copy SSH Auth Cmd**, **SSH Test**, **Test Email**, **Test Notify**, **Force Check**.

Installed artifacts:

| Path | Purpose |
|------|---------|
| `/Applications/Tunnel Monitor.app` | Menu bar GUI |
| `/opt/tunnel-monitor/` | Daemon scripts, `config.env`, `state.json` |
| `/opt/tunnel-monitor/noip-updater/` | Optional No-IP far-end updater (1.8.0+) |
| `/opt/tunnel-monitor/lib/walkthrough.sh` | TTY guided prompts for `install.sh` (1.9.0+) |
| `/Library/LaunchDaemons/com.example.tunnel-monitor.plist` | 5-minute interval (label may vary in your build) |
| `/usr/local/bin/tunnel-check` | Operator CLI |

Re-running the pkg is safe; `config.env` and `state.json` are preserved.

### Path B — Developer (`install.sh`)

```bash
git clone https://github.com/roto31/UniFi-Tunnel-Monitor.git
cd UniFi-Tunnel-Monitor/mac   # or repo root per your layout
sudo bash install.sh          # TTY walkthrough fills REPLACE_WITH_* when present
# sudo bash install.sh --no-prompt   # skip prompts
tunnel-check --test-email
sudo bash verify.sh
```

Build the GUI: `bash build/build-app.sh` then copy `build/dist/Tunnel Monitor.app` to `/Applications/`.

Gateway / wan-guard / spoke deploy scripts also support the same TTY walkthrough (`--no-prompt` to skip).

---

## Configuration window

Open via **Setup…** in the menu bar popover, or automatically on first launch. Each section shows the script/config path it writes, clickable GitHub/wiki links, and an **info** popover per field (where to obtain the value). Saving requires an **administrator password** (writes `config.env` as `root:wheel` mode `0600`). **Configure later** advances to the optional No-IP pane on first run.

### No-IP pane (optional)

First-run step two (or **No-IP…** later). Runs `zsh /opt/tunnel-monitor/noip-updater/noip-mac.zsh install --non-interactive` with secrets on **stdin** only. Keys stay under `~/Library/Application Support/noip-farend/`. **Skip** is always allowed.

### SMTP

![SMTP section of Configuration window](images/setup-smtp.png)

*Configuration window — SMTP section. Empty required fields show a red border until filled.*

| Key | Label | Notes |
|-----|-------|-------|
| `SMTP_SERVER` | SMTP server | e.g. `smtp.mail.me.com` |
| `SMTP_PORT` | SMTP port | Default `587` |
| `SMTP_USER` | SMTP username | Often your email address |
| `SMTP_PASSWORD` | App-specific password | Not your account login password |
| `ALERT_FROM` | From address | Many providers require match to `SMTP_USER` |
| `ALERT_TO` | Alert recipient | Where down/recovery emails go |

### Tunnel topology

![Tunnel topology section](images/setup-topology.png)

| Key | Label | Notes |
|-----|-------|-------|
| `REMOTE_LAN_IP` | Remote LAN gateway | Pinged **over the tunnel** |
| `REMOTE_WAN_IP` | Remote public IP (expected) | Pinged on the internet; fallback when the optional IP file is unused |
| `REMOTE_DDNS` | DDNS hostname | Must resolve to `REMOTE_WAN_IP` when healthy |

### Optional remote WAN IP file

<a id="optional-remote-wan-ip-file"></a>

When the far site’s ISP changes the public address often, point the Mac monitor
at a **data file** written by a DDNS updater. The signed `.pkg` (1.8.0+) ships
an optional [No-IP far-end updater](../../mac/noip-updater/README.md) under
`/opt/tunnel-monitor/noip-updater/` that writes `current-ip` for this purpose
(run `install` yourself; keys stay in your home folder):

| Key | Default | Notes |
|-----|---------|-------|
| `REMOTE_WAN_IP_FILE` | unset | Absolute path to a one-line public IPv4. Symlinks, missing, stale, private, or CGNAT → keep `REMOTE_WAN_IP` and log a warning. Never sourced. |
| `REMOTE_WAN_IP_MAX_MIN` | `15` | Max age in minutes for the file to count as fresh |

The LaunchDaemon runs as **root**, so use an expanded absolute path (not
`$HOME`). Setup → Save **merges** into `config.env` and keeps these keys if you
add them by hand.

```bash
# After: zsh /opt/tunnel-monitor/noip-updater/noip-mac.zsh install
REMOTE_WAN_IP_FILE="/Users/REPLACE_WITH_MAC_USERNAME/Library/Application Support/noip-farend/current-ip"
# REMOTE_WAN_IP_MAX_MIN=15
```

Wiki: [No-IP far-end updater](https://github.com/roto31/UniFi-Tunnel-Monitor/wiki/No-IP-Far-End-Updater).

### Gateway SSH (dedup)

![Gateway SSH section](images/setup-ssh-dedup.png)

| Key | Label | Default | Notes |
|-----|-------|---------|-------|
| `UDR7_HOST` | Gateway LAN IP (SSH) | `192.168.1.1` | UniFi hub running sibling monitor |
| `UDR7_USER` | SSH user | `root` | |
| `UDR7_KEY` | SSH private key path | `/opt/tunnel-monitor/.ssh/id_ed25519` | Created on install if missing |
| `UDR7_STATE_PATH` | Remote state file path | `/data/tunnel-monitor/state` | Format `N:UP` / `N:DOWN` |

Sanitized public builds may label this section **Router dedup** in the UI via `Info.plist`; keys remain `UDR7_*` or `ROUTER_*` in `config.env`.

### Spoke policy route (optional)

Off by default. When enabled, the Mac SSHs to the spoke only after the tunnel ping succeeds.

| Key | Label | Default | Notes |
|-----|-------|---------|-------|
| `SPOKE_POLICY_ENABLED` | Watch spoke policy route | `false` | Advisories are UI and one banner. No email. |
| `SPOKE_HOST` | Spoke gateway IP | | LAN address reachable through the tunnel |
| `SPOKE_USER` | Spoke SSH user | `root` | |
| `SPOKE_KEY` | Spoke SSH key path | `/opt/tunnel-monitor/.ssh/id_ed25519` | Same key as router dedup |
| `SPOKE_POLICY_STATE_PATH` | Policy-state path | `/data/tunnel-monitor/policy-state` | Written by the spoke checker |
| `SPOKE_POLICY_LABEL` | Policy route label | `Spoke policy route` | Menu card title |
| `SPOKE_POLICY_SOURCE_CIDR` | Policy source prefix | | IPv4 prefix the route sends through the tunnel. Required by **Install Checker**. |

### Gateway add-ons (1.9.1)

One status card replaces the separate hub-dedup, spoke-policy, and remote-monitor cards. Reads only. A failed read is **unknown**, never a false DOWN, and never changes diagnosis or email.

| Key | Default | Notes |
|-----|---------|-------|
| `HUB_GATEWAY_LABEL` | `Hub gateway` | Heading for hub rows. Set a site name on a private install. |
| `SPOKE_GATEWAY_LABEL` | `Spoke gateway` | Heading for spoke rows. |
| `SPOKE_MONITOR_ENABLED` | `false` | Also read the spoke gateway's own `tunnel-monitor.timer` / state. |

The hub WAN ping row is **home WAN answers ping**: the spoke pings the hub WAN name or address already in the **spoke** `config.env`. That does not prove a firewall rule exists. The hub gateway should allow IPv4 echo request from External to Gateway so the spoke can tell a tunnel outage from a hub internet outage.

Upgrades merge missing keys into an existing `config.env` and do not overwrite filled values. A configured install (readable `state.json`) skips first-run setup and No-IP screens.

### Tuning & notifications

![Tuning section](images/setup-tuning.png)

| Key | Label | Default | Notes |
|-----|-------|---------|-------|
| `SUBJECT_PREFIX` | Email subject prefix | `[MAC]` | |
| `FAILURE_THRESHOLD` | Consecutive failures before alert | `3` | × 5 min cycle ≈ 15 minutes |
| `PING_COUNT` | Pings per check | `3` | |
| `PING_TIMEOUT` | Ping timeout (seconds) | `2` | |
| `NOTIFY_SOUND_DOWN` | Banner sound (down) | `Glass` | Name under `/System/Library/Sounds/` |
| `NOTIFY_SOUND_RECOVERY` | Banner sound (recovery) | `Hero` | |

---

## Example configurations

### iCloud SMTP + OpenVPN site

```bash
SMTP_SERVER="smtp.mail.me.com"
SMTP_PORT="587"
SMTP_USER="you@icloud.com"
SMTP_PASSWORD="<app-specific-password>"
ALERT_FROM="you@icloud.com"
ALERT_TO="alerts@example.com"
REMOTE_LAN_IP="192.168.0.1"
REMOTE_WAN_IP="203.0.113.50"
REMOTE_DDNS="remote.example.ddns.net"
```

### Minimal (no gateway dedup)

Leave gateway SSH defaults only if the hub has no sibling monitor. The Mac will email on its own for every outage (no suppress when gateway already alerted).

---

## Manual `config.env` editing

**Edit Config** in the app opens Terminal with `sudo -e /opt/tunnel-monitor/config.env`. Alternatively:

```bash
sudo vi /opt/tunnel-monitor/config.env
sudo launchctl kickstart -k system/com.example.tunnel-monitor
```

---

## Notifications permission

The daemon uses `osascript` for banners. Grant notifications for **Script Editor** or the entry macOS shows under **System Settings → Notifications** after the first test.

---

## Next step

[04-usage-guide.md](04-usage-guide.md) — screens and daily operations.
