import XCTest
@testable import JuicyCore

final class AccessoryReadingsTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let names = ["02-00-5e-00-00-a1": "Anna’s Magic Keyboard",
                         "02-00-5e-00-00-b2": "Anna’s Magic Mouse"]

    private func read(_ entries: [[String: Any]]) -> [Reading] {
        AccessoryReadings.readings(from: entries, nameForAddress: { names[$0] }, at: t0)
    }

    func testEmptyProductNameIsResolvedFromAddress() {
        let r = read([["BatteryPercent": 47, "DeviceAddress": "02-00-5e-00-00-a1", "Product": ""]])
        XCTAssertEqual(r.count, 1)
        XCTAssertEqual(r[0].name, "Anna’s Magic Keyboard")
        XCTAssertEqual(r[0].level, 47)
        XCTAssertEqual(r[0].kind, .accessory)
        XCTAssertEqual(r[0].symbol, "keyboard")
    }

    func testColonSerialIsUsedWhenNoDeviceAddress() {
        let r = read([["BatteryPercent": 61, "SerialNumber": "02:00:5E:00:00:B2"]])
        XCTAssertEqual(r.map(\.name), ["Anna’s Magic Mouse"])
        XCTAssertEqual(r[0].symbol, "magicmouse")
    }

    func testEntryWithoutBatteryIsSkipped() {
        XCTAssertTrue(read([["DeviceAddress": "02-00-5e-00-00-a1", "Product": "Wired keyboard"]]).isEmpty)
    }

    func testOutOfRangeOrAddresslessEntriesAreSkipped() {
        XCTAssertTrue(read([["BatteryPercent": 140, "DeviceAddress": "02-00-5e-00-00-a1"],
                            ["BatteryPercent": 50]]).isEmpty)
    }

    func testThirdPartyFallsBackToProductNameThenGenericSymbol() {
        let r = read([["BatteryPercent": 80, "DeviceAddress": "11-22-33-44-55-66", "Product": "MX Master"]])
        XCTAssertEqual(r[0].name, "MX Master")
        XCTAssertEqual(r[0].symbol, "dot.radiowaves.left.and.right")
    }

    func testDuplicateEntriesOfOneDeviceListOnce() {
        let e: [String: Any] = ["BatteryPercent": 47, "DeviceAddress": "02-00-5e-00-00-a1"]
        XCTAssertEqual(read([e, e]).count, 1)
    }

    func testTrackpadSymbol() {
        XCTAssertEqual(AccessoryReadings.symbol(forName: "Anna’s Trackpad"),
                       "rectangle.and.hand.point.up.left")
    }
}
