import Foundation

/// Attract-mode preferences: cycle the HUD through view modes on a timer, like an arcade cabinet.
public struct AttractSettings: Codable, Equatable, Sendable {
    public var enabled: Bool
    /// Seconds each view stays up.
    public var interval: TimeInterval
    /// Favourite view ids to cycle through; empty means every view that fits the window.
    public var modeIds: [String]

    public static let intervalChoices: [TimeInterval] = [10, 20, 30, 60, 120]
    public static let minimumInterval: TimeInterval = 3

    public init(enabled: Bool = false, interval: TimeInterval = 20, modeIds: [String] = []) {
        self.enabled = enabled; self.interval = interval; self.modeIds = modeIds
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AttractSettings()
        enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? d.enabled
        interval = (try? c.decodeIfPresent(TimeInterval.self, forKey: .interval)) ?? d.interval
        modeIds = (try? c.decodeIfPresent([String].self, forKey: .modeIds)) ?? d.modeIds
    }

    public var effectiveInterval: TimeInterval { max(Self.minimumInterval, interval.isFinite ? interval : 20) }

    /// `--cycle [seconds] [--cycle-modes a,b,c]` from launch arguments; nil when `--cycle` is absent.
    public static func fromArguments(_ args: [String]) -> AttractSettings? {
        guard let i = args.firstIndex(of: "--cycle") else { return nil }
        var s = AttractSettings(enabled: true)
        if i + 1 < args.count, let secs = TimeInterval(args[i + 1]), secs > 0 { s.interval = secs }
        if let j = args.firstIndex(of: "--cycle-modes"), j + 1 < args.count {
            s.modeIds = args[j + 1].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return s
    }
}

/// The attract-mode state machine. Pure: the app feeds it the clock, the window's size class,
/// who is waiting on you, and user input, and it says when to switch and to which view.
public struct AttractCycle: Equatable, Sendable {
    /// After the last key, click or hover, cycling waits this long before it resumes.
    public static let resumeAfter: TimeInterval = 15
    /// After jumping for one droid, newer ones don't jump again for this long, so a busy fleet can't pin the
    /// HUD to one view. They are still shown: the attention view lists everyone waiting.
    public static let attentionCooldown: TimeInterval = 60
    /// Views that show waiting droids best, in preference order. The first one in the cycle wins.
    public static let attentionModes = ["cards", "list"]

    public private(set) var lastSwitch: Date
    public private(set) var pausedUntil: Date?
    public private(set) var hovering = false
    public private(set) var waiting: Set<String>
    public private(set) var lastAttention: Date?

    public init(now: Date, waiting: Set<String> = []) {
        lastSwitch = now
        self.waiting = waiting
    }

    public enum Decision: Equatable, Sendable {
        case stay
        case show(String)
        /// A droid newly needs you; show this view (or hold the current one when nil).
        case attention(String?)
    }

    /// Ids to cycle through: favourites that fit the window, or every view that fits when none do, in registry order.
    /// A view "fits" if it supports `sizeClass`, or for non-strip windows if it can be drawn at its nearest size.
    public static func pool(modes: [(id: String, sizes: Set<HUDSizeClass>)], favorites: [String],
                            sizeClass: HUDSizeClass) -> [String] {
        let fitting = modes.filter { !sizeClass.needsStripFallback(supported: $0.sizes) && !$0.sizes.isEmpty }
        let fav = Set(favorites)
        let chosen = fitting.filter { fav.contains($0.id) }
        return (chosen.isEmpty ? fitting : chosen).map(\.id)
    }

    /// The view after `current` in `pool`, wrapping; the first one when `current` isn't in it.
    public static func next(after current: String?, in pool: [String]) -> String? {
        guard !pool.isEmpty else { return nil }
        guard let current, let i = pool.firstIndex(of: current) else { return pool[0] }
        return pool[(i + 1) % pool.count]
    }

    public func isPaused(at now: Date) -> Bool {
        hovering || (pausedUntil.map { now < $0 } ?? false)
    }

    /// A key press, click or menu pick: hold the current view for `resumeAfter`.
    public mutating func interact(at now: Date) {
        pausedUntil = max(pausedUntil ?? now, now.addingTimeInterval(Self.resumeAfter))
    }

    /// The pointer entered or left the HUD. Cycling holds while it is inside and resumes `resumeAfter` after it leaves.
    public mutating func hover(_ inside: Bool, at now: Date) {
        if hovering && !inside { interact(at: now) }
        hovering = inside
    }

    /// One clock tick. `waitingNow` is every droid currently waiting on you.
    public mutating func tick(at now: Date, current: String, pool: [String], waitingNow: Set<String>,
                              interval: TimeInterval) -> Decision {
        let fresh = waitingNow.subtracting(waiting)
        waiting = waitingNow
        if !fresh.isEmpty, lastAttention.map({ now.timeIntervalSince($0) >= Self.attentionCooldown }) ?? true {
            // The attention view (or the current one) then stays up for a full interval, like any switch.
            lastAttention = now
            lastSwitch = now
            let target = Self.attentionModes.first { pool.contains($0) }
            return .attention(target == current ? nil : target)
        }
        guard !isPaused(at: now) else { return .stay }
        // A pause counts as time on screen only from when it ended, so a view never flips the instant a pause lifts.
        let since = max(lastSwitch, pausedUntil ?? lastSwitch)
        guard now.timeIntervalSince(since) >= interval else { return .stay }
        guard let next = Self.next(after: current, in: pool), next != current else { return .stay }
        lastSwitch = now
        return .show(next)
    }
}
