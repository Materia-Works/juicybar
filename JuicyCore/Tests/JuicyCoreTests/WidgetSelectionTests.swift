import XCTest
@testable import JuicyCore

final class WidgetSelectionTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func row(_ name: String, _ level: Int, taken: TimeInterval = 0, charging: Bool = false,
                     kind: WidgetSnapshot.Kind = .device) -> WidgetSnapshot.Row {
        .init(name: name, level: level, isCharging: charging, takenAt: t0.addingTimeInterval(-taken),
              kind: kind, symbol: "iphone")
    }

    private func snapshot(_ rows: [WidgetSnapshot.Row], staleAfter: TimeInterval = 420) -> WidgetSnapshot {
        WidgetSnapshot(generatedAt: t0, staleAfter: staleAfter, rows: rows)
    }

    func testEveryWidgetKeepsThePanelOrderWhateverTheLevels() {
        let names = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J"]
        let s = snapshot(zip(names, [90, 10, 55, 30, 20, 70, 5, 40, 80, 1]).map { row($0, $1) })
        XCTAssertEqual(s.items(for: .small, at: t0).map(\.name), ["A", "B", "C", "D"])
        XCTAssertEqual(s.items(for: .medium, at: t0).map(\.name), ["A", "B", "C", "D", "E"])
        XCTAssertEqual(s.items(for: .large, at: t0).map(\.name), ["A", "B", "C", "D", "E", "F", "G", "H", "I"])
    }

    func testLargeSplitsTheRowsIntoThePanelSections() {
        let s = snapshot([row("iPad", 100), row("iPhone", 72), row("Mouse", 52, kind: .accessory), row("MacBook", 9, kind: .mac)])
        let sections = s.sections(for: .large, at: t0)
        XCTAssertEqual(sections.map(\.kind), [.device, .accessory, .mac])
        XCTAssertEqual(sections.map { $0.items.map(\.name) }, [["iPad", "iPhone"], ["Mouse"], ["MacBook"]])
    }

    func testSectionsWithNothingToShowAreAbsent() {
        let s = snapshot([row("Mouse", 52, kind: .accessory)])
        XCTAssertEqual(s.sections(for: .large, at: t0).map(\.kind), [.accessory])
        XCTAssertTrue(snapshot([]).sections(for: .large, at: t0).isEmpty)
    }

    func testFewerDevicesThanSlotsShowsOnlyThose() {
        let s = snapshot([row("A", 50), row("B", 20)])
        XCTAssertEqual(s.items(for: .small, at: t0).map(\.name), ["A", "B"])
        XCTAssertTrue(snapshot([]).items(for: .medium, at: t0).isEmpty)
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
