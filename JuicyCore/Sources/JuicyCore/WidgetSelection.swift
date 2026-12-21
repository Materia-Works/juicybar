import Foundation

/// The widget sizes and how many devices each one shows.
public enum WidgetLayout: Sendable, Equatable {
    case small    // rings
    case medium   // rows
    case large    // rows under section titles

    public var capacity: Int {
        switch self { case .small: return 4; case .medium: return 5; case .large: return 9 }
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

/// The rows of one panel section, as the large widget draws them.
public struct WidgetSection: Sendable, Equatable, Identifiable {
    public var kind: WidgetSnapshot.Kind
    public var items: [WidgetItem]
    public var id: WidgetSnapshot.Kind { kind }
}

public extension WidgetSnapshot {
    /// The devices a widget shows at `now`: the panel's rows in the panel's order (devices, accessories, this
    /// Mac), as many as fit. Stale devices are kept in their place and flagged, like in the panel.
    func items(for layout: WidgetLayout, at now: Date) -> [WidgetItem] {
        rows.prefix(layout.capacity).enumerated().map { index, r in
            let age = max(0, now.timeIntervalSince(r.takenAt))
            return WidgetItem(id: index, name: r.name, level: r.level, band: ColourBand(level: r.level),
                              isCharging: r.isCharging, symbol: r.symbol, kind: r.kind,
                              age: age, isStale: age > staleAfter)
        }
    }

    /// The same devices split into the panel's sections; sections with nothing to show are absent.
    func sections(for layout: WidgetLayout, at now: Date) -> [WidgetSection] {
        items(for: layout, at: now).reduce(into: []) { sections, item in
            if sections.last?.kind == item.kind {
                sections[sections.count - 1].items.append(item)
            } else {
                sections.append(WidgetSection(kind: item.kind, items: [item]))
            }
        }
    }
}
