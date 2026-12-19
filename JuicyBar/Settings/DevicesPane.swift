import SwiftUI
import JuicyCore

/// What the Dispositivi and Info panes need from the app, so SettingsView stays decoupled from the model.
struct SettingsDevices {
    var preferences: DevicePreferences
    var known: () -> [KnownDevice]
    var addDevice: () -> Void
}

extension KnownDevice {
    /// A Dispositivo that was never read has no name: it gets a generic label plus the last 4 characters of its id.
    func labelled() -> KnownDevice {
        guard neverRead else { return self }
        var d = self
        d.originalName = String(format: String(localized: "settings.devices.neverRead.name"), JuicyLog.tag(id))
        return d
    }
}

/// Human wording for a device's contact state, shared by Dispositivi and the diagnostics view.
enum ContactText {
    static func status(_ d: KnownDevice, now: Date = Date()) -> String {
        if d.neverRead { return String(localized: "settings.devices.neverRead.status") }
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
            let list = devices.known().map { $0.labelled() }
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .bottom) {
                    PaneHeader(title: "settings.section.devices", lead: "settings.devices.lead", theme: theme)
                    Button(action: devices.addDevice) {
                        Label("footer.addDevice", systemImage: "plus")
                    }
                    .buttonStyle(.themed(theme, .primary, size: .small)).padding(.bottom, 18)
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
                    .card(theme)
                    Text("settings.devices.hint").font(.system(size: 11.5)).foregroundStyle(theme.text2)
                        .padding(.horizontal, 6).padding(.top, 10)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// One Dispositivo (mockup `.prow` of section 6). Fixed columns, so every row lines up:
/// tile 34 | name field (grows) | status 150 | switch 34. Tile, status and switch centre on the name FIELD,
/// not on the row, so the "name on the device" line under a renamed field never pulls them out of line.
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
        HStack(alignment: .fieldCenter, spacing: 14) {
            Image(systemName: device.symbol ?? (device.kind == .accessory ? "headphones" : "iphone"))
                .font(.system(size: 15)).foregroundStyle(theme.text)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.tile))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.tileLine, lineWidth: 0.5))
                .alignmentGuide(.fieldCenter) { $0[VerticalAlignment.center] }
            VStack(alignment: .leading, spacing: 4) {
                TextField(device.originalName, text: $name)
                    .themedField(theme, focused: focused).focused($focused)
                    .accessibilityLabel(Text("settings.devices.rename"))
                    .onSubmit(commit)
                    .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
                    .alignmentGuide(.fieldCenter) { $0[VerticalAlignment.center] }
                if device.customName != nil {
                    Text(verbatim: String(format: String(localized: "settings.devices.originalName"), device.originalName))
                        .font(.system(size: 11.5)).foregroundStyle(theme.text2).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Circle().fill(device.isHidden ? theme.text3 : (device.isReachable ? theme.band(.ok) : theme.band(.warn)))
                    .frame(width: 7, height: 7)
                Text(verbatim: device.isHidden ? String(localized: "settings.devices.hidden") : ContactText.status(device, now: now))
                    .font(.system(size: 11.5)).foregroundStyle(theme.text2).lineLimit(1)
            }
            .frame(width: 150, alignment: .leading)
            .alignmentGuide(.fieldCenter) { $0[VerticalAlignment.center] }
            Toggle("", isOn: Binding(get: { !device.isHidden }, set: { preferences.setHidden(!$0, for: device.id) }))
                .toggleStyle(.themed(theme)).labelsHidden()
                .accessibilityLabel(Text("settings.devices.visible"))
                .alignmentGuide(.fieldCenter) { $0[VerticalAlignment.center] }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .opacity(device.isHidden ? 0.5 : 1)
        .onChange(of: device.displayName) { _, new in if !focused { name = new } }
    }

    private func commit() {
        preferences.setName(name, for: device.id, original: device.originalName)
        name = preferences.customName(for: device.id) ?? device.originalName
    }
}

private extension VerticalAlignment {
    /// The vertical centre of a Dispositivo's name field.
    enum FieldCenter: AlignmentID {
        static func defaultValue(in d: ViewDimensions) -> CGFloat { d[VerticalAlignment.center] }
    }
    static let fieldCenter = VerticalAlignment(FieldCenter.self)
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
