import XCTest
@testable import JuicyCore

final class AddDeviceWizardTests: XCTestCase {
    private var fast: AddDeviceTimings {
        var t = AddDeviceTimings()
        t.poll = 0.01; t.noCableHint = 0.05; t.trustTimeout = 0.3
        t.verifyWindow = 0.1; t.verifyPause = 0.02
        return t
    }
    private final class Log: @unchecked Sendable {
        private let lock = NSLock(); private var _s: [AddDeviceState] = []
        func add(_ s: AddDeviceState) { lock.withLock { _s.append(s) } }
        var all: [AddDeviceState] { lock.withLock { _s } }
    }

    private func make(_ usb: FakeUSB, known: FakeKnown = FakeKnown(), verify: Bool = true,
                      timings: AddDeviceTimings? = nil) -> (AddDeviceWizard, Log) {
        let wizard = AddDeviceWizard(usb: usb, known: known, verifier: FakeVerifier { verify }, timings: timings ?? fast)
        let log = Log(); wizard.onChange = { log.add($0) }
        return (wizard, log)
    }

    private func until(_ wizard: AddDeviceWizard, _ what: String = "", file: StaticString = #filePath, line: UInt = #line,
                       _ ok: (AddDeviceState) -> Bool) async {
        for _ in 0..<500 { if ok(wizard.state) { return }; try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTFail("timed out waiting for \(what); state is \(wizard.state)", file: file, line: line)
    }
    private func isUnplugStep(_ s: AddDeviceState) -> Bool { if case .waitingForUnplug = s { return true } else { return false } }
    private func isAuthStep(_ s: AddDeviceState) -> Bool { if case .waitingForAuthorization = s { return true } else { return false } }

    func testNewDeviceIsAuthorizedSavedEnabledAndVerified() async throws {
        let phone = ScriptedPhone(); phone.pairScript = ["PairingDialogResponsePending", "PairingDialogResponsePending", "ok"]
        let usb = FakeUSB(devices: [testDevice], phone: phone); let known = FakeKnown()
        let (wizard, log) = make(usb, known: known)
        wizard.start()
        await until(wizard, "unplug step") { self.isUnplugStep($0) }

        // The wizard showed the device's name and version while waiting for the tap.
        XCTAssertTrue(log.all.contains(.waitingForAuthorization(
            DeviceIdentity(udid: testUDID, name: "Test Phone", deviceClass: "iPhone", productVersion: "27.3"), needsUnlock: false)))
        XCTAssertTrue(phone.wifiEnabled)
        XCTAssertEqual(known.udids, [testUDID])
        let saved = try XCTUnwrap(usb.saved.first, "the new record must be handed to usbmuxd's store")
        XCTAssertEqual(usb.saved.count, 1)
        XCTAssertEqual(saved.device, testDevice)
        let hostID = try XCTUnwrap((phone.pairRequests.last?["PairRecord"] as? [String: Any])?["HostID"] as? String)
        XCTAssertEqual(saved.record.record.hostID, hostID, "the stored record is the one the device accepted")
        XCTAssertGreaterThanOrEqual(phone.pairRequests.count, 3, "kept asking until the user tapped")

        usb.devices = []                                  // user unplugs
        await until(wizard, "done") { if case .done = $0 { return true } else { return false } }
        XCTAssertEqual(wizard.state.steps, [.done, .done, .done, .done])
        XCTAssertTrue(usb.channels.allSatisfy(\.isClosed), "every cable channel is closed at the end")
    }

    func testAlreadyAuthorizedDeviceSkipsPairingAndJustEnablesWiFi() async throws {
        let record = Synthetic.record()
        let usb = FakeUSB(devices: [testDevice], records: [testUDID: record], phone: ScriptedPhone(pairedHostID: record.hostID))
        let (wizard, log) = make(usb)
        wizard.start()
        await until(wizard, "unplug step") { self.isUnplugStep($0) }
        XCTAssertTrue(usb.phone.wifiEnabled)
        XCTAssertTrue(usb.phone.pairRequests.isEmpty, "no Pair request for a device we already hold a record for")
        XCTAssertTrue(usb.saved.isEmpty)
        XCTAssertFalse(log.all.contains { self.isAuthStep($0) })
    }

    func testNonAutorizzareStopsTheWizardWithoutSavingAnything() async {
        let phone = ScriptedPhone(); phone.pairScript = ["PairingDialogResponsePending", "UserDeniedPairing"]
        let usb = FakeUSB(devices: [testDevice], phone: phone); let known = FakeKnown()
        let (wizard, _) = make(usb, known: known)
        wizard.start()
        await until(wizard, "denied") { if case .failed(.denied, _) = $0 { return true } else { return false } }
        XCTAssertTrue(usb.saved.isEmpty); XCTAssertTrue(known.udids.isEmpty); XCTAssertFalse(phone.wifiEnabled)
    }

    func testNobodyTappingTimesOut() async {
        let phone = ScriptedPhone(); phone.pairScript = ["PairingDialogResponsePending"]
        let usb = FakeUSB(devices: [testDevice], phone: phone)
        let (wizard, _) = make(usb)
        wizard.start()
        await until(wizard, "trust timeout") { if case .failed(.trustTimedOut, _) = $0 { return true } else { return false } }
        XCTAssertTrue(usb.saved.isEmpty)
    }

    func testUnpluggingWhileWaitingForTheTapFailsAsCableRemoved() async {
        let phone = ScriptedPhone(); phone.pairScript = ["PairingDialogResponsePending"]
        let usb = FakeUSB(devices: [testDevice], phone: phone)
        var t = fast; t.trustTimeout = 5
        let (wizard, _) = make(usb, timings: t)
        wizard.start()
        await until(wizard, "authorization step") { self.isAuthStep($0) }
        usb.devices = []
        await until(wizard, "cable removed") { if case .failed(.cableRemoved, _) = $0 { return true } else { return false } }
        XCTAssertTrue(usb.saved.isEmpty)
    }

    func testChargeOnlyCableShowsTheHintThenRecoversWhenADeviceAppears() async {
        let usb = FakeUSB(devices: [])
        let (wizard, log) = make(usb)
        wizard.start()
        await until(wizard, "no-data hint") { $0 == .waitingForCable(noDataCable: true) }
        XCTAssertEqual(wizard.state.noticeKey, "wizard.notice.noDataCable")
        XCTAssertEqual(usb.openCount, 0, "nothing to talk to")
        usb.devices = [testDevice]
        await until(wizard, "authorization after the real cable") { self.isAuthStep($0) || self.isUnplugStep($0) }
        XCTAssertNotNil(log.all.first { $0.device != nil })
        wizard.cancel()
    }

    func testLockedDeviceAsksToBeUnlockedThenContinues() async {
        let phone = ScriptedPhone(); phone.pairScript = ["PasswordProtected", "PasswordProtected", "ok"]
        let usb = FakeUSB(devices: [testDevice], phone: phone)
        let (wizard, log) = make(usb)
        wizard.start()
        await until(wizard, "unplug step") { self.isUnplugStep($0) }
        XCTAssertTrue(log.all.contains { if case .waitingForAuthorization(_, true) = $0 { return true } else { return false } })
    }

    func testDeviceThatForbidsTheWiFiSettingIsExplained() async {
        let record = Synthetic.record()
        let phone = ScriptedPhone(pairedHostID: record.hostID); phone.prohibitWiFiSetting = true
        let usb = FakeUSB(devices: [testDevice], records: [testUDID: record], phone: phone)
        let (wizard, _) = make(usb)
        wizard.start()
        await until(wizard, "wifi blocked") { if case .failed(.wifiBlocked, _) = $0 { return true } else { return false } }
    }

    func testStaleRecordTriggersAFreshAuthorization() async {
        // The Mac holds a record the phone no longer knows.
        let usb = FakeUSB(devices: [testDevice], records: [testUDID: Synthetic.record()], phone: ScriptedPhone())
        let (wizard, log) = make(usb)
        wizard.start()
        await until(wizard, "unplug step") { self.isUnplugStep($0) }
        XCTAssertTrue(log.all.contains { self.isAuthStep($0) })
        XCTAssertEqual(usb.saved.count, 1)
        XCTAssertTrue(usb.phone.wifiEnabled)
    }

    func testUnplugThenWiFiSilenceExplainsWhatToCheckAndRetryCanSucceed() async {
        let usb = FakeUSB(devices: [testDevice]); let answers = AnswerBox(false)
        let wizard = AddDeviceWizard(usb: usb, known: FakeKnown(), verifier: FakeVerifier { answers.value }, timings: fast)
        wizard.start()
        await until(wizard, "unplug step") { self.isUnplugStep($0) }
        usb.devices = []
        await until(wizard, "not answering") { if case .failed(.notAnswering, _) = $0 { return true } else { return false } }
        XCTAssertEqual(wizard.state.noticeKey, "wizard.fail.notAnswering")
        answers.value = true
        wizard.retry()
        await until(wizard, "done after retry") { if case .done = $0 { return true } else { return false } }
        XCTAssertEqual(usb.saved.count, 1, "retry re-checked Wi-Fi only; it did not pair again")
    }

    func testSystemServiceDownIsReported() async {
        let usb = FakeUSB(); usb.listError = .unreachable
        let (wizard, _) = make(usb)
        wizard.start()
        await until(wizard, "service unavailable") { if case .failed(.serviceUnavailable, _) = $0 { return true } else { return false } }
    }

    func testFailingToStoreTheRecordFailsTheWizardAndRegistersNothing() async {
        let usb = FakeUSB(devices: [testDevice]); usb.saveError = .refused("SavePairRecord")
        let known = FakeKnown()
        let (wizard, _) = make(usb, known: known)
        wizard.start()
        await until(wizard, "pairing failed") { if case .failed(.pairingFailed, _) = $0 { return true } else { return false } }
        XCTAssertTrue(known.udids.isEmpty)
        XCTAssertFalse(usb.phone.wifiEnabled)
    }

    private func isPairingFailed(_ s: AddDeviceState) -> Bool {
        if case .failed(.pairingFailed, _) = s { return true } else { return false }
    }

    func testDeviceWithoutAPublicKeyFailsBeforeAnyPairRequest() async {
        let phone = ScriptedPhone(); phone.withholdPublicKey = true
        let usb = FakeUSB(devices: [testDevice], phone: phone); let known = FakeKnown()
        let (wizard, _) = make(usb, known: known)
        wizard.start()
        await until(wizard, "pairing failed") { self.isPairingFailed($0) }
        XCTAssertTrue(phone.pairRequests.isEmpty, "no trust prompt without a key to certify")
        XCTAssertTrue(usb.saved.isEmpty); XCTAssertTrue(known.udids.isEmpty)
    }

    func testAnUnexpectedPairRefusalFailsAndSavesNothing() async {
        let phone = ScriptedPhone(); phone.pairScript = ["SessionInactive"]
        let usb = FakeUSB(devices: [testDevice], phone: phone); let known = FakeKnown()
        let (wizard, _) = make(usb, known: known)
        wizard.start()
        await until(wizard, "pairing failed") { self.isPairingFailed($0) }
        XCTAssertTrue(usb.saved.isEmpty); XCTAssertTrue(known.udids.isEmpty); XCTAssertFalse(phone.wifiEnabled)
    }

    /// A device that refuses even the record it just accepted gets one fresh Autorizzazione, not a loop of prompts.
    func testADeviceRejectingEveryRecordIsAskedOnceThenFails() async {
        let phone = ScriptedPhone(); phone.rejectEverySession = true
        let usb = FakeUSB(devices: [testDevice], records: [testUDID: Synthetic.record()], phone: phone)
        let (wizard, _) = make(usb)
        wizard.start()
        await until(wizard, "pairing failed") { self.isPairingFailed($0) }
        try? await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(phone.pairRequests.count, 1)
        XCTAssertFalse(phone.wifiEnabled)
        XCTAssertTrue(self.isPairingFailed(wizard.state))
    }

    func testCancelStopsAskingTheDeviceAndClosesTheChannel() async throws {
        let phone = ScriptedPhone(); phone.pairScript = ["PairingDialogResponsePending"]
        let usb = FakeUSB(devices: [testDevice], phone: phone)
        var t = fast; t.trustTimeout = 30
        let (wizard, _) = make(usb, timings: t)
        wizard.start()
        for _ in 0..<500 where phone.pairRequests.count < 3 { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertGreaterThanOrEqual(phone.pairRequests.count, 3, "the wizard was asking")
        wizard.cancel()
        XCTAssertEqual(wizard.state, .cancelled)
        let channel = try XCTUnwrap(usb.lastChannel)
        for _ in 0..<500 where !channel.isClosed { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(channel.isClosed, "the cable channel is closed once cancelled")
        let after = phone.pairRequests.count
        try await Task.sleep(nanoseconds: 150_000_000)
        XCTAssertEqual(phone.pairRequests.count, after, "no Pair requests after cancel")
        XCTAssertEqual(wizard.state, .cancelled)
    }

    // MARK: - Which device, and how long to wait

    private let otherDevice = AttachedDevice(udid: "00008120-000B1B2C3D4E5F68", deviceID: 8)

    /// (a) Whoever taps Autorizza and leaves the phone charging can unplug minutes later.
    func testUnpluggingLongAfterAuthorizingStillGetsTheWiFiCheck() async throws {
        let usb = FakeUSB(devices: [testDevice])
        let (wizard, _) = make(usb)
        wizard.start()
        await until(wizard, "unplug step") { self.isUnplugStep($0) }
        try await Task.sleep(nanoseconds: 600_000_000)          // far past any timeout the wizard might have had
        XCTAssertTrue(isUnplugStep(wizard.state), "still waiting for the unplug")
        usb.devices = []
        await until(wizard, "done") { if case .done = $0 { return true } else { return false } }
    }

    /// (b) Opened from the panel while the owner's everyday phone (paired, Wi-Fi on) charges on the cable.
    func testEverydayPhoneOnTheCableIsLeftAloneAndTheNewDeviceIsTheOnePaired() async throws {
        let everyday = Synthetic.record()
        let everydayPhone = ScriptedPhone(pairedHostID: everyday.hostID, wifiEnabled: true)
        let newPhone = ScriptedPhone(); newPhone.deviceName = "New Phone"
        let usb = FakeUSB(devices: [testDevice], records: [testUDID: everyday])
        usb.phones = [testUDID: everydayPhone, otherDevice.udid: newPhone]
        let (wizard, log) = make(usb)
        wizard.start()
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(wizard.state, .waitingForCable(noDataCable: false), "nothing to add yet")
        XCTAssertEqual(everydayPhone.wifiWrites, 0)

        usb.devices = [testDevice, otherDevice]                   // the owner plugs in the phone to add
        await until(wizard, "unplug step") { self.isUnplugStep($0) }
        XCTAssertEqual(wizard.state.device?.name, "New Phone")
        XCTAssertEqual(usb.saved.map(\.device), [otherDevice])
        XCTAssertTrue(newPhone.wifiEnabled)
        XCTAssertEqual(everydayPhone.wifiWrites, 0, "never written to a device that already has Wi-Fi on")
        XCTAssertTrue(everydayPhone.pairRequests.isEmpty)
        XCTAssertFalse(log.all.contains { $0.device?.udid == testUDID })
        wizard.cancel()
    }

    /// A paired device whose Wi-Fi access is still off is a candidate: the wizard enables it.
    func testPairedDeviceWithWiFiOffIsTheCandidate() async {
        let record = Synthetic.record()
        let phone = ScriptedPhone(pairedHostID: record.hostID)
        let usb = FakeUSB(devices: [testDevice], records: [testUDID: record], phone: phone)
        let (wizard, _) = make(usb)
        wizard.start()
        await until(wizard, "unplug step") { self.isUnplugStep($0) }
        XCTAssertEqual(phone.wifiWrites, 1)
        wizard.cancel()
    }

    /// (c) Two devices that both need adding: the user picks.
    func testTwoCandidatesLeadToAChoiceAndOnlyThePickedOneIsPaired() async {
        let first = ScriptedPhone(); first.deviceName = "First"
        let second = ScriptedPhone(); second.deviceName = "Second"
        let usb = FakeUSB(devices: [testDevice, otherDevice])
        usb.phones = [testUDID: first, otherDevice.udid: second]
        let (wizard, _) = make(usb)
        wizard.start()
        await until(wizard, "choice") { if case .choosingDevice = $0 { return true } else { return false } }
        guard case .choosingDevice(let list) = wizard.state else { return }
        XCTAssertEqual(Set(list.map(\.name)), ["First", "Second"])
        XCTAssertEqual(wizard.state.noticeKey, "wizard.notice.choose")
        XCTAssertTrue(first.pairRequests.isEmpty && second.pairRequests.isEmpty, "nothing is asked before the user picks")

        wizard.choose(udid: otherDevice.udid)
        await until(wizard, "unplug step") { self.isUnplugStep($0) }
        XCTAssertEqual(wizard.state.device?.name, "Second")
        XCTAssertTrue(first.pairRequests.isEmpty)
        XCTAssertEqual(usb.saved.map(\.device), [otherDevice])
        wizard.cancel()
    }

    func testChoosingADeviceThatWasNotOfferedDoesNothing() async throws {
        let usb = FakeUSB(devices: [testDevice, otherDevice])
        let (wizard, _) = make(usb)
        wizard.start()
        await until(wizard, "choice") { if case .choosingDevice = $0 { return true } else { return false } }
        wizard.choose(udid: "not-offered")
        try await Task.sleep(nanoseconds: 100_000_000)
        if case .choosingDevice = wizard.state {} else { XCTFail("left the choice: \(wizard.state)") }
        wizard.cancel()
    }

    /// (d) The wanted device is gone: another one on the cable is not taken in its place.
    func testWantedDeviceGoneMeansNoOtherDeviceIsTaken() async throws {
        let usb = FakeUSB(devices: [otherDevice])
        let (wizard, _) = make(usb)
        wizard.start(preferring: testUDID)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertEqual(usb.openCount, 0, "no conversation with the wrong device")
        XCTAssertTrue(usb.phone.pairRequests.isEmpty)
        XCTAssertEqual(wizard.state, .waitingForCable(noDataCable: false))

        usb.devices = [otherDevice, testDevice]                   // the wanted one comes back
        await until(wizard, "wanted device") { $0.device?.udid == testUDID }
        wizard.cancel()
    }

    func testAlreadyOnDeviceIsNotWrittenToEvenWhenExplicitlyWanted() async {
        let record = Synthetic.record()
        let phone = ScriptedPhone(pairedHostID: record.hostID, wifiEnabled: true)
        let usb = FakeUSB(devices: [testDevice], records: [testUDID: record], phone: phone)
        let (wizard, _) = make(usb)
        wizard.start(preferring: testUDID)
        await until(wizard, "unplug step") { self.isUnplugStep($0) }
        XCTAssertEqual(phone.wifiWrites, 0)
        wizard.cancel()
    }
}

private final class AnswerBox: @unchecked Sendable {
    private let lock = NSLock(); private var v: Bool
    init(_ v: Bool) { self.v = v }
    var value: Bool { get { lock.withLock { v } } set { lock.withLock { v = newValue } } }
}
