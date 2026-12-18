import XCTest
@testable import JuicyCore

final class WiFiVerifierTests: XCTestCase {
    private struct StubSource: BatterySource {
        let udids: Set<String>
        func readings(at now: Date) async -> [Reading] {
            udids.map { Reading(sourceID: "device.\($0)", kind: .device, name: "n", level: 50, isCharging: false, symbol: nil, timestamp: now) }
        }
        func readings(at now: Date, emit: @escaping @Sendable ([Reading]) async -> Void) async { await emit(await readings(at: now)) }
    }

    func testAnsweringDeviceVerifies() async {
        let v = WiFiVerifier(source: { StubSource(udids: $0) })
        let ok = await v.answers(udid: testUDID)
        XCTAssertTrue(ok)
    }

    func testSilentDeviceDoesNotVerify() async {
        let v = WiFiVerifier(source: { _ in StubSource(udids: []) })
        let ok = await v.answers(udid: testUDID)
        XCTAssertFalse(ok)
    }

    func testTheSweepIsRestrictedToTheDeviceBeingAdded() async {
        let asked = AskedBox()
        let v = WiFiVerifier(source: { asked.set($0); return StubSource(udids: $0) })
        _ = await v.answers(udid: testUDID)
        XCTAssertEqual(asked.get(), [testUDID])
    }
}
private final class AskedBox: @unchecked Sendable {
    private let lock = NSLock(); private var s: Set<String> = []
    func set(_ v: Set<String>) { lock.withLock { s = v } }
    func get() -> Set<String> { lock.withLock { s } }
}
