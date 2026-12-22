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

// MARK: - Ultima lettura: stale rows, store, restart

private final class MutableClock: ModelClock, @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

private final class MemoryStore: ReadingStore, @unchecked Sendable {
    var saved: [Reading] = []
    func load() -> [Reading] { saved }
    func append(_ readings: [Reading]) { saved += readings }
}

extension BatteryModelTests {
    private func ipad(_ level: Int) -> [(id: String, kind: SourceKind, name: String, level: Int, charging: Bool)] {
        [("device.ipad", .device, "iPad", level, false)]
    }

    private func ipadRow(_ model: BatteryModel) -> PanelRow? {
        model.panelState.groups.first { $0.kind == .devices }?.rows.first
    }

    func testRowTurnsStaleWithItsAgeAfterCadencePlusGraceAndIsFreshAgainOnNextReading() async {
        let clock = MutableClock(t0)
        let source = FakeSource(ipad(78))
        let model = BatteryModel(sources: [source], clock: clock, cadence: 300, grace: 120)
        await model.refresh()
        XCTAssertEqual(ipadRow(model)?.isStale, false)

        clock.now = t0.addingTimeInterval(420)                 // exactly cadence + grace: still fresh
        XCTAssertEqual(ipadRow(model)?.isStale, false)

        source.items = []                                      // the iPad stops answering
        clock.now = t0.addingTimeInterval(2400)                // 40 minutes later
        await model.refresh()
        let stale = ipadRow(model)
        XCTAssertEqual(stale?.isStale, true)
        XCTAssertEqual(stale?.level, 78, "the Ultima lettura is kept, not dropped")
        XCTAssertEqual(stale?.age, 2400)

        source.items = ipad(70)                                // it answers again
        await model.refresh()
        XCTAssertEqual(ipadRow(model)?.isStale, false)
        XCTAssertEqual(ipadRow(model)?.level, 70)
        XCTAssertEqual(ipadRow(model)?.age, 0)
    }

    func testRestartShowsLastKnownDeviceImmediatelyAndStaleWhenOld() async {
        let store = MemoryStore()
        let clock = MutableClock(t0)
        let first = BatteryModel(sources: [FakeSource(ipad(78))], clock: clock, store: store)
        await first.refresh()

        clock.now = t0.addingTimeInterval(3600)                // app quit for an hour, then relaunched
        let relaunched = BatteryModel(sources: [FakeSource([])], clock: clock, store: store)
        let row = ipadRow(relaunched)                          // before any refresh
        XCTAssertEqual(row?.level, 78)
        XCTAssertEqual(row?.isStale, true)
        XCTAssertEqual(row?.age, 3600)
    }

    func testRestartRestoresOnlyDevicesNotAccessories() async {
        let store = MemoryStore()
        let first = BatteryModel(sources: [FakeSource([("kb", .accessory, "Keyboard", 60, false),
                                                       ("mac", .mac, "Mac", 90, false)] + ipad(50))],
                                 clock: FakeClock(now: t0), store: store)
        await first.refresh()
        let relaunched = BatteryModel(sources: [], clock: FakeClock(now: t0), store: store)
        XCTAssertEqual(relaunched.panelState.groups.map(\.kind), [.devices])
    }

    func testEveryReadingIsStoredAndALateOlderAnswerDoesNotReplaceANewerOne() async {
        let store = MemoryStore()
        let model = BatteryModel(sources: [FakeSource(ipad(60))], clock: FakeClock(now: t0), store: store)
        await model.refresh()
        XCTAssertEqual(store.saved.map(\.level), [60])

        let older = Reading(sourceID: "device.ipad", kind: .device, name: "iPad", level: 10,
                            isCharging: false, timestamp: t0.addingTimeInterval(-100))
        let lateModel = BatteryModel(sources: [PartsSource(older)], clock: FakeClock(now: t0), store: store)
        await lateModel.refresh()                              // restored t0 reading beats the older answer
        XCTAssertEqual(ipadRow(lateModel)?.level, 60)
    }

    func testManualRefreshAsksEverySourceAgain() async {
        let source = FakeSource(ipad(60))
        let model = BatteryModel(sources: [source], clock: FakeClock(now: t0))
        await model.refresh()
        source.items = ipad(55)
        await model.refresh()
        XCTAssertEqual(ipadRow(model)?.level, 55)
    }
}


// MARK: - Rename, hide, known devices

extension BatteryModelTests {
    private func phones() -> FakeSource {
        FakeSource([("device.A", .device, "iPhone di Anna", 80, false), ("device.B", .device, "iPhone di Bea", 60, false),
                    ("acc.pods", .accessory, "Pods di Luca", 90, false)])
    }

    private func names(_ model: BatteryModel) -> [String] { model.panelState.groups.flatMap(\.rows).map(\.displayName) }

    func testRenamedDeviceShowsItsCustomNameInThePanelAndKeepsItsOriginalForSettings() async {
        let prefs = DevicePreferences()
        let model = BatteryModel(sources: [phones()], clock: FakeClock(now: t0), preferences: prefs)
        await model.refresh()
        prefs.setName("Lavoro", for: "device.A", original: "iPhone di Anna")
        XCTAssertEqual(names(model), ["Lavoro", "iPhone di Bea", "Pods di Luca"], "renamed row is sorted by its new name")
        let a = model.knownDevices.first { $0.id == "device.A" }
        XCTAssertEqual(a?.originalName, "iPhone di Anna")
        XCTAssertEqual(a?.displayName, "Lavoro")
        prefs.setName("  ", for: "device.A", original: "iPhone di Anna")
        XCTAssertEqual(names(model), ["iPhone di Anna", "iPhone di Bea", "Pods di Luca"], "blank name restores the original")
    }

    func testHiddenDeviceLeavesThePanelButStaysInSettingsAndIsGroupDroppedWhenEmpty() async {
        let prefs = DevicePreferences()
        let model = BatteryModel(sources: [phones()], clock: FakeClock(now: t0), preferences: prefs)
        await model.refresh()
        prefs.setHidden(true, for: "device.A")
        XCTAssertEqual(names(model), ["iPhone di Bea", "Pods di Luca"])
        XCTAssertEqual(model.knownDevices.first { $0.id == "device.A" }?.isHidden, true)
        prefs.setHidden(true, for: "device.B")
        XCTAssertEqual(model.panelState.groups.map(\.kind), [.accessories])
        prefs.setHidden(false, for: "device.A")
        XCTAssertEqual(names(model), ["iPhone di Anna", "Pods di Luca"])
    }

    func testRenamesAndHiddenFlagsSurviveARestart() async {
        let disk = MemoryPrefs()
        let first = DevicePreferences(store: disk)
        first.setName("Lavoro", for: "device.A", original: "iPhone di Anna")
        first.setHidden(true, for: "acc.pods")
        let model = BatteryModel(sources: [phones()], clock: FakeClock(now: t0), preferences: DevicePreferences(store: disk))
        await model.refresh()
        XCTAssertEqual(names(model), ["Lavoro", "iPhone di Bea"])
    }

    func testKnownDevicesListLastContactReachabilityAndAHiddenAccessoryThatLeftTheAir() async {
        let clock = MutableClock(t0)
        let source = phones()
        let prefs = DevicePreferences()
        let diagnostics = DeviceDiagnostics()
        let model = BatteryModel(sources: [source], clock: clock, preferences: prefs, diagnostics: diagnostics)
        await model.refresh()
        prefs.setHidden(true, for: "acc.pods")
        source.items.removeLast()                       // the accessory switches off
        clock.now = t0.addingTimeInterval(3600)
        diagnostics.recordFailure(.timeout, for: "device.B", at: clock.now)
        source.items.removeAll { $0.id == "device.B" }
        await model.refresh()
        let byID = Dictionary(uniqueKeysWithValues: model.knownDevices.map { ($0.id, $0) })
        XCTAssertEqual(byID["device.A"]?.lastContact, clock.now)
        XCTAssertEqual(byID["device.A"]?.isReachable, true)
        XCTAssertNil(byID["device.A"]?.lastFailure)
        XCTAssertEqual(byID["device.B"]?.lastContact, t0)
        XCTAssertEqual(byID["device.B"]?.lastFailure, DeviceFailure(reason: .timeout, at: clock.now))
        XCTAssertEqual(byID["acc.pods"]?.isHidden, true, "a hidden accessory can still be found to unhide it")
        XCTAssertEqual(byID["acc.pods"]?.isReachable, false)
        XCTAssertEqual(byID["acc.pods"]?.lastContact, t0)
    }

    func testDeviceThatFailedBeforeAnyReadingIsKnownAndBecomesNormalAfterItsFirstReading() async {
        let clock = MutableClock(t0)
        let source = phones()
        source.items.removeAll { $0.id == "device.B" }   // B never answers
        let prefs = DevicePreferences()
        let diagnostics = DeviceDiagnostics()
        diagnostics.recordFailure(.unreachable, for: "device.NEW1234", at: t0)
        let model = BatteryModel(sources: [source], clock: clock, preferences: prefs, diagnostics: diagnostics)
        await model.refresh()
        let unread = model.knownDevices.first { $0.id == "device.NEW1234" }
        XCTAssertEqual(unread?.neverRead, true)
        XCTAssertEqual(unread?.lastFailure, DeviceFailure(reason: .unreachable, at: t0))
        XCTAssertEqual(unread?.isReachable, false)
        XCTAssertEqual(model.knownDevices.last?.id, "device.NEW1234", "a nameless entry sorts after the named ones")
        XCTAssertFalse(model.panelState.groups.flatMap(\.rows).contains { $0.id == "device.NEW1234" }, "panel stays readings-only")

        prefs.setHidden(true, for: "device.NEW1234")
        prefs.setName("Mio", for: "device.NEW1234", original: "")
        let renamed = model.knownDevices.first { $0.id == "device.NEW1234" }
        XCTAssertEqual(renamed?.isHidden, true, "hide and rename work by id")
        XCTAssertEqual(renamed?.customName, "Mio")

        source.items.append(("device.NEW1234", .device, "Test Phone", 40, false))
        clock.now = t0.addingTimeInterval(60)
        await model.refresh()
        let read = model.knownDevices.filter { $0.id == "device.NEW1234" }
        XCTAssertEqual(read.count, 1)
        XCTAssertEqual(read.first?.neverRead, false)
        XCTAssertEqual(read.first?.originalName, "Test Phone")
        XCTAssertNil(read.first?.lastFailure, "the old failure is older than the reading")
    }

    func testStoredHistoryFeedsKnownDevicesAfterARestart() {
        let store = MemoryStore()
        store.saved = [Reading(sourceID: "acc.pods", kind: .accessory, name: "Pods di Luca", level: 90,
                               isCharging: false, timestamp: t0.addingTimeInterval(-60))]
        let model = BatteryModel(sources: [], clock: FakeClock(now: t0), store: store)
        XCTAssertEqual(model.knownDevices.map(\.id), ["acc.pods"])
        XCTAssertEqual(model.knownDevices.first?.lastContact, t0.addingTimeInterval(-60))
        XCTAssertEqual(model.panelState, .empty, "an accessory is not restored into the panel")
    }

    func testOpeningThePanelShowsAnAccessoryConnectedSinceTheLastSweep() async {
        let clock = MutableClock(t0)
        let source = FakeSource([("mac", .mac, "Mac", 80, false)])
        let model = BatteryModel(sources: [source], clock: clock)
        await model.refresh()
        source.items.append(("airpods.X", .accessory, "AirPods", 100, false))

        clock.now = t0.addingTimeInterval(60)
        await model.refreshOnOpen()
        XCTAssertEqual(model.panelState.groups.map(\.kind), [.accessories, .thisMac])
    }

    func testOpeningThePanelAgainRightAwayDoesNotReadAgain() async {
        let clock = MutableClock(t0)
        let source = FakeSource([("mac", .mac, "Mac", 80, false)])
        let model = BatteryModel(sources: [source], clock: clock)
        await model.refreshOnOpen()
        source.items[0].level = 70

        clock.now = t0.addingTimeInterval(14)
        await model.refreshOnOpen()
        XCTAssertEqual(model.panelState.groups[0].rows[0].level, 80)

        clock.now = t0.addingTimeInterval(15)
        await model.refreshOnOpen()
        XCTAssertEqual(model.panelState.groups[0].rows[0].level, 70)
    }
}
