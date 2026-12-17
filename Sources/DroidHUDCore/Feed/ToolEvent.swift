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

/// Turns absolute paths into a repository name plus a path inside it. Results are cached per folder.
public final class PathRelativizer: @unchecked Sendable {
    private let home: String
    private let isRepoRoot: (String) -> Bool
    private let lock = NSLock()
    private var roots: [String: String?] = [:]

    /// - Parameter isRepoRoot: whether a folder is the top of a repository; by default, whether it has `.git`.
    public init(home: String = NSHomeDirectory(),
                isRepoRoot: @escaping (String) -> Bool = { FileManager.default.fileExists(atPath: $0 + "/.git") }) {
        self.home = home.hasSuffix("/") ? String(home.dropLast()) : home
        self.isRepoRoot = isRepoRoot
    }

    public func locate(_ raw: String) -> (repo: String?, path: String) {
        var path = raw
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        guard path.hasPrefix("/") else { return (nil, path) }
        if let root = repoRoot(containing: path) {
            let name = (root as NSString).lastPathComponent
            return (name, path == root ? "." : String(path.dropFirst(root.count + 1)))
        }
        if path == home { return (nil, "~") }
        if path.hasPrefix(home + "/") { return (nil, "~/" + path.dropFirst(home.count + 1)) }
        return (nil, path)
    }

    private func repoRoot(containing path: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        if roots.count > 4096 { roots = [:] }
        var visited: [String] = []
        var dir = path
        var found: String?
        while dir.count > 1 && dir != home {
            if let cached = roots[dir] { found = cached; break }
            visited.append(dir)
            if isRepoRoot(dir) { found = dir; break }
            dir = (dir as NSString).deletingLastPathComponent
        }
        for v in visited { roots[v] = found }
        return found
    }
}
