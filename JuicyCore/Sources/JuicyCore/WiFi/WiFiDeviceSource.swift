import Foundation
import os

/// Opens a lockdown channel to a numeric host. Real: a TCP socket. Tests: scripted channels.
public protocol LockdownConnecting: Sendable {
    func connect(host: String, connectTimeout: TimeInterval, total: TimeInterval) async throws -> LockdownChannel
}

public struct SocketLockdownConnector: LockdownConnecting {
    public init() {}
    public func connect(host: String, connectTimeout: TimeInterval, total: TimeInterval) async throws -> LockdownChannel {
        try await SocketLockdownChannel.connect(host: host, connectTimeout: connectTimeout, total: total)
    }
}

public struct WiFiTimings: Sendable {
    public var browse: TimeInterval = 4          // how long to listen for Bonjour announcements
    public var read: TimeInterval = 10           // whole reading of an announced device
    public var directConnect: TimeInterval = 2   // connect to a remembered address
    public var directRead: TimeInterval = 5      // whole reading over a remembered address
    public init() {}
}

/// Dispositivi (iPhone/iPad) read over Wi-Fi (ADR 0001): Bonjour browse, then one lockdown session per
/// device, all concurrently and each bounded by its own timeout, so a device that does not answer
/// never blocks or slows the others.
///
/// Which device an advert is comes from its authTag, matched against the pair records of the UDIDs we
/// know, never from the advertised (possibly private, rotating) Wi-Fi MAC. Adverts that match none of
/// our records are not even contacted. Pair records are fetched at the start of a sweep, held in local
/// variables, and gone when the sweep returns.
public final class WiFiDeviceSource: BatterySource, TargetedBatterySource, @unchecked Sendable {
    private let browser: MobdevBrowsing
    private let connector: LockdownConnecting
    private let records: PairRecordProviding
    private let known: KnownDeviceListing
    private let timings: WiFiTimings
    private let diagnostics: DeviceDiagnostics?
    private let lock = NSLock()
    /// UDID -> last host that answered (memory only). Measured 2026-12-18: a sleeping phone sometimes
    /// still answers there although it stopped announcing (work iPhone: 4 direct hits in 19 misses).
    private var lastAddress: [String: String] = [:]

    public init(browser: MobdevBrowsing, connector: LockdownConnecting, records: PairRecordProviding,
                known: KnownDeviceListing, timings: WiFiTimings = WiFiTimings(),
                diagnostics: DeviceDiagnostics? = nil) {
        self.diagnostics = diagnostics
        self.browser = browser
        self.connector = connector
        self.records = records
        self.known = known
        self.timings = timings
    }

    /// The production wiring.
    public static func makeDefault(diagnostics: DeviceDiagnostics? = nil) -> WiFiDeviceSource {
        WiFiDeviceSource(browser: BonjourMobdevBrowser(), connector: SocketLockdownConnector(),
                         records: UsbmuxdPairRecords(), known: KnownDevices.makeDefault(), diagnostics: diagnostics)
    }

    public func readings(at now: Date) async -> [Reading] {
        let collected = Collected()
        await readings(at: now) { collected.add($0) }
        return collected.all
    }

    /// Emits each device as soon as its own reading completes, announced and direct alike, so a device
    /// that answers is never held back by one that is still timing out.
    public func readings(at now: Date, emit: @escaping @Sendable ([Reading]) async -> Void) async {
        await sweep(at: now, only: nil, emit: emit)
    }

    /// A read of just these devices (`device.<UDID>` ids), e.g. an iPhone used as Continuity Camera.
    public func readings(at now: Date, onlySourceIDs ids: Set<String>,
                         emit: @escaping @Sendable ([Reading]) async -> Void) async {
        let prefix = "device."
        await sweep(at: now, only: Set(ids.filter { $0.hasPrefix(prefix) }.map { String($0.dropFirst(prefix.count)) }), emit: emit)
    }

    private func sweep(at now: Date, only: Set<String>?,
                       emit: @escaping @Sendable ([Reading]) async -> Void) async {
        let credentials = await loadCredentials(only: only)
        guard !credentials.isEmpty else {
            JuicyLog.wifi.info("sweep skipped: no usable pair record")
            return
        }

        // Announced devices: the advert's authTag says which of our records it accepts.
        let announcements = await browser.browse(for: timings.browse)
        var jobs: [(udid: String, record: PairRecord, announcement: MobdevAnnouncement)] = []
        for a in announcements {
            for (udid, record) in credentials where MobdevAuthTag.matches(a, hostID: record.hostID) {
                jobs.append((udid, record, a))
            }
        }
        // Known devices whose authTag was not seen in the browse: one direct attempt at the last
        // address. A device that announced and then failed already had its attempt(s); no second try.
        let announcedUDIDs = Set(jobs.map(\.udid))
        JuicyLog.wifi.info("sweep: \(credentials.count) pair records, \(announcements.count) adverts seen, \(jobs.count) matched")
        for udid in credentials.keys where !announcedUDIDs.contains(udid) && !lock.withLock({ lastAddress[udid] != nil }) {
            diagnostics?.recordFailure(.notFound, for: "device.\(udid)", at: now)   // not on the network, nothing to try
            JuicyLog.wifi.info("device \(JuicyLog.tag(udid), privacy: .private): failed (notFound)")
        }
        let silent = lock.withLock { lastAddress.filter { !announcedUDIDs.contains($0.key) && credentials[$0.key] != nil } }

        // All reads run concurrently and each emits on completion.
        await withTaskGroup(of: Void.self) { group in
            for job in jobs {
                group.addTask { [self] in
                    let battery = await read(udid: job.udid, job.announcement.addresses, record: job.record, timings.read, connect: 3, at: now)
                    await emitReading(battery, udid: job.udid, at: now, emit)
                }
            }
            for (udid, host) in silent {
                group.addTask { [self] in
                    let battery = await read(udid: udid, [host], record: credentials[udid]!, timings.directRead, connect: timings.directConnect, at: now)
                    await emitReading(battery, udid: udid, at: now, emit)
                }
            }
        }
    }

    private func emitReading(_ battery: DeviceBattery?, udid: String, at now: Date,
                             _ emit: @escaping @Sendable ([Reading]) async -> Void) async {
        guard let b = battery else { return }
        await emit([Reading(sourceID: "device.\(udid)", kind: .device, name: b.name, level: b.level,
                            isCharging: b.isCharging, symbol: Self.symbol(for: b.deviceClass), timestamp: now)])
    }

    private func loadCredentials(only: Set<String>?) async -> [String: PairRecord] {
        var out: [String: PairRecord] = [:]
        for udid in await known.knownUDIDs() where only?.contains(udid) ?? true {
            if let record = try? await records.pairRecord(forUDID: udid) { out[udid] = record }
        }
        return out
    }

    static func symbol(for deviceClass: String?) -> String {
        deviceClass == "iPad" ? "ipad" : "iphone"
    }

    /// Tries `hosts` in order with one bounded reading each; remembers the host that answered.
    private func read(udid: String, _ hosts: [String], record: PairRecord, _ total: TimeInterval,
                      connect: TimeInterval, at now: Date) async -> DeviceBattery? {
        var lastError: Error?
        for host in hosts {
            do {
                let battery = try await withDeadline(total, { [self] in
                    let channel = try await connector.connect(host: host, connectTimeout: connect, total: total)
                    defer { channel.close() }
                    return try await LockdownReader.readBattery(over: channel, record: record)
                })
                lock.withLock { lastAddress[udid] = host }
                JuicyLog.wifi.info("device \(JuicyLog.tag(udid), privacy: .private): read ok")
                return battery
            } catch { lastError = error }
        }
        let reason = lastError.map(DeviceFailureReason.init) ?? .unreachable
        diagnostics?.recordFailure(reason, for: "device.\(udid)", at: now)
        JuicyLog.wifi.info("device \(JuicyLog.tag(udid), privacy: .private): failed (\(reason.logName, privacy: .public)) after \(hosts.count) host(s)")
        return nil
    }
}

/// Readings gathered by the batch entry point; a device read twice (two adverts) keeps the last one.
private final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var byID: [String: Reading] = [:]
    func add(_ readings: [Reading]) { lock.withLock { for r in readings { byID[r.sourceID] = r } } }
    var all: [Reading] { lock.withLock { Array(byID.values) } }
}

// MARK: - Concurrency helpers

/// Runs `operation`, giving up with `.timeout` after `seconds`. The operation must honour cancellation.
func withDeadline<T: Sendable>(_ seconds: TimeInterval,
                               _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            throw LockdownError.timeout
        }
        defer { group.cancelAll() }
        return try await group.next()!
    }
}
