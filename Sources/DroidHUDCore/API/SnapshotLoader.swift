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
    /// Running standalone sessions checked for pending prompts each refresh: half the
    /// newest, half rotating through the rest.
    public var maxActiveProbes = 20
    /// Upper bound on pending-prompt fetches per refresh, flagged sessions first.
    public var maxPromptFetches = 32
    public init() {}
}

/// Fetches everything a refresh needs, in parallel where the API allows.
public struct SnapshotLoader: Sendable {
    public let client: FactoryClient
    public var options: LoaderOptions
    let rotation = ProbeRotation()

    public init(client: FactoryClient, options: LoaderOptions = LoaderOptions()) {
        self.client = client; self.options = options
    }

    /// - Parameter previous: used to carry over fleet data when `includeFleet` is false.
    public func load(includeFleet: Bool, previous: HUDSnapshot?, now: Date = Date()) async throws -> HUDSnapshot {
        let opts = options
        let client = self.client
        async let sessionsTask = client.allSessions(maxSessions: opts.maxSessions, excludeSubagents: !opts.includeSubagents,
                                                    updatedAfter: now.addingTimeInterval(-opts.lookback))
        async let workstreamsTask: [WorkstreamSummary]? = { try? await client.homeWorkstreams() }()

        var inputs = SnapshotBuilder.Inputs()
        inputs.sessions = try await sessionsTask
        let homeList = await workstreamsTask
        inputs.workstreams = homeList ?? []

        let expand = inputs.workstreams
            .filter { $0.status == .running || $0.attention != nil || now.timeIntervalSince(Date(epochMillis: $0.updatedAt)) < 24 * 3600 }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(opts.maxWorkstreamsExpanded)
            .map(\.sessionId)
        let (children, failedChildren) = await withTaskGroup(of: (String, [Session]?).self) { group in
            for id in expand { group.addTask { (id, try? await client.children(of: id)) } }
            var out: [String: [Session]] = [:]
            var failed = Set<String>()
            for await (id, kids) in group {
                if let kids { out[id] = kids } else { failed.insert(id) }
            }
            return (out, failed)
        }
        inputs.children = children

        // Fetch pending prompts for sessions flagged as waiting first, longest wait first,
        // then for probes. Flagged sessions are ordered by wait so a big fleet spends the
        // budget on the same droids every refresh instead of a different random subset.
        var flagged: [(id: String, since: EpochMillis)] = []
        func flag(_ id: String, _ a: Attention?, _ updated: EpochMillis) {
            if a != nil { flagged.append((id, a?.since ?? updated)) }
        }
        inputs.workstreams.forEach { flag($0.sessionId, $0.attention, $0.updatedAt) }
        for kids in inputs.children.values { kids.forEach { flag($0.sessionId, $0.attention, $0.updatedAt) } }
        inputs.sessions.forEach { flag($0.sessionId, $0.attention, $0.updatedAt) }
        // A standalone droid seen waiting last refresh stays queued until a probe shows it
        // cleared; the session list never reports its attention, and it may have dropped
        // out of the probe window.
        let childIds = Set(inputs.children.values.flatMap { $0.map(\.sessionId) })
        let listed = Set(inputs.sessions.map(\.sessionId))
        for d in previous?.sessions ?? [] where (d.needsInput || !d.elicitations.isEmpty)
            && listed.contains(d.id) && !childIds.contains(d.id) {
            flagged.append((d.id, d.attention?.since ?? d.updatedAt.epochMillis))
        }
        flagged.sort { $0.since != $1.since ? $0.since < $1.since : $0.id < $1.id }
        var waiting: [String] = []
        var queued = Set<String>()
        for f in flagged where queued.insert(f.id).inserted { waiting.append(f.id) }
        // The plain session list doesn't report attention, so standalone droids that are
        // mid-turn are probed directly; that is how a pending permission prompt surfaces.
        let candidates = inputs.sessions
            .filter { ($0.status == .running || $0.status == .pending) && !childIds.contains($0.sessionId) && !queued.contains($0.sessionId) }
            .sorted { $0.updatedAt != $1.updatedAt ? $0.updatedAt > $1.updatedAt : $0.sessionId < $1.sessionId }
            .map(\.sessionId)
        let probeBudget = min(opts.maxActiveProbes, max(0, opts.maxPromptFetches - waiting.count))
        for id in rotation.plan(candidates: candidates, cap: probeBudget) where queued.insert(id).inserted { waiting.append(id) }
        let previousPrompts = Dictionary((previous?.sessions ?? []).filter { !$0.elicitations.isEmpty }.map { ($0.id, $0.elicitations) },
                                         uniquingKeysWith: { a, _ in a })
        inputs.elicitations = await withTaskGroup(of: (String, [Elicitation]?).self) { group in
            for id in waiting.prefix(opts.maxPromptFetches) { group.addTask { (id, try? await client.elicitations(of: id)) } }
            var out: [String: [Elicitation]] = [:]
            for await (id, e) in group {
                // A failed fetch (a 429 on one probe, say) keeps the prompt from the last
                // refresh, so a waiting droid doesn't flicker to idle and back.
                if let e { out[id] = e } else if let old = previousPrompts[id] { out[id] = old }
            }
            return out
        }

        if includeFleet && opts.fetchFleet {
            async let comps = try? client.computers()
            async let autos = try? client.automations()
            async let stats = try? client.automationRunStats(windowDays: 7)
            async let me = try? client.whoami()
            async let health = try? client.health()
            inputs.computers = await comps ?? previous?.computers ?? []
            inputs.runStats = await stats ?? previous?.runStats
            inputs.identity = await me ?? previous?.identity
            inputs.health = await health ?? previous?.health
            // A failed fetch keeps what the last snapshot had: an empty run list would make the
            // next good refresh see every old run as new and notify about each one again.
            let previousRuns = Dictionary((previous?.automations ?? []).map { ($0.id, $0.recentRuns) },
                                          uniquingKeysWith: { a, _ in a })
            if let automations = await autos {
                let perAuto = opts.automationRunsPerAutomation
                let runs = await withTaskGroup(of: (String, [AutomationRun]?).self) { group in
                    for a in automations.prefix(25) {
                        group.addTask { (a.id, try? await client.automationRuns(a.id, limit: perAuto)) }
                    }
                    var out: [String: [AutomationRun]] = [:]
                    for await (id, r) in group { out[id] = r ?? previousRuns[id] }
                    return out
                }
                inputs.automations = automations.map { AutomationInfo(automation: $0, recentRuns: runs[$0.id] ?? []) }
            } else {
                inputs.automations = previous?.automations ?? []
            }        } else if let previous {
            inputs.computers = previous.computers
            inputs.automations = previous.automations
            inputs.runStats = previous.runStats
            inputs.identity = previous.identity
            inputs.health = previous.health
        }
        ClockSkew.correct(&inputs, serverOffset: client.serverClock.offset)
        var snapshot = SnapshotBuilder.build(inputs, now: now)
        // A failed workstream or children fetch (a 429, say) would otherwise drop those droids from
        // the roster, which reads as "all done". Keep what the last refresh saw and mark it stale.
        if let previous {
            let lost = homeList == nil ? Set(previous.workstreams.map(\.id)) : failedChildren
            if SnapshotBuilder.carryOver(workstreams: lost, from: previous, into: &snapshot) {
                snapshot.staleSince = previous.staleSince ?? previous.fetchedAt
            }
        }
        return snapshot
    }
}
