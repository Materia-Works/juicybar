import AppKit
import SwiftUI
import Combine
import JuicyCore

/// The Settings window: glass chrome like the panel, sidebar on the left (mockup section 5).
@MainActor
final class SettingsWindowController {
    private var window: NSWindow?
    private let settings: AppSettings
    private let launchAtLogin: LaunchAtLogin
    private let devices: SettingsDevices
    private let appearance: AppearanceSettings
    private let license: LicenseModel
    private let buy: (() -> Void)?
    private let checkForUpdates: () -> Void
    private var appearanceSub: AnyCancellable?

    init(settings: AppSettings, appearance: AppearanceSettings, launchAtLogin: LaunchAtLogin, devices: SettingsDevices,
         license: LicenseModel, buy: (() -> Void)?, checkForUpdates: @escaping () -> Void) {
        self.license = license
        self.buy = buy
        self.checkForUpdates = checkForUpdates
        self.devices = devices
        self.settings = settings
        self.appearance = appearance
        self.launchAtLogin = launchAtLogin
    }

    func show() {
        if window == nil { window = makeWindow() }
        launchAtLogin.refresh()
        license.refresh()
        license.clearError()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let root = SettingsView(settings: settings, appearance: appearance, launchAtLogin: launchAtLogin, devices: devices,
                                license: license, buy: buy, checkForUpdates: checkForUpdates)
            .background(GlassBackground(cornerRadius: 0))
            .environmentObject(appearance)   // after .background, so GlassBackground sees it too
            .ignoresSafeArea()
        let hosting = NSHostingView(rootView: root)
        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        hosting.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: effect.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])

        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 520),
                         styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.isReleasedWhenClosed = false
        w.title = String(localized: "footer.settings")
        w.contentView = effect
        appearanceSub = appearance.$theme.sink { [weak w] in w?.appearance = $0.nsAppearance }
        w.center()
        return w
    }
}
