import Foundation

/// Pure geometry for the Invaders view: a formation of droids in rows per workstream, stepping side
/// to side above a cannon line. Droids that need you leave the formation and descend toward the cannon,
/// further the longer they have waited.
public enum InvadersLayout {
    public struct Group: Equatable, Sendable {
        public let name: String
        public let members: [Int]
        /// Finished droids folded into a "+N" marker after the members.
        public let collapsed: Int
        public init(name: String, members: [Int], collapsed: Int = 0) {
            self.name = name; self.members = members; self.collapsed = collapsed
        }
        /// Slots the group takes in the formation: members, plus one for the "+N" marker.
        public var slotCount: Int { members.count + (collapsed > 0 ? 1 : 0) }
    }

    public struct Slot: Equatable, Sendable {
        /// Index into the droid list.
        public let index: Int
        /// Formation line, top first.
        public let line: Int
        public let group: Int
        /// Centre at step 0.
        public let center: CGPoint
    }

    public struct Layout: Equatable, Sendable {
        /// Invader width; height is 7/9 of it.
        public let cell: CGFloat
        public let pitchX: CGFloat
        public let pitchY: CGFloat
        public let slots: [Slot]
        /// Each group's first line centre y, for row labels.
        public let groupY: [CGFloat]
        /// Where each group's "+N" marker goes, keyed by group index.
        public let more: [Int: CGPoint]
        /// How far one step moves the formation.
        public let stepSize: CGFloat
        /// Bottom of the field, where the cannon zone starts.
        public let formationBottom: CGFloat
        /// The band droids that need you descend through: from just under the formation to just above the cannon.
        public let descent: ClosedRange<CGFloat>
        public var lineCount: Int { (slots.map(\.line).max() ?? -1) + 1 }
    }

    public static let unassigned = "unassigned"
    /// The formation walks `steps` steps right, then back.
    public static let steps = 4
    /// Seconds per step. Mirrors `DS.Motion.workingArcPeriod` (UI-only): the design language
    /// allows no loop faster than the working arc.
    public static let stepPeriod = 2.8
    /// Finished droids shown per row before the rest fold into "+N".
    public static let shownDone = 3
    /// A droid that has waited this long sits right above the cannon.
    public static let fullDescentWait: TimeInterval = 15 * 60

    /// Groups in order of first appearance; droids without a workstream share one group. Past `maxGroups`
    /// the rest merge into the last group.
    public static func groups(workstreams: [String?], maxGroups: Int) -> [Group] {
        var order: [String] = []
        var members: [String: [Int]] = [:]
        for (i, w) in workstreams.enumerated() {
            let key = (w?.isEmpty == false ? w! : unassigned)
            if members[key] == nil { order.append(key) }
            members[key, default: []].append(i)
        }
        var out = order.map { Group(name: $0, members: members[$0]!) }
        let cap = max(maxGroups, 1)
        if out.count > cap {
            let rest = out[(cap - 1)...].flatMap(\.members).sorted()
            out = Array(out[..<(cap - 1)]) + [Group(name: "other", members: rest)]
        }
        return out
    }

    /// Orders each group for the formation: unfinished droids first, then the `shownDone` most recently
    /// active finished ones; older finished droids fold into the group's `collapsed` count.
    public static func formation(_ groups: [Group], done: (Int) -> Bool, lastActivity: (Int) -> Date?) -> [Group] {
        groups.map { g in
            let active = g.members.filter { !done($0) }
            let finished = g.members.filter(done).sorted {
                (lastActivity($0) ?? .distantPast) > (lastActivity($1) ?? .distantPast)
            }
            let shown = Array(finished.prefix(shownDone))
            return Group(name: g.name, members: active + shown, collapsed: finished.count - shown.count)
        }
    }

    /// Lays groups out in `size`, leaving `gutter` on the left for labels and `bottom` for the cannon zone.
    /// The formation takes at most `share` of the height so droids that need you have room to descend.
    /// The cell is the largest up to `maxCell` (and no smaller than 3) that fits every line.
    public static func layout(groups: [Group], in size: CGSize, gutter: CGFloat = 0, bottom: CGFloat = 0,
                              maxCell: CGFloat = 20, share: CGFloat = 1, centered: Bool = false) -> Layout {
        let width = max(size.width - gutter, 1)
        let height = max(size.height - bottom, 1)
        let budget = height * min(max(share, 0.1), 1)
        let nonEmpty = max(groups.filter { $0.slotCount > 0 }.count, 1)
        func plan(_ c: CGFloat) -> (cols: Int, lines: Int) {
            // One pitch of slack on the right is the stepping range.
            let n = max(Int(width / (c * 1.5)) - 1, 1)
            let lines = groups.reduce(0) { $0 + ($1.slotCount + n - 1) / n }
            return (n, lines)
        }
        var cell = max(maxCell, 3)
        while cell > 3 {
            let p = plan(cell)
            if CGFloat(p.lines) * cell * 2 + groupGap(cell) * CGFloat(nonEmpty - 1) <= budget { break }
            cell -= 0.5
        }
        cell = max(cell, 3)
        let cols = plan(cell).cols
        let pitchX = cell * 1.5, pitchY = cell * 2
        let longest = groups.map { min($0.slotCount, cols) }.max() ?? 0
        let used = CGFloat(longest) * pitchX + pitchX
        let x0 = gutter + max((width - used) / 2, 0)
        let totalLines = groups.reduce(0) { $0 + ($1.slotCount + cols - 1) / cols }
        let total = CGFloat(totalLines) * pitchY + groupGap(cell) * CGFloat(nonEmpty - 1)
        let y0 = centered ? max((height - total) / 2, 0) : 0
        var slots: [Slot] = []
        var groupY: [CGFloat] = []
        var more: [Int: CGPoint] = [:]
        var line = 0
        var gaps: CGFloat = 0
        func point(_ k: Int, _ top: CGFloat) -> CGPoint {
            CGPoint(x: x0 + CGFloat(k % cols) * pitchX + pitchX / 2, y: top + CGFloat(line + k / cols) * pitchY + cell / 2)
        }
        for (g, group) in groups.enumerated() {
            if g > 0 && groups[g - 1].slotCount > 0 { gaps += groupGap(cell) }
            let top = y0 + gaps
            groupY.append(top + CGFloat(line) * pitchY + cell / 2)
            for (k, i) in group.members.enumerated() {
                slots.append(Slot(index: i, line: line + k / cols, group: g, center: point(k, top)))
            }
            if group.collapsed > 0 { more[g] = point(group.members.count, top) }
            line += (group.slotCount + cols - 1) / cols
        }
        let formationEnd = y0 + total
        let lower = min(formationEnd, height)
        let upper = max(height - cell * 0.6, lower)
        return Layout(cell: cell, pitchX: pitchX, pitchY: pitchY, slots: slots, groupY: groupY, more: more,
                      stepSize: pitchX / CGFloat(steps), formationBottom: height, descent: lower...upper)
    }

    /// Centre y for each droid that needs you, keyed by droid index. With room below the formation, a droid
    /// descends from just under it toward the cannon in proportion to how long it has waited; otherwise it
    /// drops one cell into the gap under its row. Droids in the same column never overlap.
    public static func descents(_ layout: Layout, waiting: [(index: Int, wait: TimeInterval)]) -> [Int: CGFloat] {
        let c = layout.cell
        let slots = Dictionary(layout.slots.map { ($0.index, $0) }, uniquingKeysWith: { a, _ in a })
        let band = layout.descent
        let roomy = band.upperBound - band.lowerBound >= c * 2
        var y: [Int: CGFloat] = [:]
        for w in waiting {
            guard let s = slots[w.index] else { continue }
            if roomy {
                let f = CGFloat(min(max(w.wait, 0) / fullDescentWait, 1))
                let top = band.lowerBound + c * 0.6, bottom = band.upperBound - c * 0.4
                y[w.index] = top + (bottom - top) * f
            } else {
                y[w.index] = s.center.y + c
            }
        }
        guard roomy else { return y }
        // Same column: keep the lowest where it is and stack the others above it.
        let byColumn = Dictionary(grouping: y.keys, by: { Int((slots[$0]!.center.x / c).rounded()) })
        for (_, ids) in byColumn where ids.count > 1 {
            let sorted = ids.sorted { y[$0]! > y[$1]! || (y[$0]! == y[$1]! && $0 < $1) }
            var limit = y[sorted[0]]!
            for id in sorted.dropFirst() {
                limit = min(y[id]!, limit - c * 1.4)
                y[id] = max(limit, band.lowerBound + c * 0.4)
                limit = y[id]!
            }
        }
        return y
    }

    /// Extra space between workstreams so their rows read apart even without labels.
    static func groupGap(_ cell: CGFloat) -> CGFloat { cell * 0.75 }

    /// The step the formation is on at `time`: 0, 1, ... `steps`, ... 1, 0, repeating.
    public static func step(at time: Double) -> Int {
        let n = Int((max(time, 0) / stepPeriod).rounded(.down)) % (2 * steps)
        return n <= steps ? n : 2 * steps - n
    }

    /// Score for the header: 100 a finished droid.
    public static func score(done: Int) -> Int { done * 100 }
}
