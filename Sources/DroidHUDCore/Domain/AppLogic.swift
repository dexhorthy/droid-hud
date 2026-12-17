import Foundation

/// Subsequence fuzzy matching with bonuses for consecutive and word-start hits.
public enum FuzzyMatch {
    /// Scores `needle` against `haystack`, both expected in lowercase. Returns nil when the
    /// needle is not a subsequence of the haystack; higher is better.
    public static func score(_ needle: String, _ haystack: String) -> Int? {
        guard !needle.isEmpty else { return 0 }
        if haystack.contains(needle) { return 1000 - haystack.count }
        var score = 0
        var hIndex = haystack.startIndex
        var last: String.Index?
        for ch in needle {
            guard let found = haystack[hIndex...].firstIndex(of: ch) else { return nil }
            if let last, haystack.index(after: last) == found { score += 5 }
            if found == haystack.startIndex || haystack[haystack.index(before: found)] == " " { score += 3 }
            score += 1
            last = found
            hIndex = haystack.index(after: found)
        }
        return score
    }

    /// The items whose text matches `query`, best first, at most `limit`. Equal scores keep
    /// their input order. An empty query returns the first `limit` items unchanged.
    public static func rank<T>(_ items: [T], query: String, limit: Int = 40, text: (T) -> String) -> [T] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Array(items.prefix(limit)) }
        var scored: [(score: Int, index: Int, item: T)] = []
        for (i, item) in items.enumerated() {
            if let s = score(q, text(item).lowercased()) { scored.append((s, i, item)) }
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
        return scored.prefix(limit).map(\.item)
    }
}

extension HUDFormat {
    /// "PR #123" for a pull request URL.
    public static func pullRequestLabel(_ url: String) -> String {
        "PR #" + (url.split(separator: "/").last.map(String.init) ?? "")
    }

    /// "opus 4.5 · high", or nil when neither the model nor the effort is known.
    public static func modelLabel(_ model: String?, effort: String?) -> String? {
        let parts = [HUDFormat.model(model), effort].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "⌂ repo  ⎇ branch  opus 4.5  ⌘ computer" for a session card, or nil when none are known.
    public static func sessionSubtitle(_ s: DroidSession) -> String? {
        let parts = [s.repo.map { "⌂ \($0)" }, s.branch.map { "⎇ \($0)" }, model(s.model), s.computerName.map { "⌘ \($0)" }]
            .compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "  ")
    }

    /// "Running · web · opus 4.5 · 3m ago" for the command palette.
    public static func paletteSubtitle(_ s: DroidSession, now: Date = Date()) -> String {
        [s.state.label, s.repo, model(s.model), relative(s.updatedAt, now: now)].compactMap { $0 }.joined(separator: " · ")
    }

    /// Title of the menu bar's snooze submenu.
    public static func snoozeTitle(until: Date?, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        guard let until, now < until else { return "Snooze Notifications" }
        return "Snoozed Until \(timeOfDay(until, timeZone: timeZone))"
    }
}

extension ConnectionState {
    /// Text for the connection badge: "Live · 12s ago" (or "Demo · 12s ago") once data has arrived, else the label.
    /// While the roster on screen is partly or wholly from an earlier refresh it is "Stale · 3m ago", so a
    /// rate-limited or failed fetch never passes for current data.
    public func badgeText(lastUpdated: Date?, staleSince: Date? = nil, now: Date = Date()) -> String {
        if let staleSince, showsStaleness { return "Stale · \(HUDFormat.relative(staleSince, now: now))" }
        guard isHealthy, let lastUpdated else { return label }
        return "\(self == .demo ? "Demo" : "Live") · \(HUDFormat.relative(lastUpdated, now: now))"
    }

    /// A missing or rejected key is its own problem; every other state can show old data as stale.
    public var showsStaleness: Bool {
        switch self {
        case .noKey, .unauthorized: return false
        default: return true
        }
    }

    /// SF Symbol for the menu bar icon given the fleet's counts.
    public func menuBarSymbol(needs: Int, running: Int) -> String {
        switch self {
        case .noKey, .unauthorized: return "key.slash"
        case .offline: return "antenna.radiowaves.left.and.right.slash"
        default:
            if needs > 0 { return "exclamationmark.bubble.fill" }
            return running > 0 ? "dot.radiowaves.left.and.right" : "circle.hexagongrid"
        }
    }
}

extension DroidState {
    /// The `is:` filter that selects droids in this state.
    public var filterQuery: String {
        switch self {
        case .needsInput: return "is:needs"
        case .running: return "is:running"
        case .queued: return "is:queued"
        case .idle, .archived: return "is:idle"
        }
    }
}

extension Digest {
    /// A short status for Siri and Shortcuts: the summary line, then up to `limit` droids
    /// that are waiting on the user.
    public static func status(_ snapshot: HUDSnapshot, limit: Int = 5, now: Date = Date()) -> String {
        var lines = [HUDStats(snapshot: snapshot, now: now).summaryLine]
        let waiting = snapshot.needsInput.prefix(limit).map { "• \($0.title)" }
        if !waiting.isEmpty {
            lines.append("Waiting on you:")
            lines.append(contentsOf: waiting)
        }
        return lines.joined(separator: "\n")
    }
}

extension AutomationRun {
    /// Tooltip text: "success · 5m ago · 2m 03s", with the error message on a second line.
    public func summary(now: Date = Date()) -> String {
        let started = Date(timeIntervalSince1970: startedAt / 1000)
        var text = "\(outcome?.rawValue ?? status.rawValue) · \(HUDFormat.relative(started, now: now))"
        if let d = duration { text += " · \(HUDFormat.duration(d))" }
        if let msg = errorMessage { text += "\n\(msg)" }
        return text
    }
}

extension SnapshotExporter {
    /// A default file name such as "droid-hud-2026-01-01T1500.json" (UTC).
    public static func suggestedFilename(_ format: ExportFormat, now: Date = Date()) -> String {
        let stamp = String(iso.string(from: now).prefix(16)).replacingOccurrences(of: ":", with: "")
        return "droid-hud-\(stamp).\(format.fileExtension)"
    }
}

extension HUDSnapshot {
    /// The droid waiting on the user after `currentId` in the waiting queue (longest wait first),
    /// wrapping around. Starts from the longest wait when `currentId` is nil or not waiting.
    public func nextNeedingSession(after currentId: String?, now: Date = Date()) -> DroidSession? {
        let needing = waitingQueue(now: now)
        guard !needing.isEmpty else { return nil }
        let current = currentId.flatMap { id in needing.firstIndex { $0.id == id } }
        return needing[((current ?? -1) + 1) % needing.count]
    }
}

public enum ListNavigation {
    /// Moves a selection by `delta` within `ids`, stopping at either end. Without a current
    /// selection, moving down selects the first id and moving up the last.
    public static func move(in ids: [String], from current: String?, by delta: Int) -> String? {
        guard !ids.isEmpty else { return nil }
        let index = current.flatMap { ids.firstIndex(of: $0) } ?? (delta > 0 ? -1 : ids.count)
        return ids[min(max(index + delta, 0), ids.count - 1)]
    }
}

extension AskUserRequest {
    /// One answer per question, preferring typed text over a picked option. Nil until every
    /// question has an answer.
    public func answers(choices: [Int: String], freeText: [Int: String]) -> [Int: String]? {
        var out: [Int: String] = [:]
        for q in questions {
            let typed = freeText[q.index]?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let typed, !typed.isEmpty {
                out[q.index] = typed
            } else if let choice = choices[q.index] {
                out[q.index] = choice
            } else {
                return nil
            }
        }
        return out
    }
}

extension PermissionRequest {
    /// The option that approves only this request, for a one-click "Allow once".
    public var allowOnceOption: PermissionOption? {
        options.first { $0.value == "proceed_once" } ?? answerableOptions.first { !$0.isCancel && !$0.isBroadGrant }
    }
}

extension SessionMessage {
    /// Whether a transcript shows this message. Messages that only call tools appear only
    /// when `showToolCalls` is on; tool results and empty messages never do.
    public func isShownInTranscript(showToolCalls: Bool) -> Bool {
        if isToolResultOnly { return false }
        if !showToolCalls && content.allSatisfy({ $0.type == "tool_use" }) { return false }
        return !plainText.isEmpty
    }
}

/// One value of the stacked activity chart.
public struct ActivityPoint: Hashable, Sendable, Identifiable {
    public static let needsYou = "Needs you"
    public static let running = "Running"
    public static let queued = "Queued"

    public var id: Int
    public var date: Date
    public var series: String
    public var count: Int
}

extension ActivityHistory {
    /// Needs-you, running and queued counts for each sample within `window` of `now`.
    public func points(window: TimeInterval, now: Date = Date()) -> [ActivityPoint] {
        let cutoff = now.addingTimeInterval(-window)
        var out: [ActivityPoint] = []
        for s in samples where s.date >= cutoff {
            let values = [(ActivityPoint.needsYou, s.needsInput), (ActivityPoint.running, s.running), (ActivityPoint.queued, s.queued)]
            for (series, count) in values {
                out.append(ActivityPoint(id: out.count, date: s.date, series: series, count: count))
            }
        }
        return out
    }
}
