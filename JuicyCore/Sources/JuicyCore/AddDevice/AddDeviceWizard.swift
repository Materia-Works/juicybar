import Foundation

/// Proves a device answers over Wi-Fi. Production: a real Wi-Fi sweep restricted to that UDID.
public protocol WiFiVerifying: Sendable {
    func answers(udid: String) async -> Bool
}

public struct AddDeviceTimings: Sendable {
    public var poll: TimeInterval = 1                 // cable / unplug polling, and Pair retry cadence
    public var noCableHint: TimeInterval = 10         // nothing on USB after this long: probably no data cable
    public var trustTimeout: TimeInterval = 90        // how long the user has to tap "Autorizza"
    public var lockdownTotal: TimeInterval = 120      // bound for one lockdown conversation
    public var enableTotal: TimeInterval = 15
    public var verifyWindow: TimeInterval = 45        // Wi-Fi checks, repeated, after unplugging
    public var verifyPause: TimeInterval = 3
    public init() {}
}

/// Runs the Add-device wizard against the real world (usbmuxd, the device, Wi-Fi) and reports states.
/// All decisions are `AddDeviceState.reduce`; this class only turns observations into events.
///
/// Invariants: state changes are serialized and every change is announced through `onChange` in order;
/// cancelling stops all polling and closes the open lockdown channel; no pair record material is
/// kept past the call that needs it (it goes to usbmuxd's store and is dropped).
public final class AddDeviceWizard: @unchecked Sendable {
    private let usb: USBDeviceService
    private let known: KnownDeviceRegistering
    private let verifier: WiFiVerifying
    private let timings: AddDeviceTimings
    private let lock = NSRecursiveLock()
    private var current = AddDeviceState.initial
    private var task: Task<Void, Never>?
    private var preferredUDID: String?
    private var chosenUDID: String?

    /// Called, in order, with every new state (on an arbitrary thread).
    public var onChange: (@Sendable (AddDeviceState) -> Void)?

    public init(usb: USBDeviceService, known: KnownDeviceRegistering, verifier: WiFiVerifying,
                timings: AddDeviceTimings = AddDeviceTimings()) {
        self.usb = usb; self.known = known; self.verifier = verifier; self.timings = timings
    }

    public static func makeDefault() -> AddDeviceWizard {
        AddDeviceWizard(usb: UsbmuxdDevices(), known: KnownDevices.shared, verifier: WiFiVerifier())
    }

    public var state: AddDeviceState { lock.withLock { current } }

    /// Begins at "waiting for cable". `udid` pins the wizard to the device that triggered it.
    public func start(preferring udid: String? = nil) {
        lock.withLock { preferredUDID = udid; chosenUDID = nil }
        run { [self] in await flow() }
    }

    /// "Riprova": verification again if the device just did not answer; otherwise from the top.
    public func retry() {
        let before = state
        apply(.retry)
        guard state != before else { return }
        run { [self] in
            if case .verifying(let d) = state { await verify(d) } else { await flow() }
        }
    }

    /// The user picked one of the devices offered in `.choosingDevice`.
    public func choose(udid: String) {
        lock.withLock { if case .choosingDevice(let list) = current, list.contains(where: { $0.udid == udid }) { chosenUDID = udid } }
    }

    public func cancel() {
        apply(.cancel)
        lock.withLock { task?.cancel() }
    }

    private func run(_ body: @escaping @Sendable () async -> Void) {
        lock.withLock {
            task?.cancel()
            task = Task { await body() }
        }
    }

    @discardableResult
    private func apply(_ event: AddDeviceState.Event) -> AddDeviceState {
        lock.withLock {
            let next = current.reduce(event)
            if next != current { current = next; onChange?(next) }
            return current
        }
    }

    private var stopped: Bool { Task.isCancelled || state == .cancelled }

    private func pause(_ seconds: TimeInterval) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    // MARK: - The flow

    private func flow() async {
        do {
            guard let device = try await waitForCable() else { return }
            var channel: LockdownChannel? = try await usb.openLockdown(to: device, total: timings.lockdownTotal)
            defer { channel?.close() }
            let intro = try await LockdownPairing.introduce(over: channel!, udid: device.udid)

            var record = try await usb.pairRecord(forUDID: device.udid)
            apply(.deviceAppeared(intro.identity, alreadyAuthorized: record != nil))

            var repaired = false
            while true {
                if record == nil {
                    let pairing: LockdownChannel
                    if let open = channel { pairing = open }
                    else { pairing = try await usb.openLockdown(to: device, total: timings.lockdownTotal) }
                    channel = pairing
                    guard let new = try await authorize(device, intro, pairing) else { return }
                    try await usb.savePairRecord(new, for: device)      // the only persistence: Apple's store
                    record = new.record
                    apply(.authorizationGranted)
                }
                guard let current = record, !stopped else { return }
                known.register(udid: device.udid)

                channel?.close()
                let session = try await usb.openLockdown(to: device, total: timings.enableTotal)
                channel = session
                do {
                    try await LockdownPairing.enableWiFi(over: session, record: current)
                    break
                } catch LockdownError.notPaired where !repaired {
                    // The Mac holds a record the device no longer honours: ask for Autorizzazione again.
                    repaired = true
                    apply(.pairingRejected)
                    record = nil
                    channel?.close(); channel = nil
                }
            }
            apply(.wifiEnabled)
            channel?.close()
            await waitForUnplug(device)
            if !stopped { await verify(intro.identity) }
        } catch is CancellationError {
            return
        } catch {
            if !stopped { await fail(error) }
        }
    }

    /// What a cabled device is to the wizard: worth adding, or to be left alone.
    private enum Verdict { case candidate(DeviceIdentity), leaveAlone, unknown }

    /// Read-only look: unpaired, or paired with Wi-Fi access still off (or a record the device refuses), is a
    /// candidate. A device already set up (the owner's everyday phone on its charger) is left alone.
    private func classify(_ device: AttachedDevice) async -> Verdict {
        do {
            let channel = try await usb.openLockdown(to: device, total: timings.enableTotal)
            defer { channel.close() }
            let identity = try await LockdownPairing.introduce(over: channel, udid: device.udid).identity
            guard let record = try await usb.pairRecord(forUDID: device.udid) else { return .candidate(identity) }
            do {
                return try await LockdownPairing.wifiConnectionsEnabled(over: channel, record: record)
                    ? .leaveAlone : .candidate(identity)
            } catch LockdownError.notPaired { return .candidate(identity) }
        } catch { return .unknown }
    }

    /// The device to work on. With a preferred UDID: exactly that one, and no other is ever taken in its
    /// place. Without: the only cabled device that still needs adding, or the user's pick among several.
    private func waitForCable() async throws -> AttachedDevice? {
        let start = Date()
        var hinted = false
        var verdicts: [Int: Verdict] = [:]          // by usbmuxd device id; forgotten when unplugged
        while !stopped {
            let devices = try await usb.attachedDevices()
            if let want = lock.withLock({ preferredUDID }) {
                if let d = devices.first(where: { $0.udid == want }) { return d }
            } else {
                verdicts = verdicts.filter { id, _ in devices.contains { $0.deviceID == id } }
                var candidates: [(AttachedDevice, DeviceIdentity)] = []
                for d in devices {
                    if verdicts[d.deviceID] == nil { verdicts[d.deviceID] = await classify(d) }
                    if case .candidate(let identity)? = verdicts[d.deviceID] { candidates.append((d, identity)) }
                    if stopped { return nil }
                }
                if candidates.count == 1 { return candidates[0].0 }
                if candidates.count >= 2 {
                    apply(.choicesOffered(candidates.map(\.1)))
                    let picked = lock.withLock { () -> String? in defer { chosenUDID = nil }; return chosenUDID }
                    if let picked, let c = candidates.first(where: { $0.1.udid == picked }) { return c.0 }
                } else if case .choosingDevice = state {
                    apply(.choicesOffered([]))
                }
            }
            // A device on the cable proves the cable carries data; only an empty cable earns the hint.
            if !hinted, devices.isEmpty, Date().timeIntervalSince(start) >= timings.noCableHint {
                hinted = true
                apply(.noCableTimeout)
            }
            await pause(timings.poll)
        }
        return nil
    }

    /// Asks the device to pair until the user answers. Returns nil when the flow ended (denied, timed out,
    /// unplugged, cancelled); the state already says why.
    private func authorize(_ device: AttachedDevice, _ intro: LockdownPairing.Introduction,
                           _ channel: LockdownChannel) async throws -> NewPairRecord? {
        guard let key = intro.devicePublicKeyPEM else { apply(.pairingFailed); return nil }
        let buid = try await usb.systemBUID()
        let pending = try PendingPairing(devicePublicKeyPEM: key, systemBUID: buid, wifiMAC: intro.wifiMAC)
        let deadline = Date().addingTimeInterval(timings.trustTimeout)
        while !stopped {
            switch try await LockdownPairing.attemptPair(over: channel, pending) {
            case .paired(let escrow): return pending.completed(escrowBag: escrow)
            case .denied: apply(.authorizationDenied); return nil
            case .pending: apply(.authorizationPending(needsUnlock: false))
            case .locked: apply(.authorizationPending(needsUnlock: true))
            }
            if Date() >= deadline { apply(.authorizationTimedOut); return nil }
            await pause(timings.poll)
            if try await !usb.attachedDevices().contains(device) { apply(.cableRemoved); return nil }
        }
        return nil
    }

    /// Waits for as long as the wizard is open: whoever taps Autorizza and leaves the phone charging can
    /// unplug it minutes later and still get the Wi-Fi check.
    private func waitForUnplug(_ device: AttachedDevice) async {
        while !stopped {
            // A service hiccup is read as "still plugged in"; the next poll tells.
            if let list = try? await usb.attachedDevices(), !list.contains(where: { $0.udid == device.udid }) {
                apply(.cableRemoved)
                return
            }
            await pause(timings.poll)
        }
    }

    private func verify(_ device: DeviceIdentity) async {
        let deadline = Date().addingTimeInterval(timings.verifyWindow)
        repeat {
            if await verifier.answers(udid: device.udid) { apply(.wifiReadSucceeded); return }
            if stopped { return }
            await pause(timings.verifyPause)
        } while Date() < deadline && !stopped
        if !stopped { apply(.wifiReadFailed) }
    }

    private func fail(_ error: Error) async {
        let listing = try? await usb.attachedDevices()
        let reason = error as? LockdownError
        if listing == nil {
            apply(.serviceUnavailable)                       // the system device service itself is gone
        } else if listing?.isEmpty == true, state.isBeforeUnplug {
            apply(.cableRemoved)                             // the lockdown error is just the unplug
        } else if case .refused(let why)? = reason, Self.wifiRefusals.contains(why) {
            apply(.wifiRefused)
        } else {
            apply(.pairingFailed)
        }
    }

    private static let wifiRefusals: Set<String> = ["SetProhibited", "EnableWifiConnectionsNotApplied", "MCProtected"]
}

private extension AddDeviceState {
    var isBeforeUnplug: Bool {
        switch self { case .waitingForAuthorization, .enablingWiFi: return true; default: return false }
    }
}
