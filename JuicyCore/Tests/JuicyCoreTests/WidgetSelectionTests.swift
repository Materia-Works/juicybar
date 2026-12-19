import XCTest
@testable import JuicyCore

final class WidgetSelectionTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func row(_ name: String, _ level: Int, taken: TimeInterval = 0, charging: Bool = false) -> WidgetSnapshot.Row {
        .init(name: name, level: level, isCharging: charging, takenAt: t0.addingTimeInterval(-taken),
              kind: .device, symbol: "iphone")
    }

    private func snapshot(_ rows: [WidgetSnapshot.Row], staleAfter: TimeInterval = 420) -> WidgetSnapshot {
        WidgetSnapshot(generatedAt: t0, staleAfter: staleAfter, rows: rows)
    }

    func testSmallShowsTheFourLowestAndMediumTheFiveLowest() {
        let s = snapshot([row("A", 90), row("B", 10), row("C", 55), row("D", 30), row("E", 20), row("F", 70), row("G", 5)])
        XCTAssertEqual(s.items(for: .small, at: t0).map(\.name), ["G", "B", "E", "D"])
        XCTAssertEqual(s.items(for: .medium, at: t0).map(\.name), ["G", "B", "E", "D", "C"])
    }

    func testFewerDevicesThanSlotsShowsOnlyThose() {
        let s = snapshot([row("A", 50), row("B", 20)])
        XCTAssertEqual(s.items(for: .small, at: t0).map(\.name), ["B", "A"])
        XCTAssertTrue(snapshot([]).items(for: .medium, at: t0).isEmpty)
    }

    func testTiesBreakByNameSoTheOrderNeverFlickers() {
        let s = snapshot([row("Zeta", 30), row("Alfa", 30)])
        XCTAssertEqual(s.items(for: .small, at: t0).map(\.name), ["Alfa", "Zeta"])
    }

    func testColourBandFollowsTheLevel() {
        let s = snapshot([row("ok", 40), row("warn", 39), row("bad", 14)])
        let bands = Dictionary(uniqueKeysWithValues: s.items(for: .small, at: t0).map { ($0.name, $0.band) })
        XCTAssertEqual(bands, ["ok": .ok, "warn": .warn, "bad": .bad])
    }

    func testStaleIsDecidedAtDrawTimeNotAtWriteTime() {
        let s = snapshot([row("iPhone", 12, taken: 60)], staleAfter: 420)
        XCTAssertFalse(s.items(for: .small, at: t0)[0].isStale)
        let later = t0.addingTimeInterval(600)   // the app is not running; the row keeps ageing
        let item = s.items(for: .small, at: later)[0]
        XCTAssertTrue(item.isStale)
        XCTAssertEqual(item.age, 660, accuracy: 0.001)
    }

    func testStaleRowsStayInTheSelectionFlaggedNotDropped() {
        let s = snapshot([row("old", 8, taken: 3600), row("fresh", 60)])
        let items = s.items(for: .small, at: t0)
        XCTAssertEqual(items.map(\.name), ["old", "fresh"])
        XCTAssertEqual(items.map(\.isStale), [true, false])
    }

    func testFutureTimestampNeverGivesNegativeAge() {
        let s = snapshot([row("x", 50, taken: -30)])
        XCTAssertEqual(s.items(for: .small, at: t0)[0].age, 0)
    }
}
