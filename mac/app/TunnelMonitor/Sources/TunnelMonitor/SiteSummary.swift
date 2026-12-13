import Foundation

/// Display-only site lines + headline derived from raw checks (never from diagnosis).
struct SiteSummary: Decodable, Equatable {
    let home: String
    let remote: String
    let tunnel: String
    let headline: String
    let subtitle: String?

    static let homeOnline = "Online"
    static let homeOffline = "Offline"
    static let remoteOnline = "Online"
    static let remoteOffline = "Offline"
    static let remoteUnknown = "Unknown"
    static let tunnelUp = "Up"
    static let tunnelDown = "Down"
    static let tunnelUnknown = "Unknown"

    static let headlineHomeOffline = "Home internet offline"
    static let headlineRemoteOffline = "Remote site offline"
    static let headlineVPNDown = "VPN tunnel down"
    static let headlineRemoteUnknown = "Remote status unknown"
    static let headlineTunnelUp = "Tunnel UP"
    static let subtitleRemoteOffline = "power or internet"

    /// Same rules as `compute_site_summary` in monitor.sh.
    static func from(checks: Snapshot.Checks) -> SiteSummary {
        let homeOnline = checks.our_internet.ok == true
        let tunnelOk = checks.tunnel.ok == true
        let remoteWanOk = checks.remote_wan.ok == true
        let dnsMatch = checks.dns.match == true

        let home = homeOnline ? Self.homeOnline : Self.homeOffline

        let remote: String
        if tunnelOk || remoteWanOk {
            remote = Self.remoteOnline
        } else if homeOnline && !tunnelOk && !remoteWanOk && dnsMatch {
            remote = Self.remoteOffline
        } else {
            remote = Self.remoteUnknown
        }

        let tunnel: String
        if !homeOnline {
            tunnel = Self.tunnelUnknown
        } else if tunnelOk {
            tunnel = Self.tunnelUp
        } else {
            tunnel = Self.tunnelDown
        }

        let headline: String
        let subtitle: String?
        if !homeOnline {
            headline = Self.headlineHomeOffline
            subtitle = nil
        } else if remote == Self.remoteOffline {
            headline = Self.headlineRemoteOffline
            subtitle = Self.subtitleRemoteOffline
        } else if tunnel == Self.tunnelDown && remote == Self.remoteOnline {
            headline = Self.headlineVPNDown
            subtitle = nil
        } else if remote == Self.remoteUnknown {
            headline = Self.headlineRemoteUnknown
            subtitle = nil
        } else {
            headline = Self.headlineTunnelUp
            subtitle = nil
        }

        return SiteSummary(
            home: home,
            remote: remote,
            tunnel: tunnel,
            headline: headline,
            subtitle: subtitle
        )
    }

    /// Prefer the block written by the daemon; fall back to deriving from checks.
    static func resolve(from snapshot: Snapshot) -> SiteSummary {
        if let written = snapshot.site_summary {
            return written
        }
        return from(checks: snapshot.checks)
    }
}
