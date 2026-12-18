import Foundation
import ServiceManagement

/// Launch at login through SMAppService (public API). The system is the source of truth.
@MainActor
final class LaunchAtLogin: ObservableObject {
    @Published private(set) var isEnabled: Bool
    /// Set when macOS refused the change (e.g. unsigned build) or wants approval in System Settings.
    @Published private(set) var needsAttention = false

    private let service = SMAppService.mainApp

    init() { isEnabled = SMAppService.mainApp.status == .enabled }

    func refresh() {
        isEnabled = service.status == .enabled
        needsAttention = service.status == .requiresApproval
    }

    func set(_ on: Bool) {
        do {
            if on { try service.register() } else { try service.unregister() }
            needsAttention = false
        } catch {
            NSLog("JuicyBar: launch at login \(on ? "register" : "unregister") failed: \(error)")
            needsAttention = on
        }
        isEnabled = service.status == .enabled
        if service.status == .requiresApproval { needsAttention = true }
    }

    /// "On by default": registers once, on the very first launch; afterwards the user decides.
    func applyDefaultOnce(_ isFirstLaunch: Bool) {
        if isFirstLaunch, service.status == .notRegistered { set(true) }
        refresh()
    }
}
