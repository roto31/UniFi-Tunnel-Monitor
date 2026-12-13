import SwiftUI

private let kSetupWizardDoneSuffix = ".TMSetupWizardCompleted"

enum SetupWizardState {
    private static var doneKey: String {
        (Bundle.main.bundleIdentifier ?? "TunnelMonitor") + kSetupWizardDoneSuffix
    }

    static var hasCompleted: Bool {
        get { UserDefaults.standard.bool(forKey: doneKey) }
        set { UserDefaults.standard.set(newValue, forKey: doneKey) }
    }
}

/// First-run flow: monitor config → optional No-IP pane.
struct GuidedSetupView: View {
    @Environment(\.dismiss) private var dismiss
    var onSaved: () -> Void
    @State private var step: Int = SetupWizardState.hasCompleted ? 1 : 0

    var body: some View {
        Group {
            if step == 0 {
                SetupWizardView(onSaved: {
                    onSaved()
                    step = 1
                }, onSkipped: {
                    SetupWizardState.hasCompleted = true
                    step = 1
                }, embeddedInFlow: true)
            } else {
                NoIPSetupView(onFinished: {
                    onSaved()
                    dismiss()
                }, embeddedInFlow: true)
            }
        }
    }
}

struct SetupWizardView: View {
    @Environment(\.dismiss) private var dismiss
    var onSaved: () -> Void
    var onSkipped: (() -> Void)? = nil
    var embeddedInFlow: Bool = false

    @State private var values: [String: String] = [:]
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var isLoadingLive = false
    @State private var loadedLiveConfig = false
    @State private var didAttemptLoad = false

    private let catalog = WizardFieldLoader.load()
    private var sections: [WizardSectionSpec] { catalog.monitorSections }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Configuration")
                    .font(.title2.weight(.semibold))
                Text("Enter the values normally placed in /opt/tunnel-monitor/config.env. Administrator approval is required to save. Use the info buttons for where to obtain each value.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if isLoadingLive {
                    Text("Reading /opt/tunnel-monitor/config.env…")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                } else if didAttemptLoad {
                    Text(loadedLiveConfig
                         ? "Showing values from /opt/tunnel-monitor/config.env."
                         : "Could not read config.env — use Load from config.env… and approve the prompt. Do not Save while placeholders are showing.")
                        .font(.caption)
                        .foregroundStyle(loadedLiveConfig ? Color.secondary : Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let first = sections.first {
                    WizardDocLinksView(links: first.links)
                }
            }
            .tmGlassCard(tint: .accentColor)
            .padding(.bottom, 12)

            ScrollView {
                TMSectionContainer {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 8) {
                            WizardScriptHeader(
                                title: section.title,
                                script: section.script,
                                links: section.links
                            )
                            ForEach(section.fields) { field in
                                WizardFieldRow(
                                    field: field,
                                    text: binding(for: field.key),
                                    toggleOn: toggleBinding(for: field.key)
                                )
                            }
                        }
                        .tmGlassCard()
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(maxHeight: 420)

            if let err = errorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.top, 6)
            }

            HStack {
                Button("Configure later") {
                    if let onSkipped {
                        onSkipped()
                    } else {
                        SetupWizardState.hasCompleted = true
                        dismiss()
                    }
                }
                .tmGlassActionButton()
                .keyboardShortcut(.cancelAction)

                Button("Load from config.env…") {
                    Task { await loadLiveConfig(force: true) }
                }
                .tmGlassActionButton()
                .disabled(isLoadingLive || isSaving)

                Spacer()

                Button("Save to /opt/tunnel-monitor/config.env") {
                    save()
                }
                .tmGlassProminentButton()
                .keyboardShortcut(.defaultAction)
                .disabled(isSaving || isLoadingLive)
            }
            .padding(.top, 12)
        }
        .padding(20)
        .frame(width: 520)
        .tmAppWindowBackground()
        .onAppear {
            applyCatalogDefaultsIfNeeded()
            Task { await loadLiveConfig(force: false) }
        }
    }

    private func toggleBinding(for key: String) -> Binding<Bool> {
        Binding(
            get: { values[key, default: "false"] == "true" },
            set: { values[key] = $0 ? "true" : "false" }
        )
    }

    private func binding(for key: String) -> Binding<String> {
        Binding(
            get: { values[key, default: ""] },
            set: { values[key] = $0 }
        )
    }

    private func catalogDefaults() -> [String: String] {
        var next: [String: String] = [:]
        for section in sections {
            for f in section.fields {
                next[f.key] = f.defaultValue ?? ""
            }
        }
        return next
    }

    private func applyCatalogDefaultsIfNeeded() {
        guard values.isEmpty else { return }
        values = catalogDefaults()
    }

    /// Do not call osascript on the main thread — the admin dialog never finishes.
    @MainActor
    private func loadLiveConfig(force: Bool) async {
        if loadedLiveConfig && !force { return }
        if isLoadingLive { return }
        isLoadingLive = true
        defer { isLoadingLive = false }

        let path = MonitorPaths.config
        let fetched = await Task.detached(priority: .userInitiated) { () -> (Int32, String) in
            if let text = try? String(contentsOfFile: path, encoding: .utf8), text.contains("=") {
                return (0, text)
            }
            return Actions.runAsRoot("/bin/cat '\(path)'")
        }.value

        didAttemptLoad = true
        if fetched.0 == 0 && fetched.1.contains("=") {
            let live = ConfigEnvWriter.parseValues(fetched.1)
            values = ConfigEnvWriter.overlayLiveValues(defaults: catalogDefaults(), live: live)
            loadedLiveConfig = true
            errorMessage = nil
        } else {
            loadedLiveConfig = false
            let detail = fetched.1.trimmingCharacters(in: .whitespacesAndNewlines)
            if !detail.isEmpty {
                errorMessage = "Could not read config.env (\(fetched.0)): \(detail.prefix(160))"
            }
        }
    }

    @MainActor
    private func save() {
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }

        var pairs: [(key: String, value: String)] = []
        for section in sections {
            for f in section.fields {
                let trimmed = values[f.key, default: ""].trimmingCharacters(in: .whitespacesAndNewlines)
                let v = trimmed.isEmpty ? (f.defaultValue ?? "") : trimmed
                if v.contains("REPLACE_WITH") && !f.key.hasPrefix("SPOKE_") {
                    errorMessage = "Replace every REPLACE_WITH_* placeholder (\(f.label))"
                    return
                }
                if f.secure && v.isEmpty {
                    errorMessage = "Missing required value: \(f.label)"
                    return
                }
                if ["SMTP_SERVER", "SMTP_USER", "ALERT_FROM", "ALERT_TO", "REMOTE_LAN_IP", "REMOTE_WAN_IP", "REMOTE_DDNS"].contains(f.key) && v.isEmpty {
                    errorMessage = "Missing required value: \(f.label)"
                    return
                }
                pairs.append((key: f.key, value: v))
            }
        }

        let (readCode, existing) = Actions.runAsRoot("/bin/cat '\(MonitorPaths.config)'")
        let body: String
        if readCode == 0 && existing.contains("=") {
            body = ConfigEnvWriter.merge(existing: existing, pairs: pairs)
        } else {
            body = ConfigEnvWriter.renderLines(pairs)
        }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("tunnel-monitor-config-\(UUID().uuidString).env")
        do {
            try body.data(using: .utf8)?.write(to: tmp)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tmp.path)
        } catch {
            errorMessage = "Could not write temp file: \(error.localizedDescription)"
            return
        }

        let srcEsc = tmp.path.replacingOccurrences(of: "'", with: "'\\''")
        let cmd = "/usr/bin/install -m 0600 -o root -g wheel '\(srcEsc)' '\(MonitorPaths.config)'"
        let (code, out) = Actions.runAsRoot(cmd)
        try? FileManager.default.removeItem(at: tmp)

        if code != 0 {
            errorMessage = "Save failed (\(code)): \(out)"
            return
        }

        SetupWizardState.hasCompleted = true
        onSaved()
        if !embeddedInFlow {
            dismiss()
        }
    }
}
