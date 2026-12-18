import Foundation

/// Production `WiFiVerifying`: one Wi-Fi sweep (Bonjour browse, lockdown over the network) restricted to
/// the one UDID, using the same reader as the panel, so "the wizard says it works" means "the panel will show it".
public struct WiFiVerifier: WiFiVerifying {
    private let makeSource: @Sendable (Set<String>) -> BatterySource

    public init() {
        makeSource = { udids in
            WiFiDeviceSource(browser: BonjourMobdevBrowser(), connector: SocketLockdownConnector(),
                             records: UsbmuxdPairRecords(), known: FixedKnownDevices(udids))
        }
    }

    /// For tests and previews: any source standing in for the Wi-Fi reader.
    public init(source: @escaping @Sendable (Set<String>) -> BatterySource) { makeSource = source }

    public func answers(udid: String) async -> Bool {
        let readings = await makeSource([udid]).readings(at: Date())
        return readings.contains { $0.sourceID == "device.\(udid)" }
    }
}

struct FixedKnownDevices: KnownDeviceListing {
    let udids: Set<String>
    init(_ udids: Set<String>) { self.udids = udids }
    func knownUDIDs() async -> Set<String> { udids }
}
