import XCTest
@testable import JuicyCore

private final class BoostClock: ModelClock, @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
    func advance(_ s: TimeInterval) { now = now.addingTimeInterval(s) }
}

private final class FakeCameras: CameraMonitoring, @unchecked Sendable {
    var inUse: [ActiveCamera] = []
    func camerasInUse() -> [ActiveCamera] { inUse }
}

/// Two phones and an iPad; counts full sweeps and targeted reads.
private final class FakePhones: TargetedBatterySource, @unchecked Sendable {
    let phones: [(udid: String, name: String)]
    var sweeps = 0
    var targeted: [Set<String>] = []
    var level = 70
    init(_ phones: [(String, String)]) { self.phones = phones }

    private func all(at now: Date) -> [Reading] {
        phones.map { Reading(sourceID: "device.\($0.udid)", kind: .device, name: $0.name, level: level,
                             isCharging: false, symbol: "iphone", timestamp: now) }
    }
    func readings(at now: Date) async -> [Reading] { sweeps += 1; return all(at: now) }
    func readings(at now: Date, onlySourceIDs ids: Set<String>,
                  emit: @escaping @Sendable ([Reading]) async -> Void) async {
        targeted.append(ids)
        await emit(all(at: now).filter { ids.contains($0.sourceID) })
    }
}

final class ContinuityCameraBoostTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let work = "00008110-001A2B3C4D5E6F01"
    private let home = "00008120-00AABBCCDDEEFF02"

    private struct Rig {
        let clock: BoostClock, cameras: FakeCameras, phones: FakePhones, model: BatteryModel, boost: ContinuityCameraBoost
    }

    private func make(names: (String, String) = ("iPhone lavoro", "iPhone di Marta")) async -> Rig {
        let clock = BoostClock(t0)
        let phones = FakePhones([(work, names.0), (home, names.1)])
        let cams = FakeCameras()
        let model = BatteryModel(sources: [phones], clock: clock)
        await model.refresh()
        return Rig(clock: clock, cameras: cams, phones: phones, model: model,
                   boost: ContinuityCameraBoost(monitor: cams, target: model, clock: clock))
    }

    private func row(_ r: Rig, _ udid: String) -> PanelRow {
        r.model.panelState.groups.flatMap(\.rows).first { $0.id == "device.\(udid)" }!
    }

    func testCameraStartReadsOnlyThatPhoneAndShowsTag() async {
        let r = await make()
        r.cameras.inUse = [ActiveCamera(uniqueID: "x", name: "iPhone lavoro Camera")]
        await r.boost.tick()
        XCTAssertEqual(r.phones.targeted, [["device.\(work)"]])
        XCTAssertEqual(r.phones.sweeps, 1, "no full sweep for a camera")
        XCTAssertTrue(row(r, work).isCameraInUse)
        XCTAssertFalse(row(r, home).isCameraInUse)
    }

    func testReadsEveryMinuteWhileCameraRuns() async {
        let r = await make()
        r.cameras.inUse = [ActiveCamera(uniqueID: "x", name: "iPhone lavoro Camera")]
        await r.boost.tick()                       // t0: read 1
        for _ in 0..<5 { r.clock.advance(10); await r.boost.tick() }   // t0+50: nothing due
        XCTAssertEqual(r.phones.targeted.count, 1)
        r.clock.advance(10); await r.boost.tick()  // t0+60: read 2
        XCTAssertEqual(r.phones.targeted.count, 2)
        r.clock.advance(60); await r.boost.tick()  // t0+120: read 3
        XCTAssertEqual(r.phones.targeted.count, 3)
    }

    func testCameraStopEndsFastReadsAndRemovesTag() async {
        let r = await make()
        r.cameras.inUse = [ActiveCamera(uniqueID: "x", name: "iPhone lavoro")]
        await r.boost.tick()
        r.cameras.inUse = []
        r.clock.advance(60); await r.boost.tick()
        r.clock.advance(60); await r.boost.tick()
        XCTAssertEqual(r.phones.targeted.count, 1)
        XCTAssertFalse(row(r, work).isCameraInUse)
    }

    func testRestartAfterStopReadsAgainAtOnce() async {
        let r = await make()
        let cam = ActiveCamera(uniqueID: "x", name: "iPhone lavoro")
        r.cameras.inUse = [cam]; await r.boost.tick()
        r.cameras.inUse = []; r.clock.advance(10); await r.boost.tick()
        r.cameras.inUse = [cam]; r.clock.advance(10); await r.boost.tick()
        XCTAssertEqual(r.phones.targeted.count, 2)
    }

    func testBoostedRowGoesStaleAfterOneMinuteCadencePlusGrace() async {
        let r = await make()
        r.cameras.inUse = [ActiveCamera(uniqueID: "x", name: "iPhone lavoro")]
        await r.boost.tick()                                   // read at t0
        r.clock.advance(179); XCTAssertFalse(row(r, work).isStale)
        r.clock.advance(2);   XCTAssertTrue(row(r, work).isStale, "reads stopped arriving: stale after 60 + 120 s")
    }

    func testBoostedRowDoesNotFlipStaleBetweenMinuteReads() async {
        let r = await make()
        r.cameras.inUse = [ActiveCamera(uniqueID: "x", name: "iPhone lavoro")]
        await r.boost.tick()
        for _ in 0..<12 {
            r.clock.advance(10); await r.boost.tick()
            XCTAssertFalse(row(r, work).isStale)
        }
    }

    func testRowReadBeforeTheBoostKeepsNormalThresholdUntilFirstFastRead() async {
        let r = await make()
        r.clock.advance(250)                                   // fresh under 300 + 120
        r.model.setBoosted(["device.\(work)"])
        XCTAssertFalse(row(r, work).isStale, "a 250 s old reading must not flicker stale when the camera starts")
    }

    func testAfterCameraStopsLastFastReadStaysFreshOnNormalThreshold() async {
        let r = await make()
        r.cameras.inUse = [ActiveCamera(uniqueID: "x", name: "iPhone lavoro")]
        await r.boost.tick()
        r.cameras.inUse = []
        r.clock.advance(10); await r.boost.tick()
        r.clock.advance(300); XCTAssertFalse(row(r, work).isStale)   // 310 s old, next sweep still due
        r.clock.advance(120); XCTAssertTrue(row(r, work).isStale)    // 430 s: past 300 + 120
    }

    func testDuplicateNamesSpeedUpNeitherPhone() async {
        let r = await make(names: ("iPhone", "iPhone"))
        r.cameras.inUse = [ActiveCamera(uniqueID: "x", name: "iPhone Camera")]
        await r.boost.tick()
        XCTAssertTrue(r.phones.targeted.isEmpty)
        XCTAssertFalse(row(r, work).isCameraInUse || row(r, home).isCameraInUse)
    }

    func testUDIDInCameraIDPicksTheRightPhoneDespiteDuplicateNames() async {
        let r = await make(names: ("iPhone", "iPhone"))
        r.cameras.inUse = [ActiveCamera(uniqueID: work.lowercased(), name: "iPhone Camera")]
        await r.boost.tick()
        XCTAssertEqual(r.phones.targeted, [["device.\(work)"]])
    }

    func testRenamedPhoneOrUnknownCameraSpeedsUpNothing() async {
        let r = await make()
        r.cameras.inUse = [ActiveCamera(uniqueID: "x", name: "Nuovo nome Camera")]
        await r.boost.tick()
        XCTAssertTrue(r.phones.targeted.isEmpty)
    }

    func testNameMatchRespectsWordBoundaries() async {
        let r = await make(names: ("iPhone", "iPhone di Marta"))
        // "iPhone di Marta Camera" contains both names: ambiguous, so neither.
        r.cameras.inUse = [ActiveCamera(uniqueID: "x", name: "iPhone di Marta Camera")]
        await r.boost.tick()
        XCTAssertTrue(r.phones.targeted.isEmpty)
        // "iPhone15 Camera" must not match "iPhone".
        r.cameras.inUse = [ActiveCamera(uniqueID: "x", name: "iPhone15 Camera")]
        await r.boost.tick()
        XCTAssertTrue(r.phones.targeted.isEmpty)
    }
}
