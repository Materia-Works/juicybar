import Foundation
import Security

/// Builds the TLS client identity from a pair record's PEM certificate and key, entirely in memory.
///
/// The key becomes a software `SecKey` (never `kSecAttrIsPermanent`, never added to a keychain) and
/// `SecIdentityCreate` (public API) joins it with the certificate. No temporary file is written.
enum TLSIdentity {
    static func make(from record: PairRecord) throws -> SecIdentity {
        guard let certDER = pemBlocks(record.hostCertificatePEM).first(where: { $0.label == "CERTIFICATE" })?.der,
              let certificate = SecCertificateCreateWithData(nil, certDER as CFData),
              let keyBlock = pemBlocks(record.hostPrivateKeyPEM)
                  .first(where: { $0.label == "PRIVATE KEY" || $0.label == "RSA PRIVATE KEY" })
        else { throw LockdownError.malformedPairRecord }

        let pkcs1 = keyBlock.label == "PRIVATE KEY" ? try unwrapPKCS8(keyBlock.der) : keyBlock.der
        let attributes: [CFString: Any] = [kSecAttrKeyType: kSecAttrKeyTypeRSA,
                                           kSecAttrKeyClass: kSecAttrKeyClassPrivate]
        guard let key = SecKeyCreateWithData(pkcs1 as CFData, attributes as CFDictionary, nil),
              let identity = SecIdentityCreate(nil, certificate, key)
        else { throw LockdownError.malformedPairRecord }
        return identity
    }

    /// DER of the certificate the paired device must present, from the pair record.
    static func deviceCertificateDER(of record: PairRecord) throws -> Data {
        guard let der = pemBlocks(record.deviceCertificatePEM).first(where: { $0.label == "CERTIFICATE" })?.der,
              SecCertificateCreateWithData(nil, der as CFData) != nil
        else { throw LockdownError.malformedPairRecord }
        return der
    }

    /// DER payloads of the PEM blocks in `data`, with their labels ("CERTIFICATE", "PRIVATE KEY", ...).
    static func pemBlocks(_ data: Data) -> [(label: String, der: Data)] {
        guard let text = String(data: data, encoding: .utf8) else { return [] }
        var blocks: [(String, Data)] = []
        var label: String?
        var body = ""
        for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("-----BEGIN "), line.hasSuffix("-----") {
                label = String(line.dropFirst(11).dropLast(5)); body = ""
            } else if line.hasPrefix("-----END ") {
                if let l = label, let der = Data(base64Encoded: body) { blocks.append((l, der)) }
                label = nil
            } else if label != nil {
                body += line
            }
        }
        return blocks
    }

    /// PKCS#8 `PrivateKeyInfo { version, algorithm, OCTET STRING privateKey }` -> the inner PKCS#1 key.
    static func unwrapPKCS8(_ der: Data) throws -> Data {
        var outer = DERReader(Array(der))
        var info = DERReader(try outer.read(tag: 0x30))
        _ = try info.read(tag: 0x02)      // version
        _ = try info.read(tag: 0x30)      // algorithm identifier
        return Data(try info.read(tag: 0x04))
    }
}

/// Just enough DER to peel a PKCS#8 wrapper.
struct DERReader {
    private let bytes: [UInt8]
    private var pos = 0
    init(_ bytes: [UInt8]) { self.bytes = bytes }

    /// Reads one element with the expected tag and returns its content.
    mutating func read(tag: UInt8) throws -> [UInt8] {
        guard pos + 2 <= bytes.count, bytes[pos] == tag else { throw LockdownError.malformedPairRecord }
        var length = Int(bytes[pos + 1])
        pos += 2
        if length & 0x80 != 0 {
            let n = length & 0x7f
            guard n > 0, n <= 4, pos + n <= bytes.count else { throw LockdownError.malformedPairRecord }
            length = bytes[pos..<pos + n].reduce(0) { ($0 << 8) | Int($1) }
            pos += n
        }
        guard pos + length <= bytes.count else { throw LockdownError.malformedPairRecord }
        defer { pos += length }
        return Array(bytes[pos..<pos + length])
    }
}
