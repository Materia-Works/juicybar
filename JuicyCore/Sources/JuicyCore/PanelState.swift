import Foundation

public enum ColourBand: Sendable, Equatable {
    case ok, warn, bad

    /// ok >= 40, warn >= 15, bad below.
    public init(level: Int) {
        self = level >= 40 ? .ok : (level >= 15 ? .warn : .bad)
    }
}

public enum PanelGroupKind: Sendable, Equatable, CaseIterable {
    case devices, accessories, thisMac   // fixed display order
}

public struct PanelRow: Sendable, Equatable, Identifiable {
    public var id: String
    public var displayName: String
    public var level: Int
    public var band: ColourBand
    public var isCharging: Bool
    public var symbol: String?
    /// Left / right / case levels for AirPods rows; nil for every other row.
    public var parts: AirPodsParts?
    /// Seconds since this Lettura was taken.
    public var age: TimeInterval = 0
    /// Older than its expected cadence plus grace: shown greyed as the Ultima lettura, with its age.
    public var isStale: Bool = false
    /// In use as the Mac's Continuity Camera: read every minute and shown with the "cam" tag.
    public var isCameraInUse: Bool = false
    /// When this Lettura was taken (what `age` is measured from).
    public var takenAt: Date? = nil
}

public struct PanelGroup: Sendable, Equatable, Identifiable {
    public var kind: PanelGroupKind
    public var rows: [PanelRow]
    public var id: PanelGroupKind { kind }
}

/// Immutable snapshot the UI renders. Groups with no rows are omitted.
public struct PanelState: Sendable, Equatable {
    public var groups: [PanelGroup]
    public var lastUpdated: Date?

    public static let empty = PanelState(groups: [], lastUpdated: nil)
}

public enum MenuBarState: Sendable, Equatable {
    case neutral
    /// Something is below the Soglia: red icon showing the lowest percentage.
    case low(percent: Int)
}
