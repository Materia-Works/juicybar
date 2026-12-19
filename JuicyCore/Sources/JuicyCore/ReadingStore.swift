import Foundation

/// Local, Mac-only record of every Lettura: feeds "Ultima lettura" after a restart and a future history
/// chart. Holds only what a Lettura is (id, name, level, charging, timestamp, kind), never pair records.
public protocol ReadingStore: Sendable {
    /// Every stored Lettura, oldest first. A missing or unreadable store is empty, never an error.
    func load() -> [Reading]
    func append(_ readings: [Reading])
}

/// JSON Lines file, one Lettura per line, readable only by the owner. Lines that do not parse are skipped.
/// History older than `retention` is dropped when the store is loaded.
public final class FileReadingStore: ReadingStore, @unchecked Sendable {
    private struct Record: Codable {
        var id: String, kind: String, name: String, level: Int, charging: Bool, at: Date
        /// SF Symbol of the device family; optional so lines written before it existed still load.
        var symbol: String?
    }

    private let url: URL
    private let retention: TimeInterval
    private let clock: ModelClock
    private let lock = NSLock()

    public init(fileURL: URL, retention: TimeInterval = 90 * 86_400, clock: ModelClock = SystemClock()) {
        self.url = fileURL
        self.retention = retention
        self.clock = clock
    }

    /// `~/Library/Application Support/JuicyBar/readings.jsonl`.
    public static func defaultURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("JuicyBar/readings.jsonl")
    }

    private static func encoder() -> JSONEncoder {
        let e = JSONEncoder(); e.dateEncodingStrategy = .secondsSince1970; e.outputFormatting = [.sortedKeys]; return e
    }

    public func load() -> [Reading] {
        lock.withLock {
            guard let data = try? Data(contentsOf: url) else { return [] }
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .secondsSince1970
            let cutoff = clock.now.addingTimeInterval(-retention)
            var kept: [Record] = []
            var dropped = false
            for line in data.split(separator: UInt8(ascii: "\n")) {
                guard let r = try? decoder.decode(Record.self, from: Data(line)) else { dropped = true; continue }
                if r.at >= cutoff { kept.append(r) } else { dropped = true }
            }
            if dropped { rewrite(kept) }
            return kept.compactMap(Self.reading)
        }
    }

    public func append(_ readings: [Reading]) {
        guard !readings.isEmpty else { return }
        lock.withLock {
            let enc = Self.encoder()
            var out = Data()
            for r in readings {
                guard let line = try? enc.encode(Self.record(r)) else { continue }
                out.append(line); out.append(UInt8(ascii: "\n"))
            }
            write(out, appending: true)
        }
    }

    private func rewrite(_ records: [Record]) {
        let enc = Self.encoder()
        var out = Data()
        for r in records { if let l = try? enc.encode(r) { out.append(l); out.append(UInt8(ascii: "\n")) } }
        write(out, appending: false)
    }

    private func write(_ data: Data, appending: Bool) {
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                attributes: [.posixPermissions: 0o700])
        if !fm.fileExists(atPath: url.path) || !appending {
            fm.createFile(atPath: url.path, contents: appending ? nil : data, attributes: [.posixPermissions: 0o600])
            if !appending { return }
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }

    private static func record(_ r: Reading) -> Record {
        Record(id: r.sourceID, kind: kindName(r.kind), name: r.name, level: r.level, charging: r.isCharging, at: r.timestamp,
               symbol: r.symbol)
    }

    private static func reading(_ r: Record) -> Reading? {
        guard let kind = ["device": SourceKind.device, "accessory": .accessory, "mac": .mac][r.kind] else { return nil }
        return Reading(sourceID: r.id, kind: kind, name: r.name, level: r.level, isCharging: r.charging,
                       symbol: r.symbol, timestamp: r.at)
    }

    private static func kindName(_ k: SourceKind) -> String {
        switch k { case .device: return "device"; case .accessory: return "accessory"; case .mac: return "mac" }
    }
}

/// Keeps nothing; the default for a model that should not persist.
public struct NoReadingStore: ReadingStore {
    public init() {}
    public func load() -> [Reading] { [] }
    public func append(_ readings: [Reading]) {}
}
