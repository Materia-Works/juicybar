import AppKit
import ServiceManagement

/// Launch at login through SMAppService (public API). The system is the source of truth.
@MainActor
final class LaunchAtLogin: ObservableObject {
    @Published private(set) var isEnabled: Bool
    /// Why it is off although the user wants it on; nil when there is nothing to say.
    @Published private(set) var problem: Problem?

    enum Problem {
        /// The user turned JuicyBar off in System Settings: only they can turn it on again, there.
        case needsApproval
        /// macOS refused. Seen when Login Items still holds a JuicyBar with another signature: removing it there helps.
        case refused
    }

    private let service = SMAppService.mainApp
    private var observers: [NSObjectProtocol] = []

    init() {
        isEnabled = SMAppService.mainApp.status == .enabled
        // Approval happens in System Settings, outside the app: re-read the status whenever the user comes back.
        let center = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, NSWindow.didBecomeKeyNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
    }

    /// Opens System Settings → General → Login Items, where macOS asks the user to approve the app.
    func openLoginItems() { SMAppService.openSystemSettingsLoginItems() }

    func refresh() {
        isEnabled = service.status == .enabled
        if service.status == .requiresApproval { problem = .needsApproval }
        else if isEnabled || problem == .needsApproval { problem = nil }   // a refusal stays until it is solved
    }

    func set(_ on: Bool) {
        do {
            if on { try service.register() } else { try service.unregister() }
            problem = nil
        } catch {
            NSLog("JuicyBar: launch at login \(on ? "register" : "unregister") failed: \(error)")
            problem = on ? .refused : nil
        }
        refresh()
    }

    /// "On by default": registers once, on the very first launch; afterwards the user decides.
    func applyDefaultOnce(_ isFirstLaunch: Bool) {
        // An app macOS has never seen may read as `.notFound` rather than `.notRegistered`.
        if isFirstLaunch, service.status == .notRegistered || service.status == .notFound { set(true) }
        refresh()
    }
}
