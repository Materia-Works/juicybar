import Foundation

/// Decides when the Welcome screen is shown and keeps the auto-opening Add-device wizard out of its way.
///
/// Rules: the Welcome screen is shown once, the first time the app starts (the flag is stored as soon as
/// it is claimed, so closing it any way never brings it back). While it is open, a device plugged in
/// must not open the wizard on top of it: "Continua" opens the wizard instead.
public final class WelcomeGate {
    private let store: SettingsStore
    public private(set) var isOpen = false

    public init(store: SettingsStore) { self.store = store }

    /// True only the very first time it is asked; marks the Welcome screen as open.
    public func claimFirstShow() -> Bool {
        if store.bool(forKey: Key.shown) == true { return false }
        store.set(true, forKey: Key.shown)
        isOpen = true
        return true
    }

    public func didClose() { isOpen = false }

    /// Whether a newly cabled device may open the wizard by itself right now.
    public var allowsAutoOpenWizard: Bool { !isOpen }

    enum Key { static let shown = "settings.welcomeShown" }
}
