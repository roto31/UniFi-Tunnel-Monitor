import XCTest
import SwiftUI
@testable import TunnelMonitor

final class SnapshotDecodeTests: XCTestCase {
    func testDecodes131FixtureWithoutNewKeys() throws {
        let snapshot = try decodeFixture("state-1.3.1.json")
        XCTAssertEqual(snapshot.diagnosis, "HEALTHY")
        XCTAssertNil(snapshot.spoke_policy)
        XCTAssertNil(snapshot.spoke_monitor)
        XCTAssertNil(snapshot.gateway_addons)
        XCTAssertNil(snapshot.site_summary)
        XCTAssertNil(snapshot.remote_wan_observed)
        XCTAssertEqual(snapshot.advisories, [])
        let presentation = StatusPresentation.from(snapshot: snapshot)
        XCTAssertEqual(presentation.trafficLight, .green)
        XCTAssertEqual(presentation.headline, "Tunnel UP")
    }

    func testDecodes140FixtureWithAdvisories() throws {
        let snapshot = try decodeFixture("state-1.4.0.json")
        XCTAssertEqual(snapshot.spoke_policy?.enabled, true)
        XCTAssertEqual(snapshot.spoke_policy?.state, "0:UP")
        XCTAssertEqual(snapshot.spoke_policy?.label, "Spoke policy route")
        XCTAssertEqual(snapshot.remote_wan_observed, "198.51.100.23")
        XCTAssertEqual(snapshot.advisories, [])
        XCTAssertEqual(StatusPresentation.from(snapshot: snapshot).trafficLight, .green)
    }

    func testHealthyWithAdvisoryIsYellow() throws {
        let raw = try fixtureData("state-1.4.0.json")
        var object = try JSONSerialization.jsonObject(with: raw) as! [String: Any]
        object["advisories"] = ["SPOKE_POLICY_DOWN"]
        if var policy = object["spoke_policy"] as? [String: Any] {
            policy["state"] = "3:DOWN"
            object["spoke_policy"] = policy
        }
        let data = try JSONSerialization.data(withJSONObject: object)
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        let presentation = StatusPresentation.from(snapshot: snapshot)
        XCTAssertEqual(snapshot.diagnosis, "HEALTHY")
        XCTAssertEqual(presentation.trafficLight, .yellow)
        XCTAssertTrue(presentation.issues.contains { $0.id == "advisory_SPOKE_POLICY_DOWN" })
    }

    func testTargetRoutedViaVpnAdvisoryMessage() throws {
        let raw = try fixtureData("state-1.4.0.json")
        var object = try JSONSerialization.jsonObject(with: raw) as! [String: Any]
        object["diagnosis"] = "TUNNEL_DOWN"
        object["alert_state"] = "DOWN"
        object["advisories"] = ["TARGET_ROUTED_VIA_VPN"]
        let data = try JSONSerialization.data(withJSONObject: object)
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        let presentation = StatusPresentation.from(snapshot: snapshot)
        XCTAssertTrue(presentation.issues.contains {
            $0.id == "advisory_TARGET_ROUTED_VIA_VPN"
                && $0.message == "Tunnel target is routed through another VPN on this Mac."
        })
    }

    func testUnknownAdvisoryDoesNotBreakDecoding() throws {
        let raw = try fixtureData("state-1.4.0.json")
        var object = try JSONSerialization.jsonObject(with: raw) as! [String: Any]
        object["advisories"] = ["FUTURE_UNKNOWN_CODE"]
        let data = try JSONSerialization.data(withJSONObject: object)
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        let presentation = StatusPresentation.from(snapshot: snapshot)
        XCTAssertEqual(snapshot.advisories, ["FUTURE_UNKNOWN_CODE"])
        XCTAssertTrue(presentation.issues.contains {
            $0.id == "advisory_FUTURE_UNKNOWN_CODE" && $0.message == "FUTURE_UNKNOWN_CODE"
        })
    }

    func testGatewayAddonsUnknownNeverRed() {
        let unknownMon = GatewayAddonPresentation.tunnelMonitor(running: nil, lastResult: nil, lastRun: nil)
        XCTAssertEqual(unknownMon.text, "unknown")
        XCTAssertEqual(unknownMon.color, Color.gray)
        let wan = GatewayAddonPresentation.wanPing(answers: nil)
        XCTAssertEqual(wan.text, "unknown")
        XCTAssertEqual(wan.color, Color.gray)
        let policy = GatewayAddonPresentation.policyRoute(installed: nil, lastResult: nil)
        XCTAssertEqual(policy.text, "unknown")
        XCTAssertEqual(policy.color, Color.gray)
    }

    func testGatewayAddonsUpRunningAndWanYes() {
        let mon = GatewayAddonPresentation.tunnelMonitor(running: true, lastResult: "0:UP", lastRun: nil)
        XCTAssertTrue(mon.text.contains("Running"))
        XCTAssertEqual(mon.color, Color.green)
        XCTAssertEqual(GatewayAddonPresentation.wanPing(answers: true).color, Color.green)
        XCTAssertEqual(GatewayAddonPresentation.policyRoute(installed: true, lastResult: "0:UP").color, Color.green)
    }

    func testGatewayAddonsStoppedMissingUnreachableDisplay() {
        let stopped = GatewayAddonPresentation.tunnelMonitor(running: false, lastResult: "0:UP", lastRun: nil)
        XCTAssertTrue(stopped.text.contains("Not running"))
        XCTAssertNotEqual(stopped.color, Color.red)
        let missing = GatewayAddonPresentation.policyRoute(installed: false, lastResult: nil)
        XCTAssertEqual(missing.text, "Not installed")
        XCTAssertEqual(missing.color, Color.gray)
        let wanNo = GatewayAddonPresentation.wanPing(answers: false)
        XCTAssertEqual(wanNo.text, "no")
        XCTAssertNotEqual(wanNo.color, Color.red)
    }

    func testDecodesGatewayAddonsBlock() throws {
        let raw = try fixtureData("state-1.4.0.json")
        var object = try JSONSerialization.jsonObject(with: raw) as! [String: Any]
        object["gateway_addons"] = [
            "hub_label": "Hub gateway",
            "spoke_label": "Spoke gateway",
            "hub": [
                "tunnel_monitor": ["running": true, "last_result": "0:UP"],
                "wan_ping": ["answers": true]
            ],
            "spoke": [
                "tunnel_monitor": ["running": true, "last_result": "0:UP", "last_run_at": "n/a"],
                "policy_route": ["installed": true, "last_result": "0:UP", "label": "Spoke policy route"]
            ],
            "tv_failover": [
                "installed": true,
                "mode": "normal",
                "exit": NSNull(),
                "guard": "ok"
            ]
        ]
        let data = try JSONSerialization.data(withJSONObject: object)
        let snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
        XCTAssertEqual(snapshot.gateway_addons?.spoke_label, "Spoke gateway")
        XCTAssertEqual(snapshot.gateway_addons?.hub?.wan_ping?.answers, true)
        XCTAssertEqual(snapshot.gateway_addons?.tv_failover?.mode, "normal")
        XCTAssertEqual(snapshot.gateway_addons?.tv_failover?.guardStatus, "ok")
        XCTAssertEqual(snapshot.diagnosis, "HEALTHY")
        XCTAssertEqual(StatusPresentation.from(snapshot: snapshot).trafficLight, .green)
    }

    func testTvFailoverPresentationAndTrafficLight() throws {
        let active = GatewayAddonPresentation.tvFailover(
            TvFailoverBlock(installed: true, mode: "tailscale", exit: "100.64.1.2", guardStatus: "ok")
        )
        XCTAssertTrue(active.text.contains("Tailscale"))
        XCTAssertEqual(active.color, Color.yellow)
        XCTAssertTrue(GatewayAddonPresentation.isTvFailoverActive(
            TvFailoverBlock(installed: true, mode: "tailscale", exit: nil, guardStatus: "ok")
        ))
        let normal = GatewayAddonPresentation.tvFailover(
            TvFailoverBlock(installed: true, mode: "normal", exit: nil, guardStatus: "ok")
        )
        XCTAssertEqual(normal.color, Color.green)
        let missing = GatewayAddonPresentation.tvFailover(
            TvFailoverBlock(installed: false, mode: nil, exit: nil, guardStatus: nil)
        )
        XCTAssertEqual(missing.text, "Not installed")

        let raw = try fixtureData("state-1.4.0.json")
        var object = try JSONSerialization.jsonObject(with: raw) as! [String: Any]
        object["alert_state"] = "UP"
        object["diagnosis"] = "HEALTHY"
        object["failure_count"] = 0
        object["advisories"] = [] as [String]
        object["gateway_addons"] = [
            "tv_failover": ["installed": true, "mode": "tailscale", "exit": "mini", "guard": "ok"]
        ]
        let snapshot = try JSONDecoder().decode(
            Snapshot.self,
            from: try JSONSerialization.data(withJSONObject: object)
        )
        let presentation = StatusPresentation.from(snapshot: snapshot)
        XCTAssertEqual(presentation.trafficLight, .yellow)
        XCTAssertTrue(presentation.issues.contains { $0.id == "tv_failover_tailscale" })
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
