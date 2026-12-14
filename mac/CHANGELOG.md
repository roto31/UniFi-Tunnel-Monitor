# Changelog — Tunnel Monitor.app (public / sanitized)

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Versions: [SemVer](https://semver.org/spec/v2.0.0.html).
Bundled data: [`datasets/bundle-manifest.json`](../datasets/bundle-manifest.json).

## Documentation

- [Docs index](../docs/README.md)
- [Troubleshooting](../docs/troubleshooting.md)

## [Unreleased]

## [2.0.2] - 2026-12-14

### Fixed
- Spoke **Home WAN answers ping** row: strip single-quoted `REMOTE_WAN_IP` / `REMOTE_DDNS` on the far gateway before ping (false yellow `no` when ICMP was fine).

### Docs
- [Release notes](../docs/release-notes/v2.0.2.md)

## [2.0.1] - 2026-12-14

### Added
- Menubar indicator when Apple TVs are on Tailscale failover: yellow traffic light, Issues message, popover banner, Gateway add-ons Path row (`gateway_addons.tv_failover`). Display only — diagnosis and email unchanged.

### Docs
- [Release notes](../docs/release-notes/v2.0.1.md)
- Usage guide: Apple TV failover advisory yellow behavior

## [2.0.0] - 2026-12-14

### Added
- Apple TV Tailscale failover companion (`mac/tv-failover/`, shipped under `/opt/tunnel-monitor/tv-failover/`): setup wizard, Tailscale install, route test, failover daemon, drills.
- Includes 1.9.1 Gateway add-ons card and site summary headline (display-only).

### Docs
- [Release notes](../docs/release-notes/v2.0.0.md)
- Wiki: [Apple TV failover with Tailscale](https://github.com/roto31/UniFi-Tunnel-Monitor/wiki/Apple-TV-Failover-with-Tailscale)

## [1.9.1] - 2026-12-13

### Added

- **Site summary** (build 19103): three lines (Home / Remote / VPN) plus a headline derived from raw checks — so a remote power/internet outage is not labeled "Tunnel DOWN". Optional `site_summary` in `state.json`. Display only; diagnosis and alerts unchanged. Spoke Gateway add-ons show **unknown** when the tunnel is down.
- **Gateway add-ons** card: one menu / `tunnel-check` / `state.json` block for hub tunnel monitor, home WAN ping (from the spoke), spoke tunnel monitor, and spoke policy-route check. Replaces the three separate cards. Failed reads show **unknown**, never a false DOWN, and never change diagnosis or email.
- Opt-in `SPOKE_MONITOR_ENABLED` (default `false`). User-named `HUB_GATEWAY_LABEL` / `SPOKE_GATEWAY_LABEL`.
- Installer merges new `config.env` keys without overwriting existing values.

### Fixed

- Codesign: pick Developer ID by SHA-1 when two certificates share a name; probe-sign first. Local builds may fall back to ad-hoc; **release builds (`REQUIRE_DEVELOPER_ID=1`) fail instead**.
- Upgrading a configured install no longer opens first-run setup / No-IP (readable `state.json` skips those screens).

### Docs

- [Release notes](../docs/release-notes/v1.9.1.md)

## [1.9.0] - 2026-11-30

### Added

- Guided Configuration UI: script/config path headers, per-field info popovers, clickable GitHub/wiki links (`wizard-fields.json` + `WizardFieldRow`).
- First-run optional **No-IP** pane (`NoIPSetupView`, Skip OK); reopen via **No-IP…** / Settings.
- `noip-mac.zsh install --non-interactive` (stdin `KEY=VALUE` only); app `Process` + pipe.
- `scripts/lib/walkthrough.sh` for Mac / UniFi / wan-guard / spoke installers (`--no-prompt`); shipped at `/opt/tunnel-monitor/lib/walkthrough.sh`.
- Tests: `WizardCatalogTests`, `mac/tests/test-walkthrough.sh`, `mac/tests/test-noip-noninteractive.sh`.

### Docs

- [Release notes](../docs/release-notes/v1.9.0.md) — full Added inventory + Docs & wiki links.

## [1.8.0] - 2026-11-29

### Added

- Signed `.pkg` ships optional [No-IP far-end updater](noip-updater/README.md) at `/opt/tunnel-monitor/noip-updater/` (script + README). Run `zsh /opt/tunnel-monitor/noip-updater/noip-mac.zsh install` yourself; keys stay under `~/Library/Application Support/noip-farend/`. See [setup](../docs/tunnel-monitor/03-setup-installation.md#optional-remote-wan-ip-file) and [wiki](https://github.com/roto31/UniFi-Tunnel-Monitor/wiki/No-IP-Far-End-Updater).

### Docs

- [Release notes](../docs/release-notes/v1.8.0.md) — Docs & wiki links for this release.
- Prior release notes (1.5.0–1.7.0) now include the same Docs & wiki section pattern.

### Build

- `build/build-pkg.sh` stages `mac/noip-updater/` into the package; `postinstall` sets permissions; welcome HTML lists the companion.

## [1.7.0] - 2026-11-29

### Fixed

- `verify-1.4.0.sh` Gate 5 accepts Tunnel Monitor 1.4.0 or newer, so a later installed app is not reported as a failed 1.4.0 install.

### Added

- Optional `REMOTE_WAN_IP_FILE` supplies the remote public IP from an external updater, falling back to `REMOTE_WAN_IP`. See the [config template](payload/opt/tunnel-monitor/config.env.template) and [setup / installation](../docs/tunnel-monitor/03-setup-installation.md#optional-remote-wan-ip-file).
- Advisory `TARGET_ROUTED_VIA_VPN` and one banner when the tunnel check fails and the Mac routes the target through another VPN. See [troubleshooting](../docs/tunnel-monitor/05-troubleshooting.md#advisories-ui-only) and [architecture](../docs/tunnel-monitor/02-architecture.md).

### Security

- Installer welcome screen no longer names a specific site pair; it now describes a generic hub ↔ spoke VPN. Takes effect in the next built installer.
- WAN Guard's No-IP User-Agent is now `wan-guard/1.0 (+https://github.com/roto31/UniFi-Tunnel-Monitor)` instead of a personal contact address.
- Installer packages for 1.0.0–1.5.0 were removed from their GitHub Releases; the release notes stay. Build from the matching tag or use the next release.

### Docs

- [Usage guide](../docs/tunnel-monitor/04-usage-guide.md#menu-bar-popover) — new healthy-popover screenshot showing the spoke policy route card and the full Actions grid.
- [Release notes](../docs/release-notes/v1.7.0.md).

### Build/CI

- `scripts/check-sanitized.sh` and the **Sanitization check** workflow fail on personal mailboxes, dynamic-DNS hostnames and public IPv4 addresses outside documentation ranges. Exact exceptions live in `.sanitize-allowlist`. `verify-1.4.0.sh` Gate 10 now calls the same script.

### Data

- No dataset change: `wizard-fields` stays `public-v3`. Bundle manifest sequence 10.

## [1.6.0] - 2026-10-09

### Added

- **VPN speed** card in the status menu: down, up, RTT, time, method, and a `(older than 12 h)` marker. Reads `/opt/tunnel-monitor/speed.json`; shown only when an optional speed check is installed. See [Usage guide](../docs/tunnel-monitor/04-usage-guide.md#vpn-speed-160).
- **Run speed test now** writes `/opt/tunnel-monitor/speed-request` (no admin rights) and shows **Test requested…** until the result changes. Says the speed check is not installed when the file is missing or not writable.

### Changed

- Speed data is loaded separately from `state.json`: it never sets the load error, never changes the traffic light, and never changes the widget snapshot.

### Docs

- [Usage guide](../docs/tunnel-monitor/04-usage-guide.md) — VPN speed card. [Release notes](../docs/release-notes/v1.6.0.md).

### Data

- No dataset change: `wizard-fields` stays `public-v3`. Bundle manifest sequence 9.

## [1.5.0] - 2026-10-08

### Added

- Spoke policy checker (`spoke-policy-check.sh`). Menu action **Install Checker** (`tunnel-check --spoke-install-checker`) copies it to the spoke, runs it every 5 minutes, and writes the policy-state file the 1.4.0 card already reads. See [Placeholders](../PLACEHOLDERS.md).
- Setup field **Policy source prefix** (`SPOKE_POLICY_SOURCE_CIDR`).

### Docs

- [Usage guide](../docs/tunnel-monitor/04-usage-guide.md) — policy card, **Install Checker**, **Spoke SSH Test**.
- [Setup](../docs/tunnel-monitor/03-setup-installation.md) — spoke policy keys.
- [Troubleshooting](../docs/tunnel-monitor/05-troubleshooting.md) — missing checker, firmware wipe, blackhole kill switch.
- [Implementation guide](../docs/implementation-guide.md) phase 5 and [Spoke monitoring](../docs/spoke-monitoring.md).

### Data

- `wizard-fields` dataRevision `public-v3`.

## [1.4.0] - 2026-10-08

### Added

- Opt-in spoke policy-route visibility (`SPOKE_POLICY_ENABLED`, default off). After the tunnel ping succeeds, one SSH read of the spoke policy-state file plus the spoke's current public IP. See [Placeholders](../PLACEHOLDERS.md).
- Status card and Checks row for the policy route and observed remote WAN. A healthy tunnel with an advisory is yellow. Menu action **Spoke SSH Test** (`tunnel-check --spoke-test`).
- Advisories (`SPOKE_UNREACHABLE`, `SPOKE_POLICY_MISSING`, `SPOKE_POLICY_DOWN`, `SPOKE_POLICY_DEGRADED`, `REMOTE_WAN_IP_STALE`, `REMOTE_DDNS_STALE`). One macOS banner on each transition. No email. `diagnosis` is unchanged.
- `state.json` keys `spoke_policy`, `remote_wan_observed`, and `advisories` (null / empty when the feature is off). 1.3.x files still decode.

### Changed

- Gateway diagnostics are transport-aware: `[ IPsec Status ]` when `ipsec statusall` shows SAs, otherwise `[ OpenVPN Status ]`. `heal.sh` is unchanged and stays off.
- Setup Save merges wizard keys into `config.env` and keeps unknown keys.

### Fixed

- A healthy tunnel with a spoke advisory no longer shows "Down for …" from an old alert timestamp.
- Menu copy no longer says the tunnel is IPsec. `TUNNEL_DOWN` tells you to check the site-to-site VPN on the router.
- `ROUTER_UNREACHABLE` and `UDR7_UNREACHABLE` both map to the gateway name from app branding. Context: on 2026-10-08 a spoke policy route that had been deleted with its old IPsec target (2026-05-25) was found still missing, so clients at the spoke used the local WAN while every tunnel check stayed green.

### Data

- `wizard-fields` dataRevision `public-v2` (optional spoke section).

## [1.3.1] - 2026-09-06

### Fixed

- Menu-bar **SSH Test** prompts for administrator (same as Force Check). `config.env` and the SSH key are `0600 root`, so an unprivileged `tunnel-check --ssh-test` always failed with Permission denied.
- Dedup SSH reads `UDR7_*` as aliases of `ROUTER_*`. Wizard Save no longer leaves the script targeting the dummy `192.0.2.254` fallback. Empty host now errors instead of connecting to a documentation IP.
- Setup Save writes both `ROUTER_*` and `UDR7_*` so either name works after the next Save.

### Docs

- CLI cheat sheet and [Gateway unreachable (Mac)](../docs/troubleshooting.md#gateway-unreachable-mac) require `sudo tunnel-check --ssh-test`.

## [1.3.0] - 2026-09-06

### Added

- UniFi gateway **self-healing** (`unifi/heal.sh`): opt-in IPsec recovery ladder before DOWN alerts, with attempt budget, cooldown, daily cap, and no-heal on local outage — see [Self-healing](../docs/self-healing.md).

### Docs

- [Self-healing](../docs/self-healing.md) and troubleshooting section [Self-healing didn't recover the tunnel](../docs/troubleshooting.md#self-healing-didnt-recover-the-tunnel).

### Build / CI

- Release workflow imports a minimal Developer ID `.p12` into an ephemeral keychain (plus Apple Developer ID G2 CA), isolates the search list from login (LaunchAgent `errSecInternalComponent`), and restores login.keychain after the job. systemd `TimeoutStartSec=240` so a full heal ladder can finish.

## [1.2.1] - 2026-09-06

### Security

- Signed **Developer ID** `.app` + `.pkg` and Apple notarization (stapled), using the App Store Connect API key on the M4 GitHub Actions runner.

### Build / CI

- Release workflow writes `ASC_KEY_P8_*` for `notarytool` and uses host keychain Developer ID identities when no `.p12` secret is present.

## [1.2.0] - 2026-09-06

### Docs

- [Troubleshooting](../docs/troubleshooting.md): five real-world IPsec failure modes — vti interface DOWN / stale charon PIDs, `NO_PROPOSAL_CHOSEN` after remote reboot (crypto + Auth ID drift), ISP modem DMZ vs port-forward vs Advanced Security, `ipsec`-only firmware note, and compound-failure sequencing.

### Build / CI

- Fix `concurrency` placement in `.github/workflows/release.yml` so tagged pkg builds run on the M4 runner.
- Pin release Actions to resolvable SHAs (`checkout` v4.2.2, `upload-artifact` v4.6.0, `action-gh-release` v2.6.2) and select Xcode without `sudo`.

## [1.1.0] - 2026-05-31

### Code

- Liquid Glass menu bar UI (macOS 26+ with accessibility fallback).
- Automated Liquid Glass app icon (`mac/generate-app-icon.sh`, `build/generate-liquid-glass-icon.sh`).
- Published GUI sources under `mac/app/TunnelMonitor/`.

### Data

- `dataRevision`: `wizard-fields` public-v1 (sanitized), `liquid-glass-v1` icon + `Assets.car`.

## [1.0.0] - 2026-05-12

### Code

- First public SwiftUI menu bar app (`com.example.tunnel.monitor`).
- Sanitized payload (`ssh-router-state.sh`, `com.example.tunnel-monitor.plist`).
- SwiftBar plugin and install/verify scripts under `mac/`.

### Data

- `dataRevision`: `wizard-fields` public-v1, legacy `AppIcon.icns`.
