import XCTest
import Network
@testable import JuicyCore

final class LocalNetworkStatusTests: XCTestCase {
    private let policyDenied = NWError.dns(-65570)

    func testPolicyDeniedWhileWaitingOrFailedIsDenied() {
        XCTAssertEqual(LocalNetworkStatus(browserState: .waiting(policyDenied)), .denied)
        XCTAssertEqual(LocalNetworkStatus(browserState: .failed(policyDenied)), .denied)
    }

    func testReadyIsGranted() {
        XCTAssertEqual(LocalNetworkStatus(browserState: .ready), .granted)
    }

    func testOtherStatesAndOtherErrorsStayRequested() {
        XCTAssertEqual(LocalNetworkStatus(browserState: .setup), .requested)
        XCTAssertEqual(LocalNetworkStatus(browserState: .cancelled), .requested)
        XCTAssertEqual(LocalNetworkStatus(browserState: .waiting(.dns(-65537))), .requested)
        XCTAssertEqual(LocalNetworkStatus(browserState: .failed(.posix(.ECONNREFUSED))), .requested)
    }

    func testBrowseResultsMeanGrantedAndNoResultsChangeNothing() {
        XCTAssertEqual(LocalNetworkStatus.after(results: 1, current: .requested), .granted)
        XCTAssertEqual(LocalNetworkStatus.after(results: 1, current: .denied), .granted)
        XCTAssertEqual(LocalNetworkStatus.after(results: 0, current: .denied), .denied)
    }
}
