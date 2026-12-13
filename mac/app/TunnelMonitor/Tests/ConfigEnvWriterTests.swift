import XCTest
@testable import TunnelMonitor

final class ConfigEnvWriterTests: XCTestCase {
    func testMergePreservesRemoteWanIpFileAndUnknownKeys() {
        let existing = """
        # keep me
        REMOTE_LAN_IP="192.0.2.1"
        REMOTE_WAN_IP="198.51.100.1"
        REMOTE_WAN_IP_FILE="/Users/example/Library/Application Support/noip-farend/current-ip"
        REMOTE_WAN_IP_MAX_MIN="15"
        CUSTOM_OPERATOR_FLAG="keep"
        SMTP_SERVER="smtp.example.com"
        """
        let merged = ConfigEnvWriter.merge(existing: existing, pairs: [
            (key: "REMOTE_LAN_IP", value: "192.0.2.2"),
            (key: "REMOTE_WAN_IP", value: "198.51.100.2"),
            (key: "SMTP_SERVER", value: "smtp.example.com"),
        ])
        XCTAssertTrue(merged.contains("REMOTE_LAN_IP=\"192.0.2.2\""))
        XCTAssertTrue(merged.contains("REMOTE_WAN_IP=\"198.51.100.2\""))
        XCTAssertTrue(merged.contains("REMOTE_WAN_IP_FILE=\"/Users/example/Library/Application Support/noip-farend/current-ip\""))
        XCTAssertTrue(merged.contains("REMOTE_WAN_IP_MAX_MIN=\"15\""))
        XCTAssertTrue(merged.contains("CUSTOM_OPERATOR_FLAG=\"keep\""))
        XCTAssertTrue(merged.contains("# keep me"))
    }

    func testParseValuesUnquotesAndSkipsComments() {
        let text = """
        # comment
        SMTP_SERVER="smtp.mail.me.com"
        REMOTE_LAN_IP=192.0.2.1
        SMTP_USER="user@example.com"
        """
        let parsed = ConfigEnvWriter.parseValues(text)
        XCTAssertEqual(parsed["SMTP_SERVER"], "smtp.mail.me.com")
        XCTAssertEqual(parsed["REMOTE_LAN_IP"], "192.0.2.1")
        XCTAssertEqual(parsed["SMTP_USER"], "user@example.com")
        XCTAssertNil(parsed["# comment"])
    }

    func testOverlayLiveValuesReplacesPlaceholders() {
        let defaults = [
            "SMTP_SERVER": "REPLACE_WITH_SMTP_SERVER",
            "REMOTE_LAN_IP": "REPLACE_WITH_REMOTE_LAN_GATEWAY_IP",
            "ROUTER_HOST": "REPLACE_WITH_ROUTER_LAN_IP",
        ]
        let live = [
            "SMTP_SERVER": "smtp.mail.me.com",
            "REMOTE_LAN_IP": "192.0.2.1",
            "UDR7_HOST": "192.0.2.254",
        ]
        let next = ConfigEnvWriter.overlayLiveValues(defaults: defaults, live: live)
        XCTAssertEqual(next["SMTP_SERVER"], "smtp.mail.me.com")
        XCTAssertEqual(next["REMOTE_LAN_IP"], "192.0.2.1")
        XCTAssertEqual(next["ROUTER_HOST"], "192.0.2.254")
    }

    func testMergeDoesNotOverwriteLiveWithPlaceholder() {
        let existing = "SMTP_SERVER=\"smtp.mail.me.com\"\n"
        let merged = ConfigEnvWriter.merge(existing: existing, pairs: [
            (key: "SMTP_SERVER", value: "REPLACE_WITH_SMTP_SERVER"),
        ])
        XCTAssertTrue(merged.contains("SMTP_SERVER=\"smtp.mail.me.com\""))
        XCTAssertFalse(merged.contains("REPLACE_WITH_SMTP_SERVER"))
    }
}
