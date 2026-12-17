import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// Pure geometry for the Bracket view: a tournament bracket. Droids advance rounds as they make
// progress, are paired into matches, wait on the referee when they need you, and finished droids
// collect on the winners list at the right.

public enum BracketStatus: String, CaseIterable, Sendable {
    case working, waiting, idle, error, done

    public var urgency: Int {
        switch self {
        case .waiting: return 0
        case .error: return 1
        case .working: return 2
        case .idle: return 3
        case .done: return 4
        }
    }
}

public struct BracketInput: Equatable, Sendable {
    public let id: String
    public let status: BracketStatus
    public let progress: Double?
    public let startedAt: Date?

    public init(id: String, status: BracketStatus, progress: Double? = nil, startedAt: Date? = nil) {
        self.id = id
        self.status = status
        self.progress = progress
        self.startedAt = startedAt
    }
}

public enum BracketArrangement: String, Sendable {
    /// Rounds as columns left to right, winners on the right.
    case bracket
    /// Rounds as sections top to bottom, winners last.
    case ladder
    /// Only the current round, as a list.
    case round
    /// Only the current round, as a row of match chips.
    case strip
}

public struct BracketSegment: Equatable, Sendable {
    public let from: CGPoint
    public let to: CGPoint
}

public struct BracketMatch: Equatable, Sendable {
    public let id: String
    public let round: Int
    /// One or two droid ids; one means a bye.
    public let members: [String]
    public let frame: CGRect
    /// A member needs you: the match is held for the referee.
    public let awaitingRef: Bool
    /// The most urgent member's status.
    public let status: BracketStatus
}

public struct BracketRound: Equatable, Sendable {
    public let index: Int
    public let name: String
    public let shortName: String
    /// Zero when the arrangement shows no header for this round.
    public let header: CGRect
    public let droids: Int
    public let matchCount: Int
    public let awaitingRef: Int
    /// Matches that didn't fit, summarised in `more`.
    public let hidden: Int
    public let more: CGRect
}

public struct BracketBoard: Equatable, Sendable {
    public let arrangement: BracketArrangement
    public let rounds: [BracketRound]
    public let matches: [BracketMatch]
    public let segments: [BracketSegment]
    /// Finished droids, most recent first.
    public let winners: [String]
    public let winnersHeader: CGRect
    public let winnerRows: [CGRect]
    public let winnersHidden: Int
    public let winnersMore: CGRect
    /// The round the collapsed arrangements show.
    public let current: Int
    /// A one-line summary row (round and strip arrangements), else zero.
    public let summary: CGRect
    /// Narrow brackets list winners in a footer line instead of a column.
    public let winnersInFooter: Bool
    /// Round headers use short names ("QF") because columns are narrow.
    public let shortHeaders: Bool

    public func match(containing id: String) -> BracketMatch? { matches.first { $0.members.contains(id) } }
}

public enum BracketLayout {
    public static let roundNames = ["Round 1", "Quarters", "Semis", "Final"]
    public static let shortNames = ["R1", "QF", "SF", "F"]
    public static var roundCount: Int { roundNames.count }
    /// Share of the field without a progress figure seeded into each round by age, youngest
    /// first: a bracket halves each round, so 8/15 play round 1, 4/15 the quarters, and so on.
    public static let rankCuts: [Double] = [8.0 / 15, 12.0 / 15, 14.0 / 15]
    public static let matchHeight: CGFloat = 30

    public static func arrangement(_ size: CGSize) -> BracketArrangement {
        let w = max(size.width, 1), h = max(size.height, 1)
        if h <= 140 || w / h >= 4 { return .strip }
        if w / h <= 0.5 || (w <= 280 && h >= 420) { return .ladder }
        if w < 340 || h < 340 { return .round }
        return .bracket
    }

    /// The round a droid's progress puts it in, or nil once it is done (a winner). Without a
    /// progress figure this is round 1; `layout` seeds those droids by age rank instead.
    public static func round(_ c: BracketInput, now: Date) -> Int? {
        if c.status == .done { return nil }
        let p = max(0, min(1, c.progress ?? 0))
        return min(roundCount - 1, Int(p * Double(roundCount)))
    }

    /// The round for the droid at `rank` (0 is the youngest) among `count` droids seeded by age.
    /// Real sessions run for hours with no progress figure, so an absolute age scale would put
    /// them all in the final; ranking them keeps the bracket's shape.
    public static func roundByRank(_ rank: Int, of count: Int) -> Int {
        let f = (Double(rank) + 0.5) / Double(max(count, 1))
        return rankCuts.firstIndex { f < $0 } ?? roundCount - 1
    }

    /// Droids without progress that are still playing, youngest first (idle ones stay in round 1).
    static func seeded(_ inputs: [BracketInput]) -> [String: Int] {
        let field = inputs.filter { $0.progress == nil && $0.status != .done && $0.status != .idle }
            .sorted { ($0.startedAt ?? .distantFuture, $0.id) > ($1.startedAt ?? .distantFuture, $1.id) }
        var out: [String: Int] = [:]
        for (i, c) in field.enumerated() { out[c.id] = roundByRank(i, of: field.count) }
        return out
    }

    /// Pairs a round's droids into matches, most urgent first, so droids that need you meet early in the column.
    public static func pairs(_ inputs: [BracketInput]) -> [[BracketInput]] {
        let sorted = inputs.sorted { ($0.status.urgency, $0.id) < ($1.status.urgency, $1.id) }
        return stride(from: 0, to: sorted.count, by: 2).map { Array(sorted[$0..<min($0 + 2, sorted.count)]) }
    }

    /// The round with a match awaiting the referee (earliest first); else the round with the most
    /// droids still playing; else the final.
    public static func current(_ byRound: [[BracketInput]]) -> Int {
        if let r = byRound.firstIndex(where: { $0.contains { $0.status == .waiting } }) { return r }
        let live = byRound.map { $0.filter { $0.status != .idle }.count }
        if let best = live.max(), best > 0 { return live.firstIndex(of: best)! }
        let all = byRound.map(\.count)
        if let best = all.max(), best > 0 { return all.firstIndex(of: best)! }
        return 0
    }

    public static func layout(_ inputs: [BracketInput], size: CGSize,
                              arrangement: BracketArrangement, now: Date) -> BracketBoard {
        var byRound = Array(repeating: [BracketInput](), count: roundCount)
        var done: [BracketInput] = []
        let seeds = seeded(inputs)
        for c in inputs {
            if let r = round(c, now: now) { byRound[seeds[c.id] ?? r].append(c) } else { done.append(c) }
        }
        let winners = done.sorted { ($0.startedAt ?? .distantPast, $0.id) > ($1.startedAt ?? .distantPast, $1.id) }.map(\.id)
        let paired = byRound.map(pairs)
        let ctx = Context(size: size, paired: paired, byRound: byRound, winners: winners, current: current(byRound))
        switch arrangement {
        case .bracket: return bracket(ctx)
        case .ladder: return ladder(ctx)
        case .round: return roundList(ctx)
        case .strip: return strip(ctx)
        }
    }

    // MARK: - Arrangements

    struct Context {
        let size: CGSize
        let paired: [[[BracketInput]]]
        let byRound: [[BracketInput]]
        let winners: [String]
        let current: Int
    }

    static func makeMatch(_ pair: [BracketInput], round: Int, index: Int, frame: CGRect) -> BracketMatch {
        let status = pair.min { $0.status.urgency < $1.status.urgency }?.status ?? .idle
        return BracketMatch(id: "r\(round)-m\(index)", round: round, members: pair.map(\.id), frame: frame,
                            awaitingRef: pair.contains { $0.status == .waiting }, status: status)
    }

    static func makeRound(_ ctx: Context, _ r: Int, header: CGRect, hidden: Int, more: CGRect) -> BracketRound {
        BracketRound(index: r, name: roundNames[r], shortName: shortNames[r], header: header,
                     droids: ctx.byRound[r].count, matchCount: ctx.paired[r].count,
                     awaitingRef: ctx.paired[r].filter { $0.contains { $0.status == .waiting } }.count,
                     hidden: hidden, more: more)
    }

    /// Splits `count` items over `available` points of `item` each: how many show and whether a
    /// "+N" row takes the last slot.
    static func fit(_ count: Int, available: CGFloat, item: CGFloat, gap: CGFloat) -> (shown: Int, hidden: Int) {
        let slots = max(0, Int((available + gap) / (item + gap)))
        if count <= slots { return (count, 0) }
        let shown = max(0, slots - 1)
        return (shown, count - shown)
    }

    private static func bracket(_ ctx: Context) -> BracketBoard {
        let size = ctx.size
        let pad: CGFloat = 12, colGap: CGFloat = size.width < 600 ? 10 : 16, headerH: CGFloat = 16, gap: CGFloat = 6
        // Below 600pt a winners column would starve the rounds of width; winners move to a footer.
        let footer = size.width < 600
        let footerH: CGFloat = footer ? 22 : 0
        let cols = CGFloat(roundCount + (footer ? 0 : 1))
        let colW = max(20, (size.width - 2 * pad - colGap * (cols - 1)) / cols)
        let top = pad + headerH + 6
        let availH = max(0, size.height - pad - footerH - top)
        let mh = matchHeight
        var rounds: [BracketRound] = []
        var matches: [BracketMatch] = []
        var segments: [BracketSegment] = []
        for r in 0..<roundCount {
            let x = pad + CGFloat(r) * (colW + colGap)
            let all = ctx.paired[r]
            let (shown, hidden) = fit(all.count, available: availH, item: mh, gap: gap)
            let slots = shown + (hidden > 0 ? 1 : 0)
            let slot = slots > 0 ? availH / CGFloat(slots) : 0
            var frames: [CGRect] = []
            for i in 0..<shown {
                let f = CGRect(x: x, y: top + (CGFloat(i) + 0.5) * slot - mh / 2, width: colW, height: mh)
                frames.append(f)
                matches.append(makeMatch(all[i], round: r, index: i, frame: f))
            }
            let more = hidden > 0
                ? CGRect(x: x, y: top + (CGFloat(shown) + 0.5) * slot - 8, width: colW, height: 16) : .zero
            rounds.append(makeRound(ctx, r, header: CGRect(x: x, y: pad, width: colW, height: headerH),
                                    hidden: hidden, more: more))
            // Bracket lines: each pair of matches joins at the gutter and feeds the next column.
            let gutter = x + colW + colGap / 2
            var i = 0
            while i < frames.count && !(footer && r == roundCount - 1) {
                let a = frames[i]
                segments.append(BracketSegment(from: CGPoint(x: a.maxX, y: a.midY), to: CGPoint(x: gutter, y: a.midY)))
                if i + 1 < frames.count {
                    let b = frames[i + 1]
                    segments.append(BracketSegment(from: CGPoint(x: b.maxX, y: b.midY), to: CGPoint(x: gutter, y: b.midY)))
                    segments.append(BracketSegment(from: CGPoint(x: gutter, y: a.midY), to: CGPoint(x: gutter, y: b.midY)))
                    let mid = (a.midY + b.midY) / 2
                    segments.append(BracketSegment(from: CGPoint(x: gutter, y: mid), to: CGPoint(x: gutter + colGap / 2, y: mid)))
                } else {
                    segments.append(BracketSegment(from: CGPoint(x: gutter, y: a.midY), to: CGPoint(x: gutter + colGap / 2, y: a.midY)))
                }
                i += 2
            }
        }
        let wx = pad + CGFloat(roundCount) * (colW + colGap)
        let rowH: CGFloat = 18
        let (wShown, wHidden) = footer ? (0, ctx.winners.count) : fit(ctx.winners.count, available: availH, item: rowH, gap: 2)
        let rows = (0..<wShown).map { CGRect(x: wx, y: top + CGFloat($0) * (rowH + 2), width: colW, height: rowH) }
        let wMore = !footer && wHidden > 0 ? CGRect(x: wx, y: top + CGFloat(wShown) * (rowH + 2), width: colW, height: rowH) : .zero
        let wHeader = footer
            ? CGRect(x: pad, y: size.height - pad - 16, width: size.width - 2 * pad, height: 16)
            : CGRect(x: wx, y: pad, width: colW, height: headerH)
        return BracketBoard(arrangement: .bracket, rounds: rounds, matches: matches, segments: segments,
                            winners: ctx.winners, winnersHeader: wHeader,
                            winnerRows: rows, winnersHidden: wHidden, winnersMore: wMore, current: ctx.current,
                            summary: .zero, winnersInFooter: footer, shortHeaders: footer)
    }

    private static func ladder(_ ctx: Context) -> BracketBoard {
        let size = ctx.size
        let pad: CGFloat = 12, headerH: CGFloat = 16, sectionGap: CGFloat = 10, gap: CGFloat = 4, rowH: CGFloat = 16
        let w = max(0, size.width - 2 * pad)
        let mh = matchHeight
        let winnerSlots = min(ctx.winners.count, 4)
        let fixed = 2 * pad + CGFloat(roundCount + 1) * (headerH + sectionGap) + CGFloat(winnerSlots) * (rowH + 2)
        var budget = max(0, Int((size.height - fixed) / (mh + gap)))
        // Deal rows one at a time to rounds that still have matches, so every busy round shows something.
        var rows = Array(repeating: 0, count: roundCount)
        var progress = true
        while budget > 0 && progress {
            progress = false
            for r in 0..<roundCount where budget > 0 && rows[r] < ctx.paired[r].count {
                rows[r] += 1
                budget -= 1
                progress = true
            }
        }
        var y = pad
        var rounds: [BracketRound] = []
        var matches: [BracketMatch] = []
        for r in 0..<roundCount {
            let header = CGRect(x: pad, y: y, width: w, height: headerH)
            y += headerH + 2
            let all = ctx.paired[r]
            let hidden = max(0, all.count - rows[r])
            let shown = hidden > 0 ? max(0, rows[r] - 1) : rows[r]
            let realHidden = all.count - shown
            for i in 0..<shown {
                let f = CGRect(x: pad, y: y, width: w, height: mh)
                matches.append(makeMatch(all[i], round: r, index: i, frame: f))
                y += mh + gap
            }
            var more = CGRect.zero
            if realHidden > 0 && rows[r] > 0 {
                more = CGRect(x: pad, y: y, width: w, height: mh)
                y += mh + gap
            }
            rounds.append(makeRound(ctx, r, header: header, hidden: realHidden, more: more))
            y += sectionGap - gap
        }
        let wHeader = CGRect(x: pad, y: y, width: w, height: headerH)
        y += headerH + 2
        let avail = max(0, size.height - pad - y)
        let (wShown, wHidden) = fit(ctx.winners.count, available: avail, item: rowH, gap: 2)
        let wRows = (0..<wShown).map { CGRect(x: pad, y: y + CGFloat($0) * (rowH + 2), width: w, height: rowH) }
        let wMore = wHidden > 0 ? CGRect(x: pad, y: y + CGFloat(wShown) * (rowH + 2), width: w, height: rowH) : .zero
        return BracketBoard(arrangement: .ladder, rounds: rounds, matches: matches, segments: [],
                            winners: ctx.winners, winnersHeader: wHeader, winnerRows: wRows, winnersHidden: wHidden,
                            winnersMore: wMore, current: ctx.current, summary: .zero, winnersInFooter: false, shortHeaders: false)
    }

    private static func collapsedRounds(_ ctx: Context, hiddenInCurrent: Int, more: CGRect) -> [BracketRound] {
        (0..<roundCount).map { r in
            makeRound(ctx, r, header: .zero, hidden: r == ctx.current ? hiddenInCurrent : 0,
                      more: r == ctx.current ? more : .zero)
        }
    }

    private static func roundList(_ ctx: Context) -> BracketBoard {
        let size = ctx.size
        let pad: CGFloat = 8, headerH: CGFloat = 16, footerH: CGFloat = 14, gap: CGFloat = 4
        let w = max(0, size.width - 2 * pad)
        let mh = matchHeight
        let top = pad + headerH + 4
        let avail = max(0, size.height - pad - footerH - 4 - top)
        let all = ctx.paired[ctx.current]
        let (shown, hidden) = fit(all.count, available: avail, item: mh, gap: gap)
        let matches = (0..<shown).map {
            makeMatch(all[$0], round: ctx.current, index: $0,
                      frame: CGRect(x: pad, y: top + CGFloat($0) * (mh + gap), width: w, height: mh))
        }
        let more = hidden > 0 ? CGRect(x: pad, y: top + CGFloat(shown) * (mh + gap), width: w, height: mh) : .zero
        return BracketBoard(arrangement: .round, rounds: collapsedRounds(ctx, hiddenInCurrent: hidden, more: more),
                            matches: matches, segments: [], winners: ctx.winners,
                            winnersHeader: CGRect(x: pad, y: size.height - pad - footerH, width: w, height: footerH),
                            winnerRows: [], winnersHidden: ctx.winners.count, winnersMore: .zero,
                            current: ctx.current, summary: CGRect(x: pad, y: pad, width: w, height: headerH), winnersInFooter: false, shortHeaders: true)
    }

    private static func strip(_ ctx: Context) -> BracketBoard {
        let size = ctx.size
        let padX: CGFloat = 12, padY: CGFloat = 6, gap: CGFloat = 8
        let labelW: CGFloat = 128, winnersW: CGFloat = 96, chipW: CGFloat = 150
        let h = max(0, size.height - 2 * padY)
        let x0 = padX + labelW + gap
        let avail = max(0, size.width - padX - winnersW - gap - x0)
        let all = ctx.paired[ctx.current]
        let (shown, hidden) = fit(all.count, available: avail, item: chipW, gap: gap)
        let mh = min(h, 44)
        let y = padY + (h - mh) / 2
        let matches = (0..<shown).map {
            makeMatch(all[$0], round: ctx.current, index: $0,
                      frame: CGRect(x: x0 + CGFloat($0) * (chipW + gap), y: y, width: chipW, height: mh))
        }
        let more = hidden > 0 ? CGRect(x: x0 + CGFloat(shown) * (chipW + gap), y: y, width: 48, height: mh) : .zero
        return BracketBoard(arrangement: .strip, rounds: collapsedRounds(ctx, hiddenInCurrent: hidden, more: more),
                            matches: matches, segments: [], winners: ctx.winners,
                            winnersHeader: CGRect(x: size.width - padX - winnersW, y: padY, width: winnersW, height: h),
                            winnerRows: [], winnersHidden: ctx.winners.count, winnersMore: .zero,
                            current: ctx.current, summary: CGRect(x: padX, y: padY, width: labelW, height: h), winnersInFooter: false, shortHeaders: false)
    }
}
