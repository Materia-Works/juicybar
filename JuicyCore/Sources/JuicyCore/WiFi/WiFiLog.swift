import Foundation
import os

/// Logging for the Wi-Fi path. Hard rule: nothing that identifies a person, device or network ever reaches
/// the log: no pair-record content, keys, certificates, full UDIDs, names or addresses. Only counts, failure
/// kinds and a 4-character id suffix (marked private) are logged.
public enum JuicyLog {
    public static let wifi = Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.vahn84.juicybar", category: "wifi")

    /// The last 4 characters of a device id: enough to tell two devices apart in a log, never the id.
    public static func tag(_ id: String) -> String { String(id.suffix(4)) }
}
