import XCTest
@testable import JuicyCore

final class UsbmuxdDevicesTests: XCTestCase {
    func testOnlyCableAttachedDevicesAreListed() {
        let reply: [String: Any] = ["DeviceList": [
            ["DeviceID": 3, "Properties": ["SerialNumber": "UDID-USB", "ConnectionType": "USB", "DeviceID": 3]],
            ["DeviceID": 4, "Properties": ["SerialNumber": "UDID-NET", "ConnectionType": "Network", "DeviceID": 4]],
            ["Properties": ["ConnectionType": "USB"]],
        ]]
        XCTAssertEqual(UsbmuxdDevices.parseAttached(reply), [AttachedDevice(udid: "UDID-USB", deviceID: 3)])
        XCTAssertEqual(UsbmuxdDevices.parseAttached([:]), [], "an empty answer is a charge-only cable: nothing")
    }

    func testConnectAsksForLockdownPortInNetworkByteOrder() {
        let m = UsbmuxdDevices.connectMessage(device: AttachedDevice(udid: "U", deviceID: 9))
        XCTAssertEqual(m["MessageType"] as? String, "Connect")
        XCTAssertEqual(m["DeviceID"] as? Int, 9)
        XCTAssertEqual(UInt16(bigEndian: UInt16(m["PortNumber"] as! Int)), 62078)
    }

    func testResultNumberOnlyForResultMessages() {
        XCTAssertEqual(UsbmuxdDevices.resultNumber(["MessageType": "Result", "Number": 0]), 0)
        XCTAssertEqual(UsbmuxdDevices.resultNumber(["MessageType": "Result", "Number": 3]), 3)
        XCTAssertNil(UsbmuxdDevices.resultNumber(["Number": 0]))
    }

    /// SavePairRecord over a real UNIX socket: the exact bytes usbmuxd would store, for the right UDID and device.
    func testSavePairRecordSendsTheRecordForTheDevice() async throws {
        let path = NSTemporaryDirectory() + "jb-mux-save-\(getpid())-\(UInt32.random(in: 0...UInt32.max))"
        defer { unlink(path) }
        let box = RequestBox()
        let server = try FakeUsbmuxd(path: path) { req in box.set(req); return ["MessageType": "Result", "Number": 0] }
        defer { server.stop() }
        let pending = try PendingPairing(devicePublicKeyPEM: syntheticDevicePublicKeyPEM, systemBUID: "BUID-S", wifiMAC: nil)
        let record = pending.completed(escrowBag: Data([5]))
        try await UsbmuxdDevices(socketPath: path).savePairRecord(record, for: testDevice)

        let req = try XCTUnwrap(box.get())
        XCTAssertEqual(req["MessageType"] as? String, "SavePairRecord")
        XCTAssertEqual(req["PairRecordID"] as? String, testUDID)
        XCTAssertEqual(req["DeviceID"] as? Int, 7)
        let stored = try PairRecord(plistData: try XCTUnwrap(req["PairRecordData"] as? Data))
        XCTAssertEqual(stored.hostID, pending.hostID)
    }

    func testSavePairRecordRefusedByUsbmuxdThrows() async throws {
        let path = NSTemporaryDirectory() + "jb-mux-refuse-\(getpid())-\(UInt32.random(in: 0...UInt32.max))"
        defer { unlink(path) }
        let server = try FakeUsbmuxd(path: path) { _ in ["MessageType": "Result", "Number": 1] }
        defer { server.stop() }
        let record = try PendingPairing(devicePublicKeyPEM: syntheticDevicePublicKeyPEM, systemBUID: "B", wifiMAC: nil)
            .completed(escrowBag: nil)
        do { try await UsbmuxdDevices(socketPath: path).savePairRecord(record, for: testDevice); XCTFail("should throw") }
        catch { XCTAssertEqual(error as? LockdownError, .refused("SavePairRecord")) }
    }

    /// Connect turns the usbmuxd socket into a pipe to lockdownd; the channel then talks framed plists on it.
    func testLockdownTunnelCarriesAnExchange() async throws {
        let path = NSTemporaryDirectory() + "jb-mux-tun-\(getpid())-\(UInt32.random(in: 0...UInt32.max))"
        defer { unlink(path) }
        let box = RequestBox()
        let server = try FakeUsbmuxd(path: path, tunnel: { req in ["Request": req["Request"] ?? "", "Type": "com.apple.mobile.lockdown"] }) { req in
            box.set(req); return ["MessageType": "Result", "Number": 0]
        }
        defer { server.stop() }
        let channel = try await UsbmuxdDevices(socketPath: path).openLockdown(to: testDevice, total: 3)
        defer { channel.close() }
        let reply = try await channel.exchange(["Request": "QueryType"])
        XCTAssertEqual(reply["Type"] as? String, "com.apple.mobile.lockdown")
        XCTAssertEqual(box.get()?["MessageType"] as? String, "Connect")
    }

    func testRefusedConnectIsReportedAsUnreachable() async throws {
        let path = NSTemporaryDirectory() + "jb-mux-gone-\(getpid())-\(UInt32.random(in: 0...UInt32.max))"
        defer { unlink(path) }
        let server = try FakeUsbmuxd(path: path) { _ in ["MessageType": "Result", "Number": 3] }
        defer { server.stop() }
        do { _ = try await UsbmuxdDevices(socketPath: path).openLockdown(to: testDevice, total: 1); XCTFail() }
        catch { XCTAssertEqual(error as? LockdownError, .unreachable) }
    }
}

private final class RequestBox: @unchecked Sendable {
    private let lock = NSLock(); private var r: [String: Any]?
    func set(_ v: [String: Any]) { lock.withLock { r = v } }
    func get() -> [String: Any]? { lock.withLock { r } }
}

/// Stand-in usbmuxd: one plist request per connection; after an accepted Connect it can act as lockdownd.
private final class FakeUsbmuxd: @unchecked Sendable {
    private let listener: Int32
    init(path: String, tunnel: (@Sendable ([String: Any]) -> [String: Any])? = nil,
         handler: @escaping @Sendable ([String: Any]) -> [String: Any]) throws {
        listener = socket(AF_UNIX, SOCK_STREAM, 0)
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: Array(path.utf8) + [0]) }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        precondition(bound == 0 && Darwin.listen(listener, 4) == 0)
        let fd = listener
        DispatchQueue.global().async {
            while true {
                let c = accept(fd, nil, nil)
                if c < 0 { return }
                DispatchQueue.global().async { Self.serve(c, tunnel: tunnel, handler: handler) }
            }
        }
    }
    func stop() { close(listener) }

    private static func serve(_ c: Int32, tunnel: (@Sendable ([String: Any]) -> [String: Any])?,
                              handler: @Sendable ([String: Any]) -> [String: Any]) {
        defer { close(c) }
        var head = [UInt8](repeating: 0, count: 16)
        guard recv(c, &head, 16, MSG_WAITALL) == 16 else { return }
        let total = (0..<4).reduce(0) { $0 | Int(head[$1]) << (8 * $1) }
        var body = [UInt8](repeating: 0, count: total - 16)
        guard recv(c, &body, body.count, MSG_WAITALL) == body.count,
              let req = (try? PropertyListSerialization.propertyList(from: Data(body), format: nil)) as? [String: Any]
        else { return }
        let reply = handler(req)
        guard let packet = try? UsbmuxdPairRecords.encodeRequest(reply, tag: 1),
              packet.withUnsafeBytes({ send(c, $0.baseAddress, packet.count, 0) }) == packet.count else { return }
        guard let tunnel, req["MessageType"] as? String == "Connect", UsbmuxdDevices.resultNumber(reply) == 0 else { return }
        while true {                                   // lockdownd: framed plists
            var len = [UInt8](repeating: 0, count: 4)
            guard recv(c, &len, 4, MSG_WAITALL) == 4 else { return }
            var payload = [UInt8](repeating: 0, count: len.reduce(0) { ($0 << 8) | Int($1) })
            guard recv(c, &payload, payload.count, MSG_WAITALL) == payload.count,
                  let msg = (try? PropertyListSerialization.propertyList(from: Data(payload), format: nil)) as? [String: Any],
                  let frame = try? LockdownFraming.encode(tunnel(msg)),
                  frame.withUnsafeBytes({ send(c, $0.baseAddress, frame.count, 0) }) == frame.count else { return }
        }
    }
}
