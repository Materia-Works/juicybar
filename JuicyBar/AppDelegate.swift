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
    private let polar = PolarConfig(info: Bundle.main.infoDictionary ?? [:])
    private lazy var license = LicensePreview.model()
        ?? LicenseModel(store: KeychainLicenseStore(), checker: PolarLicenseClient(organizationID: polar.organizationID),
                        settings: UserDefaults.standard)
    /// Opens Polar's checkout in the browser; nil in a build without a checkout address.
    private lazy var buy: (() -> Void)? = polar.checkoutURL.map { url in { NSWorkspace.shared.open(url) } }
    private lazy var trialEnded = TrialEndedCoordinator(license: license, appearance: appearance, buy: buy,
                                                        openSettings: { [weak self] in self?.openSettings() })
    private lazy var updater = Updater()
    private lazy var settingsWindow = SettingsWindowController(
        settings: settings, appearance: appearance, launchAtLogin: launchAtLogin,
        devices: SettingsDevices(preferences: devicePreferences, known: { [battery] in battery.knownDevices },
                                 addDevice: { [weak self] in self?.openWizard() }),
        license: license, buy: buy, checkForUpdates: { [weak self] in self?.updater.checkNow() })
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
                                                  openWizard: { [weak self] in self?.openWizard() })

    func applicationDidFinishLaunching(_ notification: Notification) {
        viewModel.onRefresh = { [weak self] in self?.refresh() }
        viewModel.onSettings = { [weak self] in self?.openSettings() }
        viewModel.onQuit = { NSApp.terminate(nil) }
        viewModel.onAddDevice = { [weak self] in self?.openWizard() }
        addDevice.canAutoOpen = { [weak self] in
            guard let self else { return false }
            return license.state.isUnlocked && welcome.gate.allowsAutoOpenWizard
        }
        addDevice.startWatching()
        panel = PanelController(viewModel: viewModel, appearance: appearance)
        panel.onShow = { [weak self] in self?.refresh(onOpen: true) }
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

        // The panel's countdown, and the moment the Prova ends or a Licenza unlocks the app.
        settingsObservers.append(license.$state.removeDuplicates().sink { [weak self] state in
            if case .trial(let days) = state { self?.viewModel.trialDaysLeft = days } else { self?.viewModel.trialDaysLeft = nil }
        })
        settingsObservers.append(license.$state.map(\.isUnlocked).removeDuplicates().dropFirst().sink { [weak self] unlocked in
            DispatchQueue.main.async { if unlocked { self?.unlock() } else { self?.lock() } }
        })

        if license.state.isUnlocked { welcome.showIfFirstLaunch() } else { trialEnded.showByItselfOnce() }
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
                    guard let self, license.state.isUnlocked else { return }
                    await cameraBoost.tick { @MainActor [weak self] in self?.publish() }
                }
            }
        }
    }

    @objc private func togglePanel() {
        guard let button = statusItem.button, unlockedOrAsk() else { return }
        panel.toggle(below: button)
    }

    @objc private func openSettings() {
        panel.close()
        settingsWindow.show()
    }

    /// A click on the Dock icon opens the panel under the menu-bar drop.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let button = statusItem?.button, unlockedOrAsk(), !panel.isVisible { panel.show(below: button) }
        return false
    }

    // MARK: Prova and Licenza

    /// Whether the app may be used now; if the Prova is over, brings up the Trial-ended window instead.
    private func unlockedOrAsk() -> Bool {
        license.refresh()
        if !license.state.isUnlocked { trialEnded.show() }
        return license.state.isUnlocked
    }

    private func openWizard() {
        if unlockedOrAsk() { addDevice.show() }
    }

    /// The Prova just ended while the app was running.
    private func lock() {
        panel.close()
        publish()
        trialEnded.showByItselfOnce()
    }

    /// A Licenza was accepted after the Prova: everything resumes at once.
    private func unlock() {
        let fromWindow = trialEnded.close()
        welcome.showIfFirstLaunch()
        publish()
        refresh()
        if fromWindow, let button = statusItem?.button { panel.show(below: button) }
    }

    /// Pushes the current panel state to the panel and runs the below-Soglia rules on it.
    private func publish() {
        guard license.state.isUnlocked else {   // a sweep may still be answering when the Prova ends
            widgetPublisher?.publishTrialEnded()
            applyMenuBar(.neutral)
            return
        }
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

    private func refresh(onOpen: Bool = false) {
        license.refresh()
        guard license.state.isUnlocked else { return }
        Task { [battery, weak self] in
            // Publish as each source finishes: the Mac's own row must not wait for the Wi-Fi sweep.
            let publish: @Sendable () async -> Void = { @MainActor [weak self] in self?.publish() }
            if onOpen { await battery.refreshOnOpen(onUpdate: publish) } else { await battery.refresh(onUpdate: publish) }
        }
    }

    /// One targeted read of a just-added device, so it shows without waiting for the next sweep.
    private func refresh(device udid: String) {
        guard license.state.isUnlocked else { return }
        Task { [battery, weak self] in
            await battery.refreshDevices(["device.\(udid)"]) { @MainActor [weak self] in self?.publish() }
        }
    }
}
