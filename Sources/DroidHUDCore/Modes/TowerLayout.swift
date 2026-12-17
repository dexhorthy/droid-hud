import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Status as the Tower view understands it. Mirrors the HUD's `ModeStatus` raw values.
public enum TowerStatus: String, CaseIterable, Sendable {
    case working, waiting, idle, error, done

    /// Lower is more urgent. Waiting people stand closest to the lift door.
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

/// One droid, reduced to what the building needs.
public struct TowerOccupant: Hashable, Sendable {
    public let id: String
    public let status: TowerStatus
    public let workstream: String?
    public let lastActivity: Date?
    public let progress: Double?

    public init(id: String, status: TowerStatus, workstream: String?, lastActivity: Date?, progress: Double?) {
        self.id = id
        self.status = status
        self.workstream = workstream
        self.lastActivity = lastActivity
        self.progress = progress
    }
}

/// One storey of the tower: the lobby, a workstream, or an annex that merges floors that did not fit.
public struct TowerFloor: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case lobby
        case workstream(String)
        case annex(mergedFloors: Int)
    }

    public let kind: Kind
    /// 0 is the lobby; the floors above count up from 1.
    public let number: Int
    public let occupants: [TowerOccupant]

    public var code: String { number == 0 ? "L" : String(format: "%02d", number) }

    public var label: String {
        switch kind {
        case .lobby: return "Lobby"
        case .workstream(let name): return name
        case .annex(let n): return "+\(n) floors"
        }
    }

    public func count(_ status: TowerStatus) -> Int { occupants.filter { $0.status == status }.count }
    public var needsYou: Bool { occupants.contains { $0.status == .waiting } }
}

/// Why the lift was called, and to where.
public struct TowerCall: Hashable, Sendable {
    public let floorIndex: Int
    public let occupantID: String
    public let reason: TowerStatus
}

public enum TowerAxis: Sendable { case vertical, horizontal }

/// Floor rectangles plus the lift shaft for a given drawing rect.
public struct TowerGeometry: Equatable, Sendable {
    public let axis: TowerAxis
    public let floors: [CGRect]
    public let shaft: CGRect

    /// The lift car's rect for a fractional floor position (0 = lobby).
    public func car(at position: Double) -> CGRect {
        guard !floors.isEmpty else { return .zero }
        let p = CGFloat(min(max(position, 0), Double(floors.count - 1)))
        switch axis {
        case .vertical:
            let h = shaft.height / CGFloat(floors.count)
            return CGRect(x: shaft.minX, y: shaft.maxY - (p + 1) * h, width: shaft.width, height: h)
        case .horizontal:
            let w = (floors.last!.maxX - floors.first!.minX) / CGFloat(floors.count)
            return CGRect(x: floors.first!.minX + p * w, y: shaft.minY, width: w, height: shaft.height)
        }
    }
}

/// Grid of standing spots inside a floor, filled from the corner nearest the lift.
public struct TowerSlots: Equatable, Sendable {
    public let points: [CGPoint]
    /// People not drawn; the last visible slot shows "+overflow" when this is above zero.
    public let overflow: Int
    public let capacity: Int
}

public enum TowerLayout {
    /// Groups droids into floors. Droids with no workstream wait in the lobby (floor 0).
    /// When there are more workstreams than `maxFloors - 1`, the busiest and most urgent keep their
    /// own floor and the rest merge into one annex at the top, so the building never overflows.
    public static func floors(_ occupants: [TowerOccupant], maxFloors: Int) -> [TowerFloor] {
        let limit = max(2, maxFloors)
        var lobby: [TowerOccupant] = []
        var groups: [String: [TowerOccupant]] = [:]
        for o in occupants {
            let ws = o.workstream?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if ws.isEmpty { lobby.append(o) } else { groups[ws, default: []].append(o) }
        }

        var floors = [TowerFloor(kind: .lobby, number: 0, occupants: sortOccupants(lobby))]
        let names = groups.keys.sorted(by: nameOrder)
        let capacity = limit - 1

        var kept = names
        var merged: [String] = []
        if names.count > capacity {
            let ranked = names.sorted { a, b in
                let ga = groups[a]!, gb = groups[b]!
                let wa = ga.contains { $0.status == .waiting }, wb = gb.contains { $0.status == .waiting }
                if wa != wb { return wa }
                let ea = ga.contains { $0.status == .error }, eb = gb.contains { $0.status == .error }
                if ea != eb { return ea }
                if ga.count != gb.count { return ga.count > gb.count }
                return nameOrder(a, b)
            }
            let keepCount = capacity - 1
            let keepSet = Set(ranked.prefix(keepCount))
            kept = names.filter { keepSet.contains($0) }
            merged = names.filter { !keepSet.contains($0) }
        }

        for name in kept {
            floors.append(TowerFloor(kind: .workstream(name), number: floors.count,
                                     occupants: sortOccupants(groups[name]!)))
        }
        if !merged.isEmpty {
            let all = merged.flatMap { groups[$0]! }
            floors.append(TowerFloor(kind: .annex(mergedFloors: merged.count), number: floors.count,
                                     occupants: sortOccupants(all)))
        }
        return floors
    }

    /// Waiting first (longest wait wins), then errors. Order within a floor is also the order
    /// people stand in, starting at the lift door.
    public static func sortOccupants(_ list: [TowerOccupant]) -> [TowerOccupant] {
        list.sorted { a, b in
            if a.status.urgency != b.status.urgency { return a.status.urgency < b.status.urgency }
            switch (a.lastActivity, b.lastActivity) {
            case let (x?, y?) where x != y:
                // Waiting and error: oldest first (waited longest). Others: freshest first.
                return a.status.urgency <= 1 ? x < y : x > y
            case (nil, _?): return false
            case (_?, nil): return true
            default: return a.id < b.id
            }
        }
    }

    /// The floor the lift should go to: the droid that has waited on you longest, else the oldest error.
    public static func call(_ floors: [TowerFloor], now: Date) -> TowerCall? {
        for reason in [TowerStatus.waiting, .error] {
            var best: (index: Int, occupant: TowerOccupant, since: Date)?
            for (i, f) in floors.enumerated() {
                for o in f.occupants where o.status == reason {
                    let since = o.lastActivity ?? now
                    if best == nil || since < best!.since { best = (i, o, since) }
                }
            }
            if let b = best { return TowerCall(floorIndex: b.index, occupantID: b.occupant.id, reason: reason) }
        }
        return nil
    }

    /// How lit a person is, in discrete steps (no gradients): fresh, quiet, stale.
    public static func staleness(lastActivity: Date?, now: Date) -> Double {
        guard let t = lastActivity else { return 0.5 }
        let age = now.timeIntervalSince(t)
        if age < 10 * 60 { return 1.0 }
        if age < 60 * 60 { return 0.5 }
        return 0.25
    }

    /// Short mono age label: "now", "4m", "2h", "3d", or "—".
    public static func age(since date: Date?, now: Date) -> String {
        guard let d = date else { return "—" }
        let s = max(0, now.timeIntervalSince(d))
        if s < 60 { return "now" }
        if s < 3600 { return "\(Int(s / 60))m" }
        if s < 86400 { return "\(Int(s / 3600))h" }
        return "\(Int(s / 86400))d"
    }

    /// How many floors fit when each needs at least `minPitch` along the stacking axis (never below 2).
    public static func maxFloors(extent: CGFloat, minPitch: CGFloat) -> Int {
        guard minPitch > 0, extent.isFinite else { return 2 }
        return max(2, Int((extent / minPitch).rounded(.down)))
    }

    /// Vertical: shaft on the left, floors stacked bottom-up to its right.
    /// Horizontal (the building on its side): floors left to right, shaft runs along the bottom.
    public static func geometry(floorCount: Int, in rect: CGRect, axis: TowerAxis, shaft: CGFloat,
                                gap: CGFloat = 0) -> TowerGeometry {
        let n = max(floorCount, 0)
        guard n > 0, rect.width > 0, rect.height > 0 else {
            return TowerGeometry(axis: axis, floors: [], shaft: .zero)
        }
        switch axis {
        case .vertical:
            let s = min(shaft, rect.width / 2)
            let shaftRect = CGRect(x: rect.minX, y: rect.minY, width: s, height: rect.height)
            let x = rect.minX + s + gap
            let w = max(0, rect.maxX - x)
            let h = rect.height / CGFloat(n)
            let floors = (0..<n).map { i in
                CGRect(x: x, y: rect.maxY - CGFloat(i + 1) * h, width: w, height: h)
            }
            return TowerGeometry(axis: axis, floors: floors, shaft: shaftRect)
        case .horizontal:
            let s = min(shaft, rect.height / 2)
            let shaftRect = CGRect(x: rect.minX, y: rect.maxY - s, width: rect.width, height: s)
            let h = max(0, rect.height - s - gap)
            let w = rect.width / CGFloat(n)
            let floors = (0..<n).map { i in
                CGRect(x: rect.minX + CGFloat(i) * w, y: rect.minY, width: w, height: h)
            }
            return TowerGeometry(axis: axis, floors: floors, shaft: shaftRect)
        }
    }

    /// Standing spots in `rect`, `pitch` apart, bottom row first, starting at the left (the lift side).
    public static func slots(count: Int, in rect: CGRect, pitch: CGSize) -> TowerSlots {
        guard count > 0, pitch.width > 0, pitch.height > 0 else {
            return TowerSlots(points: [], overflow: 0, capacity: 0)
        }
        let cols = max(0, Int((rect.width / pitch.width).rounded(.down)))
        let rows = max(0, Int((rect.height / pitch.height).rounded(.down)))
        let capacity = cols * rows
        guard capacity > 0 else { return TowerSlots(points: [], overflow: count, capacity: 0) }
        let shown = count > capacity ? capacity - 1 : count
        let overflow = count - shown
        let drawn = count > capacity ? capacity : count
        let points = (0..<drawn).map { i -> CGPoint in
            let c = i % cols, r = i / cols
            return CGPoint(x: rect.minX + (CGFloat(c) + 0.5) * pitch.width,
                           y: rect.maxY - (CGFloat(r) + 0.5) * pitch.height)
        }
        return TowerSlots(points: points, overflow: overflow, capacity: capacity)
    }

    private static func nameOrder(_ a: String, _ b: String) -> Bool {
        let c = a.localizedCaseInsensitiveCompare(b)
        return c == .orderedSame ? a < b : c == .orderedAscending
    }
}

/// The lift car. Retargeting starts from wherever the car is now, so a new call mid-trip never jumps.
public struct TowerElevator: Equatable, Sendable {
    public static let secondsPerFloor: TimeInterval = 0.35
    public static let minTravel: TimeInterval = 0.3
    public static let maxTravel: TimeInterval = 2.4
    public static let doorTime: TimeInterval = 0.3

    public let from: Double
    public let to: Double
    public let departedAt: Date

    public init(at floor: Double, now: Date) {
        from = floor
        to = floor
        departedAt = now.addingTimeInterval(-Self.maxTravel - Self.doorTime)
    }

    public init(from: Double, to: Double, departedAt: Date) {
        self.from = from
        self.to = to
        self.departedAt = departedAt
    }

    public var travelTime: TimeInterval {
        let d = abs(to - from)
        guard d > 0 else { return 0 }
        return min(Self.maxTravel, max(Self.minTravel, d * Self.secondsPerFloor))
    }

    public var arrivesAt: Date { departedAt.addingTimeInterval(travelTime) }

    /// Fractional floor, eased in and out (smoothstep).
    public func position(at now: Date) -> Double {
        let t = travelTime
        guard t > 0 else { return to }
        let u = min(1, max(0, now.timeIntervalSince(departedAt) / t))
        let e = u * u * (3 - 2 * u)
        return from + (to - from) * e
    }

    public func isMoving(at now: Date) -> Bool { now < arrivesAt && from != to }

    /// 0 = shut, 1 = open. Doors open after arrival.
    public func doorOpening(at now: Date) -> Double {
        let s = now.timeIntervalSince(arrivesAt)
        return min(1, max(0, s / Self.doorTime))
    }

    public func retarget(to floor: Double, at now: Date) -> TowerElevator {
        if floor == to { return self }
        return TowerElevator(from: position(at: now), to: floor, departedAt: now)
    }
}
