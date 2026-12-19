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
    private lazy var settingsWindow = SettingsWindowController(
        settings: settings, appearance: appearance, launchAtLogin: launchAtLogin,
        devices: SettingsDevices(preferences: devicePreferences, known: { [battery] in battery.knownDevices },
                                 addDevice: { [weak self] in self?.addDevice.show() }))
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
        viewModel.onSettings = { [weak self] in self?.panel.close(); self?.settingsWindow.show() }
        viewModel.onQuit = { NSApp.terminate(nil) }
        viewModel.onAddDevice = { [weak self] in self?.addDevice.show() }
        addDevice.canAutoOpen = { [weak self] in self?.welcome.gate.allowsAutoOpenWizard ?? true }
        addDevice.startWatching()
        panel = PanelController(viewModel: viewModel, appearance: appearance)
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

        // A Soglia or notifications change applies immediately, without waiting for the next sweep.
        settingsObservers = [settings.$threshold.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.publish() } },
                             settings.$notificationsEnabled.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.publish() } }]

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
            let image = NSImage(systemSymbolName: "battery.75percent",
                                accessibilityDescription: String(localized: "menubar.label"))
            image?.isTemplate = true
            button.image = image
            button.attributedTitle = NSAttributedString(string: "")
        case .low(let percent):
            let config = NSImage.SymbolConfiguration(paletteColors: [.systemRed])
            let image = NSImage(systemSymbolName: "battery.25percent",
                                accessibilityDescription: String(format: String(localized: "menubar.low"), percent))?
                .withSymbolConfiguration(config)
            image?.isTemplate = false
            button.image = image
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
