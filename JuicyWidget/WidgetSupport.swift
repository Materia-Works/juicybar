import SwiftUI
import JuicyCore

/// Shown when there is nothing to list: no snapshot yet, nothing visible, or the Prova is over.
struct EmptyWidgetView: View {
    let snapshot: WidgetSnapshot
    let style: WidgetStyle

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: snapshot.trialEnded ? "key.fill" : "battery.0percent").font(.system(size: 22)).foregroundStyle(style.secondary)
            Text(snapshot.trialEnded ? "widget.trialEnded" : "widget.empty").font(.system(size: 12)).multilineTextAlignment(.center)
                .foregroundStyle(style.secondary)
        }
    }
}

enum DeviceText {
    /// "40 min fa" / "40 min ago", in the system language.
    static func relativeAge(_ age: TimeInterval) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(fromTimeInterval: -age)
    }

    static func staleAge(_ item: WidgetItem) -> String {
        String(format: String(localized: "widget.lastReading"), relativeAge(item.age))
    }

    static func accessibilityLabel(_ item: WidgetItem) -> String {
        var parts = [item.name, "\(item.level)%"]
        if item.isStale { parts.append(staleAge(item)) } else if item.isCharging { parts.append(String(localized: "widget.charging")) }
        return parts.joined(separator: ", ")
    }
}
