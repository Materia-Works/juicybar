import Foundation

/// Reads this Mac's pair records from the system device service (usbmuxd), at runtime and on demand.
/// Nothing is cached: a record exists in memory only for the duration of one reading.
public struct UsbmuxdPairRecords: PairRecordProviding {
    private let socketPath: String
    private static let queue = DispatchQueue(label: "juicybar.usbmuxd", attributes: .concurrent)

    public init(socketPath: String = "/var/run/usbmuxd") { self.socketPath = socketPath }

    public func pairRecord(forUDID udid: String) async throws -> PairRecord? {
        try Self.parsePairRecordReply(
            try await request(["MessageType": "ReadPairRecord", "PairRecordID": udid]))
    }

    /// UDIDs of the devices usbmuxd currently lists (cable-attached, or announced over the network).
    /// usbmuxd cannot enumerate the pair records it holds; this is what it will tell.
    public func listedUDIDs() async throws -> [String] {
        Self.parseDeviceList(try await request(["MessageType": "ListDevices"]))
    }

    private func request(_ message: [String: Any]) async throws -> [String: Any] {
        let path = socketPath
        return try await withCheckedThrowingContinuation { cont in
            Self.queue.async { cont.resume(with: Result { try Self.roundTrip(path: path, message: message) }) }
        }
    }

    // MARK: - Pure parts (tested)

    /// A usbmuxd plist packet: LE length (incl. header), version 1, type 8 (plist), tag.
    static func encodeRequest(_ message: [String: Any], tag: UInt32 = 1) throws -> Data {
        var full = message
        full["ClientVersionString"] = "JuicyBar"
        full["ProgName"] = "JuicyBar"
        full["kLibUSBMuxVersion"] = 3
        let body = try PropertyListSerialization.data(fromPropertyList: full, format: .xml, options: 0)
        var out = Data()
        for v in [UInt32(16 + body.count), 1, 8, tag] {
            withUnsafeBytes(of: v.littleEndian) { out.append(contentsOf: $0) }
        }
        out.append(body)
        return out
    }

    static func decodeReply(body: Data) throws -> [String: Any] {
        guard let dict = (try? PropertyListSerialization.propertyList(from: body, format: nil)) as? [String: Any]
        else { throw LockdownError.malformedReply("usbmuxd reply is not a plist") }
        return dict
    }

    /// nil when usbmuxd holds no record for the device.
    static func parsePairRecordReply(_ reply: [String: Any]) throws -> PairRecord? {
        guard let data = reply["PairRecordData"] as? Data else { return nil }
        return try PairRecord(plistData: data)
    }

    static func parseDeviceList(_ reply: [String: Any]) -> [String] {
        let devices = reply["DeviceList"] as? [[String: Any]] ?? []
        return devices.compactMap { ($0["Properties"] as? [String: Any])?["SerialNumber"] as? String }
    }

    // MARK: - Socket

    private static func roundTrip(path: String, message: [String: Any]) throws -> [String: Any] {
        let fd = try openSocket(path: path)
        defer { Darwin.close(fd) }
        try send(message, on: fd)
        return try readReply(on: fd)
    }

    /// A connected, blocking-with-timeout socket to usbmuxd. The caller closes it (or hands it on).
    static func openSocket(path: String) throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw LockdownError.unreachable }
        var tv = timeval(tv_sec: 3, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8CString)
        guard bytes.count <= MemoryLayout.size(ofValue: addr.sun_path) else { Darwin.close(fd); throw LockdownError.unreachable }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes.map { UInt8(bitPattern: $0) }) }
        let ok = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard ok == 0 else { Darwin.close(fd); throw LockdownError.unreachable }
        return fd
    }

    static func send(_ message: [String: Any], on fd: Int32) throws {
        let request = try encodeRequest(message)
        guard request.withUnsafeBytes({ Darwin.send(fd, $0.baseAddress, request.count, 0) }) == request.count
        else { throw LockdownError.connectionLost }
    }

    static func readReply(on fd: Int32) throws -> [String: Any] {
        let header = try recvExactly(fd, 16)
        let total = header.prefix(4).reversed().reduce(0) { ($0 << 8) | Int($1) }
        guard total >= 16, total <= LockdownFraming.maxFrame else { throw LockdownError.malformedReply("usbmuxd length") }
        return try decodeReply(body: try recvExactly(fd, total - 16))
    }

    static func recvExactly(_ fd: Int32, _ count: Int) throws -> Data {
        var out = Data(count: count)
        var got = 0
        while got < count {
            let n = out.withUnsafeMutableBytes { Darwin.recv(fd, $0.baseAddress! + got, count - got, 0) }
            guard n > 0 else { throw LockdownError.connectionLost }
            got += n
        }
        return out
    }
}
