# Apple TV failover with Tailscale

During a home ISP outage, the far-end UniFi gateway can send **only** the Apple TV VLAN through a Tailscale exit node at home, then return to the site-to-site VPN. This companion does not change Tunnel Monitor itself.

**IPv4 only.** IPv6 on the TV network bypasses both the VPN and failover.

Nothing site-specific is hard-coded. Config lives in `config/site.env` (chmod 600, gitignored). Mac scripts never SSH until you run them.

Wiki: [Apple TV failover with Tailscale](https://github.com/roto31/UniFi-Tunnel-Monitor/wiki/Apple-TV-Failover-with-Tailscale)

## Setup wizard (recommended)

Writes `config/site.env`, then can offer Tailscale install → route test → failover install. Auth keys are never written. Cancel means Cancel.

From a clone:

```zsh
zsh mac/tv-failover/mac/tv-failover-setup.zsh
```

From the signed package:

```zsh
zsh /opt/tunnel-monitor/tv-failover/mac/tv-failover-setup.zsh
```

Reconfigure (keep existing keys): add `--reconfigure`.

## Manual one-liners

Use these when you already have `config/site.env` (wizard Step 11 runs the same chain):

| Step | Script |
|------|--------|
| Survey (read-only) | `zsh mac/udm-survey.zsh` |
| Guard + Tailscale | `zsh mac/udm-install-tailscale.zsh` |
| One-TV route test | `zsh mac/udm-route-test.zsh` |
| Failover daemon | `zsh mac/udm-install-failover.zsh` |
| Drills | `zsh mac/udm-drill.zsh home-wan` (`exit-node`, `vpn-only`, optional `reboot`) |

Paths above are relative to this folder (`mac/tv-failover/` in the repo, or `/opt/tunnel-monitor/tv-failover/` in the pkg).

Dry-run on the gateway (no route changes): `/data/tv-failover/failover.sh --dry-run once`

Uninstall (keeps guard + Tailscale): `zsh mac/udm-uninstall.zsh`  
Also remove Tailscale + guard: add `--with-tailscale`.

## Tests

```bash
bash tests/run.sh
```

Uses Homebrew bash 5 when `/opt/homebrew/bin/bash` exists.

## Limits

- Streaming apps see whichever path is active (home ISP vs backup).
- Gateway firmware updates can drop companion units; re-run the installer while `mode=normal`.
- Speed-test settings are skipped until Tunnel Monitor tooling for **1.10.0+**.
