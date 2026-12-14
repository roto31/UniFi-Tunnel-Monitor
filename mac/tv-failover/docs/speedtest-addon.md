# Cursor add-on — Tunnel Monitor 1.10.0: VPN speed test + TV failover status

Start this only after 1.9.1 is shipped (or the operator says to park it). Same rules as the 1.9.1 prompt:

- First reply: a plan only, ending `PLAN COMPLETE — AWAITING APPROVAL`. Work phase by phase; stop after each.
- Ask before any commit, push, tag or release. Branch `tm-1.10.0` from `main`, with the operator's OK.
- Both repos: source and private docs in **UniFi-Tunnel-Monitor-Private**; the **public UniFi-Tunnel-Monitor** gets the sanitized copy (placeholders only — never real IPs, hostnames, emails, SSIDs or Tailscale addresses; never print or commit `SMTP_PASSWORD` or keys).
- Keep every existing rule: never poll faster than 30 s; never destroy `config.env` / `state.json` (merge, never overwrite); Mac side stays read-only toward the network (no self-heal on the Mac); gateway scripts use `set -u`, not `set -e`; keep the `com.ruter` LaunchDaemon label; no web UI, database or telemetry.
- Material change → version **1.10.0**, complete CHANGELOG entry with doc/wiki links, `install-1.10.0.zsh` with a new build number.
- Scripts follow the operator's rules: zsh `colors` module, one gate per step (stop on failure, `FAILED`, completed artifacts, diagnostics, repair command), final PASS/FAIL table, and a one-line run command.

## 1. VPN speed test (on demand)

**Goal:** the Mac app measures real throughput through the site-to-site VPN, both directions, when the user presses **Test now**.

**How it works**
- **Two paths, picked automatically:** when the VPN is up, test through the VPN (remote gateway LAN IP). When the VPN is down and the TV failover companion is installed with Tailscale on the gateway, test through **Tailscale** to the gateway's Tailscale IP (read from `tailscale ip -4` on the gateway, cached in `speedtest.json`). The Mac must be on the same tailnet for this path; if it isn't, say so. The card shows which path was tested.
- Remote gateway runs an **iperf3 responder** (systemd unit `tm-speedtest.service`, `iperf3 -s -p $SPEEDTEST_PORT`), installed by the gateway installer (spoke) as a new **gateway add-on**. Reachable **only through the VPN**: an iptables INPUT rule accepts TCP `$SPEEDTEST_PORT` only `-i <VPN interface>` and `-i tailscale0` (the second only when `tailscale0` exists), and drops it from every other interface. If `iperf3` is missing on the gateway, the gate fails with the reason; never install packages on the gateway silently.
- Mac runs `iperf3 -c <remote gateway LAN IP> -p $SPEEDTEST_PORT -t <seconds> -P <streams> --json` twice: plain = **Home → remote**, `-R` = **Remote → home**. Read `end.sum_received.bits_per_second`. Find `iperf3` at `/opt/homebrew/bin` or `/usr/local/bin`; if missing, the card says so and shows `brew install iperf3`.
- Never automatic. Disabled only when neither path is up ("No path — VPN down and Tailscale unavailable"), while another test runs, and for 60 s after the last test. Does not block or delay the monitor's own checks.
- Last result saved to `~/Library/Application Support/Tunnel Monitor/speedtest.json` (time, both directions in Mbps, settings used). Not `state.json`.

**Card (main window)**
```
VPN speed                          [Test now]
Home → remote     48.2 Mbps   ●
Remote → home     11.7 Mbps   ●
Tested 12:44 PM · via VPN · 5 s × 4 streams
```
During a home ISP outage the same card reads `via Tailscale (exit node: <name>)`; that number is what her Apple TVs get during the failover.
Dot colors: green ≥ minimum, yellow ≥ 60 % of minimum, red below. Labels use the user's site names from the existing config when present; otherwise "Home" and "Remote".

**Editable settings** — in the app's **Settings** and on a new **"VPN speed test"** page of the first-run **setup wizard** (both public and private builds). Stored in the app's user defaults (`com.ruter` suite), validated on entry, with **Reset to defaults**:

| Setting | Key | Default | Allowed |
| --- | --- | --- | --- |
| Test length per direction | `SpeedTestSeconds` | 5 s | 3–30 |
| Parallel streams | `SpeedTestStreams` | 4 | 1–8 |
| Minimum Home → remote | `SpeedTestMinHomeToRemoteMbps` | 25 Mbps (one 4K stream) | 1–10000 |
| Minimum Remote → home | `SpeedTestMinRemoteToHomeMbps` | 5 Mbps | 1–10000 |
| Responder port | `SPEEDTEST_PORT` in `config.env` | 5201 | 1024–65535 |

The port lives in `config.env` because both ends must agree: the setup wizard and the gateway installer set it (merge, never overwrite); the app shows it read-only with "change it by re-running the gateway installer". Every other value is editable any time in Settings.

The setup wizard page explains in one line each: what the test does, that it briefly fills the tunnel (may stutter a stream in progress), and that it never runs on its own.

**Tests**
- Parser: fixture iperf3 JSON (normal and `-R`) → exact Mbps; malformed or `"error"` JSON → readable error, no crash.
- Validation: each setting rejects out-of-range values and keeps the last good one.
- State: VPN up → VPN path; VPN down + gateway Tailscale up → Tailscale path; neither → disabled; also disabled during a run and within the 60 s cooldown.
- Colors: green/yellow/red boundaries at exactly minimum and 60 % of minimum.
- Gateway installer: responder unit installed and running; port reachable from the VPN side; the rule drops it on the WAN side (`iptables -C` checks); re-run is idempotent; uninstall removes unit and rule.

## 2. Gateway add-ons card: TV failover row

Add one row to the 1.9.1 **Gateway add-ons** card for the TV failover companion (`docs/repo/companion/tv-failover/`): read `/data/tv-failover/failover.sh status` on the remote gateway the same way the card reads the other remote add-ons.

| State | Shown |
| --- | --- |
| `mode=normal guard=ok` | Normal (on VPN) — green |
| `mode=tailscale exit=<name>` | On Tailscale via `<name>` — yellow |
| guard missing, or last log line `blocked` | Blocked — red, with the log line |
| not installed | Not installed — grey |

Display only. Also add a row for the new speed-test responder (installed / running / not installed).

## 3. Docs

- Private: CHANGELOG 1.10.0, `docs/` page for the speed test, reference note listing the new gateway add-ons.
- Public (sanitized): CHANGELOG, README feature list, wiki page "VPN speed test" (what it measures, how to read the two directions, editable settings table, `brew install iperf3`, port note, why it's on demand only).
- Verify: the public sanitization check from the TV failover plan (Task 7 list) passes on everything that changed.
