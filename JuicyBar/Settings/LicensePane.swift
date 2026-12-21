import SwiftUI
import JuicyCore

/// Settings → Licenza: where the Prova stands, buying, and the field for a Licenza.
struct LicensePane: View {
    @ObservedObject var license: LicenseModel
    let buy: (() -> Void)?
    let theme: Theme

    var body: some View {
        PaneScaffold(title: "settings.section.license", lead: "settings.license.lead", theme: theme) {
            SettingsGroup(title: "settings.license.group.status", theme: theme) {
                switch license.state {
                case .trial(let days):
                    SettingsRow(title: "trial.left \(days)", detail: "settings.license.trial.detail", theme: theme) { buyButton }
                case .expired:
                    SettingsRow(title: "license.expired.title", detail: "settings.license.expired.detail", theme: theme) { buyButton }
                case .licensed:
                    SettingsRow(title: "settings.license.active.title", detail: "settings.license.active.detail", theme: theme) {
                        Image(systemName: "checkmark.seal.fill").font(.system(size: 18)).foregroundStyle(theme.band(.ok))
                    }
                case .unavailable:
                    SettingsRow(title: "settings.license.unavailable.title", detail: "settings.license.unavailable.detail",
                                theme: theme) { EmptyView() }
                }
            }
            if license.state != .licensed {
                SettingsGroup(title: "settings.license.group.key", theme: theme) {
                    LicenseEntry(license: license, theme: theme).padding(.horizontal, 14).padding(.vertical, 11)
                }
                Text("license.footnote").font(.system(size: 11.5)).foregroundStyle(theme.text2).padding(.horizontal, 6)
            }
        }
    }

    private var buyButton: some View {
        Button { buy?() } label: { Text("license.buy") }
            .buttonStyle(.themed(theme, .primary, size: .small)).disabled(buy == nil)
    }
}
