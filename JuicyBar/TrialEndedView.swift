import SwiftUI
import JuicyCore

/// The Trial-ended window (mockup "La prova è finita"). Settings and Quit are here too: with the panel
/// locked and no Dock icon there is no other way to reach them.
struct TrialEndedView: View {
    @ObservedObject var license: LicenseModel
    /// nil when this build has no checkout address: the button is then off.
    let buy: (() -> Void)?
    let openSettings: () -> Void
    let quit: () -> Void
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var appearance: AppearanceSettings
    private var theme: Theme { Theme(scheme, accent: appearance.accent) }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 70, height: 70)
                .shadow(color: theme.accent.opacity(0.35), radius: 10, y: 8)
            Text("license.expired.title")
                .font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(theme.text).padding(.top, 10)
            Text("license.expired.intro")
                .font(.system(size: 13)).foregroundStyle(theme.text2).multilineTextAlignment(.center)
                .lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 6).padding(.bottom, 16)
            Button { buy?() } label: { Text("license.buy") }
                .buttonStyle(.themed(theme, .primary, size: .wide)).disabled(buy == nil)
            LicenseEntry(license: license, theme: theme, stacked: true).padding(.top, 12)
            Text("license.footnote")
                .font(.system(size: 11.5)).foregroundStyle(theme.text2).padding(.top, 12)
            HStack(spacing: 14) {
                Button(action: openSettings) { Text("footer.settings") }
                Button(action: quit) { Text("footer.quit") }
            }
            .buttonStyle(.plain).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.text2).padding(.top, 14)
        }
        .padding(.horizontal, 32).padding(.top, 40).padding(.bottom, 24)
        .frame(width: 420)
    }
}
