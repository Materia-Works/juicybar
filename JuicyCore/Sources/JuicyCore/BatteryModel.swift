import Foundation

/// Owns all battery domain rules: turns Letture from sources into panel state.
/// UI-free; sources and clock are injected.
public final class BatteryModel: @unchecked Sendable {
    private let sources: [BatterySource]
    private let clock: ModelClock
    private let lock = NSLock()
    private var latest: [String: Reading] = [:]
    private var origin: [String: Int] = [:]   // sourceID -> index of the source that reported it
    private var lastUpdated: Date?

    public init(sources: [BatterySource], clock: ModelClock = SystemClock()) {
        self.sources = sources
        self.clock = clock
    }

    /// Requests a new Lettura from every source, concurrently, and folds each source's result in as soon
    /// as that source finishes, so a slow source (the Wi-Fi sweep) never delays another's rows.
    ///
    /// Invariant: after a source finishes, its rows are in `panelState` before `onUpdate` runs; the last
    /// `onUpdate` of a refresh therefore sees every source. `onUpdate` takes no state on purpose: it
    /// reads `panelState` when it runs, so concurrent or reordered callbacks can never publish an older
    /// state over a newer one.
    public func refresh(onUpdate: @escaping @Sendable () async -> Void = {}) async {
        let now = clock.now
        await withTaskGroup(of: Void.self) { group in
            for (index, source) in sources.enumerated() {
                group.addTask { [self] in
                    let fresh = await source.readings(at: now)
                    merge(fresh, fromSource: index, at: now)
                    await onUpdate()
                }
            }
        }
    }

    private func merge(_ fresh: [Reading], fromSource index: Int, at now: Date) {
        lock.withLock {
            // Accessories this source reported before and no longer reports (turned off, disconnected)
            // leave the panel.
            let freshIDs = Set(fresh.map(\.sourceID))
            latest = latest.filter { id, reading in
                reading.kind != .accessory || origin[id] != index || freshIDs.contains(id)
            }
            for reading in fresh {
                latest[reading.sourceID] = reading
                origin[reading.sourceID] = index
            }
            origin = origin.filter { latest[$0.key] != nil }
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
