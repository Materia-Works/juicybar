import SwiftUI
import JuicyCore

/// Settings → Aspetto (mockup section 5). The "Icona dell'app" group of the mockup is intentionally
/// absent: the app-icon palettes belong to ticket #18, which waits for the icon redesign (#3).
struct AppearancePane: View {
    @ObservedObject var appearance: AppearanceSettings
    let theme: Theme

    var body: some View {
        PaneScaffold(title: "settings.section.appearance", lead: "settings.appearance.lead", theme: theme) {
            SettingsGroup(title: "settings.appearance.group.theme", theme: theme) {
                SettingsRow(title: "settings.appearance.theme.title", detail: "settings.appearance.theme.detail", theme: theme) {
                    Segmented(selection: $appearance.theme, theme: theme, options: [
                        (.light, "settings.appearance.theme.light"),
                        (.dark, "settings.appearance.theme.dark"),
                        (.auto, "settings.appearance.theme.auto")])
                }
                SettingsRow(title: "settings.appearance.accent.title", detail: "settings.appearance.accent.detail", theme: theme) {
                    HStack(spacing: 9) {
                        ForEach(AccentPalette.allCases, id: \.self) { palette in swatch(palette) }
                    }
                }
            }
            SettingsGroup(title: "settings.appearance.group.panel", theme: theme) {
                HStack(spacing: 10) {
                    indicatorOption(.bars, "settings.appearance.indicator.bars")
                    indicatorOption(.rings, "settings.appearance.indicator.rings")
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
                SettingsRow(title: "settings.appearance.density.title", detail: "settings.appearance.density.detail", theme: theme) {
                    Segmented(selection: $appearance.density, theme: theme, options: [
                        (.normal, "settings.appearance.density.normal"),
                        (.compact, "settings.appearance.density.compact")])
                }
            }
        }
    }

    private func swatch(_ palette: AccentPalette) -> some View {
        let t = Theme(theme.dark ? .dark : .light, accent: palette)
        let on = appearance.accent == palette
        return Button { appearance.accent = palette } label: {
            Circle().fill(t.accentGradient).frame(width: 22, height: 22)
                .padding(3)
                .overlay(Circle().strokeBorder(on ? theme.text : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .help(Text(LocalizedStringKey("accent.\(palette.rawValue)")))
        .accessibilityLabel(Text(LocalizedStringKey("accent.\(palette.rawValue)")))
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func indicatorOption(_ style: IndicatorStyle, _ label: LocalizedStringKey) -> some View {
        let on = appearance.indicator == style
        return Button { appearance.indicator = style } label: {
            VStack(spacing: 8) {
                MiniPanel(rings: style == .rings, theme: theme)
                Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.text)
            }
            .padding(10).frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.fill2.opacity(0.6)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(on ? theme.accent : .clear, lineWidth: 2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Mockup `.seg`: a pill of text options, the selected one raised.
private struct Segmented<Value: Hashable>: View {
    @Binding var selection: Value
    let theme: Theme
    let options: [(Value, LocalizedStringKey)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                let (value, label) = options[i]
                let on = selection == value
                Button { selection = value } label: {
                    Text(label).font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(on ? theme.text : theme.text2)
                        .padding(.horizontal, 13).padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? theme.fill2 : .clear))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.fill2.opacity(0.6)))
    }
}

/// Three sample rows (iPhone 75, AirPods 98, Watch 12) as bars or rings, like the mockup's option cards.
private struct MiniPanel: View {
    let rings: Bool
    let theme: Theme
    private let rows: [(String, String, Int)] = [("iphone", "iPhone", 75), ("airpods", "AirPods", 98), ("applewatch", "Watch", 12)]

    var body: some View {
        VStack(spacing: 6) {
            ForEach(rows, id: \.1) { symbol, name, level in
                let colour = theme.band(ColourBand(level: level))
                HStack(spacing: 7) {
                    Image(systemName: symbol).font(.system(size: 11)).frame(width: 14)
                    Text(name).font(.system(size: 11)).frame(maxWidth: .infinity, alignment: .leading)
                    if rings {
                        ZStack {
                            Circle().stroke(theme.fill2, lineWidth: 3)
                            Circle().trim(from: 0, to: CGFloat(level) / 100)
                                .stroke(colour, lineWidth: 3).rotationEffect(.degrees(-90))
                        }
                        .frame(width: 20, height: 20)
                    } else {
                        Capsule().fill(theme.fill2).frame(width: 70, height: 5)
                            .overlay(alignment: .leading) { Capsule().fill(colour).frame(width: 70 * CGFloat(level) / 100) }
                        Text("\(level)").font(.system(size: 11, weight: .heavy, design: .rounded).monospacedDigit())
                            .frame(width: 28, alignment: .trailing)
                    }
                }
                .foregroundStyle(theme.text)
                .frame(height: 20)   // rings and bars rows equally tall, so both option cards match
            }
        }
    }
}
