import AppKit
import CoreBluetooth
import Network
import UserNotifications
import JuicyCore

enum PermissionState { case granted, notDetermined, denied, requested }

/// The three permissions of the Welcome screen. Bluetooth and notifications report their real status
/// through public APIs. Local network has none: it is requested by starting a local Bonjour browse (which
/// makes macOS ask) and its status is derived from that browse's state.
@MainActor
final class PermissionStatus: ObservableObject {
    @Published private(set) var bluetooth: PermissionState = .notDetermined
    @Published private(set) var notifications: PermissionState = .notDetermined
    @Published private(set) var localNetwork: PermissionState = .notDetermined

    /// Fixed states, never refreshed or requested: for developer snapshots of the Welcome screen.
    private let isPreview: Bool

    init() { isPreview = false }

    init(preview bluetooth: PermissionState, localNetwork: PermissionState, notifications: PermissionState) {
        isPreview = true
        self.bluetooth = bluetooth; self.localNetwork = localNetwork; self.notifications = notifications
    }

    private var central: CBCentralManager?
    private var browser: NWBrowser?

    func refresh() {
        guard !isPreview else { return }
        // Back from System Settings, or the prompt was answered meanwhile: look again (never before the
        // first request, which would raise the system prompt on its own).
        if (localNetwork == .denied || localNetwork == .requested) && browser == nil { startLocalNetworkProbe() }
        switch CBManager.authorization {
        case .allowedAlways: bluetooth = .granted
        case .notDetermined: bluetooth = .notDetermined
        default: bluetooth = .denied
        }
        UNUserNotificationCenter.current().getNotificationSettings { [weak self] s in
            let state: PermissionState
            switch s.authorizationStatus {
            case .authorized, .provisional, .ephemeral: state = .granted
            case .notDetermined: state = .notDetermined
            default: state = .denied
            }
            Task { @MainActor in self?.notifications = state }
        }
    }

    func requestBluetooth() {
        guard !isPreview else { return }
        if bluetooth == .denied { return openPrivacy("Privacy_Bluetooth") }
        central = CBCentralManager(delegate: nil, queue: nil)   // creating it triggers the system prompt
        Task { try? await Task.sleep(nanoseconds: 800_000_000); refresh() }
    }

    func requestNotifications() {
        guard !isPreview else { return }
        if notifications == .denied { return openPrivacy("Privacy_Notifications") }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] _, _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    /// Starts a browse for the mobdev service (which makes macOS ask) and derives the status from it
    /// (`LocalNetworkStatus`). A denial is shown but the browser keeps listening, so a later "Allow" in
    /// the system prompt still turns it to granted; it is cancelled once granted, or after the timeout.
    func requestLocalNetwork() {
        guard !isPreview else { return }
        if localNetwork == .denied { return openPrivacy("Privacy_LocalNetwork") }
        startLocalNetworkProbe()
    }

    private func startLocalNetworkProbe() {
        browser?.cancel()
        let browser = NWBrowser(for: .bonjour(type: "_apple-mobdev2._tcp", domain: nil), using: .tcp)
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            Task { @MainActor in
                guard let self, let browser, self.browser === browser else { return }
                self.apply(LocalNetworkStatus(browserState: state))
            }
        }
        browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
            let count = results.count
            Task { @MainActor in
                guard let self, let browser, self.browser === browser else { return }
                self.apply(.after(results: count, current: .requested))
            }
        }
        browser.start(queue: .main)
        self.browser = browser
        localNetwork = .requested
        JuicyLog.wifi.info("local network probe started")
        Task { @MainActor [weak self, weak browser] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard let self, let browser, self.browser === browser else { return }
            JuicyLog.wifi.info("local network probe timed out")
            self.stopProbe()
        }
    }

    private func apply(_ status: LocalNetworkStatus) {
        switch status {
        case .granted: localNetwork = .granted
        case .denied: localNetwork = .denied
        case .requested: return
        }
        JuicyLog.wifi.info("local network probe: \(String(describing: status), privacy: .public)")
        if status == .granted { stopProbe() }
    }

    private func stopProbe() {
        browser?.cancel()
        browser = nil
    }

    private func openPrivacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
