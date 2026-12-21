import SwiftUI
import WidgetKit
import JuicyCore

/// Medium widget: the first five devices of the panel, as rows with a bar.
struct MediumWidgetView: View {
    let entry: BatteryEntry
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let style = WidgetStyle(scheme)
        let items = entry.snapshot.items(for: .medium, at: entry.date)
        Group {
            if items.isEmpty {
                EmptyWidgetView(snapshot: entry.snapshot, style: style)
            } else {
                VStack(spacing: 5) {
                    ForEach(items) { BarRow(item: $0, style: style) }
                }
            }
        }
        .containerBackground(for: .widget) { style.background }
    }
}
