import XCTest
@testable import JuicyCore

/// A scripted lockdownd: replies are recorded per request ("Request" or "Request:Domain/Key").
/// Seam B: the dialogue runs against these exchanges, no device involved.
private final class ScriptedChannel: LockdownChannel, @unchecked Sendable {
    var script: [String: Result<[String: Any], LockdownError>]
    private(set) var events: [String] = []
    private(set) var sent: [[String: Any]] = []
    var tlsFailure: LockdownError?

    init(_ script: [String: Result<[String: Any], LockdownError>]) { self.script = script }

    func exchange(_ request: [String: Any]) async throws -> [String: Any] {
        sent.append(request)
        let name = request["Request"] as? String ?? "?"
        let key = name + ((request["Domain"] ?? request["Key"]).map { ":\($0)" } ?? "")
        events.append(key)
        guard let step = script[key] else { throw LockdownError.connectionLost }
        return try step.get()
    }

    func startTLS(using record: PairRecord) async throws {
        events.append("TLS")
        if let tlsFailure { throw tlsFailure }
    }

    func close() {}
}

private func ok(_ request: String, _ extra: [String: Any] = [:]) -> Result<[String: Any], LockdownError> {
    var reply: [String: Any] = ["Request": request]
    reply.merge(extra) { $1 }
    return .success(reply)
}

private func denied(_ request: String, _ error: String) -> Result<[String: Any], LockdownError> {
    .success(["Request": request, "Error": error])
}

private func device(level: Any = 64, charging: Bool = false, plugged: Bool = false,
                    ssl: Bool = true) -> ScriptedChannel {
    ScriptedChannel([
        "QueryType": ok("QueryType", ["Type": "com.apple.mobile.lockdown"]),
        "GetValue": ok("GetValue", ["Value": ["DeviceName": "Test Phone", "ProductType": "iPhone99,1"]]),
        "StartSession": ok("StartSession", ["SessionID": "S-1", "EnableSessionSSL": ssl]),
        "GetValue:com.apple.mobile.battery": ok("GetValue", ["Value": [
            "BatteryCurrentCapacity": level, "BatteryIsCharging": charging, "ExternalConnected": plugged]]),
        "StopSession:": ok("StopSession"),
    ])
}

final class LockdownClientTests: XCTestCase {
    private let record = Synthetic.record(hostID: "H-TEST")

    private func read(_ channel: ScriptedChannel) async throws -> DeviceBattery {
        try await LockdownReader.readBattery(over: channel, record: record)
    }

    func testReadsLevelNameAndDeviceClass() async throws {
        let battery = try await read(device(level: 64))
        XCTAssertEqual(battery, DeviceBattery(name: "Test Phone", deviceClass: "iPhone", level: 64, isCharging: false))
    }

    func testIPadProductTypeGivesIPadClass() async throws {
        let channel = device()
        channel.script["GetValue"] = ok("GetValue", ["Value": ["DeviceName": "Tab", "ProductType": "iPad99,2"]])
        let battery = try await read(channel)
        XCTAssertEqual(battery.deviceClass, "iPad")
    }

    func testChargingFlag() async throws {
        let charging = try await read(device(charging: true, plugged: true))
        let pluggedFull = try await read(device(level: 100, charging: false, plugged: true))
        let onBattery = try await read(device(charging: false, plugged: false))
        let chargingOnly = try await read(device(charging: true, plugged: false))
        XCTAssertTrue(chargingOnly.isCharging, "BatteryIsCharging alone shows the bolt")
        XCTAssertTrue(charging.isCharging)
        XCTAssertTrue(pluggedFull.isCharging, "on power at 100% still shows the bolt, like on the phone")
        XCTAssertFalse(onBattery.isCharging)
    }

    func testSessionIsOpenedWithTheChosenRecordThenUpgradedToTLSBeforeTheBatteryRequest() async throws {
        let channel = device()
        _ = try await read(channel)
        let start = try XCTUnwrap(channel.sent.first { $0["Request"] as? String == "StartSession" })
        XCTAssertEqual(start["HostID"] as? String, "H-TEST")
        XCTAssertEqual(start["SystemBUID"] as? String, "00000000-TEST-SYSTEM-BUID-000000000001")
        XCTAssertEqual(channel.events, ["QueryType", "GetValue", "StartSession", "TLS",
                                        "GetValue:com.apple.mobile.battery", "StopSession:"].map {
            $0 == "StopSession:" ? "StopSession" : $0 })
    }

    func testADeviceThatSkipsTLSIsNeverRead() async {
        let noTLS = device(ssl: false)
        await assertThrows(.tlsFailed) { try await self.read(noTLS) }
        XCTAssertFalse(noTLS.events.contains("GetValue:com.apple.mobile.battery"))

        let silentAboutIt = device()
        silentAboutIt.script["StartSession"] = ok("StartSession", ["SessionID": "S-1"])
        await assertThrows(.tlsFailed) { try await self.read(silentAboutIt) }
    }

    func testUnpairedReplyIsReportedAsNotPaired() async {
        let channel = device()
        channel.script["StartSession"] = denied("StartSession", "InvalidHostID")
        await assertThrows(.notPaired) { try await self.read(channel) }
        XCTAssertFalse(channel.events.contains("GetValue:com.apple.mobile.battery"), "no battery request without a session")
    }

    func testDeniedBatteryRequestIsReportedWithTheDeviceReason() async {
        let channel = device()
        channel.script["GetValue:com.apple.mobile.battery"] = denied("GetValue", "GetProhibited")
        await assertThrows(.refused("GetProhibited")) { try await self.read(channel) }
    }

    func testMalformedBatteryRepliesAreErrorsNotGuesses() async {
        for bad in [150, -1, "64", NSNull()] as [Any] {
            await assertThrows(.malformedReply("no battery level")) { try await self.read(device(level: bad)) }
        }
        let channel = device()
        channel.script["GetValue:com.apple.mobile.battery"] = ok("GetValue", ["Value": "oops"])
        await assertThrows(.malformedReply("no battery level")) { try await self.read(channel) }
    }

    func testReplyToTheWrongRequestIsMalformed() async {
        let channel = device()
        channel.script["QueryType"] = ok("SomethingElse", ["Type": "com.apple.mobile.lockdown"])
        await assertThrows(.malformedReply("unexpected reply")) { try await self.read(channel) }
    }

    func testNotLockdowndIsRefused() async {
        let channel = device()
        channel.script["QueryType"] = ok("QueryType", ["Type": "com.apple.mobile.restored"])
        await assertThrows(.malformedReply("not lockdownd")) { try await self.read(channel) }
    }

    func testTimeoutAndTLSFailuresSurface() async {
        let silent = device()
        silent.script["StartSession"] = .failure(.timeout)
        await assertThrows(.timeout) { try await self.read(silent) }

        let tls = device()
        tls.tlsFailure = .tlsFailed
        await assertThrows(.tlsFailed) { try await self.read(tls) }
    }

    func testNameFallsBackToASessionRequestWhenNotGivenBeforehand() async throws {
        let channel = device()
        channel.script["GetValue"] = denied("GetValue", "GetProhibited")
        channel.script["GetValue:DeviceName"] = ok("GetValue", ["Value": "Named In Session"])
        let battery = try await read(channel)
        XCTAssertEqual(battery.name, "Named In Session")
    }

    private func assertThrows(_ expected: LockdownError, file: StaticString = #filePath, line: UInt = #line,
                              _ body: () async throws -> Any) async {
        do {
            _ = try await body()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? LockdownError, expected, file: file, line: line)
        }
    }
}
