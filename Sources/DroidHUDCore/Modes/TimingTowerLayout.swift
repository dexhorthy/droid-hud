import Foundation

/// Status of a car on the timing tower. Raw values match the HUD's `ModeStatus`.
public enum TimingTowerStatus: String, CaseIterable, Sendable {
    case working, waiting, idle, error, done
}

/// What the tower shows in the interval column for a car.
public enum TimingTowerFlag: String, Sendable, Equatable {
    /// On track: shows an interval to the car ahead.
    case running
    /// Waiting on the user: in the pit lane.
    case pit
    /// Idle: parked in the garage, still classified behind the running cars.
    case garage
    /// Done: took the chequered flag.
    case finished
    /// Error: retired.
    case out
}

/// One mini-sector of a lap. A lap has three.
public enum TimingTowerSector: Equatable, Sendable {
    case empty
    /// The sector the car is in right now.
    case current
    case complete
}

/// Tyre compound by stint length (time since the droid started).
public enum TimingTowerTyre: String, Sendable {
    case soft = "S", medium = "M", hard = "H"
}

public struct TimingTowerEntry: Equatable, Sendable {
    public let id: String
    public let title: String
    public let status: TimingTowerStatus
    public let startedAt: Date?
    public let lastActivity: Date?
    public let progress: Double?
    public let tokens: Int?

    public init(id: String, title: String, status: TimingTowerStatus, startedAt: Date? = nil,
                lastActivity: Date? = nil, progress: Double? = nil, tokens: Int? = nil) {
        self.id = id
        self.title = title
        self.status = status
        self.startedAt = startedAt
        self.lastActivity = lastActivity
        self.progress = progress
        self.tokens = tokens
    }
}

public struct TimingTowerRow: Identifiable, Equatable, Sendable {
    public let id: String
    public let position: Int
    public let title: String
    /// Three-letter driver code, unique within the tower.
    public let code: String
    public let status: TimingTowerStatus
    public let flag: TimingTowerFlag
    /// Seconds behind the car ahead (by start time). Nil for the leader or when unknown.
    public let interval: TimeInterval?
    /// Seconds behind the leader. Nil for the leader or when unknown.
    public let gap: TimeInterval?
    /// Seconds since the car's last activity.
    public let quiet: TimeInterval?
    /// Seconds since the car started.
    public let stint: TimeInterval?
    public let sectors: [TimingTowerSector]
    public let tyre: TimingTowerTyre?
    public let progress: Double?
    public let tokens: Int?
    /// The running car that is furthest through its lap (best progress). At most one per tower.
    public let fastest: Bool
}

public enum TimingTowerLayout {
    /// One lap of the activity "circuit". Gaps longer than this read as lapped cars.
    public static let lapSeconds: TimeInterval = 300
    /// Seconds a car holds each ticker page in the strip.
    public static let tickerDwell: TimeInterval = 4

    // MARK: Classification

    static func tier(_ status: TimingTowerStatus) -> Int {
        switch status {
        case .working: return 0
        case .waiting: return 1
        case .idle: return 2
        case .done: return 3
        case .error: return 4
        }
    }

    static func flag(_ status: TimingTowerStatus) -> TimingTowerFlag {
        switch status {
        case .working: return .running
        case .waiting: return .pit
        case .idle: return .garage
        case .done: return .finished
        case .error: return .out
        }
    }

    /// Most recent sign of life: last activity, else start time.
    static func lastSeen(_ e: TimingTowerEntry) -> Date? { e.lastActivity ?? e.startedAt }

    /// Ranks entries like a race classification: running cars first, then the pit lane, the garage,
    /// finishers and retirements. Within a group the longest-running car leads (most race distance);
    /// ties break on progress, then title, then id, so the order is stable.
    public static func order(_ entries: [TimingTowerEntry]) -> [TimingTowerEntry] {
        entries.sorted { a, b in
            let ta = tier(a.status), tb = tier(b.status)
            if ta != tb { return ta < tb }
            let la = a.startedAt, lb = b.startedAt
            switch (la, lb) {
            case let (x?, y?) where x != y: return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            default: break
            }
            let pa = a.progress ?? -1, pb = b.progress ?? -1
            if pa != pb { return pa > pb }
            if a.title != b.title { return a.title < b.title }
            return a.id < b.id
        }
    }

    /// Builds the classified rows for the tower.
    public static func rows(_ entries: [TimingTowerEntry], now: Date) -> [TimingTowerRow] {
        let ordered = order(entries)
        let codes = driverCodes(ordered.map { ($0.id, $0.title) })
        let fastestID = ordered
            .filter { $0.status == .working && ($0.progress ?? -1) >= 0 }
            .max { ($0.progress ?? 0) < ($1.progress ?? 0) }?.id
        // Race distance is time on track, so a car that started later is behind by the difference.
        let leaderStart = ordered.first?.startedAt
        var previousStart: Date? = nil
        var rows: [TimingTowerRow] = []
        rows.reserveCapacity(ordered.count)
        for (i, e) in ordered.enumerated() {
            let seen = lastSeen(e)
            var interval: TimeInterval? = nil
            var gap: TimeInterval? = nil
            if i > 0, let start = e.startedAt {
                if let previousStart { interval = max(0, start.timeIntervalSince(previousStart)) }
                if let leaderStart { gap = max(0, start.timeIntervalSince(leaderStart)) }
            }
            let stint = e.startedAt.map { max(0, now.timeIntervalSince($0)) }
            rows.append(TimingTowerRow(
                id: e.id, position: i + 1, title: e.title, code: codes[e.id] ?? "---",
                status: e.status, flag: flag(e.status), interval: interval, gap: gap,
                quiet: seen.map { max(0, now.timeIntervalSince($0)) }, stint: stint,
                sectors: sectors(status: e.status, progress: e.progress, stint: stint),
                tyre: stint.map(tyre), progress: e.progress.map { min(max($0, 0), 1) },
                tokens: e.tokens, fastest: e.id == fastestID))
            if e.startedAt != nil { previousStart = e.startedAt }
        }
        return rows
    }

    // MARK: Sectors and tyres

    /// Three mini-sectors. With known progress, each third completed lights a sector. Without it, a
    /// running car moves round the lap by elapsed stint time so the tower still shows it circulating.
    public static func sectors(status: TimingTowerStatus, progress: Double?, stint: TimeInterval?) -> [TimingTowerSector] {
        if status == .done { return [.complete, .complete, .complete] }
        let index: Int
        if let progress {
            index = min(Int((min(max(progress, 0), 1) * 3).rounded(.down)), 2)
        } else if let stint, status == .working {
            index = Int((stint.truncatingRemainder(dividingBy: lapSeconds) / lapSeconds * 3).rounded(.down)) % 3
        } else {
            index = 0
        }
        return (0..<3).map { s in
            if s < index { return .complete }
            if s == index { return status == .idle ? .empty : .current }
            return .empty
        }
    }

    public static func tyre(_ stint: TimeInterval) -> TimingTowerTyre {
        if stint < 15 * 60 { return .soft }
        if stint < 60 * 60 { return .medium }
        return .hard
    }

    // MARK: Driver codes

    /// F1-style three-letter codes from titles: the first letters of the first three words, or the
    /// first three letters of a single word. Clashes get a digit suffix in order of appearance.
    public static func driverCodes(_ items: [(id: String, title: String)]) -> [String: String] {
        var used = Set<String>()
        var result: [String: String] = [:]
        for item in items {
            let base = baseCode(item.title)
            var code = base
            var n = 2
            while used.contains(code) {
                code = String(base.prefix(2)) + String(n % 10)
                if n >= 10 { code = String(base.prefix(1)) + String(format: "%02d", n % 100) }
                n += 1
                if n > 200 { break }
            }
            used.insert(code)
            result[item.id] = code
        }
        return result
    }

    static func baseCode(_ title: String) -> String {
        let words = title.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !$0.isEmpty }
        var code: String
        if words.count >= 3 {
            code = words.prefix(3).compactMap { $0.first.map(String.init) }.joined()
        } else if words.count == 2 {
            code = String(words[0].prefix(2)) + String(words[1].prefix(1))
        } else if let w = words.first {
            code = String(w.prefix(3))
        } else {
            code = ""
        }
        code = code.uppercased()
        while code.count < 3 { code += "X" }
        return String(code.prefix(3))
    }

    // MARK: Formatting

    /// Interval text: "+4.2", "+1:24", "+1 LAP", "+3 LAPS".
    public static func formatInterval(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite else { return "—" }
        let s = max(0, seconds)
        if s >= lapSeconds {
            let laps = Int(s / lapSeconds)
            return "+\(laps) LAP" + (laps == 1 ? "" : "S")
        }
        if s < 60 { return String(format: "+%.1f", s) }
        let whole = Int(s)
        return String(format: "+%d:%02d", whole / 60, whole % 60)
    }

    /// Clock text for stints and pit timers: "0:42", "12:05", "1:02:09".
    public static func formatClock(_ seconds: TimeInterval?) -> String {
        guard let seconds, seconds.isFinite else { return "—" }
        let whole = Int(max(0, seconds))
        let h = whole / 3600, m = (whole % 3600) / 60, s = whole % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    /// Compact token count: "840", "12.4K", "1.2M".
    public static func formatTokens(_ tokens: Int?) -> String {
        guard let tokens else { return "—" }
        let t = Double(max(0, tokens))
        if t >= 1_000_000 { return String(format: "%.1fM", t / 1_000_000) }
        if t >= 1_000 { return String(format: "%.1fK", t / 1_000) }
        return String(Int(t))
    }

    /// The race lap: finished cars over the field, as "LAP 3/12". At least lap 1 once anyone races.
    public static func lap(_ rows: [TimingTowerRow]) -> (current: Int, total: Int) {
        let total = rows.count
        guard total > 0 else { return (0, 0) }
        let finished = rows.filter { $0.flag == .finished }.count
        return (min(max(finished, 1), total), total)
    }

    // MARK: Motion helpers

    /// Positions gained (positive) or lost (negative) since the previous order. New cars get no delta.
    public static func positionDeltas(previous: [String], current: [String]) -> [String: Int] {
        var before: [String: Int] = [:]
        for (i, id) in previous.enumerated() where before[id] == nil { before[id] = i }
        var out: [String: Int] = [:]
        for (i, id) in current.enumerated() {
            if let b = before[id], b != i { out[id] = b - i }
        }
        return out
    }

    /// How many rows fit in `height`, and how many are left over for a "+N" footer. When rows overflow
    /// one row is given up to the footer.
    public static func fit(total: Int, height: Double, rowHeight: Double, footerHeight: Double) -> (shown: Int, overflow: Int) {
        guard total > 0, rowHeight > 0, height > 0 else { return (0, total) }
        let all = Int((height / rowHeight).rounded(.down))
        if all >= total { return (total, 0) }
        let shown = max(0, Int(((height - footerHeight) / rowHeight).rounded(.down)))
        return (min(shown, total), total - min(shown, total))
    }

    /// Ticker page for the strip: which car leads the visible window at `elapsed` seconds, stepping
    /// one car every `dwell` seconds and wrapping round the field.
    public static func tickerStart(elapsed: TimeInterval, count: Int, visible: Int, dwell: TimeInterval = tickerDwell) -> Int {
        guard count > visible, count > 0, dwell > 0, elapsed.isFinite else { return 0 }
        return Int((max(0, elapsed) / dwell).rounded(.down)) % count
    }

    /// Indices of the cars shown in the strip window starting at `start`, wrapping round the field.
    public static func tickerWindow(start: Int, count: Int, visible: Int) -> [Int] {
        guard count > 0, visible > 0 else { return [] }
        if count <= visible { return Array(0..<count) }
        return (0..<visible).map { (start + $0) % count }
    }

    /// Phase 0..<1 of the working sweep across the current sector (one pass every 2.8 s).
    public static func sweepPhase(_ time: TimeInterval, period: TimeInterval = 2.8) -> Double {
        guard period > 0, time.isFinite else { return 0 }
        let p = time.truncatingRemainder(dividingBy: period) / period
        return p < 0 ? p + 1 : p
    }
    // MARK: Track map

    /// Where a car sits on the lap, 0..<1, for the track map. Running and garaged cars use progress,
    /// or stint time when progress is unknown. Pit, finished and retired cars are not on track.
    public static func trackFraction(_ row: TimingTowerRow) -> Double? {
        guard row.flag == .running || row.flag == .garage else { return nil }
        if let p = row.progress { return min(max(p, 0), 1).truncatingRemainder(dividingBy: 1) }
        if let stint = row.stint { return stint.truncatingRemainder(dividingBy: lapSeconds) / lapSeconds }
        return 0
    }

    /// A point on a rounded-rectangle circuit with its top-left at (`x`, `y`). Fraction 0 is the
    /// start line at the middle of the bottom straight; the lap runs right, up, across the top and
    /// back down the left.
    public static func trackPoint(fraction: Double, x: Double, y: Double, width: Double, height: Double,
                                  radius: Double) -> (x: Double, y: Double) {
        let r = max(0, min(radius, min(width, height) / 2))
        let w = width - 2 * r, h = height - 2 * r
        let arc = Double.pi * r / 2
        let total = 2 * w + 2 * h + 4 * arc
        let midX = x + width / 2
        guard total > 0 else { return (midX, y + height / 2) }
        var f = fraction.truncatingRemainder(dividingBy: 1)
        if f < 0 { f += 1 }
        var d = f * total

        func corner(_ cx: Double, _ cy: Double, from start: Double, _ t: Double) -> (x: Double, y: Double) {
            // Angles in screen space (y down); the lap turns counter-clockwise on screen, so angle falls.
            let a = start - (t / max(arc, .ulpOfOne)) * (.pi / 2)
            return (cx + r * cos(a), cy + r * sin(a))
        }
        let left = x, right = x + width, top = y, bottom = y + height
        if d <= w / 2 { return (midX + d, bottom) }
        d -= w / 2
        if d <= arc { return corner(right - r, bottom - r, from: .pi / 2, d) }
        d -= arc
        if d <= h { return (right, bottom - r - d) }
        d -= h
        if d <= arc { return corner(right - r, top + r, from: 0, d) }
        d -= arc
        if d <= w { return (right - r - d, top) }
        d -= w
        if d <= arc { return corner(left + r, top + r, from: -.pi / 2, d) }
        d -= arc
        if d <= h { return (left, top + r + d) }
        d -= h
        if d <= arc { return corner(left + r, bottom - r, from: -.pi, d) }
        d -= arc
        return (left + r + min(d, w / 2), bottom)
    }
}
