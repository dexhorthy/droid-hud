import Foundation

/// One tool call a droid made, reduced to what a view may show: which tool, when, and where.
/// It never holds file contents, tool output, message text or command arguments.
public struct ToolEvent: Identifiable, Hashable, Codable, Sendable {
    /// Session id and tool-use id, so the same call read twice is kept once.
    public let id: String
    /// The droid's session id (the transcript file name), which is also its `ModeDroid.id`.
    public let sessionId: String
    public let time: Date
    /// Tool name as the droid called it: "Read", "Edit", "Execute", "Script", ...
    public let tool: String
    /// Folder name of the git repository the path is in, when there is one.
    public let repo: String?
    /// Path relative to `repo`, or "~/..." under the home folder, or the path as given.
    public let path: String?
    /// For shell commands, the program and at most one known subcommand ("git status", "swift build").
    public let program: String?

    public init(id: String, sessionId: String, time: Date, tool: String, repo: String? = nil, path: String? = nil,
                program: String? = nil) {
        self.id = id; self.sessionId = sessionId; self.time = time; self.tool = tool
        self.repo = repo; self.path = path; self.program = program
    }

    /// The path or program, middle-truncated to `maxCharacters`, for one line of text.
    public func target(maxCharacters: Int = 40) -> String? {
        guard let t = path ?? program else { return nil }
        return DroidTitles.middleTruncate(t, maxCharacters: maxCharacters)
    }

    /// The broad kind of work, for views that colour or group by it.
    public var kind: Kind { Kind(tool: tool) }

    public enum Kind: String, CaseIterable, Sendable {
        case read, write, search, run, other

        public init(tool: String) {
            switch tool {
            case "Read", "View": self = .read
            case "Edit", "Create", "MultiEdit", "Write", "ApplyPatch": self = .write
            case "Grep", "Glob", "LS", "WebSearch", "FetchUrl": self = .search
            case "Execute", "Script", "Bash": self = .run
            default: self = .other
            }
        }
    }
}

/// The most recent tool events, oldest first, at most `capacity`, each id once.
public struct EventRing: Sendable {
    public let capacity: Int
    public private(set) var events: [ToolEvent] = []
    private var ids: Set<String> = []

    public init(capacity: Int = 2000) { self.capacity = max(1, capacity) }

    /// Adds the events not already held and returns how many were added.
    @discardableResult
    public mutating func append<S: Sequence>(_ new: S) -> Int where S.Element == ToolEvent {
        var added = 0, ordered = true
        for e in new where !ids.contains(e.id) {
            if let last = events.last, e.time < last.time { ordered = false }
            events.append(e); ids.insert(e.id); added += 1
        }
        guard added > 0 else { return 0 }
        if !ordered { events.sort { $0.time < $1.time } }
        if events.count > capacity {
            let drop = events.count - capacity
            for e in events.prefix(drop) { ids.remove(e.id) }
            events.removeFirst(drop)
        }
        return added
    }

    public mutating func removeAll() { events = []; ids = [] }
}

/// Turns absolute paths into a repository name plus a path inside it, from strings alone: it never
/// touches the disk, so paths a droid names can't trigger privacy prompts or stall on a network mount.
///
/// The repository is the session's working folder (from the transcript) when the path is inside it.
/// Otherwise, a folder that holds a usual top-level entry (`Sources`, `src`, `Package.swift`, ...) is taken
/// as the repository. Anything else is shown under `~/` or as given.
public struct PathRelativizer: Sendable {
    private let home: String

    public init(home: String = NSHomeDirectory()) {
        self.home = Self.trimmed(home)
    }

    /// Top-level entries that mark the folder holding them as a repository.
    static let rootMarkers: Set<String> = [
        "Sources", "src", "Tests", "tests", "test", "lib", "docs", "scripts", "packages", "apps", "cmd", "internal",
        "pkg", ".github", "Package.swift", "package.json", "Cargo.toml", "go.mod", "pyproject.toml", "Makefile",
        "README.md",
    ]

    /// Parts of a path that suggest it names a credential; such paths are not shown at all.
    static let credentialWords = ["token", "secret", "passw", "bearer", "apikey", "api_key", "api-key", "id_rsa", "id_ed25519"]
    static let credentialPrefixes = ["sk-", "ghp_", "gho_", "ghs_", "github_pat", "xox", ".env"]

    static func looksLikeCredential(_ part: Substring) -> Bool {
        let p = part.lowercased()
        return credentialWords.contains(where: p.contains) || credentialPrefixes.contains(where: p.hasPrefix)
            || p.hasSuffix(".pem") || p.hasPrefix("credentials")
    }

    /// The repository and path to show for `raw`, or nil when the path looks like it names a credential.
    /// - Parameter cwd: the session's working folder, when the transcript recorded one.
    public func locate(_ raw: String, cwd: String? = nil) -> (repo: String?, path: String)? {
        let path = Self.trimmed(raw)
        guard !path.isEmpty else { return nil }
        if path.split(separator: "/").contains(where: Self.looksLikeCredential) { return nil }

        let work = cwd.map(Self.trimmed).flatMap { $0.hasPrefix("/") && $0 != "/" && $0 != home ? $0 : nil }
        guard path.hasPrefix("/") else { return (work.map(Self.name), path) }
        if let work {
            if path == work { return (Self.name(work), ".") }
            if path.hasPrefix(work + "/") { return (Self.name(work), String(path.dropFirst(work.count + 1))) }
        }
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        // The first marker wins; the folder before it must sit below the home folder or two levels deep.
        if let i = parts.indices.first(where: { $0 > 0 && Self.rootMarkers.contains(parts[$0]) }) {
            let root = "/" + parts[..<i].joined(separator: "/")
            if root.hasPrefix(home + "/") || (!root.hasPrefix(home) && i >= 2) {
                return (parts[i - 1], parts[i...].joined(separator: "/"))
            }
        }
        if path == home { return (nil, "~") }
        if path.hasPrefix(home + "/") { return (nil, "~/" + path.dropFirst(home.count + 1)) }
        return (nil, path)
    }

    private static func name(_ folder: String) -> String {
        String(folder.split(separator: "/").last ?? Substring(folder))
    }

    private static func trimmed(_ s: String) -> String {
        var p = s
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }
}
