import XCTest
@testable import JuicyCore

final class UsbmuxdPairRecordsTests: XCTestCase {
    func testRequestPacketHeaderAndBody() throws {
        let packet = try UsbmuxdPairRecords.encodeRequest(["MessageType": "ReadPairRecord", "PairRecordID": "UDID-X"], tag: 7)
        func le(_ at: Int) -> Int { (0..<4).reduce(0) { $0 | Int(packet[at + $1]) << (8 * $1) } }
        XCTAssertEqual(le(0), packet.count)
        XCTAssertEqual(le(4), 1)    // protocol version: plist
        XCTAssertEqual(le(8), 8)    // message type: plist
        XCTAssertEqual(le(12), 7)   // tag
        let body = try UsbmuxdPairRecords.decodeReply(body: packet.dropFirst(16))
        XCTAssertEqual(body["PairRecordID"] as? String, "UDID-X")
        XCTAssertEqual(body["MessageType"] as? String, "ReadPairRecord")
    }

    func testReplyWithoutRecordMeansNoRecord() throws {
        XCTAssertNil(try UsbmuxdPairRecords.parsePairRecordReply(["MessageType": "Result", "Number": 2]))
    }

    func testReplyWithRecordParses() throws {
        let record = try UsbmuxdPairRecords.parsePairRecordReply(["PairRecordData": try Synthetic.recordPlist(hostID: "H-9")])
        XCTAssertEqual(record?.hostID, "H-9")
    }

    func testDeviceListYieldsSerials() {
        let reply: [String: Any] = ["DeviceList": [
            ["Properties": ["SerialNumber": "UDID-A", "ConnectionType": "Network"]],
            ["Properties": ["SerialNumber": "UDID-B", "ConnectionType": "USB"]],
            ["Properties": [:]],
        ]]
        XCTAssertEqual(UsbmuxdPairRecords.parseDeviceList(reply), ["UDID-A", "UDID-B"])
        XCTAssertEqual(UsbmuxdPairRecords.parseDeviceList([:]), [])
    }

    /// Whole round trip over a real UNIX socket against a stand-in usbmuxd.
    func testFetchesARecordThroughASocket() async throws {
        let path = NSTemporaryDirectory() + "jb-mux-\(getpid())-\(UInt32.random(in: 0...UInt32.max))"
        defer { unlink(path) }
        let server = try FakeUnixServer(path: path) { request in
            XCTAssertEqual(request["PairRecordID"] as? String, "UDID-A")
            return ["PairRecordData": try Synthetic.recordPlist(hostID: "H-SOCK")]
        }
        defer { server.stop() }
        let record = try await UsbmuxdPairRecords(socketPath: path).pairRecord(forUDID: "UDID-A")
        XCTAssertEqual(record?.hostID, "H-SOCK")
    }

    func testMissingServiceIsReportedUnreachable() async {
        do {
            _ = try await UsbmuxdPairRecords(socketPath: "/nonexistent/usbmuxd").pairRecord(forUDID: "X")
            XCTFail("expected an error")
        } catch { XCTAssertEqual(error as? LockdownError, .unreachable) }
    }
}

/// One-shot stand-in for usbmuxd: reads one plist packet, answers with one plist packet.
private final class FakeUnixServer: @unchecked Sendable {
    private let listener: Int32
    init(path: String, handler: @escaping @Sendable ([String: Any]) throws -> [String: Any]) throws {
        listener = socket(AF_UNIX, SOCK_STREAM, 0)
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: Array(path.utf8) + [0]) }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        precondition(bound == 0 && Darwin.listen(listener, 1) == 0)
        let fd = listener
        DispatchQueue.global().async {
            let c = accept(fd, nil, nil)
            guard c >= 0 else { return }
            defer { close(c) }
            var head = [UInt8](repeating: 0, count: 16)
            guard recv(c, &head, 16, MSG_WAITALL) == 16 else { return }
            let total = (0..<4).reduce(0) { $0 | Int(head[$1]) << (8 * $1) }
            var body = [UInt8](repeating: 0, count: total - 16)
            guard recv(c, &body, body.count, MSG_WAITALL) == body.count,
                  let req = (try? PropertyListSerialization.propertyList(from: Data(body), format: nil)) as? [String: Any],
                  let reply = try? handler(req),
                  let packet = try? UsbmuxdPairRecords.encodeRequest(reply, tag: 1) else { return }
            _ = packet.withUnsafeBytes { send(c, $0.baseAddress, packet.count, 0) }
        }
    }
    func stop() { close(listener) }
}
