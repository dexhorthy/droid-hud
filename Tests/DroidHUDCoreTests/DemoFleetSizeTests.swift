import XCTest
@testable import DroidHUDCore

final class DemoFleetSizeTests: XCTestCase {
    func testFixedFleetHoldsExactlyTheRequestedDroids() async throws {
        for n in [0, 1, 60] {
            let world = DemoWorld(seed: 5, droids: n)
            let client = DemoTransport.client(world: world)
            let first = try await client.listSessions(limit: 200).sessions
            XCTAssertEqual(first.count, n)
            let snap = try await SnapshotLoader(client: client).load(includeFleet: false, previous: nil)
            let droids = ModeDroid.from(snap.sessions, in: snap)
            // The world ticks on every page request, so offset paging can skip one reordered droid.
            XCTAssertTrue((n - 1)...n ~= droids.count, "\(droids.count) of \(n)")
            XCTAssertEqual(droids.filter { $0.status == .waiting }.count, min(n, 2))
            XCTAssertEqual(Set(first.compactMap(\.title)).count, n, "titles should be distinct")
            for _ in 0..<60 { world.advance() }
            let later = try await client.listSessions(limit: 200).sessions
            XCTAssertEqual(later.count, n, "a fixed fleet should not spawn follow-ups")
        }
    }
}
