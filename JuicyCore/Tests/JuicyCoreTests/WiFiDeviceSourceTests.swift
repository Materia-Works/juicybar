import XCTest
@testable import JuicyCore

// MARK: - Fakes (all identifiers synthetic)

/// A fake phone: accepts one HostID, answers the lockdown dialogue, and reports a battery level.
private final class FakePhone: LockdownChannel, @unchecked Sendable {
    let acceptedHostID: String
    let name: String
    let productType: String
    let level: Int
    init(hostID: String, name: String, productType: String = "iPhone99,1", level: Int) {
        acceptedHostID = hostID; self.name = name; self.productType = productType; self.level = level
    }
    func exchange(_ r: [String: Any]) async throws -> [String: Any] {
        let request = r["Request"] as! String
        switch request {
        case "QueryType": return ["Request": request, "Type": "com.apple.mobile.lockdown"]
        case "GetValue" where r["Domain"] == nil:
            return ["Request": request, "Value": ["DeviceName": name, "ProductType": productType]]
        case "StartSession":
            guard r["HostID"] as? String == acceptedHostID else { return ["Request": request, "Error": "InvalidHostID"] }
            return ["Request": request, "SessionID": "S", "EnableSessionSSL": false]
        case "GetValue":
            return ["Request": request, "Value": ["BatteryCurrentCapacity": level, "BatteryIsCharging": false]]
        default: return ["Request": request]
        }
    }
    func startTLS(using record: PairRecord) async throws {}
    func close() {}
}

private final class FakeNetwork: LockdownConnecting, MobdevBrowsing, @unchecked Sendable {
    private let lock = NSLock()
    var phones: [String: FakePhone] = [:]            // host -> phone
    var hanging: Set<String> = []                    // hosts that never answer
    private var gates: [String: AsyncStream<Void>] = [:]   // hosts that answer once the test lets them
    private var openers: [String: AsyncStream<Void>.Continuation] = [:]

    func hold(_ host: String) {
        let (gate, open) = AsyncStream<Void>.makeStream()
        lock.withLock { gates[host] = gate; openers[host] = open }
    }
    func release(_ host: String) { _ = lock.withLock { openers[host] }?.yield() }
    var announcements: [MobdevAnnouncement] = []
    var connectedHosts: [String] = []

    func browse(for seconds: TimeInterval) async -> [MobdevAnnouncement] { lock.withLock { announcements } }

    func connect(host: String, connectTimeout: TimeInterval, total: TimeInterval) async throws -> LockdownChannel {
        lock.withLock { connectedHosts.append(host) }
        if let gate = lock.withLock({ gates[host] }) { for await _ in gate { break } }
        if lock.withLock({ hanging.contains(host) }) { try await Task.sleep(nanoseconds: 60_000_000_000) }
        guard let phone = lock.withLock({ phones[host] }) else { throw LockdownError.unreachable }
        return phone
    }
}

private struct FakeRecords: PairRecordProviding, KnownDeviceListing {
    var byUDID: [String: PairRecord]
    func pairRecord(forUDID udid: String) async throws -> PairRecord? { byUDID[udid] }
    func knownUDIDs() async -> Set<String> { Set(byUDID.keys) }
}

private struct FixedClock: ModelClock { var now: Date }
private let identifier = "AD-ID-0001"
private func announcement(_ instance: String, host: String, pairedWith hostIDs: [String]) -> MobdevAnnouncement {
    MobdevAnnouncement(instance: instance, addresses: [host], identifier: identifier,
                       authTags: hostIDs.map { MobdevAuthTag.tag(hostID: $0, identifier: identifier) })
}

private final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Reading] = []
    func add(_ r: [Reading]) { lock.withLock { all += r } }
    var ids: [String] { lock.withLock { all.map(\.sourceID) } }
}

final class WiFiDeviceSourceTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let phoneRecord = Synthetic.record(hostID: "HOST-PHONE")
    private let padRecord = Synthetic.record(hostID: "HOST-PAD")

    private func makeSource(_ net: FakeNetwork, records: [String: PairRecord]? = nil,
                            timings: WiFiTimings = WiFiTimings(), diagnostics: DeviceDiagnostics? = nil) -> WiFiDeviceSource {
        let fake = FakeRecords(byUDID: records ?? ["UDID-PHONE": phoneRecord, "UDID-PAD": padRecord])
        return WiFiDeviceSource(browser: net, connector: net, records: fake, known: fake, timings: timings, diagnostics: diagnostics)
    }

    private func standardNetwork() -> FakeNetwork {
        let net = FakeNetwork()
        net.phones["10.0.0.5"] = FakePhone(hostID: "HOST-PHONE", name: "Test Phone", level: 61)
        net.phones["10.0.0.6"] = FakePhone(hostID: "HOST-PAD", name: "Test Pad", productType: "iPad99,2", level: 88)
        // Instance names carry random (private) MACs that match nothing we know, and the iPad is listed first.
        net.announcements = [announcement("de:ad:be:ef:00:01@x", host: "10.0.0.6", pairedWith: ["HOST-PAD"]),
                             announcement("de:ad:be:ef:00:02@x", host: "10.0.0.5", pairedWith: ["HOST-PHONE"])]
        return net
    }

    func testAnnouncedDevicesAreReadWithTheirOwnRecordAndLandInDevices() async {
        let readings = await makeSource(standardNetwork()).readings(at: t0)
        let byID = Dictionary(uniqueKeysWithValues: readings.map { ($0.sourceID, $0) })
        XCTAssertEqual(byID["device.UDID-PHONE"]?.level, 61)
        XCTAssertEqual(byID["device.UDID-PHONE"]?.name, "Test Phone")
        XCTAssertEqual(byID["device.UDID-PHONE"]?.symbol, "iphone")
        XCTAssertEqual(byID["device.UDID-PAD"]?.level, 88)
        XCTAssertEqual(byID["device.UDID-PAD"]?.symbol, "ipad")
        XCTAssertTrue(readings.allSatisfy { $0.kind == .device && $0.timestamp == t0 })
    }

    func testTargetedReadContactsAndReturnsOnlyTheNamedDevice() async {
        let net = standardNetwork()
        let collected = Box()
        await makeSource(net).readings(at: t0, onlySourceIDs: ["device.UDID-PHONE"]) { collected.add($0) }
        XCTAssertEqual(collected.ids, ["device.UDID-PHONE"])
        XCTAssertEqual(net.connectedHosts, ["10.0.0.5"], "the iPad is never contacted")
    }

    /// Private Wi-Fi address: the advert's instance/MAC is meaningless, the authTag picks the record.
    func testDeviceIsIdentifiedByAuthTagNotByAdvertisedName() async {
        let net = FakeNetwork()
        net.phones["10.0.0.9"] = FakePhone(hostID: "HOST-PAD", name: "Test Pad", level: 42)
        net.announcements = [announcement("00:00:00:00:00:01@looks-like-the-phones-mac", host: "10.0.0.9",
                                          pairedWith: ["HOST-PAD"])]
        let readings = await makeSource(net).readings(at: t0)
        XCTAssertEqual(readings.map(\.sourceID), ["device.UDID-PAD"])
        XCTAssertEqual(readings.first?.level, 42)
    }

    func testUnknownDeviceIsNeitherContactedNorShown() async {
        let net = FakeNetwork()
        net.phones["10.0.0.7"] = FakePhone(hostID: "HOST-STRANGER", name: "Stranger", level: 10)
        net.announcements = [announcement("s", host: "10.0.0.7", pairedWith: ["HOST-STRANGER"])]
        let readings = await makeSource(net).readings(at: t0)
        XCTAssertEqual(readings, [])
        XCTAssertEqual(net.connectedHosts, [], "adverts that match none of our pair records are not contacted")
    }

    func testDeviceThatRejectsOurRecordIsOmitted() async {
        let net = FakeNetwork()
        net.phones["10.0.0.5"] = FakePhone(hostID: "HOST-OTHER", name: "Unpaired", level: 50)   // pairing removed on device
        net.announcements = [announcement("a", host: "10.0.0.5", pairedWith: ["HOST-PHONE"])]
        let readings = await makeSource(net).readings(at: t0)
        XCTAssertEqual(readings, [])
    }

    func testDiagnosticsRecordWhyEachDeviceFailedAndNothingForOnesThatAnswered() async {
        let net = FakeNetwork()
        net.phones["10.0.0.5"] = FakePhone(hostID: "HOST-OTHER", name: "Unpaired", level: 50)   // rejects our record
        net.announcements = [announcement("a", host: "10.0.0.5", pairedWith: ["HOST-PHONE"])]
        let diagnostics = DeviceDiagnostics()
        _ = await makeSource(net, diagnostics: diagnostics).readings(at: t0)
        XCTAssertEqual(diagnostics.lastFailure(for: "device.UDID-PHONE"), DeviceFailure(reason: .notPaired, at: t0))
        XCTAssertEqual(diagnostics.lastFailure(for: "device.UDID-PAD"), DeviceFailure(reason: .notFound, at: t0),
                       "known but not on the network")

        let ok = DeviceDiagnostics()
        _ = await makeSource(standardNetwork(), diagnostics: ok).readings(at: t0)
        XCTAssertNil(ok.lastFailure(for: "device.UDID-PHONE"))
        XCTAssertNil(ok.lastFailure(for: "device.UDID-PAD"))
    }

    func testKnownDeviceWhoseConnectFailsAndWasNeverReadShowsUpInTheModelWithItsReason() async {
        let net = FakeNetwork()
        net.phones["10.0.0.5"] = FakePhone(hostID: "HOST-OTHER", name: "Unpaired", level: 50)   // rejects our record
        net.announcements = [announcement("a", host: "10.0.0.5", pairedWith: ["HOST-PHONE"])]
        let diagnostics = DeviceDiagnostics()
        let source = makeSource(net, records: ["UDID-PHONE": phoneRecord], diagnostics: diagnostics)
        let model = BatteryModel(sources: [source], clock: FixedClock(now: t0), diagnostics: diagnostics)
        await model.refresh()
        let known = model.knownDevices
        XCTAssertEqual(known.map(\.id), ["device.UDID-PHONE"])
        XCTAssertEqual(known.first?.neverRead, true)
        XCTAssertEqual(known.first?.lastFailure?.reason, .notPaired)
        XCTAssertTrue(model.panelState.groups.isEmpty)
    }

    func testLogTagIsOnlyTheLastFourCharactersAndNeverCarriesARefusalPayload() {
        XCTAssertEqual(JuicyLog.tag("0000-SECRET-UDID-AB12"), "AB12")
        XCTAssertEqual(DeviceFailureReason.refused("PasswordProtected").logName, "refused")
    }

    func testDeviceThatDoesNotAnswerDoesNotBlockOrSlowTheOthers() async {
        let net = standardNetwork()
        net.hanging = ["10.0.0.5"]
        var timings = WiFiTimings()
        timings.read = 0.4
        let source = makeSource(net, timings: timings)
        let start = Date()
        let readings = await source.readings(at: t0)
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertEqual(readings.map(\.sourceID), ["device.UDID-PAD"])
        XCTAssertLessThan(elapsed, 3, "bounded by the per-device timeout, not by the hanging device")
    }

    /// Two unresponsive devices must cost one timeout together, not one each: they are read concurrently.
    func testUnresponsiveDevicesAreWaitedForConcurrentlyNotOneAfterAnother() async {
        let net = standardNetwork()
        net.hanging = ["10.0.0.5", "10.0.0.6"]
        var timings = WiFiTimings()
        timings.read = 0.5
        let start = Date()
        let readings = await makeSource(net, timings: timings).readings(at: t0)
        XCTAssertEqual(readings, [])
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5 + 0.35, "one timeout in total, not one per device")
    }

    /// A device that answers is emitted at once, while another announced device is still blocked.
    func testAnsweringDeviceIsEmittedWhileAnotherIsStillBlocked() async {
        let net = standardNetwork()
        net.hold("10.0.0.5")                                // the phone is blocked until the test says so
        let (stream, cont) = AsyncStream<[Reading]>.makeStream()
        let seen = StreamReader(stream)
        let source = makeSource(net)
        let sweep = Task { await source.readings(at: t0) { cont.yield($0) } }

        let first = await seen.next()
        XCTAssertEqual(first?.map(\.sourceID), ["device.UDID-PAD"], "the iPad is out while the phone is still blocked")

        net.release("10.0.0.5")
        let second = await seen.next()
        XCTAssertEqual(second?.map(\.sourceID), ["device.UDID-PHONE"])
        await sweep.value
    }

    /// The same holds for the direct attempt at a silent device: it is not queued behind a blocked one.
    func testDirectRetryResultIsEmittedWhileAnAnnouncedDeviceIsStillBlocked() async {
        let net = standardNetwork()
        let source = makeSource(net)
        _ = await source.readings(at: t0)                   // learns both addresses
        net.announcements = [announcement("a", host: "10.0.0.6", pairedWith: ["HOST-PAD"])]   // phone went quiet
        net.hold("10.0.0.6")                                // the announced iPad is blocked
        let (stream, cont) = AsyncStream<[Reading]>.makeStream()
        let seen = StreamReader(stream)
        let sweep = Task { await source.readings(at: t0) { cont.yield($0) } }

        let first = await seen.next()
        XCTAssertEqual(first?.map(\.sourceID), ["device.UDID-PHONE"], "the silent phone's direct read is out first")
        net.release("10.0.0.6")
        let second = await seen.next()
        XCTAssertEqual(second?.map(\.sourceID), ["device.UDID-PAD"])
        await sweep.value
    }

    func testSilentDeviceIsRetriedOnceAtItsLastKnownAddress() async {
        let net = standardNetwork()
        let source = makeSource(net)
        _ = await source.readings(at: t0)                   // learns both addresses

        net.announcements = [announcement("a", host: "10.0.0.6", pairedWith: ["HOST-PAD"])]   // phone went quiet
        net.phones["10.0.0.5"] = FakePhone(hostID: "HOST-PHONE", name: "Test Phone", level: 59)
        let readings = await source.readings(at: t0)
        let byID = Dictionary(uniqueKeysWithValues: readings.map { ($0.sourceID, $0) })
        XCTAssertEqual(byID["device.UDID-PHONE"]?.level, 59, "read via its remembered address")
        XCTAssertEqual(net.connectedHosts.filter { $0 == "10.0.0.5" }.count, 2, "first sweep + exactly one direct attempt")
    }

    /// The direct attempt is for devices that did not announce. An announced device that fails is not
    /// tried again; a silent one still is, in the same sweep.
    func testAnnouncedDeviceThatFailsIsNotRetriedButSilentOneIs() async {
        let net = standardNetwork()
        let source = makeSource(net)
        _ = await source.readings(at: t0)                   // learns both addresses
        net.connectedHosts.removeAll()

        // Phone announces but its session fails now; the iPad went quiet but is still reachable.
        net.announcements = [announcement("a", host: "10.0.0.5", pairedWith: ["HOST-PHONE"])]
        net.phones["10.0.0.5"] = FakePhone(hostID: "HOST-OTHER", name: "Test Phone", level: 1)
        let readings = await source.readings(at: t0)

        XCTAssertEqual(readings.map(\.sourceID), ["device.UDID-PAD"], "silent iPad read at its remembered address")
        XCTAssertEqual(net.connectedHosts.filter { $0 == "10.0.0.5" }.count, 1, "announced phone: one attempt, no direct retry")
        XCTAssertEqual(net.connectedHosts.filter { $0 == "10.0.0.6" }.count, 1, "silent iPad: exactly one direct attempt")
    }

    func testSilentDeviceThatStillDoesNotAnswerIsJustMissing() async {
        let net = standardNetwork()
        let source = makeSource(net)
        _ = await source.readings(at: t0)
        net.announcements = [announcement("a", host: "10.0.0.6", pairedWith: ["HOST-PAD"])]
        net.phones["10.0.0.5"] = nil                          // asleep: connection fails
        let readings = await source.readings(at: t0)
        XCTAssertEqual(readings.map(\.sourceID), ["device.UDID-PAD"])
    }

    func testNeverSeenDeviceIsNotProbedBlindly() async {
        let net = FakeNetwork()
        net.phones["10.0.0.5"] = FakePhone(hostID: "HOST-PHONE", name: "Test Phone", level: 61)
        let readings = await makeSource(net).readings(at: t0)   // nothing announced, nothing remembered
        XCTAssertEqual(readings, [])
        XCTAssertEqual(net.connectedHosts, [])
    }

    func testAnotherDeviceAtARememberedAddressIsNeverMisread() async {
        let net = standardNetwork()
        let source = makeSource(net)
        _ = await source.readings(at: t0)
        net.announcements = []
        net.phones["10.0.0.5"] = FakePhone(hostID: "HOST-PAD", name: "Test Pad", level: 5)   // address now used by the iPad
        net.phones["10.0.0.6"] = nil
        let readings = await source.readings(at: t0)
        XCTAssertEqual(readings, [], "the phone's record is refused by whoever sits at its old address")
    }

    func testNoKnownDevicesMeansNoBrowseResults() async {
        let net = standardNetwork()
        let readings = await makeSource(net, records: [:]).readings(at: t0)
        XCTAssertEqual(readings, [])
        XCTAssertEqual(net.connectedHosts, [])
    }
}
