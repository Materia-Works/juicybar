import XCTest
@testable import JuicyCore

private final class Clock: ModelClock, @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_800_000_000)
    func advance(days: Double) { now += days * 86_400 }
}

private struct StorageFault: Error {}

/// Stands in for the login keychain: it outlives the model, as the keychain outlives the app.
private final class FakeKeychain: LicenseStore {
    var record: LicenseRecord?
    var failsReads = false
    var failsWrites = false
    func load() throws -> LicenseRecord? { if failsReads { throw StorageFault() }; return record }
    func save(_ r: LicenseRecord) throws { if failsWrites { throw StorageFault() }; record = r }
}

private final class FakePolar: LicenseChecking, @unchecked Sendable {
    var answer: LicenseCheck
    var asked: [String] = []
    init(_ answer: LicenseCheck) { self.answer = answer }
    func check(_ key: String) async -> LicenseCheck { asked.append(key); return answer }
}

private final class Defaults: SettingsStore {
    var values: [String: Any] = [:]
    func integer(forKey key: String) -> Int? { values[key] as? Int }
    func bool(forKey key: String) -> Bool? { values[key] as? Bool }
    func set(_ value: Int, forKey key: String) { values[key] = value }
    func set(_ value: Bool, forKey key: String) { values[key] = value }
}

@MainActor
final class LicenseModelTests: XCTestCase {
    private let clock = Clock()
    private let keychain = FakeKeychain()
    private let polar = FakePolar(.valid)

    /// A launch of the app. `defaults` is new unless passed: preferences do not survive a reinstall.
    private func launch(defaults: Defaults = Defaults()) -> LicenseModel {
        LicenseModel(store: keychain, checker: polar, settings: defaults, clock: clock)
    }

    // MARK: Prova

    func testFirstLaunchStartsASevenDayTrial() {
        XCTAssertEqual(launch().state, .trial(daysLeft: 7))
        XCTAssertEqual(keychain.record, LicenseRecord(trialStart: clock.now))
    }

    func testTheCountdownThenTheEndWhileTheAppKeepsRunning() {
        let model = launch()
        var seen: [LicenseState] = []
        for _ in 0..<7 { clock.advance(days: 1); model.refresh(); seen.append(model.state) }
        XCTAssertEqual(seen, [6, 5, 4, 3, 2, 1].map { .trial(daysLeft: $0) } + [.expired])
        XCTAssertFalse(model.state.isUnlocked)
    }

    func testTheLastMomentsStillCountAsOneDay() {
        let model = launch()
        clock.advance(days: 6.999); model.refresh()
        XCTAssertEqual(model.state, .trial(daysLeft: 1))
    }

    func testReinstallingDoesNotRestartTheTrial() {
        _ = launch()
        clock.advance(days: 3)
        XCTAssertEqual(launch().state, .trial(daysLeft: 4))
        clock.advance(days: 30)
        XCTAssertEqual(launch().state, .expired)
    }

    func testAClockSetBackNeverShowsMoreThanSevenDays() {
        _ = launch()
        clock.advance(days: -400)
        XCTAssertEqual(launch().state, .trial(daysLeft: 7))
    }

    func testTheTrialEndedWindowOpensByItselfOnce() {
        let defaults = Defaults()
        XCTAssertTrue(launch(defaults: defaults).claimTrialEndedShow())
        XCTAssertFalse(launch(defaults: defaults).claimTrialEndedShow())
    }

    // MARK: Licenza

    func testAValidLicenceUnlocksAnExpiredTrialAndIsKept() async {
        let model = launch()
        clock.advance(days: 8); model.refresh()
        await model.activate("  JUICY-1234 \n")
        XCTAssertEqual(polar.asked, ["JUICY-1234"])
        XCTAssertEqual(model.state, .licensed)
        XCTAssertEqual(model.activation, .idle)
        XCTAssertEqual(keychain.record?.key, "JUICY-1234")
    }

    func testAfterUnlockingItWorksOfflineForeverWithoutAskingAgain() async {
        await launch().activate("JUICY-1234")
        polar.answer = .unreachable
        clock.advance(days: 4000)
        let model = launch()
        model.refresh()
        XCTAssertEqual(model.state, .licensed)
        XCTAssertEqual(polar.asked.count, 1)
    }

    func testAFailedAttemptChangesOnlyTheMessage() async {
        let model = launch()
        clock.advance(days: 2); model.refresh()
        let before = keychain.record
        for (answer, message) in [(LicenseCheck.notValid, LicenseModel.Activation.notValid), (.unreachable, .unreachable)] {
            polar.answer = answer
            await model.activate("JUICY-1234")
            XCTAssertEqual(model.activation, message)
            XCTAssertEqual(model.state, .trial(daysLeft: 5))
            XCTAssertEqual(keychain.record, before)
        }
        model.clearError()
        XCTAssertEqual(model.activation, .idle)
    }

    func testABlankLicenceAsksNothing() async {
        let model = launch()
        await model.activate(" \n ")
        XCTAssertEqual(polar.asked, [])
        XCTAssertEqual(model.activation, .idle)
    }

    // MARK: Storage faults

    func testAnUnreadableKeychainNeverLocksNorRestartsTheTrial() async {
        await launch().activate("JUICY-1234")
        keychain.failsReads = true
        let model = launch()
        XCTAssertEqual(model.state, .unavailable)
        XCTAssertTrue(model.state.isUnlocked)
        XCTAssertEqual(keychain.record?.key, "JUICY-1234")
        keychain.failsReads = false
        model.refresh()
        XCTAssertEqual(model.state, .licensed)
    }

    func testALicenceThatCouldNotBeSavedUnlocksAnywayAndIsSavedLater() async {
        let model = launch()
        keychain.failsWrites = true
        await model.activate("JUICY-1234")
        XCTAssertEqual(model.state, .licensed)
        XCTAssertNil(keychain.record?.key)
        keychain.failsWrites = false
        model.refresh()
        XCTAssertEqual(keychain.record?.key, "JUICY-1234")
    }
}
