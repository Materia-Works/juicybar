import Foundation
import Security
import JuicyCore

/// Keeps the Prova start date and the Licenza in the login keychain, so reinstalling the app does not lose them.
final class KeychainLicenseStore: LicenseStore {
    struct Failure: Error { let status: OSStatus }

    // Debug builds have another signature: sharing the item would make macOS ask for the keychain password.
    #if DEBUG
    private static let service = "com.vahn84.juicybar.license.debug"
    #else
    private static let service = "com.vahn84.juicybar.license"
    #endif

    private let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: "JuicyBar"]

    func load() throws -> LicenseRecord? {
        var result: CFTypeRef?
        let query = item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw logged(status, "read") }
        return try JSONDecoder().decode(LicenseRecord.self, from: data)
    }

    func save(_ record: LicenseRecord) throws {
        let data = try JSONEncoder().encode(record)
        var status = SecItemUpdate(item as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(item.merging([kSecValueData: data, kSecAttrLabel: "JuicyBar"]) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw logged(status, "save") }
    }

    private func logged(_ status: OSStatus, _ what: String) -> Failure {
        NSLog("JuicyBar: keychain \(what) failed (\(status))")
        return Failure(status: status)
    }
}
