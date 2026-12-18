import Foundation
import Security
@testable import JuicyCore

/// SYNTHETIC stand-ins for the Add-device tests: a scripted iPhone and a scripted usbmuxd. Nothing here
/// touches a real device or the real device service.

/// An RSA public key (PKCS#1 PEM) the scripted phone hands out as its `DevicePublicKey`.
let syntheticDevicePublicKeyPEM: Data = {
    let der = TLSIdentity.pemBlocks(Data(Synthetic.privateKeyPKCS1PEM.utf8))[0].der
    let key = SecKeyCreateWithData(der as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA,
                                                   kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary, nil)!
    let pub = SecKeyCopyExternalRepresentation(SecKeyCopyPublicKey(key)!, nil)! as Data
    return PairingCertificates.pem("RSA PUBLIC KEY", pub)
}()

/// A scripted iPhone: the state of one phone, shared by every channel opened to it.
final class ScriptedPhone: @unchecked Sendable {
    private let lock = NSLock()
    /// Replies to successive `Pair` requests; after the script ends the last entry repeats.
    /// "ok" pairs; anything else is the lockdownd error string.
    var pairScript: [String] = ["ok"]
    var prohibitWiFiSetting = false
    var silentlyIgnoreWiFiSetting = false
    var withholdPublicKey = false          // a device that will not hand out its DevicePublicKey
    var rejectEverySession = false         // StartSession answers InvalidHostID even to a fresh pairing
    private(set) var pairedHostIDs: Set<String> = []
    private(set) var requests: [[String: Any]] = []
    private(set) var wifiEnabled: Bool
    var deviceName = "Test Phone"
    private var pairCalls = 0

    init(pairedHostID: String? = nil, wifiEnabled: Bool = false) {
        self.wifiEnabled = wifiEnabled
        if let pairedHostID { pairedHostIDs = [pairedHostID] }
    }

    /// How many times the Wi-Fi flag was written on this phone.
    var wifiWrites: Int { lock.withLock { requests.filter { $0["Request"] as? String == "SetValue" }.count } }

    var pairRequests: [[String: Any]] { lock.withLock { requests.filter { $0["Request"] as? String == "Pair" } } }
    var allRequests: [[String: Any]] { lock.withLock { requests } }

    func handle(_ r: [String: Any]) -> [String: Any] {
        lock.withLock {
            requests.append(r)
            let name = r["Request"] as? String ?? ""
            func ok(_ extra: [String: Any] = [:]) -> [String: Any] { ["Request": name].merging(extra) { $1 } }
            func err(_ e: String) -> [String: Any] { ["Request": name, "Error": e] }
            switch name {
            case "QueryType": return ok(["Type": "com.apple.mobile.lockdown"])
            case "GetValue":
                if r["Key"] as? String == "DevicePublicKey" {
                    return withholdPublicKey ? err("MissingValue") : ok(["Value": syntheticDevicePublicKeyPEM])
                }
                if r["Domain"] as? String == LockdownPairing.wirelessDomain { return ok(["Value": wifiEnabled]) }
                if r["Key"] != nil { return err("MissingValue") }
                return ok(["Value": ["DeviceName": deviceName, "ProductType": "iPhone15,2", "ProductVersion": "27.3",
                                     "WiFiAddress": "00:00:00:00:00:02"]])
            case "Pair":
                let step = script(&pairCalls)
                if step == "ok" {
                    if let host = (r["PairRecord"] as? [String: Any])?["HostID"] as? String { pairedHostIDs.insert(host) }
                    return ok(["EscrowBag": Data([9, 9, 9])])
                }
                return err(step)
            case "StartSession":
                guard !rejectEverySession, let host = r["HostID"] as? String, pairedHostIDs.contains(host)
                else { return err("InvalidHostID") }
                return ok(["SessionID": "S1", "EnableSessionSSL": true])
            case "SetValue":
                if prohibitWiFiSetting { return err("SetProhibited") }
                if r["Domain"] as? String == LockdownPairing.wirelessDomain, r["Key"] as? String == LockdownPairing.wifiKey,
                   r["Value"] as? Bool == true, !silentlyIgnoreWiFiSetting { wifiEnabled = true }
                return ok()
            case "StopSession": return ok()
            default: return err("UnknownRequest")
            }
        }
    }

    private func script(_ calls: inout Int) -> String {
        defer { calls += 1 }
        return pairScript[min(calls, pairScript.count - 1)]
    }

    func makeChannel() -> ScriptedPhoneChannel { ScriptedPhoneChannel(phone: self) }
}

final class ScriptedPhoneChannel: LockdownChannel, @unchecked Sendable {
    let phone: ScriptedPhone
    private let lock = NSLock()
    private(set) var closed = false
    private(set) var tlsHostIDs: [String] = []
    init(phone: ScriptedPhone) { self.phone = phone }
    func exchange(_ request: [String: Any]) async throws -> [String: Any] {
        if lock.withLock({ closed }) { throw LockdownError.connectionLost }
        return phone.handle(request)
    }
    func startTLS(using record: PairRecord) async throws { lock.withLock { tlsHostIDs.append(record.hostID) } }
    func close() { lock.withLock { closed = true } }
    var isClosed: Bool { lock.withLock { closed } }
}

/// A scripted usbmuxd: cable list, pair records, and what was saved.
final class FakeUSB: USBDeviceService, @unchecked Sendable {
    private let lock = NSLock()
    private var _devices: [AttachedDevice]
    private var _records: [String: PairRecord]
    private(set) var saved: [(record: NewPairRecord, device: AttachedDevice)] = []
    private(set) var channels: [ScriptedPhoneChannel] = []
    var phone: ScriptedPhone
    /// Per-UDID phones for tests with several devices on the cable; `phone` answers for any other.
    var phones: [String: ScriptedPhone] = [:]
    var listError: LockdownError?
    var saveError: LockdownError?

    init(devices: [AttachedDevice] = [], records: [String: PairRecord] = [:], phone: ScriptedPhone = ScriptedPhone()) {
        _devices = devices; _records = records; self.phone = phone
    }

    var devices: [AttachedDevice] {
        get { lock.withLock { _devices } }
        set { lock.withLock { _devices = newValue } }
    }
    var openCount: Int { lock.withLock { channels.count } }
    var lastChannel: ScriptedPhoneChannel? { lock.withLock { channels.last } }

    func attachedDevices() async throws -> [AttachedDevice] {
        if let listError { throw listError }
        return devices
    }
    func pairRecord(forUDID udid: String) async throws -> PairRecord? {
        if let listError { throw listError }
        return lock.withLock { _records[udid] }
    }
    func systemBUID() async throws -> String { "00000000-TEST-SYSTEM-BUID-000000000009" }
    func savePairRecord(_ record: NewPairRecord, for device: AttachedDevice) async throws {
        if let saveError { throw saveError }
        lock.withLock {
            saved.append((record, device))
            _records[device.udid] = record.record
        }
    }
    func openLockdown(to device: AttachedDevice, total: TimeInterval) async throws -> LockdownChannel {
        guard devices.contains(device) else { throw LockdownError.unreachable }
        return lock.withLock { let c = (phones[device.udid] ?? phone).makeChannel(); channels.append(c); return c }
    }
}

final class FakeKnown: KnownDeviceRegistering, @unchecked Sendable {
    private let lock = NSLock()
    private var _udids: [String] = []
    var udids: [String] { lock.withLock { _udids } }
    func register(udid: String) { lock.withLock { _udids.append(udid) } }
}

struct FakeVerifier: WiFiVerifying {
    let answer: @Sendable () -> Bool
    func answers(udid: String) async -> Bool { answer() }
}

let testUDID = "00008110-000A1B2C3D4E5F67"
let testDevice = AttachedDevice(udid: testUDID, deviceID: 7)
