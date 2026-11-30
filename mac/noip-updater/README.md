# No-IP updater for the far end (optional, macOS)

Keeps the far site's No-IP record current from a Mac at your own site, with no access to the far gateway. Every 5 minutes it reads the far gateway's public IP from the UniFi Site Manager API, updates No-IP only when DNS differs, and writes `current-ip` for Tunnel Monitor.

## You need
- A UniFi Site Manager API key that can see the far console
- A No-IP DDNS Key covering the far hostname

## Use

From a git checkout:

```zsh
zsh noip-mac.zsh install   # prompts for hostname, console name and keys
zsh noip-mac.zsh status
zsh noip-mac.zsh remove
```

After installing **Tunnel Monitor.pkg** (1.8.0+), the same script is on disk:

```zsh
zsh /opt/tunnel-monitor/noip-updater/noip-mac.zsh install
```

The package does **not** enable the updater or store keys. `install` is interactive and writes only under your home folder.

Keys are stored only on your Mac, readable only by you, in `~/Library/Application Support/noip-farend/`. Never commit them.

## Connect it to Tunnel Monitor

Add to `config.env`:

```
REMOTE_WAN_IP_FILE="/Users/REPLACE_WITH_MAC_USERNAME/Library/Application Support/noip-farend/current-ip"
```

See [optional remote WAN IP file](../../docs/tunnel-monitor/03-setup-installation.md#optional-remote-wan-ip-file). A VPN app on the Mac can capture the route to the far network; Tunnel Monitor then shows `TARGET_ROUTED_VIA_VPN`.
