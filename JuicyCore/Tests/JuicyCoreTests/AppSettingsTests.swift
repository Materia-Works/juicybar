import XCTest
@testable import JuicyCore

private final class MemoryStore: SettingsStore {
    var ints: [String: Int] = [:]
    var bools: [String: Bool] = [:]
    func integer(forKey key: String) -> Int? { ints[key] }
    func bool(forKey key: String) -> Bool? { bools[key] }
    func set(_ value: Int, forKey key: String) { ints[key] = value }
    func set(_ value: Bool, forKey key: String) { bools[key] = value }
}

final class AppSettingsTests: XCTestCase {
    func testDefaults() {
        let s = AppSettings(store: MemoryStore())
        XCTAssertEqual(s.threshold, AppSettings.defaultThreshold)
        XCTAssertTrue(s.notificationsEnabled)
        XCTAssertTrue(s.showInDock)
    }

    func testChangesSurviveARestart() {
        let store = MemoryStore()
        let first = AppSettings(store: store)
        first.threshold = 30
        first.notificationsEnabled = false
        first.showInDock = false
        let second = AppSettings(store: store)
        XCTAssertEqual(second.threshold, 30)
        XCTAssertFalse(second.notificationsEnabled)
        XCTAssertFalse(second.showInDock)
    }

    func testThresholdIsClampedWhenSetAndWhenLoaded() {
        let store = MemoryStore()
        let s = AppSettings(store: store)
        s.threshold = 99
        XCTAssertEqual(s.threshold, 50)
        XCTAssertEqual(AppSettings(store: store).threshold, 50)
        s.threshold = 0
        XCTAssertEqual(AppSettings(store: store).threshold, 5)
        store.ints["settings.threshold"] = -4
        XCTAssertEqual(AppSettings(store: store).threshold, 5)
    }

    func testFirstLaunchIsReportedOnce() {
        let store = MemoryStore()
        XCTAssertTrue(AppSettings(store: store).consumeFirstLaunch())
        XCTAssertFalse(AppSettings(store: store).consumeFirstLaunch())
    }
}
