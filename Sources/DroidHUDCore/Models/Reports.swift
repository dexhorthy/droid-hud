import Foundation

// Models for the read-only endpoints behind `droidhud usage`, `readiness`, `wiki`,
// `environments`, `computer` and `automation`. Fields the HUD doesn't show are left out;
// everything the spec marks optional is optional here, so new fields never break decoding.

// MARK: Readiness reports

public struct ModelUsed: Codable, Hashable, Sendable {
    public var id: String
    public var reasoningEffort: String?
    public init(id: String, reasoningEffort: String? = nil) { self.id = id; self.reasoningEffort = reasoningEffort }
}

/// One row of `GET /api/v0/readiness-reports`. `report` is free-form in the spec.
public struct ReadinessReport: Codable, Hashable, Sendable, Identifiable {
    public var reportId: String
    public var createdAt: Double
    public var sourceSessionId: String
    public var ownerUserId: String?
    public var repoUrl: String?
    public var report: JSONValue?
    public var commitHash: String?
    public var branch: String?
    public var hasLocalChanges: Bool?
    public var modelUsed: ModelUsed?
    public var droidVersion: String?
    public var privacyLevel: String?

    public var id: String { reportId }
    public var created: Date { Date(timeIntervalSince1970: createdAt / 1000) }

    public init(reportId: String, createdAt: Double, sourceSessionId: String, repoUrl: String? = nil,
                report: JSONValue? = nil, branch: String? = nil) {
        self.reportId = reportId; self.createdAt = createdAt; self.sourceSessionId = sourceSessionId
        self.repoUrl = repoUrl; self.report = report; self.branch = branch
    }

    /// "owner/repo" for GitHub URLs, otherwise the URL itself.
    public var repoLabel: String { repoUrl.map(RepoURL.label) ?? "unknown repo" }

    /// The readiness level when the report carries one. The spec leaves `report` untyped,
    /// so this only looks at the obvious top-level keys and says nothing when they're absent.
    public var level: String? {
        for key in ["level", "readinessLevel", "overallLevel", "currentLevel"] {
            if let v = report?[key] {
                if let s = v.stringValue { return s }
                if case .number(let n) = v { return String(Int(n)) }
            }
        }
        return nil
    }
}

public struct ReadinessReportList: Codable, Sendable {
    public var reports: [ReadinessReport]
    public var pagination: Pagination?
}

// MARK: Wiki

public struct WikiPageNode: Codable, Hashable, Sendable, Identifiable {
    public var pageId: String
    public var title: String
    public var path: String
    public var order: Int
    public var children: [WikiPageNode]

    public var id: String { pageId }
    public init(pageId: String, title: String, path: String, order: Int, children: [WikiPageNode] = []) {
        self.pageId = pageId; self.title = title; self.path = path; self.order = order; self.children = children
    }

    enum CodingKeys: String, CodingKey { case pageId, title, path, order, children }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        pageId = try c.decode(String.self, forKey: .pageId)
        title = try c.decode(String.self, forKey: .title)
        path = try c.decode(String.self, forKey: .path)
        order = try c.decodeIfPresent(Int.self, forKey: .order) ?? 0
        children = (try c.decodeIfPresent([WikiPageNode?].self, forKey: .children) ?? []).compactMap { $0 }
    }

    /// Number of pages in this subtree, this one included.
    public var totalCount: Int { 1 + children.reduce(0) { $0 + $1.totalCount } }
}

public struct WikiVideoOverview: Codable, Hashable, Sendable {
    public var status: String
    public var durationSeconds: Double?
    public var playbackUrl: String?
}

public struct WikiRun: Codable, Hashable, Sendable, Identifiable {
    public var wikiRunId: String
    public var createdAt: Double
    public var sourceSessionId: String?
    public var repoUrl: String
    public var commitHash: String
    public var branch: String
    public var hasLocalChanges: Bool?
    public var modelUsed: ModelUsed?
    public var privacyLevel: String?
    public var pageCount: Int
    public var pageTree: [WikiPageNode]?
    public var videoOverview: WikiVideoOverview?

    public var id: String { wikiRunId }
    public var created: Date { Date(timeIntervalSince1970: createdAt / 1000) }
    public var repoLabel: String { RepoURL.label(repoUrl) }

    public init(wikiRunId: String, createdAt: Double, repoUrl: String, commitHash: String, branch: String,
                pageCount: Int, pageTree: [WikiPageNode]? = nil) {
        self.wikiRunId = wikiRunId; self.createdAt = createdAt; self.repoUrl = repoUrl; self.commitHash = commitHash
        self.branch = branch; self.pageCount = pageCount; self.pageTree = pageTree
    }
}

public struct WikiRunList: Codable, Sendable {
    public var wikiRuns: [WikiRun]
}

// MARK: Environments

public struct EnvironmentBuild: Codable, Hashable, Sendable {
    public var id: String
    public var status: String
    public var trigger: String?
    public var failureReason: String?
    public var failureCategory: String?
    public var createdAt: Double?
    public var startedAt: Double?
    public var finishedAt: Double?
}

public struct EnvironmentRepository: Codable, Hashable, Sendable {
    public var url: String
}

public struct FactoryEnvironment: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var scope: String?
    public var status: String
    public var isDefault: Bool?
    public var repositories: [EnvironmentRepository]?
    public var latestBuild: EnvironmentBuild?
    public var lastSuccessfulBuildAt: Double?
    public var failureReason: String?
    public var createdAt: Double
    public var updatedAt: Double

    public init(id: String, name: String, scope: String? = nil, status: String, isDefault: Bool? = nil,
                latestBuild: EnvironmentBuild? = nil, createdAt: Double, updatedAt: Double) {
        self.id = id; self.name = name; self.scope = scope; self.status = status; self.isDefault = isDefault
        self.latestBuild = latestBuild; self.createdAt = createdAt; self.updatedAt = updatedAt
    }

    public var isReady: Bool { status == "ready" }
    public var isFailed: Bool { status == "failed" }
}

public struct EnvironmentList: Codable, Sendable {
    public var environments: [FactoryEnvironment]
    public var defaultEnvironmentId: String?
    public var hiddenOrganizationEnvironmentCount: Int?
}

// MARK: Computers and automations

public struct ComputerProviderList: Codable, Sendable {
    public var providers: [String]
}

public struct AutomationDefaultTarget: Codable, Hashable, Sendable {
    public var available: Bool
    public var needsSetup: Bool
    public var serviceAccountName: String?
    public var machineType: String?
    public var environmentName: String?
    public var serviceAccountRequired: Bool?
}

public struct AutomationRunAlert: Codable, Hashable, Sendable, Identifiable {
    public var runId: String
    public var failureReason: String?
    public var errorMessage: String?
    public var startedAt: Double
    public var executionLocation: String?
    public var triggerSource: String?
    public var id: String { runId }
    public var started: Date { Date(timeIntervalSince1970: startedAt / 1000) }
}

public struct AutomationAlertEvent: Codable, Hashable, Sendable, Identifiable {
    public var eventId: String
    public var eventType: String
    public var occurredAt: Double
    public var reason: String?
    public var consecutiveFailureCount: Int?
    public var id: String { eventId }
}

public struct AutomationOutage: Codable, Hashable, Sendable, Identifiable {
    public var eventId: String
    public var firstMissedSlot: Double
    public var schedule: String
    public var missedSlotCount: Int?
    public var recoveredAt: Double?
    public var id: String { eventId }
    public var isOngoing: Bool { recoveredAt == nil }
}

/// `GET /api/v0/automations/{id}/run-alerts`: failed runs, pauses and missed schedules.
public struct AutomationRunAlerts: Codable, Sendable {
    public var alerts: [AutomationRunAlert]
    public var events: [AutomationAlertEvent]?
    public var outages: [AutomationOutage]?
    public var pagination: Pagination?
}

// MARK: Usage

public struct UsageWindow: Codable, Hashable, Sendable {
    public var usedPercent: Double
    public var windowEnd: String?
    public var secondsRemaining: Double?
    public var unlimited: Bool?
    public init(usedPercent: Double, windowEnd: String? = nil, secondsRemaining: Double? = nil, unlimited: Bool? = nil) {
        self.usedPercent = usedPercent; self.windowEnd = windowEnd; self.secondsRemaining = secondsRemaining; self.unlimited = unlimited
    }
}

public struct UsageWindows: Codable, Hashable, Sendable {
    public var fiveHour: UsageWindow
    public var weekly: UsageWindow
    public var monthly: UsageWindow
    public init(fiveHour: UsageWindow, weekly: UsageWindow, monthly: UsageWindow) {
        self.fiveHour = fiveHour; self.weekly = weekly; self.monthly = monthly
    }
    public var all: [(name: String, window: UsageWindow)] { [("5 hours", fiveHour), ("week", weekly), ("month", monthly)] }
}

public struct UsageLimits: Codable, Hashable, Sendable {
    public var standard: UsageWindows
    public var core: UsageWindows
    public init(standard: UsageWindows, core: UsageWindows) { self.standard = standard; self.core = core }
}

/// One day of `GET /api/v1/analytics/tokens`. Only org admins with a human key can read it.
public struct TokenAnalyticsDay: Codable, Hashable, Sendable {
    public struct ModelUsage: Codable, Hashable, Sendable {
        public var modelId: String?
        public var modelTier: String?
        public var billableTokens: Double
        enum CodingKeys: String, CodingKey {
            case modelId = "model_id", modelTier = "model_tier", billableTokens = "billable_tokens"
        }
    }
    public var date: String
    public var groupKey: String?
    public var billableTokens: Double?
    public var inputTokens: Double?
    public var outputTokens: Double?
    public var cacheReadTokens: Double?
    public var cacheWriteTokens: Double?
    public var byModel: [ModelUsage]?

    enum CodingKeys: String, CodingKey {
        case date, groupKey = "group_key", billableTokens = "billable_tokens", inputTokens = "input_tokens"
        case outputTokens = "output_tokens", cacheReadTokens = "cache_read_tokens", cacheWriteTokens = "cache_write_tokens"
        case byModel = "by_model"
    }
}

public struct TokenAnalytics: Codable, Sendable {
    public var data: [TokenAnalyticsDay]
    public var totalBillable: Double { data.reduce(0) { $0 + ($1.billableTokens ?? 0) } }
    /// Days oldest first. The API lists the newest day first, which draws charts backwards.
    public var chronological: [TokenAnalyticsDay] { data.sorted { $0.date < $1.date } }
}

// MARK: Helpers

public enum RepoURL {
    /// "owner/repo" for GitHub and GitLab URLs (with or without `.git`), otherwise the input.
    public static func label(_ url: String) -> String {
        var s = url
        for prefix in ["https://", "http://", "git@"] where s.hasPrefix(prefix) { s.removeFirst(prefix.count) }
        if s.hasSuffix(".git") { s.removeLast(4) }
        s = s.replacingOccurrences(of: ":", with: "/")
        let parts = s.split(separator: "/")
        guard parts.count >= 3 else { return url }
        return parts.suffix(2).joined(separator: "/")
    }
}
