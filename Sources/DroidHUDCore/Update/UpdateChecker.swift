import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A semantic version such as `1.4.0`, `v2.0.0-beta.2` or `0.3`. Build metadata (`+…`) is ignored.
public struct AppVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public var major: Int
    public var minor: Int
    public var patch: Int
    /// Dot-separated pre-release identifiers, empty for a final release.
    public var prerelease: [String]

    public init(major: Int, minor: Int = 0, patch: Int = 0, prerelease: [String] = []) {
        self.major = major; self.minor = minor; self.patch = patch; self.prerelease = prerelease
    }

    public init?(_ string: String) {
        var s = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        if let plus = s.firstIndex(of: "+") { s = String(s[..<plus]) }
        var pre: [String] = []
        if let dash = s.firstIndex(of: "-") {
            pre = s[s.index(after: dash)...].split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard !pre.contains(where: \.isEmpty) else { return nil }
            s = String(s[..<dash])
        }
        let parts = s.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var nums: [Int] = []
        for p in parts {
            guard !p.isEmpty, p.allSatisfy(\.isASCII), let n = Int(p), n >= 0 else { return nil }
            nums.append(n)
        }
        while nums.count < 3 { nums.append(0) }
        self.init(major: nums[0], minor: nums[1], patch: nums[2], prerelease: pre)
    }

    public var isPrerelease: Bool { !prerelease.isEmpty }

    /// The version a build reports. Local bundles are stamped with `git describe` output such as
    /// `v0.2.0-5-gabc1234` (five commits after v0.2.0) or a bare commit hash; those count as the
    /// release they build on, or as `DroidHUDVersion.current` when there is no tag to go on.
    public static func forBuild(_ stamped: String?, fallback: String = DroidHUDVersion.current) -> AppVersion {
        var s = (stamped ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasSuffix("-dirty") { s.removeLast("-dirty".count) }
        if let r = s.range(of: #"-[0-9]+-g[0-9a-f]{4,40}$"#, options: .regularExpression) { s.removeSubrange(r) }
        return AppVersion(s) ?? AppVersion(fallback) ?? AppVersion(major: 0)
    }

    public var description: String {
        "\(major).\(minor).\(patch)" + (prerelease.isEmpty ? "" : "-" + prerelease.joined(separator: "."))
    }

    /// SemVer 2.0 precedence: a pre-release sorts before its final release; numeric identifiers
    /// compare numerically and sort before alphanumeric ones.
    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        if a.major != b.major { return a.major < b.major }
        if a.minor != b.minor { return a.minor < b.minor }
        if a.patch != b.patch { return a.patch < b.patch }
        switch (a.prerelease.isEmpty, b.prerelease.isEmpty) {
        case (true, true), (true, false): return false
        case (false, true): return true
        case (false, false): break
        }
        for (x, y) in zip(a.prerelease, b.prerelease) where x != y {
            switch (Int(x), Int(y)) {
            case let (nx?, ny?): return nx < ny
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return x < y
            }
        }
        return a.prerelease.count < b.prerelease.count
    }
}

/// The fields of a GitHub release that the update check uses
/// (`GET /repos/{owner}/{repo}/releases/latest`).
public struct GitHubRelease: Decodable, Sendable, Equatable {
    public struct Asset: Decodable, Sendable, Equatable {
        public var name: String
        public var size: Int?
        public var downloadURL: URL

        enum CodingKeys: String, CodingKey {
            case name, size
            case downloadURL = "browser_download_url"
        }
    }

    public var tagName: String
    public var name: String?
    public var body: String?
    public var htmlURL: URL
    public var draft: Bool
    public var prerelease: Bool
    public var publishedAt: Date?
    public var assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name, body, draft, prerelease, assets
        case htmlURL = "html_url"
        case publishedAt = "published_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tagName = try c.decode(String.self, forKey: .tagName)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        body = try c.decodeIfPresent(String.self, forKey: .body)
        htmlURL = try c.decode(URL.self, forKey: .htmlURL)
        draft = try c.decodeIfPresent(Bool.self, forKey: .draft) ?? false
        prerelease = try c.decodeIfPresent(Bool.self, forKey: .prerelease) ?? false
        assets = try c.decodeIfPresent([Asset].self, forKey: .assets) ?? []
        if let s = try c.decodeIfPresent(String.self, forKey: .publishedAt) {
            publishedAt = ISO8601DateFormatter().date(from: s)
        } else {
            publishedAt = nil
        }
    }

    public var version: AppVersion? { AppVersion(tagName) }

    /// The disk image to download, falling back to the zipped app.
    public var preferredDownload: Asset? {
        assets.first { $0.name.lowercased().hasSuffix(".dmg") }
            ?? assets.first { $0.name.lowercased().hasSuffix(".zip") && $0.name.lowercased().contains("droidhud") }
    }

    /// Release notes trimmed for an alert: no Markdown headings, at most `limit` characters.
    public func notesExcerpt(limit: Int = 600) -> String {
        let lines = (body ?? "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                var l = String(line)
                while l.hasPrefix("#") { l.removeFirst() }
                return l.trimmingCharacters(in: .whitespaces)
            }
        var text = lines.joined(separator: "\n")
        while text.contains("\n\n\n") { text = text.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > limit else { return text }
        return String(text.prefix(limit - 1)).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }
}

/// What an update check found.
public enum UpdateCheckResult: Sendable, Equatable {
    /// A newer release exists.
    case available(GitHubRelease, current: AppVersion)
    /// The newest release is not newer than this build.
    case upToDate(latest: AppVersion?, current: AppVersion)
    /// The newest release is one the user chose to skip.
    case skipped(GitHubRelease)
    /// The repository has no published releases yet.
    case noReleases
}

public enum UpdateCheckError: Error, Equatable, CustomStringConvertible {
    case rateLimited(resetAt: Date?)
    case http(Int)
    case badCurrentVersion(String)
    case transport(String)
    case decoding(String)

    public var description: String {
        switch self {
        case .rateLimited(let reset):
            if let reset { return "GitHub's rate limit was reached. Try again after \(HUDFormat.timeOfDay(reset))." }
            return "GitHub's rate limit was reached. Try again later."
        case .http(let code): return "GitHub answered with HTTP \(code)."
        case .badCurrentVersion(let v): return "This build's version (\(v)) isn't a release version."
        case .transport(let m): return "Couldn't reach GitHub: \(m)"
        case .decoding(let m): return "Unexpected answer from GitHub: \(m)"
        }
    }
}

/// Checks GitHub releases for a newer Droid HUD. Read-only and unauthenticated: it never sends the
/// Factory API key, and it only reports; downloading and installing stay with the user.
public struct UpdateChecker: Sendable {
    public var repository: String
    public var currentVersion: String
    public var includePrereleases: Bool
    public var apiBase: URL
    let transport: HTTPTransport

    public init(repository: String = DroidHUDVersion.repository,
                currentVersion: String = DroidHUDVersion.current,
                includePrereleases: Bool = false,
                apiBase: URL = URL(string: "https://api.github.com")!,
                transport: HTTPTransport = URLSessionTransport()) {
        self.repository = repository
        self.currentVersion = currentVersion
        self.includePrereleases = includePrereleases
        self.apiBase = apiBase
        self.transport = transport
    }

    /// `releases/latest` never returns drafts or pre-releases; the list endpoint is needed to see
    /// pre-releases.
    var requestURL: URL {
        includePrereleases
            ? apiBase.appendingPathComponent("repos/\(repository)/releases").appending(query: "per_page", "20")
            : apiBase.appendingPathComponent("repos/\(repository)/releases/latest")
    }

    public func check(skipping skippedVersion: String? = nil) async throws -> UpdateCheckResult {
        guard let current = AppVersion(currentVersion) else { throw UpdateCheckError.badCurrentVersion(currentVersion) }
        var req = URLRequest(url: requestURL, timeoutInterval: 20)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("DroidHUD/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let data: Data, response: HTTPURLResponse
        do { (data, response) = try await transport.send(req) } catch let e as APIError {
            throw UpdateCheckError.transport(e.description)
        } catch {
            throw UpdateCheckError.transport(error.localizedDescription)
        }

        switch response.statusCode {
        case 200: break
        case 404: return .noReleases
        case 403, 429:
            if response.value(forHTTPHeaderField: "X-RateLimit-Remaining") == "0" || response.statusCode == 429 {
                let reset = response.value(forHTTPHeaderField: "X-RateLimit-Reset")
                    .flatMap(TimeInterval.init).map { Date(timeIntervalSince1970: $0) }
                throw UpdateCheckError.rateLimited(resetAt: reset)
            }
            throw UpdateCheckError.http(response.statusCode)
        default: throw UpdateCheckError.http(response.statusCode)
        }

        let candidates: [GitHubRelease]
        do {
            candidates = includePrereleases
                ? try JSONDecoder().decode([GitHubRelease].self, from: data)
                : [try JSONDecoder().decode(GitHubRelease.self, from: data)]
        } catch {
            throw UpdateCheckError.decoding(String(describing: error).prefix(160).description)
        }
        return Self.evaluate(candidates, current: current, skipping: skippedVersion,
                             includePrereleases: includePrereleases)
    }

    /// Picks the newest eligible release and compares it with `current`.
    public static func evaluate(_ releases: [GitHubRelease], current: AppVersion, skipping skipped: String? = nil,
                                includePrereleases: Bool = false) -> UpdateCheckResult {
        let eligible = releases
            .filter { !$0.draft && (includePrereleases || !$0.prerelease) }
            .compactMap { r in r.version.map { (r, $0) } }
            .filter { includePrereleases || !$0.1.isPrerelease }
        guard let (latest, latestVersion) = eligible.max(by: { $0.1 < $1.1 }) else {
            return releases.isEmpty ? .noReleases : .upToDate(latest: nil, current: current)
        }
        guard current < latestVersion else { return .upToDate(latest: latestVersion, current: current) }
        if let skipped, AppVersion(skipped) == latestVersion { return .skipped(latest) }
        return .available(latest, current: current)
    }
}

/// When the app should check on its own: at most once per interval, and never while a previous
/// check failed less than an hour ago.
public struct UpdateSchedule: Codable, Equatable, Sendable {
    public var automatic = true
    public var interval: TimeInterval = 24 * 60 * 60
    public var includePrereleases = false
    public var lastChecked: Date?
    public var lastFailure: Date?
    public var skippedVersion: String?

    public init() {}

    public func isDue(now: Date = Date()) -> Bool {
        guard automatic else { return false }
        if let lastFailure, now.timeIntervalSince(lastFailure) < 60 * 60 { return false }
        guard let lastChecked else { return true }
        return now.timeIntervalSince(lastChecked) >= interval || lastChecked > now
    }
}

private extension URL {
    func appending(query name: String, _ value: String) -> URL {
        var c = URLComponents(url: self, resolvingAgainstBaseURL: false)!
        c.queryItems = (c.queryItems ?? []) + [URLQueryItem(name: name, value: value)]
        return c.url!
    }
}
