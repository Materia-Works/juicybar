import Foundation
import UserNotifications
import JuicyCore

/// Delivers the below-Soglia notification through the system notification center.
final class SystemLowBatteryNotifier: LowBatteryNotifying {
    private let center = UNUserNotificationCenter.current()
    private var askedPermission = false

    func notify(_ alert: LowBatteryAlert) {
        let center = self.center
        let post = {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "alert.title")
            content.body = String(format: String(localized: "alert.body"), alert.name, alert.level)
            content.sound = .default
            let request = UNNotificationRequest(identifier: "soglia.\(alert.deviceID)", content: content, trigger: nil)
            center.add(request) { error in
                if let error { NSLog("JuicyBar: notification failed: \(error.localizedDescription)") }
            }
        }
        if askedPermission { post(); return }
        askedPermission = true   // the first alert asks; the system remembers the answer
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in if granted { post() } }
    }
}
