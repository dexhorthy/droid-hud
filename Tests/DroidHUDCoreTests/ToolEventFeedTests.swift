import XCTest
@testable import DroidHUDCore

final class ToolEventFeedTests: XCTestCase {
    private let rel = PathRelativizer(home: "/Users/me", isRepoRoot: { $0 == "/Users/me/code/app" })

    private func line(_ blocks: String, role: String = "assistant", ts: String = "2026-01-15T12:00:00.250Z") -> Data {
        Data(#"{"type":"message","id":"m1","timestamp":"\#(ts)","message":{"role":"\#(role)","content":[\#(blocks)]}}"#.utf8)
    }

    private func toolUse(_ id: String, _ name: String, _ input: String) -> String {
        #"{"type":"tool_use","id":"\#(id)","name":"\#(name)","input":\#(input)}"#
    }

    // MARK: Parser

    func testReadsToolCallsWithRepoRelativePaths() {
        let data = line(#"{"type":"text","text":"Looking at the file"},"#
            + toolUse("t1", "Read", #"{"file_path":"/Users/me/code/app/Sources/Main.swift","offset":1}"#) + ","
            + toolUse("t2", "LS", #"{"directory_path":"/Users/me/notes"}"#))
        let events = TranscriptParser.events(in: data, sessionId: "s1", relativizer: rel)
        XCTAssertEqual(events.map(\.id), ["s1:t1", "s1:t2"])
        XCTAssertEqual(events[0].tool, "Read")
        XCTAssertEqual(events[0].repo, "app")
        XCTAssertEqual(events[0].path, "Sources/Main.swift")
        XCTAssertEqual(events[1].repo, nil)
        XCTAssertEqual(events[1].path, "~/notes", "outside a repo, paths under home start with ~")
        XCTAssertEqual(events[0].time.timeIntervalSince1970, 1_768_478_400.25, accuracy: 0.001)
        XCTAssertEqual(events[0].kind, .read)
    }

    func testIgnoresLinesWithoutToolCalls() {
        XCTAssertTrue(TranscriptParser.events(in: line(#"{"type":"text","text":"hi"}"#), sessionId: "s", relativizer: rel).isEmpty)
        XCTAssertTrue(TranscriptParser.events(in: line(toolUse("t", "Read", "{}"), role: "user"), sessionId: "s", relativizer: rel).isEmpty,
                      "only the droid's own calls count")
        XCTAssertTrue(TranscriptParser.events(in: Data(#"{"type":"session_start","cwd":"/x"}"#.utf8), sessionId: "s", relativizer: rel).isEmpty)
        XCTAssertTrue(TranscriptParser.events(in: Data("{not json \"tool_use\"".utf8), sessionId: "s", relativizer: rel).isEmpty)
    }

    func testCommandsKeepOnlyTheProgram() {
        let p = TranscriptParser.program(fromCommand:)
        XCTAssertEqual(p("git commit -m 'fix the thing'"), "git commit")
        XCTAssertEqual(p("cd /Users/me/code/app && swift build --product App 2>&1"), "swift build")
        XCTAssertEqual(p("FOO=1 BAR=two env rg -n pattern Sources"), "rg")
        XCTAssertEqual(p("/usr/bin/python3 - <<'PY'\nprint(1)\nPY"), "python3")
        XCTAssertEqual(p("# set up\nls -la"), "ls")
        XCTAssertEqual(p("git -C /x status"), "git", "a flag is not a subcommand")
        XCTAssertEqual(p("rg TODO"), "rg", "only known tools get a second word")
        XCTAssertEqual(p("until mkdir /tmp/lock; do sleep 5; done; swift build"), "mkdir", "shell keywords are skipped")
        XCTAssertEqual(p("for f in *.png; do sips $f; done"), "sips")
        XCTAssertNil(p("-u x"), "a flag is never a program")
        XCTAssertNil(p(""))
        XCTAssertNil(p("$(cat x)"))
    }

    /// Commands that carry credentials never put any of them into an event.
    func testSecretsInCommandsNeverReachTheBuffer() throws {
        let commands = [
            "API_KEY=sk-live-123 curl -H 'Authorization: Bearer abc' https://x",
            "export GITHUB_TOKEN=ghp_abcdef && gh pr create",
            "token=abc123 ./deploy.sh",
            "ghp_abcdef0123456789 something",
            "echo $FACTORY_API_KEY | pbcopy",
            "my-token-tool --KEY=value",
        ]
        var ring = EventRing()
        for (i, c) in commands.enumerated() {
            let escaped = String(data: try JSONEncoder().encode(c), encoding: .utf8)!
            ring.append(TranscriptParser.events(in: line(toolUse("t\(i)", "Execute", #"{"command":\#(escaped),"riskLevel":"low"}"#)),
                                                sessionId: "s", relativizer: rel))
        }
        XCTAssertEqual(ring.events.count, commands.count)
        XCTAssertEqual(ring.events.map(\.program), ["curl", "gh pr", "deploy.sh", nil, "echo", nil])
        let dump = String(data: try JSONEncoder().encode(ring.events), encoding: .utf8)!
        for secret in ["KEY=", "key=", "token", "TOKEN", "sk-live", "Bearer", "ghp_", "abc123", "value"] {
            XCTAssertFalse(dump.contains(secret), "\(secret) leaked into \(dump)")
        }
    }

    func testFileContentsAreNeverDecoded() throws {
        let data = line(toolUse("t1", "Create", #"{"file_path":"/Users/me/code/app/.env","content":"PASSWORD=hunter2"}"#) + ","
            + toolUse("t2", "Edit", #"{"file_path":"/Users/me/code/app/a.swift","old_str":"let secretValue = 1","new_str":"x"}"#))
        let events = TranscriptParser.events(in: data, sessionId: "s", relativizer: rel)
        let dump = String(data: try JSONEncoder().encode(events), encoding: .utf8)!
        XCTAssertEqual(events.map(\.path), [".env", "a.swift"])
        XCTAssertFalse(dump.contains("hunter2"))
        XCTAssertFalse(dump.contains("secretValue"))
    }

    func testScriptsAddTheirLiteralPaths() throws {
        let script = """
        const r = await tools.Read({file_path: '/Users/me/code/app/README.md'});
        await tools.Edit({ file_path: "/Users/me/code/app/a.swift", old_str: 'x', new_str: 'y' });
        await tools.Read({file_path: `${dir}/b.swift`});
        await tools.Read({file_path: '/Users/me/code/app/README.md'});
        await tools.Execute({command: 'TOKEN=abc git push', riskLevel: 'low'});
        """
        let escaped = String(data: try JSONEncoder().encode(script), encoding: .utf8)!
        let events = TranscriptParser.events(in: line(toolUse("t1", "Script", #"{"script":\#(escaped)}"#)), sessionId: "s", relativizer: rel)
        XCTAssertEqual(events.map(\.tool), ["Script", "Read", "Edit"], "template paths are skipped and each path counts once")
        XCTAssertEqual(events.map(\.path), [nil, "README.md", "a.swift"])
        XCTAssertEqual(Set(events.map(\.id)).count, 3)
        let dump = String(data: try JSONEncoder().encode(events), encoding: .utf8)!
        XCTAssertFalse(dump.contains("TOKEN"))
    }

    func testRelativizerFindsTheRepoRoot() {
        XCTAssertEqual(rel.locate("/Users/me/code/app").path, ".")
        XCTAssertEqual(rel.locate("/Users/me/code/app/").repo, "app")
        XCTAssertEqual(rel.locate("/Users/me/code/app/x/y/z.txt").path, "x/y/z.txt")
        XCTAssertEqual(rel.locate("/tmp/x.png").path, "/tmp/x.png")
        XCTAssertEqual(rel.locate("relative/file").path, "relative/file")
        XCTAssertEqual(rel.locate("/Users/me").path, "~")
    }

    // MARK: Ring

    func testRingKeepsTheNewestAndDropsRepeats() {
        var ring = EventRing(capacity: 3)
        func e(_ i: Int) -> ToolEvent { ToolEvent(id: "e\(i)", sessionId: "s", time: Date(timeIntervalSince1970: Double(i)), tool: "Read") }
        XCTAssertEqual(ring.append([e(1), e(2)]), 2)
        XCTAssertEqual(ring.append([e(2)]), 0)
        ring.append([e(5), e(4), e(3)])
        XCTAssertEqual(ring.events.map(\.id), ["e3", "e4", "e5"], "sorted by time, oldest dropped")
        XCTAssertEqual(ring.append([e(1)]), 1, "a dropped id can come back")
        XCTAssertEqual(ring.events.count, 3)
    }

    // MARK: Tailer

    func testTailerReadsOnlyNewCompleteLines() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tailer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("abc-123.jsonl").path
        XCTAssertEqual(TranscriptTailer.sessionId(forPath: path), "abc-123")
        try Data("one\ntwo\nthr".utf8).write(to: URL(fileURLWithPath: path))
        let tailer = TranscriptTailer(seedBytes: 1024)
        XCTAssertEqual(tailer.readNewLines(path: path).map { String(decoding: $0, as: UTF8.self) }, ["one", "two"])
        XCTAssertEqual(tailer.readNewLines(path: path), [])
        let h = try XCTUnwrap(FileHandle(forWritingAtPath: path))
        h.seekToEndOfFile(); h.write(Data("ee\nfour\n".utf8)); try h.close()
        XCTAssertEqual(tailer.readNewLines(path: path).map { String(decoding: $0, as: UTF8.self) }, ["three", "four"],
                       "a partial line is held until it ends")
        try Data("new\n".utf8).write(to: URL(fileURLWithPath: path))
        XCTAssertEqual(tailer.readNewLines(path: path).map { String(decoding: $0, as: UTF8.self) }, ["new"], "a shrunk file starts over")
    }

    func testTailerSeedsFromTheEndOfLongFiles() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("seed-\(UUID().uuidString).jsonl").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let body = (0..<100).map { "line-\($0)" }.joined(separator: "\n") + "\n"
        try Data(body.utf8).write(to: URL(fileURLWithPath: path))
        let lines = TranscriptTailer(seedBytes: 30).readNewLines(path: path).map { String(decoding: $0, as: UTF8.self) }
        XCTAssertEqual(lines, ["line-97", "line-98", "line-99"], "starts at a line boundary inside the last 30 bytes")
    }

    func testTailerDropsOversizedLines() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("big-\(UUID().uuidString).jsonl").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        try Data(("a\n" + String(repeating: "x", count: 200)).utf8).write(to: URL(fileURLWithPath: path))
        let tailer = TranscriptTailer(seedBytes: 4096, maxLineBytes: 100)
        XCTAssertEqual(tailer.readNewLines(path: path).count, 1)
        let h = try XCTUnwrap(FileHandle(forWritingAtPath: path))
        h.seekToEndOfFile(); h.write(Data("yyy\nb\n".utf8)); try h.close()
        XCTAssertEqual(tailer.readNewLines(path: path).map { String(decoding: $0, as: UTF8.self) }, ["b"])
    }

    // MARK: Demo

    func testDemoEventsAreStableAndOnlyFromWorkingDroids() {
        let droids = ModeDroid.demo
        let to = ModeDroid.demoNow, from = to.addingTimeInterval(-60)
        let a = DemoToolEvents.events(for: droids, from: from, to: to)
        XCTAssertEqual(a, DemoToolEvents.events(for: droids, from: from, to: to))
        let working = Set(droids.filter { $0.status == .working }.map(\.id))
        XCTAssertFalse(a.isEmpty)
        XCTAssertTrue(a.allSatisfy { working.contains($0.sessionId) && $0.time > from && $0.time <= to })
        XCTAssertEqual(Set(a.map(\.id)).count, a.count)
        let split = DemoToolEvents.events(for: droids, from: from, to: from.addingTimeInterval(30))
            + DemoToolEvents.events(for: droids, from: from.addingTimeInterval(30), to: to)
        XCTAssertEqual(split.map(\.id), a.map(\.id), "consecutive windows neither repeat nor miss events")
    }
}
