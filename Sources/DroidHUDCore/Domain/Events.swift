import Foundation

public enum HUDEventKind: String, Codable, Hashable, Sendable, CaseIterable {
    case sessionStarted
    case sessionFinished
    case needsInput
    case inputResolved
    case newSession
    case newWorkstream
    case automationSucceeded
    case automationFailed
    case computerOffline
    case computerOnline
    case connectionLost
    case connectionRestored
    case droidStalled
    case creditBudget
    case pullRequestOpened
    case waitingTooLong

    public var label: String {
        switch self {
        case .sessionStarted: return "Droid started"
        case .sessionFinished: return "Droid finished"
        case .needsInput: return "Droid needs you"
        case .inputResolved: return "Prompt answered"
        case .newSession: return "New session"
        case .newWorkstream: return "New workstream"
        case .automationSucceeded: return "Automation run succeeded"
        case .automationFailed: return "Automation run failed"
        case .computerOffline: return "Computer offline"
        case .computerOnline: return "Computer online"
        case .connectionLost: return "Connection lost"
        case .connectionRestored: return "Connection restored"
        case .droidStalled: return "Droid looks stuck"
        case .creditBudget: return "Daily credit budget reached"
        case .pullRequestOpened: return "Pull request opened"
        case .waitingTooLong: return "Still waiting on you"
        }
    }

    /// Kinds that notify by default.
    public static let defaultNotifying: Set<HUDEventKind> = [.sessionFinished, .needsInput, .automationFailed, .computerOffline,
                                                              .droidStalled, .creditBudget,
                                                              .pullRequestOpened, .waitingTooLong]

    public var isImportant: Bool { self == .needsInput || self == .automationFailed }
}

public struct HUDEvent: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var kind: HUDEventKind
    public var date: Date
    public var sessionId: String?
    public var title: String
    public var detail: String?

    public init(kind: HUDEventKind, date: Date, sessionId: String? = nil, title: String, detail: String? = nil, id: UUID = UUID()) {
        self.id = id; self.kind = kind; self.date = date; self.sessionId = sessionId; self.title = title; self.detail = detail
    }
}

/// Limits that raise events when crossed between two snapshots. `nil` turns a check off.
public struct WatchThresholds: Codable, Hashable, Sendable {
    /// A running droid with no activity for this long is reported as stuck.
    public var stallAfter: TimeInterval? = 20 * 60
    /// Credits used today by sessions created today.
    public var dailyCreditBudget: Double?
    /// A droid that has waited on you this long gets one reminder. Settings saved before
    /// reminders existed decode with this off.
    public var remindAfter: TimeInterval? = 15 * 60

    public init(stallAfter: TimeInterval? = 20 * 60, dailyCreditBudget: Double? = nil, remindAfter: TimeInterval? = 15 * 60) {
        self.stallAfter = stallAfter; self.dailyCreditBudget = dailyCreditBudget; self.remindAfter = remindAfter
    }
}

extension DroidSession {
    public func isStalled(now: Date, after: TimeInterval) -> Bool {
        state == .running && now.timeIntervalSince(updatedAt) >= after
    }

    /// When the droid started waiting on you: the attention timestamp when Factory reports
    /// one, otherwise its last update.
    public var waitingSince: Date? {
        guard needsInput else { return nil }
        return attention?.since.map { Date(epochMillis: $0) } ?? updatedAt
    }

    public func waited(now: Date) -> TimeInterval? { waitingSince.map { max(0, now.timeIntervalSince($0)) } }

    /// "waiting 18m", "running 2h", "updated 5m ago": the label HUD cards and widgets show.
    public func activityLabel(now: Date) -> String {
        HUDFormat.activityLabel(waitingSince: waitingSince, state: state, startedAt: createdAt, updatedAt: updatedAt, now: now)
    }

    /// The bare duration for tight rows ("18m", "<1m"), or "5m ago" once the droid is done.
    public func shortActivityLabel(now: Date) -> String {
        if let w = waitingSince { return HUDFormat.since(now.timeIntervalSince(w)) }
        return isActive ? HUDFormat.since(now.timeIntervalSince(createdAt)) : HUDFormat.relative(updatedAt, now: now)
    }
}

/// Compares consecutive snapshots and reports what changed.
public enum EventDiffer {
    public static func diff(from old: HUDSnapshot?, to new: HUDSnapshot, thresholds: WatchThresholds = WatchThresholds(),
                            calendar: Calendar = .current) -> [HUDEvent] {
        // The first snapshot only establishes a baseline; nothing "happened".
        guard let old, old.fetchedAt.timeIntervalSince1970 > 0 else { return [] }
        let now = new.fetchedAt
        var events: [HUDEvent] = []
        let before = Dictionary(old.sessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        for s in new.sessions {
            guard let prev = before[s.id] else {
                // Sessions can appear in the list long after creation (paging, lookback); only
                // call them new when they were created since the last refresh window.
                if s.createdAt > old.fetchedAt.addingTimeInterval(-120) && s.role != .orchestrator {
                    events.append(HUDEvent(kind: .newSession, date: now, sessionId: s.id, title: s.title, detail: s.repo))
                }
                if s.needsInput {
                    events.append(HUDEvent(kind: .needsInput, date: now, sessionId: s.id, title: s.title, detail: needsDetail(s)))
                }
                continue
            }
            if s.needsInput && !prev.needsInput {
                events.append(HUDEvent(kind: .needsInput, date: now, sessionId: s.id, title: s.title, detail: needsDetail(s)))
            } else if !s.needsInput && prev.needsInput {
                events.append(HUDEvent(kind: .inputResolved, date: now, sessionId: s.id, title: s.title))
            }
            let wasWorking = prev.state == .running || prev.state == .queued
            let isWorking = s.state == .running || s.state == .queued
            if !wasWorking && isWorking && !prev.needsInput {
                events.append(HUDEvent(kind: .sessionStarted, date: now, sessionId: s.id, title: s.title, detail: s.repo))
            }
            if wasWorking && s.state == .idle {
                let ran = s.completedAt.map { $0.timeIntervalSince(prev.updatedAt) }
                let detail = [s.repo, ran.map { "worked \(HUDFormat.duration(max($0, 0)))" }].compactMap { $0 }.joined(separator: " · ")
                events.append(HUDEvent(kind: .sessionFinished, date: now, sessionId: s.id, title: s.title, detail: detail.isEmpty ? nil : detail))
            }
            // Report the crossing once; a stuck droid stays stuck across refreshes.
            if let limit = thresholds.stallAfter, s.isStalled(now: now, after: limit),
               !(prev.state == .running && prev.isStalled(now: old.fetchedAt, after: limit)) {
                events.append(HUDEvent(kind: .droidStalled, date: now, sessionId: s.id, title: s.title,
                                       detail: "No activity for \(Int(now.timeIntervalSince(s.updatedAt) / 60)) min"))
            }
            if let limit = thresholds.remindAfter, let waited = s.waited(now: now), waited >= limit,
               !((prev.waited(now: old.fetchedAt) ?? 0) >= limit) {
                events.append(HUDEvent(kind: .waitingTooLong, date: now, sessionId: s.id, title: s.title,
                                       detail: "Waiting \(Int(waited / 60)) min · \(needsDetail(s))"))
            }
            for pr in s.pullRequests where !prev.pullRequests.contains(pr) {
                events.append(HUDEvent(kind: .pullRequestOpened, date: now, sessionId: s.id, title: s.title,
                                       detail: HUDFormat.pullRequestLabel(pr)))
            }
        }

        if let budget = thresholds.dailyCreditBudget, budget > 0 {
            let before = HUDStats(snapshot: old, now: old.fetchedAt, calendar: calendar).creditsToday
            let after = HUDStats(snapshot: new, now: now, calendar: calendar).creditsToday
            let sameDay = calendar.isDate(old.fetchedAt, inSameDayAs: now)
            if after >= budget && (before < budget || !sameDay) {
                events.append(HUDEvent(kind: .creditBudget, date: now, title: "\(HUDFormat.credits(after)) used today",
                                       detail: "Budget is \(HUDFormat.credits(budget))"))
            }
        }

        let oldWs = Set(old.workstreams.map(\.id))
        for w in new.workstreams where !oldWs.contains(w.id) && w.createdAt > old.fetchedAt.addingTimeInterval(-120) {
            events.append(HUDEvent(kind: .newWorkstream, date: now, sessionId: w.id, title: w.title))
        }

        let oldRuns = Set(old.automations.flatMap { a in a.recentRuns.filter { $0.outcome != nil }.map(\.id) })
        let oldAutoIds = Set(old.automations.map(\.id))
        for a in new.automations where oldAutoIds.contains(a.id) {
            for r in a.recentRuns where r.outcome != nil && !oldRuns.contains(r.id) {
                let failed = r.outcome == .failure
                events.append(HUDEvent(kind: failed ? .automationFailed : .automationSucceeded, date: now, sessionId: r.sessionId,
                                       title: a.automation.name, detail: failed ? (r.errorMessage ?? r.failureReason) : nil))
            }
        }

        let oldComputers = Dictionary(old.computers.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for c in new.computers {
            guard let p = oldComputers[c.id] else { continue }
            let was = p.isOnline(now: old.fetchedAt), isNow = c.isOnline(now: now)
            if was && !isNow { events.append(HUDEvent(kind: .computerOffline, date: now, title: c.name, detail: c.providerStatus)) }
            if !was && isNow { events.append(HUDEvent(kind: .computerOnline, date: now, title: c.name)) }
        }
        return events
    }

    static func needsDetail(_ s: DroidSession) -> String {
        if let e = s.elicitations.first { return e.headline }
        return s.attention?.kind?.label ?? "Waiting for you"
    }
}
