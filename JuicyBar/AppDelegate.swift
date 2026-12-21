import AppKit
import SwiftUI
import Combine
import WidgetKit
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

    private let devicePreferences = DevicePreferences(store: UserDefaults.standard)
    private let diagnostics = DeviceDiagnostics()
    private lazy var battery = BatteryModel(sources: [MacBatterySource(), AccessoryBatterySource(), AirPodsSource(),
                                                      WiFiDeviceSource.makeDefault(diagnostics: diagnostics)],
                                            store: FileReadingStore(fileURL: FileReadingStore.defaultURL()),
                                            preferences: devicePreferences, diagnostics: diagnostics)
    private let viewModel = PanelViewModel()
    /// Mirrors the panel into the app-group container for the widgets; nil if the container is unavailable.
    private lazy var widgetPublisher: WidgetSnapshotPublisher? = FileWidgetSnapshotStore.inGroupContainer().map {
        WidgetSnapshotPublisher(store: $0, staleAfter: battery.staleAfter) { WidgetCenter.shared.reloadAllTimelines() }
    }
    private var statusItem: NSStatusItem!
    private var panel: PanelController!
    let settings = AppSettings(store: UserDefaults.standard)
    private let appearance = AppearanceSettings(store: UserDefaults.standard)
    private let launchAtLogin = LaunchAtLogin()
    private lazy var updater = Updater()
    private lazy var settingsWindow = SettingsWindowController(
        settings: settings, appearance: appearance, launchAtLogin: launchAtLogin,
        devices: SettingsDevices(preferences: devicePreferences, known: { [battery] in battery.knownDevices },
                                 addDevice: { [weak self] in self?.addDevice.show() }),
        checkForUpdates: { [weak self] in self?.updater.checkNow() })
    private var preferencesSub: AnyCancellable?
    private var timer: Timer?
    private var cameraTimer: Timer?
    private lazy var cameraBoost = ContinuityCameraBoost(monitor: AVCameraMonitor(), target: battery)
    private lazy var addDevice: AddDeviceCoordinator = {
        let coordinator = AddDeviceCoordinator(appearance: appearance)
        coordinator.onDeviceAdded = { [weak self] udid in self?.refresh(device: udid) }
        return coordinator
    }()
    private lazy var alerts = SogliaAlertController(settings: settings, notifier: SystemLowBatteryNotifier())
    private var settingsObservers: [AnyCancellable] = []
    private lazy var welcome = WelcomeCoordinator(gate: WelcomeGate(store: UserDefaults.standard), appearance: appearance,
                                                  openWizard: { [weak self] in self?.addDevice.show() })

    func applicationDidFinishLaunching(_ notification: Notification) {
        viewModel.onRefresh = { [weak self] in self?.refresh() }
        viewModel.onSettings = { [weak self] in self?.openSettings() }
        viewModel.onQuit = { NSApp.terminate(nil) }
        viewModel.onAddDevice = { [weak self] in self?.addDevice.show() }
        addDevice.canAutoOpen = { [weak self] in self?.welcome.gate.allowsAutoOpenWizard ?? true }
        addDevice.startWatching()
        panel = PanelController(viewModel: viewModel, appearance: appearance)
        launchAtLogin.applyDefaultOnce(settings.consumeFirstLaunch())

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = MenuBarGlyph.neutral(label: String(localized: "menubar.label"))
            button.target = self
            button.action = #selector(togglePanel)
        }

        // A Soglia or notifications change applies immediately, without waiting for the next sweep.
        settingsObservers = [settings.$threshold.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.publish() } },
                             settings.$notificationsEnabled.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.publish() } }]

        // Dock icon: applied now (the publisher emits the stored value) and on every toggle.
        NSApp.mainMenu = AppMenu.make(target: self, settings: #selector(openSettings))
        settingsObservers.append(settings.$showInDock.removeDuplicates().sink { show in
            DispatchQueue.main.async { AppMenu.applyDockPolicy(show: show) }
        })

        // The app icon follows the accent: applied now and on every change.
        settingsObservers.append(appearance.$accent.removeDuplicates().sink { palette in
            DispatchQueue.main.async { AppIconPalette.apply(palette) }
        })

        // A rename or hide shows in the panel at once, not at the next sweep.
        preferencesSub = devicePreferences.didChange.receive(on: DispatchQueue.main).sink { [weak self] in
            self?.publish()
        }

        welcome.showIfFirstLaunch()
        publish()   // Ultima lettura of known devices, before the first sweep
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        startCameraBoost()
        _ = updater   // starts the scheduled update checks
    }

    /// Every 10 s: is an iPhone in use as Continuity Camera? If so it is read once a minute.
    private func startCameraBoost() {
        cameraTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                Task { [weak self] in
                    guard let self else { return }
                    await cameraBoost.tick { @MainActor [weak self] in self?.publish() }
                }
            }
        }
    }

    @objc private func togglePanel() {
        guard let button = statusItem.button else { return }
        panel.toggle(below: button)
    }

    @objc private func openSettings() {
        panel.close()
        settingsWindow.show()
    }

    /// A click on the Dock icon opens the panel under the menu-bar drop.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let button = statusItem?.button, !panel.isVisible { panel.show(below: button) }
        return false
    }

    /// Pushes the current panel state to the panel and runs the below-Soglia rules on it.
    private func publish() {
        let state = battery.panelState
        viewModel.state = state
        widgetPublisher?.publish(state)
        applyMenuBar(alerts.update(state))
    }

    private func applyMenuBar(_ state: MenuBarState) {
        guard let button = statusItem?.button else { return }
        switch state {
        case .neutral:
            button.image = MenuBarGlyph.neutral(label: String(localized: "menubar.label"))
            button.attributedTitle = NSAttributedString(string: "")
        case .low(let percent):
            button.image = MenuBarGlyph.tinted(
                .systemRed, label: String(format: String(localized: "menubar.low"), percent))
            button.attributedTitle = NSAttributedString(
                string: " \(percent)%", attributes: [.foregroundColor: NSColor.systemRed,
                                                   .font: NSFont.menuBarFont(ofSize: 0)])
        }
    }

    private func refresh() {
        Task { [battery, weak self] in
            // Publish as each source finishes: the Mac's own row must not wait for the Wi-Fi sweep.
            await battery.refresh { @MainActor [weak self] in self?.publish() }
        }
    }

    /// One targeted read of a just-added device, so it shows without waiting for the next sweep.
    private func refresh(device udid: String) {
        Task { [battery, weak self] in
            await battery.refreshDevices(["device.\(udid)"]) { @MainActor [weak self] in self?.publish() }
        }
    }
}
