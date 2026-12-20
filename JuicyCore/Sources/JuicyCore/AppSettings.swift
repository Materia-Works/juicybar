import Foundation
import Combine

/// Where preferences live. `UserDefaults` in the app, an in-memory dictionary in tests.
public protocol SettingsStore: AnyObject {
    func integer(forKey key: String) -> Int?
    func bool(forKey key: String) -> Bool?
    func set(_ value: Int, forKey key: String)
    func set(_ value: Bool, forKey key: String)
}

extension UserDefaults: SettingsStore {
    public func integer(forKey key: String) -> Int? { object(forKey: key) as? Int }
    public func bool(forKey key: String) -> Bool? { object(forKey: key) as? Bool }
    public func set(_ value: Int, forKey key: String) { set(value as Any, forKey: key) }
    public func set(_ value: Bool, forKey key: String) { set(value as Any, forKey: key) }
}

/// The user's preferences that the core logic needs. Persisted on every change.
public final class AppSettings: ObservableObject {
    public static let thresholdRange = 5...50
    public static let defaultThreshold = 20

    private let store: SettingsStore

    /// The Soglia: percentage below which a device counts as low. Always within `thresholdRange`.
    @Published public var threshold: Int {
        didSet {
            let clamped = Self.clamp(threshold)
            if clamped != threshold { threshold = clamped; return }
            store.set(threshold, forKey: Key.threshold)
        }
    }

    /// Low-battery notifications on/off. Off never hides the red menu-bar icon.
    @Published public var notificationsEnabled: Bool {
        didSet { store.set(notificationsEnabled, forKey: Key.notifications) }
    }

    /// JuicyBar's icon in the Dock while it runs. On by default; off makes it a menu-bar-only app.
    @Published public var showInDock: Bool {
        didSet { store.set(showInDock, forKey: Key.showInDock) }
    }

    public init(store: SettingsStore) {
        self.store = store
        threshold = Self.clamp(store.integer(forKey: Key.threshold) ?? Self.defaultThreshold)
        notificationsEnabled = store.bool(forKey: Key.notifications) ?? true
        showInDock = store.bool(forKey: Key.showInDock) ?? true
    }

    /// True the first time it is asked, false afterwards: lets the app apply the "launch at login
    /// on by default" choice once and then leave later changes to the user.
    public func consumeFirstLaunch() -> Bool {
        if store.bool(forKey: Key.launchDefaultApplied) == true { return false }
        store.set(true, forKey: Key.launchDefaultApplied)
        return true
    }

    private static func clamp(_ v: Int) -> Int { min(max(v, thresholdRange.lowerBound), thresholdRange.upperBound) }

    enum Key {
        static let threshold = "settings.threshold"
        static let notifications = "settings.notificationsEnabled"
        static let showInDock = "settings.showInDock"
        static let launchDefaultApplied = "settings.launchAtLoginDefaultApplied"
    }
}
