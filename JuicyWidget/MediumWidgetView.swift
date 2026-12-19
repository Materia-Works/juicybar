import SwiftUI
import WidgetKit
import JuicyCore

/// Medium widget: the five lowest devices as rows with a bar.
struct MediumWidgetView: View {
    let entry: BatteryEntry
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let style = WidgetStyle(dark: scheme == .dark)
        let items = entry.snapshot.items(for: .medium, at: entry.date)
        Group {
            if items.isEmpty {
                EmptyWidgetView(style: style)
            } else {
                VStack(spacing: 5) {
                    ForEach(items) { BarRow(item: $0, style: style) }
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }
}

private struct BarRow: View {
    let item: WidgetItem
    let style: WidgetStyle

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: item.symbol).font(.system(size: 12))
                .foregroundStyle(item.isStale ? style.stale : style.text)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(item.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        .foregroundStyle(item.isStale ? style.stale : style.text)
                    if item.isCharging && !item.isStale {
                        Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(style.band(item.band))
                    }
                    if item.isStale {
                        Text(DeviceText.staleAge(item)).font(.system(size: 10)).lineLimit(1)
                            .foregroundStyle(style.stale)
                    }
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(style.track)
                        Capsule().fill(style.tint(item)).frame(width: g.size.width * CGFloat(item.level) / 100)
                    }
                }
                .frame(height: 5)
            }
            Text("\(item.level)%")
                .font(.system(size: 12.5, weight: .heavy, design: .rounded))
                .foregroundStyle(item.isStale ? style.stale : style.text)
                .frame(minWidth: 38, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DeviceText.accessibilityLabel(item))
    }
}
