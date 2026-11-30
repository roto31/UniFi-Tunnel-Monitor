import SwiftUI

struct WizardDocLinksView: View {
    let links: [WizardLinkSpec]

    var body: some View {
        if !links.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(links) { link in
                    if let url = URL(string: link.url) {
                        Link(destination: url) {
                            Label(link.title, systemImage: "arrow.up.right.square")
                                .font(.caption)
                        }
                    }
                }
            }
        }
    }
}

struct WizardScriptHeader: View {
    let title: String
    let script: String?
    let links: [WizardLinkSpec]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
            if let script, !script.isEmpty {
                Text(script)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .foregroundStyle(.secondary)
            }
            WizardDocLinksView(links: links)
        }
    }
}

struct WizardFieldRow: View {
    let field: WizardFieldSpec
    @Binding var text: String
    @Binding var toggleOn: Bool
    @State private var showInfo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if field.toggle {
                    Toggle(field.label, isOn: $toggleOn)
                        .font(.subheadline.weight(.medium))
                } else {
                    Text(field.label)
                        .font(.subheadline.weight(.medium))
                }
                Spacer(minLength: 0)
                if hasInfo {
                    Button {
                        showInfo.toggle()
                    } label: {
                        Image(systemName: "info.circle")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Where to get this value")
                    .popover(isPresented: $showInfo, arrowEdge: .trailing) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(field.label)
                                .font(.headline)
                            if let info = field.info, !info.isEmpty {
                                Text(info)
                                    .font(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            WizardDocLinksView(links: field.links)
                        }
                        .padding(12)
                        .frame(width: 280)
                    }
                }
            }

            if !field.toggle {
                Group {
                    if field.secure {
                        SecureField("", text: $text)
                    } else {
                        TextField("", text: $text)
                    }
                }
                .textFieldStyle(.roundedBorder)
            }

            if let help = field.help, !help.isEmpty {
                Text(help)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var hasInfo: Bool {
        let info = field.info ?? ""
        return !info.isEmpty || !field.links.isEmpty
    }
}
