import XCTest
@testable import JuicyCore

private struct FixedClock: ModelClock { var now: Date }

private final class FakeSource: BatterySource, @unchecked Sendable {
    var readingsToEmit: [Reading]
    init(_ r: [Reading]) { readingsToEmit = r }
    func readings(at now: Date) async -> [Reading] { readingsToEmit }
}

final class WidgetSnapshotTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func reading(_ id: String, _ kind: SourceKind, _ name: String, _ level: Int,
                         at: Date, parts: AirPodsParts? = nil, symbol: String? = nil) -> Reading {
        Reading(sourceID: id, kind: kind, name: name, level: level, isCharging: false,
                parts: parts, symbol: symbol, timestamp: at)
    }

    func testSnapshotMirrorsThePanelHiddenRowsAndCustomNamesIncluded() async {
        let prefs = DevicePreferences()
        prefs.setHidden(true, for: "dev.secret")
        prefs.setName("Lavoro", for: "dev.work", original: "iPhone di Fabio")
        let source = FakeSource([
            reading("dev.secret", .device, "AirPods di Anna", 5, at: t0),
            reading("dev.work", .device, "iPhone di Fabio", 40, at: t0, symbol: "iphone"),
            reading("mac", .mac, "MacBook", 80, at: t0),
        ])
        let model = BatteryModel(sources: [source], clock: FixedClock(now: t0), preferences: prefs)
        await model.refresh()

        let snap = WidgetSnapshot(state: model.panelState, staleAfter: model.staleAfter, now: t0)
        XCTAssertEqual(snap.rows.map(\.name), ["Lavoro", "MacBook"])   // panel order; hidden one absent
        XCTAssertEqual(snap.rows.map(\.kind), [.device, .mac])
        XCTAssertEqual(snap.rows[0].symbol, "iphone")
        XCTAssertEqual(snap.rows[1].symbol, "laptopcomputer")
        XCTAssertEqual(snap.staleAfter, 420)
    }

    func testRowTimestampIsWhenTheLetturaWasTaken() async {
        let taken = t0.addingTimeInterval(-3000)
        let model = BatteryModel(sources: [], clock: FixedClock(now: t0),
                                 store: StubStore([reading("dev.a", .device, "iPad", 22, at: taken)]))
        let snap = WidgetSnapshot(state: model.panelState, staleAfter: model.staleAfter, now: t0)
        XCTAssertEqual(snap.rows.count, 1)
        XCTAssertEqual(snap.rows[0].takenAt.timeIntervalSince1970, taken.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertTrue(snap.items(for: .small, at: t0)[0].isStale)
    }

    func testAirPodsRowUsesTheAirPodsSymbol() async {
        let pods = reading("bt.pods", .accessory, "AirPods", 60, at: t0, parts: AirPodsParts(left: 60, right: 70))
        let model = BatteryModel(sources: [FakeSource([pods])], clock: FixedClock(now: t0))
        await model.refresh()
        XCTAssertEqual(WidgetSnapshot(state: model.panelState, staleAfter: 420, now: t0).rows[0].symbol, "airpods")
    }

    func testEncodedSnapshotRoundTrips() throws {
        let snap = WidgetSnapshot(generatedAt: t0, staleAfter: 420, rows: [
            .init(name: "iPhone", level: 31, isCharging: true, takenAt: t0.addingTimeInterval(-90), kind: .device, symbol: "iphone")])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("snap-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = FileWidgetSnapshotStore(fileURL: url)
        try store.write(snap)
        XCTAssertEqual(store.read(), snap)
    }

    /// The snapshot is a copy of what the panel shows, never of what the pairing holds. Pins the whole
    /// field set: adding a field (an id, a UDID, anything from a pair record) fails this test on purpose.
    func testEncodedFieldSetIsExactlyWhatTheWidgetDraws() throws {
        let snap = WidgetSnapshot(generatedAt: t0, staleAfter: 420, rows: [
            .init(name: "iPhone", level: 31, isCharging: true, takenAt: t0, kind: .device, symbol: "iphone")])
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .secondsSince1970
        let json = try JSONSerialization.jsonObject(with: enc.encode(snap)) as! [String: Any]
        XCTAssertEqual(Set(json.keys), ["version", "generatedAt", "staleAfter", "rows", "trialEnded"])
        let row = (json["rows"] as! [[String: Any]])[0]
        XCTAssertEqual(Set(row.keys), ["name", "level", "isCharging", "takenAt", "kind", "symbol"])
    }
}

private struct StubStore: ReadingStore {
    var stored: [Reading]
    init(_ r: [Reading]) { stored = r }
    func load() -> [Reading] { stored }
    func append(_ readings: [Reading]) {}
}
