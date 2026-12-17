import Foundation

/// Pure logic for the Subway view.
///
/// What everything on screen means:
/// - A line is a workstream, named in full; droids without one ride the "Unassigned" line.
/// - A train is a droid. Stations run left to right in the order a droid passes them: WORKING, REVIEW (its
///   turn ended and it is idle until you look or prompt it) and DONE (finished or archived). Where a train
///   stands is how far that droid has got. Trains at a station line up from it towards the next one, the
///   longest-running nearest the next station.
/// - A droid waiting on you, or one that failed, is held on the track before REVIEW: orange for waiting, red
///   for failed. Those two are the only service alerts, and each is named under its line.
/// - Lines with something working, held or failed are drawn as track, most urgent first, then busiest. Lines
///   with only REVIEW and DONE droids fold to one quiet row each.
/// - Nothing moves on a timer. Trains slide to their new place when a droid changes stage.
public enum SubwayLayout {
    public static let unassigned = "Unassigned"

    public enum Stage: Int, CaseIterable, Sendable {
        case working, review, done

        public var label: String {
            switch self {
            case .working: return "WORKING"
            case .review: return "REVIEW"
            case .done: return "DONE"
            }
        }
    }

    /// Where a droid is on its line: at a station, or held on the track before REVIEW.
    public enum Place: Equatable, Sendable {
        case station(Stage)
        case held

        public init(_ s: ModeStatus) {
            switch s {
            case .working: self = .station(.working)
            case .waiting, .error: self = .held
            case .idle: self = .station(.review)
            case .done: self = .station(.done)
            }
        }
    }

    public struct Line: Equatable, Sendable {
        /// The workstream, or nil for the unassigned line.
        public let workstream: String?
        /// Members, longest-running first.
        public let droids: [ModeDroid]

        public init(workstream: String?, droids: [ModeDroid]) { self.workstream = workstream; self.droids = droids }

        public var name: String { workstream ?? SubwayLayout.unassigned }
        public var id: String { workstream.map { "ws:" + $0 } ?? "unassigned" }
        /// Waiting droids first, then failed ones, longest-held first.
        public var alerts: [ModeDroid] {
            droids.filter { $0.status == .waiting || $0.status == .error }.sorted {
                $0.status.urgency != $1.status.urgency ? $0.status.urgency < $1.status.urgency
                    : ($0.lastActivity ?? .distantPast) < ($1.lastActivity ?? .distantPast)
            }
        }
        /// Nothing working, held or failed.
        public var isQuiet: Bool { droids.allSatisfy { $0.status == .idle || $0.status == .done } }
        public func count(_ stage: Stage) -> Int { droids.filter { Place($0.status) == .station(stage) }.count }
    }

    /// One line per workstream plus one for droids without a workstream: lines with a waiting droid, then a
    /// failed one, then the most working droids; ties by name with Unassigned last. Quiet lines come last.
    public static func lines(_ droids: [ModeDroid]) -> [Line] {
        let groups = Dictionary(grouping: droids) { $0.workstream }
        let lines = groups.map { ws, members in
            Line(workstream: ws, droids: members.sorted {
                let a = $0.startedAt ?? .distantFuture, b = $1.startedAt ?? .distantFuture
                return a == b ? $0.id < $1.id : a < b
            })
        }
        func rank(_ l: Line) -> (Int, Int, Int, Int) {
            let waiting = l.droids.contains { $0.status == .waiting } ? 0 : 1
            let failed = l.droids.contains { $0.status == .error } ? 0 : 1
            return (l.isQuiet ? 1 : 0, waiting, failed, -l.count(.working))
        }
        return lines.sorted { a, b in
            let ra = rank(a), rb = rank(b)
            if ra != rb { return ra < rb }
            if (a.workstream == nil) != (b.workstream == nil) { return b.workstream == nil }
            return a.name.lowercased() < b.name.lowercased()
        }
    }

    // MARK: Track

    public struct Train: Equatable, Sendable {
        public let id: String
        public let place: Place
        public let x: Double
    }

    /// "+N" for trains that didn't fit, centred at `x`.
    public struct Overflow: Equatable, Sendable {
        public let place: Place
        public let x: Double
        public let count: Int
    }

    public struct Track: Equatable, Sendable {
        public let width: Double
        /// Station positions along the track, left to right.
        public let stations: [Stage: Double]
        public let trains: [Train]
        public let overflow: [Overflow]
    }

    /// Station positions for a track `width` wide: WORKING at the left end, REVIEW just past the middle, DONE
    /// at the right end.
    public static func stations(width: Double) -> [Stage: Double] {
        [.working: 0, .review: (width * 0.6).rounded(), .done: width]
    }

    /// Where `droids` (in `Line.droids` order) stand on a track `width` wide, every train `pitch` apart. Working
    /// trains run right from WORKING and held ones stop left of REVIEW; REVIEW trains run right from REVIEW and
    /// DONE ones stop left of DONE. When a stretch is too short, held trains keep their places first, and the
    /// rest show as many as fit and a "+N" that takes two slots.
    public static func track(_ droids: [ModeDroid], width: Double, pitch: Double) -> Track {
        let st = stations(width: width)
        let w = st[.working]!, r = st[.review]!, d = st[.done]!
        func at(_ p: Place) -> [ModeDroid] { droids.filter { Place($0.status) == p } }
        var trains: [Train] = [], overflow: [Overflow] = []

        /// Lays `left` out from `lo` rightwards and `right` from `hi` leftwards within `lo...hi`.
        func span(lo: Double, hi: Double, left: [ModeDroid], lp: Place, right: [ModeDroid], rp: Place, rightFirst: Bool) {
            let slots = max(0, Int(((hi - lo) / pitch).rounded(.down)) + 1)
            var nl = left.count, nr = right.count
            if nl + nr > slots {
                if rightFirst {
                    nr = min(nr, slots)
                    nl = fit(nl, in: slots - nr)
                } else {
                    // Shared by head count, each side keeping room for at least one car and its "+N".
                    let floorL = nl > 0 ? min(3, slots) : 0, floorR = nr > 0 ? min(3, slots - floorL) : 0
                    let shareL = Int((Double(slots) * Double(nl) / Double(nl + nr)).rounded())
                    nl = fit(nl, in: min(max(shareL, floorL), slots - floorR))
                    nr = fit(nr, in: slots - slotsUsed(nl, of: left.count))
                }
            }
            // Longest-running nearest the next station: the first `nl` of `left` fill rightwards, reversed.
            let shownL = Array(left.prefix(nl))
            for (k, t) in shownL.reversed().enumerated() { trains.append(Train(id: t.id, place: lp, x: lo + Double(k) * pitch)) }
            if left.count > nl {
                overflow.append(Overflow(place: lp, x: lo + (Double(nl) + 0.5) * pitch, count: left.count - nl))
            }
            let shownR = Array(right.prefix(nr))
            for (k, t) in shownR.enumerated() { trains.append(Train(id: t.id, place: rp, x: hi - Double(k) * pitch)) }
            if right.count > nr {
                overflow.append(Overflow(place: rp, x: hi - (Double(nr) + 0.5) * pitch, count: right.count - nr))
            }
        }
        let half = pitch / 2
        span(lo: w + half, hi: r - pitch, left: at(.station(.working)), lp: .station(.working),
             right: at(.held), rp: .held, rightFirst: true)
        span(lo: r + pitch, hi: d - half, left: at(.station(.review)), lp: .station(.review),
             right: at(.station(.done)), rp: .station(.done), rightFirst: false)
        return Track(width: width, stations: st, trains: trains, overflow: overflow)
    }

    /// How many of `n` trains to draw in `slots`: all when they fit, otherwise leave two slots for "+N".
    static func fit(_ n: Int, in slots: Int) -> Int { n <= slots ? n : max(0, slots - 2) }
    static func slotsUsed(_ shown: Int, of total: Int) -> Int { shown + (total > shown ? 2 : 0) }
}
