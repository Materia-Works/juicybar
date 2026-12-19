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

    private let store: ReadingStore
    private let preferences: DevicePreferences
    private let diagnostics: DeviceDiagnostics
    private var history: [String: Reading] = [:]   // newest stored Lettura of every device and accessory, for Settings
    private let staleAfter: TimeInterval

    /// - Parameters:
    ///   - cadence: how often a fresh Lettura is expected; a row older than `cadence + grace` is stale.
    ///   - store: where every Lettura is kept; the last known Dispositivi are restored from it at start.
    public init(sources: [BatterySource], clock: ModelClock = SystemClock(),
                store: ReadingStore = NoReadingStore(), cadence: TimeInterval = 300, grace: TimeInterval = 120,
                preferences: DevicePreferences = DevicePreferences(), diagnostics: DeviceDiagnostics = DeviceDiagnostics()) {
        self.sources = sources
        self.clock = clock
        self.store = store
        self.preferences = preferences
        self.diagnostics = diagnostics
        self.staleAfter = cadence + grace
        // Ultima lettura of every known Dispositivo, shown before the first sweep answers. Only devices:
        // accessories and the Mac report themselves each sweep, and a stored accessory could never be evicted.
        let stored = store.load()
        for r in stored where r.kind != .mac { remember(r) }
        for r in stored where r.kind == .device {
            if let old = latest[r.sourceID], old.timestamp >= r.timestamp { continue }
            latest[r.sourceID] = r
        }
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
                // A late answer never replaces a newer one.
                if let old = latest[reading.sourceID], old.timestamp > reading.timestamp { continue }
                latest[reading.sourceID] = reading
                if reading.kind != .mac { remember(reading) }
                origin[reading.sourceID] = index
            }
            lastUpdated = now
        }
        store.append(fresh)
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
        let now = clock.now
        let groups: [PanelGroup] = PanelGroupKind.allCases.compactMap { kind in
            let rows = latest.values
                .filter { Self.group(for: $0.kind) == kind && !preferences.isHidden($0.sourceID) }
                .map { ($0, preferences.customName(for: $0.sourceID) ?? $0.name) }
                .sorted { ($0.1, $0.0.sourceID) < ($1.1, $1.0.sourceID) }
                .map { r, name -> PanelRow in
                    let age = max(0, now.timeIntervalSince(r.timestamp))
                    return PanelRow(id: r.sourceID, displayName: name, level: r.level,
                                    band: ColourBand(level: r.level), isCharging: r.isCharging, symbol: r.symbol,
                                    parts: r.parts, age: age, isStale: age > staleAfter)
                }
            return rows.isEmpty ? nil : PanelGroup(kind: kind, rows: rows)
        }
        return PanelState(groups: groups, lastUpdated: lastUpdated)
    }

    /// Every Dispositivo and Accessorio this Mac has a stored Lettura of (hidden ones too), for Settings
    /// and diagnostics. Sorted by displayed name.
    public var knownDevices: [KnownDevice] {
        lock.lock(); defer { lock.unlock() }
        let now = clock.now
        var newest = history
        for r in latest.values where r.kind != .mac { newest[r.sourceID] = r }
        return newest.values.map { r in
            let live = latest[r.sourceID] != nil && now.timeIntervalSince(r.timestamp) <= staleAfter
            let failure = diagnostics.lastFailure(for: r.sourceID).flatMap { $0.at > r.timestamp ? $0 : nil }
            return KnownDevice(id: r.sourceID, kind: r.kind, originalName: r.name,
                               customName: preferences.customName(for: r.sourceID),
                               isHidden: preferences.isHidden(r.sourceID), symbol: r.symbol,
                               lastContact: r.timestamp, isReachable: live, lastFailure: failure)
        }.sorted { ($0.displayName, $0.id) < ($1.displayName, $1.id) }
    }

    private func remember(_ r: Reading) {
        if let old = history[r.sourceID], old.timestamp >= r.timestamp { return }
        history[r.sourceID] = r
    }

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
