import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths for the Overworld view. The mapping itself is written in `OverworldMode.swift`.
public enum OverworldLayout {
    /// Region for droids with no workstream.
    public static let unassignedName = "Unassigned"
    /// The road runs from one minute to two days on the job.
    public static let roadStart: TimeInterval = 60
    public static let roadEnd: TimeInterval = 2 * 86_400
    /// Marks along every road, with the label printed once under the map.
    public static let milestones: [(seconds: TimeInterval, label: String)] = [(600, "10m"), (3_600, "1h"), (6 * 3_600, "6h"), (86_400, "1d")]
    /// At most this many figures stand at one spot; more than this become a party.
    public static let maxStack = 3

    // MARK: Regions

    public struct Region: Equatable, Sendable {
        public let name: String
        public let droids: [ModeDroid]
        public var isUnassigned: Bool { name == OverworldLayout.unassignedName }
        public func count(_ s: ModeStatus) -> Int { droids.filter { $0.status == s }.count }
    }

    /// Regions by workstream: the ones that need you first, then errors, then size, then name.
    public static func regions(_ droids: [ModeDroid]) -> [Region] {
        let groups = Dictionary(grouping: droids) { d -> String in
            let w = d.workstream?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return w.isEmpty ? unassignedName : w
        }
        return groups.map { Region(name: $0.key, droids: $0.value.sorted { $0.id < $1.id }) }.sorted { a, b in
            let k1 = (a.count(.waiting), a.count(.error), a.droids.count), k2 = (b.count(.waiting), b.count(.error), b.droids.count)
            if k1 != k2 { return k1 > k2 }
            if a.isUnassigned != b.isUnassigned { return !a.isUnassigned }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    // MARK: Bands

    /// Band heights for the regions, top to bottom, as many as fit. Band i gets at least `mins[i]` (or `minBand`);
    /// the rest of the height goes to bands in proportion to their droid count, up to each band's cap
    /// (`caps[i]`, what its road needs), so leftover height stays empty below the map instead of padding bands.
    public static func bands(_ regions: [Region], height: CGFloat, minBand: CGFloat, mins: [CGFloat] = [], caps: [CGFloat],
                             gap: CGFloat) -> [CGFloat] {
        let floor = { (i: Int) in max(minBand, i < mins.count ? mins[i] : minBand) }
        var shown = 0, used: CGFloat = 0
        while shown < regions.count {
            let next = used + (shown > 0 ? gap : 0) + floor(shown)
            if next > height + 0.01 { break }
            used = next; shown += 1
        }
        guard shown > 0 else { return [] }
        let list = Array(regions.prefix(shown))
        var spare = height - used
        var heights = (0..<shown).map(floor)
        let limits = (0..<shown).map { max(floor($0), $0 < caps.count ? caps[$0] : 0) }
        let cap = { (i: Int) in limits[i] }
        // Hand out the spare height by weight, re-spreading what a capped band could not take.
        var open = Set((0..<shown).filter { cap($0) > heights[$0] })
        while spare > 0.5, !open.isEmpty {
            let weight = open.reduce(0) { $0 + max(1, list[$1].droids.count) }
            var given: CGFloat = 0
            for i in open {
                let share = spare * CGFloat(max(1, list[i].droids.count)) / CGFloat(weight)
                let take = min(share, cap(i) - heights[i])
                heights[i] += take; given += take
                if heights[i] >= cap(i) - 0.01 { open.remove(i) }
            }
            spare -= given
            if given < 0.5 { break }
        }
        return heights
    }

    // MARK: The road

    /// Where `seconds` on the job falls along the road, 0...1.
    public static func fraction(seconds: TimeInterval) -> Double {
        let s = min(max(seconds, roadStart), roadEnd)
        return log(s / roadStart) / log(roadEnd / roadStart)
    }

    /// How far along the road a droid is, 0...1. Working and waiting droids walk it (start to now); an errored
    /// droid fell where it last did something. Idle and finished droids are off the road (nil).
    public static func distance(_ d: ModeDroid, now: Date) -> Double? {
        switch d.status {
        case .idle, .done: return nil
        case .working, .waiting:
            guard let start = d.startedAt else { return 0 }
            return fraction(seconds: now.timeIntervalSince(start))
        case .error:
            guard let start = d.startedAt else { return 0 }
            return fraction(seconds: min(now, d.lastActivity ?? now).timeIntervalSince(start))
        }
    }

    /// A droid standing on the road.
    public struct Figure: Equatable, Sendable {
        public let id: String
        public let status: ModeStatus
        /// 0...1 along the road.
        public let along: Double
        /// 0 stands on the road; higher lanes stand above it.
        public let lane: Int
    }

    /// More than `maxStack` droids at one spot, drawn as one party with the total.
    public struct Party: Equatable, Sendable {
        public let ids: [String]
        public let along: Double
        public let needsYou: Bool
        public var count: Int { ids.count }
    }

    /// An errored droid: a ruin on the road where it fell.
    public struct Ruin: Equatable, Sendable {
        public let id: String
        public let along: Double
    }

    public struct Road: Equatable, Sendable {
        public var figures: [Figure] = []
        public var parties: [Party] = []
        public var ruins: [Ruin] = []
        public var idle = 0
        public var done = 0
        /// Lanes in use, for sizing the band.
        public var lanesUsed: Int { max(parties.isEmpty && ruins.isEmpty ? 0 : 1, (figures.map(\.lane).max() ?? -1) + 1) }
    }

    /// A region's road. Walkers within `minGap` of road length of the first walker of a spot share it: up to
    /// `maxStack` of them stack in lanes (needs-you lowest), more become one party.
    public static func road(_ region: Region, now: Date, roadLength: CGFloat, minGap: CGFloat) -> Road {
        var out = Road()
        out.idle = region.count(.idle)
        out.done = region.count(.done)
        out.ruins = region.droids.filter { $0.status == .error }
            .compactMap { d in distance(d, now: now).map { Ruin(id: d.id, along: $0) } }
            .sorted { $0.along < $1.along }
        var walkers: [(ModeDroid, Double)] = []
        for d in region.droids where d.status == .working || d.status == .waiting {
            if let a = distance(d, now: now) { walkers.append((d, a)) }
        }
        walkers.sort { a, b in a.1 != b.1 ? a.1 < b.1 : a.0.id < b.0.id }
        var spots: [[(ModeDroid, Double)]] = []
        for w in walkers {
            if let first = spots.last?.first, CGFloat(w.1 - first.1) * roadLength < minGap {
                spots[spots.count - 1].append(w)
            } else {
                spots.append([w])
            }
        }
        for spot in spots {
            if spot.count > maxStack {
                let mid = spot.map(\.1).reduce(0, +) / Double(spot.count)
                out.parties.append(Party(ids: spot.map(\.0.id), along: mid, needsYou: spot.contains { $0.0.status == .waiting }))
            } else {
                let rank = { (w: (ModeDroid, Double)) -> Int in w.0.status == .waiting ? 0 : 1 }
                let ordered = spot.sorted { a, b in rank(a) != rank(b) ? rank(a) < rank(b) : a.1 < b.1 }
                for (lane, w) in ordered.enumerated() {
                    out.figures.append(Figure(id: w.0.id, status: w.0.status, along: w.1, lane: lane))
                }
            }
        }
        return out
    }

    /// The droid a region's caption names: someone who needs you, else an error, else the latest activity.
    public static func focus(_ region: Region) -> ModeDroid? {
        let order: [ModeStatus] = [.waiting, .error, .working, .done, .idle]
        for s in order {
            let ds = region.droids.filter { $0.status == s }
            if let d = ds.max(by: { ($0.lastActivity ?? .distantPast) < ($1.lastActivity ?? .distantPast) }) { return d }
        }
        return nil
    }

    /// Keep height in steps: one per five finished droids, one to three. Zero draws no keep.
    public static func keepSteps(done: Int) -> Int { done <= 0 ? 0 : min(3, 1 + (done - 1) / 5) }

    // MARK: Titles

    /// `title` without a "Prefix: " that at least one other title in `peers` shares, so
    /// "Mac views: Radar, RTS" reads "Radar, RTS" inside a region full of "Mac views: …".
    public static func shortTitle(_ title: String, among peers: [String]) -> String {
        guard let r = title.range(of: ": ") else { return title }
        let prefix = title[..<r.upperBound]
        let rest = title[r.upperBound...].trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty, peers.filter({ $0.hasPrefix(prefix) }).count >= 2 else { return title }
        return rest
    }

    // MARK: Hit testing

    /// Nearest point within `radius`.
    public static func hitTest(_ points: [CGPoint], at location: CGPoint, radius: CGFloat) -> Int? {
        var best: Int?, bestD = Double(radius)
        for (i, p) in points.enumerated() {
            let d = Double(hypot(p.x - location.x, p.y - location.y))
            if d <= bestD { best = i; bestD = d }
        }
        return best
    }
}
