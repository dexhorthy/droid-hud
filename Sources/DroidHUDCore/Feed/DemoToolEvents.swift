import Foundation

/// Plausible tool events for demo droids, so views that show activity have something to draw without
/// local transcripts. Deterministic: the same droid and time window always give the same events.
public enum DemoToolEvents {
    /// Events from working droids with times in `(from, to]`, oldest first.
    public static func events(for droids: [ModeDroid], from: Date, to: Date) -> [ToolEvent] {
        guard to > from else { return [] }
        let first = Int(from.timeIntervalSince1970.rounded(.down)), last = Int(to.timeIntervalSince1970.rounded(.down))
        // Never more than ten minutes at a time.
        let start = max(first, last - 600)
        var out: [ToolEvent] = []
        for d in droids where d.status == .working {
            let repo = repos[Int(hash(d.id, 0) % UInt64(repos.count))]
            for second in start...last {
                let h = hash(d.id, second)
                // About one call every three seconds per droid.
                guard h % 100 < 33 else { continue }
                let time = Date(timeIntervalSince1970: Double(second) + Double((h >> 8) % 1000) / 1000)
                guard time > from, time <= to else { continue }
                let roll = Int((h >> 20) % 100)
                let tool = toolTable.first { roll < $0.upTo }?.tool ?? "Read"
                var path: String?, program: String?
                switch tool {
                case "Execute": program = programs[Int((h >> 32) % UInt64(programs.count))]
                case "Script": break
                case "LS", "Grep": path = folders[Int((h >> 32) % UInt64(folders.count))]
                default: path = files[Int((h >> 32) % UInt64(files.count))]
                }
                out.append(ToolEvent(id: "\(d.id):demo-\(second)", sessionId: d.id, time: time, tool: tool,
                                     repo: path == nil ? nil : repo, path: path, program: program))
            }
        }
        return out.sorted { $0.time < $1.time }
    }

    static let repos = ["droid-hud", "web", "api", "infra"]
    static let toolTable: [(tool: String, upTo: Int)] = [
        ("Read", 24), ("Execute", 48), ("Script", 66), ("Edit", 80), ("Grep", 88), ("Create", 92), ("LS", 100),
    ]
    static let files = [
        "Sources/App/HUDView.swift", "Sources/Core/Engine.swift", "Sources/Core/Models.swift", "Package.swift",
        "README.md", "Tests/CoreTests/EngineTests.swift", "src/routes/checkout.ts", "src/lib/billing.ts",
        "src/components/Settings.tsx", "docs/onboarding.md", "infra/main.tf", ".github/workflows/ci.yml",
    ]
    static let folders = ["Sources/Core", "Sources", "src/lib", "Tests", "docs", "src/components"]
    static let programs = ["git status", "git diff", "swift build", "swift test", "rg", "ls", "gh pr", "npm test",
                           "pnpm lint", "python3", "git commit", "make"]

    /// FNV-1a, stable across launches (unlike `Hasher`).
    static func hash(_ id: String, _ n: Int) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in id.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        var v = UInt64(bitPattern: Int64(n))
        for _ in 0..<8 { h = (h ^ (v & 0xff)) &* 0x100_0000_01b3; v >>= 8 }
        h ^= h >> 33; h = h &* 0xff51_afd7_ed55_8ccd; h ^= h >> 33
        return h
    }
}
