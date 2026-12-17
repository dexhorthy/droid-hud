import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths for the Overworld view.
///
/// What the map means:
/// - Each workstream is a region: one band across the map, taller when it holds more droids.
/// - Each region has one road. A droid's distance along the road is how long it has been on the job
///   (from `startedAt` to now, or to its last activity once it stopped), on a log scale from one minute to two days.
/// - Colour is state: working green, idle grey, error red, and orange only for droids that need you.
/// - Finished droids leave the road and are counted at the keep at the road's end.
/// - Motion: a droid steps to its new place when the data changes. Nothing loops.
public enum OverworldLayout {
    /// Region for droids with no workstream.
    public static let unassignedName = "Unassigned"
    /// The road runs from one minute to two days on the job.
    public static let roadStart: TimeInterval = 60
    public static let roadEnd: TimeInterval = 2 * 86_400
    /// Marks along every road, with the label printed once under the map.
    public static let milestones: [(seconds: TimeInterval, label: String)] = [(600, "10m"), (3_600, "1h"), (6 * 3_600, "6h"), (86_400, "1d")]

    // MARK: Regions

    public struct Region: Equatable, Sendable {
        public let name: String
        public let droids: [ModeDroid]
        public var isUnassigned: Bool { name == OverworldLayout.unassignedName }
        public func count(_ s: ModeStatus) -> Int { droids.filter { $0.status == s }.count }
        /// Droids on the road: everyone but the finished ones.
        public var travellers: [ModeDroid] { droids.filter { $0.status != .done } }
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

    /// Band heights for the regions, top to bottom, and how many fit. Every shown band gets `minBand`;
    /// the rest of the height goes to bands in proportion to their droid count, up to each band's cap
    /// (`caps[i]`, what its road needs), so leftover height stays empty below the map instead of padding bands.
    public static func bands(_ regions: [Region], height: CGFloat, minBand: CGFloat, caps: [CGFloat], gap: CGFloat) -> [CGFloat] {
        guard !regions.isEmpty, height >= minBand else { return [] }
        let shown = min(regions.count, Int((height + gap) / (minBand + gap)))
        guard shown > 0 else { return [] }
        let list = regions.prefix(shown)
        var spare = height - CGFloat(shown) * minBand - CGFloat(shown - 1) * gap
        var heights = Array(repeating: minBand, count: shown)
        // Hand out the spare height by weight, re-spreading what a capped band could not take.
        let cap = { (i: Int) in max(minBand, i < caps.count ? caps[i] : minBand) }
        var open = Set((0..<shown).filter { cap($0) > minBand })
        while spare > 0.5, !open.isEmpty {
            let weight = open.reduce(0) { $0 + max(1, list[list.startIndex + $1].droids.count) }
            var used: CGFloat = 0
            for i in open {
                let share = spare * CGFloat(max(1, list[list.startIndex + i].droids.count)) / CGFloat(weight)
                let take = min(share, cap(i) - heights[i])
                heights[i] += take; used += take
                if heights[i] >= cap(i) - 0.01 { open.remove(i) }
            }
            spare -= used
            if used < 0.5 { break }
        }
        return heights
    }

    // MARK: The road

    /// How far along the road a droid is, 0...1: its time on the job on a log scale. Nil for finished droids.
    public static func distance(_ d: ModeDroid, now: Date) -> Double? {
        guard d.status != .done else { return nil }
        guard let start = d.startedAt else { return 0 }
        let stillGoing = d.status == .working || d.status == .waiting
        let end = stillGoing ? now : min(now, d.lastActivity ?? now)
        return fraction(seconds: end.timeIntervalSince(start))
    }

    /// Where `seconds` on the job falls along the road, 0...1.
    public static func fraction(seconds: TimeInterval) -> Double {
        let s = min(max(seconds, roadStart), roadEnd)
        return log(s / roadStart) / log(roadEnd / roadStart)
    }

    public struct Figure: Equatable, Sendable {
        public let id: String
        public let status: ModeStatus
        /// 0...1 along the road.
        public let along: Double
        /// 0 stands on the road; higher lanes stand above it.
        public let lane: Int
    }

    /// Droids that found no free lane, counted as "+n" above the stack they would have joined.
    public struct Crowd: Equatable, Sendable {
        public let along: Double
        public let count: Int
        public let statuses: [ModeStatus]
    }

    public struct Road: Equatable, Sendable {
        public var figures: [Figure] = []
        public var crowds: [Crowd] = []
        /// Lanes in use, for sizing the band.
        public var lanesUsed: Int { (figures.map(\.lane).max() ?? -1) + 1 }
    }

    /// Lanes a band needs at most; more droids on one stretch become a "+n" crowd.
    public static let maxLanes = 3

    /// Figures for a region's travellers. A figure takes the lowest lane where it does not touch another
    /// (`minGap` of road length apart); when every lane is taken it joins a "+n" crowd at that spot.
    /// Droids that need you go first so they are always drawn.
    public static func road(_ region: Region, now: Date, roadLength: CGFloat, lanes: Int, minGap: CGFloat) -> Road {
        let lanes = max(1, lanes)
        let items = region.travellers.compactMap { d in distance(d, now: now).map { (d, $0) } }
            .sorted { a, b in
                if (a.0.status == .waiting) != (b.0.status == .waiting) { return a.0.status == .waiting }
                return a.1 != b.1 ? a.1 < b.1 : a.0.id < b.0.id
            }
        var placed: [[CGFloat]] = Array(repeating: [], count: lanes)
        var out = Road()
        var crowds: [(x: CGFloat, along: Double, statuses: [ModeStatus])] = []
        for (d, f) in items {
            let x = CGFloat(f) * roadLength
            if let lane = (0..<lanes).first(where: { l in placed[l].allSatisfy { abs($0 - x) >= minGap } }) {
                placed[lane].append(x)
                out.figures.append(Figure(id: d.id, status: d.status, along: f, lane: lane))
            } else if let i = crowds.firstIndex(where: { abs($0.x - x) < minGap }) {
                crowds[i].statuses.append(d.status)
            } else {
                // Sit the crowd on the top-lane figure it overflows from.
                let top = placed[lanes - 1].min { abs($0 - x) < abs($1 - x) } ?? x
                crowds.append((top, Double(top / max(roadLength, 1)), [d.status]))
            }
        }
        out.crowds = crowds.map { Crowd(along: $0.along, count: $0.statuses.count, statuses: $0.statuses) }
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
