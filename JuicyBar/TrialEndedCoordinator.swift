import AppKit
import Combine
import SwiftUI
import JuicyCore

/// Shows the Trial-ended window: by itself once, then whenever the drop is clicked. Closes it on unlocking.
@MainActor
final class TrialEndedCoordinator: NSObject, NSWindowDelegate {
    private let license: LicenseModel
    private let appearance: AppearanceSettings
    private let buy: (() -> Void)?
    private let openSettings: () -> Void
    private var glass: GlassWindow?

    init(license: LicenseModel, appearance: AppearanceSettings, buy: (() -> Void)?, openSettings: @escaping () -> Void) {
        self.license = license; self.appearance = appearance; self.buy = buy; self.openSettings = openSettings
    }

    func showByItselfOnce() {
        if license.claimTrialEndedShow() { show() }
    }

    func show() {
        _ = license.claimTrialEndedShow()   // seen now: it must not open by itself later
        if glass == nil {
            license.clearError()   // an old error means nothing over an empty field
            let glass = GlassWindow(title: String(localized: "license.expired.window"), appearance: appearance) { [license, buy, openSettings] in
                TrialEndedView(license: license, buy: buy, openSettings: openSettings, quit: { NSApp.terminate(nil) })
            }
            glass.window.delegate = self
            glass.window.center()
            self.glass = glass
        }
        glass?.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Closes the window; returns whether it was open.
    @discardableResult
    func close() -> Bool {
        guard let window = glass?.window else { return false }
        window.close()
        return true
    }

    func windowWillClose(_ notification: Notification) { glass = nil }
}
