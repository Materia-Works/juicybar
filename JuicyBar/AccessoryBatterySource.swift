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

    /// Property dictionaries of every registry entry that has a battery level.
    private static func registryEntries() -> [[String: Any]] {
        var iterator: io_iterator_t = 0
        guard IORegistryCreateIterator(kIOMainPortDefault, kIOServicePlane,
                                       IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }
        var result: [[String: Any]] = []
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            guard let battery = IORegistryEntryCreateCFProperty(entry, "BatteryPercent" as CFString,
                                                                kCFAllocatorDefault, 0) else { continue }
            battery.release()
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(entry, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any] {
                result.append(dict)
            }
        }
        return result
    }
}
