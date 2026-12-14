# TV failover companion (private)

During a home ISP outage, the far-end UniFi gateway can send **only** the Apple TV VLAN through a Tailscale exit node at home, then return to the site-to-site VPN. This companion does not change Tunnel Monitor.

**IPv4 only.** IPv6 on the TV network bypasses both the VPN and failover.

Nothing site-specific is hard-coded. Config lives in `config/site.env` (chmod 600, gitignored). Mac scripts never SSH until you run them.

## Setup wizard (Task 6) — public entrypoint

For a new install (or to review dialogs), run the wizard. It writes `config/site.env`, then can offer Tailscale install → route test → failover install. **Private / already deployed:** keep using your existing `config/site.env` and the Task 1–5 one-liners below; the wizard is optional (`--reconfigure` changes nothing unless you edit fields).

```zsh
zsh "$(git -C "/Volumes/SSD Storage/XCode Projects/UniFi-Tunnel-Monitor-Private" rev-parse --show-toplevel)/docs/repo/companion/tv-failover/mac/tv-failover-setup.zsh"
```

Reconfigure (keep existing keys): add `--reconfigure`.

## Survey (Task 1)

Read-only. Writes `~/Downloads/udm-survey-<stamp>.txt` and merges discovered keys into `config/site.env` without overwriting keys you already set.

```zsh
zsh "$(git -C "/Volumes/SSD Storage/XCode Projects/UniFi-Tunnel-Monitor-Private" rev-parse --show-toplevel)/docs/repo/companion/tv-failover/mac/udm-survey.zsh"
```

Or from this folder: `zsh mac/udm-survey.zsh`

## Tests

```bash
bash tests/run.sh
```

Uses Homebrew bash 5 when `/opt/homebrew/bin/bash` exists.

## Guard + Tailscale (Task 2)

Installs the ip-rule guard and tailscale-unifi v3.3.13. Does **not** set an exit node. You confirm the two exit-node prerequisites and (after login) disable key expiry.

```zsh
zsh "$(git -C "/Volumes/SSD Storage/XCode Projects/UniFi-Tunnel-Monitor-Private" rev-parse --show-toplevel)/docs/repo/companion/tv-failover/mac/udm-install-tailscale.zsh"
```

## Route test (Task 3)

Applies an exit node for the TV 1 `/32` only, arms a 5-minute dead-man (`force-normal`), then clears. Pref 5265 keeps every other TV-VLAN host on the VPN. You play a video on the TV 1. The agent does not run this script.

```zsh
zsh "$(git -C "/Volumes/SSD Storage/XCode Projects/UniFi-Tunnel-Monitor-Private" rev-parse --show-toplevel)/docs/repo/companion/tv-failover/mac/udm-route-test.zsh"
```

`--tv` defaults to `TEST_TV_IP`. `--minutes 5` is the automatic undo.

## Failover daemon (Task 4)

Installs `tv-failover.service` (whole TV VLAN during a home ISP outage). Requires Task 2 + a passed Task 3 route test. home ISP detection uses `HOME_WAN_IP` (not DDNS).

```zsh
zsh "$(git -C "/Volumes/SSD Storage/XCode Projects/UniFi-Tunnel-Monitor-Private" rev-parse --show-toplevel)/docs/repo/companion/tv-failover/mac/udm-install-failover.zsh"
```

Dry-run on the UDM (no route changes): `/data/tv-failover/failover.sh --dry-run once`

Uninstall (keeps guard + Tailscale): `zsh …/mac/udm-uninstall.zsh`  
Also remove Tailscale + guard: add `--with-tailscale`.

## Drills (Task 5)

Simulated outages via a drill flag (does **not** stop `tun1`). Dead-man TTL matches the drill (home-wan 20 min). Agent does not run these.

```zsh
zsh "$(git -C "/Volumes/SSD Storage/XCode Projects/UniFi-Tunnel-Monitor-Private" rev-parse --show-toplevel)/docs/repo/companion/tv-failover/mac/udm-drill.zsh" home-wan
```

Other drills: `exit-node`, `vpn-only`, optional `reboot` (warns: drops VPN/network briefly).

**Live (2026-12-13):** home-wan PASSED on `a544d06` (`return_path=10-ok`), vpn-only and exit-node PASSED; reboot optional and not run. home ISP dead-man auto-extends when under 12 min remain (`0c8957e`). Details in `docs/CHANGES.md`.

## Later tasks

Task 7 publish / Task 8 speed test — see `docs/plan.md`. Design: `docs/design.md`.
