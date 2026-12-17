import Foundation

/// Merges raw API responses into a `HUDSnapshot`. Pure, so it is easy to test.
public enum SnapshotBuilder {
    public struct Inputs: Sendable {
        public var sessions: [Session] = []
        public var workstreams: [WorkstreamSummary] = []
        /// Children keyed by parent (workstream) session id.
        public var children: [String: [Session]] = [:]
        public var elicitations: [String: [Elicitation]] = [:]
        public var computers: [Computer] = []
        public var automations: [AutomationInfo] = []
        public var runStats: AutomationRunStats?
        public var identity: Whoami?
        public var health: HealthStatus?
        public init() {}
    }

    public static func build(_ inputs: Inputs, now: Date = Date()) -> HUDSnapshot {
        var byId: [String: Session] = [:]
        var order: [String] = []
        func merge(_ s: Session) {
            if var existing = byId[s.sessionId] {
                // Prefer the newer record but keep enrichment only some endpoints return.
                let newer = s.updatedAt >= existing.updatedAt ? s : existing
                let older = s.updatedAt >= existing.updatedAt ? existing : s
                existing = newer
                // Only the children endpoint reports attention; it also reports the computer.
                let enriched = [s, older, newer].first { $0.computer != nil }
                existing.attention = enriched?.attention ?? newer.attention
                existing.usage = newer.usage ?? older.usage
                existing.computer = newer.computer ?? older.computer
                existing.title = newer.title ?? older.title
                existing.tags = newer.tags ?? older.tags
                existing.sessionSettings = newer.sessionSettings ?? older.sessionSettings
                existing.messageCount = newer.messageCount ?? older.messageCount
                existing.factoryCredits = newer.factoryCredits ?? older.factoryCredits ?? newer.usage?.factoryCredits
                existing.artifacts = newer.artifacts ?? older.artifacts
                byId[s.sessionId] = existing
            } else {
                byId[s.sessionId] = s
                order.append(s.sessionId)
            }
        }
        inputs.sessions.forEach(merge)
        for (_, kids) in inputs.children { kids.forEach(merge) }

        let computerNames = Dictionary(inputs.computers.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let wsById = Dictionary(inputs.workstreams.map { ($0.sessionId, $0) }, uniquingKeysWith: { a, _ in a })

        var droids: [DroidSession] = order.compactMap { id in
            guard let s = byId[id] else { return nil }
            var d = droid(from: s, computers: computerNames, now: now)
            if let ws = wsById[id] {
                // A workstream's own attention is about the orchestrator.
                d.role = .orchestrator
                if d.attention == nil { d.attention = ws.attention }
                if ws.attention != nil { d.state = .needsInput }
            }
            if let e = inputs.elicitations[id], !e.isEmpty {
                d.elicitations = e
                d.state = .needsInput
                if d.attention == nil { d.attention = Attention(kind: e[0].kind, since: nil) }
            }
            return d
        }

        var workstreams: [DroidWorkstream] = inputs.workstreams.map { w in
            var ws = DroidWorkstream(id: w.sessionId, title: w.title ?? byId[w.sessionId]?.title ?? "Untitled workstream",
                                     status: w.status ?? byId[w.sessionId]?.status ?? .unknown,
                                     needsActionCount: w.needsActionCount ?? 0,
                                     createdAt: Date(epochMillis: w.createdAt), updatedAt: Date(epochMillis: w.updatedAt))
            ws.attention = w.attention
            ws.preview = w.preview?.text
            ws.previewAt = w.preview.map { Date(epochMillis: $0.at) }
            return ws
        }
        // Workstreams can also be discovered from mission tags when the home list is unavailable.
        let knownWs = Set(workstreams.map(\.id))
        for d in droids where d.role == .orchestrator && !knownWs.contains(d.id) {
            workstreams.append(DroidWorkstream(id: d.id, title: d.title, status: d.status, createdAt: d.createdAt, updatedAt: d.updatedAt))
        }
        let wsIndex = Dictionary(workstreams.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Index lookups keep large fleets linear; linear scans here made 10k sessions take seconds.
        let droidIndex = Dictionary(droids.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        var agentSets = workstreams.map { Set($0.agentIds) }
        func addAgent(_ id: String, to wi: Int) {
            if agentSets[wi].insert(id).inserted { workstreams[wi].agentIds.append(id) }
        }
        for (i, d) in droids.enumerated() where d.role == .agent || d.role == .subagent {
            if let wid = d.workstreamId, let wi = wsIndex[wid] {
                addAgent(d.id, to: wi)
            } else if let pid = d.parentId, let wi = wsIndex[pid] {
                droids[i].workstreamId = pid
                addAgent(d.id, to: wi)
            }
        }
        for (parent, kids) in inputs.children {
            guard let wi = wsIndex[parent] else { continue }
            for k in kids where !agentSets[wi].contains(k.sessionId) {
                addAgent(k.sessionId, to: wi)
                if let di = droidIndex[k.sessionId] {
                    droids[di].workstreamId = parent
                    if droids[di].role == .standalone { droids[di].role = .agent }
                }
            }
        }
        // Agents that need the user make their workstream need the user too.
        for wi in workstreams.indices {
            let agentsNeeding = workstreams[wi].agentIds.compactMap { droidIndex[$0].map { droids[$0] } }.filter(\.needsInput)
            if !agentsNeeding.isEmpty && workstreams[wi].needsActionCount < agentsNeeding.count {
                workstreams[wi].needsActionCount = agentsNeeding.count
            }
        }

        droids.sort(by: SessionSort.attention.areInIncreasingOrder)
        workstreams.sort(by: workstreamOrder)

        return HUDSnapshot(fetchedAt: now, sessions: droids, workstreams: workstreams, computers: inputs.computers,
                           automations: inputs.automations, runStats: inputs.runStats, identity: inputs.identity, health: inputs.health)
    }

    static func workstreamOrder(_ a: DroidWorkstream, _ b: DroidWorkstream) -> Bool {
        if a.needsInput != b.needsInput { return a.needsInput }
        return a.updatedAt > b.updatedAt
    }

    /// Puts back the workstreams in `ids` and their droids as `previous` had them, for a refresh whose
    /// workstream or children fetch failed. Droids the new snapshot already has keep their new record.
    /// Returns whether anything was carried over.
    @discardableResult
    public static func carryOver(workstreams ids: Set<String>, from previous: HUDSnapshot, into snapshot: inout HUDSnapshot) -> Bool {
        guard !ids.isEmpty else { return false }
        var carried = false
        var known = Set(snapshot.sessions.map(\.id))
        var sessions = snapshot.sessions
        var workstreams = snapshot.workstreams
        for old in previous.workstreams where ids.contains(old.id) {
            if let wi = workstreams.firstIndex(where: { $0.id == old.id }) {
                let have = Set(workstreams[wi].agentIds)
                let missing = old.agentIds.filter { !have.contains($0) }
                if !missing.isEmpty { workstreams[wi].agentIds += missing; carried = true }
                workstreams[wi].needsActionCount = max(workstreams[wi].needsActionCount, old.needsActionCount)
                if workstreams[wi].attention == nil { workstreams[wi].attention = old.attention }
            } else {
                workstreams.append(old)
                carried = true
            }
            for id in [old.id] + old.agentIds where !known.contains(id) {
                guard let d = previous.session(id) else { continue }
                sessions.append(d)
                known.insert(id)
                carried = true
            }
        }
        guard carried else { return false }
        sessions.sort(by: SessionSort.attention.areInIncreasingOrder)
        workstreams.sort(by: workstreamOrder)
        snapshot.sessions = sessions
        snapshot.workstreams = workstreams
        return true
    }

    static func droid(from s: Session, computers: [String: Computer], now: Date) -> DroidSession {
        var d = DroidSession(id: s.sessionId, title: displayTitle(s), status: s.status, state: state(of: s),
                             role: role(of: s), createdAt: Date(epochMillis: s.createdAt), updatedAt: Date(epochMillis: s.updatedAt),
                             messageCount: s.messageCount ?? 0)
        d.attention = s.attention
        d.completedAt = s.completedAt.map(Date.init(epochMillis:))
        d.model = s.sessionSettings?.model
        d.reasoningEffort = s.sessionSettings?.reasoningEffort
        d.branch = s.sessionSettings?.worktree?.branch
        d.repo = repoName(of: s)
        d.computerId = s.computerId ?? s.computer?.id
        let comp = d.computerId.flatMap { computers[$0] }
        d.computerName = s.computer?.name ?? comp?.name
        d.computerOnline = s.computer?.isOnline ?? comp?.isOnline(now: now)
        d.credits = s.factoryCredits ?? s.usage?.factoryCredits
        d.usage = s.usage
        d.parentId = s.parentSessionId
        d.workstreamId = s.missionId.flatMap { $0 == s.sessionId ? nil : $0 }
        d.pullRequests = (s.artifacts ?? []).map(\.url).filter(isPullRequestURL).uniqued()
        d.artifactCount = s.artifacts?.count ?? 0
        return d
    }

    public static func displayTitle(_ s: Session) -> String {
        let t = (s.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "Session \(s.sessionId.prefix(8))" : t
    }

    static func state(of s: Session) -> DroidState {
        if s.archivedAt != nil || s.sessionSettings?.archivedAt != nil { return .archived }
        if s.attention != nil { return .needsInput }
        switch s.status {
        case .running: return .running
        case .pending: return .queued
        case .idle, .unknown: return .idle
        }
    }

    static func role(of s: Session) -> SessionRole {
        switch s.missionKind {
        case "orchestrator": return .orchestrator
        case "agent": return .agent
        default: return s.parentSessionId != nil ? .subagent : .standalone
        }
    }

    static func repoName(of s: Session) -> String? {
        if let root = s.sessionSettings?.worktree?.repoRoot ?? s.sessionSettings?.worktree?.path, !root.isEmpty {
            return URL(fileURLWithPath: root).lastPathComponent
        }
        for a in s.artifacts ?? [] {
            if let r = githubRepo(from: a.url) { return r }
        }
        return nil
    }

    public static func githubRepo(from url: String) -> String? {
        guard let u = URL(string: url), let host = u.host, host.hasSuffix("github.com") else { return nil }
        let parts = u.path.split(separator: "/")
        guard parts.count >= 2 else { return nil }
        return "\(parts[0])/\(parts[1])"
    }

    public static func isPullRequestURL(_ url: String) -> Bool {
        url.range(of: #"github\.com/[^/]+/[^/]+/pull/\d+"#, options: .regularExpression) != nil
            || url.range(of: #"gitlab\.[^/]+/.+/-/merge_requests/\d+"#, options: .regularExpression) != nil
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
