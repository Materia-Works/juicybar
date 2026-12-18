import XCTest
@testable import JuicyCore

final class TLSIdentityTests: XCTestCase {
    func testBuildsAnIdentityFromPKCS8AndFromPKCS1Keys() throws {
        XCTAssertNoThrow(try TLSIdentity.make(from: Synthetic.record(keyPEM: Synthetic.privateKeyPKCS8PEM)))
        XCTAssertNoThrow(try TLSIdentity.make(from: Synthetic.record(keyPEM: Synthetic.privateKeyPKCS1PEM)))
    }

    func testKeyThatDoesNotBelongToTheCertificateIsRejected() {
        XCTAssertThrowsError(try TLSIdentity.make(from: Synthetic.record(keyPEM: Synthetic.otherPrivateKeyPKCS8PEM))) {
            XCTAssertEqual($0 as? LockdownError, .malformedPairRecord)
        }
    }

    func testGarbageIsRejected() {
        let junk = PairRecord(hostID: "h", systemBUID: "b", hostCertificatePEM: Data("nope".utf8),
                              hostPrivateKeyPEM: Data("nope".utf8), deviceCertificatePEM: Data("nope".utf8))
        XCTAssertThrowsError(try TLSIdentity.make(from: junk))
        XCTAssertThrowsError(try TLSIdentity.unwrapPKCS8(Data([0x30, 0x03, 0x02, 0x01])))
    }

    func testIdentityDoesNotLandInAKeychain() throws {
        func identityCount() -> Int {
            var result: CFTypeRef?
            let query: [CFString: Any] = [kSecClass: kSecClassIdentity, kSecMatchLimit: kSecMatchLimitAll,
                                          kSecReturnRef: true]
            return SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess
                ? (result as? [Any])?.count ?? 0 : 0
        }
        let before = identityCount()
        _ = try TLSIdentity.make(from: Synthetic.record())
        XCTAssertEqual(identityCount(), before)
    }
}
