import Foundation

/// Pure geometry for the Invaders view: a formation of droids in rows per workstream, stepping side
/// to side above a cannon line. Droids that need you drop half a row out of formation toward the cannon.
public enum InvadersLayout {
    public struct Group: Equatable, Sendable {
        public let name: String
        public let members: [Int]
        public init(name: String, members: [Int]) { self.name = name; self.members = members }
    }

    public struct Slot: Equatable, Sendable {
        /// Index into the droid list.
        public let index: Int
        /// Formation line, top first.
        public let line: Int
        public let group: Int
        /// Centre at step 0, before the drop.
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
        /// How far one step moves the formation.
        public let stepSize: CGFloat
        /// Bottom of the formation area, where the cannon zone starts.
        public let formationBottom: CGFloat
        public var lineCount: Int { (slots.map(\.line).max() ?? -1) + 1 }
    }

    public static let unassigned = "unassigned"
    /// The formation walks `steps` steps right, then back.
    public static let steps = 4
    /// Seconds per step: half the working arc's period, so the two never drift apart.
    public static let stepPeriod = 1.4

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

    /// Lays groups out in `size`, leaving `gutter` on the left for labels and `bottom` for the cannon zone.
    /// The cell is the largest up to `maxCell` (and no smaller than 3) that fits every line.
    public static func layout(groups: [Group], in size: CGSize, gutter: CGFloat = 0, bottom: CGFloat = 0,
                              maxCell: CGFloat = 20, centered: Bool = false) -> Layout {
        let width = max(size.width - gutter, 1)
        let height = max(size.height - bottom, 1)
        let nonEmpty = max(groups.filter { !$0.members.isEmpty }.count, 1)
        var cell = max(maxCell, 3)
        var cols = 1
        func plan(_ c: CGFloat) -> (cols: Int, lines: Int) {
            // One pitch of slack on the right is the stepping range.
            let n = max(Int(width / (c * 1.5)) - 1, 1)
            let lines = groups.reduce(0) { $0 + max(($1.members.count + n - 1) / n, $1.members.isEmpty ? 0 : 1) }
            return (n, lines)
        }
        while cell > 3 {
            let p = plan(cell)
            if CGFloat(p.lines) * cell * 2 + groupGap(cell) * CGFloat(nonEmpty - 1) <= height { break }
            cell -= 0.5
        }
        cell = max(cell, 3)
        cols = plan(cell).cols
        let pitchX = cell * 1.5, pitchY = cell * 2
        let longest = groups.map { min($0.members.count, cols) }.max() ?? 0
        let used = CGFloat(longest) * pitchX + pitchX
        let x0 = gutter + max((width - used) / 2, 0)
        let totalLines = groups.reduce(0) { $0 + ($1.members.count + cols - 1) / cols }
        let total = CGFloat(totalLines) * pitchY + groupGap(cell) * CGFloat(nonEmpty - 1)
        let y0 = centered ? max((height - total) / 2, 0) : 0
        var slots: [Slot] = []
        var groupY: [CGFloat] = []
        var line = 0
        var gaps: CGFloat = 0
        for (g, group) in groups.enumerated() {
            if g > 0 && !groups[g - 1].members.isEmpty { gaps += groupGap(cell) }
            let top = y0 + gaps
            groupY.append(top + CGFloat(line) * pitchY + cell / 2)
            for (k, i) in group.members.enumerated() {
                let l = line + k / cols, col = k % cols
                slots.append(Slot(index: i, line: l, group: g,
                                  center: CGPoint(x: x0 + CGFloat(col) * pitchX + pitchX / 2,
                                                  y: top + CGFloat(l) * pitchY + cell / 2)))
            }
            if !group.members.isEmpty { line += (group.members.count + cols - 1) / cols }
        }
        return Layout(cell: cell, pitchX: pitchX, pitchY: pitchY, slots: slots, groupY: groupY,
                      stepSize: pitchX / CGFloat(steps), formationBottom: height)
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
