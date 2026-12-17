import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// One droid as the RTS map sees it.
public struct RTSUnit: Equatable {
    public let id: String
    public let group: String?
    public let status: ModeStatus
    public let title: String
    public let progress: Double?

    public init(id: String, group: String?, status: ModeStatus, title: String = "", progress: Double? = nil) {
        self.id = id; self.group = group; self.status = status
        self.title = title; self.progress = progress
    }

    public init(_ d: ModeDroid) {
        self.init(id: d.id, group: d.workstream, status: d.status, title: d.title, progress: d.progress)
    }

    public var isBug: Bool { RTSSkirmish.isBug(title: title) }
    public var role: RTSRole { RTSSkirmish.role(status: status, testing: RTSSkirmish.isTesting(title: title)) }
}

/// Roles in the skirmish: working droids mine, droids running tests fight, and tasks and bugs are the enemy.
public enum RTSRole: String, CaseIterable, Sendable {
    case miner, fighter, needsYou, idle, routed, done

    public var label: String {
        switch self {
        case .miner: return "Mining"
        case .fighter: return "Fighting"
        case .needsYou: return "Needs you"
        case .idle: return "Idle"
        case .routed: return "Losing"
        case .done: return "Done"
        }
    }
}

public enum RTSEnemyKind: String, Sendable { case bug, task }

public enum RTSEnemyState: String, Sendable {
    /// A fighter is on it; its HP drops as the tests run.
    case engaged
    /// Its droid hit an error: the enemy is winning.
    case winning
    /// A known bug nobody is fighting yet.
    case lurking
}

public struct RTSEnemy: Equatable {
    public let id: String
    /// The droid whose task this enemy is.
    public let unitId: String
    public let group: Int
    public let kind: RTSEnemyKind
    public let state: RTSEnemyState
    public let point: CGPoint
    /// 0...1. Zero once a fighter has beaten it this cycle.
    public let hp: Double
    /// While a fighter is shooting it: 0...1 through the current shot, for the tracer and hit flash.
    public var shot: Double? = nil
    /// Just beaten: 0...1 through the "✓" pop. A beaten enemy is otherwise not drawn until the next wave.
    public var pop: Double? = nil

    public var alive: Bool { hp > 0 }
}

/// A workstream's enemy camp in the open ground of its cell, sized by how many enemies it holds.
public struct RTSCamp: Equatable {
    public let group: Int
    public let center: CGPoint
    public let radius: CGFloat
    public let bugs: Int
    public let tasks: Int
    /// Some enemy here is beating its droid.
    public let winning: Bool
    /// Enemies that didn't fit.
    public let overflow: Int
}
/// Reads a droid's role and its enemy from its status and title.
public enum RTSSkirmish {
    /// One fight cycle: an engaged enemy's HP falls over this long, then the next wave starts.
    public static let fightPeriod: TimeInterval = 14
    /// A fighter fires once per this many seconds.
    public static let shotPeriod: TimeInterval = 0.9

    static let testTitle = try! NSRegularExpression(pattern: #"\b(test|tests|testing|qa|e2e)\b"#, options: [.caseInsensitive])
    static let bugTitle = try! NSRegularExpression(
        pattern: #"\b(fix|fixes|bug|bugs|flaky|crash|crashes|regression|leak|broken|failing|sentry|hotfix|errors?)\b"#,
        options: [.caseInsensitive])

    static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    /// True when the droid's title is about tests or QA. The API reports no current tool call, so the title is all there is.
    public static func isTesting(title: String) -> Bool { matches(testTitle, title) }

    public static func isBug(title: String) -> Bool { matches(bugTitle, title) }

    public static func role(status: ModeStatus, testing: Bool) -> RTSRole {
        switch status {
        case .working: return testing ? .fighter : .miner
        case .waiting: return .needsYou
        case .idle: return .idle
        case .error: return .routed
        case .done: return .done
        }
    }

    /// The enemy a droid's task puts on the map, if any: a fighter's target, a failing droid's task, or an open bug.
    public static func enemy(role: RTSRole, bug: Bool) -> (kind: RTSEnemyKind, state: RTSEnemyState)? {
        let kind: RTSEnemyKind = bug ? .bug : .task
        switch role {
        case .fighter: return (kind, .engaged)
        case .routed: return (kind, .winning)
        case .done: return nil
        case .miner, .needsYou, .idle: return bug ? (.bug, .lurking) : nil
        }
    }

    /// Where a fighter is in its sortie (0...1): walk out, fight, the enemy falls, walk back.
    public static func sortie(_ id: String, time: TimeInterval?) -> Double? {
        time.map { ($0 / fightPeriod + offset(id)).truncatingRemainder(dividingBy: 1) }
    }

    public static let walkOut = 0.16
    public static let fightEnd = 0.8
    public static let popLength = 0.1

    /// Enemy HP: an engaged enemy starts each wave at what the droid has left to do and falls to zero during the fight.
    public static func hp(_ state: RTSEnemyState, progress: Double?, id: String, time: TimeInterval?) -> Double {
        switch state {
        case .winning, .lurking: return 1
        case .engaged:
            let start = 1 - min(max(progress ?? 0.35, 0), 0.85)
            guard let p = sortie(id, time: time) else { return start }
            if p < walkOut { return start }
            if p >= fightEnd { return 0 }
            return max(0.03, start * (1 - (p - walkOut) / (fightEnd - walkOut)))
        }
    }

    /// 0...1 through the current shot while a fighter is in the fight, otherwise nil.
    public static func shot(_ id: String, time: TimeInterval?) -> Double? {
        guard let time, let p = sortie(id, time: time), p >= walkOut, p < fightEnd else { return nil }
        let s = (time / shotPeriod + offset(id) * 7).truncatingRemainder(dividingBy: 1)
        return s < 0.3 ? s / 0.3 : nil
    }

    /// Whether a fighter's muzzle tick and tracer show at this moment.
    public static func firing(_ id: String, time: TimeInterval?) -> Bool { shot(id, time: time) != nil }

    /// 0...1 through the "✓" pop right after an engaged enemy falls.
    public static func pop(_ id: String, time: TimeInterval?) -> Double? {
        guard let p = sortie(id, time: time), p >= fightEnd, p < fightEnd + popLength else { return nil }
        return (p - fightEnd) / popLength
    }

    static func offset(_ id: String) -> Double { Double(RTSLayout.hash(id) % 1000) / 1000 }
}

/// A workstream's base: the building, its resource field, the gate where units queue for you, and a rally point.
public struct RTSBase: Equatable {
    public let name: String?
    /// 1-based control group number (workstreams alphabetically, ungrouped last).
    public let group: Int
    public let cell: CGRect
    public let base: CGRect
    public let field: CGPoint
    public let fieldRadius: CGFloat
    public let gate: CGPoint
    public let rally: CGPoint
}

public struct RTSPlacedUnit: Equatable {
    public let id: String
    public let status: ModeStatus
    public let group: Int
    public let point: CGPoint
    /// Unit faces this way (radians, 0 = east) so working units point along their route.
    public let heading: Double
    public var role: RTSRole = .idle
    /// Where a fighter's shots land.
    public var target: CGPoint? = nil
}

public struct RTSMap: Equatable {
    public let world: CGSize
    public let bases: [RTSBase]
    public let units: [RTSPlacedUnit]
    /// Done units that don't fit inside their base, by group number.
    public let overflow: [Int: Int]
    public var enemies: [RTSEnemy] = []
    public var camps: [RTSCamp] = []
}

public enum RTSLayout {
    /// One shuttle round trip (base → field → base), in seconds. Slow on purpose.
    public static let tripPeriod: TimeInterval = 12

    /// Workstream names in control-group order: alphabetical, ungrouped (nil) last.
    public static func groups(_ units: [RTSUnit]) -> [String?] {
        var seen = Set<String?>()
        let names = units.map(\.group).filter { seen.insert($0).inserted }
        return names.sorted { a, b in
            switch (a, b) {
            case let (x?, y?): return x.localizedCaseInsensitiveCompare(y) == .orderedAscending
            case (_?, nil): return true
            default: return false
            }
        }
    }

    /// Columns for `n` cells in a space of this aspect ratio, so cells stay roughly square.
    public static func columns(for n: Int, aspect: Double) -> Int {
        guard n > 0 else { return 1 }
        let c = Int((Double(n) * max(aspect, 0.05)).squareRoot().rounded())
        return min(max(1, c), n)
    }

    /// The world size: the view itself, grown so every base cell is at least `minCell`.
    public static func worldSize(view: CGSize, groupCount: Int, minCell: CGSize) -> CGSize {
        let n = max(groupCount, 1)
        let cols = columns(for: n, aspect: Double(view.width / max(view.height, 1)))
        let rows = (n + cols - 1) / cols
        return CGSize(width: max(view.width, minCell.width * CGFloat(cols)),
                      height: max(view.height, minCell.height * CGFloat(rows)))
    }

    /// A base's enemy camp: open ground below the field, between this base and the next. Grows with its enemy count.
    public static func camp(_ b: RTSBase, count: Int, scale s: CGFloat = 1) -> (center: CGPoint, radius: CGFloat, capacity: Int) {
        let center = CGPoint(x: b.cell.minX + b.cell.width * 0.68, y: b.cell.midY + b.cell.height * 0.22)
        let maxR = max(8, min(b.cell.width * 0.24, b.cell.height * 0.18))
        let r = min(maxR, (9 + 7 * CGFloat(Double(max(count, 1)).squareRoot())) * s)
        let pitch = 10 * s + 4
        let capacity = max(1, Int(Double.pi * Double(max(r - 3 * s, 1) * max(r - 3 * s, 1)) / Double(pitch * pitch)))
        return (center, r, capacity)
    }

    /// Spot `k` of `n` in a camp: a sunflower spiral, the first one in the middle.
    static func campSpot(_ k: Int, of n: Int, center c: CGPoint, radius: CGFloat, scale s: CGFloat) -> CGPoint {
        guard n > 1 else { return c }
        let r = max(radius - 7 * s, 0) * CGFloat((Double(k) / Double(n - 1)).squareRoot())
        let a = Double(k) * 2.399963
        return CGPoint(x: c.x + CGFloat(cos(a)) * r, y: c.y + CGFloat(sin(a)) * r)
    }

    public static func map(_ units: [RTSUnit], world: CGSize, at time: TimeInterval?, scale s: CGFloat = 1) -> RTSMap {
        let names = groups(units)
        let n = max(names.count, 1)
        let cols = columns(for: n, aspect: Double(world.width / max(world.height, 1)))
        let rows = (n + cols - 1) / cols
        let cw = world.width / CGFloat(cols), ch = world.height / CGFloat(rows)
        var bases: [RTSBase] = []
        for (i, name) in names.enumerated() {
            let cell = CGRect(x: CGFloat(i % cols) * cw, y: CGFloat(i / cols) * ch, width: cw, height: ch)
            let side = min(max(min(cw, ch) * 0.2, 18), 40)
            let bc = CGPoint(x: cell.minX + cw * 0.32, y: cell.midY + ch * 0.06)
            let base = CGRect(x: bc.x - side / 2, y: bc.y - side / 2, width: side, height: side)
            let field = CGPoint(x: cell.minX + cw * 0.76, y: cell.midY - ch * 0.14)
            bases.append(RTSBase(name: name, group: i + 1, cell: cell, base: base, field: field,
                                 fieldRadius: min(cw, ch) * 0.1,
                                 gate: CGPoint(x: base.midX, y: base.maxY + 9),
                                 rally: CGPoint(x: base.minX - 12, y: base.minY + 3)))
        }
        let index = Dictionary(names.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { a, _ in a })
        var placed: [RTSPlacedUnit] = []
        var overflow: [Int: Int] = [:]
        var enemies: [RTSEnemy] = []
        var camps: [RTSCamp] = []
        for gi in names.indices {
            let b = bases[gi]
            // Sorted by id so slots stay put between frames.
            let members = units.filter { index[$0.group] == gi }.sorted { $0.id < $1.id }
            let roles = Dictionary(members.map { ($0.id, $0.role) }, uniquingKeysWith: { a, _ in a })

            // The camp first, so fighters and routed units know where to go. Fights get the spots nearest the middle.
            let foes = members.compactMap { u -> (RTSUnit, RTSEnemyKind, RTSEnemyState)? in
                RTSSkirmish.enemy(role: roles[u.id] ?? .idle, bug: u.isBug).map { (u, $0.kind, $0.state) }
            }.sorted { a, b in
                let rank: (RTSEnemyState) -> Int = { $0 == .engaged ? 0 : $0 == .winning ? 1 : 2 }
                return (rank(a.2), a.0.id) < (rank(b.2), b.0.id)
            }
            var targets: [String: CGPoint] = [:]
            let exit = CGPoint(x: b.base.maxX + 4, y: b.base.midY)
            if !foes.isEmpty {
                let c = camp(b, count: foes.count, scale: s)
                let shown = min(foes.count, c.capacity)
                for (k, (u, kind, state)) in foes.prefix(shown).enumerated() {
                    let p = campSpot(k, of: shown, center: c.center, radius: c.radius, scale: s)
                    targets[u.id] = p
                    var e = RTSEnemy(id: "enemy-" + u.id, unitId: u.id, group: b.group, kind: kind, state: state, point: p,
                                     hp: RTSSkirmish.hp(state, progress: u.progress, id: u.id, time: time))
                    if state == .engaged {
                        e.shot = RTSSkirmish.shot(u.id, time: time)
                        e.pop = RTSSkirmish.pop(u.id, time: time)
                    }
                    enemies.append(e)
                }
                camps.append(RTSCamp(group: b.group, center: c.center, radius: c.radius,
                                     bugs: foes.filter { $0.1 == .bug }.count, tasks: foes.filter { $0.1 == .task }.count,
                                     winning: foes.contains { $0.2 == .winning }, overflow: foes.count - shown))
            }

            var slot: [RTSRole: Int] = [:]
            for u in members {
                let role = roles[u.id] ?? .idle
                let k = slot[role, default: 0]
                slot[role] = k + 1
                func put(_ p: CGPoint, _ heading: Double, target: CGPoint? = nil) {
                    placed.append(RTSPlacedUnit(id: u.id, status: u.status, group: b.group, point: p, heading: heading, role: role, target: target))
                }
                switch role {
                case .miner:
                    let p = shuttle(u.id, base: b, lane: k, time: time)
                    put(p.point, p.heading)
                case .fighter:
                    // A sortie from the base to a firing spot on the near side of the target, then home once it falls.
                    let foe = targets[u.id] ?? camp(b, count: 1, scale: s).center
                    let dx = Double(exit.x - foe.x), dy = Double(exit.y - foe.y)
                    let len = max(hypot(dx, dy), 1)
                    let spot = CGPoint(x: foe.x + CGFloat(dx / len) * 17 * s, y: foe.y + CGFloat(dy / len) * 17 * s)
                    let toFoe = atan2(Double(foe.y - spot.y), Double(foe.x - spot.x))
                    let p = RTSSkirmish.sortie(u.id, time: time) ?? 0.5
                    if p < RTSSkirmish.walkOut {
                        let t = CGFloat(p / RTSSkirmish.walkOut)
                        put(CGPoint(x: exit.x + (spot.x - exit.x) * t, y: exit.y + (spot.y - exit.y) * t),
                            atan2(Double(spot.y - exit.y), Double(spot.x - exit.x)))
                    } else if p < RTSSkirmish.fightEnd {
                        let sway = time.map { CGFloat(sin(($0 / RTSSkirmish.shotPeriod + RTSSkirmish.offset(u.id)) * .pi)) * 1.2 * s } ?? 0
                        put(CGPoint(x: spot.x + CGFloat(dx / len) * sway, y: spot.y + CGFloat(dy / len) * sway), toFoe, target: foe)
                    } else {
                        let t = CGFloat((p - RTSSkirmish.fightEnd) / (1 - RTSSkirmish.fightEnd))
                        put(CGPoint(x: spot.x + (exit.x - spot.x) * t, y: spot.y + (exit.y - spot.y) * t),
                            atan2(Double(exit.y - spot.y), Double(exit.x - spot.x)))
                    }
                case .routed:
                    // Pushed back toward its base from the enemy that beat it, facing away.
                    let foe = targets[u.id] ?? camp(b, count: 1, scale: s).center
                    let dx = Double(exit.x - foe.x), dy = Double(exit.y - foe.y)
                    let len = max(hypot(dx, dy), 1)
                    put(CGPoint(x: foe.x + CGFloat(dx / len) * 20 * s, y: foe.y + CGFloat(dy / len) * 20 * s), atan2(dy, dx))
                case .needsYou:
                    // Queue left to right under the gate.
                    let waiting = members.filter { roles[$0.id] == .needsYou }.count
                    let queued = min(waiting - (k / 5) * 5, 5)
                    let x = b.gate.x + (CGFloat(k % 5) - CGFloat(queued - 1) / 2) * 10
                    let y = b.gate.y + CGFloat(k / 5) * 10
                    put(CGPoint(x: x, y: y), -.pi / 2)
                case .idle:
                    // Rally formation: columns of 3, growing away from the base.
                    put(CGPoint(x: b.rally.x - CGFloat(k / 3) * 9, y: b.rally.y + CGFloat(k % 3) * 9), 0)
                case .done:
                    let per = max(1, Int((b.base.width - 6) / 7))
                    if k < per * per {
                        put(CGPoint(x: b.base.minX + 3 + 3.5 + CGFloat(k % per) * 7,
                                    y: b.base.minY + 3 + 3.5 + CGFloat(k / per) * 7), 0)
                    } else {
                        overflow[b.group, default: 0] += 1
                    }
                }
            }
        }
        return RTSMap(world: world, bases: bases, units: placed, overflow: overflow, enemies: enemies, camps: camps)
    }
    /// Where a working unit is on its base ↔ field route. With no `time` (Reduce Motion) it holds a fixed, spread-out spot.
    public static func shuttle(_ id: String, base b: RTSBase, lane: Int, time: TimeInterval?) -> (point: CGPoint, heading: Double) {
        let offset = Double(hash(id) % 1000) / 1000
        let phase = time.map { ($0 / tripPeriod + offset).truncatingRemainder(dividingBy: 1) } ?? offset
        let outbound = phase < 0.5
        let t = outbound ? phase * 2 : 2 - phase * 2
        let start = CGPoint(x: b.base.maxX + 4, y: b.base.midY)
        let end = CGPoint(x: b.field.x - b.fieldRadius, y: b.field.y)
        let dx = end.x - start.x, dy = end.y - start.y
        let len = max(hypot(Double(dx), Double(dy)), 1)
        // Lanes sit side by side across the route so units don't stack.
        let lateral = CGFloat((lane % 4) - 1) * 6 - 3
        let nx = CGFloat(-Double(dy) / len), ny = CGFloat(Double(dx) / len)
        let p = CGPoint(x: start.x + dx * CGFloat(t) + nx * lateral, y: start.y + dy * CGFloat(t) + ny * lateral)
        let heading = atan2(Double(dy), Double(dx)) + (outbound ? 0 : .pi)
        return (p, heading)
    }

    /// Ids of units inside a selection rectangle (any drag direction).
    public static func select(_ units: [RTSPlacedUnit], in rect: CGRect) -> [String] {
        let r = rect.standardized
        return units.filter { r.contains($0.point) }.map(\.id)
    }

    /// Id of the nearest unit within `tolerance`.
    public static func hitTest(_ units: [RTSPlacedUnit], at p: CGPoint, tolerance: CGFloat) -> String? {
        var best: (String, Double)?
        for u in units {
            let d = hypot(Double(u.point.x - p.x), Double(u.point.y - p.y))
            if d <= Double(tolerance), d < (best?.1 ?? .infinity) { best = (u.id, d) }
        }
        return best?.0
    }

    /// Camera origin that centres on `focus`, clamped so the viewport stays inside the world.
    public static func camera(centeredOn focus: CGPoint, viewport: CGSize, world: CGSize) -> CGPoint {
        CGPoint(x: min(max(focus.x - viewport.width / 2, 0), max(world.width - viewport.width, 0)),
                y: min(max(focus.y - viewport.height / 2, 0), max(world.height - viewport.height, 0)))
    }

    /// Compact token count: `950`, `12.4K`, `1.2M`.
    public static func tokens(_ n: Int) -> String {
        if n < 1000 { return "\(n)" }
        if n < 1_000_000 { return String(format: n < 100_000 ? "%.1fK" : "%.0fK", Double(n) / 1000) }
        return String(format: "%.1fM", Double(n) / 1_000_000)
    }

    static func hash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return h
    }
}
