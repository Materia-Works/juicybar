import XCTest
@testable import JuicyCore

final class AddDeviceStateTests: XCTestCase {
    private let phone = DeviceIdentity(udid: testUDID, name: "iPhone lavoro", deviceClass: "iPhone", productVersion: "27.3")

    private func run(_ events: [AddDeviceState.Event], from start: AddDeviceState = .initial) -> AddDeviceState {
        events.reduce(start) { $0.reduce($1) }
    }

    func testHappyPathForANewDevice() {
        var s = AddDeviceState.initial
        s = s.reduce(.deviceAppeared(phone, alreadyAuthorized: false))
        XCTAssertEqual(s, .waitingForAuthorization(phone, needsUnlock: false))
        s = s.reduce(.authorizationGranted); XCTAssertEqual(s, .enablingWiFi(phone))
        s = s.reduce(.wifiEnabled); XCTAssertEqual(s, .waitingForUnplug(phone))
        s = s.reduce(.cableRemoved); XCTAssertEqual(s, .verifying(phone))
        s = s.reduce(.wifiReadSucceeded); XCTAssertEqual(s, .done(phone))
    }

    func testAnAlreadyAuthorizedDeviceSkipsTheAuthorizationStep() {
        XCTAssertEqual(AddDeviceState.initial.reduce(.deviceAppeared(phone, alreadyAuthorized: true)), .enablingWiFi(phone))
    }

    func testNoCableHintShowsAndClearsWhenADeviceAppears() {
        let hinted = AddDeviceState.initial.reduce(.noCableTimeout)
        XCTAssertEqual(hinted, .waitingForCable(noDataCable: true))
        XCTAssertEqual(hinted.noticeKey, "wizard.notice.noDataCable")
        XCTAssertNil(hinted.reduce(.deviceAppeared(phone, alreadyAuthorized: false)).noticeKey)
    }

    func testDenialTimeoutAndUnplugEndTheAuthorizationStep() {
        let waiting = AddDeviceState.waitingForAuthorization(phone, needsUnlock: false)
        XCTAssertEqual(waiting.reduce(.authorizationDenied), .failed(.denied, phone))
        XCTAssertEqual(waiting.reduce(.authorizationTimedOut), .failed(.trustTimedOut, phone))
        XCTAssertEqual(waiting.reduce(.cableRemoved), .failed(.cableRemoved, phone))
    }

    func testLockedDeviceAsksToUnlockThenClears() {
        let locked = AddDeviceState.waitingForAuthorization(phone, needsUnlock: false).reduce(.authorizationPending(needsUnlock: true))
        XCTAssertEqual(locked.noticeKey, "wizard.notice.unlock")
        XCTAssertNil(locked.reduce(.authorizationPending(needsUnlock: false)).noticeKey)
    }

    func testUnplugBeforeWiFiIsOnIsAFailureButAfterwardsIsProgress() {
        XCTAssertEqual(AddDeviceState.enablingWiFi(phone).reduce(.cableRemoved), .failed(.cableRemoved, phone))
        XCTAssertEqual(AddDeviceState.waitingForUnplug(phone).reduce(.cableRemoved), .verifying(phone))
    }

    func testWiFiRefusalAndStaleRecord() {
        XCTAssertEqual(AddDeviceState.enablingWiFi(phone).reduce(.wifiRefused), .failed(.wifiBlocked, phone))
        XCTAssertEqual(AddDeviceState.enablingWiFi(phone).reduce(.pairingRejected), .waitingForAuthorization(phone, needsUnlock: false))
    }

    func testRetryVerifiesAgainWhenOnlyTheWiFiReadFailed() {
        let failed = AddDeviceState.verifying(phone).reduce(.wifiReadFailed)
        XCTAssertEqual(failed, .failed(.notAnswering, phone))
        XCTAssertEqual(failed.reduce(.retry), .verifying(phone))
    }

    func testRetryAfterAnyOtherFailureStartsOver() {
        XCTAssertEqual(AddDeviceState.failed(.denied, phone).reduce(.retry), .initial)
        XCTAssertEqual(AddDeviceState.failed(.serviceUnavailable, nil).reduce(.retry), .initial)
    }

    func testCancelEndsAnyRunningStateAndNeverReopensAFinishedOne() {
        for s: AddDeviceState in [.initial, .waitingForAuthorization(phone, needsUnlock: false), .enablingWiFi(phone),
                                  .waitingForUnplug(phone), .verifying(phone)] {
            XCTAssertEqual(s.reduce(.cancel), .cancelled)
        }
        XCTAssertEqual(AddDeviceState.done(phone).reduce(.cancel), .done(phone))
        XCTAssertEqual(AddDeviceState.failed(.denied, phone).reduce(.cancel), .failed(.denied, phone))
    }

    func testMeaninglessEventsChangeNothing() {
        XCTAssertEqual(AddDeviceState.done(phone).reduce(.authorizationDenied), .done(phone))
        XCTAssertEqual(AddDeviceState.cancelled.reduce(.deviceAppeared(phone, alreadyAuthorized: false)), .cancelled)
        XCTAssertEqual(AddDeviceState.initial.reduce(.wifiEnabled), .initial)
        XCTAssertEqual(AddDeviceState.verifying(phone).reduce(.authorizationGranted), .verifying(phone))
    }

    func testSeveralCandidatesAskTheUserAndOneOrNoneGoBackToWaiting() {
        let other = DeviceIdentity(udid: "U2", name: "iPad", deviceClass: "iPad", productVersion: "27.3")
        let choosing = AddDeviceState.initial.reduce(.choicesOffered([phone, other]))
        XCTAssertEqual(choosing, .choosingDevice([phone, other]))
        XCTAssertEqual(choosing.reduce(.deviceAppeared(other, alreadyAuthorized: false)), .waitingForAuthorization(other, needsUnlock: false))
        XCTAssertEqual(choosing.reduce(.choicesOffered([])), .waitingForCable(noDataCable: false))
        XCTAssertEqual(choosing.reduce(.cancel), .cancelled)
    }

    func testStepsTrackProgress() {
        XCTAssertEqual(AddDeviceState.initial.steps, [.running, .waiting, .waiting, .waiting])
        XCTAssertEqual(AddDeviceState.waitingForAuthorization(phone, needsUnlock: false).steps, [.done, .running, .waiting, .waiting])
        XCTAssertEqual(AddDeviceState.failed(.denied, phone).steps, [.done, .failed, .waiting, .waiting])
        XCTAssertEqual(AddDeviceState.done(phone).steps, [.done, .done, .done, .done])
    }

    /// Every sentence the wizard can show exists in the Italian and the English catalog.
    func testEveryNoticeIsTranslatedIntoItalianAndEnglish() throws {
        let catalog = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("JuicyBar/Resources/AddDevice.xcstrings")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: catalog)) as? [String: Any])
        let strings = try XCTUnwrap(json["strings"] as? [String: [String: Any]])
        let uiKeys = ["wizard.title", "wizard.subtitle", "wizard.step.cable", "wizard.step.authorize", "wizard.step.wifi",
                      "wizard.step.unplug", "wizard.status.waiting", "wizard.button.cancel", "wizard.button.close",
                      "wizard.button.retry"]
        for key in AddDeviceState.allKeys + uiKeys {
            let locs = try XCTUnwrap((strings[key]?["localizations"]) as? [String: [String: Any]], "missing \(key)")
            for lang in ["it", "en"] {
                let value = ((locs[lang]?["stringUnit"]) as? [String: Any])?["value"] as? String
                XCTAssertFalse(value?.isEmpty ?? true, "\(key) has no \(lang) text")
            }
        }
    }

    func testEveryFailureHasItsOwnNotice() {
        let all: [AddDeviceFailure] = [.denied, .trustTimedOut, .cableRemoved, .wifiBlocked, .notAnswering, .serviceUnavailable, .pairingFailed]
        XCTAssertEqual(Set(all.map(AddDeviceState.noticeKey(for:))).count, all.count)
        for f in all { XCTAssertNotNil(AddDeviceState.failed(f, phone).noticeKey) }
    }
}
