import Foundation

/// Why the last attempt to reach a Dispositivo failed. Never carries key material or raw payloads.
public enum DeviceFailureReason: Sendable, Equatable {
    case timeout, unreachable, connectionLost, notPaired, notFound, tlsFailed
    case refused(String)   // lockdownd's own error word, e.g. "PasswordProtected"
    case other

    init(_ error: Error) {
        switch error as? LockdownError {
        case .timeout: self = .timeout
        case .unreachable: self = .unreachable
        case .connectionLost: self = .connectionLost
        case .notPaired: self = .notPaired
        case .tlsFailed: self = .tlsFailed
        case .refused(let word): self = .refused(word)
        default: self = .other
        }
    }
}

public struct DeviceFailure: Sendable, Equatable {
    public var reason: DeviceFailureReason
    public var at: Date
}

/// The last failed attempt per Dispositivo, kept in memory for the diagnostics view (nothing leaves the Mac).
public final class DeviceDiagnostics: @unchecked Sendable {
    private let lock = NSLock()
    private var failures: [String: DeviceFailure] = [:]
    public init() {}
    public func recordFailure(_ reason: DeviceFailureReason, for id: String, at: Date) {
        lock.withLock { failures[id] = DeviceFailure(reason: reason, at: at) }
    }
    public func lastFailure(for id: String) -> DeviceFailure? { lock.withLock { failures[id] } }
}

/// One known Dispositivo or Accessorio as Settings shows it: hidden ones included.
public struct KnownDevice: Sendable, Equatable, Identifiable {
    public var id: String
    public var kind: SourceKind
    /// The name the device reports about itself.
    public var originalName: String
    public var customName: String?
    public var isHidden: Bool
    public var symbol: String?
    /// The last successful contact: the timestamp of its last Lettura.
    public var lastContact: Date
    /// Answering now: in the current state and not stale.
    public var isReachable: Bool
    /// The last failed attempt, only when it is newer than the last success.
    public var lastFailure: DeviceFailure?

    public var displayName: String { customName ?? originalName }
}
