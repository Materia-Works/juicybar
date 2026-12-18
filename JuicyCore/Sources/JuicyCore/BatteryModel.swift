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

    /// Requests a new Lettura from every source, concurrently, and folds in each emission as soon as the
    /// source makes it, so a slow source (or a slow device inside the Wi-Fi sweep) never delays rows
    /// that are already known.
    ///
    /// Invariants:
    /// - An emission's rows are in `panelState` before the `onUpdate` that announces it; the last
    ///   `onUpdate` of a refresh therefore sees everything. `onUpdate` takes no state on purpose: it
    ///   reads `panelState` when it runs, so concurrent or reordered callbacks can never publish an
    ///   older state over a newer one.
    /// - Nothing is removed while a source is still emitting: an accessory leaves the panel only when
    ///   its own source's sweep has finished without reporting it again. A row that has merely not been
    ///   re-emitted yet in this sweep is never evicted, and one source never evicts another's rows.
    public func refresh(onUpdate: @escaping @Sendable () async -> Void = {}) async {
        let now = clock.now
        await withTaskGroup(of: Void.self) { group in
            for (index, source) in sources.enumerated() {
                group.addTask { [self] in
                    let seen = SeenIDs()
                    await source.readings(at: now) { [self] fresh in
                        seen.insert(fresh.map(\.sourceID))
                        merge(fresh, fromSource: index, at: now)
                        await onUpdate()
                    }
                    if finishSweep(ofSource: index, seen: seen.all) { await onUpdate() }
                }
            }
        }
    }

    private func merge(_ fresh: [Reading], fromSource index: Int, at now: Date) {
        lock.withLock {
            for reading in fresh {
                latest[reading.sourceID] = reading
                origin[reading.sourceID] = index
            }
            lastUpdated = now
        }
    }

    /// Accessories this source reported before and did not report in the sweep that just ended (turned
    /// off, disconnected) leave the panel. Returns whether anything was removed.
    private func finishSweep(ofSource index: Int, seen: Set<String>) -> Bool {
        lock.withLock {
            let before = latest.count
            latest = latest.filter { id, reading in
                reading.kind != .accessory || origin[id] != index || seen.contains(id)
            }
            origin = origin.filter { latest[$0.key] != nil }
            return latest.count != before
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

/// The sourceIDs one source emitted during one sweep (emissions may arrive concurrently).
private final class SeenIDs: @unchecked Sendable {
    private let lock = NSLock()
    private var ids: Set<String> = []
    func insert(_ more: [String]) { lock.withLock { ids.formUnion(more) } }
    var all: Set<String> { lock.withLock { ids } }
}
