import Foundation

/// Where the UDIDs of this Mac's authorized Dispositivi come from.
///
/// usbmuxd hands out a pair record only for a UDID you already name, and cannot list them (the lockdown
/// folder is root-only), so the app keeps its own list of UDIDs. A UDID is an identifier, not a
/// credential: no key material is ever part of it.
public protocol KnownDeviceListing: Sendable {
    func knownUDIDs() async -> Set<String>
}

/// Adds a UDID to the list (a device just authorized by the Add-device wizard).
public protocol KnownDeviceRegistering: Sendable {
    func register(udid: String)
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
public final class KnownDevices: KnownDeviceListing, KnownDeviceRegistering, @unchecked Sendable {
    private let store: UDIDStore
    /// Guards load-merge-save, so a registration is never lost to a concurrent sweep.
    private let lock = NSLock()
    private let listed: @Sendable () async -> [String]
    private let finder: @Sendable () -> [String]

    public init(store: UDIDStore, listed: @escaping @Sendable () async -> [String],
                finder: @escaping @Sendable () -> [String] = FinderDeviceRegistry.udids) {
        self.store = store
        self.listed = listed
        self.finder = finder
    }

    /// The one list the whole app shares, so the wizard's registrations and the Wi-Fi sweeps see the same store.
    public static let shared: KnownDevices = {
        let usbmuxd = UsbmuxdPairRecords()
        return KnownDevices(store: UserDefaultsUDIDStore(), listed: { (try? await usbmuxd.listedUDIDs()) ?? [] })
    }()

    public static func makeDefault() -> KnownDevices { shared }

    public func knownUDIDs() async -> Set<String> {
        let found = Set(await listed()).union(finder())
        return lock.withLock {
            let stored = store.load()
            let all = stored.union(found).filter(Self.looksLikeUDID)
            if all != stored { store.save(all) }
            return all
        }
    }

    public func register(udid: String) {
        guard Self.looksLikeUDID(udid) else { return }
        lock.withLock {
            let stored = store.load()
            if !stored.contains(udid) { store.save(stored.union([udid])) }
        }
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
