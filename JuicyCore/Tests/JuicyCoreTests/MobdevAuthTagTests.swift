import XCTest
@testable import JuicyCore

final class MobdevAuthTagTests: XCTestCase {
    private let host = "00000000-TEST-HOST-ID-000000000001"
    private let identifier = "11111111-2222-3333-4444-555555555555"

    /// Expected value computed by pymobiledevice3's `compute_mobdev2_auth_tag` for these synthetic inputs.
    func testTagMatchesTheReferenceImplementation() {
        XCTAssertEqual(MobdevAuthTag.tag(hostID: host, identifier: identifier).base64EncodedString(), "exAl0go+NdQ=")
    }

    func testAnnouncementMatchesOnlyTheHostItIsPairedWith() {
        let tag = MobdevAuthTag.tag(hostID: host, identifier: identifier)
        let other = MobdevAuthTag.tag(hostID: "someone-else", identifier: identifier)
        let ours = MobdevAnnouncement(instance: "x", addresses: [], identifier: identifier, authTags: [other, tag])
        let theirs = MobdevAnnouncement(instance: "x", addresses: [], identifier: identifier, authTags: [other])
        XCTAssertTrue(MobdevAuthTag.matches(ours, hostID: host))
        XCTAssertFalse(MobdevAuthTag.matches(theirs, hostID: host))
    }

    func testAnnouncementWithoutTagsOrIdentifierMatchesNothing() {
        XCTAssertFalse(MobdevAuthTag.matches(MobdevAnnouncement(instance: "x", addresses: []), hostID: host))
        let noID = MobdevAnnouncement(instance: "x", addresses: [], identifier: nil,
                                      authTags: [MobdevAuthTag.tag(hostID: host, identifier: identifier)])
        XCTAssertFalse(MobdevAuthTag.matches(noID, hostID: host))
    }

    func testTXTRecordParsing() {
        func entry(_ s: String) -> [UInt8] { [UInt8(s.utf8.count)] + Array(s.utf8) }
        let bytes = entry("identifier=AAA") + entry("authTag=Zm9v") + entry("authTag#1=YmFy") + entry("flagonly")
        XCTAssertEqual(BrowseRun.parseTXT(bytes), ["identifier": "AAA", "authTag": "Zm9v", "authTag#1": "YmFy"])
        XCTAssertEqual(BrowseRun.parseTXT([200, 1, 2]), [:], "truncated entry is dropped, not crashed on")
    }
}
