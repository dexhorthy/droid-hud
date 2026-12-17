import Foundation

/// Pure layout and game-rule maths for the Raid Frames HUD mode: MMO party frames where each
/// droid is a unit frame (health = progress, resource = tokens, debuffs = trouble, aggro = needs you).
public enum RaidFramesLayout {
    /// Mirrors the app's `ModeStatus` raw values so the core stays free of SwiftUI.
    public enum Status: String, CaseIterable, Sendable {
        case working, waiting, idle, error, done
    }

    public struct Unit: Equatable, Sendable {
        public let id: String
        public let title: String
        public let status: Status
        public let group: String?
        public let startedAt: Date?
        public let lastActivity: Date?
        public let progress: Double?
        public let tokens: Int?

        public init(id: String, title: String, status: Status, group: String? = nil,
                    startedAt: Date? = nil, lastActivity: Date? = nil,
                    progress: Double? = nil, tokens: Int? = nil) {
            self.id = id
            self.title = title
            self.status = status
            self.group = group
            self.startedAt = startedAt
            self.lastActivity = lastActivity
            self.progress = progress
            self.tokens = tokens
        }
    }

    // MARK: - Vitals

    /// Activity older than this on a working or waiting droid counts as stalled.
    public static let staleAfter: TimeInterval = 10 * 60
    /// A run longer than this earns the fatigue debuff.
    public static let fatigueAfter: TimeInterval = 2 * 60 * 60
    /// Idle droids quiet for longer than this are drawn "out of range" (dimmed).
    public static let outOfRangeAfter: TimeInterval = 30 * 60

    /// Health is task progress. Done is always full; unknown progress returns nil.
    public static func health(_ u: Unit) -> Double? {
        if u.status == .done { return 1 }
        guard let p = u.progress, p.isFinite else { return nil }
        return min(1, max(0, p))
    }

    /// Resource (mana) is token use, log-scaled against the raid's biggest spender.
    public static func resource(tokens: Int?, maxTokens: Int) -> Double {
        guard let t = tokens, t > 0, maxTokens > 0 else { return 0 }
        return min(1, log1p(Double(t)) / log1p(Double(max(maxTokens, t))))
    }

    public static func isAggro(_ u: Unit) -> Bool { u.status == .waiting }
    public static func isDown(_ u: Unit) -> Bool { u.status == .error }

    public static func isOutOfRange(_ u: Unit, now: Date) -> Bool {
        guard u.status == .idle else { return false }
        guard let last = u.lastActivity else { return true }
        return now.timeIntervalSince(last) > outOfRangeAfter
    }

    public enum Debuff: String, CaseIterable, Sendable {
        case crashed   // status error
        case stalled   // working or waiting, no activity for a while
        case fatigue   // running for hours

        /// Two-letter mono glyph drawn in the debuff square.
        public var glyph: String {
            switch self {
            case .crashed: return "ER"
            case .stalled: return "ZZ"
            case .fatigue: return "2H"
            }
        }

        public var label: String {
            switch self {
            case .crashed: return "crashed"
            case .stalled: return "stalled"
            case .fatigue: return "long run"
            }
        }
    }

    public static func debuffs(_ u: Unit, now: Date) -> [Debuff] {
        var out: [Debuff] = []
        if u.status == .error { out.append(.crashed) }
        if u.status == .working || u.status == .waiting,
           let last = u.lastActivity, now.timeIntervalSince(last) > staleAfter {
            out.append(.stalled)
        }
        if u.status != .done, let start = u.startedAt, now.timeIntervalSince(start) > fatigueAfter {
            out.append(.fatigue)
        }
        return out
    }

    /// Lower sorts first: whoever needs attention leads the raid.
    public static func priority(_ s: Status) -> Int {
        switch s {
        case .waiting: return 0
        case .error: return 1
        case .working: return 2
        case .idle: return 3
        case .done: return 4
        }
    }

    /// Unit indices in priority order, stable within a status.
    public static func ordered(_ units: [Unit]) -> [Int] {
        units.indices.sorted { a, b in
            let pa = priority(units[a].status), pb = priority(units[b].status)
            return pa != pb ? pa < pb : a < b
        }
    }

    // MARK: - Parties

    public struct Party: Equatable, Sendable {
        public let name: String
        public let members: [Int]
    }

    /// Groups units by workstream into parties of at most `size`, like raid groups.
    /// Parties holding the most urgent unit come first; ties break by name.
    public static func parties(_ units: [Unit], size: Int = 5) -> [Party] {
        let size = max(1, size)
        var byGroup: [String: [Int]] = [:]
        for i in ordered(units) {
            let raw = units[i].group?.trimmingCharacters(in: .whitespaces) ?? ""
            byGroup[raw.isEmpty ? "solo" : raw, default: []].append(i)
        }
        let urgency: (String) -> Int = { name in
            byGroup[name]!.map { priority(units[$0].status) }.min() ?? 9
        }
        let names = byGroup.keys.sorted { a, b in
            let ua = urgency(a), ub = urgency(b)
            return ua != ub ? ua < ub : a < b
        }
        var out: [Party] = []
        for name in names {
            let members = byGroup[name]!
            let chunks = stride(from: 0, to: members.count, by: size).map {
                Array(members[$0..<min($0 + size, members.count)])
            }
            for (k, chunk) in chunks.enumerated() {
                out.append(Party(name: k == 0 ? name : "\(name) \(k + 1)", members: chunk))
            }
        }
        return out
    }

    // MARK: - Grids

    public struct Cell: Equatable, Sendable {
        public let member: Int
        public let rect: CGRect
    }

    public struct Header: Equatable, Sendable {
        public let name: String
        public let count: Int
        public let rect: CGRect
    }

    public struct Plan: Equatable, Sendable {
        public var cells: [Cell] = []
        public var headers: [Header] = []
        /// Units that did not fit; shown in `overflowRect` as "+N".
        public var overflow: Int = 0
        public var overflowRect: CGRect? = nil
        public var cellSize: CGSize = .zero
        public static let empty = Plan()
    }

    /// Places `order` in a uniform grid inside `rect`, picking the column count whose cells come
    /// closest to `maxCell` without dropping below `minCell`. When nothing fits, the grid fills at
    /// `minCell` and the last slot becomes an overflow tile.
    public static func flat(order: [Int], in rect: CGRect, gap: CGFloat,
                            minCell: CGSize, maxCell: CGSize) -> Plan {
        let n = order.count
        guard n > 0, rect.width > 0, rect.height > 0 else { return .empty }
        var best: (cols: Int, size: CGSize, score: CGFloat)?
        for cols in 1...n {
            let rows = (n + cols - 1) / cols
            let w = min(maxCell.width, (rect.width - gap * CGFloat(cols - 1)) / CGFloat(cols))
            let h = min(maxCell.height, (rect.height - gap * CGFloat(rows - 1)) / CGFloat(rows))
            guard w >= minCell.width, h >= minCell.height else { continue }
            let score = min(w / maxCell.width, h / maxCell.height)
            if best == nil || score > best!.score + 0.0001 { best = (cols, CGSize(width: w, height: h), score) }
        }
        var plan = Plan()
        if let b = best {
            plan.cellSize = b.size
            for (k, m) in order.enumerated() {
                plan.cells.append(Cell(member: m, rect: slot(k, cols: b.cols, size: b.size, gap: gap, in: rect)))
            }
            return plan
        }
        let cols = max(1, Int((rect.width + gap) / (minCell.width + gap)))
        let rows = max(1, Int((rect.height + gap) / (minCell.height + gap)))
        let size = CGSize(
            width: min(maxCell.width, (rect.width - gap * CGFloat(cols - 1)) / CGFloat(cols)),
            height: min(maxCell.height, (rect.height - gap * CGFloat(rows - 1)) / CGFloat(rows)))
        let capacity = cols * rows
        plan.cellSize = size
        let visible = n > capacity ? capacity - 1 : n
        for k in 0..<visible {
            plan.cells.append(Cell(member: order[k], rect: slot(k, cols: cols, size: size, gap: gap, in: rect)))
        }
        if visible < n {
            plan.overflow = n - visible
            plan.overflowRect = slot(visible, cols: cols, size: size, gap: gap, in: rect)
        }
        return plan
    }

    /// Raid layout: each party is a column of frames under a header, columns wrap into bands.
    /// Falls back to `flat` (no headers) when parties cannot fit at `minCell`.
    public static func grouped(_ parties: [Party], in rect: CGRect, gap: CGFloat, headerHeight: CGFloat,
                               minCell: CGSize, maxCell: CGSize) -> Plan {
        let p = parties.count
        guard p > 0, rect.width > 0, rect.height > 0 else { return .empty }
        let rowsPerBand = parties.map(\.members.count).max() ?? 1
        let bandGap = gap * 3
        var best: (cols: Int, size: CGSize, score: CGFloat)?
        for cols in 1...p {
            let bands = (p + cols - 1) / cols
            let w = min(maxCell.width, (rect.width - bandGap * CGFloat(cols - 1)) / CGFloat(cols))
            let fixed = CGFloat(bands) * headerHeight + CGFloat(bands - 1) * bandGap
                + CGFloat(bands * (rowsPerBand - 1)) * gap
            let h = min(maxCell.height, (rect.height - fixed) / CGFloat(bands * rowsPerBand))
            guard w >= minCell.width, h >= minCell.height else { continue }
            let score = min(w / maxCell.width, h / maxCell.height)
            if best == nil || score > best!.score + 0.0001 { best = (cols, CGSize(width: w, height: h), score) }
        }
        guard let b = best else {
            return flat(order: parties.flatMap(\.members), in: rect, gap: gap, minCell: minCell, maxCell: maxCell)
        }
        var plan = Plan()
        plan.cellSize = b.size
        let bandHeight = headerHeight + CGFloat(rowsPerBand) * b.size.height + CGFloat(rowsPerBand - 1) * gap
        for (k, party) in parties.enumerated() {
            let col = k % b.cols, band = k / b.cols
            let x = rect.minX + CGFloat(col) * (b.size.width + bandGap)
            let top = rect.minY + CGFloat(band) * (bandHeight + bandGap)
            plan.headers.append(Header(name: party.name, count: party.members.count,
                                       rect: CGRect(x: x, y: top, width: b.size.width, height: headerHeight)))
            for (i, m) in party.members.enumerated() {
                let y = top + headerHeight + CGFloat(i) * (b.size.height + gap)
                plan.cells.append(Cell(member: m, rect: CGRect(x: x, y: y, width: b.size.width, height: b.size.height)))
            }
        }
        return plan
    }

    private static func slot(_ k: Int, cols: Int, size: CGSize, gap: CGFloat, in rect: CGRect) -> CGRect {
        CGRect(x: rect.minX + CGFloat(k % cols) * (size.width + gap),
               y: rect.minY + CGFloat(k / cols) * (size.height + gap),
               width: size.width, height: size.height)
    }

    // MARK: - Frame anatomy

    public enum Density: Int, Comparable, Sendable {
        case micro, normal, rich
        public static func < (a: Density, b: Density) -> Bool { a.rawValue < b.rawValue }
    }

    /// Where each part of a unit frame goes, in the frame's own coordinates.
    public struct FrameMetrics: Equatable, Sendable {
        public let density: Density
        /// The health bar fills the frame body; text sits on top of it like classic raid frames.
        public let health: CGRect
        public let resource: CGRect?
        public let name: CGRect
        public let badge: CGRect
        public let detail: CGRect?
        public let debuffSize: CGFloat
        /// Debuff squares are laid right-to-left from this point (bottom-right of the body).
        public let debuffAnchor: CGPoint
        /// One-point "cast bar" track along the bottom of the health bar.
        public let cast: CGRect
        public let fontSize: CGFloat
        public let maxNameChars: Int
        public let maxDetailChars: Int

        public func debuffRect(_ i: Int) -> CGRect {
            CGRect(x: debuffAnchor.x - CGFloat(i + 1) * debuffSize - CGFloat(i) * 2,
                   y: debuffAnchor.y - debuffSize, width: debuffSize, height: debuffSize)
        }

        /// How many debuff squares fit without colliding with the name.
        public var maxDebuffs: Int {
            guard density != .micro else { return 0 }
            return detail == nil ? 1 : 3
        }
    }

    /// Average advance of a monospaced glyph as a fraction of point size.
    public static let monoAdvance: CGFloat = 0.6
    public static let badgeChars = 5

    public static func metrics(for size: CGSize) -> FrameMetrics {
        let w = max(0, size.width), h = max(0, size.height)
        let density: Density = (h >= 42 && w >= 120) ? .rich : (h >= 26 && w >= 70 ? .normal : .micro)
        let fontSize: CGFloat = density == .rich ? 10 : (h >= 22 ? 9 : 8)
        let resourceH: CGFloat = density == .micro ? (h >= 18 ? 2 : 0) : 3
        let inset: CGFloat = 1
        let body = CGRect(x: inset, y: inset, width: max(0, w - inset * 2),
                          height: max(0, h - inset * 2 - (resourceH > 0 ? resourceH + 1 : 0)))
        let resource = resourceH > 0
            ? CGRect(x: inset, y: body.maxY + 1, width: body.width, height: resourceH) : nil
        let pad: CGFloat = density == .micro ? 3 : 5
        let line = fontSize * 1.3
        let charW = fontSize * monoAdvance
        let badgeW = density == .micro ? 0 : min(CGFloat(badgeChars) * charW, body.width / 3)
        let textTop = density == .rich ? body.minY + pad - 1 : body.midY - line / 2
        let name = CGRect(x: body.minX + pad, y: textTop,
                          width: max(0, body.width - pad * 2 - (badgeW > 0 ? badgeW + 4 : 0)), height: line)
        let badge = CGRect(x: body.maxX - pad - badgeW, y: textTop, width: badgeW, height: line)
        let debuffSize: CGFloat = density == .rich ? 12 : 10
        let detail: CGRect? = density == .rich
            ? CGRect(x: body.minX + pad, y: body.maxY - pad - line + 1,
                     width: max(0, body.width - pad * 2 - (debuffSize * 3 + 4 + 4)), height: line)
            : nil
        return FrameMetrics(
            density: density, health: body, resource: resource, name: name, badge: badge, detail: detail,
            debuffSize: debuffSize,
            debuffAnchor: CGPoint(x: body.maxX - pad + 2, y: density == .rich ? body.maxY - pad + 1 : badge.minY),
            cast: CGRect(x: body.minX, y: body.maxY - 1, width: body.width, height: 1),
            fontSize: fontSize,
            maxNameChars: max(0, Int(name.width / charW)),
            maxDetailChars: max(0, Int((detail?.width ?? 0) / charW)))
    }

    // MARK: - Text

    /// Truncates to `maxChars` glyphs with a trailing ellipsis.
    public static func truncate(_ s: String, maxChars: Int) -> String {
        guard maxChars > 0 else { return "" }
        guard s.count > maxChars else { return s }
        if maxChars == 1 { return "…" }
        return String(s.prefix(maxChars - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }

    public static func ageLabel(_ seconds: TimeInterval) -> String {
        let s = max(0, seconds)
        if s < 10 { return "now" }
        if s < 60 { return "\(Int(s))s" }
        if s < 3600 { return "\(Int(s / 60))m" }
        if s < 86_400 { return "\(Int(s / 3600))h" }
        return "\(Int(s / 86_400))d"
    }

    public static func tokenLabel(_ tokens: Int) -> String {
        let t = Double(max(0, tokens))
        if t < 1000 { return "\(Int(t))" }
        if t < 1_000_000 { return trimmed(t / 1000) + "k" }
        return trimmed(t / 1_000_000) + "M"
    }

    private static func trimmed(_ v: Double) -> String {
        v >= 100 ? "\(Int(v))" : String(format: "%.1f", (v * 10).rounded(.down) / 10)
    }

    /// The short right-hand label on a frame.
    public static func badge(_ u: Unit, now: Date) -> String {
        switch u.status {
        case .waiting: return "AGGRO"
        case .error: return "DOWN"
        case .done: return "CLEAR"
        case .working:
            if let h = health(u) { return "\(Int((h * 100).rounded()))%" }
            return u.lastActivity.map { ageLabel(now.timeIntervalSince($0)) } ?? "CAST"
        case .idle:
            if isOutOfRange(u, now: now) { return "OOR" }
            return u.lastActivity.map { ageLabel(now.timeIntervalSince($0)) } ?? "IDLE"
        }
    }

    /// Second-line detail on rich frames: progress, tokens and time in the fight.
    public static func detail(_ u: Unit, now: Date) -> String {
        var parts: [String] = []
        if let h = health(u) { parts.append("\(Int((h * 100).rounded()))%") } else { parts.append("—") }
        if let t = u.tokens { parts.append(tokenLabel(t) + " tok") }
        if let s = u.startedAt { parts.append(ageLabel(now.timeIntervalSince(s))) }
        return parts.joined(separator: " · ")
    }

    public struct Summary: Equatable, Sendable {
        public var total = 0, aggro = 0, down = 0, casting = 0, clear = 0
    }

    public static func summary(_ units: [Unit]) -> Summary {
        var s = Summary()
        s.total = units.count
        for u in units {
            switch u.status {
            case .waiting: s.aggro += 1
            case .error: s.down += 1
            case .working: s.casting += 1
            case .done: s.clear += 1
            case .idle: break
            }
        }
        return s
    }

    // MARK: - Motion

    /// Aggro border opacity: a slow breath between 0.45 and 1. Steady at 1 with reduced motion.
    public static func aggroPulse(_ t: TimeInterval, reduceMotion: Bool) -> Double {
        guard !reduceMotion else { return 1 }
        return 0.725 + 0.275 * cos(t * 2 * .pi / 1.8)
    }

    /// 0..<1 sweep of the cast tick for a working unit, phase-shifted per id so frames don't march in step.
    public static func castPhase(_ t: TimeInterval, id: String, period: TimeInterval = 2.6) -> Double {
        let offset = Double(stableHash(id) % 1000) / 1000
        let v = (t / period + offset).truncatingRemainder(dividingBy: 1)
        return v < 0 ? v + 1 : v
    }

    /// FNV-1a; stable across launches, unlike `Hasher`.
    public static func stableHash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 {
            h ^= UInt64(b)
            h = h &* 0x0000_0100_0000_01b3
        }
        return h
    }
}
