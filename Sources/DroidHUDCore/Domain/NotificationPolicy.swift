import Foundation

/// A daily window, in minutes after local midnight, during which notifications stay silent.
/// The window may wrap past midnight (e.g. 22:00–07:00).
public struct QuietHours: Codable, Hashable, Sendable {
    public var enabled: Bool
    public var startMinute: Int
    public var endMinute: Int

    public init(enabled: Bool = false, startMinute: Int = 22 * 60, endMinute: Int = 7 * 60) {
        self.enabled = enabled; self.startMinute = startMinute; self.endMinute = endMinute
    }

    public func contains(_ date: Date, calendar: Calendar = .current) -> Bool {
        guard enabled, startMinute != endMinute else { return false }
        let c = calendar.dateComponents([.hour, .minute], from: date)
        let m = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        if startMinute < endMinute { return m >= startMinute && m < endMinute }
        return m >= startMinute || m < endMinute
    }
}

public struct NotificationSettings: Codable, Hashable, Sendable {
    public var enabled = true
    public var kinds: Set<HUDEventKind> = HUDEventKind.defaultNotifying
    public var quietHours = QuietHours()
    /// Let "needs you" through even during quiet hours.
    public var urgentBreaksQuiet = true
    public var onlyPinned = false
    public var playSounds = true
    public var speak = false
    /// Silences every notification until this time.
    public var snoozedUntil: Date?
    public init() {}

    public func isSnoozed(at now: Date) -> Bool { snoozedUntil.map { now < $0 } ?? false }
}

public enum SnoozeOption: String, CaseIterable, Sendable, Identifiable {
    case thirtyMinutes, oneHour, fourHours, tomorrowMorning
    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .thirtyMinutes: return "For 30 minutes"
        case .oneHour: return "For 1 hour"
        case .fourHours: return "For 4 hours"
        case .tomorrowMorning: return "Until tomorrow, 9:00"
        }
    }

    public func until(from now: Date, calendar: Calendar = .current) -> Date {
        switch self {
        case .thirtyMinutes: return now.addingTimeInterval(30 * 60)
        case .oneHour: return now.addingTimeInterval(3600)
        case .fourHours: return now.addingTimeInterval(4 * 3600)
        case .tomorrowMorning:
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
            return calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        }
    }
}

public struct NotificationDecision: Hashable, Sendable {
    public var show: Bool
    public var sound: HUDSound?
}

public enum HUDSound: String, Codable, CaseIterable, Sendable {
    case chime, alert, success, failure, blip

    /// Built-in macOS system sound used for each cue.
    public var systemSoundName: String {
        switch self {
        case .chime: return "Glass"
        case .alert: return "Ping"
        case .success: return "Hero"
        case .failure: return "Basso"
        case .blip: return "Tink"
        }
    }

    public static func forEvent(_ kind: HUDEventKind) -> HUDSound? {
        switch kind {
        case .needsInput: return .alert
        case .sessionFinished, .automationSucceeded: return .success
        case .automationFailed, .computerOffline, .connectionLost: return .failure
        case .droidStalled, .creditBudget, .waitingTooLong: return .alert
        case .pullRequestOpened: return .success
        case .sessionStarted, .newSession, .newWorkstream: return .blip
        case .connectionRestored, .computerOnline, .inputResolved: return .chime
        }
    }
}

public enum NotificationPolicy {
    public static func decide(_ event: HUDEvent, settings: NotificationSettings, muted: Set<String>, pinned: Set<String>,
                              now: Date = Date(), calendar: Calendar = .current) -> NotificationDecision {
        let none = NotificationDecision(show: false, sound: nil)
        guard settings.enabled, settings.kinds.contains(event.kind), !settings.isSnoozed(at: now) else { return none }
        if let id = event.sessionId {
            if muted.contains(id) { return none }
            if settings.onlyPinned && !pinned.contains(id) && event.kind != .automationFailed { return none }
        }
        let quiet = settings.quietHours.contains(now, calendar: calendar)
        if quiet && !(settings.urgentBreaksQuiet && event.kind == .needsInput) { return none }
        return NotificationDecision(show: true, sound: settings.playSounds && !quiet ? HUDSound.forEvent(event.kind) : nil)
    }

    /// Several events in one refresh collapse into one notification per kind.
    public static func coalesce(_ events: [HUDEvent], limit: Int = 3) -> [HUDEvent] {
        var out: [HUDEvent] = []
        for kind in HUDEventKind.allCases {
            let group = events.filter { $0.kind == kind }
            if group.count <= limit { out += group; continue }
            out += group.prefix(limit - 1)
            let rest = group.count - (limit - 1)
            out.append(HUDEvent(kind: kind, date: group[0].date, title: "\(rest) more: \(kind.label.lowercased())",
                                detail: group.dropFirst(limit - 1).prefix(4).map(\.title).joined(separator: ", ")))
        }
        return out
    }
}
