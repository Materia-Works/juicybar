import SwiftUI
import WidgetKit
import JuicyCore

/// Large widget: the panel's list, under the panel's section titles. Rows are roomy when they all fit.
struct LargeWidgetView: View {
    let entry: BatteryEntry
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let style = WidgetStyle(scheme)
        let sections = entry.snapshot.sections(for: .large, at: entry.date)
        Group {
            if sections.isEmpty {
                EmptyWidgetView(snapshot: entry.snapshot, style: style)
            } else {
                ViewThatFits(in: .vertical) {
                    list(sections, style: style, roomy: true)
                    list(sections, style: style, roomy: false)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .containerBackground(for: .widget) { style.background }
    }

    private func list(_ sections: [WidgetSection], style: WidgetStyle, roomy: Bool) -> some View {
        VStack(alignment: .leading, spacing: roomy ? 14 : 7) {
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: roomy ? 10 : 4) {
                    Text(Self.title(section.kind))
                        .font(.system(size: roomy ? 11 : 10, weight: .bold)).tracking(1)
                        .textCase(.uppercase).foregroundStyle(style.secondary)
                    ForEach(section.items) { BarRow(item: $0, style: style, roomy: roomy) }
                }
            }
        }
    }

    private static func title(_ kind: WidgetSnapshot.Kind) -> LocalizedStringKey {
        switch kind {
        case .device: return "widget.section.devices"
        case .accessory: return "widget.section.accessories"
        case .mac: return "widget.section.thisMac"
        }
    }
}
