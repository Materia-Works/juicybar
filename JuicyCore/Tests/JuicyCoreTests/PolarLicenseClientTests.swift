import XCTest
@testable import JuicyCore

final class PolarLicenseClientTests: XCTestCase {
    private final class Sent: @unchecked Sendable { var requests: [URLRequest] = [] }
    private let sent = Sent()

    private func client(_ status: Int, _ body: String = "{}", organization: String? = "org-1") -> PolarLicenseClient {
        PolarLicenseClient(organizationID: organization) { [sent] request in
            sent.requests.append(request)
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    func testItSendsTheKeyAndTheOrganizationAndNothingElse() async throws {
        _ = await client(200).check("JUICY-1234")
        let request = try XCTUnwrap(sent.requests.first)
        XCTAssertEqual(request.url?.absoluteString, "https://api.polar.sh/v1/customer-portal/license-keys/validate")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: XCTUnwrap(request.httpBody)),
                       ["key": "JUICY-1234", "organization_id": "org-1"])
        XCTAssertEqual(request.allHTTPHeaderFields, ["Content-Type": "application/json", "User-Agent": "JuicyBar"])
    }

    func testPolarsAnswers() async {
        let cases: [(Int, String, LicenseCheck)] = [
            (200, #"{"status": "granted"}"#, .valid), (200, "{}", .valid),
            (200, #"{"status": "revoked"}"#, .notValid), (200, "<html>Sign in to the Wi-Fi</html>", .unreachable),
            (404, "{}", .notValid), (422, "{}", .notValid),
            (429, "{}", .unreachable), (500, "{}", .unreachable), (503, "", .unreachable), (403, "{}", .unreachable),
        ]
        for (status, body, expected) in cases {
            let answer = await client(status, body).check("JUICY-1234")
            XCTAssertEqual(answer, expected, "\(status) \(body)")
        }
    }

    func testNoNetworkMeansTryAgain() async {
        let offline = PolarLicenseClient(organizationID: "org-1") { _ in throw URLError(.notConnectedToInternet) }
        let answer = await offline.check("JUICY-1234")
        XCTAssertEqual(answer, .unreachable)
    }

    func testABuildWithoutAnOrganizationAsksNothing() async {
        let answer = await client(200, organization: nil).check("JUICY-1234")
        XCTAssertEqual(answer, .unreachable)
        XCTAssertTrue(sent.requests.isEmpty)
    }

    func testTheConfigurationReadsTheInfoPlistAndIgnoresBlanks() {
        let full = PolarConfig(info: ["JuicyPolarOrganization": "org-1", "JuicyCheckoutURL": "https://buy.polar.sh/x"])
        XCTAssertEqual(full.organizationID, "org-1")
        XCTAssertEqual(full.checkoutURL?.absoluteString, "https://buy.polar.sh/x")
        let blank = PolarConfig(info: ["JuicyPolarOrganization": "", "JuicyCheckoutURL": ""])
        XCTAssertNil(blank.organizationID)
        XCTAssertNil(blank.checkoutURL)
    }
}
