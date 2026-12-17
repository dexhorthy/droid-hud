import Foundation

public struct LoaderOptions: Sendable, Hashable {
    /// Upper bound on sessions fetched per refresh.
    public var maxSessions = 150
    public var includeSubagents = false
    /// Only sessions updated within this window are listed.
    public var lookback: TimeInterval = 7 * 24 * 3600
    /// Workstreams whose children are fetched each refresh, most recently active first.
    public var maxWorkstreamsExpanded = 12
    public var fetchFleet = true
    public var automationRunsPerAutomation = 5
    /// Running standalone sessions checked for pending prompts each refresh.
    public var maxActiveProbes = 12
    public init() {}
}

/// Fetches everything a refresh needs, in parallel where the API allows.
public struct SnapshotLoader: Sendable {
    public let client: FactoryClient
    public var options: LoaderOptions

    public init(client: FactoryClient, options: LoaderOptions = LoaderOptions()) {
        self.client = client; self.options = options
    }

    /// - Parameter previous: used to carry over fleet data when `includeFleet` is false.
    public func load(includeFleet: Bool, previous: HUDSnapshot?, now: Date = Date()) async throws -> HUDSnapshot {
        let opts = options
        let client = self.client
        async let sessionsTask = client.allSessions(maxSessions: opts.maxSessions, excludeSubagents: !opts.includeSubagents,
                                                    updatedAfter: now.addingTimeInterval(-opts.lookback))
        async let workstreamsTask: [WorkstreamSummary] = { (try? await client.homeWorkstreams()) ?? [] }()

        var inputs = SnapshotBuilder.Inputs()
        inputs.sessions = try await sessionsTask
        inputs.workstreams = await workstreamsTask

        let expand = inputs.workstreams
            .filter { $0.status == .running || $0.attention != nil || now.timeIntervalSince(Date(epochMillis: $0.updatedAt)) < 24 * 3600 }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(opts.maxWorkstreamsExpanded)
            .map(\.sessionId)
        inputs.children = await withTaskGroup(of: (String, [Session]?).self) { group in
            for id in expand { group.addTask { (id, try? await client.children(of: id)) } }
            var out: [String: [Session]] = [:]
            for await (id, kids) in group { if let kids { out[id] = kids } }
            return out
        }

        // Fetch pending prompts only for sessions that are flagged as waiting.
        var waiting = Set(inputs.workstreams.filter { $0.attention != nil }.map(\.sessionId))
        for kids in inputs.children.values { waiting.formUnion(kids.filter { $0.attention != nil }.map(\.sessionId)) }
        waiting.formUnion(inputs.sessions.filter { $0.attention != nil }.map(\.sessionId))
        // The plain session list doesn't report attention, so standalone droids that are
        // mid-turn are probed directly; that is how a pending permission prompt surfaces.
        let childIds = Set(inputs.children.values.flatMap { $0.map(\.sessionId) })
        let probe = inputs.sessions
            .filter { ($0.status == .running || $0.status == .pending) && !childIds.contains($0.sessionId) }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(opts.maxActiveProbes)
            .map(\.sessionId)
        waiting.formUnion(probe)
        inputs.elicitations = await withTaskGroup(of: (String, [Elicitation]?).self) { group in
            for id in waiting.prefix(32) { group.addTask { (id, try? await client.elicitations(of: id)) } }
            var out: [String: [Elicitation]] = [:]
            for await (id, e) in group { if let e { out[id] = e } }
            return out
        }

        if includeFleet && opts.fetchFleet {
            async let comps = try? client.computers()
            async let autos = try? client.automations()
            async let stats = try? client.automationRunStats(windowDays: 7)
            async let me = try? client.whoami()
            async let health = try? client.health()
            inputs.computers = await comps ?? previous?.computers ?? []
            let automations = await autos ?? []
            inputs.runStats = await stats ?? previous?.runStats
            inputs.identity = await me ?? previous?.identity
            inputs.health = await health ?? previous?.health
            let perAuto = opts.automationRunsPerAutomation
            let runs = await withTaskGroup(of: (String, [AutomationRun]).self) { group in
                for a in automations.prefix(25) {
                    group.addTask { (a.id, (try? await client.automationRuns(a.id, limit: perAuto)) ?? []) }
                }
                var out: [String: [AutomationRun]] = [:]
                for await (id, r) in group { out[id] = r }
                return out
            }
            inputs.automations = automations.map { AutomationInfo(automation: $0, recentRuns: runs[$0.id] ?? []) }
        } else if let previous {
            inputs.computers = previous.computers
            inputs.automations = previous.automations
            inputs.runStats = previous.runStats
            inputs.identity = previous.identity
            inputs.health = previous.health
        }
        return SnapshotBuilder.build(inputs, now: now)
    }
}
