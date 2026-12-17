import Foundation

/// One repository's droids at a glance.
public struct RepoSummary: Hashable, Sendable, Identifiable, Encodable {
    public var name: String
    public var total: Int = 0
    public var running: Int = 0
    public var waiting: Int = 0
    public var idle: Int = 0
    public var credits: Double = 0
    public var pullRequests: Int = 0
    public var lastActive: Date
    public var id: String { name }

    public init(name: String, lastActive: Date) { self.name = name; self.lastActive = lastActive }
}

extension HUDSnapshot {
    /// Droids waiting on the user, longest wait first.
    public func waitingQueue(now: Date = Date()) -> [DroidSession] {
        needsInput.enumerated()
            .sorted { a, b in
                let wa = a.element.waited(now: now) ?? 0, wb = b.element.waited(now: now) ?? 0
                return wa != wb ? wa > wb : a.offset < b.offset
            }
            .map(\.element)
    }

    /// Per-repository counts, most recently active first. Sessions without a known repo are left out.
    public func repoSummaries() -> [RepoSummary] {
        var byName: [String: RepoSummary] = [:]
        var prs: [String: Set<String>] = [:]
        for s in sessions {
            guard let repo = s.repo else { continue }
            var r = byName[repo] ?? RepoSummary(name: repo, lastActive: s.updatedAt)
            r.total += 1
            switch s.state {
            case .running, .queued: r.running += 1
            case .needsInput: r.waiting += 1
            case .idle, .archived: r.idle += 1
            }
            r.credits += s.credits ?? 0
            r.lastActive = max(r.lastActive, s.updatedAt)
            prs[repo, default: []].formUnion(s.pullRequests)
            byName[repo] = r
        }
        return byName.values.map { r in var r = r; r.pullRequests = prs[r.name]?.count ?? 0; return r }
            .sorted { $0.lastActive != $1.lastActive ? $0.lastActive > $1.lastActive : $0.name < $1.name }
    }
}
