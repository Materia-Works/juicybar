import Foundation

/// A device the Mac currently sees on a cable.
public struct AttachedDevice: Sendable, Equatable {
    public let udid: String
    public let deviceID: Int          // usbmuxd's handle for this connection
    public init(udid: String, deviceID: Int) { self.udid = udid; self.deviceID = deviceID }
}

/// What the wizard needs from the system device service (usbmuxd) beyond reading pair records.
/// Production: `UsbmuxdDevices`. Tests: scripted fakes.
public protocol USBDeviceService: PairRecordProviding {
    /// Devices on a cable right now. A charge-only cable never shows up here.
    func attachedDevices() async throws -> [AttachedDevice]
    /// This Mac's SystemBUID, the host identity every pair record carries.
    func systemBUID() async throws -> String
    /// Hands a new pair record to Apple's own store. The ONLY place a pair record is ever persisted.
    func savePairRecord(_ record: NewPairRecord, for device: AttachedDevice) async throws
    /// A lockdown conversation with the device over the cable, bounded by `total` seconds.
    func openLockdown(to device: AttachedDevice, total: TimeInterval) async throws -> LockdownChannel
}

/// usbmuxd over its UNIX socket, public protocol only (ListDevices, ReadBUID, SavePairRecord, Connect).
public struct UsbmuxdDevices: USBDeviceService {
    private let socketPath: String
    private static let queue = DispatchQueue(label: "juicybar.usbmuxd-devices", attributes: .concurrent)

    public init(socketPath: String = "/var/run/usbmuxd") { self.socketPath = socketPath }

    public func pairRecord(forUDID udid: String) async throws -> PairRecord? {
        try await UsbmuxdPairRecords(socketPath: socketPath).pairRecord(forUDID: udid)
    }

    public func attachedDevices() async throws -> [AttachedDevice] {
        Self.parseAttached(try await request(["MessageType": "ListDevices"]))
    }

    public func systemBUID() async throws -> String {
        guard let buid = try await request(["MessageType": "ReadBUID"])["BUID"] as? String, !buid.isEmpty
        else { throw LockdownError.malformedReply("no BUID") }
        return buid
    }

    public func savePairRecord(_ record: NewPairRecord, for device: AttachedDevice) async throws {
        let data = try record.plistData()
        let reply = try await request(["MessageType": "SavePairRecord", "PairRecordID": device.udid,
                                       "PairRecordData": data, "DeviceID": device.deviceID])
        guard Self.resultNumber(reply) == 0 else { throw LockdownError.refused("SavePairRecord") }
    }

    public func openLockdown(to device: AttachedDevice, total: TimeInterval) async throws -> LockdownChannel {
        let path = socketPath
        return try await withCheckedThrowingContinuation { cont in
            Self.queue.async {
                cont.resume(with: Result {
                    let fd = try UsbmuxdPairRecords.openSocket(path: path)
                    do {
                        try UsbmuxdPairRecords.send(Self.connectMessage(device: device), on: fd)
                        guard Self.resultNumber(try UsbmuxdPairRecords.readReply(on: fd)) == 0 else {
                            throw LockdownError.unreachable      // device went away, or refused
                        }
                    } catch { Darwin.close(fd); throw error }
                    return SocketLockdownChannel.adopt(fd: fd, total: total) as LockdownChannel
                })
            }
        }
    }

    // MARK: - Pure parts (tested)

    static let lockdownPort = 62078

    /// usbmuxd wants the TCP port in network byte order.
    static func connectMessage(device: AttachedDevice) -> [String: Any] {
        ["MessageType": "Connect", "DeviceID": device.deviceID,
         "PortNumber": Int(UInt16(lockdownPort).byteSwapped)]
    }

    static func parseAttached(_ reply: [String: Any]) -> [AttachedDevice] {
        let list = reply["DeviceList"] as? [[String: Any]] ?? []
        return list.compactMap { entry in
            guard let props = entry["Properties"] as? [String: Any],
                  props["ConnectionType"] as? String == "USB",
                  let udid = props["SerialNumber"] as? String,
                  let id = (entry["DeviceID"] as? NSNumber ?? props["DeviceID"] as? NSNumber)?.intValue
            else { return nil }
            return AttachedDevice(udid: udid, deviceID: id)
        }
    }

    static func resultNumber(_ reply: [String: Any]) -> Int? {
        guard reply["MessageType"] as? String == "Result" else { return nil }
        return (reply["Number"] as? NSNumber)?.intValue
    }

    private func request(_ message: [String: Any]) async throws -> [String: Any] {
        let path = socketPath
        return try await withCheckedThrowingContinuation { cont in
            Self.queue.async {
                cont.resume(with: Result {
                    let fd = try UsbmuxdPairRecords.openSocket(path: path)
                    defer { Darwin.close(fd) }
                    try UsbmuxdPairRecords.send(message, on: fd)
                    return try UsbmuxdPairRecords.readReply(on: fd)
                })
            }
        }
    }
}
