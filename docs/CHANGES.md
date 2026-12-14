# Changes log (operator)

## 2026-12-14 — Public 2.0.2 (spoke WAN ping quote fix)

**What was done:** Patch after 2.0.1 install showed yellow Home WAN with healthy tunnel; spoke ping targeted `'IP'` with literal quotes. Strip `'` in remote awk; Sam notes *The yellow was punctuation* (continuity from 2.0 / 2.0.1 / 1.9.1 card).

**Files changed:** `monitor.sh`, `mac/tests/test-spoke-wanping-awk.sh`, `docs/release-notes/v2.0.2.md`, story assets, changelog/docs.

**Verified by:** `bash mac/tests/test-spoke-wanping-awk.sh`; `bash -n`; `bash scripts/check-sanitized.sh`; tag `v2.0.2` release workflow.

## 2026-12-14 — Public 2.0.1 (Tailscale failover menubar indicator)

**What was done:** Patch release after 2.0.0: menubar shows yellow traffic light, Issues line, banner, and Gateway add-ons Path row when `failover.sh status` is `mode=tailscale`. Sam notes *It wasn't in 2.0*.

**Files changed:** `monitor.sh`, `GatewayAddons.swift`, `StatusPresentation.swift`, `StatusContentView.swift`, tests, `docs/release-notes/v2.0.1.md`, changelog/docs.

**Verified by:** `swift test`; `bash -n mac/payload/opt/tunnel-monitor/monitor.sh`; `bash scripts/check-sanitized.sh`; tag `v2.0.1` release workflow.

## 2026-12-14 — Public 2.0.0 (TV failover + Gateway add-ons)

**What was done:** Major release bundling Apple TV Tailscale failover (`mac/tv-failover/` in the signed `.pkg` under `/opt/tunnel-monitor/tv-failover/`, setup wizard + Tailscale install chain) with Gateway add-ons / site summary from 1.9.1. Public README one-liners use clone/pkg paths only. Sam release notes *Not a backup line*; wiki page already live.

**Files changed:** `build/build-pkg.sh`, `build/Resources/welcome.html`, `mac/tv-failover/README.md`, `docs/release-notes/v2.0.0.md`, `mac/CHANGELOG.md`, `docs/README.md`, `docs/CHANGES.md`.

**Verified by:** `bash scripts/check-sanitized.sh`; release tag `v2.0.0` workflow (signed + notarized pkg on M4 runner).

**Rollback:** Reinstall `Tunnel-Monitor-1.9.0.pkg` (or prior). Optional: remove `/opt/tunnel-monitor/tv-failover/`.

## 2026-12-13 — Public 1.9.1 build 19103 (site summary)

**What was done:** Site summary (Home / Remote / VPN + headline) from raw checks so remote outages are not labeled "Tunnel DOWN". Optional `site_summary` in `state.json`. Spoke Gateway add-ons show unknown when the tunnel is down. Display only.

**Files changed:** `monitor.sh`, `tunnel-check`, Swift `SiteSummary` + presentation/UI, tests, docs.

**Verified by:** `bash -n`; `bash mac/tests/test-site-summary.sh`; `swift test`; `VERSION=1.9.1 BUILD_NUMBER=19103 ARCHIVE_RELEASE=0 bash build/build-app.sh`; `bash scripts/check-sanitized.sh`.

**Rollback:** Restore `/opt/tunnel-monitor` from the dated backup and reinstall the previous app.

## 2026-12-13 — Public 1.9.1 (Gateway add-ons)

**What was done:** One Gateway add-ons status card (hub monitor, home WAN ping from the spoke, spoke monitor, policy-route check). Opt-in `SPOKE_MONITOR_ENABLED`. Named hub/spoke labels. Installer merges new config keys. Signing by certificate hash with local ad-hoc fallback (release builds fail). Skip first-run wizards when `state.json` already decodes.

**Files changed:** `monitor.sh`, `tunnel-check`, `install.sh`, `config.env.template`, Swift app + tests, `build/build-app.sh`, docs/release notes.

**Verified by:** `bash -n`; `swift test`; `VERSION=1.9.1 BUILD_NUMBER=19102 ARCHIVE_RELEASE=0 bash build/build-app.sh`; `bash scripts/check-sanitized.sh`.

**Rollback:** Restore `/opt/tunnel-monitor` from the dated backup and reinstall the previous app.

## 2026-11-30 — Public release 1.9.0 (guided setup)

**What was done:** Guided setup with info popovers, GitHub/wiki links, optional No-IP first-run pane, `noip-mac.zsh --non-interactive` via stdin, and TTY walkthrough lib wired into Mac/UniFi/wan-guard/spoke installers. Pkg ships `/opt/tunnel-monitor/lib/walkthrough.sh`.

**Files changed:** `wizard-fields.json`, Swift setup/No-IP views, `mac/noip-updater/noip-mac.zsh`, `scripts/lib/walkthrough.sh`, install/deploy scripts, `build/build-pkg.sh`, `postinstall`, tests, docs/release notes.

**Verified by:** `zsh -n mac/noip-updater/noip-mac.zsh`; `bash -n` walkthrough + install scripts; `bash mac/tests/test-*.sh`; `swift test`; `bash scripts/check-sanitized.sh`.

**Rollback:** Reinstall `Tunnel-Monitor-1.8.0.pkg`. Optional: `zsh /opt/tunnel-monitor/noip-updater/noip-mac.zsh remove`.

## 2026-11-29 — Public release 1.8.0

**What was done:** Versioned public **1.8.0**. Signed `.pkg` stages `mac/noip-updater/` into `/opt/tunnel-monitor/noip-updater/` (no auto-enable). Release notes for 1.5.0–1.8.0 include Docs & wiki sections. Welcome HTML and setup docs updated.

**Files changed:** `build/build-pkg.sh`, `build/scripts/postinstall`, `build/Resources/welcome.html`, `mac/noip-updater/README.md`, `mac/CHANGELOG.md`, `docs/release-notes/v1.{5,6,7,8}.0.md`, `docs/README.md`, `docs/tunnel-monitor/03-setup-installation.md`, `datasets/bundle-manifest.json`, `docs/CHANGES.md`.

**Verified by:** `zsh -n mac/noip-updater/noip-mac.zsh`; `bash scripts/check-sanitized.sh`; tag `v1.8.0` release workflow (signed + notarized pkg).

**Rollback:** Reinstall `Tunnel-Monitor-1.7.0.pkg`. Optional: `zsh /opt/tunnel-monitor/noip-updater/noip-mac.zsh remove` if 1.8.0 install was run.

## 2026-11-29 — Publish No-IP far-end updater

**What was done:** Published the optional No-IP far-end updater under `mac/noip-updater/` (script + README). Reversed prior “not published / private operator docs only” wording in `README.md` and `docs/README.md`. Linked from setup (`optional-remote-wan-ip-file`). Appended Unreleased docs note in `mac/CHANGELOG.md`. Operator copy filed in private repo `UniFi-Tunnel-Monitor-Private`. Wiki deferred until PRs merge.

**Files changed:** `mac/noip-updater/noip-mac.zsh`, `mac/noip-updater/README.md`, `README.md`, `docs/README.md`, `docs/tunnel-monitor/03-setup-installation.md`, `mac/CHANGELOG.md`, `docs/CHANGES.md`.

**Commands run:** `zsh -n mac/noip-updater/noip-mac.zsh`; `bash scripts/check-sanitized.sh`; `git check-ignore` (new files not ignored); staged-diff vs private config (zero matches).

**Verified by:** syntax + sanitize gates; relative links resolve; public/private scripts identical by SHA-256.

**Rollback:** Revert the PR; restore prior “not published” wording if needed. Operators already installed keep local LaunchAgent files until `zsh noip-mac.zsh remove`.


## 2026-11-29 — Public release 1.7.0

**What was done:** Versioned public **1.7.0** (changelog, bundle-manifest sequence 10, release notes). Continues the public 1.x line; Universal 2.0 is not the current Mac pkg. Tag `v1.7.0` + signed/notarized pkg via release workflow (or local fallback). Universal Latest badge moved off v2.0.0 onto the public-aligned 1.7.0 release.

**Files changed:** `mac/CHANGELOG.md`, `datasets/bundle-manifest.json`, `docs/release-notes/v1.7.0.md`, `docs/README.md`, Universal `legacy/RELEASES.md`.

**Verified by:** `bash scripts/check-sanitized.sh`; `gh release view v1.7.0`; Universal Latest no longer v2.0.0.

**Rollback:** Delete `v1.7.0` release/tag only with explicit operator approval; restore Universal Latest to the prior release if needed.

## 2026-11-29 — Far-end WAN file + VPN-route advisory

**What was done:** Mac `monitor.sh` optionally reads `REMOTE_WAN_IP_FILE` (data only) and adds advisory `TARGET_ROUTED_VIA_VPN` when the tunnel target is routed via another VPN on the Mac. App popover maps that advisory; Setup merge already preserves unknown keys. Public docs/diagrams/README updated with placeholders only. No-IP companion updater lives under private operator docs (`Private/docs/repo/companion/noip-updater/`), not the public GitHub tree. Shipped as **1.7.0**.

**Files changed:** `mac/payload/opt/tunnel-monitor/monitor.sh`, `config.env.template`, `mac/app/.../StatusPresentation.swift`, Swift tests, `mac/tests/test-wan-file-route.sh`, `mac/CHANGELOG.md`, public `README.md` + docs/diagrams, `PLACEHOLDERS.md`, private companion + private doc indexes.

**Commands run:** `/bin/bash -n` on monitor.sh; `bash mac/tests/test-wan-file-route.sh`; `swift test`; `zsh -n` on private companion; `bash scripts/check-sanitized.sh`; `VERSION=1.7.0 bash build/build-app.sh` (as available).

**Verified by:** unit gates for WAN file + route advisory; Swift advisory/unknown decode + ConfigEnvWriter merge; sanitize check. Live companion install / Site Manager API / pkg reinstall not run in this session.

**Rollback:** Revert the Mac payload + app sources; remove `REMOTE_WAN_IP_FILE` lines from operator `config.env` if undesired. Private companion: `zsh noip-mac.zsh remove`.

## 2026-10-10 — Public repository sanitization

**What was done:** Removed site-identifying text from the installer welcome page, the WAN Guard User-Agent and an old verify gate. Added a sanitization check script, an allowlist and a CI workflow. Repository and wiki history were rewritten to replace earlier site-specific values, and the 1.0.0–1.5.0 installer packages were removed from Releases (notes kept).

**Files changed:** `build/Resources/welcome.html`, `unifi/wan-guard/wan-guard.sh`, `verify-1.4.0.sh`, `build/build-app.sh`, `docs/tunnel-monitor/02-architecture.md`, `scripts/check-sanitized.sh`, `.sanitize-allowlist`, `.github/workflows/sanitize.yml`, `mac/CHANGELOG.md`, `docs/CHANGES.md`.

**Commands run:** `bash -n` on changed scripts; `bash scripts/check-sanitized.sh`; `bash unifi/wan-guard/test-wan-guard.sh`; `git filter-repo --replace-text` on mirror clones of the repo and wiki; `gh release delete-asset` for the old packages.

**Verified by:** the sanitization check passing on every branch and tag, and a full-history scan returning no site-specific values.

**Rollback:** Mirror backups exist on the operator Mac. Pushing a mirror backup back with `git push --mirror` restores the old history; deleted packages can be re-uploaded from the local asset backup.

## 2026-10-09 — VPN speed card 1.6.0

**What was done:** The status menu shows the last VPN speed result from `/opt/tunnel-monitor/speed.json` (down, up, RTT, time, method, stale marker after 12 h). **Run speed test now** writes the trigger file `/opt/tunnel-monitor/speed-request`; no admin rights. Speed data is loaded separately and never affects the traffic light, load error, diagnosis, email or widget. The card is hidden unless a speed check is installed.

**Files changed:** `mac/app/TunnelMonitor/Sources/TunnelMonitor/SpeedSnapshot.swift` (new), `MonitorState.swift`, `StatusContentView.swift`, `Tests/SpeedSnapshotTests.swift` (new), `Tests/Fixtures/speed-1.6.0.json` (new), `mac/CHANGELOG.md`, `datasets/bundle-manifest.json`, `docs/release-notes/v1.6.0.md`, `docs/README.md`, `docs/tunnel-monitor/04-usage-guide.md`.

**Commands run:** `swift test` (9 tests); `swift build`.

**Verified by:** unit tests for valid, missing-field, malformed and stale speed files, an unchanged `state.json` decode/presentation/widget with any speed file, and a trigger write that never creates the file. Not yet checked in the running menu bar app against a real speed check.

**Rollback:** Reinstall the 1.5.0 app. The speed files are ignored by older versions.

## 2026-10-08 — Spoke policy checker 1.5.0

**What was done:** The Mac can install a checker on the spoke gateway. The checker reads the gateway policy-routing mark for `SPOKE_POLICY_SOURCE_CIDR` and writes `/data/tunnel-monitor/policy-state`. Advisories stay UI-only. Diagnosis and email are unchanged.

**Files changed:** `mac/payload/opt/tunnel-monitor/spoke-policy-check.sh`, `tunnel-check`, `config.env.template`, `mac/install.sh`, app Actions and status menu, `wizard-fields.json`, `mac/CHANGELOG.md`, `datasets/bundle-manifest.json`, `PLACEHOLDERS.md`, usage/setup/troubleshooting/implementation/spoke docs, `.release-notes-v1.5.0.md`.

**Commands run:** `bash -n` on the new scripts; `spoke-policy-check.sh --self-test`; `tunnel-check --spoke-install-checker` on the live spoke; `VERSION=1.5.0 bash build/build-app.sh`.

**Verified by:** self-test, spoke SSH test showing `0:UP` when the route is present, menu card after a daemon kick.

**Rollback:** On the spoke, `systemctl disable --now tunnel-monitor-policy.timer` and remove `/data/tunnel-monitor/policy-state`. Set `SPOKE_POLICY_ENABLED="false"` to hide the card. Reinstall the 1.4.0 app.

## 2026-10-08 — Spoke policy-route visibility 1.4.0

**What was done:** Opt-in Mac check of the spoke policy-state file and observed public IP. UI advisories and one banner per transition. No email and no diagnosis change. Gateway diagnostics print OpenVPN status when IPsec has no SAs. LaunchDaemon label unchanged (`com.ruter.tunnel-monitor`); public Info.plist stays sanitized.

**Files changed:** `mac/payload/opt/tunnel-monitor/monitor.sh`, `ssh-spoke-state.sh`, `tunnel-check`, `config.env.template`, `mac/install.sh`, `mac/verify.sh`, `mac/app/TunnelMonitor` sources and Resources, `unifi/monitor.sh`, `mac/CHANGELOG.md`, `datasets/bundle-manifest.json`, `PLACEHOLDERS.md`, `verify-1.4.0.sh`.

**Commands run:** `/bin/bash -n` on payload scripts; `bash -n unifi/monitor.sh`; `swift test`; `VERSION=1.4.0 bash build/build-app.sh`; `sudo bash mac/install.sh` (config.env and state.json preserved).

**Verified by:** `verify-1.4.0.sh`.

**Rollback:** Restore `/opt/tunnel-monitor` from `~/UniFi-Backups/tunnel-monitor-pre-1.4.0-*` and reinstall the 1.3.1 app. Set `SPOKE_POLICY_ENABLED="false"`.

## 2026-09-06 — Mac SSH Test elevation + ROUTER_/UDR7_ aliases

**What was done:** In-app SSH Test runs `tunnel-check --ssh-test` as root. `ssh-router-state.sh` accepts wizard `UDR7_*` keys. Wizard Save emits both key families. Tagged **v1.3.1** for a signed+notarized pkg (cannot reuse 1.3.0).

**Files changed:** `mac/app/.../Actions.swift`, `ConfigEnvWriter.swift`, `WizardFieldModels.swift`, `mac/payload/opt/tunnel-monitor/ssh-router-state.sh`, `mac/payload/opt/tunnel-monitor/tunnel-check`, Linux payload siblings, `mac/CHANGELOG.md`, `docs/troubleshooting.md`, `mac/README.md`, `datasets/bundle-manifest.json`.

**Verified by:** `bash -n` on patched scripts; `sudo tunnel-check --ssh-test` after install of 1.3.1 pkg.

**Rollback:** Reinstall `Tunnel-Monitor-1.3.0.pkg`. Keep `ROUTER_*` aliases in `config.env` if staying on 1.3.0.

## 2026-09-06 — Gateway self-healing

**What was done:** Opt-in IPsec recovery ladder on the UniFi gateway (`heal.sh`), wired into `monitor.sh` between classify and alert. Disabled by default. systemd `TimeoutStartSec=240`. Docs + `unifi/verify.sh`.

**Files changed:** `unifi/heal.sh` (new), `unifi/monitor.sh`, `unifi/tunnel-check`, `unifi/config.env.template`, `unifi/install.sh`, `unifi/verify.sh` (new), `unifi/tunnel-monitor.service`, `unifi/README.md`, `docs/self-healing.md`, `docs/troubleshooting.md`, `docs/architecture.md`, `docs/README.md`, `README.md`, `PLACEHOLDERS.md`, `mac/CHANGELOG.md`.

**Verified by:** `bash -n` on gateway scripts; `heal.sh --help`; `heal.sh --dry-run TUNNEL_DOWN` (no `/data` writes); `heal.sh --status` exit 0; `heal.sh --dry-run DDNS_DRIFT` exit 2.

**Rollback:** `HEAL_ENABLED="false"` or revert the commit.
