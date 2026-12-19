import Foundation

/// Posts a low-battery notification. `UNUserNotificationCenter` in the app, a fake in tests.
public protocol LowBatteryNotifying: AnyObject {
    func notify(_ alert: LowBatteryAlert)
}

/// Glues the engine to the settings: always computes the icon state, sends notifications only
/// while the switch is on. A crossing seen while the switch is off is consumed, not queued.
public final class SogliaAlertController {
    private let engine = SogliaAlertEngine()
    private let settings: AppSettings
    private let notifier: LowBatteryNotifying

    public init(settings: AppSettings, notifier: LowBatteryNotifying) {
        self.settings = settings
        self.notifier = notifier
    }

    /// Call after every panel update and whenever the Soglia changes. Returns the icon state.
    @discardableResult
    public func update(_ state: PanelState) -> MenuBarState {
        let outcome = engine.evaluate(state, threshold: settings.threshold)
        if settings.notificationsEnabled { outcome.notifications.forEach(notifier.notify) }
        return outcome.menuBar
    }
}
