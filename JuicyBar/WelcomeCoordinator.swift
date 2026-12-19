import AppKit
import SwiftUI
import JuicyCore

/// Shows the Welcome window on first launch only. "Continua" closes it and opens the Add-device wizard.
@MainActor
final class WelcomeCoordinator: NSObject, NSWindowDelegate {
    let gate: WelcomeGate
    private let permissions = PermissionStatus()
    private let appearance: AppearanceSettings
    private let openWizard: () -> Void
    private var glass: GlassWindow?
    private var window: NSWindow? { glass?.window }

    init(gate: WelcomeGate, appearance: AppearanceSettings, openWizard: @escaping () -> Void) {
        self.gate = gate
        self.appearance = appearance
        self.openWizard = openWizard
    }

    func showIfFirstLaunch() {
        guard gate.claimFirstShow() else { return }
        let permissions = self.permissions
        let glass = GlassWindow(title: String(localized: "welcome.window"), appearance: appearance) { [weak self] in
            WelcomeView(permissions: permissions) {
                self?.window?.close()
                self?.openWizard()
            }
        }
        glass.window.delegate = self
        glass.window.center()
        self.glass = glass
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        gate.didClose()
        glass = nil
    }
}
