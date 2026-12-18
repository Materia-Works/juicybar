import XCTest
@testable import JuicyCore

private struct FakeClock: ModelClock { var now: Date }

private final class FakeSource: BatterySource, @unchecked Sendable {
    var items: [(id: String, kind: SourceKind, name: String, level: Int, charging: Bool)]
    init(_ items: [(id: String, kind: SourceKind, name: String, level: Int, charging: Bool)]) { self.items = items }
    func readings(at now: Date) async -> [Reading] {
        items.map { Reading(sourceID: $0.id, kind: $0.kind, name: $0.name, level: $0.level,
                            isCharging: $0.charging, timestamp: now) }
    }
}

final class BatteryModelTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func state(level: Int, charging: Bool = false) async -> PanelState {
        let model = BatteryModel(
            sources: [FakeSource([("mac", .mac, "MacBook Pro", level, charging)])],
            clock: FakeClock(now: t0))
        await model.refresh()
        return model.panelState
    }

    func testBeforeAnyRefreshPanelIsEmpty() {
        let model = BatteryModel(sources: [], clock: FakeClock(now: t0))
        XCTAssertEqual(model.panelState, .empty)
    }

    func testMacReadingLandsInThisMacGroupWithLevelAndName() async {
        let s = await state(level: 91)
        XCTAssertEqual(s.groups.map(\.kind), [.thisMac])
        let row = s.groups[0].rows[0]
        XCTAssertEqual(row.displayName, "MacBook Pro")
        XCTAssertEqual(row.level, 91)
    }

    func testColourBandBoundaries() async {
        let expectations: [(Int, ColourBand)] = [
            (100, .ok), (40, .ok), (39, .warn), (15, .warn), (14, .bad), (0, .bad)]
        for (level, band) in expectations {
            let s = await state(level: level)
            XCTAssertEqual(s.groups[0].rows[0].band, band, "level \(level)")
        }
    }

    func testChargingFlagIsReported() async {
        let on = await state(level: 50, charging: true)
        let off = await state(level: 50, charging: false)
        XCTAssertTrue(on.groups[0].rows[0].isCharging)
        XCTAssertFalse(off.groups[0].rows[0].isCharging)
    }

    func testLastUpdatedComesFromClock() async {
        let s = await state(level: 50)
        XCTAssertEqual(s.lastUpdated, t0)
    }

    func testGroupsAppearInFixedOrderAndEmptyOnesAreOmitted() async {
        let model = BatteryModel(sources: [FakeSource([
            ("mac", .mac, "Mac", 80, false),
            ("kb", .accessory, "Magic Keyboard", 62, false),
            ("ip", .device, "iPhone", 75, false)])], clock: FakeClock(now: t0))
        await model.refresh()
        XCTAssertEqual(model.panelState.groups.map(\.kind), [.devices, .accessories, .thisMac])

        let macOnly = await state(level: 10)
        XCTAssertEqual(macOnly.groups.count, 1)
    }

    func testRefreshReplacesPreviousReadingOfSameSource() async {
        let source = FakeSource([("mac", .mac, "Mac", 80, false)])
        let model = BatteryModel(sources: [source], clock: FakeClock(now: t0))
        await model.refresh()
        source.items = [("mac", .mac, "Mac", 30, true)]
        await model.refresh()
        let rows = model.panelState.groups[0].rows
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(rows[0].level, 30)
        XCTAssertTrue(rows[0].isCharging)
    }

    func testMenuBarStateIsNeutral() {
        let model = BatteryModel(sources: [], clock: FakeClock(now: t0))
        XCTAssertEqual(model.menuBarState, .neutral)
    }

    // MARK: AirPods (three-part reading)

    private func airPodsState(_ parts: AirPodsParts) async -> PanelRow {
        let level = [parts.left, parts.right].compactMap { $0 }.min() ?? 0
        let src = PartsSource(Reading(sourceID: "airpods.x", kind: .accessory, name: "AirPods",
                                      level: level, isCharging: false, parts: parts, timestamp: t0))
        let model = BatteryModel(sources: [src], clock: FakeClock(now: t0))
        await model.refresh()
        return model.panelState.groups[0].rows[0]
    }

    func testAirPodsIsOneAccessoryRowWithThreeParts() async {
        let s = await { () -> PanelState in
            let model = BatteryModel(
                sources: [PartsSource(Reading(sourceID: "airpods.x", kind: .accessory, name: "AirPods",
                                              level: 98, isCharging: false,
                                              parts: AirPodsParts(left: 98, right: 100, caseLevel: 83), timestamp: t0))],
                clock: FakeClock(now: t0))
            await model.refresh()
            return model.panelState
        }()
        XCTAssertEqual(s.groups.map(\.kind), [.accessories])
        XCTAssertEqual(s.groups[0].rows.count, 1)
        XCTAssertEqual(s.groups[0].rows[0].parts, AirPodsParts(left: 98, right: 100, caseLevel: 83))
    }

    func testAirPodsMissingCaseStaysAbsent() async {
        let row = await airPodsState(AirPodsParts(left: 70, right: 60, caseLevel: nil))
        XCTAssertNil(row.parts?.caseLevel)
        XCTAssertEqual(row.parts?.left, 70)
    }

    func testAirPodsLowerBudDrivesBand() async {
        let row = await airPodsState(AirPodsParts(left: 100, right: 20, caseLevel: 90))
        XCTAssertEqual(row.level, 20)
        XCTAssertEqual(row.band, .warn)
    }
}

private final class PartsSource: BatterySource, @unchecked Sendable {
    let reading: Reading
    init(_ r: Reading) { reading = r }
    func readings(at now: Date) async -> [Reading] { [reading] }
}

extension BatteryModelTests {
    func testAccessoryAppearsUpdatesAndDisappears() async {
        let source = FakeSource([("kb", .accessory, "Magic Keyboard", 62, false)])
        let model = BatteryModel(sources: [source], clock: FakeClock(now: t0))
        await model.refresh()
        var rows = model.panelState.groups.first { $0.kind == .accessories }?.rows
        XCTAssertEqual(rows?.map(\.displayName), ["Magic Keyboard"])
        XCTAssertEqual(rows?.map(\.level), [62])

        source.items = [("kb", .accessory, "Magic Keyboard", 55, false)]
        await model.refresh()
        rows = model.panelState.groups.first { $0.kind == .accessories }?.rows
        XCTAssertEqual(rows?.map(\.level), [55])

        source.items = []
        await model.refresh()
        // A source that stops reporting is dropped (Ultima lettura greying arrives with #5).
        XCTAssertNil(model.panelState.groups.first { $0.kind == .accessories })
    }
}

// MARK: - Sources run concurrently and publish as each finishes

/// A source that answers only when the test opens its gate: no sleeps, the test decides the order.
private final class GatedSource: BatterySource, @unchecked Sendable {
    var items: [Reading]
    private let gate: AsyncStream<Void>
    private let open: AsyncStream<Void>.Continuation
    init(_ items: [Reading]) {
        self.items = items
        (gate, open) = AsyncStream<Void>.makeStream()
    }
    func release() { open.yield() }
    func readings(at now: Date) async -> [Reading] {
        for await _ in gate { break }
        return items
    }
}

extension BatteryModelTests {
    private func reading(_ id: String, _ kind: SourceKind, _ name: String, _ level: Int) -> Reading {
        Reading(sourceID: id, kind: kind, name: name, level: level, isCharging: false, timestamp: t0)
    }

    /// Collects the panel state seen by each `onUpdate`, in the order the callbacks run.
    private func updates(_ model: BatteryModel) -> (stream: AsyncStream<PanelState>, onUpdate: @Sendable () async -> Void) {
        let (stream, cont) = AsyncStream<PanelState>.makeStream()
        return (stream, { cont.yield(model.panelState) })
    }

    func testFastSourceRowsArePublishedBeforeSlowSourceFinishes() async {
        let fast = FakeSource([("mac", .mac, "Mac", 80, false)])
        let slow = GatedSource([reading("device.x", .device, "iPad", 55)])
        let model = BatteryModel(sources: [slow, fast], clock: FakeClock(now: t0))   // slow listed first
        let (stream, onUpdate) = updates(model)
        let seen = StreamReader(stream)

        let refreshing = Task { await model.refresh(onUpdate: onUpdate) }
        let first = await seen.next()                       // arrives while the slow source is still gated
        XCTAssertEqual(first?.groups.map(\.kind), [.thisMac], "the Mac row is up without waiting for the slow source")

        slow.release()
        let second = await seen.next()
        XCTAssertEqual(second?.groups.map(\.kind), [.devices, .thisMac], "the last publish reflects all sources")
        await refreshing.value
        XCTAssertEqual(model.panelState, second)
    }

    func testSlowSourceNeverDelaysAnotherAndOrderOfFinishingDoesNotMatter() async {
        let a = GatedSource([reading("a", .device, "A", 10)])
        let b = GatedSource([reading("b", .device, "B", 20)])
        let model = BatteryModel(sources: [a, b], clock: FakeClock(now: t0))
        let (stream, onUpdate) = updates(model)
        let seen = StreamReader(stream)

        let refreshing = Task { await model.refresh(onUpdate: onUpdate) }
        b.release()                                         // the later source answers first
        let first = await seen.next()
        XCTAssertEqual(first?.groups.first?.rows.map(\.displayName), ["B"])
        a.release()
        let second = await seen.next()
        XCTAssertEqual(second?.groups.first?.rows.map(\.displayName), ["A", "B"])
        await refreshing.value
    }

    /// A source that stops reporting an accessory removes it, and never removes another source's rows,
    /// whichever of the two finishes last.
    func testAccessoryRemovalIsScopedToTheSourceThatReportedIt() async {
        let keyboard = GatedSource([reading("kb", .accessory, "Magic Keyboard", 62)])
        let pods = GatedSource([reading("airpods.x", .accessory, "AirPods", 90)])
        let model = BatteryModel(sources: [keyboard, pods], clock: FakeClock(now: t0))
        keyboard.release(); pods.release()
        await model.refresh()

        keyboard.items = []
        let (stream, onUpdate) = updates(model)
        let seen = StreamReader(stream)
        let refreshing = Task { await model.refresh(onUpdate: onUpdate) }
        pods.release()                                      // AirPods lands first ...
        _ = await seen.next()
        keyboard.release()                                  // ... then the keyboard source reports nothing
        _ = await seen.next()                               // the keyboard source's (empty) emission
        await refreshing.value                              // its sweep ends here and removes the keyboard
        XCTAssertEqual(model.panelState.groups.first { $0.kind == .accessories }?.rows.map(\.displayName), ["AirPods"])
    }
}

/// A source that emits one batch per `release()`; the sweep ends after the last batch. `batches` can be
/// changed between sweeps.
private final class SteppedSource: BatterySource, @unchecked Sendable {
    var batches: [[Reading]]
    private let gate: AsyncStream<Void>
    private let open: AsyncStream<Void>.Continuation
    init(_ batches: [[Reading]]) {
        self.batches = batches
        (gate, open) = AsyncStream<Void>.makeStream()
    }
    func release() { open.yield() }
    func readings(at now: Date) async -> [Reading] { batches.flatMap { $0 } }
    func readings(at now: Date, emit: @escaping @Sendable ([Reading]) async -> Void) async {
        var steps = gate.makeAsyncIterator()
        for batch in batches {
            await steps.next()
            await emit(batch)
        }
    }
}

extension BatteryModelTests {
    /// Mid-sweep, a row from the previous sweep that has not been re-emitted yet stays; it goes only
    /// when its source's sweep ends without it.
    func testAccessoryNotYetReEmittedIsKeptUntilTheSweepEnds() async {
        let kb = reading("kb", .accessory, "Keyboard", 60), mouse = reading("mouse", .accessory, "Mouse", 70)
        let source = SteppedSource([[kb, mouse]])
        let model = BatteryModel(sources: [source], clock: FakeClock(now: t0))
        source.release()
        await model.refresh()
        XCTAssertEqual(model.panelState.groups.first?.rows.map(\.displayName), ["Keyboard", "Mouse"])

        source.batches = [[kb]]                             // this sweep reports only the keyboard
        let (stream, onUpdate) = updates(model)
        let seen = StreamReader(stream)
        let refreshing = Task { await model.refresh(onUpdate: onUpdate) }
        source.release()
        let midSweep = await seen.next()
        XCTAssertEqual(midSweep?.groups.first?.rows.map(\.displayName), ["Keyboard", "Mouse"],
                       "the mouse is not evicted merely because it was not emitted yet")
        await refreshing.value
        XCTAssertEqual(model.panelState.groups.first?.rows.map(\.displayName), ["Keyboard"], "gone once the sweep ended without it")
    }
}
