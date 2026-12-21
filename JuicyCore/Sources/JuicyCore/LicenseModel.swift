import Foundation
import Combine

/// What the user may do right now.
public enum LicenseState: Equatable, Sendable {
    /// The Prova is running: everything works. `daysLeft` is 1...7, the current day included.
    case trial(daysLeft: Int)
    /// The Prova is over and there is no Licenza: readings, alerts and widgets stop.
    case expired
    /// A Licenza was accepted on this Mac. Never checked again.
    case licensed
    /// The stored record could not be read. Everything works: a storage fault must never lock out a buyer.
    case unavailable

    public var isUnlocked: Bool { self != .expired }
}

/// The only thing kept about the Prova and the Licenza.
public struct LicenseRecord: Codable, Equatable, Sendable {
    public var trialStart: Date
    public var key: String?

    public init(trialStart: Date, key: String? = nil) { self.trialStart = trialStart; self.key = key }
}

/// Where the record lives: the login keychain in the app, memory in tests.
public protocol LicenseStore: AnyObject {
    /// nil only when there is certainly no record; throws when that cannot be known.
    func load() throws -> LicenseRecord?
    func save(_ record: LicenseRecord) throws
}

public enum LicenseCheck: Equatable, Sendable { case valid, notValid, unreachable }

public protocol LicenseChecking: Sendable {
    func check(_ key: String) async -> LicenseCheck
}

/// The Prova countdown and the unlock with a Licenza (docs/LICENSING.md). UI-free: storage, clock and the
/// Polar check are injected.
@MainActor
public final class LicenseModel: ObservableObject {
    public enum Activation: Equatable, Sendable { case idle, checking, notValid, unreachable }

    public static let trialDays = 7
    private static let day: TimeInterval = 86_400

    @Published public private(set) var state: LicenseState = .unavailable
    @Published public private(set) var activation: Activation = .idle

    private let store: LicenseStore
    private let checker: LicenseChecking
    private let clock: ModelClock
    private let settings: SettingsStore
    private var record: LicenseRecord?
    private var needsSave = false

    public init(store: LicenseStore, checker: LicenseChecking, settings: SettingsStore, clock: ModelClock = SystemClock()) {
        self.store = store; self.checker = checker; self.settings = settings; self.clock = clock
        refresh()
    }

    /// Works out the state again. Call it regularly: it is what makes the Prova end while the app runs.
    /// It also retries a read or a save that failed before.
    public func refresh() {
        if record == nil {
            do {
                if let stored = try store.load() { record = stored }
                else { record = LicenseRecord(trialStart: clock.now); needsSave = true }   // first launch
            } catch { /* stays nil: `.unavailable`, tried again next time */ }
        }
        if needsSave, let record, (try? store.save(record)) != nil { needsSave = false }
        let new = Self.state(of: record, at: clock.now)
        if new != state { state = new }
    }

    /// Asks once whether `key` is a valid Licenza and, if so, unlocks for good. A failure changes nothing but the message.
    public func activate(_ key: String) async {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, activation != .checking, state != .licensed else { return }
        activation = .checking
        switch await checker.check(key) {
        case .valid:
            record = LicenseRecord(trialStart: record?.trialStart ?? clock.now, key: key)
            needsSave = true
            activation = .idle
            refresh()
        case .notValid: activation = .notValid
        case .unreachable: activation = .unreachable
        }
    }

    /// Clears the last error, e.g. when the user edits the Licenza.
    public func clearError() {
        if activation == .notValid || activation == .unreachable { activation = .idle }
    }

    /// True only the first time it is asked: the Trial-ended window opens by itself once.
    public func claimTrialEndedShow() -> Bool {
        if settings.bool(forKey: Key.trialEndedShown) == true { return false }
        settings.set(true, forKey: Key.trialEndedShown)
        return true
    }

    private static func state(of record: LicenseRecord?, at now: Date) -> LicenseState {
        guard let record else { return .unavailable }
        if record.key != nil { return .licensed }
        let left = Double(trialDays) - now.timeIntervalSince(record.trialStart) / day
        if left <= 0 { return .expired }
        return .trial(daysLeft: min(trialDays, Int(left.rounded(.up))))   // a clock set back never shows more than 7
    }

    /// A model frozen in one state, for the developer snapshots.
    public init(preview state: LicenseState, activation: Activation = .idle) {
        final class Nothing: LicenseStore, SettingsStore {
            struct Unreadable: Error {}
            func load() throws -> LicenseRecord? { throw Unreadable() }
            func save(_ record: LicenseRecord) throws {}
            func integer(forKey key: String) -> Int? { nil }
            func bool(forKey key: String) -> Bool? { nil }
            func set(_ value: Int, forKey key: String) {}
            func set(_ value: Bool, forKey key: String) {}
        }
        struct NoChecker: LicenseChecking { func check(_ key: String) async -> LicenseCheck { .unreachable } }
        let nothing = Nothing()
        store = nothing; settings = nothing; checker = NoChecker(); clock = SystemClock()
        self.state = state
        self.activation = activation
    }

    enum Key { static let trialEndedShown = "settings.trialEndedShown" }
}
