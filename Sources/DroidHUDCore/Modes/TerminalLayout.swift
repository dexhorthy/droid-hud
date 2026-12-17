import Foundation

/// One line of the Terminal view's log.
public struct TerminalLine: Hashable, Sendable {
    public let time: Date
    public let droidId: String
    public let title: String
    public let status: ModeStatus
    /// Four-character status tag: WORK, WAIT, ERR, DONE, IDLE.
    public let tag: String
    /// The log message, without the droid title.
    public let message: String
}

/// Builds the Terminal view's synthetic live log from droids: working droids keep emitting lines, every
/// other droid's last line states its status at its last activity. Deterministic for a given `now`.
public enum TerminalLayout {
    static let verbs = ["read", "edit", "run", "grep", "test", "plan", "write"]
    static let objects = ["Sources/App.swift", "Package.swift", "README.md", "Tests/LoginTests.swift",
                          "scripts/ci.sh", "src/billing/v2.ts", "docs/release.md", "HUDPanel.swift",
                          "sync/Cache.swift", ".github/workflows/ci.yml", "settings.json", "Makefile"]

    /// A stable seed from a droid id (Swift's `hashValue` changes between runs).
    public static func seed(_ id: String) -> Int {
        id.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) & 0x7fff_ffff }
    }

    /// Seconds between a working droid's log lines (6 to 14).
    public static func period(_ id: String) -> Double { Double(6 + seed(id) % 9) }

    public static func tag(_ s: ModeStatus) -> String {
        switch s {
        case .working: return "WORK"
        case .waiting: return "WAIT"
        case .error: return "ERR"
        case .done: return "DONE"
        case .idle: return "IDLE"
        }
    }

    static func workMessage(seed: Int, k: Int) -> String {
        let v = verbs[abs(seed &+ k) % verbs.count]
        let o = objects[abs(seed &* 7 &+ k &* 3) % objects.count]
        switch v {
        case "run": return "run  swift test --filter \(o.split(separator: "/").last.map(String.init) ?? o)"
        case "test": return "test \(12 + abs(seed &+ k) % 80) passed"
        case "plan": return "plan step \(1 + abs(k) % 6)/6"
        default: return "\(v) \(o)"
        }
    }

    static func finalMessage(_ s: ModeStatus, seed: Int) -> String {
        switch s {
        case .waiting: return ["needs you: approve `git push`", "needs you: answer a question",
                               "needs you: allow network access"][seed % 3]
        case .error: return "exited: lost connection to machine"
        case .done: return "done, \(1 + seed % 9) files changed"
        case .idle: return "idle, waiting for a prompt"
        case .working: return "working"
        }
    }

    /// Seconds between repeated lines for a droid stuck in a status that needs attention.
    public static func reminderInterval(_ s: ModeStatus) -> Double? {
        switch s {
        case .waiting: return 45
        case .error: return 120
        default: return nil
        }
    }

    static func reminderMessage(_ s: ModeStatus, minutes: Int) -> String {
        s == .waiting ? "still waiting on you (\(max(minutes, 1))m)" : "retrying: machine offline (\(max(minutes, 1))m)"
    }

    /// The newest `count` lines (oldest first) as of `now`.
    public static func lines(_ droids: [ModeDroid], now: Date, count: Int) -> [TerminalLine] {
        guard count > 0, !droids.isEmpty else { return [] }
        var all: [(line: TerminalLine, order: Int)] = []
        for (index, d) in droids.enumerated() {
            let s = seed(d.id), p = period(d.id)
            let anchor = Double(s % 997)
            let end: Double
            if d.status == .working {
                end = now.timeIntervalSince1970
            } else {
                let last = min((d.lastActivity ?? now).timeIntervalSince1970, now.timeIntervalSince1970)
                all.append((TerminalLine(time: Date(timeIntervalSince1970: last), droidId: d.id, title: d.title,
                                         status: d.status, tag: tag(d.status),
                                         message: finalMessage(d.status, seed: s)), index))
                end = last - 1
                // Droids that need you keep nagging the log, so they never scroll out of sight for long.
                if let every = reminderInterval(d.status) {
                    var t = last + every, j = 1
                    while t <= now.timeIntervalSince1970 {
                        all.append((TerminalLine(time: Date(timeIntervalSince1970: t), droidId: d.id, title: d.title,
                                                 status: d.status, tag: tag(d.status),
                                                 message: reminderMessage(d.status, minutes: Int(t - last) / 60)), index))
                        t += every; j += 1
                    }
                }
            }
            let latestK = Int(((end - anchor) / p).rounded(.down))
            for k in stride(from: latestK, to: latestK - count, by: -1) {
                let t = anchor + Double(k) * p
                if let started = d.startedAt?.timeIntervalSince1970, t < started { break }
                all.append((TerminalLine(time: Date(timeIntervalSince1970: t), droidId: d.id, title: d.title,
                                         status: .working, tag: tag(.working),
                                         message: workMessage(seed: s, k: k)), index))
            }
        }
        all.sort { ($0.line.time, $0.order) > ($1.line.time, $1.order) }
        return all.prefix(count).reversed().map(\.line)
    }

    /// Width of the title column: about two fifths of the row, never narrower than the size
    /// class's minimum, and capped so the message column keeps most of a wide row.
    public static func titleWidth(rowWidth: Double, minimum: Double) -> Double {
        min(300, max(minimum, (rowWidth * 0.4).rounded(.down)))
    }

    /// Visible line count for a given height and line height, leaving `reserved` points for chrome.
    public static func visibleCount(height: Double, lineHeight: Double, reserved: Double = 0) -> Int {
        guard lineHeight > 0 else { return 0 }
        return max(0, Int(((height - reserved) / lineHeight).rounded(.down)))
    }
}
