import XCTest
@testable import JuicyCore

final class LockdownPairingTests: XCTestCase {
    private func pending() throws -> PendingPairing {
        try PendingPairing(devicePublicKeyPEM: syntheticDevicePublicKeyPEM, systemBUID: "BUID", wifiMAC: nil)
    }

    func testIntroductionReadsNameVersionAndKeyBeforePairing() async throws {
        let intro = try await LockdownPairing.introduce(over: ScriptedPhone().makeChannel(), udid: testUDID)
        XCTAssertEqual(intro.identity, DeviceIdentity(udid: testUDID, name: "Test Phone", deviceClass: "iPhone", productVersion: "27.3"))
        XCTAssertEqual(intro.devicePublicKeyPEM, syntheticDevicePublicKeyPEM)
        XCTAssertEqual(intro.wifiMAC, "00:00:00:00:00:02")
    }

    func testPairOutcomesFollowTheDevicesAnswer() async throws {
        let p = try pending()
        let cases: [(String, LockdownPairing.Attempt)] = [
            ("PairingDialogResponsePending", .pending), ("PasswordProtected", .locked),
            ("UserDeniedPairing", .denied), ("ok", .paired(escrowBag: Data([9, 9, 9]))),
        ]
        for (script, expected) in cases {
            let phone = ScriptedPhone(); phone.pairScript = [script]
            let outcome = try await LockdownPairing.attemptPair(over: phone.makeChannel(), p)
            XCTAssertEqual(outcome, expected, script)
        }
    }

    func testUnknownPairErrorSurfacesAsRefusal() async throws {
        let phone = ScriptedPhone(); phone.pairScript = ["SomethingNew"]
        do { _ = try await LockdownPairing.attemptPair(over: phone.makeChannel(), try pending()); XCTFail() }
        catch { XCTAssertEqual(error as? LockdownError, .refused("SomethingNew")) }
    }

    func testPairRequestOffersTheHostIDAndNoPrivateKey() async throws {
        let phone = ScriptedPhone(); let p = try pending()
        _ = try await LockdownPairing.attemptPair(over: phone.makeChannel(), p)
        let sent = try XCTUnwrap(phone.pairRequests.first)
        let record = try XCTUnwrap(sent["PairRecord"] as? [String: Any])
        XCTAssertEqual(record["HostID"] as? String, p.hostID)
        XCTAssertNil(record["HostPrivateKey"]); XCTAssertNil(record["RootPrivateKey"])
        XCTAssertEqual(sent["ProtocolVersion"] as? String, "2")
    }

    /// The point of the feature: the setting that turns on Wi-Fi access, in the right domain, verified back.
    func testEnableWiFiSetsTheFlagInTheWirelessDomainOverATLSSession() async throws {
        let p = try pending()
        let phone = ScriptedPhone()
        _ = try await LockdownPairing.attemptPair(over: phone.makeChannel(), p)
        let channel = phone.makeChannel()
        try await LockdownPairing.enableWiFi(over: channel, record: p.completed(escrowBag: nil).record)

        XCTAssertTrue(phone.wifiEnabled)
        let set = try XCTUnwrap(phone.allRequests.first { $0["Request"] as? String == "SetValue" })
        XCTAssertEqual(set["Domain"] as? String, "com.apple.mobile.wireless_lockdown")
        XCTAssertEqual(set["Key"] as? String, "EnableWifiConnections")
        XCTAssertEqual(set["Value"] as? Bool, true)
        XCTAssertEqual(channel.tlsHostIDs, [p.hostID], "the write must travel inside the TLS session")
        let order = phone.allRequests.compactMap { $0["Request"] as? String }
        XCTAssertLessThan(try XCTUnwrap(order.firstIndex(of: "StartSession")), try XCTUnwrap(order.firstIndex(of: "SetValue")))
    }

    func testEnableWiFiWithAnUnknownRecordSaysNotPaired() async throws {
        let phone = ScriptedPhone()     // knows no host
        do { try await LockdownPairing.enableWiFi(over: phone.makeChannel(), record: Synthetic.record()); XCTFail() }
        catch { XCTAssertEqual(error as? LockdownError, .notPaired) }
        XCTAssertFalse(phone.wifiEnabled)
    }

    func testEnableWiFiRefusedByTheDeviceIsReported() async throws {
        let phone = ScriptedPhone(pairedHostID: Synthetic.record().hostID); phone.prohibitWiFiSetting = true
        do { try await LockdownPairing.enableWiFi(over: phone.makeChannel(), record: Synthetic.record()); XCTFail() }
        catch { XCTAssertEqual(error as? LockdownError, .refused("SetProhibited")) }
    }

    func testEnableWiFiThatTheDeviceDidNotApplyIsNotReportedAsSuccess() async throws {
        let phone = ScriptedPhone(pairedHostID: Synthetic.record().hostID); phone.silentlyIgnoreWiFiSetting = true
        do { try await LockdownPairing.enableWiFi(over: phone.makeChannel(), record: Synthetic.record()); XCTFail() }
        catch { XCTAssertEqual(error as? LockdownError, .refused("EnableWifiConnectionsNotApplied")) }
    }
}
