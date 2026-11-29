# Tunnel Monitor — Now With 40% More “Is the VPN Actually Up?”

**Gently used. Fully sanitized. Only one careful previous owner (a home lab that
absolutely did not enjoy false DDNS drift at 2 a.m.).**

If your site-to-site VPN has ever sworn it was fine while a laptop on the LAN
couldn’t reach the other house — congratulations, you’re the target market.
This repo is the **new-and-improved** two-sided watcher: a UniFi gateway
monitor plus a Mac LaunchDaemon + menu-bar app that argue productively about
reality, then email you only when they mean it.

### What’s under the hood (this week’s lot)

- **Two independent vantage points** — router asks “is the SA up?”; Mac asks
  “can a real client still reach the far LAN?”
- **Fresh paint: dynamic far-end WAN** — optional `REMOTE_WAN_IP_FILE` so an
  *external* DDNS updater can feed the current public IP. Static
  `REMOTE_WAN_IP` remains the fallback. The monitor **only reads** that file;
  it never runs your updater for you.
- **New advisory: “check this Mac’s VPN”** — if the tunnel target is routed
  via `utun` / `ipsec` / `ppp` on the Mac, you get `TARGET_ROUTED_VIA_VPN`
  (banner + menu). Diagnosis and email precedence stay unchanged — we just
  stop gaslighting you when a third-party VPN stole the default route.
- **Email + native banners**, optional SwiftBar, optional self-heal on the
  gateway, optional spoke policy-route card. Dedup so you don’t get a
  matching set of DOWN emails from both sides.

> ⚠️ **Sanitized public release.** Every IP, hostname, mailbox, and site name
> is a placeholder. See [`PLACEHOLDERS.md`](PLACEHOLDERS.md). Companion DDNS
> updaters (No-IP + cloud APIs, etc.) live in **private operator docs**, not
> this tree — keep secrets and real hostnames out of GitHub.

---

## Repository layout

```
├── README.md                # this file (yes, the salesman bit is intentional)
├── PLACEHOLDERS.md          # every placeholder + what to set it to
├── LICENSE                  # MIT
├── docs/
│   ├── README.md            # documentation index
│   ├── tunnel-monitor/      # Tunnel Monitor.app — full GUI guide + screenshots
│   ├── getting-started.md   # overview + prerequisites
│   ├── implementation-guide.md  # end-to-end replication
│   ├── troubleshooting.md   # beginner + advanced runbooks
│   ├── network-overview.md  # generic topology diagrams
│   ├── architecture.md      # monitors, dedup, state machine
│   ├── spoke-monitoring.md  # optional remote gateway + LAN monitors
│   ├── openvpn-site-to-site-migration.md
│   └── wan-guard-openvpn-failover.md
├── mac/                     # macOS side (launchd + SwiftBar + Tunnel Monitor.app)
│   ├── README.md
│   ├── app/TunnelMonitor/   # SwiftUI menu bar app source (SPM)
│   ├── install.sh
│   └── payload/ ...
├── unifi/                   # UniFi gateway side (Linux + systemd)
│   ├── README.md
│   ├── install.sh
│   └── wan-guard/           # optional dual-WAN DDNS guard (hub only)
├── spoke/                   # optional remote-site templates + deploy scripts
│   ├── udm/
│   └── remote-mac/
├── linux/                   # LAN-client systemd port
├── windows/                 # LAN-client PowerShell port
└── tray-app/                # cross-platform .NET tray reader
```

If you only want one side, copy the appropriate subfolder into its own repo —
each side is fully self-contained.

---

## Quick architecture

```mermaid
flowchart LR
    subgraph LOCAL["Local site (where the Mac lives)"]
        MAC["Mac (LAN client)<br/>monitor.sh (launchd, 5 min)"]
        APP["Tunnel Monitor.app<br/>(reads state.json)"]
        ROUTER_LOCAL["UniFi gateway<br/>monitor.sh (systemd, 5 min)"]
        UPDATER["Optional external<br/>WAN IP updater"]
    end

    subgraph REMOTE["Remote site"]
        REMOTE_GW["Remote LAN gateway<br/>(target of pings)"]
    end

    SMTP["SMTP provider<br/>(iCloud / Gmail / etc.)"]
    NC["macOS Notification Center"]
    IPFILE["REMOTE_WAN_IP_FILE<br/>(current-ip, data only)"]

    UPDATER -- "write public IPv4" --> IPFILE
    MAC -- "read if set" --> IPFILE
    MAC -- "ping REMOTE_LAN_IP (over tunnel)" --> REMOTE_GW
    MAC -- "ssh ROUTER_HOST<br/>cat /data/tunnel-monitor/state" --> ROUTER_LOCAL
    MAC -- "curl smtp://..." --> SMTP
    MAC -- "launchctl asuser → osascript" --> NC
    MAC -- "write state.json" --> APP
    MAC -. "advisory if route via utun/ipsec/ppp" .-> NC

    ROUTER_LOCAL -- "ping REMOTE_LAN_IP (over tunnel)" --> REMOTE_GW
    ROUTER_LOCAL -- "curl smtp://..." --> SMTP
```

See [`docs/architecture.md`](docs/architecture.md) for the full set of
diagrams (data flow, state machine, dedup decision tree, topology).

**Additional guides:**

- [Getting started](docs/getting-started.md)
- [Implementation guide](docs/implementation-guide.md)
- [Troubleshooting](docs/troubleshooting.md)
- [OpenVPN migration](docs/openvpn-site-to-site-migration.md) (when IPsec is blocked)
- [WAN Guard + dual WAN](docs/wan-guard-openvpn-failover.md)

---

## Which side does what

| Concern                                  | UniFi gateway side | Mac side |
|------------------------------------------|:------------------:|:--------:|
| Ping the remote LAN gateway over tunnel  | ✅                  | ✅        |
| Ping the remote public IP                | ✅                  | ✅        |
| DDNS drift detection                     | ✅                  | ✅        |
| Optional `REMOTE_WAN_IP_FILE` override   | ❌                  | ✅        |
| VPN-route advisory on this Mac           | ❌                  | ✅        |
| IPsec SA status check (`ipsec statusall`)| ✅                  | ❌        |
| strongSwan log capture in email          | ✅                  | ❌        |
| LAN-client perspective (catches "router OK but client can't route") | ❌ | ✅ |
| macOS banner notifications               | ❌                  | ✅        |
| SwiftBar / Tunnel Monitor.app            | ❌                  | ✅        |
| SSH-based dedup of router-side alerts    | n/a                | ✅        |
| Self-heal IPsec (`heal.sh` ladder)       | ✅                  | ❌        |

The two sides are **complementary**, not redundant.

---

## Prerequisites

### UniFi gateway side (`unifi/`)

- A UniFi gateway running Linux + systemd (UDM / UDM-Pro / UDM-SE / UDR / UDR7
  — anything in that family). The script writes to `/data/tunnel-monitor/`,
  which is the persistent partition that survives firmware updates.
- A site-to-site IPsec VPN already configured and (normally) up.
- Root SSH access to the gateway (UniFi's default).
- An SMTP account capable of authenticated submission on port 587.
- `bash`, `curl`, `dig`, `ping`, `ipsec`, `systemctl`, `journalctl`, `logger`
  — all standard on UniFi firmware.

### Mac side (`mac/`)

- macOS 12 (Monterey) or later. The scripts use BSD `ping`/`stat`/`date`
  semantics; later macOS versions add GNU compatibility but the scripts
  don't rely on it. Verified on Sonoma/Sequoia.
- [Homebrew](https://brew.sh) for the single non-stdlib dependency: `jq`.
- [SwiftBar](https://github.com/swiftbar/SwiftBar) (optional — the menu-bar
  plugin is independent of the alerting logic and can be skipped).
- A passwordless SSH key authorized on the UniFi gateway (the installer
  generates one and walks you through pushing it).
- An SMTP account (same provider as the router side, ideally, so dedup
  cosmetics line up).

---

## Install summary

> Always read the per-side README before running the installer — both
> installers are interactive and need root.

```bash
# UniFi side (run on the gateway as root)
scp -r unifi/ root@YOUR_ROUTER_LAN_IP:/root/tunnel-monitor-src
ssh root@YOUR_ROUTER_LAN_IP
cd /root/tunnel-monitor-src
bash install.sh

# Mac side (run on the Mac)
cd mac/
sudo bash install.sh
sudo bash verify.sh
```

Detailed instructions:
- [`docs/README.md`](docs/README.md) — documentation index
- [`docs/getting-started.md`](docs/getting-started.md) — overview
- [`docs/implementation-guide.md`](docs/implementation-guide.md) — full replication checklist
- [`docs/troubleshooting.md`](docs/troubleshooting.md) — runbooks
- [`mac/README.md`](mac/README.md) — macOS install + tuning
- [`unifi/README.md`](unifi/README.md) — UniFi gateway install + tuning

---

## License

[MIT](LICENSE). No warranty. Don't run this in a production environment
without reading the code first.

---

## Acknowledgements

Originally built for a specific home-to-home VPN deployment. The sanitized
version published here strips all environment-specific values; nothing in
this repo identifies a specific real network. See
[`PLACEHOLDERS.md`](PLACEHOLDERS.md) for the full surface area you must
configure to make this work in your environment.
