import Foundation
import Combine

/// Where the device preferences live as one blob. `UserDefaults` in the app, a dictionary in tests.
public protocol PreferenceDataStore: AnyObject {
    func data(forKey key: String) -> Data?
    func set(_ data: Data?, forKey key: String)
}

extension UserDefaults: PreferenceDataStore {
    public func data(forKey key: String) -> Data? { object(forKey: key) as? Data }
    public func set(_ data: Data?, forKey key: String) { set(data as Any?, forKey: key) }
}

/// The user's per-Dispositivo choices: a custom name and a hidden flag, both keyed by the stable
/// sourceID. Only ids, names and flags are stored here, never anything from a pair record.
/// Safe to read from any thread; changes announce themselves for SwiftUI (`objectWillChange`) and
/// for the app (`didChange`, sent after the change is stored).
public final class DevicePreferences: ObservableObject, @unchecked Sendable {
    private struct Stored: Codable { var names: [String: String] = [:]; var hidden: [String] = [] }

    private let store: PreferenceDataStore?
    private let lock = NSLock()
    private var names: [String: String]
    private var hidden: Set<String>

    public let didChange = PassthroughSubject<Void, Never>()

    /// `store: nil` keeps the choices in memory only.
    public init(store: PreferenceDataStore? = nil) {
        self.store = store
        let stored = store?.data(forKey: Key.devices).flatMap { try? JSONDecoder().decode(Stored.self, from: $0) }
        names = stored?.names ?? [:]
        hidden = Set(stored?.hidden ?? [])
    }

    public func customName(for id: String) -> String? { lock.withLock { names[id] } }
    public func isHidden(_ id: String) -> Bool { lock.withLock { hidden.contains(id) } }

    /// A blank name, or one equal to the device's own, clears the custom name.
    public func setName(_ name: String, for id: String, original: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        mutate { trimmed.isEmpty || trimmed == original ? names.removeValue(forKey: id) != nil
                                                        : names.updateValue(trimmed, forKey: id) != trimmed }
    }

    public func setHidden(_ isHidden: Bool, for id: String) {
        mutate { isHidden ? hidden.insert(id).inserted : hidden.remove(id) != nil }
    }

    private func mutate(_ change: () -> Bool) {
        objectWillChange.send()
        let changed: Bool = lock.withLock {
            let c = change()
            if c, let store, let data = try? JSONEncoder().encode(Stored(names: names, hidden: hidden.sorted())) {
                store.set(data, forKey: Key.devices)
            }
            return c
        }
        if changed { didChange.send() }
    }

    enum Key { static let devices = "settings.devices" }
}
