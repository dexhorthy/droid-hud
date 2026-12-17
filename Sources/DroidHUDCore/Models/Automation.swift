import Foundation

public struct Automation: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var status: String?
    public var triggerType: String?
    public var schedule: String?
    public var description: String?
    public var model: String?
    public var runCount: Int?
    public var createdAt: EpochMillis?
    public var updatedAt: EpochMillis?
    public var nextExpectedRunAt: EpochMillis?
    public var computerName: String?
    public var targetSessionId: String?
    public var canWrite: Bool?
    public var prompt: String?
    public var pausedReason: String?
    public var lastRunAt: String?
    public var lastRunStatus: String?
    public var workstreamId: String?
    public var reasoningEffort: String?

    public init(id: String, name: String, status: String?, triggerType: String?, schedule: String?,
                runCount: Int? = nil, nextExpectedRunAt: EpochMillis? = nil, computerName: String? = nil) {
        self.id = id; self.name = name; self.status = status; self.triggerType = triggerType
        self.schedule = schedule; self.runCount = runCount; self.nextExpectedRunAt = nextExpectedRunAt
        self.computerName = computerName
    }

    public var isActive: Bool { (status ?? "active") == "active" }
}

public struct AutomationList: Codable, Sendable {
    public var automations: [Automation]
}

public enum RunOutcome: String, Codable, Hashable, Sendable {
    case success, failure, unknown
    public init(from decoder: Decoder) throws {
        self = RunOutcome(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .unknown
    }
}

public struct AutomationRun: Codable, Hashable, Sendable, Identifiable {
    public var sessionId: String
    public var runId: String?
    public var type: String?
    public var status: SessionStatus
    public var outcome: RunOutcome?
    public var failureReason: String?
    public var errorMessage: String?
    public var startedAt: Double
    public var completedAt: Double?
    public var factoryStandardCredits: Double?
    public var triggerSource: String?

    public var id: String { runId ?? sessionId }

    public init(sessionId: String, runId: String?, status: SessionStatus, outcome: RunOutcome?, startedAt: Double,
                completedAt: Double? = nil, triggerSource: String? = nil, errorMessage: String? = nil) {
        self.sessionId = sessionId; self.runId = runId; self.status = status; self.outcome = outcome
        self.startedAt = startedAt; self.completedAt = completedAt; self.triggerSource = triggerSource
        self.errorMessage = errorMessage
    }

    public var duration: TimeInterval? {
        completedAt.map { ($0 - startedAt) / 1000 }
    }
}

public struct AutomationRunList: Codable, Sendable {
    public var runs: [AutomationRun]
    public var pagination: Pagination?
}

public struct RunStatsDay: Codable, Hashable, Sendable {
    public var date: String
    public var total: Int
    public var completed: Int
    public var failed: Int?
    public init(date: String, total: Int, completed: Int, failed: Int? = nil) {
        self.date = date; self.total = total; self.completed = completed; self.failed = failed
    }
}

public struct AutomationRunStats: Codable, Hashable, Sendable {
    public var windowDays: Int
    public var totalRuns: Int
    public var completedRuns: Int
    public var daily: [RunStatsDay]
    public init(windowDays: Int, totalRuns: Int, completedRuns: Int, daily: [RunStatsDay]) {
        self.windowDays = windowDays; self.totalRuns = totalRuns; self.completedRuns = completedRuns; self.daily = daily
    }
}
