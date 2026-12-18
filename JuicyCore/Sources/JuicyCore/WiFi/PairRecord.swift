import Foundation

/// The part of an Autorizzazione (pair record) needed to open a lockdown session.
///
/// SECURITY: this is a credential that grants full access to the user's phone. It lives in memory only:
/// it is fetched from the system device service for one reading, used, and dropped. It is never
/// written to disk, Keychain, defaults or logs; it is not Codable, and every textual or reflective
/// rendering of it is redacted. Fields the session does not need (escrow bag, root key, ...) are
/// not retained at all. The device certificate is kept so the TLS handshake can check who answers.
public struct PairRecord: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let hostID: String
    let systemBUID: String
    let hostCertificatePEM: Data
    let hostPrivateKeyPEM: Data
    /// The certificate the paired device presents during TLS; its peer must match it exactly.
    let deviceCertificatePEM: Data

    init(hostID: String, systemBUID: String, hostCertificatePEM: Data, hostPrivateKeyPEM: Data,
         deviceCertificatePEM: Data) {
        self.hostID = hostID
        self.systemBUID = systemBUID
        self.hostCertificatePEM = hostCertificatePEM
        self.hostPrivateKeyPEM = hostPrivateKeyPEM
        self.deviceCertificatePEM = deviceCertificatePEM
    }

    /// Parses the plist the system device service returns for a UDID.
    init(plistData: Data) throws {
        guard let dict = (try? PropertyListSerialization.propertyList(from: plistData, format: nil)) as? [String: Any],
              let hostID = dict["HostID"] as? String, !hostID.isEmpty,
              let buid = dict["SystemBUID"] as? String, !buid.isEmpty,
              let cert = dict["HostCertificate"] as? Data, !cert.isEmpty,
              let key = dict["HostPrivateKey"] as? Data, !key.isEmpty,
              let deviceCert = dict["DeviceCertificate"] as? Data, !deviceCert.isEmpty
        else { throw LockdownError.malformedPairRecord }
        self.init(hostID: hostID, systemBUID: buid, hostCertificatePEM: cert, hostPrivateKeyPEM: key,
                  deviceCertificatePEM: deviceCert)
    }

    public var description: String { "PairRecord(<redacted>)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

/// Where pair records come from. Production: the system device service (usbmuxd). Tests: synthetic.
public protocol PairRecordProviding: Sendable {
    /// The record this Mac holds for `udid`, or nil when it holds none (the device is not one of ours).
    func pairRecord(forUDID udid: String) async throws -> PairRecord?
}
