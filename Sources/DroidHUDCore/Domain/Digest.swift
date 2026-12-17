import Foundation

/// A plain-text summary of what the droids did over a period, for stand-ups or a quick catch-up.
public enum Digest {
    public static func build(_ snapshot: HUDSnapshot, since: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let sessions = snapshot.sessions.filter { $0.role != .orchestrator }
        let finished = sessions.filter { $0.state == .idle && ($0.completedAt ?? $0.updatedAt) >= since }
            .sorted { ($0.completedAt ?? $0.updatedAt) < ($1.completedAt ?? $1.updatedAt) }
        let running = sessions.filter { $0.state == .running || $0.state == .queued }
        let waiting = sessions.filter(\.needsInput)
        let started = sessions.filter { $0.createdAt >= since }
        let touched = sessions.filter { $0.updatedAt >= since }
        let prs = Array(Set(touched.flatMap(\.pullRequests))).sorted()
        let credits = touched.filter { $0.createdAt >= since }.compactMap(\.credits).reduce(0, +)

        let df = DateFormatter()
        df.calendar = calendar
        df.timeZone = calendar.timeZone
        df.dateFormat = calendar.isDate(since, inSameDayAs: now) ? "HH:mm" : "EEE d MMM HH:mm"

        var out = "Droid digest since \(df.string(from: since))\n"
        out += "\(started.count) started · \(finished.count) finished · \(running.count) still working · \(waiting.count) waiting on you"
        if credits > 0 { out += " · \(HUDFormat.credits(credits)) on new sessions" }
        out += "\n"

        func line(_ s: DroidSession, _ extra: String? = nil) -> String {
            let bits = [s.repo, extra].compactMap { $0 }.joined(separator: " · ")
            return "- \(s.title)" + (bits.isEmpty ? "" : " (\(bits))")
        }
        if !waiting.isEmpty {
            out += "\nWaiting on you\n" + waiting.map { line($0, $0.attention?.kind?.label) }.joined(separator: "\n") + "\n"
        }
        if !finished.isEmpty {
            out += "\nFinished\n" + finished.map { line($0, $0.pullRequests.isEmpty ? nil : "\($0.pullRequests.count) PR") }.joined(separator: "\n") + "\n"
        }
        if !running.isEmpty {
            out += "\nStill working\n" + running.map { line($0, "for \(HUDFormat.duration($0.elapsed(now: now)))") }.joined(separator: "\n") + "\n"
        }
        if !prs.isEmpty {
            out += "\nPull requests\n" + prs.map { "- \($0)" }.joined(separator: "\n") + "\n"
        }
        if started.isEmpty && finished.isEmpty && running.isEmpty && waiting.isEmpty {
            out += "\nNothing happened. Quiet day.\n"
        }
        return out
    }
}
