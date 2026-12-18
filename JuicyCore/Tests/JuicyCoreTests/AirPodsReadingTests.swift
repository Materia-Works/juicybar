import XCTest
@testable import JuicyCore

final class AirPodsReadingTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func json(_ devices: [String: [String: Any]]) -> Data {
        let list = devices.map { [$0.key: $0.value] }
        let root: [String: Any] = ["SPBluetoothDataType": [["device_connected": list, "device_not_connected": []]]]
        return try! JSONSerialization.data(withJSONObject: root)
    }

    private func pods(_ l: String?, _ r: String?, _ c: String?) -> [String: Any] {
        var d: [String: Any] = ["device_address": "AA:BB"]
        if let l { d["device_batteryLevelLeft"] = l }
        if let r { d["device_batteryLevelRight"] = r }
        if let c { d["device_batteryLevelCase"] = c }
        return d
    }

    func testThreePartsMapAndLowerBudIsLevel() throws {
        let rs = AirPodsReading.readings(fromSystemProfiler: json(["Marta's AirPods": pods("98%", "100%", "83%")]), at: t0)
        let r = try XCTUnwrap(rs.first)
        XCTAssertEqual(rs.count, 1)
        XCTAssertEqual(r.parts, AirPodsParts(left: 98, right: 100, caseLevel: 83))
        XCTAssertEqual(r.level, 98)
        XCTAssertEqual(r.kind, .accessory)
        XCTAssertEqual(r.name, "Marta's AirPods")
        XCTAssertEqual(r.sourceID, "airpods.AA:BB")
    }

    func testMissingOrZeroCaseIsAbsent() throws {
        for c in [nil, "0%", "-1%"] {
            let r = try XCTUnwrap(AirPodsReading.readings(fromSystemProfiler: json(["P": pods("90%", "80%", c)]), at: t0).first)
            XCTAssertNil(r.parts?.caseLevel)
            XCTAssertEqual(r.level, 80)
        }
    }

    func testSingleBudDrivesLevel() throws {
        let r = try XCTUnwrap(AirPodsReading.readings(fromSystemProfiler: json(["P": pods(nil, "55%", nil)]), at: t0).first)
        XCTAssertEqual(r.level, 55)
        XCTAssertNil(r.parts?.left)
    }

    func testDevicesWithoutBudLevelsAreIgnored() {
        let kb: [String: Any] = ["device_address": "CC", "device_minorType": "Keyboard"]
        XCTAssertTrue(AirPodsReading.readings(fromSystemProfiler: json(["KB": kb, "Case only": pods(nil, nil, "83%")]), at: t0).isEmpty)
    }

    func testGarbageInputYieldsNothing() {
        XCTAssertTrue(AirPodsReading.readings(fromSystemProfiler: Data("nope".utf8), at: t0).isEmpty)
    }
}
