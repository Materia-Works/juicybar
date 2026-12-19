import Foundation

/// The two widget sizes and how many devices each one shows.
public enum WidgetLayout: Sendable, Equatable {
    case small    // rings
    case medium   // rows

    public var capacity: Int {
        switch self { case .small: return 4; case .medium: return 5 }
    }
}

/// One device as a widget draws it.
public struct WidgetItem: Sendable, Equatable, Identifiable {
    public var id: Int   // position in the selection; ids are deliberately not part of the snapshot
    public var name: String
    public var level: Int
    public var band: ColourBand
    public var isCharging: Bool
    public var symbol: String
    public var kind: WidgetSnapshot.Kind
    /// Seconds since the Lettura, at the moment the widget draws.
    public var age: TimeInterval
    /// Greyed, with its age: the Ultima lettura of something no longer reachable.
    public var isStale: Bool
}

public extension WidgetSnapshot {
    /// The lowest devices for a widget, lowest level first (ties by name), at `now`. Stale devices are
    /// kept and flagged, not dropped: an unreachable iPhone last seen at 12% still matters.
    func items(for layout: WidgetLayout, at now: Date) -> [WidgetItem] {
        let ordered = rows.sorted { ($0.level, $0.name) < ($1.level, $1.name) }
        return ordered.prefix(layout.capacity).enumerated().map { index, r in
            let age = max(0, now.timeIntervalSince(r.takenAt))
            return WidgetItem(id: index, name: r.name, level: r.level, band: ColourBand(level: r.level),
                              isCharging: r.isCharging, symbol: r.symbol, kind: r.kind,
                              age: age, isStale: age > staleAfter)
        }
    }
}
