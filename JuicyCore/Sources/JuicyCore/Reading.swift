import Foundation

/// What a battery source belongs to; decides the panel group.
public enum SourceKind: Sendable, Equatable {
    case device     // iPhone / iPad (Dispositivo)
    case accessory  // Bluetooth peripheral (Accessorio)
    case mac        // this Mac
}

/// Per-part levels of AirPods (left, right, case); each part may be unknown.
public struct AirPodsParts: Sendable, Equatable {
    public var left: Int?
    public var right: Int?
    public var caseLevel: Int?

    public init(left: Int? = nil, right: Int? = nil, caseLevel: Int? = nil) {
        self.left = left
        self.right = right
        self.caseLevel = caseLevel
    }
}

/// One battery level of one source, with the moment it was taken (Lettura).
public struct Reading: Sendable, Equatable {
    public var sourceID: String
    public var kind: SourceKind
    public var name: String
    public var level: Int          // 0...100
    public var isCharging: Bool
    public var parts: AirPodsParts?
    public var symbol: String?     // optional SF Symbol for the row
    public var timestamp: Date

    public init(sourceID: String, kind: SourceKind, name: String, level: Int,
                isCharging: Bool, parts: AirPodsParts? = nil, symbol: String? = nil, timestamp: Date) {
        self.sourceID = sourceID
        self.kind = kind
        self.name = name
        self.level = level
        self.isCharging = isCharging
        self.parts = parts
        self.symbol = symbol
        self.timestamp = timestamp
    }
}

/// Anything that can produce Letture. The Mac battery is one; later tickets add more.
public protocol BatterySource: Sendable {
    func readings(at now: Date) async -> [Reading]
    /// Incremental form: calls `emit` with Letture as soon as they are available (possibly several
    /// times, possibly concurrently) and returns when the sweep is over. The default emits the batch
    /// result once, so a source that is fast or all-or-nothing implements only `readings(at:)`.
    func readings(at now: Date, emit: @escaping @Sendable ([Reading]) async -> Void) async
}

public extension BatterySource {
    func readings(at now: Date, emit: @escaping @Sendable ([Reading]) async -> Void) async {
        await emit(await readings(at: now))
    }
}

/// A source that can also read just some of its devices, by `sourceID`, without a full sweep.
public protocol TargetedBatterySource: BatterySource {
    func readings(at now: Date, onlySourceIDs ids: Set<String>,
                  emit: @escaping @Sendable ([Reading]) async -> Void) async
}

/// Injectable time, so tests control "now".
public protocol ModelClock: Sendable {
    var now: Date { get }
}

public struct SystemClock: ModelClock {
    public init() {}
    public var now: Date { Date() }
}
