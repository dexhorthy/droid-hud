import Foundation
#if canImport(CoreGraphics)
import CoreGraphics // CGPoint/CGSize Equatable conformances live here on Apple platforms
#endif

/// The four stations every subway line runs through, in travel order.
public enum SubwayStage: Int, CaseIterable, Sendable, Comparable {
    case queued, working, review, done

    public var label: String {
        switch self {
        case .queued: return "QUEUED"
        case .working: return "WORKING"
        case .review: return "REVIEW"
        case .done: return "DONE"
        }
    }

    public static func < (a: SubwayStage, b: SubwayStage) -> Bool { a.rawValue < b.rawValue }
}

/// Which screen axis the track runs along. Horizontal maps stack lines top to bottom;
/// vertical maps (tall, narrow panels) put lines side by side and run trains downwards.
public enum SubwayAxis: Sendable { case horizontal, vertical }

public struct SubwayTrainInput: Equatable, Sendable {
    public var id: String
    public var line: String?
    public var stage: SubwayStage
    public var progress: Double?
    /// Signal fault: the droid errored. It stays where it stopped on the working segment.
    public var stalled: Bool
    public var cars: Int

    public init(id: String, line: String?, stage: SubwayStage, progress: Double? = nil,
                stalled: Bool = false, cars: Int = 1) {
        self.id = id
        self.line = line
        self.stage = stage
        self.progress = progress
        self.stalled = stalled
        self.cars = cars
    }
}

/// Insets are in track space: `along*` runs with the track, `cross*` runs across the lines.
public struct SubwayMetrics: Equatable, Sendable {
    public var axis: SubwayAxis
    public var alongStart: CGFloat
    public var alongEnd: CGFloat
    public var crossStart: CGFloat
    public var crossEnd: CGFloat
    public var minLineSpacing: CGFloat
    public var maxLineSpacing: CGFloat
    /// Extra track past the first and last stations, so terminal queues have room.
    public var overhang: CGFloat
    public var carLength: CGFloat
    public var carGap: CGFloat
    public var trainGap: CGFloat
    public var maxCars: Int

    public init(axis: SubwayAxis = .horizontal, alongStart: CGFloat = 0, alongEnd: CGFloat = 0,
                crossStart: CGFloat = 0, crossEnd: CGFloat = 0, minLineSpacing: CGFloat = 18,
                maxLineSpacing: CGFloat = 56, overhang: CGFloat = 16, carLength: CGFloat = 5,
                carGap: CGFloat = 1.5, trainGap: CGFloat = 4, maxCars: Int = 3) {
        self.axis = axis
        self.alongStart = alongStart
        self.alongEnd = alongEnd
        self.crossStart = crossStart
        self.crossEnd = crossEnd
        self.minLineSpacing = minLineSpacing
        self.maxLineSpacing = maxLineSpacing
        self.overhang = overhang
        self.carLength = carLength
        self.carGap = carGap
        self.trainGap = trainGap
        self.maxCars = maxCars
    }

    public func trainLength(cars: Int) -> CGFloat {
        let n = CGFloat(min(max(cars, 1), max(maxCars, 1)))
        return n * carLength + (n - 1) * carGap
    }

    /// Slot size on the track. Every train reserves room for the longest train so slots stay even.
    public var pitch: CGFloat { trainLength(cars: maxCars) + trainGap }
}

public struct SubwayLine: Equatable, Sendable {
    public var key: String
    public var name: String
    public var bullet: String
    public var index: Int
    public var cross: CGFloat
    public var start: CGPoint
    public var end: CGPoint
    public var trainIDs: [String]
    public var mergedLines: Int
}

public struct SubwayStation: Equatable, Sendable {
    public var stage: SubwayStage
    public var along: CGFloat
}

public struct SubwayPlacedTrain: Equatable, Sendable {
    public var id: String
    public var lineIndex: Int
    public var stage: SubwayStage
    public var along: CGFloat
    public var center: CGPoint
    public var length: CGFloat
    public var cars: Int
    public var stalled: Bool
}

/// "+N" marker for trains that did not fit in a station's platform.
public struct SubwayOverflow: Equatable, Sendable {
    public var lineIndex: Int
    public var stage: SubwayStage
    public var center: CGPoint
    public var count: Int
}

public struct SubwayMap: Equatable, Sendable {
    public var axis: SubwayAxis
    public var size: CGSize
    public var lines: [SubwayLine]
    public var stations: [SubwayStation]
    public var trains: [SubwayPlacedTrain]
    public var overflow: [SubwayOverflow]
    /// Cross coordinate span covered by lines, for drawing interchange connectors.
    public var crossRange: ClosedRange<CGFloat>

    public func point(along: CGFloat, cross: CGFloat) -> CGPoint {
        axis == .horizontal ? CGPoint(x: along, y: cross) : CGPoint(x: cross, y: along)
    }

    public func along(of p: CGPoint) -> CGFloat { axis == .horizontal ? p.x : p.y }
    public func cross(of p: CGPoint) -> CGFloat { axis == .horizontal ? p.y : p.x }

    public func station(_ stage: SubwayStage) -> CGFloat {
        stations.first { $0.stage == stage }?.along ?? 0
    }

    /// The train under `p`, measured to the train's body rather than its centre so long trains are easy to hit.
    public func hitTest(_ p: CGPoint, tolerance: CGFloat = 6) -> String? {
        var best: (id: String, d: CGFloat)?
        for t in trains {
            let dAlong = max(0, abs(along(of: p) - t.along) - t.length / 2)
            let dCross = abs(cross(of: p) - cross(of: t.center))
            let d = (dAlong * dAlong + dCross * dCross).squareRoot()
            if d <= tolerance, d < (best?.d ?? .infinity) { best = (t.id, d) }
        }
        return best?.id
    }

    /// The line whose track passes nearest to `p`, within `tolerance` across the track.
    public func lineHitTest(_ p: CGPoint, tolerance: CGFloat = 6) -> Int? {
        var best: (i: Int, d: CGFloat)?
        for l in lines {
            let a = along(of: p)
            let lo = min(along(of: l.start), along(of: l.end)), hi = max(along(of: l.start), along(of: l.end))
            guard a >= lo - tolerance, a <= hi + tolerance else { continue }
            let d = abs(cross(of: p) - l.cross)
            if d <= tolerance, d < (best?.d ?? .infinity) { best = (l.index, d) }
        }
        return best?.i
    }
}

public enum SubwayLayout {
    public static let otherLineKey = "\u{0}other"
    public static let unassignedName = "UNASSIGNED"

    /// Lays out a transit map. `trains` order is priority: when a platform overflows, earlier trains stay visible.
    /// Pass `singleLine` to run every train on one line (the strip diagram).
    public static func map(trains: [SubwayTrainInput], size: CGSize, metrics m: SubwayMetrics,
                           singleLine: String? = nil) -> SubwayMap {
        let alongTotal = m.axis == .horizontal ? size.width : size.height
        let crossTotal = m.axis == .horizontal ? size.height : size.width

        let trackLo = m.alongStart
        let trackHi = max(trackLo, alongTotal - m.alongEnd)
        let overhang = min(m.overhang, (trackHi - trackLo) / 8)
        let s0 = trackLo + overhang
        let s3 = max(s0, trackHi - overhang)
        let seg = (s3 - s0) / 3
        let stations = SubwayStage.allCases.map { SubwayStation(stage: $0, along: s0 + CGFloat($0.rawValue) * seg) }

        let crossLo = m.crossStart
        let crossAvail = max(0, crossTotal - m.crossStart - m.crossEnd)
        let maxLines = singleLine != nil ? 1 : maxLineCount(available: crossAvail, minSpacing: m.minLineSpacing)
        let groups = groupLines(trains, maxLines: maxLines, singleLine: singleLine)
        let n = max(groups.count, 1)
        let spacing: CGFloat = n == 1 ? 0 : min(m.maxLineSpacing, crossAvail / CGFloat(n - 1))
        let crossOffset = crossLo + (crossAvail - spacing * CGFloat(n - 1)) / 2

        var map = SubwayMap(axis: m.axis, size: size, lines: [], stations: stations, trains: [], overflow: [],
                            crossRange: crossOffset...(crossOffset + spacing * CGFloat(n - 1)))

        for (i, g) in groups.enumerated() {
            let c = crossOffset + spacing * CGFloat(i)
            map.lines.append(SubwayLine(key: g.key, name: g.name, bullet: g.key == otherLineKey ? "+" : bullet(i),
                                        index: i, cross: c, start: map.point(along: trackLo, cross: c),
                                        end: map.point(along: trackHi, cross: c), trainIDs: g.trains.map(\.id),
                                        mergedLines: g.merged))
            for stage in SubwayStage.allCases {
                let here = g.trains.filter { $0.stage == stage }
                guard !here.isEmpty else { continue }
                let z = zone(stage, s0: s0, seg: seg, trackLo: trackLo, trackHi: trackHi)
                let half = m.trainLength(cars: m.maxCars) / 2
                var lo = z.lowerBound + half, hi = z.upperBound - half
                if hi < lo { lo = (lo + hi) / 2; hi = lo }
                let cap = capacity(lower: lo, upper: hi, pitch: m.pitch)
                var shown = here
                var hidden = 0
                if here.count > cap {
                    // Reserve the last slot of the platform for the "+N" marker.
                    shown = Array(here.prefix(max(cap - 1, 0)))
                    hidden = here.count - shown.count
                    let badgeAlong = hi
                    hi -= m.pitch
                    map.overflow.append(SubwayOverflow(lineIndex: i, stage: stage,
                                                       center: map.point(along: badgeAlong, cross: c), count: hidden))
                }
                let sorted = shown.map { ($0, desired($0, stations: stations, seg: seg)) }
                    .sorted { $0.1 == $1.1 ? false : $0.1 < $1.1 }
                let positions = pack(desired: sorted.map(\.1), pitch: m.pitch, lower: lo, upper: hi)
                for (k, (t, _)) in sorted.enumerated() {
                    let a = positions[k]
                    map.trains.append(SubwayPlacedTrain(id: t.id, lineIndex: i, stage: stage, along: a,
                                                        center: map.point(along: a, cross: c),
                                                        length: m.trainLength(cars: t.cars),
                                                        cars: min(max(t.cars, 1), max(m.maxCars, 1)),
                                                        stalled: t.stalled))
                }
            }
        }
        return map
    }

    public static func maxLineCount(available: CGFloat, minSpacing: CGFloat) -> Int {
        guard minSpacing > 0 else { return 1 }
        return max(1, Int((available / minSpacing).rounded(.down)) + 1)
    }

    /// Where a train wants to stand. Working trains advance from WORKING toward REVIEW with their progress.
    public static func desired(_ t: SubwayTrainInput, stations: [SubwayStation], seg: CGFloat) -> CGFloat {
        let s = stations[t.stage.rawValue].along
        guard t.stage == .working else { return s }
        let p = min(max(t.progress ?? 0.1, 0), 1)
        return s + CGFloat(p) * 0.6 * seg
    }

    /// The stretch of track a stage's trains may occupy. Zones never overlap, so stations read clearly.
    public static func zone(_ stage: SubwayStage, s0: CGFloat, seg: CGFloat,
                            trackLo: CGFloat, trackHi: CGFloat) -> ClosedRange<CGFloat> {
        let s = s0 + CGFloat(stage.rawValue) * seg
        let r: (CGFloat, CGFloat)
        switch stage {
        case .queued: r = (trackLo, s + 0.42 * seg)
        case .working: r = (s - 0.30 * seg, s + 0.68 * seg)
        case .review: r = (s - 0.28 * seg, s + 0.42 * seg)
        case .done: r = (s - 0.52 * seg, trackHi)
        }
        return r.0...max(r.0, r.1)
    }

    public static func capacity(lower: CGFloat, upper: CGFloat, pitch: CGFloat) -> Int {
        guard pitch > 0 else { return Int.max }
        return max(1, Int(((upper - lower) / pitch + 1e-6).rounded(.down)) + 1)
    }

    /// Places points (sorted `desired`) at least `pitch` apart inside `lower...upper`, keeping each crowd centred on
    /// where its members want to be. If they cannot all fit, they spread evenly across the bounds.
    public static func pack(desired: [CGFloat], pitch: CGFloat, lower: CGFloat, upper: CGFloat) -> [CGFloat] {
        guard !desired.isEmpty else { return [] }
        let n = desired.count
        if CGFloat(n - 1) * pitch > upper - lower {
            if n == 1 { return [(lower + upper) / 2] }
            let step = (upper - lower) / CGFloat(n - 1)
            return (0..<n).map { lower + CGFloat($0) * step }
        }
        // Clusters of consecutive points; each starts at the mean of (desired - offset in cluster), then clamps.
        struct Cluster { var first: Int; var count: Int; var sum: CGFloat; var start: CGFloat }
        let maxStart = { (count: Int) in upper - CGFloat(count - 1) * pitch }
        var clusters: [Cluster] = []
        for (i, d) in desired.enumerated() {
            var c = Cluster(first: i, count: 1, sum: d, start: min(max(d, lower), upper))
            while let prev = clusters.last, prev.start + CGFloat(prev.count) * pitch > c.start + 1e-9 {
                clusters.removeLast()
                let sum = prev.sum + c.sum - CGFloat(c.count * prev.count) * pitch
                let count = prev.count + c.count
                c = Cluster(first: prev.first, count: count, sum: sum,
                            start: min(max(sum / CGFloat(count), lower), maxStart(count)))
            }
            clusters.append(c)
        }
        var out = [CGFloat](repeating: 0, count: n)
        for c in clusters {
            for k in 0..<c.count { out[c.first + k] = c.start + CGFloat(k) * pitch }
        }
        return out
    }

    struct Group { var key: String; var name: String; var trains: [SubwayTrainInput]; var merged: Int }

    /// Lines in alphabetical order with UNASSIGNED last. When there are more lines than fit, the busiest stay
    /// and the rest share an "OTHER" line at the end.
    static func groupLines(_ trains: [SubwayTrainInput], maxLines: Int, singleLine: String?) -> [Group] {
        if let name = singleLine {
            return [Group(key: name, name: name, trains: trains, merged: 0)]
        }
        var order: [String] = []
        var byKey: [String: [SubwayTrainInput]] = [:]
        for t in trains {
            let k = lineKey(t.line)
            if byKey[k] == nil { order.append(k) }
            byKey[k, default: []].append(t)
        }
        func sortKey(_ k: String) -> (Int, String) { (k.isEmpty ? 1 : 0, k.lowercased()) }
        var keys = order.sorted { sortKey($0) < sortKey($1) }
        var other: [SubwayTrainInput] = []
        var merged = 0
        if keys.count > maxLines {
            let keep = Set(keys.sorted {
                let a = byKey[$0]!.count, b = byKey[$1]!.count
                return a != b ? a > b : sortKey($0) < sortKey($1)
            }.prefix(max(maxLines - 1, 0)))
            // Keep priority order inside the merged line by walking the original input.
            other = trains.filter { !keep.contains(lineKey($0.line)) }
            merged = keys.count - keep.count
            keys = keys.filter(keep.contains)
        }
        var groups = keys.map { Group(key: $0, name: $0.isEmpty ? unassignedName : $0, trains: byKey[$0]!, merged: 0) }
        if !other.isEmpty {
            groups.append(Group(key: otherLineKey, name: "\(merged) MORE LINES", trains: other, merged: merged))
        }
        return groups
    }

    static func lineKey(_ s: String?) -> String { (s ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Line bullets: A–Z, then 27, 28, ...
    public static func bullet(_ index: Int) -> String {
        guard index >= 0 else { return "?" }
        if index < 26, let u = Unicode.Scalar(65 + index) { return String(Character(u)) }
        return String(index + 1)
    }

    /// Longer-running droids pull longer trains: 1 car under 15 minutes, 2 under 2 hours, then 3.
    public static func cars(startedAt: Date?, now: Date) -> Int {
        guard let s = startedAt else { return 1 }
        let age = now.timeIntervalSince(s)
        if age < 15 * 60 { return 1 }
        if age < 2 * 3600 { return 2 }
        return 3
    }

    /// Discrete opacity for how recently a droid did something: 1.0, 0.7, then 0.45.
    public static func freshness(lastActivity: Date?, now: Date) -> Double {
        guard let a = lastActivity else { return 1 }
        let age = now.timeIntervalSince(a)
        if age < 10 * 60 { return 1 }
        if age < 60 * 60 { return 0.7 }
        return 0.45
    }

    public static func ageLabel(since date: Date?, now: Date) -> String {
        guard let d = date else { return "—" }
        let s = max(0, now.timeIntervalSince(d))
        if s < 60 { return "NOW" }
        if s < 3600 { return "\(Int(s / 60))M" }
        if s < 48 * 3600 { return "\(Int(s / 3600))H" }
        return "\(Int(s / 86400))D"
    }

    /// Phase 0..<1 of the "service running" hairline. One trip every `period` seconds.
    public static func servicePhase(now: Date, period: Double = 2.8) -> Double {
        guard period > 0 else { return 0 }
        let t = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period)
        return (t < 0 ? t + period : t) / period
    }
}
