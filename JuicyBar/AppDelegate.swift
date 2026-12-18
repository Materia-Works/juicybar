import AppKit
import SwiftUI
import JuicyCore

@main
struct JuicyBarApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Default cadence: 5 minutes.
    private static let refreshInterval: TimeInterval = 300

    private let battery = BatteryModel(sources: [MacBatterySource(), AccessoryBatterySource(), AirPodsSource(),
                                                 WiFiDeviceSource.makeDefault()],
                                         store: FileReadingStore(fileURL: FileReadingStore.defaultURL()))
    private let viewModel = PanelViewModel()
    private var statusItem: NSStatusItem!
    private var panel: PanelController!
    let settings = AppSettings(store: UserDefaults.standard)
    private let launchAtLogin = LaunchAtLogin()
    private lazy var settingsWindow = SettingsWindowController(settings: settings, launchAtLogin: launchAtLogin)
    private var timer: Timer?
    private let addDevice = AddDeviceCoordinator()

    func applicationDidFinishLaunching(_ notification: Notification) {
        viewModel.onRefresh = { [weak self] in self?.refresh() }
        viewModel.onSettings = { [weak self] in self?.panel.close(); self?.settingsWindow.show() }
        viewModel.onQuit = { NSApp.terminate(nil) }
        viewModel.onAddDevice = { [weak self] in self?.addDevice.show() }
        addDevice.startWatching()
        panel = PanelController(viewModel: viewModel)
        launchAtLogin.applyDefaultOnce(settings.consumeFirstLaunch())

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "battery.75percent",
                                accessibilityDescription: String(localized: "menubar.label"))
            image?.isTemplate = true
            button.image = image
            button.target = self
            button.action = #selector(togglePanel)
        }

        viewModel.state = battery.panelState   // Ultima lettura of known devices, before the first sweep
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    @objc private func togglePanel() {
        guard let button = statusItem.button else { return }
        panel.toggle(below: button)
    }

    private func refresh() {
        Task { [battery, viewModel] in
            // Publish as each source finishes: the Mac's own row must not wait for the Wi-Fi sweep.
            await battery.refresh { @MainActor in viewModel.state = battery.panelState }
        }
    }
}
