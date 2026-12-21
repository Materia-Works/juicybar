import Foundation
import JuicyCore

/// Debug builds only: tries the end of the Prova without touching the keychain or Polar.
///   JuicyBar -previewTrialSecondsLeft 60      (0 = already over; the Licenza "VALID" unlocks it)
@MainActor
enum LicensePreview {
    static func model() -> LicenseModel? {
        #if DEBUG
        guard let left = Double(UserDefaults.standard.string(forKey: "previewTrialSecondsLeft") ?? "") else { return nil }
        let length = Double(LicenseModel.trialDays) * 86_400
        let memory = Memory(LicenseRecord(trialStart: Date().addingTimeInterval(left - length)))
        return LicenseModel(store: memory, checker: Checker(), settings: memory)
        #else
        return nil
        #endif
    }

    #if DEBUG
    private final class Memory: LicenseStore, SettingsStore {
        private var record: LicenseRecord
        private var flags: [String: Any] = [:]
        init(_ record: LicenseRecord) { self.record = record }
        func load() throws -> LicenseRecord? { record }
        func save(_ record: LicenseRecord) throws { self.record = record }
        func integer(forKey key: String) -> Int? { flags[key] as? Int }
        func bool(forKey key: String) -> Bool? { flags[key] as? Bool }
        func set(_ value: Int, forKey key: String) { flags[key] = value }
        func set(_ value: Bool, forKey key: String) { flags[key] = value }
    }

    private struct Checker: LicenseChecking {
        func check(_ key: String) async -> LicenseCheck {
            try? await Task.sleep(for: .seconds(1))
            return key == "VALID" ? .valid : .notValid
        }
    }
    #endif
}
