import Foundation

/// What the HUD shows for a droid, ordered by how urgently it wants the user.
public enum DroidState: String, Codable, Hashable, Sendable, CaseIterable, Comparable {
    case needsInput, running, queued, idle, archived

    var rank: Int {
        switch self {
        case .needsInput: return 0
        case .running: return 1
        case .queued: return 2
        case .idle: return 3
        case .archived: return 4
        }
    }
    public static func < (a: DroidState, b: DroidState) -> Bool { a.rank < b.rank }

    public var label: String {
        switch self {
        case .needsInput: return "Needs you"
        case .running: return "Running"
        case .queued: return "Queued"
        case .idle: return "Idle"
        case .archived: return "Archived"
        }
    }

    /// SF Symbol name for the state (the CLI uses `glyph`).
    public var symbolName: String {
        switch self {
        case .needsInput: return "exclamationmark.bubble.fill"
        case .running: return "bolt.fill"
        case .queued: return "hourglass"
        case .idle: return "checkmark.circle"
        case .archived: return "archivebox"
        }
    }

    public var glyph: String {
        switch self {
        case .needsInput: return "◆"
        case .running: return "●"
        case .queued: return "◌"
        case .idle: return "○"
        case .archived: return "·"
        }
    }
}

public enum SessionRole: String, Codable, Hashable, Sendable {
    case standalone, orchestrator, agent, subagent
}

/// A session enriched with everything the HUD knows about it.
public struct DroidSession: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var status: SessionStatus
    public var state: DroidState
    public var role: SessionRole
    public var attention: Attention?
    public var createdAt: Date
    public var updatedAt: Date
    public var completedAt: Date?
    public var messageCount: Int
    public var model: String?
    public var reasoningEffort: String?
    public var repo: String?
    public var branch: String?
    public var computerId: String?
    public var computerName: String?
    public var computerOnline: Bool?
    public var credits: Double?
    public var usage: TokenUsage?
    public var workstreamId: String?
    public var parentId: String?
    public var pullRequests: [String]
    public var artifactCount: Int
    public var elicitations: [Elicitation]

    public init(id: String, title: String, status: SessionStatus, state: DroidState, role: SessionRole = .standalone,
                createdAt: Date, updatedAt: Date, messageCount: Int = 0) {
        self.id = id; self.title = title; self.status = status; self.state = state; self.role = role
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.messageCount = messageCount
        self.pullRequests = []; self.artifactCount = 0; self.elicitations = []
    }

    public var needsInput: Bool { state == .needsInput }
    public var isActive: Bool { state == .running || state == .queued || state == .needsInput }

    /// How long the droid has been in its current stretch of work (or how long it ran, once done).
    public func elapsed(now: Date = Date()) -> TimeInterval {
        if let done = completedAt, !isActive { return max(0, done.timeIntervalSince(createdAt)) }
        return max(0, now.timeIntervalSince(createdAt))
    }
}

public struct DroidWorkstream: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var status: SessionStatus
    public var attention: Attention?
    public var needsActionCount: Int
    public var preview: String?
    public var previewAt: Date?
    public var createdAt: Date
    public var updatedAt: Date
    /// Ids of the workstream's agent sessions; look them up in the snapshot.
    public var agentIds: [String]

    public init(id: String, title: String, status: SessionStatus, needsActionCount: Int = 0, createdAt: Date, updatedAt: Date, agentIds: [String] = []) {
        self.id = id; self.title = title; self.status = status; self.needsActionCount = needsActionCount
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.agentIds = agentIds
    }

    public var needsInput: Bool { attention != nil || needsActionCount > 0 }

    /// An orchestrator often sits idle while its agents work, so its own status alone
    /// would report a busy workstream as idle.
    public func isActive(_ progress: WorkstreamProgress) -> Bool {
        status == .running || status == .pending || needsInput || progress.isBusy
    }

    /// The orchestrator's status, or what its agents are doing when it is idle but they aren't.
    public func activityLabel(_ progress: WorkstreamProgress) -> String {
        guard status != .running else { return status.rawValue }
        if progress.working > 0 { return "agents working" }
        if progress.waiting > 0 { return "agents waiting" }
        return status.rawValue
    }
}

/// How far a workstream's agents have got.
public struct WorkstreamProgress: Hashable, Sendable {
    public var total: Int
    public var finished: Int
    public var working: Int
    public var waiting: Int

    public init(total: Int = 0, finished: Int = 0, working: Int = 0, waiting: Int = 0) {
        self.total = total; self.finished = finished; self.working = working; self.waiting = waiting
    }

    public var fraction: Double { total == 0 ? 0 : Double(finished) / Double(total) }
    /// Agents still running, queued or waiting on someone.
    public var isBusy: Bool { working > 0 || waiting > 0 }
    /// "3/5 done · 1 working · 1 waiting"
    public var label: String {
        var parts = ["\(finished)/\(total) done"]
        if working > 0 { parts.append("\(working) working") }
        if waiting > 0 { parts.append("\(waiting) waiting") }
        return parts.joined(separator: " · ")
    }
}

public struct AutomationInfo: Codable, Hashable, Sendable, Identifiable {
    public var automation: Automation
    public var recentRuns: [AutomationRun]
    public var id: String { automation.id }
    public init(automation: Automation, recentRuns: [AutomationRun]) { self.automation = automation; self.recentRuns = recentRuns }

    public var lastRun: AutomationRun? { recentRuns.max { $0.startedAt < $1.startedAt } }
    public var successRate: Double? {
        let done = recentRuns.filter { $0.outcome != nil && $0.outcome != .unknown }
        guard !done.isEmpty else { return nil }
        return Double(done.filter { $0.outcome == .success }.count) / Double(done.count)
    }
}

/// Id lookup for a snapshot's sessions, built on first use. Copies of a snapshot share it until
/// one of them changes its sessions, which swaps in a fresh cache.
final class SessionIndex: @unchecked Sendable {
    private let lock = NSLock()
    private var positions: [String: Int]?

    func position(of id: String, in sessions: [DroidSession]) -> Int? {
        lock.lock(); defer { lock.unlock() }
        if positions == nil {
            positions = Dictionary(sessions.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
        return positions?[id]
    }
}

/// Wraps the index so it never affects snapshot equality or hashing.
struct SessionIndexCache: Hashable, Sendable {
    let box = SessionIndex()
    static func == (_: Self, _: Self) -> Bool { true }
    func hash(into _: inout Hasher) {}
}

/// Everything the HUD knows at one moment.
public struct HUDSnapshot: Codable, Hashable, Sendable {
    public var fetchedAt: Date
    public var sessions: [DroidSession] { didSet { index = SessionIndexCache() } }
    public var workstreams: [DroidWorkstream]
    public var computers: [Computer]
    public var automations: [AutomationInfo]
    public var runStats: AutomationRunStats?
    public var identity: Whoami?
    public var health: HealthStatus?
    /// Set when part of this snapshot was carried over from an earlier refresh because a fetch failed:
    /// the time of the last refresh that loaded everything. Nil when the whole roster is current.
    public var staleSince: Date?
    /// Lazily built id → position map for `session(_:)`; replaced whenever `sessions` changes.
    private var index = SessionIndexCache()

    private enum CodingKeys: String, CodingKey {
        case fetchedAt, sessions, workstreams, computers, automations, runStats, identity, health, staleSince
    }

    public init(fetchedAt: Date = Date(), sessions: [DroidSession] = [], workstreams: [DroidWorkstream] = [],
                computers: [Computer] = [], automations: [AutomationInfo] = [], runStats: AutomationRunStats? = nil,
                identity: Whoami? = nil, health: HealthStatus? = nil) {
        self.fetchedAt = fetchedAt; self.sessions = sessions; self.workstreams = workstreams; self.computers = computers
        self.automations = automations; self.runStats = runStats; self.identity = identity; self.health = health
    }

    public static let empty = HUDSnapshot(fetchedAt: Date(timeIntervalSince1970: 0))

    public func session(_ id: String) -> DroidSession? {
        index.box.position(of: id, in: sessions).map { sessions[$0] }
    }
    /// One pass over the sessions rather than a search per agent, which took seconds for
    /// hundreds of workstreams over a 10k-session fleet.
    public func agents(of ws: DroidWorkstream) -> [DroidSession] {
        ws.agentIds.compactMap(session(_:))
    }

    /// Agents of every workstream in one pass, keyed by workstream id. Views that list
    /// many workstreams should use this instead of calling `agents(of:)` per row.
    public func agentsByWorkstream() -> [String: [DroidSession]] {
        Dictionary(workstreams.map { ws in (ws.id, ws.agentIds.compactMap(session(_:))) }, uniquingKeysWith: { a, _ in a })
    }

    /// `progress(of:)` for every workstream in one pass, keyed by workstream id.
    public func workstreamProgress() -> [String: WorkstreamProgress] {
        agentsByWorkstream().mapValues(Self.progress(of:))
    }

    public func progress(of ws: DroidWorkstream) -> WorkstreamProgress {
        Self.progress(of: agents(of: ws))
    }

    public static func progress(of agents: [DroidSession]) -> WorkstreamProgress {
        let agents = agents.filter { $0.state != .archived }
        return WorkstreamProgress(total: agents.count,
                                  finished: agents.filter { $0.state == .idle }.count,
                                  working: agents.filter { $0.state == .running || $0.state == .queued }.count,
                                  waiting: agents.filter(\.needsInput).count)
    }

    public var needsInput: [DroidSession] { sessions.filter(\.needsInput) }
    public var running: [DroidSession] { sessions.filter { $0.state == .running } }
    public func count(_ state: DroidState) -> Int { sessions.filter { $0.state == state }.count }

    /// The single state that best summarises the fleet, for the menu bar icon.
    public var overallState: DroidState {
        sessions.map(\.state).min() ?? .idle
    }
}
