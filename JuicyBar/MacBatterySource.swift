import Foundation
import IOKit.ps
import JuicyCore

/// Reads this Mac's internal battery from IOKit power sources.
/// A Mac without a battery (desktop) yields no Letture.
struct MacBatterySource: BatterySource {
    func readings(at now: Date) async -> [Reading] {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return [] }

        let name = Host.current().localizedName ?? "Mac"
        return list.compactMap { ps -> Reading? in
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  d[kIOPSIsPresentKey] as? Bool ?? true,
                  let current = d[kIOPSCurrentCapacityKey] as? Int,
                  let max = d[kIOPSMaxCapacityKey] as? Int, max > 0
            else { return nil }
            let level = Swift.min(100, Swift.max(0, Int((Double(current) / Double(max) * 100).rounded())))
            let charging = d[kIOPSIsChargingKey] as? Bool ?? false
            return Reading(sourceID: "mac.internal", kind: .mac, name: name, level: level,
                           isCharging: charging, timestamp: now)
        }
    }
}
