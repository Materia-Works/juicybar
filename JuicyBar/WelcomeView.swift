import SwiftUI
import JuicyCore

/// The first-launch Welcome screen (mockup section 3). Thin: state lives in `PermissionStatus`.
struct WelcomeView: View {
    @ObservedObject var permissions: PermissionStatus
    let onContinue: () -> Void
    @Environment(\.colorScheme) private var scheme
    private var theme: Theme { Theme(scheme) }
    private static let table = "Welcome"

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84)
            Text("welcome.title", tableName: Self.table)
                .font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(theme.text).padding(.top, 12)
            Text("welcome.intro", tableName: Self.table)
                .font(.system(size: 13.5)).foregroundStyle(theme.text2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 6).padding(.bottom, 18)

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
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.tile))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.tileLine, lineWidth: 0.5))

            Button(action: onContinue) {
                Text("welcome.continue", tableName: Self.table).frame(maxWidth: .infinity)
            }
            .controlSize(.large).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).padding(.top, 18)
            Text("welcome.footnote", tableName: Self.table)
                .font(.system(size: 11.5)).foregroundStyle(theme.text2).padding(.top, 10)
        }
        .padding(.horizontal, 32).padding(.top, 28).padding(.bottom, 22)
        .frame(width: 440)
        .onAppear { permissions.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permissions.refresh()
        }
    }

    private func row(_ key: String, symbol: String, colors: [UInt32], state: PermissionState,
                     action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(LinearGradient(
                    colors: colors.map { Color(.sRGB, red: Double(($0 >> 16) & 255) / 255,
                                               green: Double(($0 >> 8) & 255) / 255, blue: Double($0 & 255) / 255) },
                    startPoint: .top, endPoint: .bottom)))
            VStack(alignment: .leading, spacing: 1) {
                Text(LocalizedStringKey(key), tableName: Self.table).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.text)
                Text(LocalizedStringKey(key + ".desc"), tableName: Self.table).font(.system(size: 11.5))
                    .foregroundStyle(theme.text2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            switch state {
            case .granted:
                Label { Text("welcome.granted", tableName: Self.table) } icon: { Image(systemName: "checkmark") }
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.band(.ok))
            case .requested:
                Text("welcome.requested", tableName: Self.table).font(.system(size: 12)).foregroundStyle(theme.text2)
            case .notDetermined:
                Button(action: action) { Text("welcome.allow", tableName: Self.table) }.buttonStyle(.borderedProminent)
            case .denied:
                Button(action: action) { Text("welcome.openSettings", tableName: Self.table) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }
}
