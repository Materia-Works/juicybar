import Foundation
import Network

/// Local Network permission has no status API on macOS. It is derived from an NWBrowser for the mobdev
/// service: the system refuses the browse with the DNS-SD policy-denied error while access is not granted.
public enum LocalNetworkStatus: Sendable, Equatable {
    case requested, granted, denied

    /// `kDNSServiceErr_PolicyDenied`
    static let policyDenied: Int32 = -65570

    public init(browserState state: NWBrowser.State) {
        switch state {
        case .ready: self = .granted
        case .waiting(let error), .failed(let error):
            if case .dns(let code) = error, code == Self.policyDenied { self = .denied } else { self = .requested }
        default: self = .requested
        }
    }

    /// Browse results can only be delivered when access is granted.
    public static func after(results count: Int, current: LocalNetworkStatus) -> LocalNetworkStatus {
        count > 0 ? .granted : current
    }
}
