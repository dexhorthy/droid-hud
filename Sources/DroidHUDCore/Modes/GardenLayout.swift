import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Mirrors the HUD's mode status so the garden maths stays testable without SwiftUI.
public enum GardenStatus: String, CaseIterable, Sendable {
    case working, waiting, idle, error, done
}

public enum GardenStage: Int, Comparable, Sendable {
    case seed, sprout, stem, bud, bloom
    public static func < (a: GardenStage, b: GardenStage) -> Bool { a.rawValue < b.rawValue }
}

public struct GardenPlantInput: Sendable {
    public let id: String
    public let status: GardenStatus
    public let startedAt: Date?
    public let lastActivity: Date?
    public let progress: Double?

    public init(id: String, status: GardenStatus, startedAt: Date?, lastActivity: Date?, progress: Double?) {
        self.id = id
        self.status = status
        self.startedAt = startedAt
        self.lastActivity = lastActivity
        self.progress = progress
    }
}

public struct GardenPlant: Equatable, Sendable {
    public let id: String
    public let status: GardenStatus
    /// 0...1, drives stem height and leaf count.
    public let growth: Double
    /// 0...1, how far the stem droops. Only idle and waiting plants wilt.
    public let wilt: Double
    public let stage: GardenStage
    public let dryLeaf: Bool
    public let seed: UInt64
    /// Small resting lean in radians, so a bed of plants is not a picket fence.
    public let lean: Double
    public let leafCount: Int
    public let ageSeconds: TimeInterval
    public let idleSeconds: TimeInterval
}

public struct GardenLeaf: Equatable, Sendable {
    /// Position along the stem, 0 at the base and 1 at the tip.
    public let t: Double
    /// -1 grows to the left, +1 to the right.
    public let side: Double
    /// Length as a fraction of plant height.
    public let length: Double
    /// Angle away from the stem, in radians.
    public let angle: Double
}

public struct GardenStem: Equatable, Sendable {
    public let base: CGPoint
    public let control: CGPoint
    public let tip: CGPoint

    public func point(at t: Double) -> CGPoint {
        let t = CGFloat(min(max(t, 0), 1)), u = 1 - t
        return CGPoint(x: u * u * base.x + 2 * u * t * control.x + t * t * tip.x,
                       y: u * u * base.y + 2 * u * t * control.y + t * t * tip.y)
    }

    /// Direction of travel at `t`, in radians, measured like `atan2(dx, -dy)` so 0 points straight up.
    public func heading(at t: Double) -> Double {
        let t = CGFloat(min(max(t, 0), 1))
        let dx = 2 * (1 - t) * (control.x - base.x) + 2 * t * (tip.x - control.x)
        let dy = 2 * (1 - t) * (control.y - base.y) + 2 * t * (tip.y - control.y)
        return Double(atan2(dx, -dy))
    }
}

public struct GardenGrid: Equatable, Sendable {
    public let rows: Int
    public let cols: Int
    public let cell: CGSize
}

public enum GardenLayout {
    /// Idle this long before a plant starts to droop.
    public static let idleGrace: TimeInterval = 10 * 60
    /// Idle this long and the plant is fully wilted.
    public static let wiltFull: TimeInterval = 2 * 60 * 60
    /// Time constant for growth when a droid reports no progress.
    public static let growthTau: TimeInterval = 45 * 60
    /// Without explicit progress a plant never quite reaches bloom; only `done` blooms fully.
    public static let unknownGrowthCap = 0.9

    // MARK: Plant state

    public static func growth(progress: Double?, age: TimeInterval, status: GardenStatus) -> Double {
        if status == .done { return 1 }
        if let p = progress, p.isFinite { return min(max(p, 0), 1) }
        let a = max(age, 0)
        return unknownGrowthCap * (1 - exp(-a / growthTau))
    }

    public static func wilt(status: GardenStatus, idle: TimeInterval) -> Double {
        switch status {
        case .working, .done: return 0
        case .error: return 0.25
        case .idle, .waiting:
            let x = (idle - idleGrace) / (wiltFull - idleGrace)
            let c = min(max(x, 0), 1)
            return c * c * (3 - 2 * c)
        }
    }

    public static func stage(growth: Double, status: GardenStatus) -> GardenStage {
        if status == .done { return .bloom }
        switch growth {
        case ..<0.08: return .seed
        case ..<0.3: return .sprout
        case ..<0.65: return .stem
        default: return .bud
        }
    }

    public static func plant(_ input: GardenPlantInput, now: Date) -> GardenPlant {
        let age = input.startedAt.map { max(now.timeIntervalSince($0), 0) } ?? 0
        let last = input.lastActivity ?? input.startedAt
        let idle = last.map { max(now.timeIntervalSince($0), 0) } ?? 0
        let g = growth(progress: input.progress, age: age, status: input.status)
        let s = hash(input.id)
        let st = stage(growth: g, status: input.status)
        let leaves = st == .seed ? 0 : min(6, max(1, Int((g * 6).rounded(.down))))
        return GardenPlant(
            id: input.id, status: input.status, growth: g,
            wilt: wilt(status: input.status, idle: idle), stage: st,
            dryLeaf: input.status == .error, seed: s,
            lean: (unit(s, 1) - 0.5) * 0.24, leafCount: leaves,
            ageSeconds: age, idleSeconds: idle)
    }

    /// Plants stay where they were planted: oldest first, so status changes never reshuffle the bed.
    public static func ordered(_ inputs: [GardenPlantInput]) -> [GardenPlantInput] {
        inputs.sorted { a, b in
            switch (a.startedAt, b.startedAt) {
            case let (x?, y?) where x != y: return x < y
            case (nil, _?): return false
            case (_?, nil): return true
            default: return a.id < b.id
            }
        }
    }

    // MARK: Determinism

    /// FNV-1a, so a droid keeps its shape across launches (Swift's `hashValue` is randomly seeded).
    public static func hash(_ s: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01b3 }
        return h
    }

    /// Deterministic value in 0..<1 for a seed and a salt.
    public static func unit(_ seed: UInt64, _ salt: UInt64) -> Double {
        var x = seed &+ salt &* 0x9e37_79b9_7f4a_7c15
        x = (x ^ (x >> 30)) &* 0xbf58_476d_1ce4_e5b9
        x = (x ^ (x >> 27)) &* 0x94d0_49bb_1331_11eb
        x ^= x >> 31
        return Double(x >> 11) / Double(1 << 53)
    }

    // MARK: Beds

    /// Rows and columns whose cells best match `plantAspect` (width / height).
    public static func grid(count: Int, in size: CGSize, plantAspect: CGFloat = 0.6, maxRows: Int = .max) -> GardenGrid {
        guard count > 0, size.width > 0, size.height > 0 else { return GardenGrid(rows: 0, cols: 0, cell: .zero) }
        var best = GardenGrid(rows: 1, cols: count, cell: CGSize(width: size.width / CGFloat(count), height: size.height))
        var bestScore = Double.infinity
        for rows in 1...min(count, max(maxRows, 1)) {
            let cols = Int((Double(count) / Double(rows)).rounded(.up))
            // Skip row counts that leave a whole row empty.
            if rows > 1, (rows - 1) * cols >= count { continue }
            let cell = CGSize(width: size.width / CGFloat(cols), height: size.height / CGFloat(rows))
            let score = abs(log(Double(cell.width / cell.height / plantAspect)))
            if score < bestScore - 1e-9 {
                bestScore = score
                best = GardenGrid(rows: rows, cols: cols, cell: cell)
            }
        }
        return best
    }

    /// Cell rects in reading order; a short last row is centred so the bed looks composed.
    public static func slots(count: Int, in rect: CGRect, plantAspect: CGFloat = 0.6, maxRows: Int = .max) -> [CGRect] {
        let g = grid(count: count, in: rect.size, plantAspect: plantAspect, maxRows: maxRows)
        guard g.rows > 0 else { return [] }
        var out: [CGRect] = []
        out.reserveCapacity(count)
        for i in 0..<count {
            let row = i / g.cols, col = i % g.cols
            let inRow = row == g.rows - 1 ? count - row * g.cols : g.cols
            let inset = CGFloat(g.cols - inRow) * g.cell.width / 2
            out.append(CGRect(x: rect.minX + inset + CGFloat(col) * g.cell.width,
                              y: rect.minY + CGFloat(row) * g.cell.height,
                              width: g.cell.width, height: g.cell.height))
        }
        return out
    }

    public static func hit(_ p: CGPoint, slots: [CGRect]) -> Int? {
        slots.firstIndex { $0.contains(p) }
    }

    // MARK: Geometry

    /// Sway amplitude in radians: busy plants move in the breeze, resting ones barely stir.
    public static func swayAmplitude(_ status: GardenStatus, wilt: Double, reduceMotion: Bool) -> Double {
        if reduceMotion { return 0 }
        let base: Double
        switch status {
        case .working: base = 0.06
        case .waiting: base = 0.035
        case .done: base = 0.025
        case .idle: base = 0.015
        case .error: base = 0.008
        }
        return base * (1 - 0.7 * wilt)
    }

    public static func sway(_ plant: GardenPlant, time: TimeInterval, reduceMotion: Bool) -> Double {
        let amp = swayAmplitude(plant.status, wilt: plant.wilt, reduceMotion: reduceMotion)
        guard amp > 0 else { return 0 }
        let phase = unit(plant.seed, 2) * 2 * .pi
        let speed = 0.7 + 0.5 * unit(plant.seed, 3)
        return amp * sin(time * speed + phase)
    }

    /// A gently curved stem. Wilting bends the upper half over towards the ground.
    public static func stem(base: CGPoint, height: CGFloat, lean: Double, wilt: Double, sway: Double, droopSide: Double) -> GardenStem {
        let a0 = lean + sway
        let bend = (droopSide < 0 ? -1.0 : 1.0) * 2.0 * min(max(wilt, 0), 1)
        let lower = height * 0.58, upper = height * (0.47 - 0.12 * CGFloat(wilt))
        let control = CGPoint(x: base.x + lower * CGFloat(sin(a0)), y: base.y - lower * CGFloat(cos(a0)))
        let a1 = a0 + bend + sway * 0.6
        let tip = CGPoint(x: control.x + upper * CGFloat(sin(a1)), y: control.y - upper * CGFloat(cos(a1)))
        return GardenStem(base: base, control: control, tip: tip)
    }

    public static func droopSide(_ plant: GardenPlant) -> Double {
        plant.lean == 0 ? (unit(plant.seed, 4) < 0.5 ? -1 : 1) : (plant.lean < 0 ? -1 : 1)
    }

    public static func leaves(for plant: GardenPlant) -> [GardenLeaf] {
        guard plant.leafCount > 0 else { return [] }
        let first: Double = unit(plant.seed, 5) < 0.5 ? -1 : 1
        return (0..<plant.leafCount).map { i in
            let t = 0.18 + 0.62 * Double(i) / Double(max(plant.leafCount, 2) - 1 == 0 ? 1 : max(plant.leafCount - 1, 1))
            let side = i % 2 == 0 ? first : -first
            let len = (0.2 + 0.1 * unit(plant.seed, 10 + UInt64(i))) * (1 - 0.45 * t)
            let angle = 0.75 + 0.25 * unit(plant.seed, 20 + UInt64(i)) + 0.7 * plant.wilt
            return GardenLeaf(t: min(t, 0.8), side: side, length: len, angle: angle)
        }
    }

    // MARK: Labels

    public static func ageLabel(_ seconds: TimeInterval) -> String {
        let s = max(seconds, 0)
        switch s {
        case ..<60: return "\(Int(s))s"
        case ..<3600: return "\(Int(s / 60))m"
        case ..<86400: return "\(Int(s / 3600))h"
        default: return "\(Int(s / 86400))d"
        }
    }

    public static func truncate(_ s: String, maxChars: Int) -> String {
        guard maxChars > 0 else { return "" }
        guard s.count > maxChars else { return s }
        if maxChars == 1 { return "…" }
        return String(s.prefix(maxChars - 1)) + "…"
    }

    public struct Census: Equatable, Sendable {
        public var growing = 0, blooming = 0, wilting = 0, dry = 0, needsYou = 0
    }

    public static func census(_ plants: [GardenPlant]) -> Census {
        var c = Census()
        for p in plants {
            switch p.status {
            case .done: c.blooming += 1
            case .error: c.dry += 1
            case .working: c.growing += 1
            case .waiting: c.needsYou += 1
            case .idle: break
            }
            if p.wilt > 0.05, p.status != .error { c.wilting += 1 }
        }
        return c
    }
}
