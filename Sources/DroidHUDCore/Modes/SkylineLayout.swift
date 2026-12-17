import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Status of one tower, mirroring the app's `ModeStatus` so this file stays Foundation-only.
public enum SkylineStatus: String, CaseIterable, Sendable {
    case working, waiting, idle, error, done
}

public struct SkylineInput: Hashable, Sendable {
    public let id: String
    public let status: SkylineStatus
    public let tokens: Int?
    public let startedAt: Date?
    public let lastActivity: Date?
    public let progress: Double?

    public init(id: String, status: SkylineStatus, tokens: Int? = nil, startedAt: Date? = nil,
                lastActivity: Date? = nil, progress: Double? = nil) {
        self.id = id
        self.status = status
        self.tokens = tokens
        self.startedAt = startedAt
        self.lastActivity = lastActivity
        self.progress = progress
    }
}

public enum SkylineRoof: Int, CaseIterable, Sendable {
    case flat, setback, spire, mast
}

public enum SkylineWindow: Equatable, Sendable {
    case dark, lit, alert, scaffold
}

/// Size-dependent drawing scale. Window pitch is twice the window size.
public struct SkylineMetrics: Equatable, Sendable {
    public var window: CGFloat
    public var gap: CGFloat
    public var headroom: CGFloat
    public var rowGap: CGFloat
    public var targetAspect: CGFloat
    public var minRowHeight: CGFloat

    public init(window: CGFloat, gap: CGFloat, headroom: CGFloat, rowGap: CGFloat,
                targetAspect: CGFloat, minRowHeight: CGFloat) {
        self.window = window
        self.gap = gap
        self.headroom = headroom
        self.rowGap = rowGap
        self.targetAspect = targetAspect
        self.minRowHeight = minRowHeight
    }

    public static let strip = SkylineMetrics(window: 2, gap: 2, headroom: 9, rowGap: 0, targetAspect: 1, minRowHeight: 48)
    public static let small = SkylineMetrics(window: 2, gap: 3, headroom: 12, rowGap: 10, targetAspect: 4, minRowHeight: 40)
    public static let medium = SkylineMetrics(window: 2.5, gap: 4, headroom: 14, rowGap: 12, targetAspect: 4, minRowHeight: 48)
    public static let large = SkylineMetrics(window: 3, gap: 5, headroom: 16, rowGap: 14, targetAspect: 3.5, minRowHeight: 60)

    public var pitch: CGFloat { window * 2 }
}

public struct SkylineBuilding: Equatable, Sendable {
    public let id: String
    public let index: Int
    public let row: Int
    public let status: SkylineStatus
    /// The whole lot this tower stands on, from the row top to the ground. Used for hit testing.
    public let lot: CGRect
    /// The tower body, standing on the ground line.
    public let body: CGRect
    public let roof: SkylineRoof
    public let heightFraction: Double
    public let floors: Int
    public let bays: Int
    /// Floors finished so far; the rest are drawn as scaffold while under construction.
    public let builtFloors: Int
    public let hasCrane: Bool
    public let hasBeacon: Bool
    public let activity: Double
    public let work: Double
}

public struct SkylineRow: Equatable, Sendable {
    public let index: Int
    public let top: CGFloat
    public let ground: CGFloat
    public let minX: CGFloat
    public let maxX: CGFloat
}

public struct SkylineScene: Equatable, Sendable {
    public let buildings: [SkylineBuilding]
    public let rows: [SkylineRow]
    public let metrics: SkylineMetrics

    public static let empty = SkylineScene(buildings: [], rows: [], metrics: .medium)
}

public enum SkylineLayout {
    public static let minHeightFraction = 0.2
    /// Fallback token rate when a droid reports no usage: about 40 tokens per second of runtime.
    public static let tokensPerSecondEstimate = 40.0
    public static let activityHalfLife: TimeInterval = 300

    // MARK: Data → numbers

    public static func work(_ d: SkylineInput, now: Date) -> Double {
        if let t = d.tokens, t > 0 { return Double(t) }
        guard let s = d.startedAt else { return 0 }
        return max(0, now.timeIntervalSince(s)) * tokensPerSecondEstimate
    }

    /// 1 right after activity, halving every `activityHalfLife` seconds.
    public static func activity(_ d: SkylineInput, now: Date) -> Double {
        guard let last = d.lastActivity else { return d.status == .working ? 0.5 : 0 }
        let dt = max(0, now.timeIntervalSince(last))
        return pow(0.5, dt / activityHalfLife)
    }

    /// Log-scaled height in `minHeightFraction...1`, so one huge droid doesn't flatten the rest.
    public static func heightFraction(work: Double, maxWork: Double) -> Double {
        guard maxWork > 0 else { return minHeightFraction }
        let f = log1p(max(0, work)) / log1p(maxWork)
        return minHeightFraction + (1 - minHeightFraction) * min(1, max(0, f))
    }

    /// Log-scaled height spread across the city's own range (smallest tower at `minHeightFraction`,
    /// largest at 1), so a city of similar-sized droids still shows a varied skyline.
    public static func heightFraction(work: Double, minWork: Double, maxWork: Double) -> Double {
        let lo = log1p(max(0, minWork)), hi = log1p(max(0, maxWork))
        guard hi - lo > 0.05 else { return heightFraction(work: work, maxWork: maxWork) }
        let f = (log1p(max(0, work)) - lo) / (hi - lo)
        return minHeightFraction + (1 - minHeightFraction) * min(1, max(0, f))
    }

    /// Oldest droids stand on the left ("old town"); new construction goes up on the right.
    public static func ordered(_ inputs: [SkylineInput]) -> [SkylineInput] {
        inputs.sorted { a, b in
            switch (a.startedAt, b.startedAt) {
            case let (x?, y?) where x != y: return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.id < b.id
            }
        }
    }

    /// Number of rows (streets) that keeps each lot closest to the target tall-and-thin aspect.
    public static func rowCount(count: Int, size: CGSize, metrics: SkylineMetrics) -> Int {
        guard count > 0, size.width > 0, size.height > 0 else { return 1 }
        var best = 1
        var bestScore = CGFloat.infinity
        for r in 1...count {
            let perRow = Int((Double(count) / Double(r)).rounded(.up))
            let rowH = (size.height - metrics.rowGap * CGFloat(r - 1)) / CGFloat(r)
            if r > 1 && rowH < metrics.minRowHeight { break }
            let cw = size.width / CGFloat(perRow)
            let score = abs(log((rowH / cw) / metrics.targetAspect))
            if score < bestScore {
                bestScore = score
                best = r
            }
        }
        return best
    }

    // MARK: Scene

    public static func scene(_ inputs: [SkylineInput], in rect: CGRect, now: Date,
                             metrics: SkylineMetrics, rows forcedRows: Int? = nil) -> SkylineScene {
        guard !inputs.isEmpty, rect.width > 1, rect.height > 1 else {
            return SkylineScene(buildings: [], rows: [], metrics: metrics)
        }
        let list = ordered(inputs)
        let n = list.count
        let rowsN = max(1, min(n, forcedRows ?? rowCount(count: n, size: rect.size, metrics: metrics)))
        let perRow = Int((Double(n) / Double(rowsN)).rounded(.up))
        let rowH = (rect.height - metrics.rowGap * CGFloat(rowsN - 1)) / CGFloat(rowsN)
        let works = list.map { work($0, now: now) }
        let maxWork = works.max() ?? 0
        let minWork = works.min() ?? 0
        var ranks = [Int](repeating: 0, count: n)
        for (r, i) in works.indices.sorted(by: { (works[$0], $0) < (works[$1], $1) }).enumerated() { ranks[i] = r }

        var rows: [SkylineRow] = []
        for r in 0..<rowsN {
            let top = rect.minY + CGFloat(r) * (rowH + metrics.rowGap)
            rows.append(SkylineRow(index: r, top: top, ground: top + rowH, minX: rect.minX, maxX: rect.maxX))
        }

        var out: [SkylineBuilding] = []
        out.reserveCapacity(n)
        for (i, d) in list.enumerated() {
            let r = i / perRow
            let col = i % perRow
            let inRow = min(perRow, n - r * perRow)
            let row = rows[r]
            // Centre a short last row so the street doesn't look half-built.
            let cellW = rect.width / CGFloat(perRow)
            let rowOffset = (CGFloat(perRow - inRow) * cellW) / 2
            let lot = CGRect(x: rect.minX + rowOffset + CGFloat(col) * cellW, y: row.top, width: cellW, height: rowH)

            let h0 = hash01(d.id, 1)
            let gap = min(metrics.gap, cellW * 0.25)
            let widthJitter = 0.78 + 0.22 * h0
            let bodyW = max(1, (cellW - gap) * CGFloat(widthJitter))
            // Half log-scale, half rank: keeps big gaps visible without one outlier flattening the rest.
            let logF = heightFraction(work: works[i], minWork: minWork, maxWork: maxWork)
            let rankF = n > 1 ? minHeightFraction + (1 - minHeightFraction) * Double(ranks[i]) / Double(n - 1) : 1
            let hf = (logF + rankF) / 2
            let usable = max(1, rowH - metrics.headroom)
            let bodyH = max(metrics.pitch * 1.5, usable * CGFloat(hf))
            let body = CGRect(x: lot.midX - bodyW / 2, y: row.ground - bodyH, width: bodyW, height: bodyH)

            let roofPick = Int(hash01(d.id, 2) * Double(SkylineRoof.allCases.count))
            var roof = SkylineRoof(rawValue: min(roofPick, SkylineRoof.allCases.count - 1)) ?? .flat
            if (roof == .spire || roof == .setback) && hf < 0.45 { roof = .flat }

            let g = grid(for: body, metrics: metrics)
            let p = d.progress.map { min(1, max(0, $0)) }
            let built: Int
            if let p, d.status == .working || d.status == .waiting {
                built = max(1, Int((Double(g.floors) * p).rounded()))
            } else {
                built = g.floors
            }
            let crane = d.status == .working && p != nil && (p ?? 1) < 0.999 && bodyW >= 6
            out.append(SkylineBuilding(
                id: d.id, index: i, row: r, status: d.status, lot: lot, body: body, roof: roof,
                heightFraction: hf, floors: g.floors, bays: g.bays, builtFloors: min(built, g.floors),
                hasCrane: crane, hasBeacon: d.status == .waiting,
                activity: activity(d, now: now), work: works[i]))
        }
        return SkylineScene(buildings: out, rows: rows, metrics: metrics)
    }

    // MARK: Windows

    public static func grid(for body: CGRect, metrics: SkylineMetrics) -> (floors: Int, bays: Int) {
        let inset = metrics.window
        let floors = max(0, Int(((body.height - inset * 2 + metrics.window) / metrics.pitch).rounded(.down)))
        let bays = max(0, Int(((body.width - inset * 2 + metrics.window) / metrics.pitch).rounded(.down)))
        return (floors, bays)
    }

    /// Window rect; floor 0 is at street level.
    public static func windowRect(_ b: SkylineBuilding, floor: Int, bay: Int, metrics: SkylineMetrics) -> CGRect {
        let w = metrics.window
        let gridW = CGFloat(b.bays) * metrics.pitch - w
        let x0 = b.body.midX - gridW / 2
        let y = b.body.maxY - w * 2 - CGFloat(floor) * metrics.pitch
        return CGRect(x: x0 + CGFloat(bay) * metrics.pitch, y: y, width: w, height: w)
    }

    /// Share of windows lit for a status and recent activity.
    public static func litFraction(_ status: SkylineStatus, activity: Double) -> Double {
        let a = min(1, max(0, activity))
        switch status {
        case .working: return 0.3 + 0.5 * a
        case .waiting: return 0.4
        case .idle: return 0.06 + 0.2 * a
        case .error: return 0.3
        case .done: return 0.04
        }
    }

    /// Whether a window is lit at `phase` seconds. Working towers re-roll each window on its own slow
    /// clock, so a few lights change at a time rather than all at once.
    public static func window(_ b: SkylineBuilding, floor: Int, bay: Int, phase: Double, animated: Bool) -> SkylineWindow {
        if floor >= b.builtFloors { return .scaffold }
        let k = floor &* 131 &+ bay
        let frac = litFraction(b.status, activity: b.activity)
        var v = hash01(b.id, 1000 &+ k)
        if animated && b.status == .working {
            let period = 3.0 + 4.0 * hash01(b.id, 5000 &+ k)
            let epoch = Int((phase / period + hash01(b.id, 9000 &+ k)).rounded(.down))
            v = hash01(b.id, 1000 &+ k, epoch)
        }
        guard v < frac else { return .dark }
        if b.status == .error && hash01(b.id, 7000 &+ k) < 0.4 { return .alert }
        return .lit
    }

    /// Waiting beacons blink slowly, each on its own offset so a row of them doesn't pulse in sync.
    public static func beaconOn(id: String, phase: Double, animated: Bool) -> Bool {
        guard animated else { return true }
        let period = 1.6
        let t = (phase / period + hash01(id, 3)).truncatingRemainder(dividingBy: 1)
        return t < 0.55
    }

    /// Crane jib swings a little; returns an angle in radians.
    public static func craneSwing(id: String, phase: Double, animated: Bool) -> Double {
        guard animated else { return 0 }
        return 0.12 * sin(phase * 0.6 + hash01(id, 4) * 6.28)
    }

    // MARK: Interaction

    public static func hit(_ p: CGPoint, in scene: SkylineScene) -> String? {
        scene.buildings.first { $0.lot.contains(p) }?.id
    }

    // MARK: Sky

    /// Deterministic star field for a rect, independent of droids.
    public static func stars(in rect: CGRect, density: Double = 0.0012, seed: String = "skyline") -> [CGPoint] {
        guard rect.width > 0, rect.height > 0 else { return [] }
        let count = min(160, Int(Double(rect.width * rect.height) * density))
        return (0..<count).map { i in
            CGPoint(x: rect.minX + rect.width * CGFloat(hash01(seed, i, 1)),
                    y: rect.minY + rect.height * CGFloat(hash01(seed, i, 2)))
        }
    }

    /// Share of droids done; drawn as the moon's lit part.
    public static func moonFill(_ inputs: [SkylineInput]) -> Double {
        guard !inputs.isEmpty else { return 0 }
        return Double(inputs.filter { $0.status == .done }.count) / Double(inputs.count)
    }

    // MARK: Labels

    public static func tokens(_ v: Double) -> String {
        switch v {
        case ..<1_000: return "\(Int(v))"
        case ..<1_000_000: return trim(v / 1_000) + "k"
        default: return trim(v / 1_000_000) + "M"
        }
    }

    public static func age(from start: Date?, now: Date) -> String {
        guard let start else { return "–" }
        let s = max(0, Int(now.timeIntervalSince(start)))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86_400 { return "\(s / 3600)h" }
        return "\(s / 86_400)d"
    }

    private static func trim(_ v: Double) -> String {
        v < 10 ? String(format: "%.1f", v) : String(Int(v.rounded()))
    }

    // MARK: Hashing

    /// Stable FNV-1a hash mapped to 0..<1. Swift's `Hasher` is seeded per process, so it can't be used here.
    public static func hash01(_ s: String, _ a: Int, _ b: Int = 0) -> Double {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in s.utf8 {
            h ^= UInt64(byte)
            h = h &* 0x100_0000_01b3
        }
        for v in [a, b] {
            var x = UInt64(bitPattern: Int64(v))
            for _ in 0..<8 {
                h ^= x & 0xff
                h = h &* 0x100_0000_01b3
                x >>= 8
            }
        }
        h ^= h >> 33
        h = h &* 0xff51_afd7_ed55_8ccd
        h ^= h >> 33
        return Double(h >> 11) / Double(1 << 53)
    }
}
