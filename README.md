<!-- story -->
# Tunnel Monitor for UniFi

## Your tunnel says it's up. Would you like someone to watch it?

You paid good money for that gateway. It looks gorgeous on the shelf. And about once a week it goes quiet on you, right in the middle of something, and lets you find out the hard way.

You deserve something that keeps its eyes on you. Two somethings, really: one on your gateway and one on your Mac, each watching the same tunnel from a different angle, comparing notes every five minutes. When it drops, they tell you where to put your hands.

### 👉 [Read what happened](#the-night-the-tunnel-went-down) · [Take me to the install](#install-summary) · [What's under the covers](#whats-under-the-covers)

*Adults-only fiction. Everyone in it is a grown-up and there by choice. The documentation is accurate.*

> ⚠️ **Sanitized public release.** Every IP, hostname, mailbox, and site name
> is a placeholder. See [`PLACEHOLDERS.md`](PLACEHOLDERS.md). An optional
> [No-IP far-end updater](mac/noip-updater/README.md) is published here; keys
> stay on your Mac only — never commit them or real hostnames.

---

## The night the tunnel went down

It was the best tip night **Sam** had had since spring.

The red robe had given up on one shoulder, and she saw no reason to take its side. She was pink, pleased with herself and in excellent voice, the lights were exactly how she liked them, and the closet behind her stood open: shelves squared, bins sorted, every label in her own small capitals. *LAZY. WICKED. BAD WEEK.* One bin had a blank label. On the top shelf, between two of them, a UniFi gateway blinked blue.

Thirty-one names ran down the side of her screen. Sam liked an audience. She liked one that looked back even better.

One of those was **uplink_guy**. Most nights he showed up, tipped, and said about four words. His little window showed a gray T-shirt from the collar down, a desk, and a pair of very good forearms. Tonight he would not shut up.

<p align="center"><img src="docs/assets/story/readme-01-1.svg" width="640" alt="uplink_guy: Sorry. It dropped again. uplink_guy: Third time this week. I paid a fortune for this gear and it can&#x27;t stay up. regular_42: bro nobody wants to hear about your router uplink_guy: It&#x27;s not the router. It&#x27;s the VPN. Everything says it&#x27;s fine and then nothing&#x27;s there. sam_after_dark: Sweetheart. You are killing my tip night with a router."></p>

The room had gone slack. Sam could feel the mood, which she had spent all night building, begin to wander off. She did not care for that. She also could not hear *everything says it's fine* without wanting to take something apart.

<p align="center"><img src="docs/assets/story/readme-02-1.svg" width="640" alt="regular_42: theres another Sam running unifi btw. says he likes to watch things stay up sam_after_dark: Never met him."></p>

She had answered before regular_42 finished hitting enter.

### Go private

<p align="center"><img src="docs/assets/story/readme-03-1.svg" width="640" alt="sam_after_dark: uplink. Private room. Now. uplink_guy: Am I in trouble? sam_after_dark: Would you like to be? uplink_guy: ... uplink_guy: A little. sam_after_dark: Good. Bring logs."></p>

The door closed. Thirty watchers became none, and the meter started running on one. He adjusted his chair. His camera dipped, wobbled, and settled where it always did.

<p align="center"><img src="docs/assets/story/readme-04-1.svg" width="640" alt="sam_after_dark: Hands where I can see them. uplink_guy: Both? sam_after_dark: You&#x27;ll need both to type. Show me what you&#x27;ve got. uplink_guy: It&#x27;s a really nice gateway. sam_after_dark: I&#x27;m sure it is. Does it behave? uplink_guy: For about six days. Then it gives out on me and I don&#x27;t find out until I need it."></p>

She laughed and let the robe think about it. She watched him try to type a complete sentence and lose.

<p align="center"><img src="docs/assets/story/readme-05-1.svg" width="640" alt="uplink_guy: I only brought it up because I saw yours on the shelf. I figured if anyone in there cared, it&#x27;d be you. sam_after_dark: You were looking at my shelf? uplink_guy: I notice things. sam_after_dark: Of all the things on camera, you noticed the network gear. uplink_guy: I noticed everything. That&#x27;s the one I could say out loud."></p>

Oh. That was new. Sam pulled one knee up into the chair and gave him her full attention, which was a thing very few people got without asking twice.

### What's under the covers

<p align="center"><img src="docs/assets/story/readme-06-1.svg" width="640" alt="sam_after_dark: Here&#x27;s something you don&#x27;t know about me. I&#x27;m a NOC. The whole NOC. One woman, every site, every hour. uplink_guy: You&#x27;re kidding. sam_after_dark: I got tired of driving to the office, or a co-worker&#x27;s house, to find out what was down. So I built something that watches for me. uplink_guy: You built it. sam_after_dark: Slowly. A lot of late nights. A lot of trial and error. uplink_guy: I have never been this interested in anything."></p>

She shared her screen. It was the first thing all night she had felt shy about showing.

<p align="center"><img src="docs/assets/story/readme-07-1.svg" width="640" alt="sam_after_dark: There are two of them. One lives on the gateway. It&#x27;s on the inside, it can feel whether the security association is actually up, and if you let it, it gets itself back up. uplink_guy: On its own? sam_after_dark: If you turn that on. It&#x27;s off until you ask. I don&#x27;t touch what isn&#x27;t mine without being asked. uplink_guy: And the other one? sam_after_dark: Lives on your Mac. It never touches. It only watches. uplink_guy: ... uplink_guy: I like that one. sam_after_dark: I thought you might."></p>

He had gone very quiet and very attentive. She knew that quiet. It usually came with a tip.

<p align="center"><img src="docs/assets/story/readme-08-1.svg" width="640" alt="sam_after_dark: Every five minutes they check. Can I reach the far side? Is its internet alive? Is yours? Does the name still point where you think it does? uplink_guy: Every five minutes. All night? sam_after_dark: All night. It doesn&#x27;t get bored, it doesn&#x27;t roll over, and it doesn&#x27;t take your word for how it went. sam_after_dark: Three misses in a row and then it says something. About fifteen minutes. I don&#x27;t make a scene over one. uplink_guy: That&#x27;s very patient. sam_after_dark: I have been patient with things that did not deserve it."></p>

That one came out heavier than she meant. He let it sit there, and did not poke at it, and she liked him sharply for that.

<p align="center"><img src="docs/assets/story/ui-down.svg" width="640" alt="Tunnel Monitor shows DOWN: tunnel down, while both internet checks and DNS pass"></p>

<p align="center"><img src="docs/assets/story/readme-10-1.svg" width="640" alt="sam_after_dark: That&#x27;s what yours would tell you. Tunnel down, and why. Their internet, your internet, a stale name, or the tunnel itself. uplink_guy: Instead of me rebooting everything and swearing. sam_after_dark: You can still swear. I won&#x27;t mind."></p>

### One to one

Something changed in him about then. The shoulders came down. The camera eased back, as if he had decided there was more of him worth framing, and both forearms came to rest on the desk where she had told him to keep them.

<p align="center"><img src="docs/assets/story/readme-11-1.svg" width="640" alt="uplink_guy: Can I say something that isn&#x27;t about the network? sam_after_dark: You may. uplink_guy: You light up when you talk about this. More than you did out there. sam_after_dark: Out there I was doing very well, thank you. uplink_guy: You were. I watched. This is better."></p>

Sam, who could hold a room of thirty-one without blinking, found that she needed to fix her hair.

<p align="center"><img src="docs/assets/story/readme-12-1.svg" width="640" alt="sam_after_dark: Careful. uplink_guy: You said I could bring logs. You never said I couldn&#x27;t look. sam_after_dark: No. I never said that."></p>

<p align="center"><img src="docs/assets/story/ui-up.svg" width="640" alt="Tunnel Monitor shows UP and healthy"></p>

It was well past her usual closing time when the little dot on his Mac turned green. He didn't look at it. His chin, wherever it was, had not turned away from his screen once.

<p align="center"><img src="docs/assets/story/readme-14-1.svg" width="640" alt="uplink_guy: I think there&#x27;s a lot more to this. sam_after_dark: There&#x27;s a whole wiki. uplink_guy: Would you take me through it? sam_after_dark: All of it? That&#x27;s a very long night. uplink_guy: I&#x27;ve got nowhere to be. sam_after_dark: Then get comfortable. And uplink? uplink_guy: Yeah? sam_after_dark: Keep your camera on."></p>

The meter was still running. For the first time since she'd opened the room, she wished it weren't.

### Later, with the rest of them

The meter came back on. Maya was already there. Maga had never left. Sam's robe was tied wrong. She put one card on the screen and did not explain the joke.

<p align="center"><img src="docs/assets/story/readme-191-full.svg" width="640" alt="sam_after_dark: One card. Four things. I like a full room. maya_ships_it: Of course you do. uplink_guy: What's on it? sam_after_dark: Hub monitor. Home WAN ping. Spoke monitor. Policy route. Nothing twice. alex.freelance: Full as in complete. sam_after_dark: That too."></p>

Nobody asked her what else full meant. Maga told Jordan to watch the card.

<p align="center"><img src="docs/assets/story/readme-191-unknown.svg" width="640" alt="uplink_guy: If a row fails? sam_after_dark: Unknown. I don't make a scene over a missed read. maya_ships_it: And it emails? sam_after_dark: No. It looks. That's all it does. uplink_guy: I like that one."></p>

Then she fixed the title at the top — so a dark far site stopped getting blamed for the tunnel.

<p align="center"><img src="docs/assets/story/readme-191-headline.svg" width="640" alt="sam_after_dark: Title used to say Tunnel DOWN for everything red. uplink_guy: Even when the far site went dark? sam_after_dark: Especially then. Wrong blame. Fixed. maya_ships_it: So what's the title now? sam_after_dark: Home. Remote. VPN. In that order. alex.freelance: Remote site offline — power or internet. sam_after_dark: Only if DNS still matches. Else unknown."></p>

<p align="center"><img src="docs/assets/story/readme-191-lines.svg" width="640" alt="uplink_guy: When do you blame the tunnel? sam_after_dark: When the remote is still Online. maya_ships_it: And if you can't reach her rows? sam_after_dark: Unknown. Hub still reports. She doesn't pretend. jordan.thesis: Same emails? Maga_girl: Same alerts. Better title. uplink_guy: I like that one."></p>

### 👉 [Continue the night in the wiki](https://github.com/roto31/UniFi-Tunnel-Monitor/wiki) · [Take me to the install](#install-summary)

---

## What's under the covers

*Out of character now. Everything below describes what the software does.*

- **Two independent vantage points.** The gateway asks "is the SA up?"; the Mac asks
  "can a real client still reach the far LAN?"
- **Optional self-heal** of IPsec, on the gateway only. Off by default. The Mac side
  never restarts anything.
- **Dynamic far-end WAN (Mac).** Optional `REMOTE_WAN_IP_FILE` so an
  *external* DDNS updater can feed the current public IP. Static
  `REMOTE_WAN_IP` remains the fallback. The monitor **only reads** that file;
  it never runs your updater for you.
- **"Check this Mac's VPN" advisory.** If the tunnel target is routed
  via `utun` / `ipsec` / `ppp` on the Mac, you get `TARGET_ROUTED_VIA_VPN`
  (banner + menu). Diagnosis and email precedence stay unchanged.
- **Email + native banners**, optional SwiftBar, optional spoke policy-route
  advisories. Dedup so you don't get a matching set of DOWN emails from both sides.
- **Gateway add-ons card (1.9.1).** One opt-in display of hub monitor, home WAN
  ping (from the spoke), spoke monitor, and policy-route check. Failed reads
  stay unknown. They never change diagnosis or email. Name the spoke with
  `SPOKE_GATEWAY_LABEL`. The hub should answer IPv4 echo from External so the
  far end can tell tunnel down from hub internet down.
- **Site summary (1.9.1).** Three lines — Home / Remote / VPN — plus a headline
  from raw checks, so a remote power or internet outage is not labeled Tunnel
  DOWN. Display only. Spoke add-on rows show unknown when the tunnel is down.

---
<!-- /story -->

## Repository layout

```
├── README.md                # this file (story first, manual second)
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
