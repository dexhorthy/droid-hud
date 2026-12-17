import Foundation

/// One Spotlight entry. The app turns these into Core Spotlight items; the logic for what to
/// index and when lives here so it can be tested on any platform.
public struct SpotlightRecord: Hashable, Sendable, Identifiable {
    public enum Kind: String, Hashable, Sendable { case session, workstream }

    public var id: String
    public var kind: Kind
    public var title: String
    public var detail: String
    public var keywords: [String]
    public var link: DeepLink
    public var updatedAt: Date
    public var isWaiting: Bool

    /// Changes whenever the indexed text changes; unchanged records are not re-sent.
    public var signature: Int {
        var h = Hasher()
        h.combine(title); h.combine(detail); h.combine(keywords); h.combine(link); h.combine(updatedAt); h.combine(isWaiting)
        return h.finalize()
    }
}

public enum SpotlightIndex {
    public static let sessionDomain = "com.dexhorthy.droidhud.session"
    public static let workstreamDomain = "com.dexhorthy.droidhud.workstream"

    public static func identifier(session id: String) -> String { "session/\(id)" }
    public static func identifier(workstream id: String) -> String { "workstream/\(id)" }

    /// Where a Spotlight result should take the user, from the identifier Spotlight hands back.
    public static func link(forIdentifier identifier: String) -> DeepLink? {
        let parts = identifier.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2, DeepLink.isValidId(parts[1]) else { return nil }
        switch parts[0] {
        case "session": return .session(parts[1])
        case "workstream": return .filter("ws:\(parts[1])")
        default: return nil
        }
    }

    public static func records(from snapshot: HUDSnapshot, includeArchived: Bool = false, limit: Int = 400) -> [SpotlightRecord] {
        let wsTitles = Dictionary(snapshot.workstreams.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        var out: [SpotlightRecord] = []
        let sessions = snapshot.sessions
            .filter { includeArchived || $0.state != .archived }
            .sorted { $0.updatedAt > $1.updatedAt }
            .prefix(limit)
        for s in sessions {
            let ws = s.workstreamId.flatMap { wsTitles[$0] }
            let detailParts: [String?] = [
                s.needsInput ? (s.attention?.kind?.label ?? "Needs you") : s.state.label,
                s.repo.map { repo in s.branch.map { "\(repo) (\($0))" } ?? repo },
                ws.map { "Workstream: \($0)" },
                HUDFormat.model(s.model),
                s.pullRequests.isEmpty ? nil : s.pullRequests.map(HUDFormat.pullRequestLabel).joined(separator: ", "),
            ]
            var keywords = ["droid", "factory", s.state.label.lowercased(), s.id]
            keywords += [s.repo, s.branch, ws, HUDFormat.model(s.model), s.computerName].compactMap { $0 }
            keywords += s.pullRequests.compactMap { PullRequestRef(url: $0)?.short }
            if s.needsInput { keywords.append("needs you") }
            out.append(SpotlightRecord(id: identifier(session: s.id), kind: .session,
                                       title: s.title.isEmpty ? "Untitled droid" : s.title,
                                       detail: detailParts.compactMap { $0 }.joined(separator: " · "),
                                       keywords: unique(keywords), link: .session(s.id), updatedAt: s.updatedAt,
                                       isWaiting: s.needsInput))
        }
        for w in snapshot.workstreams {
            let progress = snapshot.progress(of: w)
            out.append(SpotlightRecord(id: identifier(workstream: w.id), kind: .workstream, title: w.title,
                                       detail: "Workstream · " + progress.label,
                                       keywords: unique(["workstream", "droid", "factory", w.id, w.title]),
                                       link: .filter("ws:\(w.id)"), updatedAt: w.updatedAt, isWaiting: w.needsInput))
        }
        return out
    }

    public struct Plan: Equatable, Sendable {
        public var upsert: [SpotlightRecord]
        public var delete: [String]
        /// Pass this back as `indexed` next time.
        public var indexed: [String: Int]
    }

    /// What to send to Spotlight given what was indexed last time.
    public static func plan(indexed: [String: Int], current: [SpotlightRecord]) -> Plan {
        var next: [String: Int] = [:]
        var upsert: [SpotlightRecord] = []
        for r in current where next[r.id] == nil {
            next[r.id] = r.signature
            if indexed[r.id] != r.signature { upsert.append(r) }
        }
        let delete = indexed.keys.filter { next[$0] == nil }.sorted()
        return Plan(upsert: upsert, delete: delete, indexed: next)
    }

    static func unique(_ words: [String]) -> [String] {
        var seen = Set<String>()
        return words.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}

/// `owner/repo#123` from a GitHub pull request URL.
struct PullRequestRef {
    var short: String
    init?(url: String) {
        guard let u = URL(string: url), u.host?.hasSuffix("github.com") == true else { return nil }
        let p = u.pathComponents.filter { $0 != "/" }
        guard p.count >= 4, p[2] == "pull" else { return nil }
        short = "\(p[0])/\(p[1])#\(p[3])"
    }
}
