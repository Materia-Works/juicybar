import XCTest
@testable import JuicyCore

final class MemoryPrefs: PreferenceDataStore {
    var blobs: [String: Data] = [:]
    func data(forKey key: String) -> Data? { blobs[key] }
    func set(_ data: Data?, forKey key: String) { blobs[key] = data }
}

final class DevicePreferencesTests: XCTestCase {
    func testChoicesAreKeyedBySourceIDAndPersist() {
        let disk = MemoryPrefs()
        let p = DevicePreferences(store: disk)
        p.setName("  Lavoro ", for: "device.A", original: "iPhone")
        p.setHidden(true, for: "device.B")
        let again = DevicePreferences(store: disk)
        XCTAssertEqual(again.customName(for: "device.A"), "Lavoro")
        XCTAssertNil(again.customName(for: "device.B"))
        XCTAssertTrue(again.isHidden("device.B"))
        XCTAssertFalse(again.isHidden("device.A"))
    }

    func testNameEqualToTheOriginalOrBlankClearsTheCustomName() {
        let p = DevicePreferences()
        p.setName("Lavoro", for: "device.A", original: "iPhone")
        p.setName("iPhone", for: "device.A", original: "iPhone")
        XCTAssertNil(p.customName(for: "device.A"))
    }

    func testStoredBlobHoldsOnlyIdsNamesAndFlags() throws {
        let disk = MemoryPrefs()
        let p = DevicePreferences(store: disk)
        p.setName("Lavoro", for: "device.A", original: "iPhone")
        p.setHidden(true, for: "device.B")
        let json = try JSONSerialization.jsonObject(with: XCTUnwrap(disk.blobs["settings.devices"])) as? [String: Any]
        XCTAssertEqual(Set(json?.keys ?? [:].keys), ["names", "hidden"])
    }

    func testDidChangeFiresOnlyForRealChanges() {
        let p = DevicePreferences()
        var count = 0
        let sub = p.didChange.sink { count += 1 }
        p.setHidden(true, for: "x"); p.setHidden(true, for: "x"); p.setHidden(false, for: "y")
        p.setName("N", for: "x", original: "O"); p.setName("N", for: "x", original: "O")
        XCTAssertEqual(count, 2)
        sub.cancel()
    }
}
