import Foundation

public enum SessionSort: String, Codable, CaseIterable, Sendable, Identifiable {
    case attention, recent, oldest, title, credits, messages

    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .attention: return "Needs attention first"
        case .recent: return "Recently active"
        case .oldest: return "Oldest first"
        case .title: return "Title"
        case .credits: return "Credits used"
        case .messages: return "Message count"
        }
    }

    public func areInIncreasingOrder(_ a: DroidSession, _ b: DroidSession) -> Bool {
        switch self {
        case .attention:
            if a.state != b.state { return a.state < b.state }
            // Working droids bump updatedAt on nearly every refresh, so ordering them by it
            // reshuffles the list constantly. Their start time never changes.
            if a.state == .running || a.state == .queued {
                if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
                return a.id < b.id
            }
            if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
            return a.id < b.id
        case .recent: return a.updatedAt > b.updatedAt
        case .oldest: return a.createdAt < b.createdAt
        case .title: return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
        case .credits: return (a.credits ?? 0) > (b.credits ?? 0)
        case .messages: return a.messageCount > b.messageCount
        }
    }

    /// Sorts with pinned sessions always first.
    public func sort(_ sessions: [DroidSession], pinned: Set<String> = []) -> [DroidSession] {
        sessions.sorted { a, b in
            let pa = pinned.contains(a.id), pb = pinned.contains(b.id)
            if pa != pb { return pa }
            return areInIncreasingOrder(a, b)
        }
    }
}

/// A small filter language for the HUD search box.
///
///     is:running repo:droid-hud -is:idle model:opus "exact phrase" free text
///
/// Supported keys: `is:` (running, queued, idle, needs/attention, archived, pinned, muted,
/// orchestrator, agent, workstream, pr), `repo:`, `model:`, `computer:`, `ws:` (workstream id or
/// title), `id:`, `branch:`. A leading `-` negates a term. Everything else matches title, repo,
/// branch, model or id, case-insensitively.
public struct SessionQuery: Hashable, Sendable {
    public struct Term: Hashable, Sendable {
        public var key: String?
        public var value: String
        public var negated: Bool
    }

    public var terms: [Term]
    public var isEmpty: Bool { terms.isEmpty }

    public init(_ text: String) {
        terms = SessionQuery.tokenize(text).compactMap { raw in
            var token = raw
            var neg = false
            if token.hasPrefix("-") && token.count > 1 { neg = true; token.removeFirst() }
            if let colon = token.firstIndex(of: ":"), colon != token.startIndex {
                let key = token[..<colon].lowercased()
                let value = String(token[token.index(after: colon)...])
                if SessionQuery.keys.contains(key) && !value.isEmpty {
                    return Term(key: key, value: value.lowercased(), negated: neg)
                }
            }
            return Term(key: nil, value: token.lowercased(), negated: neg)
        }
    }

    static let keys: Set<String> = ["is", "repo", "model", "computer", "ws", "id", "branch"]

    static func tokenize(_ s: String) -> [String] {
        var out: [String] = []
        var current = ""
        var inQuotes = false
        for ch in s {
            if ch == "\"" { inQuotes.toggle(); continue }
            if ch.isWhitespace && !inQuotes {
                if !current.isEmpty { out.append(current); current = "" }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }

    public struct Context: Sendable {
        public var pinned: Set<String>
        public var muted: Set<String>
        public var workstreamTitles: [String: String]
        public var now = Date()
        public var stallAfter: TimeInterval = 20 * 60
        public init(pinned: Set<String> = [], muted: Set<String> = [], workstreamTitles: [String: String] = [:]) {
            self.pinned = pinned; self.muted = muted; self.workstreamTitles = workstreamTitles
        }
    }

    public func matches(_ s: DroidSession, context: Context = Context()) -> Bool {
        terms.allSatisfy { term in
            let hit = matches(term, s, context)
            return term.negated ? !hit : hit
        }
    }

    func matches(_ t: Term, _ s: DroidSession, _ ctx: Context) -> Bool {
        func has(_ field: String?) -> Bool { field?.lowercased().contains(t.value) ?? false }
        switch t.key {
        case "is"?:
            switch t.value {
            case "running", "active": return s.state == .running
            case "queued", "pending": return s.state == .queued
            case "idle", "done": return s.state == .idle
            case "needs", "attention", "waiting", "blocked": return s.state == .needsInput
            case "permission": return s.attention?.kind == .permission
            case "question", "ask": return s.attention?.kind == .askUser
            case "archived": return s.state == .archived
            case "pinned", "fav", "favorite": return ctx.pinned.contains(s.id)
            case "muted": return ctx.muted.contains(s.id)
            case "orchestrator": return s.role == .orchestrator
            case "agent": return s.role == .agent
            case "subagent": return s.role == .subagent
            case "workstream", "ws": return s.role == .orchestrator || s.workstreamId != nil
            case "pr": return !s.pullRequests.isEmpty
            case "offline": return s.computerOnline == false
            case "stalled", "stuck": return s.isStalled(now: ctx.now, after: ctx.stallAfter)
            default: return false
            }
        case "repo"?: return has(s.repo)
        case "model"?: return has(s.model)
        case "computer"?: return has(s.computerName) || has(s.computerId)
        case "branch"?: return has(s.branch)
        case "id"?: return s.id.lowercased().hasPrefix(t.value)
        case "ws"?:
            guard let ws = s.workstreamId ?? (s.role == .orchestrator ? s.id : nil) else { return false }
            return ws.lowercased().hasPrefix(t.value) || (ctx.workstreamTitles[ws]?.lowercased().contains(t.value) ?? false)
        default:
            return has(s.title) || has(s.repo) || has(s.branch) || has(s.model) || s.id.lowercased().hasPrefix(t.value)
        }
    }

    public func filter(_ sessions: [DroidSession], context: Context = Context()) -> [DroidSession] {
        isEmpty ? sessions : sessions.filter { matches($0, context: context) }
    }
}
