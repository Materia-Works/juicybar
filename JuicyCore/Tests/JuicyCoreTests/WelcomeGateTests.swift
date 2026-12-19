import XCTest
@testable import JuicyCore

final class WelcomeGateTests: XCTestCase {
    private final class MemoryStore: SettingsStore {
        var values: [String: Any] = [:]
        func integer(forKey key: String) -> Int? { values[key] as? Int }
        func bool(forKey key: String) -> Bool? { values[key] as? Bool }
        func set(_ value: Int, forKey key: String) { values[key] = value }
        func set(_ value: Bool, forKey key: String) { values[key] = value }
    }

    func testShownOnlyOnFirstLaunch() {
        let store = MemoryStore()
        XCTAssertTrue(WelcomeGate(store: store).claimFirstShow())
        // A later launch (new gate, same storage) does not show it again.
        XCTAssertFalse(WelcomeGate(store: store).claimFirstShow())
    }

    func testStaysDismissedEvenIfNeverClosedCleanly() {
        let store = MemoryStore()
        _ = WelcomeGate(store: store).claimFirstShow()   // app quit while it was open
        XCTAssertFalse(WelcomeGate(store: store).claimFirstShow())
    }

    func testCabledDeviceDoesNotOpenWizardWhileWelcomeIsOpen() {
        let gate = WelcomeGate(store: MemoryStore())
        XCTAssertTrue(gate.allowsAutoOpenWizard)
        _ = gate.claimFirstShow()
        XCTAssertFalse(gate.allowsAutoOpenWizard)
        gate.didClose()
        XCTAssertTrue(gate.allowsAutoOpenWizard)
    }

    func testDoesNotTouchTheLaunchAtLoginFirstLaunchFlag() {
        let store = MemoryStore()
        let settings = AppSettings(store: store)
        _ = WelcomeGate(store: store).claimFirstShow()
        XCTAssertTrue(settings.consumeFirstLaunch())
    }
}
