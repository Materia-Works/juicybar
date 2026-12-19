import XCTest
@testable import JuicyCore

final class ReadingStoreTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private struct Clock: ModelClock { var now: Date }
    private var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("juicy-\(UUID().uuidString)")
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func reading(_ id: String, _ level: Int, at: Date, kind: SourceKind = .device) -> Reading {
        Reading(sourceID: id, kind: kind, name: "N \(id)", level: level, isCharging: true, timestamp: at)
    }

    func testReadingsSurviveANewStoreInstanceInOrder() {
        let url = dir.appendingPathComponent("r.jsonl")
        let a = FileReadingStore(fileURL: url, clock: Clock(now: t0))
        a.append([reading("x", 40, at: t0), reading("y", 50, at: t0, kind: .mac)])
        a.append([reading("x", 41, at: t0.addingTimeInterval(60))])
        let loaded = FileReadingStore(fileURL: url, clock: Clock(now: t0)).load()
        XCTAssertEqual(loaded.map(\.level), [40, 50, 41])
        XCTAssertEqual(loaded[1].kind, .mac)
        XCTAssertEqual(loaded[0], reading("x", 40, at: t0))
    }

    func testMissingFileLoadsEmptyAndCorruptLinesAreSkipped() throws {
        let url = dir.appendingPathComponent("r.jsonl")
        XCTAssertEqual(FileReadingStore(fileURL: url).load(), [])
        let s = FileReadingStore(fileURL: url, clock: Clock(now: t0))
        s.append([reading("x", 40, at: t0)])
        let h = try FileHandle(forWritingTo: url); try h.seekToEnd(); try h.write(contentsOf: Data("garbage\n".utf8)); try h.close()
        XCTAssertEqual(s.load().map(\.level), [40])
    }

    func testHistoryOlderThanRetentionIsDroppedAndFileIsOwnerOnly() throws {
        let url = dir.appendingPathComponent("r.jsonl")
        let s = FileReadingStore(fileURL: url, retention: 1000, clock: Clock(now: t0))
        s.append([reading("old", 1, at: t0.addingTimeInterval(-2000)), reading("new", 2, at: t0.addingTimeInterval(-10))])
        XCTAssertEqual(s.load().map(\.level), [2])
        XCTAssertEqual(FileReadingStore(fileURL: url, retention: 1000, clock: Clock(now: t0)).load().map(\.level), [2])
        let perms = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        XCTAssertEqual(perms, 0o600)
    }

    func testStoredFileHoldsOnlyTheReadingFields() throws {
        let url = dir.appendingPathComponent("r.jsonl")
        FileReadingStore(fileURL: url).append([reading("x", 40, at: t0)])
        let obj = try JSONSerialization.jsonObject(with: Data(contentsOf: url).split(separator: 10)[0]) as? [String: Any]
        XCTAssertEqual(Set(obj?.keys.map { $0 } ?? []), ["id", "kind", "name", "level", "charging", "at"])
    }

    func testTheDeviceSymbolSurvivesARestartAndOldLinesWithoutItStillLoad() throws {
        let url = dir.appendingPathComponent("r.jsonl")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(#"{"at":1800000000,"charging":false,"id":"old","kind":"device","level":10,"name":"Old"}"#.utf8 + [10])
            .write(to: url)
        let phone = Reading(sourceID: "x", kind: .device, name: "Phone", level: 40, isCharging: false,
                            symbol: "iphone", timestamp: t0)
        FileReadingStore(fileURL: url, clock: Clock(now: t0)).append([phone])
        let loaded = FileReadingStore(fileURL: url, clock: Clock(now: t0)).load()
        XCTAssertEqual(loaded.map(\.sourceID), ["old", "x"])
        XCTAssertNil(loaded[0].symbol)
        XCTAssertEqual(loaded[1].symbol, "iphone", "a stale row after a restart keeps its iPhone icon")
    }
}
