import Foundation

/// Milliseconds since the Unix epoch, as the Factory API reports timestamps.
public typealias EpochMillis = Int64

extension Date {
    public init(epochMillis: EpochMillis) {
        self.init(timeIntervalSince1970: TimeInterval(epochMillis) / 1000)
    }
    public var epochMillis: EpochMillis { EpochMillis((timeIntervalSince1970 * 1000).rounded()) }
}

public enum SessionStatus: String, Codable, Hashable, Sendable, CaseIterable {
    case idle, pending, running, unknown

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = SessionStatus(rawValue: raw) ?? .unknown
    }
}

public struct Pagination: Codable, Hashable, Sendable {
    public var hasMore: Bool
    public var nextCursor: String?
    public init(hasMore: Bool, nextCursor: String?) { self.hasMore = hasMore; self.nextCursor = nextCursor }
}

public struct SessionTag: Codable, Hashable, Sendable {
    public var name: String
    public var metadata: [String: JSONValue]?
    public init(name: String, metadata: [String: JSONValue]? = nil) { self.name = name; self.metadata = metadata }
}

public struct SessionArtifact: Codable, Hashable, Sendable {
    public var id: String
    public var url: String
    public var title: String?
    public var provider: String?
    public var kind: String?
    public var action: String?
    public var source: String?
    public var createdAt: String?
    public init(id: String, url: String, title: String? = nil, provider: String? = nil, kind: String? = nil) {
        self.id = id; self.url = url; self.title = title; self.provider = provider; self.kind = kind
    }
}

public struct Worktree: Codable, Hashable, Sendable {
    public var branch: String?
    public var path: String?
    public var repoRoot: String?
    public init(branch: String? = nil, path: String? = nil, repoRoot: String? = nil) {
        self.branch = branch; self.path = path; self.repoRoot = repoRoot
    }
}

public struct SessionSettings: Codable, Hashable, Sendable {
    public var model: String?
    public var reasoningEffort: String?
    public var interactionMode: String?
    public var autonomyLevel: String?
    public var autonomyMode: String?
    public var archivedAt: String?
    /// Objects (`name` plus `metadata`) in the spec, like the session's own tags.
    public var tags: [SessionTag]?
    public var worktree: Worktree?
    public init(model: String? = nil, reasoningEffort: String? = nil, worktree: Worktree? = nil) {
        self.model = model; self.reasoningEffort = reasoningEffort; self.worktree = worktree
    }
}

public enum AttentionKind: String, Codable, Hashable, Sendable {
    case permission
    case askUser = "ask-user"
    case unknown

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = AttentionKind(rawValue: raw) ?? .unknown
    }

    public var label: String {
        switch self {
        case .permission: return "Needs permission"
        case .askUser: return "Has a question"
        case .unknown: return "Needs you"
        }
    }
}

public struct Attention: Codable, Hashable, Sendable {
    public var kind: AttentionKind?
    public var since: EpochMillis?
    public init(kind: AttentionKind?, since: EpochMillis?) { self.kind = kind; self.since = since }
}

public struct TokenUsage: Codable, Hashable, Sendable {
    public var inputTokens: Double
    public var outputTokens: Double
    public var cacheCreationTokens: Double
    public var cacheReadTokens: Double
    public var factoryCredits: Double?
    public init(inputTokens: Double = 0, outputTokens: Double = 0, cacheCreationTokens: Double = 0, cacheReadTokens: Double = 0, factoryCredits: Double? = nil) {
        self.inputTokens = inputTokens; self.outputTokens = outputTokens
        self.cacheCreationTokens = cacheCreationTokens; self.cacheReadTokens = cacheReadTokens
        self.factoryCredits = factoryCredits
    }
    public var totalTokens: Double { inputTokens + outputTokens + cacheCreationTokens + cacheReadTokens }
}

public struct SessionComputerRef: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var status: String?
    public var providerStatus: String?
    public var templateId: String?
    public var isOnline: Bool?
    public init(id: String, name: String, status: String? = nil, providerStatus: String? = nil, isOnline: Bool? = nil) {
        self.id = id; self.name = name; self.status = status; self.providerStatus = providerStatus; self.isOnline = isOnline
    }
}

/// A session as returned by the list, detail and children endpoints. The children
/// endpoint adds `attention`, `usage` and `computer`; the others leave them nil.
public struct Session: Codable, Hashable, Sendable, Identifiable {
    public var sessionId: String
    public var title: String?
    public var parentSessionId: String?
    public var status: SessionStatus
    public var messageCount: Int?
    public var createdAt: EpochMillis
    public var updatedAt: EpochMillis
    public var completedAt: EpochMillis?
    public var computerId: String?
    public var sessionSettings: SessionSettings?
    public var tags: [SessionTag]?
    public var artifacts: [SessionArtifact]?
    public var factoryCredits: Double?
    public var attention: Attention?
    public var usage: TokenUsage?
    public var computer: SessionComputerRef?
    public var archivedAt: EpochMillis?

    public var id: String { sessionId }

    enum CodingKeys: String, CodingKey {
        case sessionId, title, status, messageCount, createdAt, updatedAt, completedAt, computerId
        case sessionSettings, tags, artifacts, factoryCredits, attention, usage, computer, archivedAt
        case parentSessionId = "parent_session_id"
    }

    public init(sessionId: String, title: String?, status: SessionStatus, createdAt: EpochMillis, updatedAt: EpochMillis,
                messageCount: Int? = nil, parentSessionId: String? = nil, completedAt: EpochMillis? = nil,
                computerId: String? = nil, sessionSettings: SessionSettings? = nil, tags: [SessionTag]? = nil,
                artifacts: [SessionArtifact]? = nil, factoryCredits: Double? = nil, attention: Attention? = nil,
                usage: TokenUsage? = nil, computer: SessionComputerRef? = nil) {
        self.sessionId = sessionId; self.title = title; self.status = status
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.messageCount = messageCount
        self.parentSessionId = parentSessionId; self.completedAt = completedAt; self.computerId = computerId
        self.sessionSettings = sessionSettings; self.tags = tags; self.artifacts = artifacts
        self.factoryCredits = factoryCredits; self.attention = attention; self.usage = usage; self.computer = computer
    }

    /// Workstream ("mission") metadata, when the session belongs to one.
    public var missionTag: SessionTag? { tags?.first { $0.name.hasPrefix("mission") } }
    public var missionId: String? { missionTag?.metadata?["missionId"]?.stringValue }
    public var missionKind: String? { missionTag?.metadata?["kind"]?.stringValue }
}

public struct SessionList: Codable, Sendable {
    public var sessions: [Session]
    public var pagination: Pagination?
}

public struct WorkstreamPreview: Codable, Hashable, Sendable {
    public var text: String
    public var at: EpochMillis
}

/// One row of `GET /api/v0/sessions/workstreams/home`.
public struct WorkstreamSummary: Codable, Hashable, Sendable, Identifiable {
    public var sessionId: String
    public var title: String?
    public var status: SessionStatus?
    public var access: String?
    public var attention: Attention?
    public var needsActionCount: Int?
    public var preview: WorkstreamPreview?
    public var createdAt: EpochMillis
    public var updatedAt: EpochMillis
    public var id: String { sessionId }

    public init(sessionId: String, title: String?, status: SessionStatus?, attention: Attention? = nil,
                needsActionCount: Int? = nil, preview: WorkstreamPreview? = nil, createdAt: EpochMillis, updatedAt: EpochMillis) {
        self.sessionId = sessionId; self.title = title; self.status = status; self.attention = attention
        self.needsActionCount = needsActionCount; self.preview = preview; self.createdAt = createdAt; self.updatedAt = updatedAt
        self.access = "owner"
    }
}

public struct WorkstreamHomeList: Codable, Sendable {
    public var workstreams: [WorkstreamSummary]
    public var pagination: Pagination?
}

public struct ChildSessionList: Codable, Sendable {
    public var sessions: [Session]
}
