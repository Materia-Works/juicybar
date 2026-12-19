import SwiftUI
import JuicyCore

/// The first-launch Welcome screen (mockup section 3). Thin: state lives in `PermissionStatus`.
struct WelcomeView: View {
    @ObservedObject var permissions: PermissionStatus
    let onContinue: () -> Void
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var appearance: AppearanceSettings
    private var theme: Theme { Theme(scheme, accent: appearance.accent) }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
                .shadow(color: theme.accent.opacity(0.35), radius: 10, y: 8)
            Text("welcome.title")
                .font(.system(size: 28, weight: .heavy, design: .rounded)).foregroundStyle(theme.text).padding(.top, 12)
            Text("welcome.intro")
                .font(.system(size: 13.5)).foregroundStyle(theme.text2).multilineTextAlignment(.center)
                .lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 6).padding(.bottom, 18)
                .padding(.horizontal, 10)

            VStack(spacing: 0) {
                row("welcome.bluetooth", symbol: "dot.radiowaves.left.and.right", colors: [0x4facfe, 0x2b6fe0],
                    state: permissions.bluetooth, action: permissions.requestBluetooth)
                Rectangle().fill(theme.sep).frame(height: 0.5)
                row("welcome.network", symbol: "house.fill", colors: [0x5ee7a0, 0x0e9f78],
                    state: permissions.localNetwork, action: permissions.requestLocalNetwork)
                Rectangle().fill(theme.sep).frame(height: 0.5)
                row("welcome.notifications", symbol: "bell.fill", colors: [0xff8c9d, 0xd93f5b],
                    state: permissions.notifications, action: permissions.requestNotifications)
            }
            .card(theme)

            Button(action: onContinue) { Text("welcome.continue") }
                .buttonStyle(.themed(theme, .primary, size: .wide)).keyboardShortcut(.defaultAction).padding(.top, 18)
            Text("welcome.footnote")
                .font(.system(size: 11.5)).foregroundStyle(theme.text2).padding(.top, 10)
        }
        .padding(.horizontal, 34).padding(.top, 40).padding(.bottom, 26)
        .frame(width: 540)
        .onAppear { permissions.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permissions.refresh()
        }
    }

    private func row(_ key: String, symbol: String, colors: [UInt32], state: PermissionState,
                     action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(LinearGradient(
                    colors: colors.map { Color(.sRGB, red: Double(($0 >> 16) & 255) / 255,
                                               green: Double(($0 >> 8) & 255) / 255, blue: Double($0 & 255) / 255) },
                    startPoint: .top, endPoint: .bottom)))
            VStack(alignment: .leading, spacing: 1) {
                Text(LocalizedStringKey(key)).font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.text)
                Text(LocalizedStringKey(key + ".desc")).font(.system(size: 12))
                    .foregroundStyle(theme.text2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            switch state {
            case .granted:
                Label { Text("welcome.granted") } icon: { Image(systemName: "checkmark") }
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(theme.band(.ok))
            case .requested:
                Text("welcome.requested").font(.system(size: 12)).foregroundStyle(theme.text2)
            case .notDetermined:
                Button(action: action) { Text("welcome.allow") }.buttonStyle(.themed(theme, .primary, size: .small))
            case .denied:
                Button(action: action) { Text("welcome.openSettings") }.buttonStyle(.themed(theme, size: .small))
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }
}

extension View {
    /// Mockup `.card`: the tile fill with a 1 px inner line, radius 22.
    func card(_ theme: Theme, radius: CGFloat = 22) -> some View {
        background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(theme.tile))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(theme.tileLine, lineWidth: 1))
    }
}
