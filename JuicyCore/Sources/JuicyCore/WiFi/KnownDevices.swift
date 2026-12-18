import Foundation

/// Where the UDIDs of this Mac's authorized Dispositivi come from.
///
/// usbmuxd hands out a pair record only for a UDID you already name, and cannot list them (the lockdown
/// folder is root-only), so the app keeps its own list of UDIDs. A UDID is an identifier, not a
/// credential: no key material is ever part of it.
public protocol KnownDeviceListing: Sendable {
    func knownUDIDs() async -> Set<String>
}

/// Keeps the UDID list between launches. Production: UserDefaults (UDIDs only).
public protocol UDIDStore: Sendable {
    func load() -> Set<String>
    func save(_ udids: Set<String>)
}

public struct UserDefaultsUDIDStore: UDIDStore, @unchecked Sendable {
    private let defaults: UserDefaults
    private let key = "wifi.knownUDIDs"
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    public func load() -> Set<String> { Set(defaults.stringArray(forKey: key) ?? []) }
    public func save(_ udids: Set<String>) { defaults.set(udids.sorted(), forKey: key) }
}

/// Union of: what we saw before (store), what usbmuxd lists now, and what Finder's Wi-Fi sync agent
/// remembers. New finds are stored. Each source is best effort; a failing one adds nothing.
public final class KnownDevices: KnownDeviceListing, @unchecked Sendable {
    private let store: UDIDStore
    private let listed: @Sendable () async -> [String]
    private let finder: @Sendable () -> [String]

    public init(store: UDIDStore, listed: @escaping @Sendable () async -> [String],
                finder: @escaping @Sendable () -> [String] = FinderDeviceRegistry.udids) {
        self.store = store
        self.listed = listed
        self.finder = finder
    }

    public static func makeDefault() -> KnownDevices {
        let usbmuxd = UsbmuxdPairRecords()
        return KnownDevices(store: UserDefaultsUDIDStore(), listed: { (try? await usbmuxd.listedUDIDs()) ?? [] })
    }

    public func knownUDIDs() async -> Set<String> {
        let stored = store.load()
        let all = stored.union(await listed()).union(finder()).filter(Self.looksLikeUDID)
        if all != stored { store.save(all) }
        return all
    }

    /// 25-char "XXXXXXXX-XXXXXXXXXXXXXXXX" (A12 and later) or 40 hex digits (older); also keeps junk
    /// out of the store.
    static func looksLikeUDID(_ s: String) -> Bool {
        let hex = s.replacingOccurrences(of: "-", with: "")
        return (hex.count == 24 || hex.count == 40) && hex.allSatisfy(\.isHexDigit)
    }
}

/// UDIDs Finder's device-sync agent has seen on this Mac: the keys of `MobileDeviceWakeupTokens` in
/// com.apple.AMPDevicesAgent. Only the KEYS are used; the values (wake-up tokens) are dropped
/// unread. Undocumented format, hence best effort: if Apple changes it this yields nothing and the
/// other sources carry on.
public enum FinderDeviceRegistry {
    public static func udids() -> [String] {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/com.apple.AMPDevicesAgent.plist")
        guard let data = try? Data(contentsOf: url) else { return [] }
        return parse(data)
    }

    static func parse(_ plist: Data) -> [String] {
        guard let root = (try? PropertyListSerialization.propertyList(from: plist, format: nil)) as? [String: Any],
              let tokens = root["MobileDeviceWakeupTokens"] as? [String: Any] else { return [] }
        return Array(tokens.keys)
    }
}
