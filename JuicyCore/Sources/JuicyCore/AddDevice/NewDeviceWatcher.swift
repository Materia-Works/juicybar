import Foundation

/// Notices an iPhone/iPad that the Mac has never been authorized for, the moment it is put on a cable, so the
/// Add-device wizard can open by itself. A device that already has a pair record is not announced.
///
/// Each device is announced once per time it is plugged in: it must leave the cable before it can be
/// announced again, so cancelling the wizard does not make it pop up again every few seconds.
public final class NewDeviceWatcher: @unchecked Sendable {
    private let usb: USBDeviceService
    private let interval: TimeInterval
    private let onNewDevice: @Sendable (AttachedDevice) -> Void
    private let lock = NSLock()
    private var announced: Set<String> = []
    private var task: Task<Void, Never>?

    public init(usb: USBDeviceService = UsbmuxdDevices(), interval: TimeInterval = 3,
                onNewDevice: @escaping @Sendable (AttachedDevice) -> Void) {
        self.usb = usb; self.interval = interval; self.onNewDevice = onNewDevice
    }

    public func start() {
        lock.withLock {
            guard task == nil else { return }
            task = Task { [self] in
                while !Task.isCancelled {
                    await checkOnce()
                    try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                }
            }
        }
    }

    public func stop() { lock.withLock { task?.cancel(); task = nil } }

    /// One look at the cable. A failing service just means "nothing to announce this time".
    func checkOnce() async {
        guard let attached = try? await usb.attachedDevices() else { return }
        let present = Set(attached.map(\.udid))
        lock.withLock { announced.formIntersection(present) }     // unplugged devices may be announced again
        for device in attached {
            if lock.withLock({ announced.contains(device.udid) }) { continue }
            let record: PairRecord?
            do { record = try await usb.pairRecord(forUDID: device.udid) } catch { continue }   // retry next look
            guard record == nil else { continue }          // already authorized: not for the wizard
            lock.withLock { _ = announced.insert(device.udid) }
            onNewDevice(device)
        }
    }
}
