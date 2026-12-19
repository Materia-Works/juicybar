import XCTest
@testable import JuicyCore

private final class MemoryStore: WidgetSnapshotStore, @unchecked Sendable {
    var written: [WidgetSnapshot] = []
    var failing = false
    struct Boom: Error {}
    func read() -> WidgetSnapshot? { written.last }
    func write(_ s: WidgetSnapshot) throws { if failing { throw Boom() }; written.append(s) }
}

final class WidgetSnapshotStoreTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("widget-\(UUID().uuidString)")
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func state(_ levels: [(String, Int)], age: TimeInterval = 0) -> PanelState {
        let rows = levels.map { PanelRow(id: $0.0, displayName: $0.0, level: $0.1, band: ColourBand(level: $0.1),
                                         isCharging: false, symbol: nil, parts: nil, age: age, isStale: false,
                                         takenAt: t0.addingTimeInterval(-age)) }
        return PanelState(groups: [PanelGroup(kind: .devices, rows: rows)], lastUpdated: t0)
    }

    // MARK: file store

    func testMissingFileReadsAsNil() {
        XCTAssertNil(FileWidgetSnapshotStore(fileURL: dir.appendingPathComponent("none.json")).read())
    }

    func testGarbageFileReadsAsNilNotACrash() throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("s.json")
        try Data("{not json".utf8).write(to: url)
        XCTAssertNil(FileWidgetSnapshotStore(fileURL: url).read())
    }

    func testSnapshotOfAnotherVersionReadsAsNil() throws {
        let store = FileWidgetSnapshotStore(fileURL: dir.appendingPathComponent("s.json"))
        try store.write(WidgetSnapshot(generatedAt: t0, staleAfter: 1, rows: [], version: 99))
        XCTAssertNil(store.read())
    }

    func testWriteCreatesTheContainerFolderAndReplacesThePreviousFile() throws {
        let store = FileWidgetSnapshotStore(fileURL: dir.appendingPathComponent("nested/s.json"))
        try store.write(WidgetSnapshot(generatedAt: t0, staleAfter: 1, rows: []))
        let second = WidgetSnapshot(generatedAt: t0, staleAfter: 2, rows: [
            .init(name: "x", level: 1, isCharging: false, takenAt: t0, kind: .mac, symbol: "s")])
        try store.write(second)
        XCTAssertEqual(store.read(), second)
    }

    // MARK: app group id

    func testGroupIdentifierComesFromInfoPlistAndFallsBackWithoutATeam() {
        XCTAssertEqual(AppGroup.identifier(infoValue: "ABCDE12345.com.vahn84.juicybar"),
                       "ABCDE12345.com.vahn84.juicybar")
        XCTAssertEqual(AppGroup.identifier(infoValue: ""), AppGroup.unsignedFallback)
        XCTAssertEqual(AppGroup.identifier(infoValue: "$(TeamIdentifierPrefix)com.vahn84.juicybar"),
                       AppGroup.unsignedFallback)
        XCTAssertEqual(AppGroup.identifier(infoValue: nil), AppGroup.unsignedFallback)
    }

    // MARK: publisher

    func testFirstPublishWritesAndReloadsOnce() {
        let mem = MemoryStore(); let reloads = Counter()
        let pub = WidgetSnapshotPublisher(store: mem, staleAfter: 420, reload: { reloads.bump() })
        XCTAssertTrue(pub.publish(state([("a", 50)]), now: t0))
        XCTAssertEqual(mem.written.count, 1)
        XCTAssertEqual(reloads.value, 1)
    }

    func testUnchangedContentDoesNotRewriteOrReload() {
        let mem = MemoryStore(); let reloads = Counter()
        let pub = WidgetSnapshotPublisher(store: mem, staleAfter: 420, reload: { reloads.bump() })
        pub.publish(state([("a", 50)]), now: t0)
        XCTAssertFalse(pub.publish(state([("a", 50)]), now: t0.addingTimeInterval(1)))   // same Lettura, later clock
        XCTAssertEqual(mem.written.count, 1)
        XCTAssertEqual(reloads.value, 1)
    }

    func testChangedLevelWritesAndReloadsAgain() {
        let mem = MemoryStore(); let reloads = Counter()
        let pub = WidgetSnapshotPublisher(store: mem, staleAfter: 420, reload: { reloads.bump() })
        pub.publish(state([("a", 50)]), now: t0)
        XCTAssertTrue(pub.publish(state([("a", 49)]), now: t0.addingTimeInterval(300)))
        XCTAssertEqual(mem.written.last?.rows.first?.level, 49)
        XCTAssertEqual(reloads.value, 2)
    }

    func testFailedWriteDoesNotReloadAndIsRetriedNextTime() {
        let mem = MemoryStore(); let reloads = Counter()
        let pub = WidgetSnapshotPublisher(store: mem, staleAfter: 420, reload: { reloads.bump() })
        mem.failing = true
        XCTAssertFalse(pub.publish(state([("a", 50)]), now: t0))
        XCTAssertEqual(reloads.value, 0)
        mem.failing = false
        XCTAssertTrue(pub.publish(state([("a", 50)]), now: t0))   // same content: not skipped as "unchanged"
        XCTAssertEqual(reloads.value, 1)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock(); private var n = 0
    func bump() { lock.withLock { n += 1 } }
    var value: Int { lock.withLock { n } }
}
