import Foundation

/// `~/.config/droid-hud/config.json`. Lives outside any repository; never commit it.
public struct HUDConfigFile: Codable, Hashable, Sendable {
    public var apiKey: String?
    public var baseURL: String?
    public var orgId: String?
    public var webBaseURL: String?
    public init(apiKey: String? = nil, baseURL: String? = nil, orgId: String? = nil, webBaseURL: String? = nil) {
        self.apiKey = apiKey; self.baseURL = baseURL; self.orgId = orgId; self.webBaseURL = webBaseURL
    }

    public static var defaultURL: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let xdg = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].map { URL(fileURLWithPath: $0) }
        return (xdg ?? home.appendingPathComponent(".config")).appendingPathComponent("droid-hud/config.json")
    }

    public static func load(from url: URL = defaultURL) -> HUDConfigFile? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(HUDConfigFile.self, from: data)
    }
}

/// The two Factory variables read from `~/.env`. Every other line is ignored.
public struct DotEnvFile: Hashable, Sendable {
    public var apiKey: String?
    public var baseURL: String?
    public init(apiKey: String? = nil, baseURL: String? = nil) { self.apiKey = apiKey; self.baseURL = baseURL }

    public static var defaultURL: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".env") }

    public static func load(from url: URL = defaultURL) -> DotEnvFile? {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return parse(text)
    }

    /// Accepts `KEY=value`, `export KEY=value`, single or double quotes, blank lines and `#` comments.
    public static func parse(_ text: String) -> DotEnvFile {
        var out = DotEnvFile()
        for raw in text.split(whereSeparator: \.isNewline) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("export ") { line = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let name = line[..<eq].trimmingCharacters(in: .whitespaces)
            guard name == "FACTORY_API_KEY" || name == "FACTORY_API_BASE_URL" else { continue }
            let value = unquote(line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces))
            if name == "FACTORY_API_KEY" { out.apiKey = value } else { out.baseURL = value }
        }
        return out
    }

    private static func unquote(_ v: String) -> String {
        if let q = v.first, q == "\"" || q == "'" {
            let rest = v.dropFirst()
            return String(rest.firstIndex(of: q).map { rest[..<$0] } ?? rest)
        }
        // Unquoted values end at an inline " #" comment.
        if let hash = v.range(of: " #") { return v[..<hash.lowerBound].trimmingCharacters(in: .whitespaces) }
        return v
    }
}

public enum CredentialSource: String, Codable, Sendable {
    case keychain, environment, dotenv, configFile, demo
    public var label: String {
        switch self {
        case .keychain: return "Keychain"
        case .environment: return "FACTORY_API_KEY"
        case .dotenv: return "~/.env"
        case .configFile: return "~/.config/droid-hud/config.json"
        case .demo: return "Demo"
        }
    }
}

public struct ResolvedCredentials: Sendable, Hashable {
    public var credentials: APICredentials
    public var source: CredentialSource
}

/// Finds an API key: Keychain first (what the user typed in Settings), then the
/// `FACTORY_API_KEY` environment variable, then `~/.env`, then the config file.
public enum CredentialResolver {
    public static func resolve(keychainKey: String?, environment: [String: String] = ProcessInfo.processInfo.environment,
                               dotenv: DotEnvFile? = DotEnvFile.load(),
                               config: HUDConfigFile? = HUDConfigFile.load(), baseURLOverride: String? = nil,
                               orgId: String? = nil) -> ResolvedCredentials? {
        let base = URL(string: baseURLOverride ?? environment["FACTORY_API_BASE_URL"] ?? dotenv?.baseURL ?? config?.baseURL ?? "")
            .flatMap { $0.scheme == nil ? nil : $0 } ?? APICredentials.defaultBaseURL
        func clean(_ s: String?) -> String? {
            guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
            return t
        }
        let org = orgId ?? config?.orgId
        if let k = clean(keychainKey) { return .init(credentials: .init(apiKey: k, baseURL: base, orgId: org), source: .keychain) }
        if let k = clean(environment["FACTORY_API_KEY"]) { return .init(credentials: .init(apiKey: k, baseURL: base, orgId: org), source: .environment) }
        if let k = clean(dotenv?.apiKey) { return .init(credentials: .init(apiKey: k, baseURL: base, orgId: org), source: .dotenv) }
        if let k = clean(config?.apiKey) { return .init(credentials: .init(apiKey: k, baseURL: base, orgId: org), source: .configFile) }
        return nil
    }

    /// Masks a key for display: "fk-abc…wxyz".
    public static func mask(_ key: String) -> String {
        guard key.count > 10 else { return String(repeating: "•", count: key.count) }
        return key.prefix(5) + "…" + key.suffix(4)
    }

    /// Cheap sanity check before saving a pasted key.
    public static func looksLikeAPIKey(_ key: String) -> Bool {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return k.count >= 20 && !k.contains(" ") && k.unicodeScalars.allSatisfy { $0.isASCII }
    }
}

/// A named API key target (an org or account). Keys live in the Keychain under `keychainAccount`.
public struct APIProfile: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var baseURL: String
    public var orgId: String?
    public var webBaseURL: String
    public var accentHex: String

    public init(id: UUID = UUID(), name: String, baseURL: String = APICredentials.defaultBaseURL.absoluteString,
                orgId: String? = nil, webBaseURL: String = FactoryLinks.defaultWebBase, accentHex: String = "#7C5CFF") {
        self.id = id; self.name = name; self.baseURL = baseURL; self.orgId = orgId; self.webBaseURL = webBaseURL; self.accentHex = accentHex
    }

    public var keychainAccount: String { "profile-\(id.uuidString)" }
    public static let `default` = APIProfile(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Personal")
}

public enum FactoryLinks {
    public static let defaultWebBase = "https://app.factory.ai"

    public static func session(_ id: String, webBase: String = defaultWebBase) -> URL? {
        URL(string: trimmed(webBase) + "/sessions/\(id)")
    }
    public static func automation(_ id: String, webBase: String = defaultWebBase) -> URL? {
        URL(string: trimmed(webBase) + "/automations/\(id)")
    }
    public static func computers(webBase: String = defaultWebBase) -> URL? { URL(string: trimmed(webBase) + "/computers") }
    public static func apiKeys(webBase: String = defaultWebBase) -> URL? { URL(string: trimmed(webBase) + "/settings/api-keys") }
    /// Opens a session in the Factory desktop app when it is installed.
    public static func desktopSession(_ id: String) -> URL? { URL(string: "factory://sessions/\(id)") }

    static func trimmed(_ s: String) -> String { s.hasSuffix("/") ? String(s.dropLast()) : s }
}
