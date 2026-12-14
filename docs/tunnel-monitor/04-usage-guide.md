# How-to & usage guide

[← Hub](README.md)

## Finding the app

Tunnel Monitor is a **menu bar app** (`LSUIElement`): no Dock icon by default. Look for a small **colored circle** on the right side of the menu bar.

Enable **Show Dock icon** in Settings if you prefer a Dock presence.

---

## Menu bar popover

Click the menu bar dot to open the status window.

![Healthy tunnel — menu bar popover](images/menu-popover-healthy.png)

*Example: tunnel UP, HEALTHY diagnosis, checks green, gateway dedup reachable, spoke policy route through the tunnel. Check details are redacted.*

### Header

| Element | Meaning |
|---------|---------|
| Colored dot | Traffic light (red/yellow/green) — same thresholds as before |
| Headline | Site summary (below), not a blunt "Tunnel DOWN" when the remote site is offline |
| Three lines | Home site / Remote site / VPN tunnel |
| Diagnosis caption | Human-readable `diagnosis` (e.g. HEALTHY, DDNS DRIFT) |
| Down duration | Shown when red; from `down_since` or alert timestamp |
| Last check | `timestamp` from `state.json` |
| UP / DOWN badge | `alert_state` |

### Site summary (1.9.1)

Derived from **raw checks** only (`our_internet`, `tunnel`, `remote_wan`, `dns.match`) — never from `diagnosis`. Optional `site_summary` in `state.json`; the app derives the same lines if the block is missing.

| Line | Values |
|------|--------|
| Home site | Online / Offline |
| Remote site | Online (tunnel or remote WAN ok); Offline (home online, both fail, DNS matches); Unknown (home offline, or both fail with DNS mismatch) |
| VPN tunnel | Up / Down / Unknown (Unknown when home is offline) |

Headline (first match): Home internet offline → Remote site offline (detail: power or internet) → VPN tunnel down (only if remote is Online) → Remote status unknown → Tunnel UP.

Display only: does not change diagnosis, thresholds, emails, or banners. When the tunnel is down, hub Gateway add-ons keep reporting; spoke (remote) rows show **unknown**.

### Checks

| Row | Source |
|-----|--------|
| Tunnel | `checks.tunnel` → `REMOTE_LAN_IP` |
| Remote WAN | `checks.remote_wan` |
| Our internet | `checks.our_internet` (1.1.1.1) |
| DNS | `checks.dns` match vs expected |
| Failure count | Increments each unhealthy cycle until recovery |

### Gateway add-ons (1.9.1)

One card. Headings come from `HUB_GATEWAY_LABEL` and `SPOKE_GATEWAY_LABEL`.

| Row | Meaning |
|-----|---------|
| Hub tunnel monitor | Timer active or not, last `N:UP` / `N:DOWN` |
| Home WAN answers ping | Spoke ping of hub WAN from spoke config (`REMOTE_WAN_IP` / `REMOTE_DDNS`; quotes stripped) — not a firewall-rule proof |
| Spoke tunnel monitor | Timer active, last result, last run time |
| Policy route check | Checker installed, last policy-state line (`SPOKE_POLICY_LABEL`) |
| Apple TV failover | Path from `failover.sh status` on the spoke: normal (VPN) or Tailscale |

When mode is `tailscale`, the menubar turns **yellow**, Issues lists **Apple TVs on Tailscale failover**, and a banner reads **Tailscale failover active**. This is advisory only (display; does not change `diagnosis` or email). Status is read over spoke SSH — set `SPOKE_HOST` to a reachable address (LAN or Tailscale IP) so the row stays current during failover.

Unreadable fields show **unknown**. Dedup logic is unchanged; this card is display only.

### Spoke policy route (advisories)

When `SPOKE_POLICY_ENABLED` is true, policy-route **advisories** still appear in Issues. They do not change `diagnosis` and they do not send email. A healthy tunnel with an advisory is yellow.

| State line | Card |
|------------|------|
| `0:UP` | Green — source prefix is routed through the tunnel |
| `N:UP` with N ≠ 0 | Yellow — recent failures, currently up |
| `N:DOWN` | Red — traffic is not using the tunnel |
| file missing | Gray — checker is not installed |

**Install Checker** (`sudo tunnel-check --spoke-install-checker`) copies `spoke-policy-check.sh` to the spoke, enables a 5-minute systemd timer, and writes `/data/tunnel-monitor/policy-state`. Set `SPOKE_POLICY_SOURCE_CIDR` first (Setup → **Policy source prefix**). Authorize the Mac's SSH key on the spoke once; **Spoke SSH Test** checks that login. Re-run **Install Checker** after a gateway firmware update if the timer was wiped.

### VPN speed (1.6.0)

Shown only when an optional speed check is installed on this Mac (it writes `/opt/tunnel-monitor/speed.json` and creates the trigger file `/opt/tunnel-monitor/speed-request`). The card is informational: it never changes the traffic light, `diagnosis`, email, or the widget.

| Line | Meaning |
|------|---------|
| `Down X Mbps · Up Y Mbps · RTT Z ms · <time>` | Last result. Down = hub to spoke, up = spoke to hub |
| `(older than 12 h)` | The last result is stale (gray dot) |
| `Last test failed · <time>` | The check could not measure; the reason is shown below (yellow dot) |
| Small text | Method: `iperf3, router to router`, or `SSH copy (lower bound)` |

**Run speed test now** writes the current time into `speed-request`. No admin password: the speed check's LaunchDaemon watches that file and runs the test as root. The card shows **Test requested…** until a new result arrives (about a minute) or 10 minutes pass. If the file is missing or not writable, the popover says the speed check is not installed. A test loads the tunnel for a few seconds per direction.

### Actions

| Button | Behavior |
|--------|----------|
| **Setup…** | Opens **Configuration** window |
| **Force Check** | `launchctl kickstart` system daemon (admin) |
| **Test Notify** | Runs `tunnel-check --test-notify` |
| **Test Email** | Runs `tunnel-check --test-email` |
| **Tail Log** | Opens Terminal `tail -f` on `monitor.log` |
| **Edit Config** | Terminal `sudo -e config.env` (async; status line in popover) |
| **SSH Test** | Admin `tunnel-check --ssh-test` |
| **Spoke SSH Test** | Admin `tunnel-check --spoke-test` |
| **Install Checker** | Admin install of the spoke policy-state writer |
| **Reset State** | Admin reset alert latch to UP |
| **Copy SSH Auth Cmd** | Builds `authorized_keys` one-liner to clipboard |
| **Reveal** | Finder reveals `state.json` |

Action results in the popover appear as **inline caption text** (not modal alerts). The dashboard window can show alert dialogs for some actions.

### Footer

- **Launch at login** — `SMAppService` toggle.
- **Quit** — exits the app (daemon keeps running).

---

## Configuration window

| How to open | |
|-------------|--|
| **Setup…** from popover | |
| First launch if setup not completed | |
| Dashboard auto-prompt (once) if wizard not completed | |

Sections match [03-setup-installation.md](03-setup-installation.md). **Save** prompts for admin password. **Configure later** closes without saving.

---

## Dashboard window

| How to open | |
|-------------|--|
| **Settings → Open Dashboard Now** | |
| Enable **Open dashboard at launch** | |
| Re-open app from Finder when no windows visible | |

Same content as the popover with a navigation title (**Tunnel Monitor** or branded title from `Info.plist`). Use when you want a resizable window.

*Screenshot: optional; content matches the menu popover layout.*

---

## Settings

Open via the app menu when the Dock icon is enabled, or standard **Settings…** entry when available.

| Control | Effect |
|---------|--------|
| Show menu bar icon | Hides/shows menu bar extra |
| Show Dock icon | Accessory vs regular activation policy |
| Open dashboard at launch | Opens dashboard on startup |
| Poll state.json every | 5 / 15 / 30 seconds (UI only) |
| Sync status to App Group | Widget snapshot (Xcode build with widget) |
| Open Dashboard Now | Requests dashboard window |

| About | Shows `state.json` path and LaunchDaemon label |

*Screenshot: capture from **Tunnel Monitor → Settings** on your Mac if documenting locally.*

---

## Operator CLI (advanced)

```bash
tunnel-check
tunnel-check --test-email
tunnel-check --test-notify
sudo tunnel-check --check-now
sudo tunnel-check --reset
sudo tunnel-check --ssh-test
```

See [../../mac/README.md](../../mac/README.md).

---

## Common tasks

### Confirm monitoring is running

```bash
sudo launchctl print system/com.example.tunnel-monitor | grep state
cat /opt/tunnel-monitor/state.json | jq .
tail -20 /opt/tunnel-monitor/monitor.log
```

### After changing No-IP or remote WAN IP

1. Update `REMOTE_WAN_IP` and `REMOTE_DDNS` in Configuration or `config.env` (or keep `REMOTE_WAN_IP_FILE` fresh from your external updater).
2. **Force Check** from the app.
3. Verify DNS row green in popover.

### Silence duplicate emails

Ensure gateway monitor is deployed and **SSH Test** passes; dedup suppresses Mac email when gateway already reports DOWN.

---

## Next step

[05-troubleshooting.md](05-troubleshooting.md)
