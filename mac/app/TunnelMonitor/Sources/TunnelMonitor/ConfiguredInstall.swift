import Foundation

enum ConfiguredInstall {
    static var hasExistingInstall: Bool {
        let path = MonitorPaths.stateFile
        guard FileManager.default.isReadableFile(atPath: path) else { return false }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return false }
        return (try? JSONDecoder().decode(Snapshot.self, from: data)) != nil
    }

    static func skipWizardsIfConfigured() {
        guard hasExistingInstall else { return }
        SetupWizardState.hasCompleted = true
        NoIPSetupState.hasCompleted = true
    }
}
