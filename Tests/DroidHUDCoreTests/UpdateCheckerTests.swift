import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import DroidHUDCore

private func releaseJSON(_ tag: String, prerelease: Bool = false, draft: Bool = false, assets: [String] = ["DroidHUD-x.dmg", "DroidHUD-x.zip"]) -> String {
    let a = assets.map { #"{"name":"\#($0)","size":10,"browser_download_url":"https://github.com/dexhorthy/droid-hud/releases/download/\#(tag)/\#($0)"}"# }
    return ##"{"tag_name":"\##(tag)","name":"Droid HUD \##(tag)","body":"Highlights\n## Added\r\n- Thing one\n\n\n\n- Thing two","html_url":"https://github.com/dexhorthy/droid-hud/releases/tag/\##(tag)","draft":\##(draft),"prerelease":\##(prerelease),"published_at":"2026-12-01T10:00:00Z","assets":[\##(a.joined(separator: ","))]}"##
}

final class UpdateCheckerTests: XCTestCase {
    func testVersionParsing() {
        XCTAssertEqual(AppVersion("v1.2.3"), AppVersion(major: 1, minor: 2, patch: 3))
        XCTAssertEqual(AppVersion("0.3"), AppVersion(major: 0, minor: 3))
        XCTAssertEqual(AppVersion("2.0.0-beta.2+abc"), AppVersion(major: 2, prerelease: ["beta", "2"]))
        XCTAssertEqual(AppVersion("1.0.0-rc.1")?.description, "1.0.0-rc.1")
        for bad in ["", "v", "1..2", "1.2.3.4", "a.b.c", "1.0.0-", "1.0.0-beta..1", "-1.0.0", "4a044b8"] {
            XCTAssertNil(AppVersion(bad), bad)
        }
    }

    func testSemVerOrdering() {
        let ordered = ["1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.beta", "1.0.0-beta", "1.0.0-beta.2",
                       "1.0.0-beta.11", "1.0.0-rc.1", "1.0.0", "1.0.1", "1.1.0", "2.0.0"].compactMap(AppVersion.init)
        XCTAssertEqual(ordered.count, 11)
        for (a, b) in zip(ordered, ordered.dropFirst()) { XCTAssertLessThan(a, b, "\(a) < \(b)") }
        XCTAssertEqual(ordered.shuffled().sorted(), ordered)
        XCTAssertFalse(AppVersion("1.0.0")! < AppVersion("v1.0")!)
    }

    func testDecodesReleaseAndPicksDMG() throws {
        let r = try JSONDecoder().decode(GitHubRelease.self, from: Data(releaseJSON("v1.2.0").utf8))
        XCTAssertEqual(r.version, AppVersion("1.2.0"))
        XCTAssertEqual(r.preferredDownload?.name, "DroidHUD-x.dmg")
        XCTAssertNotNil(r.publishedAt)
        XCTAssertEqual(r.notesExcerpt(), "Highlights\nAdded\n- Thing one\n\n- Thing two")
        XCTAssertTrue(r.notesExcerpt(limit: 10).hasSuffix("…"))
        XCTAssertLessThanOrEqual(r.notesExcerpt(limit: 10).count, 10)
        let zipOnly = try JSONDecoder().decode(GitHubRelease.self, from: Data(releaseJSON("v1.2.0", assets: ["SHA256SUMS.txt", "DroidHUD-1.2.0.zip"]).utf8))
        XCTAssertEqual(zipOnly.preferredDownload?.name, "DroidHUD-1.2.0.zip")
    }

    func testLatestEndpointAndHeaders() async throws {
        let t = MockTransport { _ in (200, releaseJSON("v0.2.0"), [:]) }
        let result = try await UpdateChecker(currentVersion: "0.1.0", transport: t).check()
        guard case .available(let r, let current) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(r.tagName, "v0.2.0")
        XCTAssertEqual(current, AppVersion("0.1.0"))
        let req = try XCTUnwrap(t.requests.first)
        XCTAssertEqual(req.url?.absoluteString, "https://api.github.com/repos/dexhorthy/droid-hud/releases/latest")
        XCTAssertEqual(req.httpMethod ?? "GET", "GET")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Accept"), "application/vnd.github+json")
        XCTAssertNil(req.value(forHTTPHeaderField: "Authorization"), "never send credentials to GitHub")
        XCTAssertEqual(req.value(forHTTPHeaderField: "User-Agent"), "DroidHUD/0.1.0")
    }

    func testUpToDateAndSkipped() async throws {
        let t = MockTransport { _ in (200, releaseJSON("v0.2.0"), [:]) }
        let same = try await UpdateChecker(currentVersion: "0.2.0", transport: t).check()
        XCTAssertEqual(same, .upToDate(latest: AppVersion("0.2.0"), current: AppVersion("0.2.0")!))
        let newer = try await UpdateChecker(currentVersion: "0.3.0-beta.1", transport: t).check()
        guard case .upToDate = newer else { return XCTFail("\(newer)") }
        let skipped = try await UpdateChecker(currentVersion: "0.1.0", transport: t).check(skipping: "v0.2.0")
        guard case .skipped = skipped else { return XCTFail("\(skipped)") }
        let skippedOlder = try await UpdateChecker(currentVersion: "0.1.0", transport: t).check(skipping: "0.1.5")
        guard case .available = skippedOlder else { return XCTFail("a newer release than the skipped one still shows") }
    }

    func testNoReleasesAndErrors() async throws {
        let none = try await UpdateChecker(transport: MockTransport { _ in (404, #"{"message":"Not Found"}"#, [:]) }).check()
        XCTAssertEqual(none, .noReleases)

        let limited = MockTransport { _ in (403, "{}", ["X-RateLimit-Remaining": "0", "X-RateLimit-Reset": "1800000000"]) }
        do { _ = try await UpdateChecker(transport: limited).check(); XCTFail("expected error") } catch let e as UpdateCheckError {
            XCTAssertEqual(e, .rateLimited(resetAt: Date(timeIntervalSince1970: 1_800_000_000)))
        }
        do { _ = try await UpdateChecker(transport: MockTransport { _ in (500, "", [:]) }).check(); XCTFail() } catch let e as UpdateCheckError {
            XCTAssertEqual(e, .http(500))
        }
        do { _ = try await UpdateChecker(transport: MockTransport { _ in (200, "<html>", [:]) }).check(); XCTFail() } catch let e as UpdateCheckError {
            guard case .decoding = e else { return XCTFail("\(e)") }
        }
        do { _ = try await UpdateChecker(currentVersion: "4a044b8", transport: MockTransport { _ in (200, "", [:]) }).check(); XCTFail() } catch let e as UpdateCheckError {
            XCTAssertEqual(e, .badCurrentVersion("4a044b8"))
        }
    }

    func testPrereleasesOnlyWhenAskedFor() async throws {
        let list = "[\(releaseJSON("v0.3.0-beta.1", prerelease: true)),\(releaseJSON("v0.4.0", draft: true)),\(releaseJSON("v0.2.0")),\(releaseJSON("nightly"))]"
        let t = MockTransport { _ in (200, list, [:]) }
        let result = try await UpdateChecker(currentVersion: "0.2.0", includePrereleases: true, transport: t).check()
        guard case .available(let r, _) = result else { return XCTFail("\(result)") }
        XCTAssertEqual(r.tagName, "v0.3.0-beta.1", "drafts and non-version tags are ignored")
        XCTAssertEqual(t.requests.first?.url?.absoluteString, "https://api.github.com/repos/dexhorthy/droid-hud/releases?per_page=20")

        let releases = try JSONDecoder().decode([GitHubRelease].self, from: Data(list.utf8))
        let stable = UpdateChecker.evaluate(releases, current: AppVersion("0.2.0")!)
        XCTAssertEqual(stable, .upToDate(latest: AppVersion("0.2.0"), current: AppVersion("0.2.0")!))
        XCTAssertEqual(UpdateChecker.evaluate([], current: AppVersion("0.1.0")!), .noReleases)
    }

    func testScheduleIsDue() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        var s = UpdateSchedule()
        XCTAssertTrue(s.isDue(now: now))
        s.lastChecked = now.addingTimeInterval(-3600)
        XCTAssertFalse(s.isDue(now: now))
        s.lastChecked = now.addingTimeInterval(-25 * 3600)
        XCTAssertTrue(s.isDue(now: now))
        s.lastFailure = now.addingTimeInterval(-600)
        XCTAssertFalse(s.isDue(now: now), "back off for an hour after a failure")
        s.lastFailure = nil
        s.lastChecked = now.addingTimeInterval(3600)
        XCTAssertTrue(s.isDue(now: now), "a clock that moved backwards doesn't block checks")
        s.automatic = false
        XCTAssertFalse(s.isDue(now: now))
    }

    func testBuildVersionFromGitDescribe() {
        XCTAssertEqual(AppVersion.forBuild("0.2.0"), AppVersion("0.2.0"))
        XCTAssertEqual(AppVersion.forBuild("v0.2.0-5-gabc1234"), AppVersion("0.2.0"))
        XCTAssertEqual(AppVersion.forBuild("0.2.0-5-gabc1234-dirty"), AppVersion("0.2.0"))
        XCTAssertEqual(AppVersion.forBuild("1.0.0-beta.1"), AppVersion("1.0.0-beta.1"))
        XCTAssertEqual(AppVersion.forBuild("4a044b8", fallback: "0.1.0"), AppVersion("0.1.0"))
        XCTAssertEqual(AppVersion.forBuild(nil, fallback: "0.3.0"), AppVersion("0.3.0"))
    }

    func testVersionConstantIsARelease() {
        XCTAssertNotNil(AppVersion(DroidHUDVersion.current))
        XCTAssertEqual(DroidHUDVersion.repository, "dexhorthy/droid-hud")
    }
}
