import CryptoKit
import Foundation

/// A device's Bonjour advert says which hosts it is paired with: for each, an `authTag` equal to
/// HMAC-SHA256(HKDF-SHA512(HostID), advertIdentifier)[0..<8] (what MobileDevice checks, and what
/// pymobiledevice3 implements). Each pairing has its own HostID, so the tag tells which of our pair
/// records a device accepts, without contacting it and without looking at its Wi-Fi MAC.
enum MobdevAuthTag {
    static func tag(hostID: String, identifier: String) -> Data {
        let key = HKDF<SHA512>.deriveKey(inputKeyMaterial: SymmetricKey(data: Data(hostID.utf8)),
                                         salt: Data(), info: Data(), outputByteCount: 32)
        let mac = HMAC<SHA256>.authenticationCode(for: Data(identifier.utf8), using: key)
        return Data(mac.prefix(8))
    }

    static func matches(_ announcement: MobdevAnnouncement, hostID: String) -> Bool {
        guard let id = announcement.identifier else { return false }
        return announcement.authTags.contains(tag(hostID: hostID, identifier: id))
    }
}
