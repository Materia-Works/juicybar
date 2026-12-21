import SwiftUI
import JuicyCore

/// One device as a name over a bar, with its level on the right. `roomy` is the larger size.
struct BarRow: View {
    let item: WidgetItem
    let style: WidgetStyle
    var roomy = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: item.symbol).font(.system(size: roomy ? 15 : 12))
                .foregroundStyle(item.isStale ? style.stale : style.text)
                .frame(width: roomy ? 22 : 18)
            VStack(alignment: .leading, spacing: roomy ? 5 : 3) {
                HStack(spacing: 4) {
                    Text(item.name).font(.system(size: roomy ? 13 : 12, weight: .medium)).lineLimit(1)
                        .foregroundStyle(item.isStale ? style.stale : style.text)
                    if item.isCharging && !item.isStale {
                        Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(style.band(item.band))
                    }
                    if item.isStale {
                        // The age alone: "Ultima lettura" next to a long name truncated both.
                        Text("· " + DeviceText.relativeAge(item.age)).font(.system(size: 10)).fixedSize()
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
                .font(.system(size: roomy ? 13.5 : 12.5, weight: .heavy, design: .rounded))
                .foregroundStyle(item.isStale ? style.stale : style.text)
                .frame(minWidth: 38, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DeviceText.accessibilityLabel(item))
    }
}
