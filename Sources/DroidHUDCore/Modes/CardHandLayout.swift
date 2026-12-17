import Foundation

/// Pure geometry and stats for the Card Hand view: droids are cards in a card battler. Working and
/// failing droids are on the board, droids that need you or sit idle are in your hand (the ones that
/// need you raised and playable), and finished droids go to the graveyard.
public enum CardHandLayout {
    public enum Zone: Equatable, Sendable { case board, hand, graveyard }

    public static func zone(_ s: ModeStatus) -> Zone {
        switch s {
        case .working, .error: return .board
        case .waiting, .idle: return .hand
        case .done: return .graveyard
        }
    }

    public struct Stats: Equatable, Sendable {
        /// Tokens spent, 1...9 (one per 50k, rounded up); nil when usage is unknown.
        public let cost: Int?
        /// Progress, 0...9. Live sessions report no progress, so it falls back to age on a doubling
        /// scale (1 under two minutes, then one more each time the age doubles, 9 from about 4 hours), which keeps long-running droids apart instead of all reading 9.
        public let attack: Int
        /// Freshness, 0...9, also on a doubling scale: 9 within a minute of activity, one less each time
        /// the quiet time in minutes doubles, at least 1; 0 on error.
        public let health: Int
    }

    public static func stats(status: ModeStatus, progress: Double?, tokens: Int?, startedAt: Date? = nil,
                             lastActivity: Date?, now: Date) -> Stats {
        let cost = tokens.map { min(9, max(1, Int((Double($0) / 50_000).rounded(.up)))) }
        let attack: Int
        if status == .done {
            attack = 9
        } else if let progress {
            attack = Int((min(max(progress, 0), 1) * 9).rounded())
        } else if let startedAt {
            attack = min(9, 1 + doublings(minutes: now.timeIntervalSince(startedAt) / 120))
        } else {
            attack = 0
        }
        let health: Int
        if status == .error {
            health = 0
        } else if let last = lastActivity {
            health = max(1, 9 - doublings(minutes: now.timeIntervalSince(last) / 60))
        } else {
            health = 5
        }
        return Stats(cost: cost, attack: attack, health: health)
    }

    /// 0 under a minute, then floor(log2(minutes)) + 1: 1 at 1 min, 2 at 2, 3 at 4, 4 at 8, ... 8 at 128.
    static func doublings(minutes: Double) -> Int {
        minutes < 1 ? 0 : Int(log2(minutes).rounded(.down)) + 1
    }

    public struct Card: Equatable, Sendable {
        /// Index into the droid list.
        public let index: Int
        public let rect: CGRect
        /// Raised out of the hand: the droid needs you.
        public let raised: Bool
    }

    public struct Layout: Equatable, Sendable {
        public let board: [Card]
        /// Back to front: later cards overlap earlier ones.
        public let hand: [Card]
        public let boardArea: CGRect
        public let handArea: CGRect
        public let grave: CGRect
        public let graveCount: Int
    }

    /// Card width over height.
    public static let aspect: CGFloat = 0.72

    /// Board order: errors first, then working, each in list order.
    public static func boardOrder(_ statuses: [ModeStatus]) -> [Int] {
        statuses.indices.filter { statuses[$0] == .error } + statuses.indices.filter { statuses[$0] == .working }
    }

    /// Hand order, back to front: idle first, so the cards that need you end up on top at the right.
    public static func handOrder(_ statuses: [ModeStatus]) -> [Int] {
        statuses.indices.filter { statuses[$0] == .idle } + statuses.indices.filter { statuses[$0] == .waiting }
    }

    /// The largest cards up to `maxWidth` that fit `count` in a centred grid inside `area`.
    public static func grid(count: Int, in area: CGRect, maxWidth: CGFloat, gap: CGFloat = 6) -> [CGRect] {
        guard count > 0, area.width > 0, area.height > 0 else { return [] }
        var w = max(maxWidth, 4)
        var cols = 1, rows = 1
        while true {
            let h = w / aspect
            cols = max(1, min(count, Int((area.width + gap) / (w + gap))))
            rows = (count + cols - 1) / cols
            let fitsW = CGFloat(cols) * (w + gap) - gap <= area.width + 0.001
            if (fitsW && CGFloat(rows) * (h + gap) - gap <= area.height + 0.001) || w <= 4 { break }
            w -= 0.5
        }
        let h = w / aspect
        let totalW = CGFloat(cols) * (w + gap) - gap, totalH = CGFloat(rows) * (h + gap) - gap
        let x0 = area.minX + max((area.width - totalW) / 2, 0)
        let y0 = area.minY + max((area.height - totalH) / 2, 0)
        return (0..<count).map { k in
            CGRect(x: x0 + CGFloat(k % cols) * (w + gap), y: y0 + CGFloat(k / cols) * (h + gap), width: w, height: h)
        }
    }

    /// A hand of `raised.count` overlapping cards along the bottom of `area`, centred. Raised cards sit
    /// `raise` higher. Cards shrink only when they would overlap by more than about 80%.
    public static func fan(raised: [Bool], in area: CGRect, maxWidth: CGFloat, raise: CGFloat, gap: CGFloat = 6) -> [CGRect] {
        let n = raised.count
        guard n > 0, area.width > 0, area.height > raise else { return [] }
        var w = min(maxWidth, (area.height - raise) * aspect)
        w = min(w, area.width)
        var spacing: CGFloat = n > 1 ? min(w + gap, (area.width - w) / CGFloat(n - 1)) : 0
        if n > 1 && spacing < w * 0.2 {
            w = area.width / (1 + 0.2 * CGFloat(n - 1))
            spacing = w * 0.2
        }
        let h = w / aspect
        let total = w + spacing * CGFloat(n - 1)
        let x0 = area.minX + (area.width - total) / 2
        return raised.enumerated().map { k, up in
            CGRect(x: x0 + CGFloat(k) * spacing, y: area.maxY - h - (up ? raise : 0), width: w, height: h)
        }
    }

    /// Board above, hand along the bottom with the graveyard pile at its right. `handShare` is the share
    /// of the height the hand row gets. In a strip, everything sits in one row: hand, board, graveyard.
    public static func layout(statuses: [ModeStatus], in size: CGSize, strip: Bool = false, handShare: CGFloat = 0.38,
                              maxCard: CGFloat = 72) -> Layout {
        let board = boardOrder(statuses), hand = handOrder(statuses)
        let graveCount = statuses.filter { $0 == .done }.count
        let raised = hand.map { statuses[$0] == .waiting }
        let gap: CGFloat = 8
        if strip {
            let h = size.height
            let cw = min(h * aspect, maxCard)
            let grave = CGRect(x: size.width - cw, y: 0, width: cw, height: cw / aspect)
            let room = max(size.width - cw - gap * 2, 0)
            let share = hand.isEmpty ? 0 : board.isEmpty ? 1 : min(max(CGFloat(hand.count) / CGFloat(hand.count + board.count), 0.25), 0.75)
            let handArea = CGRect(x: 0, y: 0, width: room * share - (share > 0 && share < 1 ? gap / 2 : 0), height: h)
            let boardArea = CGRect(x: handArea.maxX + (share > 0 ? gap : 0), y: 0,
                                   width: room - handArea.width - (share > 0 ? gap : 0), height: h)
            let handRects = fan(raised: raised.map { _ in false }, in: handArea, maxWidth: cw, raise: 0)
            let boardRects = fan(raised: board.map { _ in false }, in: boardArea, maxWidth: cw, raise: 0)
            return Layout(board: zip(board, boardRects).map { Card(index: $0, rect: $1, raised: false) },
                          hand: zip(hand, handRects).enumerated().map { k, p in Card(index: p.0, rect: p.1, raised: raised[k]) },
                          boardArea: boardArea, handArea: handArea, grave: grave, graveCount: graveCount)
        }
        let handH = max(size.height * handShare, 24)
        let raise = handH * 0.22
        let boardArea = CGRect(x: 0, y: 0, width: size.width, height: max(size.height - handH - gap, 0))
        let graveW = min((handH - raise) * aspect * 0.9, maxCard)
        let grave = CGRect(x: size.width - graveW, y: size.height - graveW / aspect, width: graveW, height: graveW / aspect)
        let handArea = CGRect(x: 0, y: size.height - handH, width: max(size.width - graveW - gap * 1.5, 0), height: handH)
        let boardRects = grid(count: board.count, in: boardArea, maxWidth: maxCard)
        let handRects = fan(raised: raised, in: handArea, maxWidth: maxCard, raise: raise)
        return Layout(board: zip(board, boardRects).map { Card(index: $0, rect: $1, raised: false) },
                      hand: zip(hand, handRects).enumerated().map { k, p in Card(index: p.0, rect: p.1, raised: raised[k]) },
                      boardArea: boardArea, handArea: handArea, grave: grave, graveCount: graveCount)
    }
}
