import SwiftUI
import WidgetKit
import JuicyCore

/// Small widget: the first four devices of the panel, as rings.
struct SmallWidgetView: View {
    let entry: BatteryEntry
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let style = WidgetStyle(scheme)
        let items = entry.snapshot.items(for: .small, at: entry.date)
        Group {
            if items.isEmpty {
                EmptyWidgetView(snapshot: entry.snapshot, style: style)
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    ForEach(items) { RingCell(item: $0, style: style) }
                }
            }
        }
        .containerBackground(for: .widget) { style.background }
    }
}

private struct RingCell: View {
    let item: WidgetItem
    let style: WidgetStyle

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().stroke(style.track, lineWidth: 5)
                Circle().trim(from: 0, to: CGFloat(item.level) / 100)
                    .stroke(style.tint(item), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: item.symbol).font(.system(size: 14))
                    .foregroundStyle(item.isStale ? style.stale : style.text)
            }
            .frame(width: 46, height: 46)
            Text("\(item.level)%")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(item.isStale ? style.stale : style.text)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DeviceText.accessibilityLabel(item))
    }
}
