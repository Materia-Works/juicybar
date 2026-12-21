import WidgetKit
import JuicyCore

struct BatteryEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

/// Reads the snapshot the app wrote to the app-group container. The app asks for a reload whenever the
/// snapshot changes; the entries below only keep the "age" and the grey of stale rows moving meanwhile,
/// without waiting for the app (which may not be running).
struct BatteryTimelineProvider: TimelineProvider {
    private static let step: TimeInterval = 5 * 60
    private static let entryCount = 12   // one hour ahead

    func placeholder(in context: Context) -> BatteryEntry {
        BatteryEntry(date: Date(), snapshot: Self.sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (BatteryEntry) -> Void) {
        completion(BatteryEntry(date: Date(), snapshot: context.isPreview ? Self.sample : Self.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BatteryEntry>) -> Void) {
        let snapshot = Self.load()
        let now = Date()
        let entries = (0..<Self.entryCount).map {
            BatteryEntry(date: now.addingTimeInterval(Double($0) * Self.step), snapshot: snapshot)
        }
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(Double(Self.entryCount) * Self.step))))
    }

    private static func load() -> WidgetSnapshot {
        FileWidgetSnapshotStore.inGroupContainer()?.read() ?? .empty
    }

    /// Gallery preview content.
    static let sample: WidgetSnapshot = {
        let now = Date()
        func row(_ n: String, _ l: Int, _ s: String, _ k: WidgetSnapshot.Kind, charging: Bool = false) -> WidgetSnapshot.Row {
            .init(name: n, level: l, isCharging: charging, takenAt: now, kind: k, symbol: s)
        }
        return WidgetSnapshot(generatedAt: now, staleAfter: 420, rows: [
            row("iPhone", 18, "iphone", .device), row("iPad", 42, "ipad", .device, charging: true),
            row("AirPods", 61, "airpods", .accessory), row("Magic Keyboard", 76, "keyboard", .accessory),
            row("Magic Mouse", 93, "computermouse", .accessory), row("MacBook", 87, "laptopcomputer", .mac)])
    }()
}
