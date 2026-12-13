# Troubleshooting

[← Hub](README.md)

## Quick diagnostics

```bash
# Daemon loaded?
sudo launchctl print system/com.example.tunnel-monitor 2>&1 | head -20

# Last state
tunnel-check
jq . /opt/tunnel-monitor/state.json

# Recent log
tail -50 /opt/tunnel-monitor/monitor.log
```

From the app: **Force Check**, then read the site summary headline, three lines, and the diagnosis caption.

The **headline** comes from raw checks (`site_summary`), not from `diagnosis`. A remote power/internet outage shows **Remote site offline**, even if diagnosis is `ROUTER_UNREACHABLE` or `DDNS_DRIFT`. Traffic-light colors and alert emails still follow `diagnosis` / thresholds.

---

## Diagnosis codes (`state.json` → `diagnosis`)

Aligned with `monitor.sh` `diagnose` (first match wins).

| Code | Meaning | Email alert? |
|------|---------|--------------|
| `HEALTHY` | Tunnel ping OK | No (recovery if was DOWN) |
| `OUR_INTERNET_DOWN` | Mac has no internet (1.1.1.1) | No; counter frozen |
| `UDR7_UNREACHABLE` / `ROUTER_UNREACHABLE` | Cannot SSH to gateway for dedup | Yes (Mac leads) |
| `DISAGREEMENT` | Gateway says `0:UP`, Mac sees tunnel down | Yes |
| `DDNS_DRIFT` | DDNS does not match `REMOTE_WAN_IP` | Yes after threshold |
| `REMOTE_INTERNET_DOWN` | Remote WAN ping fails, DNS OK | Yes after threshold |
| `TUNNEL_DOWN` | Tunnel down, WAN/DNS look OK | Yes after threshold |

The diagnosis caption in the GUI still uses these codes. The prominent headline is site summary (Home / Remote / VPN).

**Threshold:** `failure_count` must reach `FAILURE_THRESHOLD` (default 3) with `alert_state` UP before the first down alert. Each daemon cycle is five minutes.

---

## Advisories (UI only)

<a id="advisories-ui-only"></a>

Advisories never change `diagnosis` and never send email. Unknown codes still
decode in the app (yellow + raw string).

| Code | Meaning | Operator action |
|------|---------|-----------------|
| `SPOKE_UNREACHABLE` | Spoke SSH failed while tunnel up | Spoke SSH Test / authorize key |
| `SPOKE_POLICY_MISSING` | Policy-state file not installed | Install Checker |
| `SPOKE_POLICY_DOWN` | Spoke policy route broken | Fix spoke policy routing |
| `SPOKE_POLICY_DEGRADED` | Spoke recovering | Wait for `0:UP` |
| `REMOTE_WAN_IP_STALE` | Spoke observed WAN ≠ `REMOTE_WAN_IP` | Update expected IP / DDNS |
| `REMOTE_DDNS_STALE` | Spoke observed WAN ≠ DDNS | Update DDNS record |
| `TARGET_ROUTED_VIA_VPN` | Tunnel target routed via `ipsec*` / `utun*` / `ppp*` on **this Mac** | Disconnect or exclude the far LAN from the third-party VPN; one banner per occurrence (`route.advisory`) |

False “tunnel down” with a healthy gateway often means a consumer VPN on the Mac
captured the default route. Check `route -n get REMOTE_LAN_IP`.

Gateway add-ons **unknown** means the Mac could not read that row (SSH, timer, or ping target). It is not a DOWN diagnosis. “Home WAN answers ping: no” means the spoke could not ping the hub WAN already in spoke config — allow IPv4 echo request External to Gateway on the hub if you want that check.

---

## Email not sent but banner appeared

- **Dedup:** Gateway monitor already in DOWN state — email suppressed, banner still fires.
- **OUR_INTERNET_DOWN:** No email until internet returns.
- Check `monitor.log` for `DEDUP:` or `send-email` errors.
- Verify `SMTP_*` and app-specific password in `config.env`.

---

## No banner notifications

1. Run **Test Notify** from the app.
2. **System Settings → Notifications** — enable for Script Editor / osascript.
3. Confirm `NOTIFY_SOUND_*` names exist in `/System/Library/Sounds/`.

---

## SSH / dedup issues

| Symptom | Steps |
|---------|--------|
| Dedup always unreachable | **SSH Test** (admin prompt) or `sudo tunnel-check --ssh-test`; run **Copy SSH Auth Cmd** once; verify `ROUTER_HOST` or `UDR7_HOST` is the gateway LAN IP |
| Permission denied | Run as root (`sudo` / in-app admin prompt). Key path `ROUTER_KEY`/`UDR7_KEY` mode `600`; pubkey on gateway `authorized_keys` |
| Wrong state path | Match `ROUTER_STATE_PATH`/`UDR7_STATE_PATH` to gateway monitor (`/data/tunnel-monitor/state`) |

## Spoke policy route

| Symptom | Steps |
|---------|--------|
| Spoke unreachable | **Spoke SSH Test**. Authorize the monitor public key in the spoke `root` `authorized_keys`. This is the spoke console SSH user, not the UniFi device-SSH username. |
| Not installed on spoke | Set `SPOKE_POLICY_SOURCE_CIDR`, then **Install Checker**. The Mac only reads `/data/tunnel-monitor/policy-state`; it does not create that file until the checker is installed. |
| Card stays yellow after install | The checker counts failures. `N:UP` with N ≠ 0 clears on the next successful write (`0:UP`). |
| Route exists in UniFi but the card is red | The checker looks for that source prefix in the gateway policy-routing ipset and a tunnel routing table (`tun`, `vtun`, `vti`, or `wg`). A kill-switch blackhole table is DOWN. |
| Checker gone after firmware | **Install Checker** again. UniFi can wipe `/etc/systemd/system`. The script under `/data/tunnel-monitor/` may still be there. |

---

## GUI-specific issues

### Menu popover freezes or crashes

- Do not use modal sheets/alerts inside the menu bar window (current builds use a separate Configuration window).
- Update to a build with async **Edit Config** / **Tail Log** (non-blocking Terminal launch).
- Ensure only one copy is running: `pkill -x TunnelMonitor` before reinstalling.

### Setup does nothing

- **Setup…** should open a window titled **Configuration** (not only the dashboard).
- Requires `AppWindowOpener` on the menu bar label; reinstall recent `Tunnel Monitor.app`.
- If the window opens behind other apps, check the Dock or use Mission Control.

### Edit Config crashes or hangs

- Fixed in builds that launch Terminal on a background thread and activate the app briefly.
- Rebuild: `bash build/build-app.sh`, adhoc-sign, copy to `/Applications/`.
- Expect popover caption: *Opening Terminal to edit config.env (admin password required).*

### App not visible after install

- Look for menu bar dot (right side).
- Enable **Show Dock icon** in Settings.
- `open "/Applications/Tunnel Monitor.app"`.

### High CPU / fan spin (older builds)

- Caused by menu bar ↔ `showMenuBar` feedback loop; update app.
- Verify with Activity Monitor: `TunnelMonitor` should idle near 0% CPU.

### `state.json` unreadable in UI

- Yellow **Monitor state unavailable** — file missing or permissions.
- Run `sudo bash install.sh` or pkg install; **Force Check** to create state.

---

## Launch failed from `/Applications` (error 162)

- Install unsigned builds need adhoc-signed bundle: `codesign --force --deep --sign - "/Applications/Tunnel Monitor.app"`.
- Or use release pkg built with `build/build-app.sh` (signs adhoc when no Developer ID).
- Clear quarantine if copied from download: `xattr -cr "/Applications/Tunnel Monitor.app"`.

---

## Related references

| Topic | Document |
|-------|----------|
| VPN-wide troubleshooting | [../troubleshooting.md](../troubleshooting.md) |
| OpenVPN migration | [../openvpn-site-to-site-migration.md](../openvpn-site-to-site-migration.md) |
| Architecture / dedup table | [02-architecture.md](02-architecture.md), [../architecture.md](../architecture.md) |
| Mac script reference | [../../mac/README.md](../../mac/README.md) |

---

## When to escalate

- Persistent `DDNS_DRIFT` after No-IP update — fix DNS at provider, then Force Check.
- `DISAGREEMENT` lasting multiple cycles — compare gateway vs Mac checks; possible asymmetric routing.
- Repeated `OUR_INTERNET_DOWN` — fix Mac WAN before tuning VPN.

For decision-tree style flows, see [../troubleshooting.md](../troubleshooting.md) (public) — not rewritten in this hub per scope.
