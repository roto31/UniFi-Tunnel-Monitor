import SwiftUI

struct GatewayAddonRow: Decodable, Equatable {
    let running: Bool?
    let last_result: String?
    let last_run_at: String?
    let answers: Bool?
    let installed: Bool?
    let label: String?
}

struct TvFailoverBlock: Decodable, Equatable {
    let installed: Bool?
    /// `normal` | `tailscale` when installed and status readable.
    let mode: String?
    let exit: String?
    /// `ok` | `missing` from `failover.sh status` (JSON key `guard`).
    let guardStatus: String?

    enum CodingKeys: String, CodingKey {
        case installed, mode, exit
        case guardStatus = "guard"
    }
}

struct GatewayAddonsBlock: Decodable, Equatable {
    struct Hub: Decodable, Equatable {
        let tunnel_monitor: GatewayAddonRow?
        let wan_ping: GatewayAddonRow?
    }

    struct Spoke: Decodable, Equatable {
        let tunnel_monitor: GatewayAddonRow?
        let policy_route: GatewayAddonRow?
    }

    let hub_label: String?
    let spoke_label: String?
    let hub: Hub?
    let spoke: Spoke?
    let tv_failover: TvFailoverBlock?
}

enum GatewayAddonPresentation {
    static func tunnelMonitor(running: Bool?, lastResult: String?, lastRun: String?) -> (text: String, color: Color) {
        if running == nil && (lastResult == nil || lastResult?.isEmpty == true) {
            return ("unknown", .gray)
        }
        var parts: [String] = []
        if running == true {
            parts.append("Running")
        } else if running == false {
            parts.append("Not running")
        } else {
            parts.append("unknown")
        }
        parts.append(lastResult?.isEmpty == false ? lastResult! : "last unknown")
        if let lastRun, !lastRun.isEmpty {
            parts.append(lastRun)
        }
        let color: Color
        if running == true, lastResult == "0:UP" {
            color = .green
        } else {
            color = .yellow
        }
        return (parts.joined(separator: " · "), color)
    }

    static func wanPing(answers: Bool?) -> (text: String, color: Color) {
        switch answers {
        case true: return ("yes", .green)
        case false: return ("no", .yellow)
        default: return ("unknown", .gray)
        }
    }

    static func policyRoute(installed: Bool?, lastResult: String?) -> (text: String, color: Color) {
        if installed == nil && (lastResult == nil || lastResult?.isEmpty == true) {
            return ("unknown", .gray)
        }
        if installed == false {
            return ("Not installed", .gray)
        }
        let result = lastResult?.isEmpty == false ? lastResult! : "last unknown"
        if lastResult == "0:UP" {
            return ("Installed · \(result)", .green)
        }
        return ("Installed · \(result)", .yellow)
    }

    /// When the VPN tunnel is down, spoke (remote UDM) rows show Unknown — never Down.
    static func spokeTunnelMonitor(
        tunnelUp: Bool,
        running: Bool?,
        lastResult: String?,
        lastRun: String?
    ) -> (text: String, color: Color) {
        guard tunnelUp else { return ("unknown", .gray) }
        return tunnelMonitor(running: running, lastResult: lastResult, lastRun: lastRun)
    }

    static func spokePolicyRoute(
        tunnelUp: Bool,
        installed: Bool?,
        lastResult: String?
    ) -> (text: String, color: Color) {
        guard tunnelUp else { return ("unknown", .gray) }
        return policyRoute(installed: installed, lastResult: lastResult)
    }

    /// Display-only Apple TV Tailscale failover row (`failover.sh status`).
    static func tvFailover(_ block: TvFailoverBlock?) -> (text: String, color: Color) {
        guard let block else { return ("unknown", .gray) }
        if block.installed == false {
            return ("Not installed", .gray)
        }
        if block.installed != true && (block.mode == nil || block.mode?.isEmpty == true) {
            return ("unknown", .gray)
        }
        if block.guardStatus == "missing" {
            return ("Blocked — guard missing", .red)
        }
        switch block.mode {
        case "tailscale":
            if let exit = block.exit, !exit.isEmpty, exit != "-" {
                return ("Apple TVs on Tailscale via \(exit)", .yellow)
            }
            return ("Apple TVs on Tailscale", .yellow)
        case "normal":
            return ("Normal (on VPN)", .green)
        default:
            return ("unknown", .gray)
        }
    }

    static func isTvFailoverActive(_ block: TvFailoverBlock?) -> Bool {
        block?.mode == "tailscale"
    }
}
