# Apple TV failover with Tailscale — how it works

Generic overview for the public release. Site-specific names, addresses and accounts are never published; configure them via `config/site.env` (from the setup wizard or the example file).

## Summary

When the **home ISP** path that carries a site-to-site OpenVPN tunnel is down (and the home backup is CGNAT), the far-end UniFi gateway can no longer keep a remote Apple TV VLAN on that tunnel. This companion moves **only** that TV VLAN through **Tailscale** to a home exit node for the outage, then returns traffic to the VPN when the tunnel is healthy again.

- VPN stays primary; Tailscale is the outage path only.
- Fails safe: if Tailscale is unhealthy, routing stays as it is today.
- Installs the community [tailscale-unifi](https://github.com/SierraSoftworks/tailscale-unifi) package (v3.3.13; UniFi OS 2.x+, TUN mode). Not affiliated with Tailscale or Ubiquiti.

## Requirements (short)

- Far-end UniFi OS gateway that supports TUN mode (see package README for unsupported devices).
- OpenVPN site-to-site tunnel to home; SSH as root from the Mac that runs the scripts.
- Tailscale account and one or two exit nodes at home that stay powered (and awake).
- Optional: Tunnel Monitor on the gateway for email alerts.

## Flow

```
Apple TV → TV VLAN → gateway ─┬─ VPN (normal)
                              └─ Tailscale (home ISP outage) → exit node → internet
```

1. Poll: VPN checks + fixed home WAN IPv4 ping (not DDNS alone).
2. After consecutive VPN failures **and** home WAN down → `apply` whole TV CIDR via Tailscale exit node.
3. After consecutive good VPN checks → return to normal.
4. Guard ip rules keep the gateway itself, SSH-over-tailnet, and non-TV traffic off the exit node.

## Diagrams

Same idea as the private design doc, redrawn without site names:

**Normal:** TV VLAN → OpenVPN → home → internet (streaming apps see the home address).

**Outage:** TV VLAN → Tailscale exit node at home → backup internet (apps see the backup address).

## Limits

- Streaming apps see whichever path is active (home ISP vs backup).
- Gateway firmware updates can drop this companion’s units; re-run the installer while `mode=normal`.
- IPv6 on the TV network can bypass IPv4 VPN/Tailscale; turn IPv6 off for that network if you want apps on the tunnel path.
