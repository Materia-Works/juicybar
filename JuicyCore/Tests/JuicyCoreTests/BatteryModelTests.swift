import XCTest
@testable import JuicyCore

private struct FakeClock: ModelClock { var now: Date }

private final class FakeSource: BatterySource, @unchecked Sendable {
    var items: [(id: String, kind: SourceKind, name: String, level: Int, charging: Bool)]
    init(_ items: [(id: String, kind: SourceKind, name: String, level: Int, charging: Bool)]) { self.items = items }
    func readings(at now: Date) async -> [Reading] {
        items.map { Reading(sourceID: $0.id, kind: $0.kind, name: $0.name, level: $0.level,
                            isCharging: $0.charging, timestamp: now) }
    }
}

final class BatteryModelTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(level: Int, charging: Bool = false) async -> PanelState {
        let model = BatteryModel(
            sources: [FakeSource([("mac", .mac, "MacBook Pro", level, charging)])],
            clock: FakeClock(now: t0))
        await model.refresh()
        return model.panelState
    }

    func testBeforeAnyRefreshPanelIsEmpty() {
        let model = BatteryModel(sources: [], clock: FakeClock(now: t0))
        XCTAssertEqual(model.panelState, .empty)
    }

    func testMacReadingLandsInThisMacGroupWithLevelAndName() async {
        let s = await state(level: 91)
        XCTAssertEqual(s.groups.map(\.kind), [.thisMac])
        let row = s.groups[0].rows[0]
        XCTAssertEqual(row.displayName, "MacBook Pro")
        XCTAssertEqual(row.level, 91)
    }

    func testColourBandBoundaries() async {
        let expectations: [(Int, ColourBand)] = [
            (100, .ok), (40, .ok), (39, .warn), (15, .warn), (14, .bad), (0, .bad)]
        for (level, band) in expectations {
            let s = await state(level: level)
            XCTAssertEqual(s.groups[0].rows[0].band, band, "level \(level)")
        }
    }

    func testChargingFlagIsReported() async {
        let on = await state(level: 50, charging: true)
        let off = await state(level: 50, charging: false)
        XCTAssertTrue(on.groups[0].rows[0].isCharging)
        XCTAssertFalse(off.groups[0].rows[0].isCharging)
    }

    func testLastUpdatedComesFromClock() async {
        let s = await state(level: 50)
        XCTAssertEqual(s.lastUpdated, t0)
    }

    func testGroupsAppearInFixedOrderAndEmptyOnesAreOmitted() async {
        let model = BatteryModel(sources: [FakeSource([
            ("mac", .mac, "Mac", 80, false),
            ("kb", .accessory, "Magic Keyboard", 62, false),
            ("ip", .device, "iPhone", 75, false)])], clock: FakeClock(now: t0))
        await model.refresh()
        XCTAssertEqual(model.panelState.groups.map(\.kind), [.devices, .accessories, .thisMac])

        let macOnly = await state(level: 10)
        XCTAssertEqual(macOnly.groups.count, 1)
    }

    func testRefreshReplacesPreviousReadingOfSameSource() async {
        let source = FakeSource([("mac", .mac, "Mac", 80, false)])
        let model = BatteryModel(sources: [source], clock: FakeClock(now: t0))
        await model.refresh()
        source.items = [("mac", .mac, "Mac", 30, true)]
        await model.refresh()
        let rows = model.panelState.groups[0].rows
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].level, 30)
        XCTAssertTrue(rows[0].isCharging)
    }

    func testMenuBarStateIsNeutral() {
        let model = BatteryModel(sources: [], clock: FakeClock(now: t0))
        XCTAssertEqual(model.menuBarState, .neutral)
    }
}

extension BatteryModelTests {
    func testAccessoryAppearsUpdatesAndDisappears() async {
        let source = FakeSource([("kb", .accessory, "Magic Keyboard", 62, false)])
        let model = BatteryModel(sources: [source], clock: FakeClock(now: t0))
        await model.refresh()
        var rows = model.panelState.groups.first { $0.kind == .accessories }?.rows
        XCTAssertEqual(rows?.map(\.displayName), ["Magic Keyboard"])
        XCTAssertEqual(rows?.map(\.level), [62])

        source.items = [("kb", .accessory, "Magic Keyboard", 55, false)]
        await model.refresh()
        rows = model.panelState.groups.first { $0.kind == .accessories }?.rows
        XCTAssertEqual(rows?.map(\.level), [55])

        source.items = []
        await model.refresh()
        // A source that stops reporting is dropped (Ultima lettura greying arrives with #5).
        XCTAssertNil(model.panelState.groups.first { $0.kind == .accessories })
    }
}
