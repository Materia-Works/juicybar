import Foundation

/// What the widgets show, written by the app to the shared app-group container and read by the widget
/// extension. A copy of what the panel shows (visible rows, custom names applied) and nothing else:
/// no ids, no pair records, no history. Staleness is not baked in: the widget works it out from `takenAt`
/// and `staleAfter` at the moment it draws, so a row keeps ageing even if the app is not running.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 2

    public enum Kind: String, Codable, Sendable { case device, accessory, mac }

    public struct Row: Codable, Equatable, Sendable {
        public var name: String
        public var level: Int
        public var isCharging: Bool
        /// When this Lettura was taken.
        public var takenAt: Date
        public var kind: Kind
        /// SF Symbol name for the row's icon.
        public var symbol: String

        public init(name: String, level: Int, isCharging: Bool, takenAt: Date, kind: Kind, symbol: String) {
            self.name = name; self.level = level; self.isCharging = isCharging
            self.takenAt = takenAt; self.kind = kind; self.symbol = symbol
        }
    }

    public var version: Int
    public var generatedAt: Date
    /// A row older than this is the Ultima lettura: greyed, with its age.
    public var staleAfter: TimeInterval
    /// Visible rows in panel order (devices, accessories, this Mac).
    public var rows: [Row]
    /// The Prova is over and there is no Licenza: the widgets say so, and `rows` is empty.
    public var trialEnded: Bool

    public init(generatedAt: Date, staleAfter: TimeInterval, rows: [Row], trialEnded: Bool = false,
                version: Int = WidgetSnapshot.currentVersion) {
        self.version = version; self.generatedAt = generatedAt; self.staleAfter = staleAfter; self.rows = rows
        self.trialEnded = trialEnded
    }

    public static let empty = WidgetSnapshot(generatedAt: .distantPast, staleAfter: 0, rows: [])

    /// The snapshot of what the panel shows right now. Hidden rows are already absent from `state`.
    public init(state: PanelState, staleAfter: TimeInterval, now: Date) {
        let rows = state.groups.flatMap { group in
            group.rows.map { r in
                Row(name: r.displayName, level: r.level, isCharging: r.isCharging,
                    takenAt: r.takenAt ?? now.addingTimeInterval(-r.age), kind: Kind(group.kind),
                    symbol: r.parts != nil ? "airpods" : (r.symbol ?? "laptopcomputer"))
            }
        }
        self.init(generatedAt: now, staleAfter: staleAfter, rows: rows)
    }

    /// Whether two snapshots show the same thing (ignores when they were generated).
    func sameContent(as other: WidgetSnapshot) -> Bool {
        rows == other.rows && trialEnded == other.trialEnded && staleAfter == other.staleAfter && version == other.version
    }
}

extension WidgetSnapshot.Kind {
    init(_ group: PanelGroupKind) {
        switch group {
        case .devices: self = .device
        case .accessories: self = .accessory
        case .thisMac: self = .mac
        }
    }
}
