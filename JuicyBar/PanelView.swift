import SwiftUI
import JuicyCore

@MainActor
final class PanelViewModel: ObservableObject {
    @Published var state: PanelState = .empty
    /// Days left of the Prova, shown in the footer; nil when there is no Prova to show.
    @Published var trialDaysLeft: Int?
    var onRefresh: () -> Void = {}
    var onSettings: () -> Void = {}
    var onAddDevice: () -> Void = {}
    var onQuit: () -> Void = {}
}

struct PanelView: View {
    @ObservedObject var model: PanelViewModel
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var appearance: AppearanceSettings

    private var theme: Theme { Theme(scheme, accent: appearance.accent) }
    private var compact: Bool { !appearance.density.showsSubtitle }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("JuicyBar").font(.system(size: 16, weight: .heavy, design: .rounded)).foregroundStyle(theme.text)
                Spacer()
                IconButton(symbol: "arrow.clockwise", label: "footer.refresh", theme: theme, action: model.onRefresh)
            }
            .padding(.leading, 8).padding(.trailing, 6).padding(.bottom, 4)

            if model.state.groups.isEmpty {
                Text("panel.empty")
                    .font(.system(size: 12)).foregroundStyle(theme.text2)
                    .padding(.horizontal, 10).padding(.vertical, 12)
            }
            ForEach(model.state.groups) { group in
                Text(Self.title(group.kind))
                    .font(.system(size: 11, weight: .bold)).tracking(1)
                    .textCase(.uppercase).foregroundStyle(theme.text2)
                    .padding(.horizontal, 10).padding(.top, compact ? 7 : 10).padding(.bottom, compact ? 2 : 4)
                ForEach(group.rows) { row in
                    DeviceRow(row: row, theme: theme, rings: appearance.indicator == .rings, compact: compact)
                }
            }
            footer
        }
        .padding(.top, 14).padding(.horizontal, 12).padding(.bottom, 10)
        .frame(width: 352)
        .background(Color.clear)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(theme.sep).frame(height: 0.5).padding(.top, 8)
            HStack(spacing: 6) {
                Group {
                    if let t = model.state.lastUpdated {
                        Text("footer.updated \(t.formatted(date: .omitted, time: .shortened))")
                    } else {
                        Text("footer.neverUpdated")
                    }
                }
                .font(.system(size: 11.5)).foregroundStyle(theme.text2).lineLimit(1)
                if let days = model.trialDaysLeft {
                    Text("trial.chip \(days)")
                        .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.text2).lineLimit(1).fixedSize()
                        .padding(.horizontal, 7).frame(height: 18)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.fill))
                }
                Spacer()
                IconButton(symbol: "plus", label: "footer.addDevice", theme: theme, action: model.onAddDevice)
                IconButton(symbol: "gearshape", label: "footer.settings", theme: theme, action: model.onSettings)
                IconButton(symbol: "power", label: "footer.quit", theme: theme, action: model.onQuit)
            }
            .padding(.horizontal, 6).padding(.top, 8)
        }
    }

    static func title(_ kind: PanelGroupKind) -> LocalizedStringKey {
        switch kind {
        case .devices: return "group.devices"
        case .accessories: return "group.accessories"
        case .thisMac: return "group.thisMac"
        }
    }
}

private struct IconButton: View {
    let symbol: String
    let label: LocalizedStringKey
    let theme: Theme
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13))
                .foregroundStyle(hovering ? theme.accent : theme.text2)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(hovering ? theme.hover : .clear))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .help(label)
        .onHover { hovering = $0 }
    }
}

private struct DeviceRow: View {
    let row: PanelRow
    let theme: Theme
    var rings = false
    var compact = false

    var body: some View {
        let colour = theme.band(row.band)
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.tile)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(theme.tileLine, lineWidth: 0.5)
                Image(systemName: row.parts != nil ? "airpods" : (row.symbol ?? "laptopcomputer")).font(.system(size: compact ? 12 : 15)).foregroundStyle(theme.text)
            }
            .frame(width: compact ? 24 : 32, height: compact ? 24 : 32)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(row.displayName).font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.text).lineLimit(1)
                    if row.isCameraInUse { CameraTag(theme: theme) }
                    if row.isCharging {
                        Image(systemName: "bolt.fill").font(.system(size: 10))
                            .foregroundStyle(theme.band(.ok))
                    }
                }
                if let parts = row.parts {
                    AirPodsParts(parts: parts, theme: theme)
                } else {
                    if !compact {
                        subtitle
                            .font(.system(size: 11.5)).foregroundStyle(theme.text2).padding(.top, 1)
                    }
                    if !rings {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(theme.fill2)
                            Capsule().fill(colour)
                                .frame(width: geo.size.width * CGFloat(row.level) / 100)
                        }
                    }
                    .frame(height: 6).padding(.top, compact ? 3 : 5)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)   // keeps the ring / percentage at the trailing edge

            if row.parts == nil && rings {
                LevelRing(level: row.level, colour: colour, track: theme.fill2, text: theme.text)
            } else if row.parts == nil {
                Text("\(row.level)%")
                    .font(.system(size: 14, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(row.band == .bad ? colour : theme.text)
                    .frame(minWidth: 44, alignment: .trailing)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, compact ? 4 : 7)
        .opacity(row.isStale ? 0.5 : 1)
    }

    /// A stale row says "Ultima lettura · 40 min fa" instead of its charging state.
    private var subtitle: Text {
        if row.isCameraInUse && !row.isStale { return Text("row.camera") }
        guard row.isStale else { return Text(row.isCharging ? "row.charging" : "row.onBattery") }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return Text("row.lastReading \(formatter.localizedString(fromTimeInterval: -row.age))")
    }
}

/// The "cam" tag of a phone in use as Continuity Camera.
private struct CameraTag: View {
    let theme: Theme
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "video.fill").font(.system(size: 8))
            Text("row.cameraTag").font(.system(size: 10, weight: .bold)).textCase(.uppercase)
        }
        .padding(.horizontal, 6).frame(height: 16)
        .foregroundStyle(theme.accent)
        .background(Capsule().fill(theme.accent.opacity(0.16)))
    }
}

/// "S 98  D 100  Custodia 83": one line; an unknown part shows "-", never 0.
private struct AirPodsParts: View {
    let parts: JuicyCore.AirPodsParts
    let theme: Theme

    var body: some View {
        HStack(spacing: 10) {
            part("airpods.left", parts.left)
            part("airpods.right", parts.right)
            part("airpods.case", parts.caseLevel)
        }
        .font(.system(size: 11.5)).foregroundStyle(theme.text2).padding(.top, 2)
    }

    private func part(_ label: LocalizedStringKey, _ value: Int?) -> some View {
        HStack(spacing: 3) {
            Text(label)
            Text(value.map(String.init) ?? "-").fontWeight(.bold).foregroundStyle(theme.text)
        }
    }
}

/// Ring indicator (mockup `.ringwrap`): 30 pt, status colour arc over a track, the level inside.
private struct LevelRing: View {
    let level: Int
    let colour: Color
    let track: Color
    let text: Color

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: 4)
            Circle().trim(from: 0, to: CGFloat(level) / 100)
                .stroke(colour, style: StrokeStyle(lineWidth: 4, lineCap: .butt))
                .rotationEffect(.degrees(-90))
            Text("\(level)").font(.system(size: 9.5, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(text)
        }
        .frame(width: 30, height: 30)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(level)%"))
    }
}
