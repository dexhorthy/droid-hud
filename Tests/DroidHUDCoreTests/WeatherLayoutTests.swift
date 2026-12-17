import XCTest
@testable import DroidHUDCore

final class WeatherLayoutTests: XCTestCase {
    private func d(_ id: String, _ s: ModeStatus, _ ws: String? = "a") -> ModeDroid { ModeDroid(id: id, title: id, status: s, workstream: ws) }

    func testPressureFallsWithWaitingAndErrors() {
        XCTAssertLessThan(WeatherLayout.pressure(waiting: 1, errors: 0, working: 0, idle: 0, done: 0), WeatherLayout.standard)
        XCTAssertLessThan(WeatherLayout.pressure(waiting: 0, errors: 1, working: 0, idle: 0, done: 0), WeatherLayout.standard)
        XCTAssertGreaterThan(WeatherLayout.pressure(waiting: 0, errors: 0, working: 1, idle: 0, done: 2), WeatherLayout.standard)
        XCTAssertLessThan(WeatherLayout.pressure(waiting: 1, errors: 0, working: 10, idle: 10, done: 30), WeatherLayout.standard)
        XCTAssertEqual(WeatherLayout.pressure(waiting: 50, errors: 0, working: 0, idle: 0, done: 0), 960)
        XCTAssertEqual(WeatherLayout.pressure(waiting: 0, errors: 0, working: 0, idle: 0, done: 50), 1040)
    }

    func testSystemsGroupByWorkstreamLowsFirst() {
        let s = WeatherLayout.systems(for: [d("1", .done, "calm"), d("2", .waiting, "hot"), d("3", .working, nil), d("4", .error, "hot")])
        XCTAssertEqual(s.first?.name, "hot")
        XCTAssertEqual(s.first?.letter, "L")
        XCTAssertEqual(s.first?.condition, .storm)
        XCTAssertEqual(s.first?.droidIDs, ["2", "4"])
        XCTAssertTrue(s.dropFirst().allSatisfy { !$0.isLow })
        XCTAssertEqual(Set(s.map(\.name)), ["hot", "calm", WeatherLayout.noWorkstreamName])
    }

    func testBlankWorkstreamIsNoWorkstream() {
        let s = WeatherLayout.systems(for: [d("1", .idle, "  "), d("2", .idle, nil)])
        XCTAssertEqual(s.count, 1)
        XCTAssertEqual(s[0].name, WeatherLayout.noWorkstreamName)
    }

    func testConditions() {
        XCTAssertEqual(WeatherLayout.condition([.done, .waiting]), .storm)
        XCTAssertEqual(WeatherLayout.condition([.error, .working]), .squalls)
        XCTAssertEqual(WeatherLayout.condition([.working, .idle]), .fair)
        XCTAssertEqual(WeatherLayout.condition([.idle, .done]), .calm)
        XCTAssertEqual(WeatherLayout.condition([.done]), .clear)
    }

    func testIsobarsGrowWithDistanceFromStandard() {
        let mild = WeatherLayout.systems(for: [d("1", .working)])[0]
        let deep = WeatherLayout.systems(for: (0..<5).map { d("\($0)", .waiting) })[0]
        XCTAssertEqual(mild.isobars, 1)
        XCTAssertEqual(deep.isobars, 5)
    }

    func testStationsClearTheCentreAndDoNotCollide() {
        let pts = WeatherLayout.stations(count: 40, center: .zero, pitch: 8)
        for p in pts { XCTAssertGreaterThanOrEqual(hypot(Double(p.x), Double(p.y)), WeatherLayout.centreClear - 0.001) }
        var minGap = Double.infinity
        for i in pts.indices { for j in pts.indices where j > i { minGap = min(minGap, hypot(Double(pts[i].x - pts[j].x), Double(pts[i].y - pts[j].y))) } }
        XCTAssertGreaterThan(minGap, 8 * 0.8)
        let r = WeatherLayout.stationRadius(count: 40, pitch: 8)
        for p in pts { XCTAssertLessThanOrEqual(hypot(Double(p.x), Double(p.y)), r) }
    }

    func testChartFitsInsideAndSystemsDoNotOverlap() {
        let rect = CGRect(x: 10, y: 20, width: 400, height: 300)
        for n in [1, 12, 60] {
            let chart = WeatherLayout.chart(WeatherLayout.systems(for: ModeDroid.demo(count: n)), in: rect)
            XCTAssertFalse(chart.systems.isEmpty)
            for s in chart.systems {
                XCTAssertGreaterThanOrEqual(Double(s.center.x) - s.radius, Double(rect.minX) - 0.5, "n=\(n)")
                XCTAssertLessThanOrEqual(Double(s.center.x) + s.radius, Double(rect.maxX) + 0.5, "n=\(n)")
                XCTAssertGreaterThanOrEqual(Double(s.center.y) - s.radius, Double(rect.minY) - 0.5, "n=\(n)")
                XCTAssertLessThanOrEqual(Double(s.center.y) + s.radius, Double(rect.maxY) + 0.5, "n=\(n)")
                XCTAssertEqual(s.stations.count, s.system.droidIDs.count)
            }
            for (i, a) in chart.systems.enumerated() {
                for b in chart.systems.dropFirst(i + 1) {
                    XCTAssertGreaterThanOrEqual(hypot(Double(a.center.x - b.center.x), Double(a.center.y - b.center.y)), a.radius + b.radius, "n=\(n)")
                }
            }
        }
    }

    func testChartUsesBiggerPitchWhenThereIsRoom() {
        let systems = WeatherLayout.systems(for: ModeDroid.demo(count: 12))
        let big = WeatherLayout.chart(systems, in: CGRect(x: 0, y: 0, width: 800, height: 520))
        let small = WeatherLayout.chart(systems, in: CGRect(x: 0, y: 0, width: 224, height: 190))
        XCTAssertGreaterThan(big.pitch, small.pitch)
    }

    func testChartForcesPlacementWhenNothingFits() {
        let chart = WeatherLayout.chart(WeatherLayout.systems(for: ModeDroid.demo(count: 60)), in: CGRect(x: 0, y: 0, width: 40, height: 40))
        XCTAssertEqual(chart.pitch, 6)
        XCTAssertTrue(chart.systems.allSatisfy { $0.spacing == 2.5 })
        XCTAssertFalse(chart.systems.isEmpty)
        for s in chart.systems { XCTAssertTrue(CGRect(x: 0, y: 0, width: 40, height: 40).contains(s.center)) }
    }

    func testEmptyChart() {
        XCTAssertTrue(WeatherLayout.chart([], in: CGRect(x: 0, y: 0, width: 100, height: 100)).systems.isEmpty)
        XCTAssertEqual(WeatherLayout.forecast([]), "CLEAR SKIES")
    }

    func testIsobarStaysNearRadiusAndIsStable() {
        let a = WeatherLayout.isobar(center: .zero, radius: 50, seed: WeatherLayout.seed("billing"))
        let b = WeatherLayout.isobar(center: .zero, radius: 50, seed: WeatherLayout.seed("billing"))
        XCTAssertEqual(a, b)
        for p in a { XCTAssertEqual(hypot(Double(p.x), Double(p.y)), 50, accuracy: 4.01) }
    }

    func testForecast() {
        let s = WeatherLayout.systems(for: [d("1", .waiting, "billing"), d("2", .waiting, "web"), d("3", .done, "x")])
        XCTAssertTrue(WeatherLayout.forecast(s).hasPrefix("STORM OVER "))
        XCTAssertTrue(WeatherLayout.forecast(s).hasSuffix(" +1"))
        XCTAssertEqual(WeatherLayout.forecast(WeatherLayout.systems(for: [d("1", .working)])), "FAIR WEATHER")
        let mixed = WeatherLayout.systems(for: [d("1", .waiting, nil), d("2", .waiting, nil), d("3", .waiting, "web")])
        XCTAssertEqual(WeatherLayout.forecast(mixed), "STORM OVER WEB +1")
        XCTAssertEqual(WeatherLayout.forecast(WeatherLayout.systems(for: [d("1", .waiting, nil)])), "STORM OVER UNASSIGNED")
        XCTAssertEqual(WeatherLayout.forecast(WeatherLayout.systems(for: [d("1", .done)])), "SETTLED")
    }
}
