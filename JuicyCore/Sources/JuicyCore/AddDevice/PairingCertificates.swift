import Foundation
import Security
import CryptoKit

/// The certificate chain of a new Autorizzazione, built entirely in memory with public APIs.
///
/// Same shape libimobiledevice and Finder-era tools produce: a self-signed root (CA), a host leaf and a
/// device leaf (the device's own public key) signed by it; empty names, serial 1, ten years, SHA-256.
/// Keys are software `SecKey`s created non-permanent (never in a keychain); only their PEM text leaves
/// this file, and only into a `PendingPairing` that is never persisted by us.
enum PairingCertificates {
    struct Chain {
        let rootCertificatePEM: Data
        let rootPrivateKeyPEM: Data
        let hostCertificatePEM: Data
        let hostPrivateKeyPEM: Data
        let deviceCertificatePEM: Data
    }

    /// `devicePublicKeyPEM`: what lockdownd returns for `DevicePublicKey` ("RSA PUBLIC KEY", PKCS#1; an
    /// SPKI "PUBLIC KEY" block is accepted too).
    static func makeChain(devicePublicKeyPEM: Data, now: Date = Date()) throws -> Chain {
        let deviceSPKI = try subjectPublicKeyInfo(fromPEM: devicePublicKeyPEM)
        let rootKey = try newKey(), hostKey = try newKey()
        let rootSPKI = try spki(of: rootKey), hostSPKI = try spki(of: hostKey)

        let root = try certificate(subjectPublicKeyInfo: rootSPKI, signedBy: rootKey, now: now,
                                   extensions: [basicConstraints(ca: true)])
        let host = try certificate(subjectPublicKeyInfo: hostSPKI, signedBy: rootKey, now: now,
                                   extensions: [basicConstraints(ca: false), keyUsage()])
        let device = try certificate(subjectPublicKeyInfo: deviceSPKI, signedBy: rootKey, now: now,
                                     extensions: [basicConstraints(ca: false), keyUsage(),
                                                  try subjectKeyIdentifier(spki: deviceSPKI)])
        return Chain(rootCertificatePEM: pem("CERTIFICATE", root), rootPrivateKeyPEM: pem("RSA PRIVATE KEY", try pkcs1(rootKey)),
                     hostCertificatePEM: pem("CERTIFICATE", host), hostPrivateKeyPEM: pem("RSA PRIVATE KEY", try pkcs1(hostKey)),
                     deviceCertificatePEM: pem("CERTIFICATE", device))
    }

    // MARK: - Keys

    private static func newKey() throws -> SecKey {
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048,
                                           kSecAttrIsPermanent: false]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else { throw LockdownError.malformedPairRecord }
        return key
    }

    /// PKCS#1 RSAPrivateKey DER.
    private static func pkcs1(_ key: SecKey) throws -> Data {
        var error: Unmanaged<CFError>?
        guard let der = SecKeyCopyExternalRepresentation(key, &error) as Data? else { throw LockdownError.malformedPairRecord }
        return der
    }

    private static func spki(of privateKey: SecKey) throws -> Data {
        guard let pub = SecKeyCopyPublicKey(privateKey) else { throw LockdownError.malformedPairRecord }
        var error: Unmanaged<CFError>?
        guard let der = SecKeyCopyExternalRepresentation(pub, &error) as Data? else { throw LockdownError.malformedPairRecord }
        return wrapPKCS1PublicKey(der)
    }

    private static func subjectPublicKeyInfo(fromPEM data: Data) throws -> Data {
        let blocks = TLSIdentity.pemBlocks(data)
        if let b = blocks.first(where: { $0.label == "RSA PUBLIC KEY" }) { return wrapPKCS1PublicKey(b.der) }
        if let b = blocks.first(where: { $0.label == "PUBLIC KEY" }) { return b.der }
        throw LockdownError.malformedPairRecord
    }

    private static func wrapPKCS1PublicKey(_ pkcs1: Data) -> Data {
        DER.sequence(DER.sequence(DER.oid(rsaEncryption), DER.null), DER.bitString(pkcs1))
    }

    // MARK: - X.509

    private static let rsaEncryption: [UInt8] = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01]
    private static let sha256WithRSA: [UInt8] = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x0b]

    private static func certificate(subjectPublicKeyInfo: Data, signedBy signer: SecKey, now: Date,
                                    extensions: [Data]) throws -> Data {
        let algorithm = DER.sequence(DER.oid(sha256WithRSA), DER.null)
        let emptyName = DER.sequence()
        let validity = DER.sequence(DER.utcTime(now.addingTimeInterval(-60)),
                                    DER.utcTime(now.addingTimeInterval(10 * 365 * 86_400)))
        let tbs = DER.sequence(
            DER.explicit(0, DER.integer(2)),            // v3
            DER.integer(1),                             // serial
            algorithm, emptyName, validity, emptyName, subjectPublicKeyInfo,
            DER.explicit(3, DER.sequence(extensions)))
        var error: Unmanaged<CFError>?
        guard let signature = SecKeyCreateSignature(signer, .rsaSignatureMessagePKCS1v15SHA256,
                                                    tbs as CFData, &error) as Data?
        else { throw LockdownError.malformedPairRecord }
        return DER.sequence(tbs, algorithm, DER.bitString(signature))
    }

    private static func basicConstraints(ca: Bool) -> Data {
        DER.sequence(DER.oid([0x55, 0x1d, 0x13]), DER.boolean(true),
                     DER.octetString(DER.sequence(ca ? [DER.boolean(true)] : [])))
    }

    /// digitalSignature + keyEncipherment.
    private static func keyUsage() -> Data {
        DER.sequence(DER.oid([0x55, 0x1d, 0x0f]), DER.boolean(true), DER.octetString(Data([0x03, 0x02, 0x05, 0xa0])))
    }

    private static func subjectKeyIdentifier(spki: Data) throws -> Data {
        // SHA-1 of the public key bits (RFC 5280 method 1); an identifier, not a security function.
        var reader = DERReader(Array(spki))
        var info = DERReader(try reader.read(tag: 0x30))
        _ = try info.read(tag: 0x30)
        let bits = try info.read(tag: 0x03).dropFirst()
        let digest = Data(Insecure.SHA1.hash(data: Data(bits)))
        return DER.sequence(DER.oid([0x55, 0x1d, 0x0e]), DER.octetString(DER.octetString(digest)))
    }

    static func pem(_ label: String, _ der: Data) -> Data {
        let b64 = der.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        return Data("-----BEGIN \(label)-----\n\(b64)\n-----END \(label)-----\n".utf8)
    }
}

/// Just enough DER to write the certificates above.
enum DER {
    /// Any length: the device's public key is untrusted and may be far larger than a real one.
    static func tlv(_ tag: UInt8, _ content: Data) -> Data {
        var out = Data([tag])
        let n = content.count
        if n < 0x80 { out.append(UInt8(n)) }
        else {
            var length: [UInt8] = []
            var rest = n
            while rest > 0 { length.insert(UInt8(rest & 0xff), at: 0); rest >>= 8 }
            out.append(0x80 | UInt8(length.count)); out.append(contentsOf: length)
        }
        return out + content
    }
    static func sequence(_ parts: Data...) -> Data { tlv(0x30, parts.reduce(Data(), +)) }
    static func sequence(_ parts: [Data]) -> Data { tlv(0x30, parts.reduce(Data(), +)) }
    static func integer(_ v: UInt8) -> Data { tlv(0x02, Data([v])) }
    static func boolean(_ v: Bool) -> Data { tlv(0x01, Data([v ? 0xff : 0x00])) }
    static var null: Data { Data([0x05, 0x00]) }
    static func oid(_ bytes: [UInt8]) -> Data { tlv(0x06, Data(bytes)) }
    static func octetString(_ d: Data) -> Data { tlv(0x04, d) }
    static func bitString(_ d: Data) -> Data { tlv(0x03, Data([0]) + d) }
    static func explicit(_ n: UInt8, _ d: Data) -> Data { tlv(0xa0 | n, d) }
    static func utcTime(_ date: Date) -> Data {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyMMddHHmmss'Z'"
        return tlv(0x17, Data(f.string(from: date).utf8))
    }
}
