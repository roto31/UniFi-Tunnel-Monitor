import XCTest
import SwiftUI
@testable import TunnelMonitor

final class SiteSummaryTests: XCTestCase {

    func testHealthyAllOnlineTunnelUp() throws {
        let snapshot = try mutateChecks(
            tunnel: true, remoteWan: true, our: true, dnsMatch: true
        )
        let summary = SiteSummary.from(checks: snapshot.checks)
        XCTAssertEqual(summary.home, "Online")
        XCTAssertEqual(summary.remote, "Online")
        XCTAssertEqual(summary.tunnel, "Up")
        XCTAssertEqual(summary.headline, "Tunnel UP")
        XCTAssertNil(summary.subtitle)
        let presentation = StatusPresentation.from(snapshot: snapshot)
        XCTAssertEqual(presentation.headline, "Tunnel UP")
        XCTAssertEqual(presentation.trafficLight, .green)
    }

    func testHomeInternetOffline() throws {
        let snapshot = try mutateChecks(
            tunnel: false, remoteWan: false, our: false, dnsMatch: true,
            diagnosis: "OUR_INTERNET_DOWN", alert: "UP"
        )
        let summary = SiteSummary.from(checks: snapshot.checks)
        XCTAssertEqual(summary.home, "Offline")
        XCTAssertEqual(summary.remote, "Unknown")
        XCTAssertEqual(summary.tunnel, "Unknown")
        XCTAssertEqual(summary.headline, "Home internet offline")
        XCTAssertNil(summary.subtitle)
    }

    func testRemoteSiteOfflineWithDNSMatch() throws {
        // Both tunnel and remote WAN fail, DNS matches → remote Offline (not Tunnel DOWN).
        let snapshot = try mutateChecks(
            tunnel: false, remoteWan: false, our: true, dnsMatch: true,
            diagnosis: "REMOTE_INTERNET_DOWN", alert: "DOWN"
        )
        let summary = SiteSummary.from(checks: snapshot.checks)
        XCTAssertEqual(summary.home, "Online")
        XCTAssertEqual(summary.remote, "Offline")
        XCTAssertEqual(summary.tunnel, "Down")
        XCTAssertEqual(summary.headline, "Remote site offline")
        XCTAssertEqual(summary.subtitle, "power or internet")
        let presentation = StatusPresentation.from(snapshot: snapshot)
        XCTAssertEqual(presentation.headline, "Remote site offline")
        XCTAssertEqual(presentation.subtitle, "power or internet")
        // Colors unchanged: alert DOWN stays red.
        XCTAssertEqual(presentation.trafficLight, .red)
        XCTAssertEqual(presentation.reasonText, "REMOTE INTERNET DOWN")
    }

    func testRemoteOfflineEvenWhenDiagnosisIsRouterUnreachable() throws {
        // Raw checks show remote outage; diagnosis must not hide it.
        let snapshot = try mutateChecks(
            tunnel: false, remoteWan: false, our: true, dnsMatch: true,
            diagnosis: "ROUTER_UNREACHABLE", alert: "DOWN"
        )
        let summary = SiteSummary.from(checks: snapshot.checks)
        XCTAssertEqual(summary.remote, "Offline")
        XCTAssertEqual(summary.headline, "Remote site offline")
        XCTAssertNotEqual(summary.headline, "VPN tunnel down")
        XCTAssertNotEqual(summary.headline, "Tunnel DOWN")
    }

    func testVPNTunnelDownOnlyWhenRemoteOnline() throws {
        // Tunnel fail, remote WAN still answers → VPN tunnel down.
        let snapshot = try mutateChecks(
            tunnel: false, remoteWan: true, our: true, dnsMatch: true,
            diagnosis: "TUNNEL_DOWN", alert: "DOWN"
        )
        let summary = SiteSummary.from(checks: snapshot.checks)
        XCTAssertEqual(summary.home, "Online")
        XCTAssertEqual(summary.remote, "Online")
        XCTAssertEqual(summary.tunnel, "Down")
        XCTAssertEqual(summary.headline, "VPN tunnel down")
        XCTAssertNil(summary.subtitle)
    }

    func testRemoteUnknownOnDNSMismatch() throws {
        // Both fail + DNS mismatch → Unknown (stale remote IP possible); not Offline.
        let snapshot = try mutateChecks(
            tunnel: false, remoteWan: false, our: true, dnsMatch: false,
            diagnosis: "DDNS_DRIFT", alert: "DOWN"
        )
        let summary = SiteSummary.from(checks: snapshot.checks)
        XCTAssertEqual(summary.home, "Online")
        XCTAssertEqual(summary.remote, "Unknown")
        XCTAssertEqual(summary.tunnel, "Down")
        XCTAssertEqual(summary.headline, "Remote status unknown")
        XCTAssertNil(summary.subtitle)
        // Must not claim Tunnel DOWN / VPN tunnel down when remote may be offline.
        XCTAssertNotEqual(summary.headline, "VPN tunnel down")
        XCTAssertNotEqual(summary.headline, "Remote site offline")
    }

    func testRemoteOnlineViaTunnelEvenIfWanFails() throws {
        let snapshot = try mutateChecks(
            tunnel: true, remoteWan: false, our: true, dnsMatch: true
        )
        let summary = SiteSummary.from(checks: snapshot.checks)
        XCTAssertEqual(summary.remote, "Online")
        XCTAssertEqual(summary.tunnel, "Up")
        XCTAssertEqual(summary.headline, "Tunnel UP")
    }

    func testOldStateWithoutSiteSummaryStillDerives() throws {
        let snapshot = try decodeFixture("state-1.4.0.json")
        XCTAssertNil(snapshot.site_summary)
        let summary = SiteSummary.resolve(from: snapshot)
        XCTAssertEqual(summary.headline, "Tunnel UP")
        XCTAssertEqual(StatusPresentation.from(snapshot: snapshot).headline, "Tunnel UP")
    }

    func testDecodesWrittenSiteSummaryBlock() throws {
        let raw = try fixtureData("state-1.4.0.json")
        var object = try JSONSerialization.jsonObject(with: raw) as! [String: Any]
        object["site_summary"] = [
            "home": "Online",
            "remote": "Offline",
            "tunnel": "Down",
            "headline": "Remote site offline",
            "subtitle": "power or internet"
        ]
        // Spoof healthy checks — written block still wins via resolve when present.
        let data = try JSONSerialization.data(withJSONObject: object)
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        XCTAssertEqual(snapshot.site_summary?.headline, "Remote site offline")
        XCTAssertEqual(SiteSummary.resolve(from: snapshot).subtitle, "power or internet")
    }

    func testSpokeAddonsForcedUnknownWhenTunnelDown() {
        let whenUp = GatewayAddonPresentation.spokeTunnelMonitor(
            tunnelUp: true, running: true, lastResult: "3:DOWN", lastRun: "now"
        )
        XCTAssertTrue(whenUp.text.contains("Running"))
        let whenDown = GatewayAddonPresentation.spokeTunnelMonitor(
            tunnelUp: false, running: true, lastResult: "3:DOWN", lastRun: "now"
        )
        XCTAssertEqual(whenDown.text, "unknown")
        XCTAssertEqual(whenDown.color, Color.gray)
        let policyDown = GatewayAddonPresentation.spokePolicyRoute(
            tunnelUp: false, installed: true, lastResult: "0:UP"
        )
        XCTAssertEqual(policyDown.text, "unknown")
        // Hub rows are unaffected by this helper (callers keep using hub paths).
        let hub = GatewayAddonPresentation.tunnelMonitor(
            running: true, lastResult: "0:UP", lastRun: nil
        )
        XCTAssertEqual(hub.color, Color.green)
    }

    // MARK: - helpers

    private func mutateChecks(
        tunnel: Bool,
        remoteWan: Bool,
        our: Bool,
        dnsMatch: Bool,
        diagnosis: String = "HEALTHY",
        alert: String = "UP"
    ) throws -> Snapshot {
        let raw = try fixtureData("state-1.4.0.json")
        var object = try JSONSerialization.jsonObject(with: raw) as! [String: Any]
        var checks = object["checks"] as! [String: Any]
        var t = checks["tunnel"] as! [String: Any]
        var r = checks["remote_wan"] as! [String: Any]
        var o = checks["our_internet"] as! [String: Any]
        var d = checks["dns"] as! [String: Any]
        t["ok"] = tunnel
        r["ok"] = remoteWan
        o["ok"] = our
        d["match"] = dnsMatch
        checks["tunnel"] = t
        checks["remote_wan"] = r
        checks["our_internet"] = o
        checks["dns"] = d
        object["checks"] = checks
        object["diagnosis"] = diagnosis
        object["alert_state"] = alert
        if alert == "DOWN" {
            object["failure_count"] = 3
        }
        let data = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(Snapshot.self, from: data)
    }

    private func decodeFixture(_ name: String) throws -> Snapshot {
        try JSONDecoder().decode(Snapshot.self, from: try fixtureData(name))
    }

    private func fixtureData(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures")
            .appendingPathComponent(name)
        return try Data(contentsOf: url)
    }
}
