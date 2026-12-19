import AppKit
import CoreBluetooth
import Network
import UserNotifications

enum PermissionState { case granted, notDetermined, denied, requested }

/// The three permissions of the Welcome screen. Bluetooth and notifications report their real status
/// through public APIs. Local network has none: it can only be requested (by starting a local Bonjour
/// browse, which makes macOS ask) and is then shown as "requested", never as granted.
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

    func requestLocalNetwork() {
        guard !isPreview else { return }
        browser?.cancel()
        let browser = NWBrowser(for: .bonjour(type: "_apple-mobdev2._tcp", domain: nil), using: .tcp)
        browser.stateUpdateHandler = { _ in }
        browser.browseResultsChangedHandler = { _, _ in }
        browser.start(queue: .main)
        self.browser = browser
        localNetwork = .requested
    }

    private func openPrivacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}
