import Foundation

/// Owns all battery domain rules: turns Letture from sources into panel state.
/// UI-free; sources and clock are injected.
public final class BatteryModel: @unchecked Sendable {
    private let sources: [BatterySource]
    private let clock: ModelClock
    private let lock = NSLock()
    private var latest: [String: Reading] = [:]
    private var lastUpdated: Date?

    public init(sources: [BatterySource], clock: ModelClock = SystemClock()) {
        self.sources = sources
        self.clock = clock
    }

    /// Requests a new Lettura from every source and folds the results in.
    public func refresh() async {
        let now = clock.now
        var fresh: [Reading] = []
        for source in sources {
            fresh += await source.readings(at: now)
        }
        lock.withLock {
            // Accessories that stopped reporting (turned off, disconnected) leave the panel.
            let freshIDs = Set(fresh.map(\.sourceID))
            latest = latest.filter { $0.value.kind != .accessory || freshIDs.contains($0.key) }
            for reading in fresh { latest[reading.sourceID] = reading }
            lastUpdated = now
        }
    }

    public var panelState: PanelState {
        lock.lock(); defer { lock.unlock() }
        let groups: [PanelGroup] = PanelGroupKind.allCases.compactMap { kind in
            let rows = latest.values
                .filter { Self.group(for: $0.kind) == kind }
                .sorted { ($0.name, $0.sourceID) < ($1.name, $1.sourceID) }
                .map { PanelRow(id: $0.sourceID, displayName: $0.name, level: $0.level,
                                band: ColourBand(level: $0.level), isCharging: $0.isCharging, symbol: $0.symbol, parts: $0.parts) }
            return rows.isEmpty ? nil : PanelGroup(kind: kind, rows: rows)
        }
        return PanelState(groups: groups, lastUpdated: lastUpdated)
    }

    /// Neutral for now; alerts arrive in a later ticket.
    public var menuBarState: MenuBarState { .neutral }

    private static func group(for kind: SourceKind) -> PanelGroupKind {
        switch kind {
        case .device: return .devices
        case .accessory: return .accessories
        case .mac: return .thisMac
        }
    }
}
