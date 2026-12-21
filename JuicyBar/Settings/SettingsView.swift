import SwiftUI
import JuicyCore

/// Sidebar sections, in mockup order.
enum SettingsSection: String, CaseIterable, Identifiable {
    case general, appearance, devices, notifications, license, about
    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .general: return "settings.section.general"
        case .appearance: return "settings.section.appearance"
        case .devices: return "settings.section.devices"
        case .notifications: return "settings.section.notifications"
        case .license: return "settings.section.license"
        case .about: return "settings.section.about"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .appearance: return "paintbrush"
        case .devices: return "iphone"
        case .notifications: return "bell"
        case .license: return "key"
        case .about: return "info.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var appearance: AppearanceSettings
    @ObservedObject var launchAtLogin: LaunchAtLogin
    @ObservedObject var license: LicenseModel
    let buy: (() -> Void)?
    let devices: SettingsDevices
    let checkForUpdates: () -> Void
    @State private var selection: SettingsSection
    @Environment(\.colorScheme) private var scheme

    init(settings: AppSettings, appearance: AppearanceSettings, launchAtLogin: LaunchAtLogin, devices: SettingsDevices,
         license: LicenseModel, buy: (() -> Void)?, checkForUpdates: @escaping () -> Void = {}, section: SettingsSection = .general) {
        self.settings = settings; self.appearance = appearance; self.launchAtLogin = launchAtLogin
        self.license = license; self.buy = buy
        self.devices = devices; self.checkForUpdates = checkForUpdates
        _selection = State(initialValue: section)
    }

    private var theme: Theme { Theme(scheme, accent: appearance.accent) }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Rectangle().fill(theme.sep).frame(width: 0.5)
            ScrollView { content.padding(.top, 52).padding(.horizontal, 28).padding(.bottom, 24) }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .tint(theme.accent)
        .frame(minWidth: 780, maxWidth: .infinity, minHeight: 520, maxHeight: .infinity)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsSection.allCases) { section in
                Button { selection = section } label: {
                    HStack(spacing: 9) {
                        Image(systemName: section.symbol).font(.system(size: 13)).opacity(0.8).frame(width: 16)
                        Text(section.title).font(.system(size: 13, weight: selection == section ? .semibold : .regular))
                        Spacer()
                    }
                    .foregroundStyle(theme.text)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(selection == section ? theme.accent.opacity(0.22) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == section ? .isSelected : [])
            }
            Spacer()
            // The parent brand. The asset has a light and a dark drawing; much smaller and "WORKS" is unreadable.
            Image("MateriaWorks").resizable().scaledToFit().frame(width: 148)
                .padding(.horizontal, 10).padding(.bottom, 10)
                .accessibilityLabel(Text(verbatim: "Materia Works"))
            foot.font(.system(size: 11)).foregroundStyle(theme.text2).padding(.horizontal, 10)
        }
        .padding(.horizontal, 10).padding(.top, 52).padding(.bottom, 14)
        .frame(width: 200)
    }

    /// "JuicyBar 1.0 · Prova: 5 giorni"; only the version once there is a Licenza.
    private var foot: Text {
        let version = Text(verbatim: "JuicyBar \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?")")
        switch license.state {
        case .trial(let days): return version + Text(verbatim: " · ") + Text("trial.sidebar \(days)")
        case .expired: return version + Text(verbatim: " · ") + Text("license.expired.window")
        case .licensed, .unavailable: return version
        }
    }

    @ViewBuilder private var content: some View {
        switch selection {
        case .general: GeneralPane(settings: settings, launchAtLogin: launchAtLogin, theme: theme)
        case .notifications: NotificationsPane(settings: settings, theme: theme)
        case .appearance: AppearancePane(appearance: appearance, theme: theme)
        case .devices: DevicesPane(devices: devices, theme: theme)
        case .about: AboutPane(devices: devices, theme: theme, checkForUpdates: checkForUpdates)
        case .license: LicensePane(license: license, buy: buy, theme: theme)
        }
    }
}

// MARK: - Panes

private struct GeneralPane: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var launchAtLogin: LaunchAtLogin
    let theme: Theme

    private var launchAtLoginDetail: LocalizedStringKey {
        switch launchAtLogin.problem {
        case .needsApproval: return "settings.launchAtLogin.attention"
        case .refused: return "settings.launchAtLogin.refused"
        case nil: return "settings.launchAtLogin.detail"
        }
    }

    var body: some View {
        PaneScaffold(title: "settings.section.general", lead: "settings.general.lead", theme: theme) {
            SettingsGroup(title: "settings.general.group.startup", theme: theme) {
                SettingsRow(title: "settings.launchAtLogin.title", detail: launchAtLoginDetail, theme: theme) {
                    HStack(spacing: 10) {
                        if launchAtLogin.problem != nil {
                            Button(action: launchAtLogin.openLoginItems) { Text("welcome.openSettings") }
                                .buttonStyle(.themed(theme, size: .small))
                        }
                        Toggle("", isOn: Binding(get: { launchAtLogin.isEnabled }, set: { launchAtLogin.set($0) }))
                            .toggleStyle(.themed(theme)).labelsHidden()
                    }
                }
                SettingsRow(title: "settings.dock.title", detail: "settings.dock.detail", theme: theme) {
                    Toggle("", isOn: $settings.showInDock).toggleStyle(.themed(theme)).labelsHidden()
                }
            }
            SettingsGroup(title: "settings.general.group.alerts", theme: theme) {
                SettingsRow(title: "settings.threshold.title", detail: "settings.threshold.detail", theme: theme) {
                    HStack(spacing: 10) {
                        ThemedSlider(value: $settings.threshold, range: AppSettings.thresholdRange, theme: theme)
                            .frame(width: 160)
                        Text("\(settings.threshold)%")
                            .font(.system(size: 14, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(theme.text).frame(width: 44, alignment: .trailing)
                    }
                }
            }
        }
    }
}

private struct NotificationsPane: View {
    @ObservedObject var settings: AppSettings
    let theme: Theme

    var body: some View {
        PaneScaffold(title: "settings.section.notifications", lead: "settings.notifications.lead", theme: theme) {
            SettingsGroup(title: "settings.notifications.group", theme: theme) {
                SettingsRow(title: "settings.notifications.low.title", detail: "settings.notifications.low.detail", theme: theme) {
                    Toggle("", isOn: $settings.notificationsEnabled).toggleStyle(.themed(theme)).labelsHidden()
                }
            }
        }
    }
}

// MARK: - Building blocks (mockup .smain / .grp / .card / .prow)

struct PaneScaffold<Body: View>: View {
    let title: LocalizedStringKey
    let lead: LocalizedStringKey
    let theme: Theme
    @ViewBuilder let body_: () -> Body

    init(title: LocalizedStringKey, lead: LocalizedStringKey, theme: Theme, @ViewBuilder content: @escaping () -> Body) {
        self.title = title; self.lead = lead; self.theme = theme; body_ = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(theme.text)
            Text(lead).font(.system(size: 12.5)).foregroundStyle(theme.text2).padding(.top, 2).padding(.bottom, 18)
            body_()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SettingsGroup<Body: View>: View {
    let title: LocalizedStringKey
    let theme: Theme
    @ViewBuilder let content: () -> Body

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.system(size: 11, weight: .bold)).tracking(1).textCase(.uppercase)
                .foregroundStyle(theme.text2).padding(.horizontal, 6)
            VStack(spacing: 0, content: content).card(theme)
        }
        .padding(.bottom, 16)
    }
}

struct SettingsRow<Control: View>: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let theme: Theme
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .medium)).foregroundStyle(theme.text)
                Text(detail).font(.system(size: 11.5)).foregroundStyle(theme.text2)
            }
            Spacer(minLength: 0)
            control()
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }
}
