import XCTest
@testable import JuicyCore

final class PairRecordTests: XCTestCase {
    func testParsesTheFieldsASessionNeeds() throws {
        let record = try PairRecord(plistData: try Synthetic.recordPlist(hostID: "H-1"))
        XCTAssertEqual(record.hostID, "H-1")
        XCTAssertEqual(record.systemBUID, "00000000-TEST-SYSTEM-BUID-000000000001")
        XCTAssertEqual(record.hostCertificatePEM, Data(Synthetic.certificatePEM.utf8))
    }

    func testRecordMissingAFieldIsRejected() throws {
        let partial = try PropertyListSerialization.data(
            fromPropertyList: ["HostID": "H", "SystemBUID": "B"], format: .xml, options: 0)
        XCTAssertThrowsError(try PairRecord(plistData: partial)) {
            XCTAssertEqual($0 as? LockdownError, .malformedPairRecord)
        }
        XCTAssertThrowsError(try PairRecord(plistData: Data("not a plist".utf8)))
    }

    /// The credential must not leak through any way a value usually gets printed or logged.
    func testEveryRenderingIsRedacted() {
        let record = Synthetic.record(hostID: "SECRET-HOST-ID-VALUE")
        var dumped = ""
        dump(record, to: &dumped)
        let renderings = ["\(record)", String(describing: record), String(reflecting: record), dumped,
                          "\([record])", "\(["k": record])"]
        for text in renderings {
            XCTAssertFalse(text.contains("SECRET-HOST-ID-VALUE"), text)
            XCTAssertFalse(text.contains("BEGIN"), text)
            XCTAssertFalse(text.contains(Synthetic.privateKeyPKCS8PEM.split(separator: "\n")[1]), text)
        }
        XCTAssertTrue("\(record)".contains("redacted"))
    }
}
