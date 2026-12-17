import XCTest
@testable import DroidHUDCore

final class ToolEventFeedTests: XCTestCase {
    private let rel = PathRelativizer(home: "/Users/me")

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
        let data = line(toolUse("t1", "Create", #"{"file_path":"/Users/me/code/app/notes.txt","content":"PASSWORD=hunter2"}"#) + ","
            + toolUse("t2", "Edit", #"{"file_path":"/Users/me/code/app/a.swift","old_str":"let secretValue = 1","new_str":"x"}"#))
        let events = TranscriptParser.events(in: data, sessionId: "s", relativizer: rel, cwd: "/Users/me/code/app")
        let dump = String(data: try JSONEncoder().encode(events), encoding: .utf8)!
        XCTAssertEqual(events.map(\.path), ["notes.txt", "a.swift"])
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
        let events = TranscriptParser.events(in: line(toolUse("t1", "Script", #"{"script":\#(escaped)}"#)), sessionId: "s", relativizer: rel,
                                                cwd: "/Users/me/code/app")
        XCTAssertEqual(events.map(\.tool), ["Script", "Read", "Edit"], "template paths are skipped and each path counts once")
        XCTAssertEqual(events.map(\.path), [nil, "README.md", "a.swift"])
        XCTAssertEqual(Set(events.map(\.id)).count, 3)
        let dump = String(data: try JSONEncoder().encode(events), encoding: .utf8)!
        XCTAssertFalse(dump.contains("TOKEN"))
    }

    func testRelativizerUsesOnlyStrings() {
        // None of these paths exist; results come from the strings and the session's folder alone.
        let r = PathRelativizer(home: "/Users/me")
        let cwd = "/Users/me/code/app"
        XCTAssertEqual(r.locate("/Users/me/code/app", cwd: cwd)?.path, ".")
        XCTAssertEqual(r.locate("/Users/me/code/app/", cwd: cwd)?.repo, "app")
        XCTAssertEqual(r.locate("/Users/me/code/app/x/y/z.txt", cwd: cwd)?.path, "x/y/z.txt")
        XCTAssertEqual(r.locate("relative/file", cwd: cwd)?.repo, "app")
        XCTAssertEqual(r.locate("/Users/me/wt/other/Sources/A/B.swift", cwd: cwd).map { [$0.repo, $0.path] },
                       ["other", "Sources/A/B.swift"], "a usual top-level folder marks a repository")
        XCTAssertEqual(r.locate("/Users/me/wt/other/Package.swift", cwd: "/Users/me")?.repo, "other")
        XCTAssertEqual(r.locate("/Users/me/src/thing", cwd: nil)?.path, "~/src/thing", "the home folder is never a repository")
        XCTAssertEqual(r.locate("/Users/me/notes/a.md", cwd: "/Users/me")?.path, "~/notes/a.md", "a home cwd is not a repository")
        XCTAssertEqual(r.locate("/tmp/x.png")?.path, "/tmp/x.png")
        XCTAssertEqual(r.locate("/Users/me")?.path, "~")
    }

    func testPathsThatNameCredentialsAreDropped() {
        let r = PathRelativizer(home: "/Users/me")
        for p in ["/tmp/ghp_abc.txt", "/Users/me/app/.env", "/Users/me/app/.env.local", "/Users/me/.ssh/id_rsa",
                  "/Users/me/app/secrets/prod.json", "/Users/me/x/sk-live-1.txt", "/Users/me/app/certs/server.pem",
                  "/Users/me/.aws/credentials", "/Users/me/x/my_api_key.txt", "/Users/me/x/token.txt"] {
            XCTAssertNil(r.locate(p), p)
        }
        XCTAssertNotNil(r.locate("/Users/me/app/Sources/CredentialResolver.swift"))
        XCTAssertNotNil(r.locate("/Users/me/app/docs/tasks/TASK-12.md"), "sk- only counts at the start of a name")
        let events = TranscriptParser.events(in: line(toolUse("t1", "Read", #"{"file_path":"/Users/me/code/app/.env"}"#)),
                                             sessionId: "s", relativizer: r)
        XCTAssertEqual(events.map(\.tool), ["Read"])
        XCTAssertNil(events[0].path)
    }

    func testSessionCwdComesFromTheFirstLine() {
        XCTAssertEqual(TranscriptParser.sessionCwd(in: Data(#"{"type":"session_start","id":"x","title":"t","cwd":"/Users/me/code/app"}"#.utf8)),
                       "/Users/me/code/app")
        XCTAssertNil(TranscriptParser.sessionCwd(in: line(toolUse("t", "Read", "{}"))))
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

    private func makeRoot() throws -> (root: String, folder: String) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("sessions-\(UUID().uuidString)").path
        let folder = root + "/-Users-me"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(atPath: root) }
        return (root, folder)
    }

    private func strings(_ lines: [Data]) -> [String] { lines.map { String(decoding: $0, as: UTF8.self) } }

    private func append(_ s: String, to path: String) throws {
        let h = try XCTUnwrap(FileHandle(forWritingAtPath: path))
        try h.seekToEnd(); try h.write(contentsOf: Data(s.utf8)); try h.close()
    }

    func testTailerReadsOnlyNewCompleteLines() throws {
        let (root, folder) = try makeRoot()
        let path = folder + "/abc-123.jsonl"
        XCTAssertEqual(TranscriptTailer.sessionId(forPath: path), "abc-123")
        try Data("one\ntwo\nthr".utf8).write(to: URL(fileURLWithPath: path))
        let tailer = TranscriptTailer(root: root, seedBytes: 1024)
        XCTAssertEqual(strings(tailer.readNewLines(path: path)), ["one", "two"])
        XCTAssertEqual(tailer.readNewLines(path: path), [])
        try append("ee\nfour\n", to: path)
        XCTAssertEqual(strings(tailer.readNewLines(path: path)), ["three", "four"], "a partial line is held until it ends")
        try Data("new\n".utf8).write(to: URL(fileURLWithPath: path))
        XCTAssertEqual(strings(tailer.readNewLines(path: path)), ["new"], "a shrunk file starts over")
        XCTAssertEqual(tailer.recentTranscripts(since: Date().addingTimeInterval(-60)), [path])
    }

    func testTailerSeedsFromTheEndOfLongFiles() throws {
        let (root, folder) = try makeRoot()
        let path = folder + "/seed.jsonl"
        let body = (0..<100).map { "line-\($0)" }.joined(separator: "\n") + "\n"
        try Data(body.utf8).write(to: URL(fileURLWithPath: path))
        XCTAssertEqual(strings(TranscriptTailer(root: root, seedBytes: 30).readNewLines(path: path)), ["line-97", "line-98", "line-99"],
                       "starts at a line boundary inside the last 30 bytes")
    }

    func testTailerDropsOversizedLines() throws {
        let (root, folder) = try makeRoot()
        let path = folder + "/big.jsonl"
        try Data(("a\n" + String(repeating: "x", count: 200)).utf8).write(to: URL(fileURLWithPath: path))
        let tailer = TranscriptTailer(root: root, seedBytes: 4096, maxLineBytes: 100)
        XCTAssertEqual(tailer.readNewLines(path: path).count, 1)
        try append("yyy\nb\n", to: path)
        XCTAssertEqual(strings(tailer.readNewLines(path: path)), ["b"], "a long partial line is dropped")
        try append(String(repeating: "z", count: 150) + "\nc\n", to: path)
        XCTAssertEqual(strings(tailer.readNewLines(path: path)), ["c"], "a long complete line is dropped too")
    }

    func testTailerRefusesSymlinksOut() throws {
        let (root, folder) = try makeRoot()
        let outside = FileManager.default.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outside) }
        try Data("secret line\n".utf8).write(to: outside.appendingPathComponent("x.jsonl"))
        try FileManager.default.createSymbolicLink(atPath: folder + "/link.jsonl", withDestinationPath: outside.path + "/x.jsonl")
        try FileManager.default.createSymbolicLink(atPath: root + "/linked-folder", withDestinationPath: outside.path)
        let tailer = TranscriptTailer(root: root)
        XCTAssertEqual(tailer.readNewLines(path: folder + "/link.jsonl"), [], "a symlinked file is not followed")
        XCTAssertEqual(tailer.readNewLines(path: root + "/linked-folder/x.jsonl"), [], "a symlinked folder is not followed")
        XCTAssertNil(tailer.firstLine(path: folder + "/link.jsonl"))
        XCTAssertEqual(tailer.readNewLines(path: folder + "/../../" + outside.lastPathComponent + "/x.jsonl"), [])
        XCTAssertEqual(tailer.readNewLines(path: outside.path + "/x.jsonl"), [], "only files under the root")
        XCTAssertEqual(tailer.recentTranscripts(since: .distantPast), [])
    }

    func testTailerRefusesPipesWithoutBlocking() throws {
        let (root, folder) = try makeRoot()
        let path = folder + "/pipe.jsonl"
        XCTAssertEqual(mkfifo(path, 0o600), 0)
        let tailer = TranscriptTailer(root: root)
        let start = Date()
        XCTAssertEqual(tailer.readNewLines(path: path), [])
        XCTAssertNil(tailer.firstLine(path: path))
        XCTAssertEqual(tailer.recentTranscripts(since: .distantPast), [])
        XCTAssertLessThan(Date().timeIntervalSince(start), 1, "opening a pipe never waits for a writer")
    }

    func testReaderJoinsPathsToTheSessionFolder() throws {
        let (root, folder) = try makeRoot()
        let path = folder + "/sess-1.jsonl"
        let start = #"{"type":"session_start","id":"sess-1","cwd":"/Users/me/code/app"}"#
        try Data((start + "\n").utf8).write(to: URL(fileURLWithPath: path))
        let reader = TranscriptReader(root: root, home: "/Users/me")
        XCTAssertEqual(reader.readRecent(since: .distantPast), [])
        try append(String(decoding: line(toolUse("t1", "Edit", #"{"file_path":"/Users/me/code/app/x/y.swift"}"#)), as: UTF8.self) + "\n", to: path)
        let events = reader.read(path)
        XCTAssertEqual(events.map(\.sessionId), ["sess-1"])
        XCTAssertEqual(events.first?.repo, "app")
        XCTAssertEqual(events.first?.path, "x/y.swift")
    }

    // MARK: Gate

    func testOldFeedsCannotDeliverAfterAToggle() {
        var gate = EventFeedGate(capacity: 100)
        let live = gate.begin()
        let real = ToolEvent(id: "real", sessionId: "s", time: Date(), tool: "Read", path: "~/private/repo/file")
        XCTAssertTrue(gate.accept([real], from: live))
        let demo = gate.begin()
        XCTAssertTrue(gate.ring.events.isEmpty, "switching feeds empties the buffer")
        // The live watcher's queued seed and flush land after the switch.
        XCTAssertFalse(gate.accept([real], from: live))
        XCTAssertTrue(gate.accept(DemoToolEvents.events(for: ModeDroid.demo, from: ModeDroid.demoNow.addingTimeInterval(-30),
                                                        to: ModeDroid.demoNow), from: demo))
        XCTAssertFalse(gate.ring.events.contains { $0.id == "real" })
        let liveAgain = gate.begin()
        XCTAssertFalse(gate.accept([real], from: demo), "nor can demo events reach a live feed")
        XCTAssertTrue(gate.accept([real], from: liveAgain))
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
