import XCTest
@testable import JuicyCore

private final class MemoryStore: UDIDStore, @unchecked Sendable {
    var saved: Set<String>
    init(_ saved: Set<String> = []) { self.saved = saved }
    func load() -> Set<String> { saved }
    func save(_ udids: Set<String>) { saved = udids }
}

final class KnownDevicesTests: XCTestCase {
    private let a = "00000001-0000000000000001"
    private let b = "00000002-0000000000000002"
    private let c = "00000003-0000000000000003"

    func testUnionOfStoreListedAndFinderIsPersisted() async {
        let store = MemoryStore([a])
        let known = KnownDevices(store: store, listed: { [b] in [b] }, finder: { [c] in [c] })
        let all = await known.knownUDIDs()
        XCTAssertEqual(all, [a, b, c])
        XCTAssertEqual(store.saved, [a, b, c], "a UDID seen once stays known after a restart")
    }

    func testJunkNeverEntersTheList() async {
        let known = KnownDevices(store: MemoryStore(), listed: { ["not a udid", "../etc"] }, finder: { [] })
        let all = await known.knownUDIDs()
        XCTAssertEqual(all, [])
    }

    func testFailingSourceAddsNothing() async {
        let known = KnownDevices(store: MemoryStore([a]), listed: { [] }, finder: { [] })
        let all = await known.knownUDIDs()
        XCTAssertEqual(all, [a])
    }

    func testFinderRegistryYieldsKeysAndIgnoresValues() throws {
        let plist = try PropertyListSerialization.data(fromPropertyList: [
            "MobileDeviceWakeupTokens": [a: Data([1, 2, 3]), b: Data([4])], "other": 1,
        ], format: .binary, options: 0)
        XCTAssertEqual(Set(FinderDeviceRegistry.parse(plist)), [a, b])
        XCTAssertEqual(FinderDeviceRegistry.parse(Data("garbage".utf8)), [])
    }

    func testLegacyFortyDigitUDIDIsAccepted() {
        XCTAssertTrue(KnownDevices.looksLikeUDID(String(repeating: "ab", count: 20)))
        XCTAssertTrue(KnownDevices.looksLikeUDID(a))
    }

    func testRegisteredDeviceIsKnownEvenWhenNothingElseListsIt() async {
        let store = MemoryStore()
        let known = KnownDevices(store: store, listed: { [] }, finder: { [] })
        known.register(udid: a)
        XCTAssertEqual(store.saved, [a])
        let all = await known.knownUDIDs()
        XCTAssertEqual(all, [a], "a later sweep keeps what the wizard registered")
    }

    func testRegisterRejectsJunk() {
        let store = MemoryStore()
        KnownDevices(store: store, listed: { [] }, finder: { [] }).register(udid: "../etc/passwd")
        XCTAssertTrue(store.saved.isEmpty)
    }

    /// A sweep that read the store before a registration must not write it back without that registration.
    func testRegistrationDuringASweepIsNotLost() async {
        let store = MemoryStore([b])
        let gate = DispatchSemaphore(value: 0)
        let known = KnownDevices(store: store, listed: { [c] in gate.wait(); return [c] }, finder: { [] })
        let sweep = Task.detached { await known.knownUDIDs() }
        try? await Task.sleep(nanoseconds: 50_000_000)      // the sweep is now inside its usbmuxd call
        known.register(udid: a)
        gate.signal()
        _ = await sweep.value
        XCTAssertEqual(store.saved, [a, b, c])
    }
}
