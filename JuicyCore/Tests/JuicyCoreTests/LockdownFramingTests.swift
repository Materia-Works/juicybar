import XCTest
@testable import JuicyCore

final class LockdownFramingTests: XCTestCase {
    func testEncodedFrameHasBigEndianLengthThenPlist() throws {
        let frame = try LockdownFraming.encode(["Request": "QueryType"])
        let length = frame.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
        XCTAssertEqual(length, frame.count - 4)
        let decoded = try LockdownFraming.decode(body: frame.dropFirst(4))
        XCTAssertEqual(decoded["Request"] as? String, "QueryType")
    }

    func testAbsurdFrameLengthsAreRefused() {
        XCTAssertThrowsError(try LockdownFraming.frameLength(header: Data([0, 0, 0, 0])))
        XCTAssertThrowsError(try LockdownFraming.frameLength(header: Data([0xff, 0xff, 0xff, 0xff])))
        XCTAssertThrowsError(try LockdownFraming.frameLength(header: Data([0, 0])))
        XCTAssertEqual(try LockdownFraming.frameLength(header: Data([0, 0, 1, 0])), 256)
    }

    func testNonDictionaryBodyIsMalformed() throws {
        let array = try PropertyListSerialization.data(fromPropertyList: [1, 2], format: .xml, options: 0)
        XCTAssertThrowsError(try LockdownFraming.decode(body: array))
        XCTAssertThrowsError(try LockdownFraming.decode(body: Data("garbage".utf8)))
    }
}
