import Foundation

/// One independently fetched part of the workspace page: its value, or why it couldn't load.
public enum WorkspaceLoad<Value: Sendable>: Sendable {
    case loaded(Value)
    case failed(APIError)

    public var value: Value? {
        if case .loaded(let v) = self { return v }
        return nil
    }

    public var error: APIError? {
        if case .failed(let e) = self { return e }
        return nil
    }

    public var isForbidden: Bool {
        if case .failed(.forbidden) = self { return true }
        return false
    }

    /// What to show instead of the content. A 403 means this key lacks the role, which no
    /// retry fixes, so it reads as a statement about the key rather than an error.
    public func errorMessage(resource: String) -> String? {
        guard let e = error else { return nil }
        if case .forbidden = e { return "This key can't read \(resource)." }
        return e.description
    }

    static func capture(_ work: () async throws -> Value) async -> WorkspaceLoad<Value> {
        do { return .loaded(try await work()) } catch {
            return .failed((error as? APIError) ?? .transport(String(describing: error)))
        }
    }
}

/// Plan limits plus the last week of token analytics, which only org admins with a human key can read.
public struct WorkspaceUsage: Sendable {
    public var limits: BillingLimits
    public var tokens: WorkspaceLoad<TokenAnalytics>

    public init(limits: BillingLimits, tokens: WorkspaceLoad<TokenAnalytics>) { self.limits = limits; self.tokens = tokens }

    /// A one-line explanation when token analytics are unavailable; nil when they loaded.
    public var tokensNote: String? {
        switch tokens {
        case .loaded: return nil
        case .failed(.forbidden): return "Token analytics need an org admin's personal API key; this key can't read them."
        case .failed(let e): return "Token analytics unavailable: \(e.description)"
        }
    }
}

public struct WorkspaceEnvironments: Sendable {
    /// Default first, then by name.
    public var environments: [FactoryEnvironment]
    public var defaultEnvironmentId: String?
    public var hiddenCount: Int

    public init(_ list: EnvironmentList) {
        defaultEnvironmentId = list.defaultEnvironmentId
        hiddenCount = max(0, list.hiddenOrganizationEnvironmentCount ?? 0)
        let defaultId = list.defaultEnvironmentId
        environments = list.environments.sorted {
            let a = WorkspaceOverview.isDefault($0, defaultId: defaultId), b = WorkspaceOverview.isDefault($1, defaultId: defaultId)
            if a != b { return a }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    public func isDefault(_ env: FactoryEnvironment) -> Bool { WorkspaceOverview.isDefault(env, defaultId: defaultEnvironmentId) }

    public var hiddenNote: String? {
        guard hiddenCount > 0 else { return nil }
        return hiddenCount == 1 ? "1 more organization environment is hidden from this key."
            : "\(hiddenCount) more organization environments are hidden from this key."
    }
}

/// Everything on the dashboard's Workspace page. Each part loads and fails on its own.
public struct WorkspaceOverview: Sendable {
    public var usage: WorkspaceLoad<WorkspaceUsage>
    /// Newest report per repository, newest first.
    public var readiness: WorkspaceLoad<[ReadinessReport]>
    /// Newest first.
    public var wikis: WorkspaceLoad<[WikiRun]>
    public var environments: WorkspaceLoad<WorkspaceEnvironments>
    public var loadedAt: Date

    public init(usage: WorkspaceLoad<WorkspaceUsage>, readiness: WorkspaceLoad<[ReadinessReport]>,
                wikis: WorkspaceLoad<[WikiRun]>, environments: WorkspaceLoad<WorkspaceEnvironments>, loadedAt: Date) {
        self.usage = usage; self.readiness = readiness; self.wikis = wikis; self.environments = environments; self.loadedAt = loadedAt
    }

    // MARK: Helpers

    /// Keeps the newest report for each repository (reports without one are kept as-is), newest first.
    public static func latestPerRepo(_ reports: [ReadinessReport]) -> [ReadinessReport] {
        var newest: [String: ReadinessReport] = [:]
        for r in reports {
            let key = r.repoUrl.map(RepoURL.label) ?? "report:\(r.reportId)"
            if let current = newest[key], current.createdAt >= r.createdAt { continue }
            newest[key] = r
        }
        return newest.values.sorted { ($0.createdAt, $1.reportId) > ($1.createdAt, $0.reportId) }
    }

    public static func sortedWikis(_ runs: [WikiRun]) -> [WikiRun] {
        runs.sorted { ($0.createdAt, $1.wikiRunId) > ($1.createdAt, $0.wikiRunId) }
    }

    public static func isDefault(_ env: FactoryEnvironment, defaultId: String?) -> Bool {
        env.isDefault == true || (defaultId != nil && env.id == defaultId)
    }

    /// Top-level wiki pages in their display order.
    public static func topPages(_ run: WikiRun) -> [WikiPageNode] {
        (run.pageTree ?? []).sorted { $0.order < $1.order }
    }

    public enum EnvironmentHealth: Sendable, Equatable { case ready, failed, building }

    public static func health(_ env: FactoryEnvironment) -> EnvironmentHealth {
        if env.isReady { return .ready }
        if env.isFailed { return .failed }
        return .building
    }

    /// Why a failed environment failed, from its latest build or the environment itself.
    public static func failureReason(_ env: FactoryEnvironment) -> String? {
        guard env.isFailed else { return nil }
        return env.latestBuild?.failureReason ?? env.failureReason
    }

    /// When the latest build finished, started or was queued, whichever is newest known.
    public static func latestBuildDate(_ env: FactoryEnvironment) -> Date? {
        guard let b = env.latestBuild, let ms = b.finishedAt ?? b.startedAt ?? b.createdAt else { return nil }
        return Date(timeIntervalSince1970: ms / 1000)
    }
}

// MARK: Usage meters

public enum UsageMeter {
    public enum Band: Sendable, Equatable { case normal, warning, critical }

    public static let warningThreshold = 0.7
    public static let criticalThreshold = 0.9

    /// Used share of the window, clamped to 0...1.
    public static func fraction(_ w: UsageWindow) -> Double { min(max(w.usedPercent / 100, 0), 1) }

    public static func band(_ fraction: Double) -> Band {
        if fraction >= criticalThreshold { return .critical }
        if fraction >= warningThreshold { return .warning }
        return .normal
    }

    public static func band(_ w: UsageWindow) -> Band { band(fraction(w)) }

    public static func percentText(_ w: UsageWindow) -> String {
        w.unlimited == true ? "unlimited" : "\(Int(w.usedPercent.rounded()))%"
    }

    /// "resets in 2h 30m", from `secondsRemaining` or else `windowEnd`; nil for unlimited windows or no data.
    /// `secondsRemaining` counts from the fetch, so pass `fetchedAt` to keep it right on a page that isn't refetched.
    public static func resetsIn(_ w: UsageWindow, now: Date = Date(), fetchedAt: Date? = nil) -> String? {
        if w.unlimited == true { return nil }
        var seconds = w.secondsRemaining.map { $0 - (fetchedAt.map { now.timeIntervalSince($0) } ?? 0) }
        if seconds == nil, let end = w.windowEnd.flatMap(parseISO) { seconds = end.timeIntervalSince(now) }
        guard let s = seconds else { return nil }
        return s <= 0 ? "resetting now" : "resets in " + HUDFormat.duration(s)
    }

    static func parseISO(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }
}

// MARK: Loading

/// Fetches the Workspace page's four parts in parallel. Never throws: each part carries its own failure.
public struct WorkspaceLoader: Sendable {
    public let client: FactoryClient
    public var maxReadinessReports: Int

    public init(client: FactoryClient, maxReadinessReports: Int = 50) {
        self.client = client; self.maxReadinessReports = maxReadinessReports
    }

    public func load(now: Date = Date()) async -> WorkspaceOverview {
        let client = self.client
        let maxReports = maxReadinessReports
        async let usage = WorkspaceLoad<WorkspaceUsage>.capture { try await Self.usage(client, now: now) }
        async let readiness = WorkspaceLoad<[ReadinessReport]>.capture {
            WorkspaceOverview.latestPerRepo(try await client.allReadinessReports(max: maxReports))
        }
        async let wikis = WorkspaceLoad<[WikiRun]>.capture { WorkspaceOverview.sortedWikis(try await client.wikiRuns()) }
        async let envs = WorkspaceLoad<WorkspaceEnvironments>.capture { WorkspaceEnvironments(try await client.environments()) }
        return await WorkspaceOverview(usage: usage, readiness: readiness, wikis: wikis, environments: envs, loadedAt: now)
    }

    static func usage(_ client: FactoryClient, now: Date) async throws -> WorkspaceUsage {
        async let tokens = WorkspaceLoad<TokenAnalytics>.capture {
            try await client.tokenAnalytics(from: now.addingTimeInterval(-6 * 86_400), to: now)
        }
        let limits = try await client.billingLimits()
        return WorkspaceUsage(limits: limits, tokens: await tokens)
    }
}
