import SwiftUI
@testable import JuicyCore   // PanelRow / KnownDevice have no public initialisers; this tool only builds in Debug

/// Every screen and state to render, from SYNTHETIC data only (made-up people and devices).
final class MemoryStore: SettingsStore, StringSettingsStore {
    private var ints: [String: Int] = [:], bools: [String: Bool] = [:], strings: [String: String] = [:]
    func integer(forKey key: String) -> Int? { ints[key] }
    func bool(forKey key: String) -> Bool? { bools[key] }
    func set(_ value: Int, forKey key: String) { ints[key] = value }
    func set(_ value: Bool, forKey key: String) { bools[key] = value }
    func string(forKey key: String) -> String? { strings[key] }
    func set(_ value: String, forKey key: String) { strings[key] = value }
}

struct SnapshotScene {
    let name: String
    /// `dark` is whether the scene is drawn in the dark scheme.
    let build: @MainActor (_ dark: Bool) -> AnyView
}

enum Samples {
    static let now = Date()

    static func row(_ id: String, _ name: String, _ level: Int, symbol: String? = nil, charging: Bool = false,
                    age: TimeInterval = 90, stale: Bool = false, camera: Bool = false, parts: AirPodsParts? = nil) -> PanelRow {
        PanelRow(id: id, displayName: name, level: level, band: ColourBand(level: level), isCharging: charging,
                 symbol: symbol, parts: parts, age: age, isStale: stale, isCameraInUse: camera, takenAt: now - age)
    }

    static func panel(low: Bool = false) -> PanelState {
        let devices: [PanelRow] = low
            ? [row("d1", "iPad di Luca", 9, symbol: "ipad"), row("d2", "iPhone di Marta", 76, symbol: "iphone"),
               row("d3", "Apple Watch di Marta", 12, symbol: "applewatch", age: 7200, stale: true)]
            : [row("d1", "iPhone di Marta", 76, symbol: "iphone", camera: true),
               row("d2", "iPad di Luca", 100, symbol: "ipad", charging: true),
               row("d3", "Apple Watch di Marta", 12, symbol: "applewatch", age: 7200, stale: true)]
        return PanelState(groups: [
            PanelGroup(kind: .devices, rows: devices),
            PanelGroup(kind: .accessories, rows: [
                row("a1", "AirPods di Luca", 98, parts: AirPodsParts(left: 98, right: 100, caseLevel: 83)),
                row("a2", "Magic Keyboard", 62, symbol: "keyboard"),
                row("a3", "Magic Mouse", low ? 7 : 47, symbol: "magicmouse"),
                row("a4", "Magic Trackpad", 80, symbol: "rectangle.and.hand.point.up.left")]),
            PanelGroup(kind: .thisMac, rows: [row("m1", "MacBook Pro", 91, symbol: "laptopcomputer", charging: true)]),
        ], lastUpdated: now)
    }

    static let known: [KnownDevice] = [
        KnownDevice(id: "k1", kind: .device, originalName: "iPhone-K7Q2M9XR4T", customName: "iPhone di Marta", isHidden: false,
                    symbol: "iphone", lastContact: now - 120, isReachable: true, lastFailure: nil),
        KnownDevice(id: "k2", kind: .device, originalName: "iPad di Luca", customName: nil, isHidden: false,
                    symbol: "ipad", lastContact: now - 60 * 8, isReachable: true, lastFailure: nil),
        KnownDevice(id: "k3", kind: .device, originalName: "Apple Watch di Marta", customName: nil, isHidden: false,
                    symbol: "applewatch", lastContact: now - 7200, isReachable: false,
                    lastFailure: DeviceFailure(reason: .timeout, at: now - 600)),
        KnownDevice(id: "device.00008110-0000000000AB12CD", kind: .device, originalName: "", customName: nil, isHidden: false,
                    symbol: nil, lastContact: now - 300, isReachable: false,
                    lastFailure: DeviceFailure(reason: .unreachable, at: now - 300), neverRead: true),
        KnownDevice(id: "k4", kind: .accessory, originalName: "Marta's AirPods", customName: "AirPods di Marta", isHidden: false,
                    symbol: "airpods", lastContact: now - 30, isReachable: true, lastFailure: nil),
        KnownDevice(id: "k5", kind: .accessory, originalName: "Luca's AirPods", customName: nil, isHidden: true,
                    symbol: "airpods", lastContact: now - 86_400, isReachable: false, lastFailure: nil),
    ]

    static let phone = DeviceIdentity(udid: "00008110-000000000000001E", name: "iPhone di Marta", deviceClass: "iPhone", productVersion: "27.3")
    static let tablet = DeviceIdentity(udid: "00008112-000000000000002E", name: "iPad di Luca", deviceClass: "iPad", productVersion: "27.3")
}

@MainActor
enum Scenes {
    static func appearance(dark: Bool, accent: AccentPalette = .iris, rings: Bool = false, compact: Bool = false) -> AppearanceSettings {
        let a = AppearanceSettings(store: MemoryStore())
        a.theme = dark ? .dark : .light
        a.accent = accent
        a.indicator = rings ? .rings : .bars
        a.density = compact ? .compact : .normal
        return a
    }

    private static func panel(_ name: String, state: PanelState, accent: AccentPalette = .iris, rings: Bool = false,
                              compact: Bool = false, trialDaysLeft: Int? = nil) -> SnapshotScene {
        SnapshotScene(name: name) { dark in
            let model = PanelViewModel()
            model.state = state
            model.trialDaysLeft = trialDaysLeft
            return Chrome.panel(appearance(dark: dark, accent: accent, rings: rings, compact: compact), model: model, dark: dark)
        }
    }

    private static func settings(_ section: SettingsSection, name: String? = nil, license: LicenseState = .trial(daysLeft: 5),
                                 known: [KnownDevice] = Samples.known) -> SnapshotScene {
        SnapshotScene(name: name ?? "settings-\(section.rawValue)") { dark in
            let a = appearance(dark: dark)
            let view = SettingsView(settings: AppSettings(store: MemoryStore()), appearance: a, launchAtLogin: LaunchAtLogin(),
                                    devices: SettingsDevices(preferences: DevicePreferences(store: nil), known: { known },
                                                             addDevice: {}),
                                    license: LicenseModel(preview: license), buy: {}, section: section)
            return Chrome.window(a, dark: dark, size: CGSize(width: 780, height: 520)) { view }
        }
    }

    private static func welcome(_ name: String, _ b: PermissionState, _ n: PermissionState, _ c: PermissionState) -> SnapshotScene {
        SnapshotScene(name: name) { dark in
            let permissions = PermissionStatus(preview: b, localNetwork: n, notifications: c)
            return Chrome.window(appearance(dark: dark), dark: dark) { WelcomeView(permissions: permissions, onContinue: {}) }
        }
    }

    private static func trialEnded(_ name: String, _ activation: LicenseModel.Activation = .idle) -> SnapshotScene {
        SnapshotScene(name: name) { dark in
            let license = LicenseModel(preview: .expired, activation: activation)
            return Chrome.window(appearance(dark: dark), dark: dark) {
                TrialEndedView(license: license, buy: {}, openSettings: {}, quit: {})
            }
        }
    }

    private static func wizard(_ name: String, _ state: AddDeviceState, accent: AccentPalette = .iris) -> SnapshotScene {
        SnapshotScene(name: name) { dark in
            let model = AddDeviceModel(preview: state)
            return Chrome.window(appearance(dark: dark, accent: accent), dark: dark) { AddDeviceView(model: model) }
        }
    }

    static let all: [SnapshotScene] = [
        panel("panel-bars", state: Samples.panel()),
        panel("panel-rings", state: Samples.panel(), rings: true),
        panel("panel-compact", state: Samples.panel(), accent: .citrus, rings: true, compact: true),
        panel("panel-low", state: Samples.panel(low: true)),
        panel("panel-empty", state: .empty),
        panel("panel-trial", state: Samples.panel(), trialDaysLeft: 5),
        panel("panel-trial-last-day", state: Samples.panel(), trialDaysLeft: 1),
        trialEnded("trial-ended"),
        trialEnded("trial-ended-not-valid", .notValid),
        trialEnded("trial-ended-unreachable", .unreachable),
        welcome("welcome", .granted, .notDetermined, .notDetermined),
        welcome("welcome-denied", .granted, .requested, .denied),
        welcome("welcome-network-denied", .granted, .denied, .granted),
        welcome("welcome-all-granted", .granted, .granted, .granted),
        wizard("wizard-1-cable", .initial),
        wizard("wizard-1-cable-nodata", .waitingForCable(noDataCable: true)),
        wizard("wizard-1-choose", .choosingDevice([Samples.phone, Samples.tablet])),
        wizard("wizard-2-authorize", .waitingForAuthorization(Samples.phone, needsUnlock: false)),
        wizard("wizard-2-authorize-unlock", .waitingForAuthorization(Samples.phone, needsUnlock: true)),
        wizard("wizard-3-wifi", .enablingWiFi(Samples.phone)),
        wizard("wizard-4-unplug", .waitingForUnplug(Samples.tablet)),
        wizard("wizard-4-verifying", .verifying(Samples.phone)),
        wizard("wizard-5-done", .done(Samples.phone)),
        wizard("wizard-fail-denied", .failed(.denied, Samples.phone)),
        wizard("wizard-fail-notanswering", .failed(.notAnswering, Samples.phone)),
        wizard("wizard-fail-service", .failed(.serviceUnavailable, nil)),
        wizard("wizard-berry", .waitingForAuthorization(Samples.phone, needsUnlock: false), accent: .berry),
    ] + SettingsSection.allCases.map { settings($0) } + [
        settings(.license, name: "settings-license-expired", license: .expired),
        settings(.license, name: "settings-license-active", license: .licensed),
        settings(.license, name: "settings-license-unavailable", license: .unavailable),
        settings(.about, name: "settings-about-unread",
                 known: [Samples.known[0], Samples.known[3], Samples.known[2]]),
    ]
}
