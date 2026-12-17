import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Status as the aquarium simulation sees it; mirrors the HUD's `ModeStatus` raw values.
public enum AquariumStatus: String, CaseIterable {
    case working, waiting, idle, error, done
}

public struct AquariumFishInput: Equatable {
    public var id: String
    public var status: AquariumStatus
    public var startedAt: Date?
    public var lastActivity: Date?
    public var progress: Double?
    public var tokens: Int?

    public init(id: String, status: AquariumStatus, startedAt: Date? = nil, lastActivity: Date? = nil,
                progress: Double? = nil, tokens: Int? = nil) {
        self.id = id; self.status = status; self.startedAt = startedAt
        self.lastActivity = lastActivity; self.progress = progress; self.tokens = tokens
    }
}

public struct AquariumFish: Equatable {
    public var id: String
    public var status: AquariumStatus
    public var x: CGFloat
    public var y: CGFloat
    /// 0 = back of the tank, 1 = pressed against the front glass.
    public var z: CGFloat
    /// Smoothed facing, -1 (left) ... 1 (right); passes through 0 while turning.
    public var facing: CGFloat
    /// Horizontal velocity in points per second.
    public var vx: CGFloat
    /// Nose-down rotation in radians.
    public var tilt: CGFloat
    /// Body length in points before depth scaling.
    public var length: CGFloat
    /// 0...1, how recently the droid did something.
    public var activity: Double
    public var progress: Double?
    /// Tail-wag phase in radians.
    public var tailPhase: Double
    public var seed: Double
    var dir: CGFloat

    /// Length after depth scaling: fish at the glass look bigger.
    public var drawLength: CGFloat { length * AquariumSim.depthScale(z) }
}

/// Geometry of the tank inside a view of `size`.
public struct AquariumTank: Equatable {
    public var size: CGSize
    public init(size: CGSize) { self.size = size }

    public var inset: CGFloat { max(2, min(size.width, size.height) * 0.03) }
    public var left: CGFloat { inset }
    public var right: CGFloat { max(left + 1, size.width - inset) }
    public var surfaceY: CGFloat { max(inset + 4, size.height * 0.14) }
    public var sandY: CGFloat { max(surfaceY + 8, size.height - max(5, size.height * 0.12)) }
    public var waterHeight: CGFloat { sandY - surfaceY }
    public var isStrip: Bool { size.width >= size.height * 4 }

    /// Vertical band for each status, as fractions from the surface (0) to the sand (1).
    public static func band(_ s: AquariumStatus) -> ClosedRange<Double> {
        switch s {
        case .done: return 0.08...0.24
        case .working: return 0.22...0.66
        case .waiting: return 0.34...0.62
        case .idle: return 0.62...0.86
        case .error: return 1.0...1.0
        }
    }

    public func y(fraction f: Double) -> CGFloat { surfaceY + CGFloat(f) * waterHeight }
}

public struct AquariumSim {
    public private(set) var tank: AquariumTank
    public private(set) var fish: [AquariumFish] = []
    public private(set) var time: Double = 0
    public private(set) var poke: (point: CGPoint, time: Double)?

    public static let pokeDuration: Double = 2.5

    public init(size: CGSize) { tank = AquariumTank(size: size) }

    // MARK: Pure helpers

    /// Stable 0..<1 value per id (Swift's `hashValue` is randomised per launch).
    public static func seed(_ id: String) -> Double {
        var h: UInt64 = 0xcbf29ce484222325
        for b in id.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        h ^= h >> 33; h = h &* 0xff51afd7ed558ccd; h ^= h >> 33
        return Double(h % 1_000_003) / 1_000_003
    }

    /// Exponential decay of recency: 1 right after activity, ~0.37 after `tau` seconds.
    public static func activity(lastActivity: Date?, now: Date, tau: Double = 90) -> Double {
        guard let last = lastActivity else { return 0 }
        let age = max(0, now.timeIntervalSince(last))
        return exp(-age / tau)
    }

    /// 0...1: older sessions grow into bigger fish, saturating at four hours.
    public static func ageFactor(startedAt: Date?, now: Date) -> Double {
        guard let s = startedAt else { return 0.3 }
        let minutes = max(0, now.timeIntervalSince(s) / 60)
        return min(1, log1p(minutes) / log1p(240))
    }

    public static func depthScale(_ z: CGFloat) -> CGFloat { 0.78 + 0.4 * z }

    public static func baseLength(tank: AquariumTank, count: Int) -> CGFloat {
        let raw = min(tank.waterHeight * 0.3, tank.size.width * 0.085)
        let crowd = CGFloat(min(1, max(0.5, (12 / Double(max(count, 1))).squareRoot())))
        return min(44, max(9, raw)) * crowd
    }

    public static func length(base: CGFloat, ageFactor: Double) -> CGFloat {
        base * CGFloat(0.8 + 0.45 * ageFactor)
    }

    public static func cruiseSpeed(tank: AquariumTank, status: AquariumStatus, activity: Double) -> CGFloat {
        let base = max(14, tank.size.width * 0.05)
        switch status {
        case .working: return base * CGFloat(0.3 + 0.9 * activity)
        case .idle: return base * 0.12
        case .done: return base * 0.06
        case .waiting, .error: return 0
        }
    }

    public static func targetDepth(_ s: AquariumStatus, seed: Double) -> CGFloat {
        switch s {
        case .waiting: return 1
        case .done: return 0.08
        case .error: return 0.5
        default: return CGFloat(0.25 + 0.4 * seed)
        }
    }

    /// Evenly spaced spots along the front glass for waiting fish, in `ids` order.
    public static func glassSlots(count: Int, tank: AquariumTank) -> [CGFloat] {
        guard count > 0 else { return [] }
        let w = tank.right - tank.left
        return (0..<count).map { tank.left + w * (CGFloat($0) + 0.5) / CGFloat(count) }
    }

    func laneY(_ f: AquariumFish) -> CGFloat {
        if f.status == .error {
            return tank.sandY - f.drawLength * 0.12
        }
        let b = AquariumTank.band(f.status)
        let frac = b.lowerBound + (b.upperBound - b.lowerBound) * f.seed
        return tank.y(fraction: frac)
    }

    // MARK: Simulation

    public mutating func resize(_ size: CGSize) {
        guard size != tank.size else { return }
        let old = tank
        tank = AquariumTank(size: size)
        for i in fish.indices {
            let fx = (fish[i].x - old.left) / max(1, old.right - old.left)
            let fy = (fish[i].y - old.surfaceY) / max(1, old.waterHeight)
            fish[i].x = tank.left + fx * (tank.right - tank.left)
            fish[i].y = tank.surfaceY + fy * tank.waterHeight
        }
        refreshLengths(now: nil)
    }

    private var lastNow: Date?
    private var ages: [String: Double] = [:]

    /// Adds, removes and updates fish to match `inputs`, keeping existing fish where they are.
    public mutating func sync(_ inputs: [AquariumFishInput], now: Date) {
        lastNow = now
        var byId: [String: AquariumFish] = [:]
        for f in fish { byId[f.id] = f }
        var next: [AquariumFish] = []
        for inp in inputs {
            let act = Self.activity(lastActivity: inp.lastActivity, now: now)
            ages[inp.id] = Self.ageFactor(startedAt: inp.startedAt, now: now)
            if var f = byId[inp.id] {
                f.status = inp.status
                f.activity = act
                f.progress = inp.progress
                next.append(f)
            } else {
                let s = Self.seed(inp.id)
                let dir: CGFloat = s < 0.5 ? -1 : 1
                var f = AquariumFish(id: inp.id, status: inp.status, x: 0, y: 0,
                                     z: Self.targetDepth(inp.status, seed: s), facing: dir, vx: 0,
                                     tilt: 0, length: 10, activity: act, progress: inp.progress,
                                     tailPhase: s * 6.283, seed: s, dir: dir)
                f.x = tank.left + (tank.right - tank.left) * CGFloat(Self.seed(inp.id + "#x"))
                next.append(f)
                fish = next
                f.y = laneY(f)
                next[next.count - 1] = f
            }
        }
        fish = next
        ages = ages.filter { k, _ in inputs.contains { $0.id == k } }
        refreshLengths(now: now)
        for i in fish.indices where byId[fish[i].id] == nil { fish[i].y = laneY(fish[i]) }
    }

    private mutating func refreshLengths(now: Date?) {
        let base = Self.baseLength(tank: tank, count: fish.count)
        for i in fish.indices {
            fish[i].length = Self.length(base: base, ageFactor: ages[fish[i].id] ?? 0.3)
        }
    }

    /// A tap on open water: nearby swimming fish come to look for a moment.
    public mutating func poke(at p: CGPoint) { poke = (p, time) }

    public mutating func step(dt rawDt: Double) {
        let dt = min(max(rawDt, 0), 0.1)
        time += dt
        if let p = poke, time - p.time > Self.pokeDuration { poke = nil }
        // Slots follow each fish's spawn position so waiting fish rarely cross paths.
        let waitingIds = fish.filter { $0.status == .waiting }.map(\.id)
            .sorted { Self.seed($0 + "#x") < Self.seed($1 + "#x") }
        let slots = Self.glassSlots(count: waitingIds.count, tank: tank)
        let k = CGFloat(dt)
        for i in fish.indices {
            var f = fish[i]
            let half = f.drawLength / 2
            let minX = tank.left + half, maxX = max(minX, tank.right - half)
            var targetY = laneY(f)
            var desiredVx: CGFloat = 0
            var faceTarget: CGFloat = f.dir

            switch f.status {
            case .waiting:
                let slot = slots[waitingIds.firstIndex(of: f.id) ?? 0]
                let tx = min(max(slot, minX), maxX)
                let maxV = Self.cruiseSpeed(tank: tank, status: .working, activity: 1) * 2
                desiredVx = min(max((tx - f.x) * 1.6, -maxV), maxV)
                // Hovering at the glass: a slow bob, facing the middle of the tank.
                targetY += CGFloat(sin(time * 1.6 + f.seed * 6.28)) * tank.waterHeight * 0.03
                faceTarget = abs(desiredVx) > 4 ? (desiredVx > 0 ? 1 : -1)
                    : (f.x < tank.size.width / 2 ? 1 : -1)
            case .error:
                desiredVx = 0
            case .working, .idle, .done:
                var speed = Self.cruiseSpeed(tank: tank, status: f.status, activity: f.activity)
                if f.x <= minX + 0.5 && f.dir < 0 { f.dir = 1 }
                if f.x >= maxX - 0.5 && f.dir > 0 { f.dir = -1 }
                let wob = f.status == .done ? 0.015 : 0.05
                targetY += CGFloat(sin(time * 0.7 + f.seed * 6.28)) * tank.waterHeight * CGFloat(wob)
                if let p = poke, f.status != .done {
                    let dx = p.point.x - f.x
                    if abs(dx) < tank.size.width * 0.35 {
                        f.dir = dx >= 0 ? 1 : -1
                        if abs(dx) < half { speed = 0 } else { speed = max(speed, Self.cruiseSpeed(tank: tank, status: .working, activity: 0.6)) }
                        targetY = targetY * 0.5 + min(max(p.point.y, tank.surfaceY), tank.sandY) * 0.5
                    }
                }
                desiredVx = f.dir * speed
                faceTarget = f.dir
            }

            f.vx += (desiredVx - f.vx) * min(1, k * 2.5)
            f.x = min(max(f.x + f.vx * k, minX), maxX)
            let yRate: CGFloat = f.status == .error ? 0.9 : 1.4
            let dy = (targetY - f.y) * min(1, k * yRate)
            f.y += dy
            f.y = min(max(f.y, tank.surfaceY + 2), tank.sandY)
            f.z += (Self.targetDepth(f.status, seed: f.seed) - f.z) * min(1, k * 1.2)
            f.facing += (faceTarget - f.facing) * min(1, k * 5)
            let tiltTarget: CGFloat = f.status == .error ? 0.42 : max(-0.3, min(0.3, dy / max(k, 0.001) * 0.01))
            f.tilt += (tiltTarget - f.tilt) * min(1, k * 2)
            let wag: Double
            switch f.status {
            case .working: wag = 3 + 9 * f.activity
            case .waiting: wag = 2.5
            case .idle: wag = 1.5
            case .done: wag = 0.8
            case .error: wag = 0.4
            }
            f.tailPhase = (f.tailPhase + dt * wag).truncatingRemainder(dividingBy: 2 * .pi * 1000)
            fish[i] = f
        }
    }

    /// The front-most fish under `p`, if any.
    public func hit(_ p: CGPoint, slop: CGFloat = 4) -> String? {
        fish.sorted { $0.z > $1.z }.first { f in
            let a = f.drawLength / 2 + slop, b = f.drawLength * 0.22 + slop
            let dx = (p.x - f.x) / a, dy = (p.y - f.y) / b
            return dx * dx + dy * dy <= 1
        }?.id
    }

    /// Back-to-front order for painting.
    public var paintOrder: [AquariumFish] { fish.sorted { ($0.z, $0.id) < ($1.z, $1.id) } }

    /// Motionless arrangement for Reduce Motion: each status sits in its band, spread evenly.
    public static func restingLayout(_ inputs: [AquariumFishInput], size: CGSize, now: Date) -> [AquariumFish] {
        var sim = AquariumSim(size: size)
        sim.sync(inputs, now: now)
        let t = sim.tank
        for s in AquariumStatus.allCases {
            let idx = sim.fish.indices.filter { sim.fish[$0].status == s }
            for (n, i) in idx.enumerated() {
                let half = sim.fish[i].length * depthScale(targetDepth(s, seed: sim.fish[i].seed)) / 2
                let x0 = t.left + half, x1 = max(x0, t.right - half)
                sim.fish[i].x = x0 + (x1 - x0) * (CGFloat(n) + 0.5) / CGFloat(idx.count)
                sim.fish[i].z = targetDepth(s, seed: sim.fish[i].seed)
                sim.fish[i].y = sim.laneY(sim.fish[i])
                sim.fish[i].tilt = s == .error ? 0.42 : 0
                if s == .waiting { sim.fish[i].facing = sim.fish[i].x < size.width / 2 ? 1 : -1 }
            }
        }
        return sim.fish
    }
}
