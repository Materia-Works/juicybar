import Foundation

/// A freshly made Autorizzazione, between "the device accepted it" and "usbmuxd stored it".
///
/// SECURITY: credential material (host key, root key, certificates, escrow bag). Memory only: its sole
/// outlet is `plistData()`, which feeds usbmuxd's `SavePairRecord` (Apple's own store). Not Codable,
/// every rendering redacted, never logged. The root key never leaves this process before that: it is
/// not sent to the device, only used to sign.
public struct NewPairRecord: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let fields: [String: Data]
    let strings: [String: String]
    /// The same record as the Wi-Fi reader consumes it, to open the verifying session.
    let record: PairRecord

    init(chain: PairingCertificates.Chain, hostID: String, systemBUID: String, wifiMAC: String?, escrowBag: Data?) {
        var f: [String: Data] = [
            "DeviceCertificate": chain.deviceCertificatePEM, "HostCertificate": chain.hostCertificatePEM,
            "HostPrivateKey": chain.hostPrivateKeyPEM, "RootCertificate": chain.rootCertificatePEM,
            "RootPrivateKey": chain.rootPrivateKeyPEM,
        ]
        if let escrowBag { f["EscrowBag"] = escrowBag }
        var s = ["HostID": hostID, "SystemBUID": systemBUID]
        if let wifiMAC { s["WiFiMACAddress"] = wifiMAC }
        fields = f; strings = s
        record = PairRecord(hostID: hostID, systemBUID: systemBUID, hostCertificatePEM: chain.hostCertificatePEM,
                            hostPrivateKeyPEM: chain.hostPrivateKeyPEM, deviceCertificatePEM: chain.deviceCertificatePEM)
    }

    /// The plist usbmuxd's `SavePairRecord` wants. Handed to the system store and dropped.
    func plistData() throws -> Data {
        var dict: [String: Any] = fields
        for (k, v) in strings { dict[k] = v }
        return try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }

    public var description: String { "NewPairRecord(<redacted>)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// The pair record being negotiated: generated once, offered to the device in `Pair` requests until the
/// user answers the trust prompt. Redacted like `NewPairRecord`.
struct PendingPairing: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    private let chain: PairingCertificates.Chain
    let hostID: String
    let systemBUID: String
    let wifiMAC: String?

    init(devicePublicKeyPEM: Data, systemBUID: String, wifiMAC: String?, hostID: String = UUID().uuidString) throws {
        chain = try PairingCertificates.makeChain(devicePublicKeyPEM: devicePublicKeyPEM)
        self.hostID = hostID; self.systemBUID = systemBUID; self.wifiMAC = wifiMAC
    }

    /// The `PairRecord` of the `Pair` request: certificates only, never a private key.
    var devicePayload: [String: Any] {
        var p: [String: Any] = ["DeviceCertificate": chain.deviceCertificatePEM, "HostCertificate": chain.hostCertificatePEM,
                                "RootCertificate": chain.rootCertificatePEM, "HostID": hostID, "SystemBUID": systemBUID]
        if let wifiMAC { p["WiFiMACAddress"] = wifiMAC }
        return p
    }

    func completed(escrowBag: Data?) -> NewPairRecord {
        NewPairRecord(chain: chain, hostID: hostID, systemBUID: systemBUID, wifiMAC: wifiMAC, escrowBag: escrowBag)
    }

    var description: String { "PendingPairing(<redacted>)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}
