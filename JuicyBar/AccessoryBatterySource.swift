import Foundation
import IOKit
import IOBluetooth
import JuicyCore

/// Reads Bluetooth HID peripherals (Magic Keyboard/Mouse/Trackpad, third-party) that publish
/// `BatteryPercent` in the IOKit registry. The registry carries no product name, so names come
/// from the paired Bluetooth device with the same address.
struct AccessoryBatterySource: BatterySource {
    func readings(at now: Date) async -> [Reading] {
        AccessoryReadings.readings(from: Self.registryEntries(),
                                   nameForAddress: { IOBluetoothDevice(addressString: $0)?.name },
                                   at: now)
    }

    /// Property dictionaries of every registry entry that has a battery level. The walk is redone if the
    /// registry changed under it (see `RegistryWalk`).
    private static func registryEntries() -> [[String: Any]] {
        var iterator: io_iterator_t = 0
        guard IORegistryCreateIterator(kIOMainPortDefault, kIOServicePlane,
                                       IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        let entries: [[String: Any]?] = RegistryWalk.collect(
            next: {
                let entry = IOIteratorNext(iterator)
                guard entry != 0 else { return nil }
                defer { IOObjectRelease(entry) }
                return .some(batteryProperties(of: entry))
            },
            isValid: { IOIteratorIsValid(iterator) != 0 },
            reset: { IOIteratorReset(iterator) })
        return entries.compactMap { $0 }
    }

    /// The entry's properties if it publishes `BatteryPercent`, else nil.
    private static func batteryProperties(of entry: io_registry_entry_t) -> [String: Any]? {
        guard let battery = IORegistryEntryCreateCFProperty(entry, "BatteryPercent" as CFString,
                                                            kCFAllocatorDefault, 0) else { return nil }
        battery.release()
        var props: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS else { return nil }
        return props?.takeRetainedValue() as? [String: Any]
    }
}
