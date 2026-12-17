import Foundation

/// The shape of the space a HUD view mode is drawn in, derived from the window size.
/// strip: wide and short (900x60 to 1400x120); column: tall and narrow (220x700);
/// compact: small, about square (240x240); regular: about 420x520; large: 800x600 and up.
public enum HUDSizeClass: String, CaseIterable, Codable, Sendable {
    case strip, column, compact, regular, large

    public var label: String { rawValue.capitalized }

    /// Size class for a window of this size.
    public static func classify(width: Double, height: Double) -> HUDSizeClass {
        let w = max(width, 1), h = max(height, 1)
        if h <= 140 || w / h >= 4 { return .strip }
        if w / h <= 0.5 || (w <= 280 && h >= 420) { return .column }
        if w >= 720 && h >= 480 { return .large }
        if w < 340 || h < 340 { return .compact }
        return .regular
    }

    public init(width: Double, height: Double) { self = Self.classify(width: width, height: height) }

    /// Other size classes from most to least similar, used when a mode doesn't support this one.
    public var fallbackOrder: [HUDSizeClass] {
        switch self {
        case .strip: return [.compact, .column, .regular, .large]
        case .column: return [.compact, .regular, .strip, .large]
        case .compact: return [.regular, .column, .strip, .large]
        case .regular: return [.compact, .large, .column, .strip]
        case .large: return [.regular, .compact, .column, .strip]
        }
    }

    /// This size class if `supported` has it, otherwise the most similar one it does have.
    /// An empty set means "no preference" and returns `self`.
    public func nearest(in supported: Set<HUDSizeClass>) -> HUDSizeClass {
        if supported.isEmpty || supported.contains(self) { return self }
        return fallbackOrder.first(where: supported.contains) ?? self
    }

    /// A strip window is too short for any other size class's layout, so a mode without strip
    /// support is replaced there by the built-in strip summary instead of falling back.
    public func needsStripFallback(supported: Set<HUDSizeClass>) -> Bool {
        self == .strip && !supported.isEmpty && !supported.contains(.strip)
    }
}

/// Window size presets offered by the HUD's view switcher. `free` keeps whatever size the user dragged to.
public enum HUDSizePreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case strip, column, compact, regular, large, free

    public var id: String { rawValue }
    public var label: String { self == .free ? "Free" : rawValue.capitalized }

    /// Window size in points, or nil for `free`.
    public var size: (width: Double, height: Double)? {
        switch self {
        case .strip: return (900, 60)
        case .column: return (220, 700)
        case .compact: return (240, 240)
        case .regular: return (420, 520)
        case .large: return (800, 600)
        case .free: return nil
        }
    }

    public var sizeClass: HUDSizeClass? {
        switch self {
        case .strip: return .strip
        case .column: return .column
        case .compact: return .compact
        case .regular: return .regular
        case .large: return .large
        case .free: return nil
        }
    }
}

/// What a view mode shows for a droid. `waiting` means it needs you (a question or a permission).
public enum ModeStatus: String, CaseIterable, Codable, Sendable {
    case working, waiting, idle, error, done

    /// Most urgent first: waiting, error, working, idle, done.
    public var urgency: Int {
        switch self {
        case .waiting: return 0
        case .error: return 1
        case .working: return 2
        case .idle: return 3
        case .done: return 4
        }
    }

    public var label: String {
        switch self {
        case .working: return "Working"
        case .waiting: return "Needs you"
        case .idle: return "Idle"
        case .error: return "Error"
        case .done: return "Done"
        }
    }

    public init(session s: DroidSession) {
        switch s.state {
        case .needsInput: self = .waiting
        case .running, .queued: self = s.computerOnline == false ? .error : .working
        case .idle: self = s.completedAt != nil ? .done : .idle
        case .archived: self = .done
        }
    }
}

public enum ModeCategory: String, CaseIterable, Codable, Sendable {
    case classic, game, data, ambient
    public var label: String { rawValue.capitalized }
}

/// One droid as every view mode sees it.
public struct ModeDroid: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let status: ModeStatus
    public let workstream: String?
    public let machine: String?
    public let startedAt: Date?
    public let lastActivity: Date?
    /// 0...1 if known.
    public let progress: Double?
    /// Token usage if known. Live sessions usually report only Factory credits (token counts are filled in
    /// for BYOK usage alone), so this falls back to credits, which Factory bills as standard tokens.
    public let tokens: Int?

    public init(id: String, title: String, status: ModeStatus, workstream: String? = nil, machine: String? = nil,
                startedAt: Date? = nil, lastActivity: Date? = nil, progress: Double? = nil, tokens: Int? = nil) {
        self.id = id; self.title = title; self.status = status; self.workstream = workstream; self.machine = machine
        self.startedAt = startedAt; self.lastActivity = lastActivity; self.progress = progress; self.tokens = tokens
    }

    public init(session s: DroidSession, workstreamTitle: String? = nil) {
        self.init(id: s.id, title: s.title, status: ModeStatus(session: s), workstream: workstreamTitle,
                  machine: s.computerName, startedAt: s.createdAt, lastActivity: s.updatedAt,
                  progress: nil, tokens: Self.usage(of: s))
    }

    /// Token count when the API reports one, otherwise Factory credits; nil when neither is above zero.
    static func usage(of s: DroidSession) -> Int? {
        func positive(_ v: Double?) -> Int? {
            guard let v, v.isFinite, v >= 0.5 else { return nil }
            return Int(min(v, Double(Int.max / 2)).rounded())
        }
        return positive(s.usage?.totalTokens) ?? positive(s.credits) ?? positive(s.usage?.factoryCredits)
    }

    /// This droid with a different progress value.
    public func with(progress: Double?) -> ModeDroid {
        ModeDroid(id: id, title: title, status: status, workstream: workstream, machine: machine,
                  startedAt: startedAt, lastActivity: lastActivity, progress: progress, tokens: tokens)
    }

    /// Mode droids for a snapshot's sessions, with workstream titles filled in.
    public static func from(_ sessions: [DroidSession], in snapshot: HUDSnapshot) -> [ModeDroid] {
        let titles = Dictionary(snapshot.workstreams.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        return sessions.map { ModeDroid(session: $0, workstreamTitle: $0.workstreamId.flatMap { titles[$0] }) }
    }

    /// The fixed "now" the demo droids are relative to (2026-01-15 12:00 UTC).
    public static let demoNow = Date(timeIntervalSince1970: 1_768_478_400)

    /// 12 varied droids, identical on every run.
    public static let demo: [ModeDroid] = demo(count: 12)

    /// `count` deterministic demo droids (use 0, 1, 12 and 60 to check a view's edge cases).
    public static func demo(count: Int) -> [ModeDroid] {
        let titles = ["Fix flaky login test", "Migrate billing to v2 API", "Write release notes", "Refactor HUD panel",
                      "Add dark mode to settings", "Investigate memory leak in sync", "Bump dependencies",
                      "Port CLI to Swift 6", "Review PR #412", "Triage Sentry alerts", "Draft onboarding copy",
                      "Speed up CI cache"]
        let statuses: [ModeStatus] = [.working, .waiting, .working, .done, .idle, .error,
                                      .working, .waiting, .done, .working, .idle, .done]
        let workstreams = ["droid-hud", "billing", nil, "droid-hud", "web", nil]
        let machines = ["mac-studio", "cloud-1", "cloud-2", nil]
        return (0..<max(count, 0)).map { i in
            let n = i % titles.count
            let round = i / titles.count
            let status = statuses[(i + round) % statuses.count]
            let started = demoNow.addingTimeInterval(-Double(300 + (i * 977) % 7200))
            let last = demoNow.addingTimeInterval(-Double((i * 131) % 900))
            return ModeDroid(
                id: String(format: "demo-%02d", i + 1),
                title: round == 0 ? titles[n] : "\(titles[n]) (\(round + 1))",
                status: status,
                workstream: workstreams[i % workstreams.count],
                machine: machines[i % machines.count],
                startedAt: started,
                lastActivity: last,
                progress: status == .working ? Double((i * 37) % 100) / 100 : (status == .done ? 1 : nil),
                tokens: status == .idle ? nil : 12_000 + (i * 7919) % 400_000)
        }
    }
}

/// Picking and cycling view modes by id.
public enum ModeSelection {
    /// `current` if it is a known id, otherwise `fallback` if known, otherwise the first id.
    public static func resolve(_ current: String?, ids: [String], fallback: String) -> String? {
        if let current, ids.contains(current) { return current }
        if ids.contains(fallback) { return fallback }
        return ids.first
    }

    /// The id `delta` steps from `current`, wrapping at both ends. Unknown `current` starts from the first id.
    public static func step(_ current: String?, ids: [String], by delta: Int) -> String? {
        guard !ids.isEmpty else { return nil }
        guard let current, let i = ids.firstIndex(of: current) else { return ids[0] }
        let n = ids.count
        return ids[((i + delta) % n + n) % n]
    }

    /// The mode for `AppSettings.hudMode` written by builds before view modes (compact or expanded).
    public static func migrateLegacyHUDMode(_ legacy: String?) -> String {
        legacy == "compact" ? "list" : "cards"
    }
}
