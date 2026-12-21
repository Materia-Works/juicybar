import Foundation

/// Where the widget snapshot lives. A JSON file in the app-group container in production.
public protocol WidgetSnapshotStore: Sendable {
    /// nil when missing, unreadable or written by an incompatible version.
    func read() -> WidgetSnapshot?
    func write(_ snapshot: WidgetSnapshot) throws
}

public struct FileWidgetSnapshotStore: WidgetSnapshotStore {
    public let url: URL

    public init(fileURL: URL) { url = fileURL }

    /// `widget-snapshot.json` inside the app-group container; nil if the container is not available.
    public static func inGroupContainer(bundle: Bundle = .main) -> FileWidgetSnapshotStore? {
        AppGroup.containerURL(bundle: bundle).map {
            FileWidgetSnapshotStore(fileURL: $0.appendingPathComponent("widget-snapshot.json"))
        }
    }

    public func read() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .secondsSince1970
        guard let snapshot = try? decoder.decode(WidgetSnapshot.self, from: data),
              snapshot.version == WidgetSnapshot.currentVersion else { return nil }
        return snapshot
    }

    /// Atomic, so the widget never reads a half-written file.
    public func write(_ snapshot: WidgetSnapshot) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(snapshot).write(to: url, options: .atomic)
    }
}

/// Resolves the app-group identifier. It is team-prefixed on macOS, so it is not hardcoded: both targets'
/// Info.plist carry `JuicyAppGroup = $(TeamIdentifierPrefix)com.vahn84.juicybar`, filled in at build time.
public enum AppGroup {
    public static let infoKey = "JuicyAppGroup"
    public static let unsignedFallback = "com.vahn84.juicybar"

    public static func identifier(bundle: Bundle = .main) -> String {
        identifier(infoValue: bundle.object(forInfoDictionaryKey: infoKey) as? String)
    }

    /// An unexpanded "$(...)" or an empty value means the build has no team: fall back.
    public static func identifier(infoValue value: String?) -> String {
        guard let value, !value.isEmpty, !value.contains("$(") else { return unsignedFallback }
        return value
    }

    public static func containerURL(bundle: Bundle = .main) -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier(bundle: bundle))
    }
}

/// Keeps the snapshot in the shared store in step with the panel and tells the widgets to redraw, but only
/// when what they show has changed: the app publishes after every source emission, far more often than
/// the data changes, and widget reloads are a budgeted resource.
public final class WidgetSnapshotPublisher: @unchecked Sendable {
    private let store: WidgetSnapshotStore
    private let staleAfter: TimeInterval
    private let reload: @Sendable () -> Void
    private let lock = NSLock()
    private var last: WidgetSnapshot?

    public init(store: WidgetSnapshotStore, staleAfter: TimeInterval, reload: @escaping @Sendable () -> Void) {
        self.store = store; self.staleAfter = staleAfter; self.reload = reload
    }

    /// Writes the snapshot of `state` and triggers `reload` if it differs from the last one written.
    /// A failed write is not remembered, so the next publish tries again, and does not trigger a reload.
    @discardableResult
    public func publish(_ state: PanelState, now: Date = Date()) -> Bool {
        publish(WidgetSnapshot(state: state, staleAfter: staleAfter, now: now))
    }

    /// The Prova is over: the widgets show that and no battery levels.
    @discardableResult
    public func publishTrialEnded(now: Date = Date()) -> Bool {
        publish(WidgetSnapshot(generatedAt: now, staleAfter: staleAfter, rows: [], trialEnded: true))
    }

    private func publish(_ snapshot: WidgetSnapshot) -> Bool {
        let changed: Bool = lock.withLock {
            if let last, last.sameContent(as: snapshot) { return false }
            guard (try? store.write(snapshot)) != nil else { return false }
            last = snapshot
            return true
        }
        if changed { reload() }
        return changed
    }
}
