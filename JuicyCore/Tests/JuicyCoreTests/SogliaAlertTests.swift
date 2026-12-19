import XCTest
@testable import JuicyCore

private final class MutableClock: ModelClock, @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

private final class PhoneSource: BatterySource, @unchecked Sendable {
    var level = 50
    var charging = false
    var reachable = true
    let clock: MutableClock
    init(clock: MutableClock) { self.clock = clock }
    func readings(at now: Date) async -> [Reading] {
        guard reachable else { return [] }
        return [Reading(sourceID: "phone", kind: .device, name: "iPhone", level: level,
                        isCharging: charging, timestamp: now)]
    }
}

private final class MemoryStore: SettingsStore {
    var ints: [String: Int] = [:]
    var bools: [String: Bool] = [:]
    func integer(forKey key: String) -> Int? { ints[key] }
    func bool(forKey key: String) -> Bool? { bools[key] }
    func set(_ value: Int, forKey key: String) { ints[key] = value }
    func set(_ value: Bool, forKey key: String) { bools[key] = value }
}

private final class FakeNotifier: LowBatteryNotifying {
    var sent: [LowBatteryAlert] = []
    func notify(_ alert: LowBatteryAlert) { sent.append(alert) }
}

final class SogliaAlertTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private var clock: MutableClock!
    private var phone: PhoneSource!
    private var model: BatteryModel!
    private var settings: AppSettings!
    private var notifier: FakeNotifier!
    private var alert: SogliaAlertController!

    override func setUp() {
        clock = MutableClock(t0)
        phone = PhoneSource(clock: clock)
        model = BatteryModel(sources: [phone], clock: clock)   // cadence 300 + grace 120: stale after 420 s
        settings = AppSettings(store: MemoryStore())           // Soglia 20, notifications on
        notifier = FakeNotifier()
        alert = SogliaAlertController(settings: settings, notifier: notifier)
    }

    /// One sweep at the current fake time, then the alert evaluation, as the app does.
    @discardableResult
    private func sweep(level: Int? = nil, charging: Bool = false, advance: TimeInterval = 300) async -> MenuBarState {
        clock.now.addTimeInterval(advance)
        if let level { phone.level = level }
        phone.charging = charging
        await model.refresh()
        return alert.update(model.panelState)
    }

    func testIconNeutralWhenEveryDeviceIsAtOrAboveTheSoglia() async {
        let above = await sweep(level: 50)
        let exactly = await sweep(level: 20)
        XCTAssertEqual(above, .neutral)
        XCTAssertEqual(exactly, .neutral)
        XCTAssertTrue(notifier.sent.isEmpty)
    }

    func testIconRedWithTheLowestPercentage() async {
        let other = SogliaAlertEngine()
        let state = PanelState(groups: [PanelGroup(kind: .devices, rows: [
            row("a", 18), row("b", 9), row("c", 60)])], lastUpdated: nil)
        XCTAssertEqual(other.evaluate(state, threshold: 20).menuBar, .low(percent: 9))
        let icon = await sweep(level: 19)
        XCTAssertEqual(icon, .low(percent: 19))
    }

    func testExactlyOneNotificationPerDownwardCrossing() async {
        await sweep(level: 30)
        await sweep(level: 19)
        await sweep(level: 18)
        await sweep(level: 12)
        XCTAssertEqual(notifier.sent, [LowBatteryAlert(deviceID: "phone", name: "iPhone", level: 19)])
    }

    func testChargingAboveTheSogliaThenDischargingBelowNotifiesAgain() async {
        await sweep(level: 15)
        await sweep(level: 60, charging: true)
        await sweep(level: 55)
        await sweep(level: 19)
        XCTAssertEqual(notifier.sent.map(\.level), [15, 19])
    }

    func testChargingWhileStillBelowRearmsWithoutNotifying() async {
        await sweep(level: 15)
        await sweep(level: 16, charging: true)
        XCTAssertEqual(notifier.sent.count, 1)
        await sweep(level: 14)
        XCTAssertEqual(notifier.sent.map(\.level), [15, 14])
    }

    func testStaleBelowReadingKeepsTheIconRedAndDoesNotNotify() async {
        await sweep(level: 30)
        phone.reachable = false
        // Last reading (30) is above Soglia: never alarms, however old.
        let quiet = await sweep(advance: 600)
        XCTAssertEqual(quiet, .neutral)

        phone.reachable = true
        await sweep(level: 15)                 // fresh, below: one notification
        phone.reachable = false
        let stale = await sweep(advance: 600)  // reading is now older than cadence + grace
        XCTAssertTrue(model.panelState.groups[0].rows[0].isStale)
        XCTAssertEqual(stale, .low(percent: 15))
        XCTAssertEqual(notifier.sent.count, 1)
    }

    func testStaleBelowReadingNeverArmedFiresNothing() {
        let engine = SogliaAlertEngine()
        let out = engine.evaluate(PanelState(groups: [PanelGroup(kind: .devices, rows: [
            row("a", 10, stale: true)])], lastUpdated: nil), threshold: 20)
        XCTAssertEqual(out.menuBar, .low(percent: 10))
        XCTAssertTrue(out.notifications.isEmpty)
    }

    func testStaleReadingDoesNotRearm() {
        let engine = SogliaAlertEngine()
        func eval(_ r: PanelRow) -> SogliaOutcome {
            engine.evaluate(PanelState(groups: [PanelGroup(kind: .devices, rows: [r])], lastUpdated: nil), threshold: 20)
        }
        XCTAssertEqual(eval(row("a", 10)).notifications.count, 1)
        XCTAssertEqual(eval(row("a", 60, stale: true)).notifications.count, 0)   // stale high: no re-arm
        XCTAssertEqual(eval(row("a", 10)).notifications.count, 0)
    }

    func testRaisingTheSogliaAppliesImmediately() async {
        await sweep(level: 30)
        XCTAssertEqual(alert.update(model.panelState), .neutral)
        settings.threshold = 35
        XCTAssertEqual(alert.update(model.panelState), .low(percent: 30))
        XCTAssertEqual(notifier.sent.map(\.level), [30])
    }

    func testLoweringTheSogliaRearms() async {
        await sweep(level: 15)
        settings.threshold = 10
        XCTAssertEqual(alert.update(model.panelState), .neutral)
        settings.threshold = 20
        alert.update(model.panelState)
        XCTAssertEqual(notifier.sent.map(\.level), [15, 15])
    }

    func testNotificationsOffKeepsTheIconRedButSendsNothing() async {
        settings.notificationsEnabled = false
        let icon = await sweep(level: 10)
        XCTAssertEqual(icon, .low(percent: 10))
        XCTAssertTrue(notifier.sent.isEmpty)
        settings.notificationsEnabled = true
        await sweep(level: 9)   // the crossing was consumed while off: no retroactive alert
        XCTAssertTrue(notifier.sent.isEmpty)
    }

    func testDeviceThatLeavesAndComesBackLowNotifiesAgain() {
        let engine = SogliaAlertEngine()
        func eval(_ rows: [PanelRow]) -> SogliaOutcome {
            engine.evaluate(PanelState(groups: rows.isEmpty ? [] : [PanelGroup(kind: .devices, rows: rows)],
                                       lastUpdated: nil), threshold: 20)
        }
        XCTAssertEqual(eval([row("a", 10)]).notifications.count, 1)
        _ = eval([])
        XCTAssertEqual(eval([row("a", 10)]).notifications.count, 1)
    }

    private func row(_ id: String, _ level: Int, stale: Bool = false) -> PanelRow {
        PanelRow(id: id, displayName: id, level: level, band: ColourBand(level: level), isCharging: false,
                 symbol: nil, parts: nil, age: stale ? 1000 : 0, isStale: stale)
    }
}
