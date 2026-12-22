import Foundation

/// Why a Wi-Fi reading failed. Messages never carry pair record material.
public enum LockdownError: Error, Equatable, Sendable {
    case timeout
    case unreachable                 // could not connect
    case connectionLost
    case malformedReply(String)
    case malformedPairRecord
    case notPaired                   // the device no longer accepts our pair record
    case tlsFailed
    case refused(String)             // lockdownd error string, e.g. "PasswordProtected"
}

/// One request/reply conversation with a device's lockdownd. Real: a TCP socket. Tests: scripted.
public protocol LockdownChannel: Sendable {
    /// Sends one plist request and returns the next plist reply.
    func exchange(_ request: [String: Any]) async throws -> [String: Any]
    /// Upgrades the same connection to TLS, presenting the host identity of `record`.
    func startTLS(using record: PairRecord) async throws
    func close()
}

public struct DeviceBattery: Sendable, Equatable {
    public var name: String
    public var deviceClass: String?      // "iPhone", "iPad"; from the product type
    public var level: Int                // 0...100
    public var isCharging: Bool
}

/// The lockdown dialogue for one battery reading (ADR 0001). Pure protocol logic over a channel.
enum LockdownReader {
    static let label = "JuicyBar"
    static let batteryDomain = "com.apple.mobile.battery"

    /// Reads one device with the pair record the caller chose for it (by UDID). A device that is not
    /// the one the record belongs to simply refuses the session, so nobody is ever misread.
    static func readBattery(over channel: LockdownChannel, record: PairRecord) async throws -> DeviceBattery {
        let type = try await ask(channel, "QueryType")
        guard type["Type"] as? String == "com.apple.mobile.lockdown" else {
            throw LockdownError.malformedReply("not lockdownd")
        }
        // What any host may ask before a session: enough for the name and the device family.
        let info = (try? await ask(channel, "GetValue"))?["Value"] as? [String: Any] ?? [:]

        let session: [String: Any]
        do {
            session = try await ask(channel, "StartSession",
                                    ["HostID": record.hostID, "SystemBUID": record.systemBUID])
        } catch LockdownError.refused(let why) where why == "InvalidHostID" || why == "InvalidConnection" {
            throw LockdownError.notPaired
        }
        // The TLS handshake is what proves this is the phone in the pair record. Every real device asks for it;
        // one that does not could be anybody on the network, so its answers are never used.
        guard session["EnableSessionSSL"] as? Bool == true else { throw LockdownError.tlsFailed }
        try await channel.startTLS(using: record)

        let battery = try await ask(channel, "GetValue", ["Domain": batteryDomain])["Value"] as? [String: Any]
        guard let battery, let level = (battery["BatteryCurrentCapacity"] as? NSNumber)?.intValue,
              (0...100).contains(level)
        else { throw LockdownError.malformedReply("no battery level") }
        // The bolt shows whenever the phone is on power, like on the phone itself. The domain's keys are
        // `BatteryIsCharging` and `ExternalConnected` (as a real iPhone reports them).
        let charging = (battery["BatteryIsCharging"] as? Bool ?? false) || (battery["ExternalConnected"] as? Bool ?? false)

        var name = info["DeviceName"] as? String
        if name == nil {
            name = try? await ask(channel, "GetValue", ["Key": "DeviceName"])["Value"] as? String
        }
        if let sid = session["SessionID"] as? String {
            _ = try? await ask(channel, "StopSession", ["SessionID": sid])   // best effort, the socket closes anyway
        }
        let productType = info["ProductType"] as? String ?? ""
        let deviceClass = ["iPhone", "iPad"].first { productType.hasPrefix($0) }
        return DeviceBattery(name: name ?? deviceClass ?? "Device", deviceClass: deviceClass,
                             level: level, isCharging: charging)
    }

    static func ask(_ channel: LockdownChannel, _ request: String,
                            _ extra: [String: Any] = [:]) async throws -> [String: Any] {
        var message: [String: Any] = ["Label": label, "Request": request]
        message.merge(extra) { $1 }
        let reply = try await channel.exchange(message)
        if let error = reply["Error"] as? String { throw LockdownError.refused(error) }
        guard reply["Request"] as? String == request else { throw LockdownError.malformedReply("unexpected reply") }
        return reply
    }
}
