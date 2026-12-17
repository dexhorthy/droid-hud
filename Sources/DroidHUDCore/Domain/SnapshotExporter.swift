import Foundation

public enum ExportFormat: String, CaseIterable, Sendable, Identifiable {
    case json, csv, markdown
    public var id: String { rawValue }
    public var fileExtension: String { self == .markdown ? "md" : rawValue }
    public var label: String {
        switch self {
        case .json: return "JSON"
        case .csv: return "CSV"
        case .markdown: return "Markdown"
        }
    }
}

public enum SnapshotExporter {
    public static func export(_ snapshot: HUDSnapshot, as format: ExportFormat, now: Date = Date()) throws -> String {
        switch format {
        case .json: return try json(snapshot)
        case .csv: return csv(snapshot.sessions)
        case .markdown: return markdown(snapshot, now: now)
        }
    }

    public static func json(_ snapshot: HUDSnapshot) throws -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        return String(decoding: try enc.encode(snapshot), as: UTF8.self)
    }

    static let iso: ISO8601DateFormatter = ISO8601DateFormatter()

    public static func csv(_ sessions: [DroidSession]) -> String {
        let header = ["id", "title", "state", "status", "role", "repo", "branch", "model", "computer", "messages", "credits",
                      "created_at", "updated_at", "workstream_id", "pull_requests"]
        var rows = [header.joined(separator: ",")]
        for s in sessions {
            let fields: [String] = [s.id, s.title, s.state.rawValue, s.status.rawValue, s.role.rawValue, s.repo ?? "", s.branch ?? "",
                                    s.model ?? "", s.computerName ?? "", String(s.messageCount), s.credits.map { String(Int($0)) } ?? "",
                                    iso.string(from: s.createdAt), iso.string(from: s.updatedAt), s.workstreamId ?? "",
                                    s.pullRequests.joined(separator: " ")]
            rows.append(fields.map(escapeCSV).joined(separator: ","))
        }
        return rows.joined(separator: "\n") + "\n"
    }

    static func escapeCSV(_ s: String) -> String {
        // Leading formula characters are neutralised so spreadsheets don't evaluate titles.
        var v = s
        if let f = v.first, "=+-@".contains(f) { v = "'" + v }
        if v.contains(",") || v.contains("\"") || v.contains("\n") {
            return "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return v
    }

    public static func markdown(_ snapshot: HUDSnapshot, now: Date = Date()) -> String {
        let stats = HUDStats(snapshot: snapshot, now: now)
        var out = "# Droid HUD report\n\n"
        out += "_\(iso.string(from: snapshot.fetchedAt))_ · \(stats.summaryLine) · \(HUDFormat.credits(stats.totalCredits)) total\n\n"
        if !snapshot.needsInput.isEmpty {
            out += "## Needs you\n\n"
            for s in snapshot.needsInput {
                out += "- **\(md(s.title))** — \(s.elicitations.first?.headline ?? s.attention?.kind?.label ?? "waiting")\n"
            }
            out += "\n"
        }
        if !snapshot.workstreams.isEmpty {
            out += "## Workstreams\n\n"
            for w in snapshot.workstreams {
                out += "### \(md(w.title)) (\(w.status.rawValue))\n\n"
                if let p = w.preview { out += "> \(md(HUDFormat.truncate(p, 200)))\n\n" }
                for a in snapshot.agents(of: w) {
                    out += "- \(a.state.glyph) \(md(a.title)) — \(a.state.label.lowercased()), \(HUDFormat.relative(a.updatedAt, now: now))\n"
                }
                out += "\n"
            }
        }
        out += "## Sessions\n\n| State | Title | Repo | Model | Updated | Credits |\n|---|---|---|---|---|---|\n"
        for s in snapshot.sessions {
            out += "| \(s.state.label) | \(md(s.title)) | \(s.repo ?? "") | \(HUDFormat.model(s.model) ?? "") | \(HUDFormat.relative(s.updatedAt, now: now)) | \(HUDFormat.credits(s.credits)) |\n"
        }
        if !snapshot.automations.isEmpty {
            out += "\n## Automations\n\n"
            for a in snapshot.automations {
                let last = a.lastRun.map { "last run \($0.outcome?.rawValue ?? $0.status.rawValue)" } ?? "no runs yet"
                out += "- \(md(a.automation.name)) — \(CronDescriber.describe(a.automation.schedule)), \(last)\n"
            }
        }
        return out
    }

    static func md(_ s: String) -> String { s.replacingOccurrences(of: "|", with: "\\|") }
}
