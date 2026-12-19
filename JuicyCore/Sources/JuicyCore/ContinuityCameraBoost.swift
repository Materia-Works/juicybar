import Foundation

/// A camera some app is using right now, as the system reports it.
public struct ActiveCamera: Sendable, Equatable {
    public var uniqueID: String
    public var name: String
    public init(uniqueID: String, name: String) { self.uniqueID = uniqueID; self.name = name }
}

/// Which Continuity Cameras are in use. Production: AVFoundation (public API); tests: a fake.
public protocol CameraMonitoring: Sendable {
    func camerasInUse() -> [ActiveCamera]
}

/// A Dispositivo that could be the camera: its row id and the name the phone gave itself.
public struct CameraCandidate: Sendable, Equatable {
    public var sourceID: String
    public var name: String
    public init(sourceID: String, name: String) { self.sourceID = sourceID; self.name = name }
}

/// What the boost drives: the battery model (or a fake).
public protocol CameraBoostTarget: Sendable {
    var cameraCandidates: [CameraCandidate] { get }
    func setBoosted(_ ids: Set<String>)
    func refreshDevices(_ ids: Set<String>, onUpdate: @escaping @Sendable () async -> Void) async
}

extension BatteryModel: CameraBoostTarget {}

/// While an iPhone is in use as Continuity Camera it is read every minute (not a full sweep: only
/// that phone). The app calls `tick` every few seconds; the boost decides what, if anything, is due.
///
/// Camera -> device: the camera's uniqueID is first checked for a known UDID; if it carries none, the
/// camera's name is matched against the names of the known iPhones. A name that matches no phone, or
/// more than one (duplicate names), speeds up nothing: a wrong guess would drain the wrong phone.
public final class ContinuityCameraBoost: @unchecked Sendable {
    public static let defaultInterval: TimeInterval = 60

    private let monitor: CameraMonitoring
    private let target: CameraBoostTarget
    private let clock: ModelClock
    private let interval: TimeInterval
    private let slack: TimeInterval
    private let lock = NSLock()
    private var lastRead: [String: Date] = [:]
    private var ticking = false

    /// - Parameter slack: a read is due `interval - slack` after the previous one, so a tick landing
    ///   just before the minute does not push the read a whole tick late.
    public init(monitor: CameraMonitoring, target: CameraBoostTarget, clock: ModelClock = SystemClock(),
                interval: TimeInterval = defaultInterval, slack: TimeInterval = 5) {
        self.monitor = monitor
        self.target = target
        self.clock = clock
        self.interval = interval
        self.slack = slack
    }

    /// Detects, flags the model, and reads every camera phone that is due. Returns when the reads end;
    /// a tick that arrives while another is still reading is skipped.
    public func tick(onUpdate: @escaping @Sendable () async -> Void = {}) async {
        guard lock.withLock({ if ticking { return false }; ticking = true; return true }) else { return }
        defer { lock.withLock { ticking = false } }

        let active = Self.resolve(monitor.camerasInUse(), among: target.cameraCandidates)
        let now = clock.now
        let due: Set<String> = lock.withLock {
            lastRead = lastRead.filter { active.contains($0.key) }   // camera stopped: forget, normal cadence resumes
            let due = active.filter { id in lastRead[id].map { now.timeIntervalSince($0) >= interval - slack } ?? true }
            for id in due { lastRead[id] = now }
            return Set(due)
        }
        target.setBoosted(active)
        await onUpdate()   // the tag appears (or goes) at once, without waiting for the read
        if !due.isEmpty { await target.refreshDevices(due, onUpdate: onUpdate) }
    }

    /// The row ids of the phones the cameras in use belong to; unknown or ambiguous cameras map to none.
    static func resolve(_ cameras: [ActiveCamera], among candidates: [CameraCandidate]) -> Set<String> {
        var out: Set<String> = []
        for camera in cameras {
            let uid = Self.squash(camera.uniqueID)
            let byUDID = candidates.filter { c in
                let udid = Self.squash(c.sourceID.replacingOccurrences(of: "device.", with: ""))
                return udid.count >= 8 && uid.contains(udid)
            }
            if byUDID.count == 1 { out.insert(byUDID[0].sourceID); continue }
            if byUDID.count > 1 { continue }
            let name = Self.fold(camera.name)
            let byName = candidates.filter { Self.nameMatches(camera: name, device: Self.fold($0.name)) }
            if byName.count == 1 { out.insert(byName[0].sourceID) }
        }
        return out
    }

    /// The camera is named after the phone ("<phone name> Camera" and the like): equal, or the phone's
    /// name followed or preceded by a word boundary.
    private static func nameMatches(camera: String, device: String) -> Bool {
        guard !device.isEmpty, !camera.isEmpty else { return false }
        if camera == device { return true }
        guard let range = camera.range(of: device) else { return false }
        let before = range.lowerBound == camera.startIndex || !camera[camera.index(before: range.lowerBound)].isLetterOrNumber
        let after = range.upperBound == camera.endIndex || !camera[range.upperBound].isLetterOrNumber
        return before && after
    }

    private static func squash(_ s: String) -> String { s.lowercased().filter { $0.isHexDigit } }

    private static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension Character {
    var isLetterOrNumber: Bool { isLetter || isNumber }
}
