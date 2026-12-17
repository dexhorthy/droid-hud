import Foundation

/// Human-friendly formatting that behaves identically on macOS and Linux.
public enum HUDFormat {
    /// "now", "42s", "5m", "3h", "2d", "3w".
    public static func shortAge(_ interval: TimeInterval) -> String {
        let s = max(0, Int(interval))
        if s < 5 { return "now" }
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86_400 { return "\(s / 3600)h" }
        if s < 7 * 86_400 { return "\(s / 86_400)d" }
        return "\(s / (7 * 86_400))w"
    }

    public static func relative(_ date: Date, now: Date = Date()) -> String {
        let delta = now.timeIntervalSince(date)
        // A few seconds in the future is clock jitter, not a schedule.
        if delta < 0 && -delta >= 5 { return "in " + shortAge(-delta) }
        let age = shortAge(delta)
        return age == "now" ? "just now" : "\(age) ago"
    }

    /// "45s", "12m 03s", "1h 12m", "2d 4h".
    public static func duration(_ interval: TimeInterval) -> String {
        let s = max(0, Int(interval.rounded()))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return String(format: "%dm %02ds", s / 60, s % 60) }
        if s < 86_400 { return String(format: "%dh %02dm", s / 3600, (s % 3600) / 60) }
        return "\(s / 86_400)d \((s % 86_400) / 3600)h"
    }

    /// Short local time, e.g. "14:05" or "2:05 PM" depending on the locale.
    public static func timeOfDay(_ date: Date, timeZone: TimeZone = .current) -> String {
        let f = DateFormatter()
        f.timeStyle = .short
        f.dateStyle = .none
        f.timeZone = timeZone
        return f.string(from: date)
    }

    /// Clock-style elapsed time: "04:12" or "1:04:12". Prefer `since` in the UI; a clock like
    /// "18:00" reads as a time of day.
    public static func clock(_ interval: TimeInterval) -> String {
        let s = max(0, Int(interval))
        if s >= 3600 { return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) }
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    /// How long something has been going: "<1m", "18m", "3h", "2d".
    public static func since(_ interval: TimeInterval) -> String {
        interval < 60 ? "<1m" : shortAge(interval)
    }

    /// "waiting 18m", "running 2h", "queued <1m", or "updated 5m ago" once a droid is done.
    public static func activityLabel(waitingSince: Date?, state: DroidState, startedAt: Date,
                                     updatedAt: Date, now: Date) -> String {
        if let w = waitingSince { return "waiting \(since(now.timeIntervalSince(w)))" }
        switch state {
        case .running: return "running \(since(now.timeIntervalSince(startedAt)))"
        case .queued: return "queued \(since(now.timeIntervalSince(startedAt)))"
        default: return "updated \(relative(updatedAt, now: now))"
        }
    }

    /// Compact number: 950, 12.3k, 416k, 1.2M.
    public static func compact(_ value: Double) -> String {
        let v = abs(value)
        let sign = value < 0 ? "-" : ""
        func trim(_ x: Double) -> String {
            let str = x < 10 ? String(format: "%.1f", x) : String(format: "%.0f", x)
            return str.hasSuffix(".0") ? String(str.dropLast(2)) : str
        }
        if v < 1000 { return sign + String(Int(v.rounded())) }
        if v < 1_000_000 { return sign + trim(v / 1000) + "k" }
        if v < 1_000_000_000 { return sign + trim(v / 1_000_000) + "M" }
        return sign + trim(v / 1_000_000_000) + "B"
    }

    public static func credits(_ value: Double?) -> String {
        guard let value else { return "—" }
        return compact(value) + " cr"
    }

    public static func bytes(_ value: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var v = value
        var i = 0
        while v >= 1024 && i < units.count - 1 { v /= 1024; i += 1 }
        return i == 0 ? "\(Int(v)) B" : String(format: "%.1f", v) + " " + units[i]
    }

    public static func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))%" }

    /// Shortens model ids: "claude-opus-4-5-20251101" → "opus 4.5", "gpt-5.1-codex" → "gpt-5.1-codex".
    public static func model(_ id: String?) -> String? {
        guard var m = id?.lowercased(), !m.isEmpty else { return nil }
        m = m.replacingOccurrences(of: #"-\d{8}$"#, with: "", options: .regularExpression)
        if m.hasPrefix("claude-") {
            let parts = m.dropFirst("claude-".count).split(separator: "-")
            if let family = parts.first {
                let version = parts.dropFirst().joined(separator: ".")
                return version.isEmpty ? String(family) : "\(family) \(version)"
            }
        }
        return m
    }

    /// Strips markup tags (e.g. system reminders) and collapses whitespace in search snippets.
    public static func cleanSnippet(_ s: String) -> String {
        s.replacingOccurrences(of: #"<[^>\n]{1,60}>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    public static func truncate(_ s: String, _ max: Int) -> String {
        let single = s.replacingOccurrences(of: "\n", with: " ")
        guard single.count > max, max > 1 else { return single }
        return String(single.prefix(max - 1)) + "…"
    }
}

/// Describes common cron expressions in English. Falls back to the raw expression.
public enum CronDescriber {
    public static func describe(_ expr: String?) -> String {
        guard let expr = expr?.trimmingCharacters(in: .whitespaces), !expr.isEmpty else { return "Manual" }
        let f = expr.split(separator: " ").map(String.init)
        guard f.count == 5 else { return expr }
        let (min, hour, dom, mon, dow) = (f[0], f[1], f[2], f[3], f[4])
        let anyDate = dom == "*" && mon == "*"
        if min == "*" && hour == "*" && anyDate && dow == "*" { return "Every minute" }
        if min.hasPrefix("*/"), hour == "*", anyDate, dow == "*" { return "Every \(min.dropFirst(2)) minutes" }
        if let m = Int(min), hour == "*", anyDate, dow == "*" { return m == 0 ? "Every hour" : "Hourly at :\(pad(m))" }
        if let m = Int(min), hour.hasPrefix("*/"), anyDate, dow == "*" {
            let n = hour.dropFirst(2)
            return "Every \(n) hours" + (m == 0 ? "" : " at :\(pad(m))")
        }
        if let m = Int(min), let h = Int(hour), anyDate {
            let time = "\(pad(h)):\(pad(m))"
            switch dow {
            case "*": return "Daily at \(time)"
            case "1-5", "MON-FRI", "mon-fri": return "Weekdays at \(time)"
            case "0,6", "6,0", "SAT,SUN": return "Weekends at \(time)"
            default:
                if let d = Int(dow), (0...7).contains(d) { return "\(dayNames[d % 7])s at \(time)" }
            }
        }
        if let m = Int(min), let h = Int(hour), let d = Int(dom), mon == "*", dow == "*" {
            return "Monthly on day \(d) at \(pad(h)):\(pad(m))"
        }
        return expr
    }

    static let dayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    static func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
}
