import Foundation

/// Finding droids by what a person types or says in Shortcuts and Siri.
public enum DroidLookup {
    /// Exact id first, then id prefix, then fuzzy title matches; archived droids last.
    public static func match(_ query: String, in sessions: [DroidSession], limit: Int = 20) -> [DroidSession] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return suggested(sessions, limit: limit) }
        if let exact = sessions.first(where: { $0.id == q }) { return [exact] }
        let byPrefix = sessions.filter { $0.id.hasPrefix(q) }
        if q.count >= 6, !byPrefix.isEmpty { return Array(byPrefix.prefix(limit)) }
        let scored = sessions.compactMap { s -> (DroidSession, Int)? in
            let target = [s.title, s.repo, s.branch].compactMap { $0 }.joined(separator: " ")
            return FuzzyMatch.score(q, target).map { (s, $0 - (s.state == .archived ? 500 : 0)) }
        }
        return scored.enumerated()
            .sorted { $0.element.1 != $1.element.1 ? $0.element.1 > $1.element.1 : $0.offset < $1.offset }
            .prefix(limit).map(\.element.0)
    }

    /// What to offer before the user types anything: droids that need them, then running, then recent.
    public static func suggested(_ sessions: [DroidSession], limit: Int = 20) -> [DroidSession] {
        let live = sessions.filter { $0.state != .archived }
        return Array(live.sorted { a, b in a.state != b.state ? a.state < b.state : a.updatedAt > b.updatedAt }.prefix(limit))
    }

    /// Filter used by the "Find Droids" Shortcuts action.
    public enum StateFilter: String, CaseIterable, Sendable {
        case any, needsYou, running, active, idle

        public func includes(_ s: DroidSession) -> Bool {
            switch self {
            case .any: return s.state != .archived
            case .needsYou: return s.needsInput
            case .running: return s.state == .running
            case .active: return s.isActive
            case .idle: return s.state == .idle
            }
        }
    }
}

/// The fleet in a sentence, for Siri, Shortcuts results and the Control Center control.
public struct FleetStatus: Hashable, Sendable, Codable {
    public var needsYou: Int
    public var running: Int
    public var queued: Int
    public var idle: Int
    public var creditsToday: Double
    public var waitingTitles: [String]
    public var longestWait: TimeInterval?

    public init(needsYou: Int, running: Int, queued: Int, idle: Int, creditsToday: Double, waitingTitles: [String],
                longestWait: TimeInterval? = nil) {
        self.needsYou = needsYou; self.running = running; self.queued = queued; self.idle = idle
        self.creditsToday = creditsToday; self.waitingTitles = waitingTitles; self.longestWait = longestWait
    }

    public init(snapshot: HUDSnapshot, now: Date = Date(), calendar: Calendar = .current) {
        let stats = HUDStats(snapshot: snapshot, now: now, calendar: calendar)
        let queue = snapshot.waitingQueue(now: now)
        self.init(needsYou: stats.needsInput, running: stats.running, queued: stats.queued, idle: stats.idle,
                  creditsToday: stats.creditsToday, waitingTitles: queue.map(\.title),
                  longestWait: queue.first?.waited(now: now))
    }

    public init(widget: WidgetSnapshot, now: Date = Date()) {
        let waiting = widget.waiting
        self.init(needsYou: widget.counts.needsYou, running: widget.counts.running, queued: widget.counts.queued,
                  idle: widget.counts.idle, creditsToday: widget.creditsToday, waitingTitles: waiting.map(\.title),
                  longestWait: waiting.compactMap(\.waitingSince).min().map { max(0, now.timeIntervalSince($0)) })
    }

    /// A sentence that reads well aloud: "Two droids need you: Fix login and Bump deps. 4 are running."
    public var spoken: String {
        var parts: [String] = []
        switch needsYou {
        case 0: parts.append("Nothing needs you.")
        case 1: parts.append("One droid needs you" + (waitingTitles.first.map { ": \($0)." } ?? "."))
        default:
            let names = FleetStatus.list(Array(waitingTitles.prefix(3)), more: needsYou - min(3, waitingTitles.count))
            parts.append("\(needsYou) droids need you" + (names.isEmpty ? "." : ": \(names)."))
        }
        if let wait = longestWait, needsYou > 0, wait >= 60 {
            parts.append("The longest has waited \(FleetStatus.spokenDuration(wait)).")
        }
        switch running {
        case 0: if queued == 0 { parts.append("None are running.") }
        case 1: parts.append("One is running.")
        default: parts.append("\(running) are running.")
        }
        if queued > 0 { parts.append("\(queued) queued.") }
        return parts.joined(separator: " ")
    }

    /// "5 minutes", "1 hour", "2 hours 10 minutes": reads naturally aloud, unlike "5m 00s".
    public static func spokenDuration(_ t: TimeInterval) -> String {
        let minutes = max(1, Int(t / 60))
        func unit(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return unit(m, "minute") }
        return m == 0 ? unit(h, "hour") : unit(h, "hour") + " " + unit(m, "minute")
    }

    static func list(_ names: [String], more: Int) -> String {
        var items = names.map { HUDFormat.truncate($0, 60) }
        if more > 0 { items.append("\(more) more") }
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        default: return items.dropLast().joined(separator: ", ") + " and " + items.last!
        }
    }
}

/// Checks a reply typed into Shortcuts or Siri before it goes to `POST /sessions/{id}/messages`.
public enum ReplyDraft {
    public static let maxLength = DeepLink.maxTextLength

    public enum Problem: Error, Equatable, Sendable { case empty, tooLong(Int) }

    public static func validate(_ text: String) -> Result<String, Problem> {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return .failure(.empty) }
        if t.count > maxLength { return .failure(.tooLong(t.count)) }
        return .success(t)
    }
}

/// What a macOS Focus filter asks of Droid HUD while that Focus is on.
public struct FocusFilterState: Codable, Hashable, Sendable {
    public enum Alerts: String, Codable, CaseIterable, Sendable {
        /// Every notification the user's settings allow.
        case all
        /// Only droids waiting on the user (and their reminders).
        case needsYou
        /// Only droids the user pinned, plus failures they'd want to know about.
        case pinned
        /// Nothing.
        case none

        public var label: String {
            switch self {
            case .all: return "All alerts"
            case .needsYou: return "Only droids that need me"
            case .pinned: return "Only pinned droids"
            case .none: return "No alerts"
            }
        }
    }

    public var alerts: Alerts
    public var hideHUD: Bool
    /// Repositories to keep; empty means all.
    public var repos: [String]
    /// Set while a Focus hid the HUD, so turning the Focus off puts it back.
    public var hudHiddenByFocus: Bool

    public init(alerts: Alerts = .all, hideHUD: Bool = false, repos: [String] = [], hudHiddenByFocus: Bool = false) {
        self.alerts = alerts; self.hideHUD = hideHUD; self.repos = repos; self.hudHiddenByFocus = hudHiddenByFocus
    }

    public static let off = FocusFilterState()
    public var isActive: Bool { alerts != .all || hideHUD || !repos.isEmpty }

    /// Whether a notification that the normal policy would show still shows under this Focus.
    public func allows(_ event: HUDEvent, repo: String?, pinned: Set<String>) -> Bool {
        if !repos.isEmpty, event.sessionId != nil {
            guard let repo, repos.contains(where: { $0.caseInsensitiveCompare(repo) == .orderedSame }) else { return false }
        }
        switch alerts {
        case .all: return true
        case .none: return false
        case .needsYou: return event.kind == .needsInput || event.kind == .waitingTooLong
        case .pinned:
            if event.kind == .automationFailed { return true }
            return event.sessionId.map { pinned.contains($0) } ?? false
        }
    }

    /// Applies a new Focus filter. Returns the new state and the HUD visibility to set, if it
    /// should change.
    public func transition(to new: FocusFilterState, hudVisible: Bool) -> (state: FocusFilterState, hudVisible: Bool?) {
        var next = new
        if new.hideHUD {
            if hudVisible {
                next.hudHiddenByFocus = true
                return (next, false)
            }
            next.hudHiddenByFocus = hudHiddenByFocus
            return (next, nil)
        }
        next.hudHiddenByFocus = false
        return (next, hudHiddenByFocus && !hudVisible ? true : nil)
    }

    public static let defaultsKey = "DroidHUD.focusFilter.v1"
}
