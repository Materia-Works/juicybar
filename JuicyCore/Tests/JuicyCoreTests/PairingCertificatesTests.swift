import XCTest
import Security
@testable import JuicyCore

final class PairingCertificatesTests: XCTestCase {
    private func certificate(_ pem: Data) throws -> SecCertificate {
        let der = try XCTUnwrap(TLSIdentity.pemBlocks(pem).first { $0.label == "CERTIFICATE" }?.der)
        return try XCTUnwrap(SecCertificateCreateWithData(nil, der as CFData))
    }
    private func publicKeyBytes(of cert: SecCertificate) throws -> Data {
        try XCTUnwrap(SecKeyCopyExternalRepresentation(try XCTUnwrap(SecCertificateCopyKey(cert)), nil) as Data?)
    }
    private func privateKey(_ pem: Data) throws -> SecKey {
        let block = try XCTUnwrap(TLSIdentity.pemBlocks(pem).first { $0.label == "RSA PRIVATE KEY" })
        return try XCTUnwrap(SecKeyCreateWithData(block.der as CFData, [kSecAttrKeyType: kSecAttrKeyTypeRSA,
                                                                       kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary, nil))
    }
    private func publicKeyBytes(ofPrivate key: SecKey) throws -> Data {
        try XCTUnwrap(SecKeyCopyExternalRepresentation(try XCTUnwrap(SecKeyCopyPublicKey(key)), nil) as Data?)
    }

    func testHostCertificateBelongsToTheHostKey() throws {
        let chain = try PairingCertificates.makeChain(devicePublicKeyPEM: syntheticDevicePublicKeyPEM)
        XCTAssertEqual(try publicKeyBytes(of: certificate(chain.hostCertificatePEM)),
                       try publicKeyBytes(ofPrivate: privateKey(chain.hostPrivateKeyPEM)))
    }

    func testDeviceCertificateCarriesTheDevicesOwnKey() throws {
        let chain = try PairingCertificates.makeChain(devicePublicKeyPEM: syntheticDevicePublicKeyPEM)
        let deviceKey = try publicKeyBytes(ofPrivate: privateKey(Data(Synthetic.privateKeyPKCS1PEM.utf8)))
        XCTAssertEqual(try publicKeyBytes(of: certificate(chain.deviceCertificatePEM)), deviceKey)
    }

    /// The device trusts what the root signed: both leaves must verify against the root's key, and a
    /// stranger's key must not.
    func testLeavesAreSignedByTheRootAndByNobodyElse() throws {
        let chain = try PairingCertificates.makeChain(devicePublicKeyPEM: syntheticDevicePublicKeyPEM)
        let root = try certificate(chain.rootCertificatePEM)
        let rootKey = try XCTUnwrap(SecCertificateCopyKey(root))
        let stranger = try XCTUnwrap(SecCertificateCopyKey(try certificate(Data(Synthetic.certificatePEM.utf8))))
        for pem in [chain.hostCertificatePEM, chain.deviceCertificatePEM, chain.rootCertificatePEM] {
            let (tbs, signature) = try split(try XCTUnwrap(TLSIdentity.pemBlocks(pem).first?.der))
            XCTAssertTrue(SecKeyVerifySignature(rootKey, .rsaSignatureMessagePKCS1v15SHA256, tbs as CFData, signature as CFData, nil))
            XCTAssertFalse(SecKeyVerifySignature(stranger, .rsaSignatureMessagePKCS1v15SHA256, tbs as CFData, signature as CFData, nil))
        }
    }

    /// Splits a certificate into the signed bytes and the signature.
    private func split(_ der: Data) throws -> (Data, Data) {
        var outer = DERReader(Array(der))
        var cert = DERReader(try outer.read(tag: 0x30))
        let tbs = DER.tlv(0x30, Data(try cert.read(tag: 0x30)))
        _ = try cert.read(tag: 0x30)
        return (tbs, Data(try cert.read(tag: 0x03).dropFirst()))
    }

    func testChainsAreFreshEveryTime() throws {
        let a = try PairingCertificates.makeChain(devicePublicKeyPEM: syntheticDevicePublicKeyPEM)
        let b = try PairingCertificates.makeChain(devicePublicKeyPEM: syntheticDevicePublicKeyPEM)
        XCTAssertNotEqual(a.hostPrivateKeyPEM, b.hostPrivateKeyPEM)
        XCTAssertNotEqual(a.rootPrivateKeyPEM, b.rootPrivateKeyPEM)
        XCTAssertNotEqual(a.hostPrivateKeyPEM, a.rootPrivateKeyPEM)
    }

    func testTheReaderCanOpenATLSIdentityFromTheNewRecord() throws {
        let pending = try PendingPairing(devicePublicKeyPEM: syntheticDevicePublicKeyPEM, systemBUID: "B", wifiMAC: nil)
        let record = pending.completed(escrowBag: nil).record
        XCTAssertNoThrow(try TLSIdentity.make(from: record))
        XCTAssertNoThrow(try TLSIdentity.deviceCertificateDER(of: record))
    }

    func testGarbageDeviceKeyIsRejected() {
        XCTAssertThrowsError(try PairingCertificates.makeChain(devicePublicKeyPEM: Data("nonsense".utf8)))
    }

    /// The device's key is untrusted input of up to a whole lockdown frame (4 MB). An oversized one must not
    /// crash the app while the certificate is being written: DER lengths past 64 KB need a 3-byte length.
    func testOversizedDeviceKeyIsEncodedWithoutCrashing() throws {
        XCTAssertEqual(Array(DER.tlv(0x04, Data(count: 70_000)).prefix(5)), [0x04, 0x83, 0x01, 0x11, 0x70])
        let huge = PairingCertificates.pem("RSA PUBLIC KEY", DER.sequence(DER.tlv(0x02, Data(repeating: 0x7f, count: 70_000)),
                                                                          DER.integer(3)))
        let chain = try PairingCertificates.makeChain(devicePublicKeyPEM: huge)
        let der = try XCTUnwrap(TLSIdentity.pemBlocks(chain.deviceCertificatePEM).first?.der)
        var outer = DERReader(Array(der))
        let body = try outer.read(tag: 0x30)
        XCTAssertGreaterThan(body.count, 70_000)
        XCTAssertEqual(der.count, body.count + 5, "one certificate, 3-byte long-form length, nothing trailing")
    }

    func testPairRequestCarriesCertificatesButNoPrivateKey() throws {
        let pending = try PendingPairing(devicePublicKeyPEM: syntheticDevicePublicKeyPEM, systemBUID: "BUID-1", wifiMAC: "aa")
        let payload = pending.devicePayload
        XCTAssertEqual(Set(payload.keys), ["DeviceCertificate", "HostCertificate", "RootCertificate", "HostID", "SystemBUID", "WiFiMACAddress"])
        XCTAssertEqual(payload["HostID"] as? String, pending.hostID)
    }

    func testSavedPlistRoundTripsThroughThePairRecordParser() throws {
        let pending = try PendingPairing(devicePublicKeyPEM: syntheticDevicePublicKeyPEM, systemBUID: "BUID-1", wifiMAC: nil)
        let finished = pending.completed(escrowBag: Data([1, 2]))
        let plist = try finished.plistData()
        let parsed = try PairRecord(plistData: plist)
        XCTAssertEqual(parsed.hostID, pending.hostID)
        XCTAssertEqual(parsed.systemBUID, "BUID-1")
        let dict = try XCTUnwrap(PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any])
        XCTAssertEqual(dict["EscrowBag"] as? Data, Data([1, 2]))
        XCTAssertNotNil(dict["RootCertificate"] as? Data)
    }

    func testNothingRendersKeyMaterial() throws {
        let pending = try PendingPairing(devicePublicKeyPEM: syntheticDevicePublicKeyPEM, systemBUID: "B", wifiMAC: nil)
        let finished = pending.completed(escrowBag: Data([7]))
        for text in ["\(pending)", String(reflecting: pending), String(describing: finished),
                     String(reflecting: finished), { var s = ""; dump(finished, to: &s); return s }(),
                     { var s = ""; dump(pending, to: &s); return s }()] {
            XCTAssertFalse(text.contains("BEGIN"), text)
            XCTAssertFalse(text.contains(pending.hostID), text)
        }
    }
}
