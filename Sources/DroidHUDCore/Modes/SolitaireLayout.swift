import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// Pure geometry for the Solitaire HUD view. Droids are playing cards: tableau piles
// hold live droids by status, finished droids build up the four foundations.

public enum SolitaireStatus: String, CaseIterable, Sendable {
    case working, waiting, idle, error, done
}

/// Tableau piles, left to right. The pile that needs the user comes first.
public enum SolitairePile: Int, CaseIterable, Sendable {
    case waiting, working, error, idle

    public init?(_ status: SolitaireStatus) {
        switch status {
        case .waiting: self = .waiting
        case .working: self = .working
        case .error: self = .error
        case .idle: self = .idle
        case .done: return nil
        }
    }

    public var label: String {
        switch self {
        case .waiting: return "Waiting"
        case .working: return "Working"
        case .error: return "Error"
        case .idle: return "Idle"
        }
    }

    public var shortLabel: String {
        switch self {
        case .waiting: return "Wait"
        case .working: return "Work"
        case .error: return "Err"
        case .idle: return "Idle"
        }
    }
}

/// Suits stand for workstreams: a stable hash, so a workstream keeps its suit across refreshes.
public enum SolitaireSuit: Int, CaseIterable, Sendable {
    case spade, heart, diamond, club

    public static func of(workstream: String?) -> SolitaireSuit {
        var hash: UInt32 = 2_166_136_261
        for byte in (workstream ?? "").lowercased().utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 16_777_619
        }
        return SolitaireSuit(rawValue: Int(hash % 4)) ?? .spade
    }
}

/// Tableau ranks encode a droid's age (A is under a minute, K is over eight hours).
/// Foundation ranks count finished droids in that suit, like building A up to K.
public enum SolitaireRank {
    public static let ageThresholds: [TimeInterval] = [
        60, 120, 300, 600, 900, 1200, 1800, 2700, 3600, 7200, 14_400, 28_800,
    ]

    public static func forAge(_ age: TimeInterval?) -> Int {
        guard let age, age > 0 else { return 1 }
        return 1 + ageThresholds.filter { age >= $0 }.count
    }

    public static func symbol(_ rank: Int) -> String {
        switch rank {
        case 1: return "A"
        case 11: return "J"
        case 12: return "Q"
        case 13: return "K"
        default: return "\(max(rank, 1))"
        }
    }
}

public enum SolitaireArrangement: String, CaseIterable, Sendable {
    /// Wide and short: piles fan sideways, foundations sit at the right end ("home").
    case strip
    /// Tall and narrow: foundations on top, each pile is a sideways row.
    case column
    /// Klondike: foundations on top, piles cascade downwards.
    case table
}

public enum SolitaireAxis: String, Sendable { case x, y }

public struct SolitaireCardInput: Hashable, Sendable {
    public let id: String
    public let status: SolitaireStatus
    public let workstream: String?
    public let startedAt: Date?
    public let lastActivity: Date?

    public init(id: String, status: SolitaireStatus, workstream: String? = nil,
                startedAt: Date? = nil, lastActivity: Date? = nil) {
        self.id = id
        self.status = status
        self.workstream = workstream
        self.startedAt = startedAt
        self.lastActivity = lastActivity
    }
}

public enum SolitairePlace: Hashable, Sendable {
    case tableau(SolitairePile)
    case foundation(SolitaireSuit)

    public var isFoundation: Bool {
        if case .foundation = self { return true }
        return false
    }
}

public struct SolitaireCard: Equatable, Sendable {
    public let id: String
    public let place: SolitairePlace
    public let suit: SolitaireSuit
    public let rank: Int
    public let frame: CGRect
    public let faceUp: Bool
    /// False for cards folded into an overflow stub or buried deep in a foundation.
    public let visible: Bool
    /// Paint order within the card's pile; higher is on top.
    public let z: Int
    public let isTop: Bool
    /// How much of the card shows along its pile's fan axis before the next card covers it.
    public let exposed: CGFloat
}

public struct SolitaireSlot: Equatable, Sendable {
    /// Where the bottom card of the pile sits (the empty-slot outline).
    public let frame: CGRect
    /// The full area the pile may fan across.
    public let area: CGRect
    public let labelFrame: CGRect
    public let axis: SolitaireAxis
    public let count: Int
    /// Cards folded into a "+N" stub at the base of the pile.
    public let hidden: Int
}

public struct SolitaireTable: Equatable, Sendable {
    public let arrangement: SolitaireArrangement
    public let cardSize: CGSize
    public let tableau: [SolitairePile: SolitaireSlot]
    public let foundations: [SolitaireSuit: SolitaireSlot]
    /// Strip of space reserved at the bottom of the table arrangement for a score line, else zero.
    public let footer: CGRect
    public let cards: [SolitaireCard]

    public func card(_ id: String) -> SolitaireCard? { cards.first { $0.id == id } }

    public var finishedCount: Int { cards.filter { $0.place.isFoundation }.count }
}

public struct SolitaireFan: Equatable, Sendable {
    /// Offset of each card from the pile base along the fan axis, bottom card first.
    public let offsets: [CGFloat]
    /// Bottom cards folded into the overflow stub (they share offset 0).
    public let hidden: Int
}

public enum SolitaireLayout {
    /// Card height over width (poker cards are 3.5 x 2.5).
    public static let aspect: CGFloat = 1.4
    /// Idle droids quiet for longer than this are dealt face down.
    public static let faceDownAfter: TimeInterval = 30 * 60

    public static func arrangement(width: CGFloat, height: CGFloat) -> SolitaireArrangement {
        if width >= height * 4 { return .strip }
        if height >= width * 2 { return .column }
        return .table
    }

    public static func isFaceDown(_ input: SolitaireCardInput, now: Date) -> Bool {
        guard input.status == .idle else { return false }
        guard let last = input.lastActivity ?? input.startedAt else { return false }
        return now.timeIntervalSince(last) > faceDownAfter
    }

    /// Bottom-to-top order of a tableau pile: face-down cards at the bottom (oldest first), then
    /// face-up cards with the one that matters most on top. For `waiting` that is the droid that
    /// has waited longest; for every other pile it is the most recently active droid.
    public static func order(_ inputs: [SolitaireCardInput], pile: SolitairePile, now: Date) -> [SolitaireCardInput] {
        func stamp(_ c: SolitaireCardInput) -> Date { c.lastActivity ?? c.startedAt ?? .distantPast }
        let down = inputs.filter { isFaceDown($0, now: now) }
            .sorted { (stamp($0), $0.id) < (stamp($1), $1.id) }
        let up = inputs.filter { !isFaceDown($0, now: now) }
            .sorted {
                pile == .waiting ? (stamp($0), $1.id) > (stamp($1), $0.id) : (stamp($0), $0.id) < (stamp($1), $1.id)
            }
        return down + up
    }

    /// Spreads a pile along `available` points. Face-down cards overlap more tightly. When even
    /// `minStep` per card doesn't fit, the bottom cards fold into a stub two steps long.
    public static func fan(faceUp: [Bool], available: CGFloat, card: CGFloat,
                           upStep: CGFloat, downStep: CGFloat, minStep: CGFloat) -> SolitaireFan {
        let n = faceUp.count
        guard n > 1 else { return SolitaireFan(offsets: Array(repeating: 0, count: n), hidden: 0) }
        let space = max(0, available - card)
        let steps = (0..<(n - 1)).map { faceUp[$0] ? upStep : downStep }
        let desired = steps.reduce(0, +)
        func cumulative(_ s: [CGFloat]) -> [CGFloat] {
            var out: [CGFloat] = [0]
            for step in s { out.append(out[out.count - 1] + step) }
            return out
        }
        if desired <= space { return SolitaireFan(offsets: cumulative(steps), hidden: 0) }
        let k = desired > 0 ? space / desired : 0
        if upStep * k >= minStep { return SolitaireFan(offsets: cumulative(steps.map { $0 * k }), hidden: 0) }
        if space / CGFloat(n - 1) >= minStep {
            let step = space / CGFloat(n - 1)
            return SolitaireFan(offsets: (0..<n).map { CGFloat($0) * step }, hidden: 0)
        }
        let stub = min(minStep * 2, space)
        let room = max(0, space - stub)
        let shown = min(n, max(1, Int((room / max(minStep, 0.5)).rounded(.down)) + 1))
        let hidden = n - shown
        let step = shown > 1 ? min(upStep, room / CGFloat(shown - 1)) : 0
        var offsets = Array(repeating: CGFloat(0), count: hidden)
        for j in 0..<shown { offsets.append(stub + CGFloat(j) * step) }
        return SolitaireFan(offsets: offsets, hidden: hidden)
    }

    private struct PileGeometry {
        let base: CGRect
        let axis: SolitaireAxis
        let available: CGFloat
        let label: CGRect
    }

    public static func layout(_ inputs: [SolitaireCardInput], size: CGSize,
                              arrangement: SolitaireArrangement, now: Date) -> SolitaireTable {
        let geo: (card: CGSize, piles: [SolitairePile: PileGeometry], homes: [SolitaireSuit: PileGeometry], footer: CGRect)
        switch arrangement {
        case .table: geo = tableGeometry(size)
        case .column: geo = columnGeometry(size)
        case .strip: geo = stripGeometry(size)
        }

        var cards: [SolitaireCard] = []
        var tableau: [SolitairePile: SolitaireSlot] = [:]
        for pile in SolitairePile.allCases {
            let g = geo.piles[pile]!
            let members = order(inputs.filter { SolitairePile($0.status) == pile }, pile: pile, now: now)
            let faceUp = members.map { !isFaceDown($0, now: now) }
            let along = g.axis == .y ? g.base.height : g.base.width
            let fan = fan(faceUp: faceUp, available: g.available, card: along,
                          upStep: along * (g.axis == .y ? 0.24 : 0.4),
                          downStep: along * (g.axis == .y ? 0.08 : 0.14),
                          minStep: max(4, g.axis == .y ? min(along * 0.1, 13) : along * 0.16))
            for (j, member) in members.enumerated() {
                let offset = fan.offsets[j]
                let frame = g.axis == .y ? g.base.offsetBy(dx: 0, dy: offset) : g.base.offsetBy(dx: offset, dy: 0)
                let isTop = j == members.count - 1
                let exposed = isTop ? along : max(0, fan.offsets[j + 1] - offset)
                let age = member.startedAt.map { now.timeIntervalSince($0) }
                cards.append(SolitaireCard(
                    id: member.id, place: .tableau(pile), suit: .of(workstream: member.workstream),
                    rank: SolitaireRank.forAge(age), frame: frame, faceUp: faceUp[j],
                    visible: j >= fan.hidden, z: j, isTop: isTop, exposed: exposed))
            }
            let area = g.axis == .y
                ? CGRect(x: g.base.minX, y: g.base.minY, width: g.base.width, height: max(g.base.height, g.available))
                : CGRect(x: g.base.minX, y: g.base.minY, width: max(g.base.width, g.available), height: g.base.height)
            tableau[pile] = SolitaireSlot(frame: g.base, area: area, labelFrame: g.label, axis: g.axis,
                                          count: members.count, hidden: fan.hidden)
        }

        var foundations: [SolitaireSuit: SolitaireSlot] = [:]
        let done = inputs.filter { $0.status == .done }
        for suit in SolitaireSuit.allCases {
            let g = geo.homes[suit]!
            let members = done.filter { SolitaireSuit.of(workstream: $0.workstream) == suit }
                .sorted {
                    ($0.lastActivity ?? $0.startedAt ?? .distantPast, $0.id) < ($1.lastActivity ?? $1.startedAt ?? .distantPast, $1.id)
                }
            for (j, member) in members.enumerated() {
                cards.append(SolitaireCard(
                    id: member.id, place: .foundation(suit), suit: suit, rank: j + 1, frame: g.base,
                    faceUp: true, visible: j >= members.count - 2, z: j, isTop: j == members.count - 1,
                    exposed: j == members.count - 1 ? g.base.height : 0))
            }
            foundations[suit] = SolitaireSlot(frame: g.base, area: g.base, labelFrame: g.label, axis: g.axis,
                                              count: members.count, hidden: 0)
        }

        return SolitaireTable(arrangement: arrangement, cardSize: geo.card, tableau: tableau,
                              foundations: foundations, footer: geo.footer, cards: cards)
    }

    // MARK: - Arrangements

    private static func tableGeometry(_ size: CGSize)
        -> (card: CGSize, piles: [SolitairePile: PileGeometry], homes: [SolitaireSuit: PileGeometry], footer: CGRect) {
        let pad: CGFloat = size.width < 300 ? 8 : 12
        let gap: CGFloat = size.width < 300 ? 6 : 8
        let labelH: CGFloat = 14, rowGap: CGFloat = size.height < 300 ? 8 : 12
        let footerH: CGFloat = size.height >= 300 ? 18 : 0
        let w = max(0, size.width - 2 * pad)
        let h = max(0, size.height - 2 * pad - footerH)
        // The tableau needs room for its top card plus some fan below it.
        let maxCardH = max(0, (h - 2 * labelH - rowGap) / 3.2)
        // Cards fill the width; on wide tables they grow squarer rather than leaving side margins.
        let fill = max(8, (w - 3 * gap) / 4)
        let ch = max(8 * aspect, min(fill * aspect, maxCardH))
        let cw = min(fill, ch * aspect)
        let x0 = pad + max(0, (w - (4 * cw + 3 * gap)) / 2)
        func column(_ i: Int) -> CGFloat { x0 + CGFloat(i) * (cw + gap) }

        var homes: [SolitaireSuit: PileGeometry] = [:]
        for suit in SolitaireSuit.allCases {
            let x = column(suit.rawValue)
            homes[suit] = PileGeometry(base: CGRect(x: x, y: pad + labelH, width: cw, height: ch), axis: .y,
                                       available: ch, label: CGRect(x: x, y: pad, width: cw, height: labelH))
        }
        let labelY = pad + labelH + ch + rowGap
        let baseY = labelY + labelH
        let bottom = pad + h
        var piles: [SolitairePile: PileGeometry] = [:]
        for pile in SolitairePile.allCases {
            let x = column(pile.rawValue)
            piles[pile] = PileGeometry(base: CGRect(x: x, y: baseY, width: cw, height: ch), axis: .y,
                                       available: max(ch, bottom - baseY),
                                       label: CGRect(x: x, y: labelY, width: cw, height: labelH))
        }
        let footer = footerH > 0
            ? CGRect(x: x0, y: size.height - pad - footerH + 4, width: 4 * cw + 3 * gap, height: footerH - 4)
            : .zero
        return (CGSize(width: cw, height: ch), piles, homes, footer)
    }

    private static func columnGeometry(_ size: CGSize)
        -> (card: CGSize, piles: [SolitairePile: PileGeometry], homes: [SolitaireSuit: PileGeometry], footer: CGRect) {
        let pad: CGFloat = 12, gap: CGFloat = 6, labelH: CGFloat = 14, rowGap: CGFloat = 10
        let w = max(0, size.width - 2 * pad)
        let fcw = max(8, min(48, (w - 3 * gap) / 4))
        let fch = fcw * aspect
        let fx0 = pad + max(0, (w - (4 * fcw + 3 * gap)) / 2)
        var homes: [SolitaireSuit: PileGeometry] = [:]
        for suit in SolitaireSuit.allCases {
            let x = fx0 + CGFloat(suit.rawValue) * (fcw + gap)
            homes[suit] = PileGeometry(base: CGRect(x: x, y: pad + labelH, width: fcw, height: fch), axis: .y,
                                       available: fch, label: CGRect(x: x, y: pad, width: fcw, height: labelH))
        }
        let rowsTop = pad + labelH + fch + 14
        let rowH = max(0, (size.height - pad - rowsTop) / 4)
        let ch = max(8, min(104, rowH - labelH - rowGap))
        let cw = ch / aspect
        var piles: [SolitairePile: PileGeometry] = [:]
        for pile in SolitairePile.allCases {
            let y = rowsTop + CGFloat(pile.rawValue) * rowH
            piles[pile] = PileGeometry(base: CGRect(x: pad, y: y + labelH, width: cw, height: ch), axis: .x,
                                       available: max(cw, w), label: CGRect(x: pad, y: y, width: w, height: labelH))
        }
        return (CGSize(width: cw, height: ch), piles, homes, .zero)
    }

    private static func stripGeometry(_ size: CGSize)
        -> (card: CGSize, piles: [SolitairePile: PileGeometry], homes: [SolitaireSuit: PileGeometry], footer: CGRect) {
        let padX: CGFloat = 12, padY: CGFloat = 8, gap: CGFloat = 12, homeGap: CGFloat = 4, textGap: CGFloat = 8
        let ch = max(8, size.height - 2 * padY)
        let cw = ch / aspect
        let homeW = 4 * cw + 3 * homeGap
        let homeX = max(padX, size.width - padX - homeW)
        var homes: [SolitaireSuit: PileGeometry] = [:]
        for suit in SolitaireSuit.allCases {
            let x = homeX + CGFloat(suit.rawValue) * (cw + homeGap)
            homes[suit] = PileGeometry(base: CGRect(x: x, y: padY, width: cw, height: ch), axis: .x,
                                       available: cw, label: .zero)
        }
        // Four regions share what's left of the home row; one extra gap separates them from home.
        let regionW = max(0, (homeX - padX - 4 * gap) / 4)
        var fanW = max(cw, regionW * 0.55)
        var textW = max(0, regionW - fanW - textGap)
        if textW > 180 {
            fanW += textW - 180
            textW = 180
        }
        var piles: [SolitairePile: PileGeometry] = [:]
        for pile in SolitairePile.allCases {
            let x = padX + CGFloat(pile.rawValue) * (regionW + gap)
            piles[pile] = PileGeometry(base: CGRect(x: x, y: padY, width: cw, height: ch), axis: .x,
                                       available: fanW,
                                       label: CGRect(x: x + fanW + textGap, y: padY, width: textW, height: ch))
        }
        return (CGSize(width: cw, height: ch), piles, homes, .zero)
    }
}

/// The finishing flourish: a card that moves from a tableau pile to its foundation travels on a
/// shallow arc with a slight tilt, then the foundation draws one hairline ripple.
public enum SolitaireFlight {
    public static let duration: TimeInterval = 0.42
    public static let rippleDuration: TimeInterval = 0.6

    /// Cards that moved onto a foundation between two layouts, with the frame they left from.
    public static func landings(from old: SolitaireTable, to new: SolitaireTable) -> [String: CGRect] {
        var before: [String: SolitaireCard] = [:]
        for card in old.cards { before[card.id] = card }
        var out: [String: CGRect] = [:]
        for card in new.cards where card.place.isFoundation {
            if let prior = before[card.id], !prior.place.isFoundation { out[card.id] = prior.frame }
        }
        return out
    }

    public static func progress(start: Date, now: Date, duration: TimeInterval = duration) -> Double {
        guard duration > 0 else { return 1 }
        return min(1, max(0, now.timeIntervalSince(start) / duration))
    }

    /// Ease-out cubic.
    public static func ease(_ t: Double) -> Double {
        let c = min(1, max(0, t))
        return 1 - pow(1 - c, 3)
    }

    /// Quadratic Bézier from `from` to `to` whose control point sits `lift` above the higher end.
    public static func point(from: CGPoint, to: CGPoint, t: Double, lift: CGFloat) -> CGPoint {
        let u = CGFloat(min(1, max(0, t)))
        let control = CGPoint(x: (from.x + to.x) / 2, y: min(from.y, to.y) - lift)
        let a = (1 - u) * (1 - u), b = 2 * (1 - u) * u, c = u * u
        return CGPoint(x: a * from.x + b * control.x + c * to.x, y: a * from.y + b * control.y + c * to.y)
    }

    /// Degrees of tilt mid-flight; zero at both ends.
    public static func tilt(_ t: Double, max degrees: Double = 5) -> Double {
        sin(Double.pi * min(1, max(0, t))) * -degrees
    }

    /// Scale and opacity of the landing ripple, or nil once it has finished.
    public static func ripple(landedAt: Date, now: Date) -> (scale: CGFloat, opacity: Double)? {
        let elapsed = now.timeIntervalSince(landedAt)
        guard elapsed >= 0, elapsed < rippleDuration else { return nil }
        let t = ease(elapsed / rippleDuration)
        return (1 + 0.18 * CGFloat(t), 0.4 * (1 - t))
    }
}
