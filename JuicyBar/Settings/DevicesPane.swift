import SwiftUI
import JuicyCore

/// What the Dispositivi and Info panes need from the app, so SettingsView stays decoupled from the model.
struct SettingsDevices {
    var preferences: DevicePreferences
    var known: () -> [KnownDevice]
    var addDevice: () -> Void
}

/// Human wording for a device's contact state, shared by Dispositivi and the diagnostics view.
enum ContactText {
    static func status(_ d: KnownDevice, now: Date = Date()) -> String {
        if d.isReachable {
            let channel = d.kind == .accessory ? "Bluetooth" : "Wi-Fi"
            let age = now.timeIntervalSince(d.lastContact)
            let when = age < 60 ? String(localized: "settings.devices.now")
                                : d.lastContact.formatted(date: .omitted, time: .shortened)
            return String(format: String(localized: "settings.devices.contact"), channel, when)
        }
        return String(format: String(localized: "settings.devices.unreachable"), duration(now.timeIntervalSince(d.lastContact)))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let f = DateComponentsFormatter()
        f.unitsStyle = .abbreviated
        f.maximumUnitCount = 1
        f.allowedUnits = seconds >= 86_400 ? [.day] : (seconds >= 3600 ? [.hour] : [.minute])
        return f.string(from: max(60, seconds)) ?? ""
    }
}

struct DevicesPane: View {
    let devices: SettingsDevices
    let theme: Theme
    @ObservedObject private var preferences: DevicePreferences

    init(devices: SettingsDevices, theme: Theme) {
        self.devices = devices
        self.theme = theme
        preferences = devices.preferences
    }

    var body: some View {
        // Re-read every few seconds: the status text and reachability change with time and sweeps.
        TimelineView(.periodic(from: .now, by: 5)) { timeline in
            let list = devices.known()
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .bottom) {
                    PaneHeader(title: "settings.section.devices", lead: "settings.devices.lead", theme: theme)
                    Button(action: devices.addDevice) {
                        Label("footer.addDevice", systemImage: "plus")
                    }
                    .buttonStyle(.borderedProminent).controlSize(.small).padding(.bottom, 18)
                }
                if list.isEmpty {
                    Text("settings.devices.empty").font(.system(size: 12.5)).foregroundStyle(theme.text2).padding(.horizontal, 6)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(list.enumerated()), id: \.element.id) { index, device in
                            if index > 0 { Rectangle().fill(theme.sep).frame(height: 0.5).padding(.leading, 14) }
                            DeviceRow(device: device, preferences: preferences, theme: theme, now: timeline.date)
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(theme.tile))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(theme.tileLine, lineWidth: 1))
                    Text("settings.devices.hint").font(.system(size: 11.5)).foregroundStyle(theme.text2)
                        .padding(.horizontal, 6).padding(.top, 10)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct DeviceRow: View {
    let device: KnownDevice
    let preferences: DevicePreferences
    let theme: Theme
    let now: Date
    @State private var name: String
    @FocusState private var focused: Bool

    init(device: KnownDevice, preferences: DevicePreferences, theme: Theme, now: Date) {
        self.device = device; self.preferences = preferences; self.theme = theme; self.now = now
        _name = State(initialValue: device.displayName)
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: device.symbol ?? (device.kind == .accessory ? "headphones" : "iphone"))
                .font(.system(size: 15)).foregroundStyle(theme.text)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.fill2))
            VStack(alignment: .leading, spacing: 4) {
                TextField(device.originalName, text: $name)
                    .textFieldStyle(.roundedBorder).focused($focused)
                    .accessibilityLabel(Text("settings.devices.rename"))
                    .onSubmit(commit)
                    .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
                Text(device.customName == nil ? " " : String(format: String(localized: "settings.devices.originalName"), device.originalName))
                    .font(.system(size: 11.5)).foregroundStyle(theme.text2)
            }
            HStack(spacing: 6) {
                Circle().fill(device.isHidden ? theme.text2 : (device.isReachable ? theme.band(.ok) : theme.band(.warn)))
                    .frame(width: 7, height: 7)
                Text(device.isHidden ? "settings.devices.hidden" : LocalizedStringKey(""))
                    .font(.system(size: 12)).foregroundStyle(theme.text2)
                    .overlay(alignment: .leading) {
                        if !device.isHidden { Text(ContactText.status(device, now: now)).font(.system(size: 12)).foregroundStyle(theme.text2).fixedSize() }
                    }
            }
            .frame(width: 190, alignment: .leading)
            Toggle("", isOn: Binding(get: { !device.isHidden }, set: { preferences.setHidden(!$0, for: device.id) }))
                .toggleStyle(.switch).labelsHidden()
                .accessibilityLabel(Text("settings.devices.visible"))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .opacity(device.isHidden ? 0.55 : 1)
        .onChange(of: device.displayName) { _, new in if !focused { name = new } }
    }

    private func commit() {
        preferences.setName(name, for: device.id, original: device.originalName)
        name = preferences.customName(for: device.id) ?? device.originalName
    }
}

/// Title and lead of a pane, for panes whose header shares a line with a button.
struct PaneHeader: View {
    let title: LocalizedStringKey
    let lead: LocalizedStringKey
    let theme: Theme
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(theme.text)
            Text(lead).font(.system(size: 12.5)).foregroundStyle(theme.text2).padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
