import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths for the Big Numbers view: a scoreboard wall of five figures
/// (working, needs you, idle, errors, tokens today).
public enum BigNumbersLayout {

    // MARK: Inputs

    /// One droid, reduced to what the scoreboard needs. `status` is a ModeStatus raw value.
    public struct Entry: Equatable {
        public let id: String
        public let status: String
        public let startedAt: Date?
        public let lastActivity: Date?
        public let progress: Double?
        public let tokens: Int?

        public init(id: String, status: String, startedAt: Date? = nil, lastActivity: Date? = nil,
                    progress: Double? = nil, tokens: Int? = nil) {
            self.id = id
            self.status = status
            self.startedAt = startedAt
            self.lastActivity = lastActivity
            self.progress = progress
            self.tokens = tokens
        }

        var lastSeen: Date? { lastActivity ?? startedAt }
    }

    /// Canonical reading order of the tiles. Never changes, so tiles keep their place
    /// when the hero moves.
    public enum Metric: String, CaseIterable, Equatable {
        case working, needsYou, idle, errors, tokens

        /// Fits a narrow inline label column.
        public var shortLabel: String { self == .tokens ? "Tokens" : label }

        public var label: String {
            switch self {
            case .working: return "Working"
            case .needsYou: return "Needs you"
            case .idle: return "Idle"
            case .errors: return "Errors"
            case .tokens: return "Tokens today"
            }
        }

        /// Which ModeStatus raw values the tile counts. Done droids sit in the idle tile.
        public var statuses: Set<String> {
            switch self {
            case .working: return ["working"]
            case .needsYou: return ["waiting"]
            case .idle: return ["idle", "done"]
            case .errors: return ["error"]
            case .tokens: return []
            }
        }
    }

    /// Mirrors HUDSizeClass raw values.
    public enum Size: String, CaseIterable { case strip, column, compact, regular, large }

    // MARK: Tally

    public struct Tally: Equatable {
        public var working = 0, waiting = 0, idle = 0, done = 0, error = 0, tokens = 0

        public init(working: Int = 0, waiting: Int = 0, idle: Int = 0, done: Int = 0, error: Int = 0, tokens: Int = 0) {
            self.working = working
            self.waiting = waiting
            self.idle = idle
            self.done = done
            self.error = error
            self.tokens = tokens
        }

        public init(_ entries: [Entry]) {
            for e in entries {
                switch e.status {
                case "working": working += 1
                case "waiting": waiting += 1
                case "done": done += 1
                case "error": error += 1
                default: idle += 1
                }
                tokens += max(0, e.tokens ?? 0)
            }
        }

        public func value(_ m: Metric) -> Int {
            switch m {
            case .working: return working
            case .needsYou: return waiting
            case .idle: return idle + done
            case .errors: return error
            case .tokens: return tokens
            }
        }

        /// The tile that gets the most room: whatever most deserves the user's eye.
        public var hero: Metric {
            if waiting > 0 { return .needsYou }
            if error > 0 { return .errors }
            if working > 0 { return .working }
            return .idle
        }
    }

    // MARK: Number formatting

    /// Splits a count into scoreboard digits and a unit, at most four significant characters.
    /// 987 → ("987", ""), 12_345 → ("12.3", "K"), 999_999 → ("1.00", "M").
    public static func compact(_ n: Int) -> (digits: String, unit: String) {
        let n = max(0, n)
        if n < 1000 { return ("\(n)", "") }
        let units = ["K", "M", "B", "T"]
        var value = Double(n) / 1000
        var i = 0
        while true {
            let text = fixed(value)
            if Double(text) ?? 0 < 1000 || i == units.count - 1 { return (text, units[i]) }
            value /= 1000
            i += 1
        }
    }

    private static func fixed(_ v: Double) -> String {
        // Pick decimals after rounding, so 9.999 becomes "10.0" rather than "10.00".
        let two = String(format: "%.2f", v)
        if (Double(two) ?? 0) < 10 { return two }
        let one = String(format: "%.1f", v)
        if (Double(one) ?? 0) < 100 { return one }
        return String(format: "%.0f", v)
    }

    /// Short age for captions: 42s, 12m, 2h 14m, 3d.
    public static func age(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86_400 {
            let m = (s % 3600) / 60
            return m == 0 ? "\(s / 3600)h" : "\(s / 3600)h \(m)m"
        }
        return "\(s / 86_400)d"
    }

    // MARK: Members and captions

    /// The droids a tile stands for, most urgent first.
    public static func members(_ m: Metric, in entries: [Entry]) -> [Entry] {
        let far = Date.distantPast
        switch m {
        case .needsYou:
            // Longest wait first.
            return entries.filter { $0.status == "waiting" }
                .sorted { ($0.lastSeen ?? far, $0.id) < ($1.lastSeen ?? far, $1.id) }
        case .working:
            // Closest to finishing first, then longest running.
            return entries.filter { $0.status == "working" }.sorted {
                let a = $0.progress ?? -1, b = $1.progress ?? -1
                if a != b { return a > b }
                return ($0.startedAt ?? far, $0.id) < ($1.startedAt ?? far, $1.id)
            }
        case .errors:
            // Freshest failure first.
            return entries.filter { $0.status == "error" }
                .sorted { ($0.lastSeen ?? far, $1.id) > ($1.lastSeen ?? far, $0.id) }
        case .idle:
            // Idle before done, then most recently active.
            return entries.filter { m.statuses.contains($0.status) }.sorted {
                let a = $0.status == "done" ? 1 : 0, b = $1.status == "done" ? 1 : 0
                if a != b { return a < b }
                return ($0.lastSeen ?? far, $1.id) > ($1.lastSeen ?? far, $0.id)
            }
        case .tokens:
            return entries.filter { ($0.tokens ?? 0) > 0 }
                .sorted { ($0.tokens ?? 0, $1.id) > ($1.tokens ?? 0, $0.id) }
        }
    }

    /// One line of context under each label, in plain mono words.
    public static func caption(_ m: Metric, entries: [Entry], now: Date) -> String {
        let group = members(m, in: entries)
        switch m {
        case .working:
            guard !group.isEmpty else { return entries.isEmpty ? "No droids yet" : "Nothing running" }
            let progress = group.compactMap(\.progress)
            let longest = group.compactMap(\.startedAt).map { now.timeIntervalSince($0) }.max()
            var parts: [String] = []
            if !progress.isEmpty {
                let avg = progress.map { min(max($0, 0), 1) }.reduce(0, +) / Double(progress.count)
                parts.append("\(Int((avg * 100).rounded()))% avg")
            }
            if let longest { parts.append("longest \(age(longest))") }
            return parts.isEmpty ? "\(group.count) running" : parts.joined(separator: " · ")
        case .needsYou:
            guard let first = group.first else { return "All clear" }
            guard let seen = first.lastSeen else { return "Waiting" }
            return "Oldest \(age(now.timeIntervalSince(seen)))"
        case .idle:
            let done = group.filter { $0.status == "done" }.count
            if group.isEmpty { return "None" }
            return done > 0 ? "\(done) done" : "Resting"
        case .errors:
            guard let first = group.first else { return "None" }
            guard let seen = first.lastSeen else { return "Check logs" }
            return "Latest \(age(now.timeIntervalSince(seen))) ago"
        case .tokens:
            guard !group.isEmpty else { return "No usage yet" }
            let total = group.compactMap(\.tokens).reduce(0, +)
            let avg = compact(total / group.count)
            return "\(avg.digits)\(avg.unit) avg · \(group.count) \(group.count == 1 ? "droid" : "droids")"
        }
    }

    // MARK: Tiles

    public struct Tile: Equatable {
        public let metric: Metric
        public let rect: CGRect
        public let isHero: Bool
        /// Point size for the big figure.
        public let numberSize: CGFloat
        /// Room for a row of per-droid pips under the figure.
        public let showsPips: Bool
        /// Short tiles put the label column beside the figure instead of above it.
        public let isInline: Bool
        /// Width of that label column; 0 when stacked.
        public let labelWidth: CGFloat
        /// Hairline rules on edges shared with a neighbour (never on the container's edge).
        public let ruleTrailing: Bool
        public let ruleBottom: Bool
    }
    /// Inner padding of a tile, per size.
    public static func padding(_ size: Size) -> CGFloat {
        switch size {
        case .strip: return 10
        case .column, .compact: return 10
        case .regular: return 12
        case .large: return 16
        }
    }

    static let labelHeight: CGFloat = 14
    static let pipBand: CGFloat = 12
    static let inlineGap: CGFloat = 8
    /// Width of one digit as a fraction of the point size (Geist Light, monospaced digits).
    static let digitAdvance: CGFloat = 0.6
    /// Line box of a figure as a fraction of the point size.
    static let lineBox: CGFloat = 1.0
    public static let minNumber: CGFloat = 14
    public static let maxNumber: CGFloat = 200

    /// Tile rectangles for a container. Tiles share edges; dividers are drawn between them.
    public static func tiles(in container: CGSize, size: Size, tally: Tally) -> [Tile] {
        let w = max(container.width, 1), h = max(container.height, 1)
        let hero = tally.hero
        var rects: [Metric: CGRect] = [:]
        let order = Metric.allCases

        func weight(_ m: Metric) -> CGFloat { m == hero ? 1.5 : (m == .tokens ? 1.25 : 1) }

        switch size {
        case .strip:
            let total = order.map(weight).reduce(0, +)
            var x: CGFloat = 0
            for m in order {
                let tw = w * weight(m) / total
                rects[m] = CGRect(x: x, y: 0, width: tw, height: h)
                x += tw
            }
        case .column:
            let total = order.map(weight).reduce(0, +)
            var y: CGFloat = 0
            for m in order {
                let th = h * weight(m) / total
                rects[m] = CGRect(x: 0, y: y, width: w, height: th)
                y += th
            }
        case .compact, .regular:
            // Hero across the top, the other four in a 2×2 grid in reading order.
            let heroH = h * (size == .compact ? 0.38 : 0.42)
            rects[hero] = CGRect(x: 0, y: 0, width: w, height: heroH)
            let rest = order.filter { $0 != hero }
            let cellW = w / 2, cellH = (h - heroH) / 2
            for (i, m) in rest.enumerated() {
                rects[m] = CGRect(x: CGFloat(i % 2) * cellW, y: heroH + CGFloat(i / 2) * cellH,
                                  width: cellW, height: cellH)
            }
        case .large:
            // Hero fills the left half, the other four in a 2×2 grid on the right.
            let heroW = w * 0.5
            rects[hero] = CGRect(x: 0, y: 0, width: heroW, height: h)
            let rest = order.filter { $0 != hero }
            let cellW = (w - heroW) / 2, cellH = h / 2
            for (i, m) in rest.enumerated() {
                rects[m] = CGRect(x: heroW + CGFloat(i % 2) * cellW, y: CGFloat(i / 2) * cellH,
                                  width: cellW, height: cellH)
            }
        }

        let pad = padding(size)
        let eps: CGFloat = 0.5
        return order.compactMap { m in
            guard let r = rects[m] else { return nil }
            let inner = CGSize(width: max(r.width - pad * 2, 0), height: max(r.height - pad * 2, 0))
            let figure = figureText(m, tally: tally)
            let chars = figure.digits.count + (figure.unit.isEmpty ? 0 : 1)
            let inline = inner.height < 56 && inner.width > inner.height * 2
            let labelW = inline ? min(110, max(inner.width * 0.45, min(72, inner.width * 0.6))) : 0
            let pips = !inline && inner.height - labelHeight >= 44
            let box = inline
                ? CGSize(width: inner.width - labelW - inlineGap, height: inner.height)
                : CGSize(width: inner.width, height: inner.height - labelHeight - (pips ? pipBand : 0))
            return Tile(metric: m, rect: r, isHero: m == hero, numberSize: numberSize(characters: chars, in: box),
                        showsPips: pips, isInline: inline, labelWidth: labelW,
                        ruleTrailing: r.maxX < w - eps, ruleBottom: r.maxY < h - eps)
        }
    }
    /// The figure a tile shows.
    public static func figureText(_ m: Metric, tally: Tally) -> (digits: String, unit: String) {
        m == .tokens ? compact(tally.tokens) : (String(tally.value(m)), "")
    }

    /// Largest point size whose figure fits the box. Sized for at least two characters, so
    /// "7" and "12" sit at the same size and a count changing never makes the wall jump.
    public static func numberSize(characters: Int, in box: CGSize) -> CGFloat {
        let chars = CGFloat(max(characters, 2))
        let byWidth = box.width / (chars * digitAdvance)
        let byHeight = box.height / lineBox
        let s = min(byWidth, byHeight).rounded(.down)
        return min(max(s, minNumber), maxNumber)
    }

    // MARK: Pips and token bar

    /// How many pips fit a row, keeping room for a "+N" tag when they don't all fit.
    public static func pipRow(count: Int, width: CGFloat, pip: CGFloat = 6, gap: CGFloat = 4,
                              overflowTag: CGFloat = 28) -> (shown: Int, overflow: Int) {
        guard count > 0, width > pip else { return (0, max(count, 0)) }
        let pitch = pip + gap
        let fit = Int((width + gap) / pitch)
        if count <= fit { return (count, 0) }
        let shown = max(0, Int((width - overflowTag + gap) / pitch))
        return (shown, count - shown)
    }

    public struct Segment: Equatable {
        public let id: String?   // nil for the merged "others" segment
        public let x: CGFloat
        public let width: CGFloat
    }

    /// Splits a bar into per-droid token shares, biggest first. Shares under `minWidth`
    /// merge into one trailing "others" segment so the bar stays readable at 60 droids.
    public static func tokenSegments(_ entries: [Entry], width: CGFloat, gap: CGFloat = 2,
                                     minWidth: CGFloat = 3) -> [Segment] {
        let group = members(.tokens, in: entries)
        let total = group.compactMap(\.tokens).reduce(0, +)
        guard total > 0, width > 0 else { return [] }
        var kept: [(String?, Int)] = []
        var other = 0
        for e in group {
            let t = e.tokens ?? 0
            if width * CGFloat(t) / CGFloat(total) >= minWidth { kept.append((e.id, t)) } else { other += t }
        }
        if other > 0 { kept.append((nil, other)) }
        let usable = max(width - gap * CGFloat(kept.count - 1), 0)
        var x: CGFloat = 0
        return kept.map { id, t in
            let w = usable * CGFloat(t) / CGFloat(total)
            defer { x += w + gap }
            return Segment(id: id, x: x, width: w)
        }
    }
}
