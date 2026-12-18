import Foundation

/// Maps the connected AirPods in `system_profiler -json SPBluetoothDataType`
/// output into Letture. UI-free and process-free: the app layer runs the command.
public enum AirPodsReading {
    /// One Lettura per connected device that reports a bud level.
    public static func readings(fromSystemProfiler data: Data, at now: Date) -> [Reading] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        let connected = sections.flatMap { $0["device_connected"] as? [[String: Any]] ?? [] }
        return connected.flatMap { entry in
            entry.compactMap { name, value -> Reading? in
                guard let props = value as? [String: Any] else { return nil }
                return reading(name: name, properties: props, at: now)
            }
        }
    }

    /// Returns nil when no bud level is reported. A part that is missing or
    /// not in 1...100 is absent, not 0. The lower of left/right becomes the
    /// Lettura level (colour band, Soglia).
    static func reading(name: String, properties p: [String: Any], at now: Date) -> Reading? {
        let parts = AirPodsParts(left: level(p["device_batteryLevelLeft"]),
                                 right: level(p["device_batteryLevelRight"]),
                                 caseLevel: level(p["device_batteryLevelCase"]))
        guard let lowest = [parts.left, parts.right].compactMap({ $0 }).min() else { return nil }
        let address = p["device_address"] as? String ?? name
        return Reading(sourceID: "airpods.\(address)", kind: .accessory, name: name,
                       level: lowest, isCharging: false, parts: parts, timestamp: now)
    }

    private static func level(_ value: Any?) -> Int? {
        let n: Int?
        if let s = value as? String { n = Int(s.trimmingCharacters(in: CharacterSet(charactersIn: "% "))) }
        else { n = (value as? NSNumber)?.intValue }
        guard let n, (1...100).contains(n) else { return nil }
        return n
    }
}
