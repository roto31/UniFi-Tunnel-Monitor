import XCTest
@testable import TunnelMonitor

final class WizardCatalogTests: XCTestCase {
    func testDecodesBundledWizardFieldsJSON() throws {
        let url = wizardFieldsURL()
        let catalog = try WizardFieldLoader.load(from: url)
        XCTAssertFalse(catalog.monitorSections.isEmpty)
        XCTAssertFalse(catalog.noipSections.isEmpty)
        XCTAssertEqual(catalog.noipSections.first?.script, "/opt/tunnel-monitor/noip-updater/noip-mac.zsh")
    }

    func testSecureFieldsHaveInfo() throws {
        let catalog = try WizardFieldLoader.load(from: wizardFieldsURL())
        for section in catalog.sections {
            for field in section.fields where field.secure {
                let info = field.info ?? ""
                XCTAssertFalse(info.isEmpty, "secure field \(field.key) needs info text")
            }
        }
    }

    func testMonitorSectionsExposeScriptAndLinks() throws {
        let catalog = try WizardFieldLoader.load(from: wizardFieldsURL())
        for section in catalog.monitorSections {
            XCTAssertEqual(section.script, "/opt/tunnel-monitor/config.env")
            XCTAssertFalse(section.links.isEmpty, "section \(section.title) needs links")
        }
    }

    func testNoIPRedactionHidesSecrets() {
        let raw = "API_KEY=supersecret\nPASS=hunter2\nX-API-KEY: abc123\nOK"
        let redacted = NoIPSetupView.redactSecrets(raw)
        XCTAssertFalse(redacted.contains("supersecret"))
        XCTAssertFalse(redacted.contains("hunter2"))
        XCTAssertFalse(redacted.contains("abc123"))
        XCTAssertTrue(redacted.contains("OK"))
    }

    private func wizardFieldsURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // TunnelMonitor
            .appendingPathComponent("Resources")
            .appendingPathComponent("wizard-fields.json")
    }
}
