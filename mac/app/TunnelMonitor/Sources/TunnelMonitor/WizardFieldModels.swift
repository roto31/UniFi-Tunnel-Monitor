import Foundation

struct WizardLinkSpec: Codable, Hashable, Identifiable {
    var id: String { url }
    let title: String
    let url: String
}

struct WizardFieldSpec: Codable, Identifiable, Hashable {
    var id: String { key }
    let key: String
    let label: String
    let secure: Bool
    let toggle: Bool
    let defaultValue: String?
    let help: String?
    let info: String?
    let links: [WizardLinkSpec]

    enum CodingKeys: String, CodingKey {
        case key, label, secure, toggle, help, info, links
        case defaultValue = "default"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        key = try container.decode(String.self, forKey: .key)
        label = try container.decode(String.self, forKey: .label)
        secure = try container.decodeIfPresent(Bool.self, forKey: .secure) ?? false
        toggle = try container.decodeIfPresent(Bool.self, forKey: .toggle) ?? false
        defaultValue = try container.decodeIfPresent(String.self, forKey: .defaultValue)
        help = try container.decodeIfPresent(String.self, forKey: .help)
        info = try container.decodeIfPresent(String.self, forKey: .info)
        links = try container.decodeIfPresent([WizardLinkSpec].self, forKey: .links) ?? []
    }
}

struct WizardSectionSpec: Codable, Identifiable {
    var id: String { title }
    let title: String
    let group: String
    let script: String?
    let docsURL: String?
    let links: [WizardLinkSpec]
    let fields: [WizardFieldSpec]

    enum CodingKeys: String, CodingKey {
        case title, group, script, docsURL, links, fields
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        title = try container.decode(String.self, forKey: .title)
        group = try container.decodeIfPresent(String.self, forKey: .group) ?? "monitor"
        script = try container.decodeIfPresent(String.self, forKey: .script)
        docsURL = try container.decodeIfPresent(String.self, forKey: .docsURL)
        links = try container.decodeIfPresent([WizardLinkSpec].self, forKey: .links) ?? []
        fields = try container.decode([WizardFieldSpec].self, forKey: .fields)
    }
}

struct WizardCatalog: Codable {
    let sections: [WizardSectionSpec]

    var monitorSections: [WizardSectionSpec] {
        sections.filter { $0.group == "monitor" }
    }

    var noipSections: [WizardSectionSpec] {
        sections.filter { $0.group == "noip" }
    }
}

enum WizardFieldLoader {
    static func load() -> WizardCatalog {
        if let url = Bundle.main.url(forResource: "wizard-fields", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let cat = try? JSONDecoder().decode(WizardCatalog.self, from: data) {
            return cat
        }
        return fallbackCatalog()
    }

    /// Load from an explicit file URL (tests and offline checks).
    static func load(from url: URL) throws -> WizardCatalog {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(WizardCatalog.self, from: data)
    }

    private static func fallbackCatalog() -> WizardCatalog {
        let data = Data(fallbackJSON.utf8)
        if let cat = try? JSONDecoder().decode(WizardCatalog.self, from: data) {
            return cat
        }
        return WizardCatalog(sections: [])
    }

    private static let fallbackJSON = """
    {
      "sections": [
        {
          "title": "SMTP",
          "group": "monitor",
          "script": "/opt/tunnel-monitor/config.env",
          "docsURL": "https://github.com/roto31/UniFi-Tunnel-Monitor",
          "links": [{"title": "GitHub README", "url": "https://github.com/roto31/UniFi-Tunnel-Monitor"}],
          "fields": [
            {"key": "SMTP_SERVER", "label": "SMTP server", "secure": false, "default": "smtp.mail.me.com", "help": "e.g. smtp.mail.me.com", "info": "SMTP submission hostname.", "links": []},
            {"key": "SMTP_PORT", "label": "SMTP port", "secure": false, "default": "587", "help": null, "info": "Usually 587.", "links": []},
            {"key": "SMTP_USER", "label": "SMTP username (email)", "secure": false, "default": "", "help": null, "info": "Full email for SMTP auth.", "links": []},
            {"key": "SMTP_PASSWORD", "label": "App-specific password", "secure": true, "default": "", "help": "Not your account password.", "info": "App-specific password from your provider.", "links": []},
            {"key": "ALERT_FROM", "label": "From address", "secure": false, "default": "", "help": "Often must match SMTP_USER.", "info": "From header on alerts.", "links": []},
            {"key": "ALERT_TO", "label": "Alert recipient", "secure": false, "default": "", "help": null, "info": "Inbox for alerts.", "links": []}
          ]
        },
        {
          "title": "No-IP far-end updater",
          "group": "noip",
          "script": "/opt/tunnel-monitor/noip-updater/noip-mac.zsh",
          "docsURL": "https://github.com/roto31/UniFi-Tunnel-Monitor/wiki/No-IP-Far-End-Updater",
          "links": [{"title": "Wiki: No-IP", "url": "https://github.com/roto31/UniFi-Tunnel-Monitor/wiki/No-IP-Far-End-Updater"}],
          "fields": [
            {"key": "NOIP_HOST", "label": "Far-end DDNS hostname", "secure": false, "default": "", "help": null, "info": "No-IP hostname for the far site.", "links": []},
            {"key": "NOIP_CONSOLE", "label": "Far-end console name", "secure": false, "default": "", "help": null, "info": "Site Manager console name.", "links": []},
            {"key": "NOIP_API_KEY", "label": "Site Manager API key", "secure": true, "default": "", "help": null, "info": "UniFi Site Manager API key.", "links": []},
            {"key": "NOIP_USER", "label": "No-IP DDNS Key username", "secure": false, "default": "", "help": null, "info": "DDNS Key username.", "links": []},
            {"key": "NOIP_PASS", "label": "No-IP DDNS Key password", "secure": true, "default": "", "help": null, "info": "DDNS Key password.", "links": []},
            {"key": "NOIP_EMAIL", "label": "Contact email", "secure": false, "default": "", "help": null, "info": "Contact email for No-IP User-Agent.", "links": []}
          ]
        }
      ]
    }
    """
}
