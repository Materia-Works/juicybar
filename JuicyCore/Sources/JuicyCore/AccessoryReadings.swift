import Foundation

/// Turns raw registry entries of Bluetooth HID peripherals into Letture.
/// Pure: the IOKit walk and the Bluetooth name lookup stay in the app.
public enum AccessoryReadings {
    /// - Parameters:
    ///   - entries: property dictionaries of registry entries (any may lack a battery).
    ///   - nameForAddress: resolves a device address to its Bluetooth name (the registry carries none).
    public static func readings(from entries: [[String: Any]],
                                nameForAddress: (String) -> String?,
                                at now: Date) -> [Reading] {
        var seen = Set<String>()
        var result: [Reading] = []
        for entry in entries {
            guard let level = entry["BatteryPercent"] as? Int, (0...100).contains(level),
                  let address = normalisedAddress(entry["DeviceAddress"] as? String ?? entry["SerialNumber"] as? String),
                  seen.insert(address).inserted
            else { continue }
            let name = [nameForAddress(address), entry["Product"] as? String]
                .compactMap { $0?.trimmingCharacters(in: .whitespaces) }
                .first { !$0.isEmpty } ?? fallbackName(for: entry)
            result.append(Reading(sourceID: "accessory.\(address)", kind: .accessory, name: name,
                                  level: level, isCharging: false,
                                  symbol: symbol(forName: name), timestamp: now))
        }
        return result
    }

    /// "02:00:5E:00:00:A1" or "02-00-5e-00-00-a1" -> "02-00-5e-00-00-a1".
    public static func normalisedAddress(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let parts = raw.lowercased().split(whereSeparator: { $0 == ":" || $0 == "-" })
        guard parts.count == 6, parts.allSatisfy({ $0.count == 2 }) else { return nil }
        return parts.joined(separator: "-")
    }

    /// SF Symbol by device type, guessed from the name; generic for anything else.
    public static func symbol(forName name: String) -> String {
        let n = name.lowercased()
        if n.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if n.contains("mouse") { return "magicmouse" }
        if n.contains("keyboard") || n.contains("tastiera") { return "keyboard" }
        return "dot.radiowaves.left.and.right"
    }

    private static func fallbackName(for entry: [String: Any]) -> String {
        entry["Manufacturer"] as? String ?? "Bluetooth"
    }
}
