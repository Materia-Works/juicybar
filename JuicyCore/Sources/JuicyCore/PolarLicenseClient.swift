import Foundation

/// The two public Polar values, kept in the app's Info.plist (`project.yml`). Neither is a secret.
/// Empty until the Polar account exists; `scripts/release.sh` refuses to build a release without them.
public struct PolarConfig: Equatable, Sendable {
    public let organizationID: String?
    public let checkoutURL: URL?

    public init(info: [String: Any]) {
        func value(_ key: String) -> String? { (info[key] as? String).flatMap { $0.isEmpty ? nil : $0 } }
        organizationID = value("JuicyPolarOrganization")
        checkoutURL = value("JuicyCheckoutURL").flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
    }
}

/// Asks Polar whether a Licenza is valid. Sends the key and the organization id, nothing else.
public struct PolarLicenseClient: LicenseChecking {
    public typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    public static let production = URL(string: "https://api.polar.sh")!

    private let organizationID: String?
    private let baseURL: URL
    private let transport: Transport

    public init(organizationID: String?, baseURL: URL = PolarLicenseClient.production,
                transport: @escaping Transport = PolarLicenseClient.network) {
        self.organizationID = organizationID; self.baseURL = baseURL; self.transport = transport
    }

    /// No cookies, no cache: nothing about the check stays on disk.
    public static let network: Transport = { request in
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        return try await session.data(for: request)
    }

    public func check(_ key: String) async -> LicenseCheck {
        guard let organizationID else {
            NSLog("JuicyBar: no Polar organization id in this build, a Licenza cannot be checked")
            return .unreachable
        }
        var request = URLRequest(url: baseURL.appendingPathComponent("v1/customer-portal/license-keys/validate"),
                                 timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("JuicyBar", forHTTPHeaderField: "User-Agent")
        request.httpBody = try? JSONEncoder().encode(["key": key, "organization_id": organizationID])
        guard let (data, response) = try? await transport(request), let http = response as? HTTPURLResponse else {
            return .unreachable
        }
        switch http.statusCode {
        case 200:
            // Not Polar's JSON (a proxy's own page): no answer. Polar says 404 for a revoked key, but a status
            // other than "granted" is honoured too.
            guard let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .unreachable }
            if let status = answer["status"] as? String, status != "granted" { return .notValid }
            return .valid
        case 404, 422: return .notValid
        default: return .unreachable
        }
    }
}
