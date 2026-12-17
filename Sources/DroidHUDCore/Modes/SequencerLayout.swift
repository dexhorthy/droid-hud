import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pure maths for the Sequencer HUD view: each droid is a track, its activity becomes a looping pattern of
/// notes on a step grid, and a playhead sweeps across. Foundation only, so it builds and tests on Linux.

public enum SequencerStatus: String, CaseIterable, Sendable {
    case waiting, error, working, idle, done

    /// Top-to-bottom order of tracks and of grouped lanes: what needs you first, finished work last.
    public var rank: Int {
        switch self {
        case .waiting: return 0
        case .error: return 1
        case .working: return 2
        case .idle: return 3
        case .done: return 4
        }
    }

    /// Short mono label used for grouped lanes, in drum-machine style.
    public var laneLabel: String {
        switch self {
        case .waiting: return "CUE"
        case .error: return "ERR"
        case .working: return "RUN"
        case .idle: return "IDL"
        case .done: return "END"
        }
    }
}

public struct SequencerTrack: Hashable, Sendable {
    public var id: String
    public var title: String
    public var status: SequencerStatus
    public var startedAt: Date?
    public var lastActivity: Date?
    public var progress: Double?

    public init(id: String, title: String, status: SequencerStatus, startedAt: Date? = nil,
                lastActivity: Date? = nil, progress: Double? = nil) {
        self.id = id
        self.title = title
        self.status = status
        self.startedAt = startedAt
        self.lastActivity = lastActivity
        self.progress = progress
    }
}

public struct SequencerNote: Hashable, Sendable {
    public var droidID: String
    public var status: SequencerStatus
    /// Index of the row (track or lane) the note sits on.
    public var row: Int
    /// Sub-row inside a grouped lane; always 0 when each droid has its own track.
    public var voice: Int
    /// Start, in steps from the loop start.
    public var step: Double
    /// Length in steps.
    public var length: Double
    /// Loudness 0...1; drawn as opacity.
    public var velocity: Double
    /// Height inside the row 0...1, 1 at the top (or the right when the grid is vertical).
    public var pitch: Double
}

public struct SequencerRow: Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case track, lane }
    public var kind: Kind
    public var id: String
    public var label: String
    public var status: SequencerStatus
    public var droidIDs: [String]
    public var progress: Double?
    /// How many sub-rows the row is split into (grouped lanes stack several droids).
    public var voices: Int
}

public struct SequencerScene: Sendable {
    public var rows: [SequencerRow]
    public var notes: [SequencerNote]
    public var steps: Int
    /// True when there were too many droids for one track each, so they share one lane per status.
    public var grouped: Bool
    public var bpm: Double
    public var tracks: [SequencerTrack]

    public func track(id: String) -> SequencerTrack? { tracks.first { $0.id == id } }
    public func rowIndex(droidID: String) -> Int? { rows.firstIndex { $0.droidIDs.contains(droidID) } }
}

public enum SequencerAxis: Sendable { case horizontal, vertical }

public enum SequencerLayout {
    /// One step is an eighth note, so a bar is 8 steps.
    public static let stepsPerBar = 8
    public static let stepsPerBeat = 2
    /// Below this many points per track the view switches to one lane per status.
    public static let minTrackThickness: CGFloat = 6

    // MARK: Ordering, tempo, time

    public static func ordered(_ tracks: [SequencerTrack]) -> [SequencerTrack] {
        tracks.sorted { a, b in
            if a.status.rank != b.status.rank { return a.status.rank < b.status.rank }
            switch (a.startedAt, b.startedAt) {
            case let (x?, y?) where x != y: return x < y
            case (.some, nil): return true
            case (nil, .some): return false
            default: return a.id < b.id
            }
        }
    }

    /// The fleet's tempo: a slow 72 BPM when nothing runs, 8 BPM faster per working droid, up to 128.
    public static func bpm(working: Int) -> Double {
        72 + 8 * Double(min(max(working, 0), 7))
    }

    /// 16 steps (two bars) normally, 32 when the time axis is long enough to keep steps readable.
    public static func steps(timeAxisLength: CGFloat) -> Int {
        timeAxisLength >= 640 ? 32 : 16
    }

    /// Playhead position in steps, in `0..<steps`.
    public static func phase(at date: Date, bpm: Double, steps: Int) -> Double {
        guard steps > 0, bpm > 0 else { return 0 }
        let stepsPerSecond = bpm / 60 * Double(stepsPerBeat)
        let raw = (date.timeIntervalSinceReferenceDate * stepsPerSecond).truncatingRemainder(dividingBy: Double(steps))
        return raw < 0 ? raw + Double(steps) : raw
    }

    /// Transport readout for a playhead position, 1-based: bar and beat.
    public static func transport(phase: Double) -> (bar: Int, beat: Int) {
        let s = max(0, Int(phase.rounded(.down)))
        return (s / stepsPerBar + 1, (s % stepsPerBar) / stepsPerBeat + 1)
    }

    /// How bright a note is as the playhead passes: a sharp attack at the note start that decays over
    /// `decay` steps, holding a low floor while the note sustains, then silent. Wraps around the loop.
    public static func envelope(noteStep: Double, length: Double, playhead: Double, steps: Int,
                                decay: Double = 1.5, sustain: Double = 0.3) -> Double {
        guard steps > 0 else { return 0 }
        let n = Double(steps)
        var d = (playhead - noteStep).truncatingRemainder(dividingBy: n)
        if d < 0 { d += n }
        guard d < max(length, 0.0001) else { return 0 }
        let attack = max(0, 1 - d / max(decay, 0.0001))
        return max(attack, length > decay ? sustain : 0)
    }

    /// 1 when the droid did something in the last 30 s, fading to about 0 after 15 minutes. 0 if unknown.
    public static func recency(lastActivity: Date?, now: Date) -> Double {
        guard let last = lastActivity else { return 0 }
        let age = now.timeIntervalSince(last)
        if age <= 30 { return 1 }
        return min(1, max(0, exp(-(age - 30) / 240)))
    }

    public static func ageLabel(_ seconds: TimeInterval) -> String {
        let s = max(0, seconds)
        if s < 60 { return "<1m" }
        if s < 3600 { return "\(Int(s / 60))m" }
        if s < 86400 { return "\(Int(s / 3600))h" }
        return "\(Int(s / 86400))d"
    }

    // MARK: Patterns

    /// Stable 64-bit FNV-1a hash, so a droid keeps its rhythm across launches.
    public static func seed(_ id: String) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in id.utf8 {
            h ^= UInt64(b)
            h = h &* 0x0000_0100_0000_01b3
        }
        return h
    }

    /// Euclidean rhythm: `hits` onsets spread as evenly as possible over `steps`, rotated.
    public static func euclid(hits: Int, steps: Int, rotate: Int = 0) -> [Int] {
        guard steps > 0 else { return [] }
        let k = min(max(hits, 0), steps)
        guard k > 0 else { return [] }
        var out: [Int] = []
        for i in 0..<steps where (i * k) % steps < k {
            out.append(((i + rotate) % steps + steps) % steps)
        }
        return out.sorted()
    }

    struct Rand {
        var state: UInt64
        mutating func next() -> Double {
            state &+= 0x9e37_79b9_7f4a_7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            z ^= z >> 31
            return Double(z >> 11) / Double(1 << 53)
        }
    }

    /// One droid's notes over a 16-step pattern, before it is repeated to fill the loop.
    /// working: a Euclidean groove that gets denser with recent activity and climbs toward its progress;
    /// waiting: a hard accent on every downbeat (it needs you); error: off-beat staccato stutters;
    /// idle: one or two ghost notes; done: a single quiet held note across the whole pattern.
    public static func pattern(for track: SequencerTrack, now: Date)
        -> [(step: Double, length: Double, velocity: Double, pitch: Double)] {
        let base = 16
        let s = seed(track.id)
        var rng = Rand(state: s)
        let rotation = Int(s % UInt64(base))
        let r = recency(lastActivity: track.lastActivity, now: now)
        switch track.status {
        case .working:
            let hits = 3 + Int((5 * r).rounded())
            let onsets = euclid(hits: hits, steps: base, rotate: rotation)
            let p = track.progress.map { min(max($0, 0), 1) }
            return onsets.enumerated().map { j, step in
                let jitter = (rng.next() - 0.5) * 0.16
                let pitch: Double
                if let p {
                    pitch = 0.1 + 0.8 * p * Double(j + 1) / Double(onsets.count) + jitter
                } else {
                    pitch = 0.5 + (rng.next() - 0.5) * 0.6
                }
                let length: Double = (r < 0.35 && rng.next() < 0.4) ? min(2, Double(base - step)) : 1
                let accent = step % stepsPerBeat == 0 ? 0.08 : 0
                return (Double(step), length, min(1, 0.5 + 0.42 * r + accent), clamp01(pitch))
            }
        case .waiting:
            return stride(from: 0, to: base, by: stepsPerBar / 2).map { (Double($0), 2, 1, 0.55) }
        case .error:
            let onsets = euclid(hits: 3, steps: base / 2, rotate: rotation).map { $0 * 2 + 1 }
            return onsets.flatMap { step -> [(step: Double, length: Double, velocity: Double, pitch: Double)] in
                let hi = 0.6 + rng.next() * 0.3
                return [(Double(step), 0.5, 1, hi), (Double(step) + 0.5, 0.5, 0.85, hi - 0.35)]
            }
        case .idle:
            let hits = r > 0.05 ? 2 : 1
            return euclid(hits: hits, steps: base, rotate: rotation).map { (Double($0), 1, 0.28, 0.3) }
        case .done:
            return [(0, Double(base), 0.2, 0.25 + rng.next() * 0.5)]
        }
    }

    // MARK: Scene

    /// Builds the rows and notes. `trackAxisLength` is the room across the tracks (the grid height when
    /// time runs horizontally); when it gives each droid less than `minTrackThickness`, droids are grouped
    /// into one lane per status and stacked as sub-rows inside it.
    public static func scene(tracks input: [SequencerTrack], steps: Int, trackAxisLength: CGFloat,
                             now: Date) -> SequencerScene {
        let tracks = ordered(input)
        let working = tracks.filter { $0.status == .working }.count
        let tempo = bpm(working: working)
        let grouped = !tracks.isEmpty && trackAxisLength / CGFloat(tracks.count) < minTrackThickness
        let repeats = max(1, steps / 16)

        var rows: [SequencerRow] = []
        var notes: [SequencerNote] = []

        func emit(_ t: SequencerTrack, row: Int, voice: Int) {
            for n in pattern(for: t, now: now) {
                for k in 0..<repeats {
                    let len = t.status == .done ? Double(steps) : n.length
                    if t.status == .done && k > 0 { continue }
                    notes.append(SequencerNote(droidID: t.id, status: t.status, row: row, voice: voice,
                                               step: n.step + Double(16 * k), length: len,
                                               velocity: n.velocity, pitch: n.pitch))
                }
            }
        }

        if grouped {
            let lanes = SequencerStatus.allCases.sorted { $0.rank < $1.rank }
            let laneThickness = trackAxisLength / CGFloat(lanes.count)
            let maxVoices = max(1, Int(laneThickness / 3))
            for (i, status) in lanes.enumerated() {
                let members = tracks.filter { $0.status == status }
                let voices = max(1, min(members.count, maxVoices))
                rows.append(SequencerRow(kind: .lane, id: "lane:\(status.rawValue)", label: status.laneLabel,
                                         status: status, droidIDs: members.map(\.id), progress: nil,
                                         voices: voices))
                for (j, t) in members.enumerated() { emit(t, row: i, voice: j % voices) }
            }
        } else {
            for (i, t) in tracks.enumerated() {
                rows.append(SequencerRow(kind: .track, id: t.id, label: t.title, status: t.status,
                                         droidIDs: [t.id], progress: t.progress, voices: 1))
                emit(t, row: i, voice: 0)
            }
        }
        return SequencerScene(rows: rows, notes: notes, steps: steps, grouped: grouped, bpm: tempo,
                              tracks: tracks)
    }

    static func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
}

/// Maps the scene's steps and rows onto a rectangle. Time runs left to right (`horizontal`) or top to
/// bottom (`vertical`, for tall narrow panels, where tracks become columns).
public struct SequencerGeometry: Sendable {
    public var grid: CGRect
    public var axis: SequencerAxis
    public var steps: Int
    public var rows: Int

    public init(grid: CGRect, axis: SequencerAxis, steps: Int, rows: Int) {
        self.grid = grid
        self.axis = axis
        self.steps = max(steps, 1)
        self.rows = max(rows, 1)
    }

    public var timeLength: CGFloat { axis == .horizontal ? grid.width : grid.height }
    public var trackLength: CGFloat { axis == .horizontal ? grid.height : grid.width }
    public var stepLength: CGFloat { timeLength / CGFloat(steps) }
    public var rowThickness: CGFloat { trackLength / CGFloat(rows) }

    /// Offset along the time axis of a step position.
    public func timeOffset(_ step: Double) -> CGFloat { CGFloat(step) * stepLength }

    public func rowRect(_ i: Int) -> CGRect {
        let a = CGFloat(i) * rowThickness
        switch axis {
        case .horizontal: return CGRect(x: grid.minX, y: grid.minY + a, width: grid.width, height: rowThickness)
        case .vertical: return CGRect(x: grid.minX + a, y: grid.minY, width: rowThickness, height: grid.height)
        }
    }

    /// The line the playhead draws at `phase`, from one edge of the grid to the other.
    public func playhead(_ phase: Double) -> (CGPoint, CGPoint) {
        let o = timeOffset(phase)
        switch axis {
        case .horizontal:
            return (CGPoint(x: grid.minX + o, y: grid.minY), CGPoint(x: grid.minX + o, y: grid.maxY))
        case .vertical:
            return (CGPoint(x: grid.minX, y: grid.minY + o), CGPoint(x: grid.maxX, y: grid.minY + o))
        }
    }

    /// A note's rectangle. In roomy tracks the note is a thin bar placed by pitch (a piano roll); in thin
    /// tracks or stacked lanes it fills its band, so the rhythm stays legible.
    public func noteRect(_ n: SequencerNote, voices: Int) -> CGRect {
        let v = CGFloat(max(voices, 1))
        let band = rowThickness / v
        let inset: CGFloat = band >= 4 ? 1 : 0
        let usable = max(band - 2 * inset, 1)
        let thickness: CGFloat
        let across: CGFloat
        if voices <= 1 && usable >= 14 {
            thickness = min(max(3, usable * 0.2), 8)
            across = inset + (usable - thickness) * CGFloat(1 - min(1, max(0, n.pitch)))
        } else {
            thickness = usable
            across = inset
        }
        let gap: CGFloat = stepLength >= 6 ? 1 : 0
        let start = timeOffset(n.step) + gap / 2
        let length = max(timeOffset(n.length) - gap, 1)
        let rowStart = CGFloat(n.row) * rowThickness + CGFloat(n.voice) * band
        switch axis {
        case .horizontal:
            // Pitch 1 is the top, so `across` already measures down from the band's top.
            return CGRect(x: grid.minX + start, y: grid.minY + rowStart + across, width: length, height: thickness)
        case .vertical:
            // Pitch 1 is the right edge.
            let x = grid.minX + rowStart + (band - across - thickness)
            return CGRect(x: x, y: grid.minY + start, width: thickness, height: length)
        }
    }

    /// Row index and step position at a point, or nil outside the grid.
    public func locate(_ p: CGPoint) -> (row: Int, step: Double)? {
        guard grid.contains(p) else { return nil }
        let t = axis == .horizontal ? p.x - grid.minX : p.y - grid.minY
        let a = axis == .horizontal ? p.y - grid.minY : p.x - grid.minX
        let row = min(rows - 1, max(0, Int(a / rowThickness)))
        return (row, Double(t / stepLength))
    }
}

extension SequencerScene {
    /// The droid under a point: the whole track in track mode; in grouped lanes, the nearest note within
    /// `tolerance` points (or the lane's only droid).
    public func droid(at p: CGPoint, in g: SequencerGeometry, tolerance: CGFloat = 4) -> String? {
        guard let hit = g.locate(p), hit.row < rows.count else { return nil }
        let row = rows[hit.row]
        if !grouped || row.droidIDs.count == 1 { return row.droidIDs.first }
        var best: (String, CGFloat)?
        for n in notes where n.row == hit.row {
            let r = g.noteRect(n, voices: row.voices).insetBy(dx: -tolerance, dy: -tolerance)
            guard r.contains(p) else { continue }
            let d = hypot(r.midX - p.x, r.midY - p.y)
            if best == nil || d < best!.1 { best = (n.droidID, d) }
        }
        return best?.0
    }
}
