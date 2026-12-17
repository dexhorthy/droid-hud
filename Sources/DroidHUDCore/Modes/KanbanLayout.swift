import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure layout maths for the Kanban HUD view: which lane each droid sits in,
/// how big each lane is, and how much detail each card can afford.
///
/// Lanes taper detail top-down: the first droids in a lane get full cards,
/// the next get one-line rows, and the tail compresses into status chips, so
/// a crowded lane still shows every droid before anything is hidden.
public enum KanbanStatus: String, CaseIterable, Sendable {
    case idle, working, waiting, error, done

    /// Left-to-right flow of the board.
    public static let flow: [KanbanStatus] = [.idle, .working, .waiting, .error, .done]

    /// Which lanes get detail first when space is short.
    public static let attention: [KanbanStatus] = [.waiting, .error, .working, .idle, .done]

    public var label: String {
        switch self {
        case .idle: return "Idle"
        case .working: return "Working"
        case .waiting: return "Needs you"
        case .error: return "Error"
        case .done: return "Done"
        }
    }

    public var shortLabel: String {
        switch self {
        case .idle: return "Idle"
        case .working: return "Run"
        case .waiting: return "You"
        case .error: return "Err"
        case .done: return "Done"
        }
    }
}

public struct KanbanItem: Equatable, Sendable {
    public let id: String
    public let status: KanbanStatus
    public let startedAt: Date?
    public let lastActivity: Date?
    public let progress: Double?

    public init(id: String, status: KanbanStatus, startedAt: Date? = nil,
                lastActivity: Date? = nil, progress: Double? = nil) {
        self.id = id
        self.status = status
        self.startedAt = startedAt
        self.lastActivity = lastActivity
        self.progress = progress
    }
}

public enum KanbanArrangement: String, Sendable {
    /// Lanes side by side, cards stacked downwards (compact, regular, large).
    case columns
    /// Lanes stacked vertically, cards stacked downwards (column size class).
    case stack
    /// Lanes side by side, cards flowing in rows (strip size class).
    case strip
}

public enum KanbanDensity: Int, Comparable, Sendable, CaseIterable {
    case chip = 0, pill, row, card
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public enum KanbanHeaderStyle: Sendable { case full, short, glyph }

public struct KanbanCardSlot: Equatable, Sendable {
    public let id: String
    public let rect: CGRect
    public let density: KanbanDensity
}

public struct KanbanLane: Equatable, Sendable {
    public let status: KanbanStatus
    public let frame: CGRect
    public let header: CGRect
    public let body: CGRect
    public let headerStyle: KanbanHeaderStyle
    public let collapsed: Bool
    public let count: Int
    public let cards: [KanbanCardSlot]
    /// Droids that did not fit, in lane order.
    public let hidden: [String]
    public let overflowRect: CGRect?
}

public struct KanbanBoard: Equatable, Sendable {
    public let arrangement: KanbanArrangement
    public let bounds: CGRect
    public let lanes: [KanbanLane]

    public func lane(_ s: KanbanStatus) -> KanbanLane? { lanes.first { $0.status == s } }
    public var slots: [KanbanCardSlot] { lanes.flatMap(\.cards) }
}

public struct KanbanMetrics: Sendable {
    public var laneGap: CGFloat = 6
    public var lanePadding: CGFloat = 4
    public var headerHeight: CGFloat = 22
    public var stripHeaderHeight: CGFloat = 14
    public var collapsedWidth: CGFloat = 26
    public var cardHeight: CGFloat = 52
    public var cardMinWidth: CGFloat = 96
    public var rowHeight: CGFloat = 24
    public var rowMinWidth: CGFloat = 60
    public var pillWidth: CGFloat = 128
    public var pillHeight: CGFloat = 20
    public var chip: CGFloat = 12
    public var gap: CGFloat = 4
    public var fullHeaderWidth: CGFloat = 92
    public var shortHeaderWidth: CGFloat = 44
    public var stripLaneMinWidth: CGFloat = 64

    public init() {}

    func height(_ d: KanbanDensity) -> CGFloat {
        switch d {
        case .card: return cardHeight
        case .row: return rowHeight
        case .pill: return pillHeight
        case .chip: return chip
        }
    }
}

public enum KanbanLayout {

    // MARK: Ordering

    /// Lane order. Needs-you droids that have waited longest come first; working
    /// droids are FIFO by start (oldest work in progress on top); the rest show
    /// the most recently active first. Ties break on id so the board is stable.
    public static func sorted(_ items: [KanbanItem], in status: KanbanStatus) -> [KanbanItem] {
        let lane = items.filter { $0.status == status }
        func key(_ i: KanbanItem) -> Date? {
            status == .working ? (i.startedAt ?? i.lastActivity) : (i.lastActivity ?? i.startedAt)
        }
        let ascending = status == .waiting || status == .working
        return lane.sorted { a, b in
            switch (key(a), key(b)) {
            case let (x?, y?) where x != y: return ascending ? x < y : x > y
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a.id < b.id
            }
        }
    }

    // MARK: Age

    /// Time the droid has spent in its current lane.
    public static func timeInLane(_ item: KanbanItem, now: Date) -> TimeInterval? {
        let since = item.status == .working ? (item.startedAt ?? item.lastActivity)
                                            : (item.lastActivity ?? item.startedAt)
        guard let since else { return nil }
        return max(0, now.timeIntervalSince(since))
    }

    /// Kanban "aging" dots, 0...4: under 5m, 30m, 2h, 8h, and older.
    public static func agingLevel(_ age: TimeInterval?) -> Int {
        guard let age else { return 0 }
        let steps: [TimeInterval] = [5 * 60, 30 * 60, 2 * 3600, 8 * 3600]
        return steps.firstIndex { age < $0 } ?? 4
    }

    /// Compact age label: "now", "42s", "12m", "3h", "5d".
    public static func ageLabel(_ age: TimeInterval?) -> String {
        guard let age else { return "—" }
        switch age {
        case ..<10: return "now"
        case ..<60: return "\(Int(age))s"
        case ..<3600: return "\(Int(age / 60))m"
        case ..<86_400: return "\(Int(age / 3600))h"
        default: return "\(Int(age / 86_400))d"
        }
    }

    public static func headerStyle(forWidth w: CGFloat, metrics m: KanbanMetrics = KanbanMetrics()) -> KanbanHeaderStyle {
        if w >= m.fullHeaderWidth { return .full }
        if w >= m.shortHeaderWidth { return .short }
        return .glyph
    }

    // MARK: Board

    public static func board(_ items: [KanbanItem], in bounds: CGRect,
                             arrangement: KanbanArrangement,
                             metrics m: KanbanMetrics = KanbanMetrics()) -> KanbanBoard {
        let lanesItems = KanbanStatus.flow.map { sorted(items, in: $0) }
        let lanes: [KanbanLane]
        switch arrangement {
        case .columns: lanes = columns(lanesItems, bounds, m)
        case .stack: lanes = stack(lanesItems, bounds, m)
        case .strip: lanes = strip(lanesItems, bounds, m)
        }
        return KanbanBoard(arrangement: arrangement, bounds: bounds, lanes: lanes)
    }

    // MARK: Columns

    static func columns(_ lanes: [[KanbanItem]], _ b: CGRect, _ m: KanbanMetrics) -> [KanbanLane] {
        let n = lanes.count
        let anyFilled = lanes.contains { !$0.isEmpty }
        let collapsed = lanes.map { anyFilled && $0.isEmpty }
        let gaps = m.laneGap * CGFloat(n - 1)
        let collapsedTotal = CGFloat(collapsed.filter { $0 }.count) * m.collapsedWidth
        let open = CGFloat(collapsed.filter { !$0 }.count)
        let openWidth = max(0, (b.width - gaps - collapsedTotal) / max(open, 1))
        var x = b.minX
        return lanes.enumerated().map { i, items in
            let w = collapsed[i] ? m.collapsedWidth : openWidth
            let frame = CGRect(x: x, y: b.minY, width: w, height: b.height)
            x += w + m.laneGap
            let header = CGRect(x: frame.minX, y: frame.minY, width: w, height: min(m.headerHeight, frame.height))
            let body = CGRect(x: frame.minX + m.lanePadding, y: header.maxY,
                              width: max(0, w - 2 * m.lanePadding),
                              height: max(0, frame.maxY - header.maxY - m.lanePadding))
            let style: KanbanHeaderStyle = collapsed[i] ? .glyph : headerStyle(forWidth: w, metrics: m)
            return fillVertical(KanbanStatus.flow[i], items, frame: frame, header: header, body: body,
                                style: style, collapsed: collapsed[i], m)
        }
    }

    // MARK: Stack (tall, narrow)

    static func stack(_ lanes: [[KanbanItem]], _ b: CGRect, _ m: KanbanMetrics) -> [KanbanLane] {
        let n = lanes.count
        let avail = max(0, b.height - m.laneGap * CGFloat(n - 1))
        let bodyW = max(0, b.width - 2 * m.lanePadding)
        let minimums = lanes.map { items -> CGFloat in
            m.headerHeight + (items.isEmpty ? 0 : chipGridHeight(items.count, width: bodyW, m) + m.lanePadding)
        }
        let desires = lanes.enumerated().map { i, items -> CGFloat in
            items.isEmpty ? minimums[i]
                : max(minimums[i], m.headerHeight + listHeight(items.count, .card, m) + m.lanePadding)
        }
        let heights = priorityFill(available: avail, minimums: minimums, desires: desires,
                                   order: KanbanStatus.attention.compactMap { KanbanStatus.flow.firstIndex(of: $0) },
                                   weights: lanes.map { CGFloat($0.count) })
        var y = b.minY
        return lanes.enumerated().map { i, items in
            let frame = CGRect(x: b.minX, y: y, width: b.width, height: heights[i])
            y += heights[i] + m.laneGap
            let header = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: min(m.headerHeight, frame.height))
            let body = CGRect(x: frame.minX + m.lanePadding, y: header.maxY, width: bodyW,
                              height: max(0, frame.maxY - header.maxY - m.lanePadding))
            return fillVertical(KanbanStatus.flow[i], items, frame: frame, header: header, body: body,
                                style: headerStyle(forWidth: b.width, metrics: m), collapsed: false, m)
        }
    }

    // MARK: Strip (wide, short)

    static func strip(_ lanes: [[KanbanItem]], _ b: CGRect, _ m: KanbanMetrics) -> [KanbanLane] {
        let n = lanes.count
        let avail = max(0, b.width - m.laneGap * CGFloat(n - 1))
        let bodyH = max(0, b.height - m.stripHeaderHeight)
        let pillRows = max(1, gridCount(bodyH, m.pillHeight, m.gap))
        let chipRows = max(1, gridCount(bodyH, m.chip, m.gap))
        func runWidth(_ count: Int, rows: Int, cell: CGFloat) -> CGFloat {
            let cols = Int((Double(count) / Double(rows)).rounded(.up))
            return cols == 0 ? 0 : CGFloat(cols) * (cell + m.gap) - m.gap
        }
        let minimums = lanes.map { items in
            max(m.stripLaneMinWidth, runWidth(items.count, rows: chipRows, cell: m.chip) + 2 * m.lanePadding)
        }
        let desires = lanes.enumerated().map { i, items in
            max(minimums[i], runWidth(items.count, rows: pillRows, cell: m.pillWidth) + 2 * m.lanePadding)
        }
        let widths = waterFill(available: avail, minimums: minimums, desires: desires,
                               weights: lanes.map { CGFloat($0.count) })
        var x = b.minX
        return lanes.enumerated().map { i, items in
            let w = widths[i]
            let frame = CGRect(x: x, y: b.minY, width: w, height: b.height)
            x += w + m.laneGap
            let header = CGRect(x: frame.minX, y: frame.minY, width: w, height: min(m.stripHeaderHeight, b.height))
            let body = CGRect(x: frame.minX + m.lanePadding, y: header.maxY,
                              width: max(0, w - 2 * m.lanePadding), height: bodyH)
            let style = headerStyle(forWidth: w, metrics: m)
            for density in [KanbanDensity.pill, .chip] {
                let cell = density == .pill ? min(m.pillWidth, body.width) : m.chip
                let rects = grid(items.count, in: body, cell: CGSize(width: cell, height: m.height(density)), gap: m.gap)
                if rects.count >= items.count, density == .chip || body.width >= m.pillWidth * 0.75 {
                    return KanbanLane(status: KanbanStatus.flow[i], frame: frame, header: header, body: body,
                                      headerStyle: style, collapsed: false, count: items.count,
                                      cards: zip(items, rects).map { KanbanCardSlot(id: $0.id, rect: $1, density: density) },
                                      hidden: [], overflowRect: nil)
                }
            }
            return overflowing(KanbanStatus.flow[i], items, frame: frame, header: header, body: body, style: style, m)
        }
    }

    // MARK: Filling a lane

    /// A tapered plan: `counts[d]` droids at density `d`, richest first.
    struct Plan: Equatable { var card = 0, row = 0, chip = 0 }

    /// Fills a vertical lane body with the richest tapered plan that shows every droid.
    static func fillVertical(_ status: KanbanStatus, _ items: [KanbanItem], frame: CGRect, header: CGRect,
                             body: CGRect, style: KanbanHeaderStyle, collapsed: Bool,
                             _ m: KanbanMetrics) -> KanbanLane {
        guard !items.isEmpty else {
            return KanbanLane(status: status, frame: frame, header: header, body: body, headerStyle: style,
                              collapsed: collapsed, count: 0, cards: [], hidden: [], overflowRect: nil)
        }
        guard let plan = plan(items.count, body: body.size, m) else {
            return overflowing(status, items, frame: frame, header: header, body: body, style: style, m)
        }
        var slots: [KanbanCardSlot] = []
        var y = body.minY
        var idx = 0
        for (density, k) in [(KanbanDensity.card, plan.card), (.row, plan.row)] where k > 0 {
            for _ in 0..<k {
                let h = m.height(density)
                slots.append(KanbanCardSlot(id: items[idx].id,
                                            rect: CGRect(x: body.minX, y: y, width: body.width, height: h),
                                            density: density))
                y += h + m.gap
                idx += 1
            }
        }
        if plan.chip > 0 {
            let area = CGRect(x: body.minX, y: y, width: body.width, height: max(0, body.maxY - y))
            let rects = grid(plan.chip, in: area, cell: CGSize(width: m.chip, height: m.chip), gap: m.gap)
            for r in rects {
                slots.append(KanbanCardSlot(id: items[idx].id, rect: r, density: .chip))
                idx += 1
            }
        }
        return KanbanLane(status: status, frame: frame, header: header, body: body, headerStyle: style,
                          collapsed: collapsed, count: items.count, cards: slots, hidden: [], overflowRect: nil)
    }

    /// Most detailed plan that fits `n` droids in `body`, or nil when even chips can't.
    static func plan(_ n: Int, body: CGSize, _ m: KanbanMetrics) -> Plan? {
        let canCard = body.width >= m.cardMinWidth
        let canRow = body.width >= m.rowMinWidth
        let maxCards = canCard ? min(n, gridCount(body.height, m.cardHeight, m.gap)) : 0
        for c in stride(from: maxCards, through: 0, by: -1) {
            let afterCards = remaining(body.height, used: c, height: m.cardHeight, m)
            let left = n - c
            if left == 0 { return Plan(card: c) }
            let maxRows = canRow ? min(left, gridCount(afterCards, m.rowHeight, m.gap)) : 0
            for r in stride(from: maxRows, through: 0, by: -1) {
                let rest = left - r
                if rest == 0 { return Plan(card: c, row: r) }
                let afterRows = remaining(afterCards, used: r, height: m.rowHeight, m)
                if chipCapacity(width: body.width, height: afterRows, m) >= rest {
                    return Plan(card: c, row: r, chip: rest)
                }
            }
        }
        return nil
    }

    static func overflowing(_ status: KanbanStatus, _ items: [KanbanItem], frame: CGRect, header: CGRect,
                            body: CGRect, style: KanbanHeaderStyle, _ m: KanbanMetrics) -> KanbanLane {
        let rects = grid(items.count, in: body, cell: CGSize(width: m.chip, height: m.chip), gap: m.gap)
        // The last free cell becomes the "+N" marker.
        let shown = max(0, rects.count - 1)
        let slots = zip(items.prefix(shown), rects).map { KanbanCardSlot(id: $0.id, rect: $1, density: .chip) }
        let marker: CGRect? = rects.last.map { last in
            CGRect(x: last.minX, y: last.minY, width: max(last.width, body.maxX - last.minX), height: last.height)
        }
        return KanbanLane(status: status, frame: frame, header: header, body: body, headerStyle: style,
                          collapsed: false, count: items.count, cards: Array(slots),
                          hidden: items.dropFirst(shown).map(\.id), overflowRect: marker)
    }

    // MARK: Helpers

    static func gridCount(_ length: CGFloat, _ cell: CGFloat, _ gap: CGFloat) -> Int {
        guard length >= cell, cell > 0 else { return 0 }
        return Int(((length + gap) / (cell + gap)).rounded(.down))
    }

    static func remaining(_ length: CGFloat, used k: Int, height: CGFloat, _ m: KanbanMetrics) -> CGFloat {
        max(0, length - CGFloat(k) * (height + m.gap))
    }

    static func chipCapacity(width: CGFloat, height: CGFloat, _ m: KanbanMetrics) -> Int {
        gridCount(width, m.chip, m.gap) * gridCount(height, m.chip, m.gap)
    }

    static func listHeight(_ n: Int, _ d: KanbanDensity, _ m: KanbanMetrics) -> CGFloat {
        n == 0 ? 0 : CGFloat(n) * (m.height(d) + m.gap) - m.gap
    }

    static func chipGridHeight(_ n: Int, width: CGFloat, _ m: KanbanMetrics) -> CGFloat {
        let perRow = max(1, gridCount(width, m.chip, m.gap))
        return listHeight(Int((Double(n) / Double(perRow)).rounded(.up)), .chip, m)
    }

    /// Row-major grid of at most `n` cells inside `rect`.
    static func grid(_ n: Int, in rect: CGRect, cell: CGSize, gap: CGFloat) -> [CGRect] {
        let cols = gridCount(rect.width, cell.width, gap)
        let rows = gridCount(rect.height, cell.height, gap)
        let count = min(n, cols * rows)
        return (0..<count).map { i in
            CGRect(x: rect.minX + CGFloat(i % cols) * (cell.width + gap),
                   y: rect.minY + CGFloat(i / cols) * (cell.height + gap),
                   width: cell.width, height: cell.height)
        }
    }

    /// Like `waterFill`, but spare space goes to lanes one at a time in `order` (most important first),
    /// each up to its desire, so a crowded low-priority lane can't starve an urgent one.
    public static func priorityFill(available: CGFloat, minimums: [CGFloat], desires: [CGFloat],
                                    order: [Int], weights: [CGFloat]) -> [CGFloat] {
        let minSum = minimums.reduce(0, +)
        if minSum >= available { return waterFill(available: available, minimums: minimums, desires: desires, weights: weights) }
        var out = minimums
        var spare = available - minSum
        for i in order where i < out.count {
            let grow = min(spare, max(0, desires[i] - out[i]))
            out[i] += grow
            spare -= grow
        }
        if spare > 0 {
            let wSum = weights.reduce(0, +)
            for i in out.indices { out[i] += spare * (wSum > 0 ? weights[i] / wSum : 1 / CGFloat(out.count)) }
        }
        return out
    }

    /// Splits `available` between lanes: everyone gets their minimum, then lanes
    /// grow towards their desire, then any slack goes by weight.
    public static func waterFill(available: CGFloat, minimums: [CGFloat], desires: [CGFloat],
                                 weights: [CGFloat]) -> [CGFloat] {
        let minSum = minimums.reduce(0, +)
        guard minSum > 0 || !minimums.isEmpty else { return [] }
        if minSum >= available {
            let scale = minSum > 0 ? available / minSum : 0
            return minimums.map { $0 * scale }
        }
        let want = zip(desires, minimums).map { max(0, $0 - $1) }
        let wantSum = want.reduce(0, +)
        let spare = available - minSum
        if wantSum >= spare {
            return zip(minimums, want).map { $0 + $1 * spare / wantSum }
        }
        let slack = spare - wantSum
        let wSum = weights.reduce(0, +)
        return minimums.indices.map { i in
            let share = wSum > 0 ? weights[i] / wSum : 1 / CGFloat(minimums.count)
            return desires[i].clamped(min: minimums[i]) + slack * share
        }
    }
}

private extension CGFloat {
    func clamped(min lo: CGFloat) -> CGFloat { Swift.max(self, lo) }
}
