import AppKit
import SwiftUI
import JuicyCore

/// Shows the Welcome window on first launch only. "Continua" closes it and opens the Add-device wizard.
@MainActor
final class WelcomeCoordinator: NSObject, NSWindowDelegate {
    let gate: WelcomeGate
    private let permissions = PermissionStatus()
    private let openWizard: () -> Void
    private var window: NSWindow?

    init(gate: WelcomeGate, openWizard: @escaping () -> Void) {
        self.gate = gate
        self.openWizard = openWizard
    }

    func showIfFirstLaunch() {
        guard gate.claimFirstShow() else { return }
        let view = WelcomeView(permissions: permissions) { [weak self] in
            self?.window?.close()
            self?.openWizard()
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = String(localized: "welcome.window", table: "Welcome")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        gate.didClose()
        window = nil
    }
}
