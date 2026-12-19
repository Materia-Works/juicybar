import Foundation

/// A device that has just crossed below the Soglia and deserves one notification.
public struct LowBatteryAlert: Sendable, Equatable {
    public var deviceID: String
    public var name: String
    public var level: Int
}

/// What one evaluation of the panel decided.
public struct SogliaOutcome: Sendable, Equatable {
    public var menuBar: MenuBarState
    public var notifications: [LowBatteryAlert]
}

/// The below-Soglia rules, pure and UI-free. Feed it the current `PanelState` and Soglia after every
/// update; it remembers which devices are armed.
///
/// - A device is low when its level is below the Soglia (strictly). Any low device, stale or not,
///   turns the icon red with the lowest percentage.
/// - A fresh, discharging, low device that is armed notifies once and disarms.
/// - A fresh device at or above the Soglia, or charging, re-arms.
/// - A stale reading neither notifies nor changes the armed state.
/// - The Soglia is read on every call, so changing it applies at the next evaluation: raising it past a
///   device's level is a new crossing, lowering it below the level is a re-arm.
/// - A device that disappears from the panel is forgotten (it is armed if it comes back).
public final class SogliaAlertEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var disarmed: Set<String> = []   // devices already notified for the current discharge

    public init() {}

    public func evaluate(_ state: PanelState, threshold: Int) -> SogliaOutcome {
        lock.withLock {
            let rows = state.groups.flatMap(\.rows)
            var alerts: [LowBatteryAlert] = []
            for row in rows where !row.isStale {
                if row.level >= threshold || row.isCharging {
                    disarmed.remove(row.id)
                } else if !disarmed.contains(row.id) {
                    disarmed.insert(row.id)
                    alerts.append(LowBatteryAlert(deviceID: row.id, name: row.displayName, level: row.level))
                }
            }
            let present = Set(rows.map(\.id))
            disarmed = disarmed.intersection(present)
            let lowest = rows.filter { $0.level < threshold }.map(\.level).min()
            return SogliaOutcome(menuBar: lowest.map { .low(percent: $0) } ?? .neutral, notifications: alerts)
        }
    }
}
