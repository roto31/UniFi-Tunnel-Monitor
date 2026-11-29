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
}
