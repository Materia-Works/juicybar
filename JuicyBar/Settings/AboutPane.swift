import SwiftUI
import JuicyCore

/// Settings → Info: version, the update check and the local diagnostics view.
struct AboutPane: View {
    let devices: SettingsDevices
    let theme: Theme
    let checkForUpdates: () -> Void

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?" }
    private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?" }

    var body: some View {
        PaneScaffold(title: "settings.section.about", lead: "settings.about.lead", theme: theme) {
            SettingsGroup(title: "settings.about.group.version", theme: theme) {
                SettingsRow(title: "JuicyBar", detail: LocalizedStringKey(String(format: String(localized: "settings.about.version.detail"), version, build)),
                            theme: theme) { EmptyView() }
            }
            SettingsGroup(title: "settings.about.group.updates", theme: theme) {
                SettingsRow(title: "settings.about.updates.title", detail: "settings.about.updates.detail", theme: theme) {
                    Button("settings.about.updates.button", action: checkForUpdates).buttonStyle(.themed(theme, size: .small))
                }
            }
            SettingsGroup(title: "settings.about.group.diagnostics", theme: theme) {
                TimelineView(.periodic(from: .now, by: 5)) { timeline in
                    let list = devices.known().map { $0.labelled() }
                    VStack(spacing: 0) {
                        if list.isEmpty {
                            Text("settings.about.diagnostics.empty").font(.system(size: 12.5)).foregroundStyle(theme.text2)
                                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ForEach(Array(list.enumerated()), id: \.element.id) { index, device in
                            if index > 0 { Rectangle().fill(theme.sep).frame(height: 0.5).padding(.leading, 14) }
                            DiagnosticsRow(device: device, theme: theme)
                        }
                    }
                }
            }
            Text("settings.about.diagnostics.hint").font(.system(size: 11.5)).foregroundStyle(theme.text2).padding(.horizontal, 6)
        }
    }
}

private struct DiagnosticsRow: View {
    let device: KnownDevice
    let theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(device.displayName).font(.system(size: 13.5, weight: .medium)).foregroundStyle(theme.text)
                Spacer()
                HStack(spacing: 5) {
                    Circle().fill(device.isReachable ? theme.band(.ok) : theme.band(.warn)).frame(width: 7, height: 7)
                    Text(device.isReachable ? "settings.about.diagnostics.reachable" : "settings.about.diagnostics.notReachable")
                        .font(.system(size: 12)).foregroundStyle(theme.text2)
                }
            }
            line(device.neverRead ? String(localized: "settings.about.diagnostics.neverRead")
                 : String(format: String(localized: "settings.about.diagnostics.success"),
                          device.lastContact.formatted(date: .abbreviated, time: .standard)))
            line(errorText)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func line(_ s: String) -> some View { Text(s).font(.system(size: 11.5)).foregroundStyle(theme.text2) }

    private var errorText: String {
        guard let f = device.lastFailure else { return String(localized: "settings.about.diagnostics.noError") }
        return String(format: String(localized: "settings.about.diagnostics.error"), Self.reason(f.reason),
                      f.at.formatted(date: .abbreviated, time: .standard))
    }

    private static func reason(_ r: DeviceFailureReason) -> String {
        switch r {
        case .timeout: return String(localized: "diag.reason.timeout")
        case .unreachable: return String(localized: "diag.reason.unreachable")
        case .connectionLost: return String(localized: "diag.reason.connectionLost")
        case .notPaired: return String(localized: "diag.reason.notPaired")
        case .notFound: return String(localized: "diag.reason.notFound")
        case .tlsFailed: return String(localized: "diag.reason.tlsFailed")
        case .refused(let word): return String(format: String(localized: "diag.reason.refused"), word)
        case .other: return String(localized: "diag.reason.other")
        }
    }
}
