import Foundation

/// Spoken text for VoiceOver. Kept in the core so it's tested and shared by every view.
public enum HUDAccessibility {
    /// "4 minutes", "1 hour 5 minutes", "less than a minute".
    public static func spokenDuration(_ seconds: TimeInterval) -> String {
        let s = Int(max(0, seconds))
        if s < 60 { return "less than a minute" }
        let days = s / 86_400, hours = (s % 86_400) / 3600, minutes = (s % 3600) / 60
        func unit(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
        if days > 0 { return hours > 0 ? "\(unit(days, "day")) \(unit(hours, "hour"))" : unit(days, "day") }
        if hours > 0 { return minutes > 0 ? "\(unit(hours, "hour")) \(unit(minutes, "minute"))" : unit(hours, "hour") }
        return unit(minutes, "minute")
    }

    /// One sentence per fact, most important first, so VoiceOver users can stop listening early.
    public static func sessionLabel(_ s: DroidSession, now: Date = Date(), pinned: Bool = false, muted: Bool = false,
                                    workstream: String? = nil) -> String {
        var parts: [String] = [s.title]
        switch s.state {
        case .needsInput:
            let what: String
            switch s.attention?.kind {
            case .permission?: what = "Needs your permission"
            case .askUser?: what = "Has a question for you"
            default: what = "Needs you"
            }
            if let waited = s.waited(now: now), waited >= 60 {
                parts.append("\(what), waiting \(spokenDuration(waited))")
            } else {
                parts.append(what)
            }
        case .running:
            parts.append("Running for \(spokenDuration(s.elapsed(now: now)))")
        case .queued:
            parts.append("Queued")
        case .idle:
            parts.append("Idle, last active \(spokenDuration(now.timeIntervalSince(s.updatedAt))) ago")
        case .archived:
            parts.append("Archived")
        }
        if s.role == .orchestrator { parts.append("Workstream orchestrator") }
        if let workstream { parts.append("In workstream \(workstream)") }
        if let repo = s.repo { parts.append(s.branch.map { "\(repo), branch \($0)" } ?? repo) }
        if !s.pullRequests.isEmpty {
            parts.append(s.pullRequests.count == 1 ? "1 pull request" : "\(s.pullRequests.count) pull requests")
        }
        if s.computerOnline == false { parts.append("Computer offline") }
        if pinned { parts.append("Pinned") }
        if muted { parts.append("Notifications muted") }
        return parts.joined(separator: ". ")
    }

    /// "2 droids need you", "1 droid running", "No droids idle".
    public static func counterLabel(_ count: Int, state: DroidState) -> String {
        let noun = count == 1 ? "droid" : "droids"
        let n = count == 0 ? "No" : "\(count)"
        switch state {
        case .needsInput: return "\(n) \(noun) \(count == 1 ? "needs" : "need") you"
        case .running: return "\(n) \(noun) running"
        case .queued: return "\(n) \(noun) queued"
        case .idle: return "\(n) \(noun) idle"
        case .archived: return "\(n) \(noun) archived"
        }
    }

    public static func fleetSummary(_ snapshot: HUDSnapshot) -> String {
        let needs = snapshot.count(.needsInput), running = snapshot.count(.running), queued = snapshot.count(.queued)
        var parts: [String] = []
        if needs > 0 { parts.append(counterLabel(needs, state: .needsInput)) }
        if running > 0 { parts.append(counterLabel(running, state: .running)) }
        if queued > 0 { parts.append(counterLabel(queued, state: .queued)) }
        return parts.isEmpty ? "All droids idle" : parts.joined(separator: ", ")
    }
}

extension DroidState {
    /// A filled SF Symbol whose shape, not just its color, tells states apart
    /// (for "Differentiate without color" and the high-contrast themes).
    public var shapeSymbol: String {
        switch self {
        case .needsInput: return "diamond.fill"
        case .running: return "circle.fill"
        case .queued: return "triangle.fill"
        case .idle: return "square.fill"
        case .archived: return "square.dashed"
        }
    }
}
