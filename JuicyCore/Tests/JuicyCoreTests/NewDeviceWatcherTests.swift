import XCTest
@testable import JuicyCore

final class NewDeviceWatcherTests: XCTestCase {
    private final class Seen: @unchecked Sendable {
        private let lock = NSLock(); private var _d: [String] = []
        func add(_ d: AttachedDevice) { lock.withLock { _d.append(d.udid) } }
        var udids: [String] { lock.withLock { _d } }
    }

    func testAnUnseenDeviceIsAnnouncedOnce() async {
        let seen = Seen()
        let watcher = NewDeviceWatcher(usb: FakeUSB(devices: [testDevice]), onNewDevice: seen.add)
        await watcher.checkOnce(); await watcher.checkOnce()
        XCTAssertEqual(seen.udids, [testUDID])
    }

    func testAnAlreadyAuthorizedDeviceIsNeverAnnounced() async {
        let seen = Seen()
        let usb = FakeUSB(devices: [testDevice], records: [testUDID: Synthetic.record()])
        await NewDeviceWatcher(usb: usb, onNewDevice: seen.add).checkOnce()
        XCTAssertTrue(seen.udids.isEmpty)
    }

    func testReplugAfterCancellingAnnouncesAgain() async {
        let seen = Seen(); let usb = FakeUSB(devices: [testDevice])
        let watcher = NewDeviceWatcher(usb: usb, onNewDevice: seen.add)
        await watcher.checkOnce()
        usb.devices = []; await watcher.checkOnce()
        usb.devices = [testDevice]; await watcher.checkOnce()
        XCTAssertEqual(seen.udids, [testUDID, testUDID])
    }

    func testAServiceErrorAnnouncesNothingAndTheNextLookRetries() async {
        let seen = Seen(); let usb = FakeUSB(devices: [testDevice]); usb.listError = .unreachable
        let watcher = NewDeviceWatcher(usb: usb, onNewDevice: seen.add)
        await watcher.checkOnce()
        XCTAssertTrue(seen.udids.isEmpty)
        usb.listError = nil; await watcher.checkOnce()
        XCTAssertEqual(seen.udids, [testUDID])
    }
}
