import SwiftUI

private let kNoIPWizardDoneSuffix = ".TMNoIPWizardCompleted"

enum NoIPSetupState {
    private static var doneKey: String {
        (Bundle.main.bundleIdentifier ?? "TunnelMonitor") + kNoIPWizardDoneSuffix
    }

    static var hasCompleted: Bool {
        get { UserDefaults.standard.bool(forKey: doneKey) }
        set { UserDefaults.standard.set(newValue, forKey: doneKey) }
    }
}

struct NoIPSetupView: View {
    @Environment(\.dismiss) private var dismiss
    var onFinished: () -> Void
    var embeddedInFlow: Bool = false

    @State private var values: [String: String] = [:]
    @State private var errorMessage: String?
    @State private var outputLog: String = ""
    @State private var isRunning = false

    private let catalog = WizardFieldLoader.load()
    private var sections: [WizardSectionSpec] { catalog.noipSections }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("No-IP far-end updater")
                    .font(.title2.weight(.semibold))
                Text("Optional. Keys stay under ~/Library/Application Support/noip-farend/ and are never written to config.env. Skip if you do not use No-IP from this Mac.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
                                    toggleOn: .constant(false)
                                )
                            }
                        }
                        .tmGlassCard()
                    }

                    if !outputLog.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Install output")
                                .font(.headline)
                            Text(outputLog)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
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
                Button("Skip") {
                    NoIPSetupState.hasCompleted = true
                    onFinished()
                    if !embeddedInFlow { dismiss() }
                }
                .tmGlassActionButton()
                .keyboardShortcut(.cancelAction)
                .disabled(isRunning)

                Spacer()

                Button("Install updater") {
                    Task { await install() }
                }
                .tmGlassProminentButton()
                .keyboardShortcut(.defaultAction)
                .disabled(isRunning)
            }
            .padding(.top, 12)
        }
        .padding(20)
        .frame(width: 520)
        .tmAppWindowBackground()
        .onAppear {
            if values.isEmpty { seedDefaults() }
        }
    }

    private func binding(for key: String) -> Binding<String> {
        Binding(
            get: { values[key, default: ""] },
            set: { values[key] = $0 }
        )
    }

    private func seedDefaults() {
        var next: [String: String] = [:]
        for section in sections {
            for f in section.fields {
                next[f.key] = f.defaultValue ?? ""
            }
        }
        values = next
    }

    @MainActor
    private func install() async {
        errorMessage = nil
        outputLog = ""
        isRunning = true
        defer { isRunning = false }

        let required = ["NOIP_HOST", "NOIP_CONSOLE", "NOIP_API_KEY", "NOIP_USER", "NOIP_PASS", "NOIP_EMAIL"]
        for key in required {
            let v = values[key, default: ""].trimmingCharacters(in: .whitespacesAndNewlines)
            if v.isEmpty {
                errorMessage = "Missing required value: \(key)"
                return
            }
        }
        let email = values["NOIP_EMAIL", default: ""].trimmingCharacters(in: .whitespacesAndNewlines)
        guard email.contains("@"), email.contains(".") else {
            errorMessage = "Contact email looks invalid"
            return
        }

        func trimmed(_ key: String) -> String {
            values[key, default: ""].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let stdin = [
            "HOST=\(trimmed("NOIP_HOST"))",
            "CONSOLE=\(trimmed("NOIP_CONSOLE"))",
            "API_KEY=\(trimmed("NOIP_API_KEY"))",
            "USER=\(trimmed("NOIP_USER"))",
            "PASS=\(trimmed("NOIP_PASS"))",
            "EMAIL=\(email)",
        ].joined(separator: "\n") + "\n"

        let (code, out) = await Actions.runNoIPInstall(stdin: stdin)
        // Never leave secrets in the log view: strip KEY=VALUE style if script echoed any.
        outputLog = Self.redactSecrets(out)
        if code != 0 {
            errorMessage = "Install failed (exit \(code)). See output above."
            return
        }
        NoIPSetupState.hasCompleted = true
        onFinished()
        if !embeddedInFlow { dismiss() }
    }

    static func redactSecrets(_ text: String) -> String {
        text
            .replacingOccurrences(of: #"(?i)(API_KEY|PASS|PASSWORD|X-API-KEY)\s*[:=]\s*\S+"#,
                                  with: "$1=***",
                                  options: .regularExpression)
    }
}
