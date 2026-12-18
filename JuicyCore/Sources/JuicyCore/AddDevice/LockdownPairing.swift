import Foundation

/// The iPhone or iPad the wizard is talking to. Identifiers and display facts only, no credentials.
public struct DeviceIdentity: Sendable, Equatable {
    public var udid: String
    public var name: String
    public var deviceClass: String?        // "iPhone" / "iPad"
    public var productVersion: String?     // "27.3"
    public init(udid: String, name: String, deviceClass: String? = nil, productVersion: String? = nil) {
        self.udid = udid; self.name = name; self.deviceClass = deviceClass; self.productVersion = productVersion
    }
}

/// The lockdown dialogue of the Add-device wizard (ADR 0001 + docs: pairing). Pure protocol logic over a
/// channel, so every branch is exercised against scripted devices.
enum LockdownPairing {
    static let wirelessDomain = "com.apple.mobile.wireless_lockdown"
    static let wifiKey = "EnableWifiConnections"

    struct Introduction {
        var identity: DeviceIdentity
        var devicePublicKeyPEM: Data?
        var wifiMAC: String?
    }

    enum Attempt: Equatable {
        case paired(escrowBag: Data?)
        case pending            // trust prompt is on screen, no answer yet
        case locked             // device is locked with a passcode: the prompt cannot show
        case denied             // "Non autorizzare"
    }

    /// What any host may ask before pairing: name, family, OS version, and the key pairing needs.
    static func introduce(over channel: LockdownChannel, udid: String) async throws -> Introduction {
        let type = try await LockdownReader.ask(channel, "QueryType")
        guard type["Type"] as? String == "com.apple.mobile.lockdown" else { throw LockdownError.malformedReply("not lockdownd") }
        let info = (try? await LockdownReader.ask(channel, "GetValue"))?["Value"] as? [String: Any] ?? [:]
        var name = info["DeviceName"] as? String
        if name == nil { name = try? await LockdownReader.ask(channel, "GetValue", ["Key": "DeviceName"])["Value"] as? String }
        let productType = info["ProductType"] as? String ?? ""
        let deviceClass = ["iPhone", "iPad"].first { productType.hasPrefix($0) }
        var version = info["ProductVersion"] as? String
        if version == nil { version = try? await LockdownReader.ask(channel, "GetValue", ["Key": "ProductVersion"])["Value"] as? String }
        let key = (try? await LockdownReader.ask(channel, "GetValue", ["Key": "DevicePublicKey"]))?["Value"] as? Data
        var mac = info["WiFiAddress"] as? String
        if mac == nil { mac = (try? await LockdownReader.ask(channel, "GetValue", ["Key": "WiFiAddress"]))?["Value"] as? String }
        return Introduction(identity: DeviceIdentity(udid: udid, name: name ?? deviceClass ?? "Device",
                                                     deviceClass: deviceClass, productVersion: version),
                            devicePublicKeyPEM: key, wifiMAC: mac)
    }

    /// One `Pair` request. The device answers "pending" until the user taps; asking again is how we wait.
    static func attemptPair(over channel: LockdownChannel, _ pending: PendingPairing) async throws -> Attempt {
        do {
            let reply = try await LockdownReader.ask(channel, "Pair", [
                "PairRecord": pending.devicePayload, "ProtocolVersion": "2",
                "PairingOptions": ["ExtendedPairingErrors": true]])
            return .paired(escrowBag: reply["EscrowBag"] as? Data)
        } catch LockdownError.refused(let why) {
            switch why {
            case "PairingDialogResponsePending": return .pending
            case "PasswordProtected": return .locked
            case "UserDeniedPairing": return .denied
            default: throw LockdownError.refused(why)
            }
        }
    }

    /// Read-only: is Wi-Fi access already on for this paired device? Opens and closes its own session.
    /// Throws `.notPaired` when the device does not recognise the record.
    static func wifiConnectionsEnabled(over channel: LockdownChannel, record: PairRecord) async throws -> Bool {
        let sid = try await openSession(over: channel, record: record)
        let enabled = try await readFlag(channel)
        if let sid { _ = try? await LockdownReader.ask(channel, "StopSession", ["SessionID": sid]) }
        return enabled
    }

    /// Turns on Wi-Fi access over a paired session and checks the device took it. A device that already has
    /// it on is never written to. Throws `.notPaired` when the device does not recognise the record,
    /// `.refused(reason)` when it will not allow the setting.
    static func enableWiFi(over channel: LockdownChannel, record: PairRecord) async throws {
        let sid = try await openSession(over: channel, record: record)
        if try await !readFlag(channel) {
            _ = try await LockdownReader.ask(channel, "SetValue",
                                             ["Domain": wirelessDomain, "Key": wifiKey, "Value": true])
            guard try await readFlag(channel) else { throw LockdownError.refused("EnableWifiConnectionsNotApplied") }
        }
        if let sid { _ = try? await LockdownReader.ask(channel, "StopSession", ["SessionID": sid]) }
    }

    private static func openSession(over channel: LockdownChannel, record: PairRecord) async throws -> String? {
        let type = try await LockdownReader.ask(channel, "QueryType")
        guard type["Type"] as? String == "com.apple.mobile.lockdown" else { throw LockdownError.malformedReply("not lockdownd") }
        let session: [String: Any]
        do {
            session = try await LockdownReader.ask(channel, "StartSession",
                                                   ["HostID": record.hostID, "SystemBUID": record.systemBUID])
        } catch LockdownError.refused(let why) where why == "InvalidHostID" || why == "InvalidConnection" {
            throw LockdownError.notPaired
        }
        if session["EnableSessionSSL"] as? Bool == true { try await channel.startTLS(using: record) }
        return session["SessionID"] as? String
    }

    private static func readFlag(_ channel: LockdownChannel) async throws -> Bool {
        let back = try await LockdownReader.ask(channel, "GetValue", ["Domain": wirelessDomain, "Key": wifiKey])
        return back["Value"] as? Bool == true
    }
}
