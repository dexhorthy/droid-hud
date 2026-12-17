import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

// Pure geometry for the Elevators view: a lobby elevator bank. Each workstream is a shaft,
// droids ride cars up the floors as they make progress, finished droids reach the top floor,
// and droids that need you wait at the lobby ("L") with their doors open.

public enum ElevatorStatus: String, CaseIterable, Sendable {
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

public struct ElevatorInput: Equatable, Sendable {
    public let id: String
    public let status: ElevatorStatus
    public let workstream: String?
    public let progress: Double?
    public let startedAt: Date?

    public init(id: String, status: ElevatorStatus, workstream: String? = nil,
                progress: Double? = nil, startedAt: Date? = nil) {
        self.id = id
        self.status = status
        self.workstream = workstream
        self.progress = progress
        self.startedAt = startedAt
    }
}

public enum ElevatorArrangement: String, Sendable {
    /// Shafts side by side with floors stacked upwards.
    case bank
    /// One floor indicator per shaft in a row.
    case strip
}

public enum ElevatorDirection: String, Sendable { case up, none }

public struct ElevatorCar: Equatable, Sendable {
    public let id: String
    public let status: ElevatorStatus
    public let shaft: Int
    /// Side-by-side lane inside the shaft, or nil when the shaft has no free lane (folded into "+N").
    public let lane: Int?
    public let floor: Int
    /// Zero at strip size and for folded cars.
    public let frame: CGRect
    public var doorsOpen: Bool { status == .waiting }
}

public struct ElevatorShaft: Equatable, Sendable {
    public let index: Int
    public let name: String
    /// The shaft itself, from the top floor down to the lobby (bank), or the whole cell (strip).
    public let well: CGRect
    /// The floor indicator above the shaft.
    public let indicator: CGRect
    public let count: Int
    public let hidden: Int
    public let waiting: Int
    /// The floor the indicator shows: the lobby while someone waits there, else the highest moving car.
    public let shownFloor: Int?
    public let direction: ElevatorDirection
    /// Floors with at least one car, ascending.
    public let occupied: [Int]
    /// The car a click on the indicator opens: the most urgent one.
    public let lead: String?
}

public struct ElevatorBank: Equatable, Sendable {
    public let arrangement: ElevatorArrangement
    public let floors: Int
    public let shafts: [ElevatorShaft]
    public let cars: [ElevatorCar]
    /// One row per floor, index 0 is the lobby. Empty at strip size.
    public let floorRows: [CGRect]
    /// The floor-number column to the left of the shafts. Zero at strip size.
    public let axis: CGRect

    public func car(_ id: String) -> ElevatorCar? { cars.first { $0.id == id } }
    public var waiting: Int { shafts.reduce(0) { $0 + $1.waiting } }
}

public enum ElevatorLayout {
    public static let otherName = "other"
    public static let unassignedName = "solo"
    /// A droid with no progress figure climbs by age and reaches the floor below the top after this long.
    public static let fullClimb: TimeInterval = 2 * 3600
    public static let stripFloors = 10

    public static func floorLabel(_ floor: Int) -> String { floor == 0 ? "L" : "\(floor)" }

    public static func arrangement(_ size: CGSize) -> ElevatorArrangement {
        size.height <= 140 || size.width >= size.height * 4 ? .strip : .bank
    }

    /// Lobby for droids that need you, top floor for finished ones; everyone else rides
    /// floors 1 up to the one below the top by progress. Without a progress figure, working and
    /// erroring droids climb by age, while idle ones park on floor 1 so old idle droids don't
    /// read as nearly done.
    public static func floor(_ c: ElevatorInput, floors: Int, now: Date) -> Int {
        let top = max(0, floors - 1)
        switch c.status {
        case .waiting: return 0
        case .done: return top
        default:
            guard top >= 2 else { return min(1, top) }
            let byAge = c.status == .idle ? nil : c.startedAt.map { now.timeIntervalSince($0) / fullClimb }
            let p = c.progress ?? byAge ?? 0
            return 1 + Int((max(0, min(1, p)) * Double(top - 2)).rounded())
        }
    }

    /// Workstreams become shafts in name order, droids without one last. Past `limit` shafts the
    /// remaining workstreams share a final "other" shaft.
    public static func groups(_ inputs: [ElevatorInput], limit: Int) -> [(name: String, members: [ElevatorInput])] {
        let byName = Dictionary(grouping: inputs) { $0.workstream ?? "" }
        let keys = byName.keys.sorted { a, b in
            if a.isEmpty != b.isEmpty { return !a.isEmpty }
            return (a.lowercased(), a) < (b.lowercased(), b)
        }
        let cap = max(1, limit)
        guard keys.count > cap else {
            return keys.map { ($0.isEmpty ? unassignedName : $0, byName[$0]!) }
        }
        var out = keys.prefix(cap - 1).map { ($0.isEmpty ? unassignedName : $0, byName[$0]!) }
        out.append((otherName, keys.dropFirst(cap - 1).flatMap { byName[$0]! }))
        return out
    }

    /// First lane with no car on that floor; nil once `limit` lanes are all taken there.
    public static func lanes(_ floors: [Int], limit: Int) -> [Int?] {
        var used: [Set<Int>] = []
        return floors.map { f in
            if let i = used.firstIndex(where: { !$0.contains(f) }) {
                used[i].insert(f)
                return i
            }
            guard used.count < max(1, limit) else { return nil }
            used.append([f])
            return used.count - 1
        }
    }

    static func sorted(_ members: [ElevatorInput]) -> [ElevatorInput] {
        members.sorted { ($0.status.urgency, $0.id) < ($1.status.urgency, $1.id) }
    }

    public static func layout(_ inputs: [ElevatorInput], size: CGSize,
                              arrangement: ElevatorArrangement, now: Date) -> ElevatorBank {
        arrangement == .strip ? strip(inputs, size: size, now: now) : bank(inputs, size: size, now: now)
    }

    private static func summary(index: Int, name: String, members: [ElevatorInput], floorOf: [Int],
                                lanes: [Int?], well: CGRect, indicator: CGRect) -> ElevatorShaft {
        let waiting = members.filter { $0.status == .waiting }.count
        let moving = zip(members, floorOf).filter { $0.0.status == .working }.map(\.1)
        let shown: Int? = waiting > 0 ? 0 : (moving.max() ?? floorOf.max())
        return ElevatorShaft(
            index: index, name: name, well: well, indicator: indicator, count: members.count,
            hidden: lanes.filter { $0 == nil }.count, waiting: waiting, shownFloor: shown,
            direction: waiting == 0 && !moving.isEmpty ? .up : .none,
            occupied: Array(Set(floorOf)).sorted(), lead: members.first?.id)
    }

    private static func bank(_ inputs: [ElevatorInput], size: CGSize, now: Date) -> ElevatorBank {
        let small = size.width < 300 || size.height < 300
        let pad: CGFloat = small ? 8 : 12
        let axisW: CGFloat = 16, axisGap: CGFloat = 4, gap: CGFloat = small ? 4 : 6
        let indicatorH: CGFloat = size.height < 300 ? 24 : 34, indicatorGap: CGFloat = 6
        let wellTop = pad + indicatorH + indicatorGap
        let wellH = max(0, size.height - pad - wellTop)
        let floors = max(3, min(12, Int(wellH / (small ? 20 : 24))))
        let rowH = floors > 0 ? wellH / CGFloat(floors) : 0
        let left = pad + axisW + axisGap
        let avail = max(0, size.width - pad - left)
        let minShaftW: CGFloat = small ? 30 : 40
        let limit = max(1, Int((avail + gap) / (minShaftW + gap)))

        var groups = groups(inputs, limit: limit)
        if groups.isEmpty { groups = [(name: "", members: [])] }
        let n = CGFloat(groups.count)
        let shaftW = min(180, max(8, (avail - gap * (n - 1)) / n))
        let x0 = left + max(0, (avail - (shaftW * n + gap * (n - 1))) / 2)

        let laneGap: CGFloat = 2, minCarW: CGFloat = 10, inset: CGFloat = 3
        let maxLanes = max(1, Int((shaftW - 2 * inset + laneGap) / (minCarW + laneGap)))
        let members = groups.map { sorted($0.members) }
        let floorsOf = members.map { $0.map { floor($0, floors: floors, now: now) } }
        let lanesOf = floorsOf.map { lanes($0, limit: maxLanes) }
        let laneCount = max(1, lanesOf.flatMap { $0.compactMap { $0 } }.max().map { $0 + 1 } ?? 1)
        let carW = min(28, (shaftW - 2 * inset - laneGap * CGFloat(laneCount - 1)) / CGFloat(laneCount))
        let carH = max(2, rowH - 4)
        func rowTop(_ f: Int) -> CGFloat { wellTop + CGFloat(floors - 1 - f) * rowH }

        var shafts: [ElevatorShaft] = []
        var cars: [ElevatorCar] = []
        for (i, group) in groups.enumerated() {
            let x = x0 + CGFloat(i) * (shaftW + gap)
            let well = CGRect(x: x, y: wellTop, width: shaftW, height: wellH)
            let used = max(1, (lanesOf[i].compactMap { $0 }.max() ?? 0) + 1)
            let lanesW = carW * CGFloat(used) + laneGap * CGFloat(used - 1)
            let laneX0 = x + (shaftW - lanesW) / 2
            for (j, m) in members[i].enumerated() {
                let f = floorsOf[i][j]
                let frame = lanesOf[i][j].map {
                    CGRect(x: laneX0 + CGFloat($0) * (carW + laneGap), y: rowTop(f) + 2, width: carW, height: carH)
                } ?? .zero
                cars.append(ElevatorCar(id: m.id, status: m.status, shaft: i, lane: lanesOf[i][j], floor: f, frame: frame))
            }
            shafts.append(summary(index: i, name: group.name, members: members[i], floorOf: floorsOf[i],
                                  lanes: lanesOf[i], well: well,
                                  indicator: CGRect(x: x, y: pad, width: shaftW, height: indicatorH)))
        }
        let rows = (0..<floors).map { CGRect(x: pad, y: rowTop($0), width: size.width - 2 * pad, height: rowH) }
        return ElevatorBank(arrangement: .bank, floors: floors, shafts: shafts, cars: cars, floorRows: rows,
                            axis: CGRect(x: pad, y: wellTop, width: axisW, height: wellH))
    }

    private static func strip(_ inputs: [ElevatorInput], size: CGSize, now: Date) -> ElevatorBank {
        let padX: CGFloat = 12, padY: CGFloat = 6, gap: CGFloat = 8, minCell: CGFloat = 132
        let avail = max(0, size.width - 2 * padX)
        let limit = max(1, Int((avail + gap) / (minCell + gap)))
        var groups = groups(inputs, limit: limit)
        if groups.isEmpty { groups = [(name: "", members: [])] }
        let n = CGFloat(groups.count)
        let cellW = min(280, (avail - gap * (n - 1)) / n)
        var shafts: [ElevatorShaft] = []
        var cars: [ElevatorCar] = []
        for (i, group) in groups.enumerated() {
            let members = sorted(group.members)
            let floorOf = members.map { floor($0, floors: stripFloors, now: now) }
            let cell = CGRect(x: padX + CGFloat(i) * (cellW + gap), y: padY,
                              width: cellW, height: max(0, size.height - 2 * padY))
            for (j, m) in members.enumerated() {
                cars.append(ElevatorCar(id: m.id, status: m.status, shaft: i, lane: 0, floor: floorOf[j], frame: .zero))
            }
            shafts.append(summary(index: i, name: group.name, members: members, floorOf: floorOf,
                                  lanes: members.map { _ in 0 }, well: cell, indicator: cell))
        }
        return ElevatorBank(arrangement: .strip, floors: stripFloors, shafts: shafts, cars: cars,
                            floorRows: [], axis: .zero)
    }
}
