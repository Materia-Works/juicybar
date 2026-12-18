import Foundation

/// Why the wizard stopped short. Each maps to a plain-language notice (`AddDeviceState.noticeKey`).
public enum AddDeviceFailure: Equatable, Sendable {
    case denied                 // the user tapped "Non autorizzare"
    case trustTimedOut          // nobody answered the prompt in time
    case cableRemoved           // unplugged before Wi-Fi was on
    case wifiBlocked            // the device refuses the Wi-Fi setting (e.g. managed by a company profile)
    case notAnswering           // Wi-Fi is on but the device did not answer after unplugging
    case serviceUnavailable     // the system device service (usbmuxd) is not reachable
    case pairingFailed          // anything else that went wrong while pairing / saving
}

public enum AddDeviceStep: Int, CaseIterable, Sendable { case cable, authorize, enableWiFi, unplug }
public enum StepStatus: Equatable, Sendable { case waiting, running, done, failed }

/// The wizard's whole logic as a pure transition function (`reduce`). The driver feeds it events; the
/// window only draws `steps`, `noticeKey`, and the buttons.
public enum AddDeviceState: Equatable, Sendable {
    case waitingForCable(noDataCable: Bool)
    case choosingDevice([DeviceIdentity])     // several cabled devices still need adding: the user picks
    case waitingForAuthorization(DeviceIdentity, needsUnlock: Bool)
    case enablingWiFi(DeviceIdentity)
    case waitingForUnplug(DeviceIdentity)
    case verifying(DeviceIdentity)
    case done(DeviceIdentity)
    case failed(AddDeviceFailure, DeviceIdentity?)
    case cancelled

    public static let initial = AddDeviceState.waitingForCable(noDataCable: false)

    public enum Event: Equatable, Sendable {
        case noCableTimeout
        case choicesOffered([DeviceIdentity])   // the cabled devices that still need the wizard
        case deviceAppeared(DeviceIdentity, alreadyAuthorized: Bool)
        case authorizationPending(needsUnlock: Bool)
        case authorizationGranted
        case authorizationDenied
        case authorizationTimedOut
        case pairingRejected              // an existing record no longer works: ask for Autorizzazione again
        case wifiEnabled
        case wifiRefused
        case cableRemoved                 // progress while waiting for unplug, a failure before that
        case wifiReadSucceeded
        case wifiReadFailed
        case serviceUnavailable
        case pairingFailed
        case retry
        case cancel
    }

    public var isFinished: Bool {
        switch self { case .done, .failed, .cancelled: return true; default: return false }
    }
    public var device: DeviceIdentity? {
        switch self {
        case .waitingForAuthorization(let d, _), .enablingWiFi(let d), .waitingForUnplug(let d),
             .verifying(let d), .done(let d): return d
        case .failed(_, let d): return d
        default: return nil
        }
    }
    public var canRetry: Bool { if case .failed = self { return true } else { return false } }

    public func reduce(_ event: Event) -> AddDeviceState {
        if event == .cancel { return isFinished ? self : .cancelled }
        switch (self, event) {
        case (.waitingForCable, .noCableTimeout):
            return .waitingForCable(noDataCable: true)
        case (.waitingForCable, .deviceAppeared(let d, let authorized)), (.choosingDevice, .deviceAppeared(let d, let authorized)):
            return authorized ? .enablingWiFi(d) : .waitingForAuthorization(d, needsUnlock: false)
        case (.waitingForCable, .choicesOffered(let list)), (.choosingDevice, .choicesOffered(let list)):
            return list.count >= 2 ? .choosingDevice(list) : .waitingForCable(noDataCable: false)

        case (.waitingForAuthorization(let d, _), .authorizationPending(let unlock)):
            return .waitingForAuthorization(d, needsUnlock: unlock)
        case (.waitingForAuthorization(let d, _), .authorizationGranted): return .enablingWiFi(d)
        case (.waitingForAuthorization(let d, _), .authorizationDenied): return .failed(.denied, d)
        case (.waitingForAuthorization(let d, _), .authorizationTimedOut): return .failed(.trustTimedOut, d)
        case (.waitingForAuthorization(let d, _), .cableRemoved): return .failed(.cableRemoved, d)

        case (.enablingWiFi(let d), .pairingRejected): return .waitingForAuthorization(d, needsUnlock: false)
        case (.enablingWiFi(let d), .wifiEnabled): return .waitingForUnplug(d)
        case (.enablingWiFi(let d), .wifiRefused): return .failed(.wifiBlocked, d)
        case (.enablingWiFi(let d), .cableRemoved): return .failed(.cableRemoved, d)

        case (.waitingForUnplug(let d), .cableRemoved): return .verifying(d)
        case (.verifying(let d), .wifiReadSucceeded): return .done(d)
        case (.verifying(let d), .wifiReadFailed): return .failed(.notAnswering, d)

        case (.failed(.notAnswering, let d?), .retry): return .verifying(d)
        case (.failed, .retry): return .initial

        case (.waitingForCable, .serviceUnavailable), (.choosingDevice, .serviceUnavailable), (.waitingForAuthorization, .serviceUnavailable),
             (.enablingWiFi, .serviceUnavailable), (.waitingForUnplug, .serviceUnavailable):
            return .failed(.serviceUnavailable, device)
        case (.waitingForCable, .pairingFailed), (.waitingForAuthorization, .pairingFailed),
             (.enablingWiFi, .pairingFailed):
            return .failed(.pairingFailed, device)
        default:
            return self      // an event that means nothing in this state
        }
    }

    // MARK: - What the window draws

    /// Status of the four steps of the mockup: cable, Autorizza, Wi-Fi on, unplug and check.
    public var steps: [StepStatus] {
        switch self {
        case .waitingForCable, .choosingDevice: return [.running, .waiting, .waiting, .waiting]
        case .waitingForAuthorization: return [.done, .running, .waiting, .waiting]
        case .enablingWiFi: return [.done, .done, .running, .waiting]
        case .waitingForUnplug, .verifying: return [.done, .done, .done, .running]
        case .done: return [.done, .done, .done, .done]
        case .cancelled: return [.waiting, .waiting, .waiting, .waiting]
        case .failed(let why, _):
            switch why {
            case .notAnswering: return [.done, .done, .done, .failed]
            case .wifiBlocked: return [.done, .done, .failed, .waiting]
            case .denied, .trustTimedOut: return [.done, .failed, .waiting, .waiting]
            case .cableRemoved, .serviceUnavailable, .pairingFailed:
                return [.failed, .waiting, .waiting, .waiting]
            }
        }
    }

    /// Localization key (table AddDevice) of the sentence under the steps, if any.
    public var noticeKey: String? {
        switch self {
        case .waitingForCable(let noData): return noData ? "wizard.notice.noDataCable" : nil
        case .choosingDevice: return "wizard.notice.choose"
        case .waitingForAuthorization(_, let unlock): return unlock ? "wizard.notice.unlock" : nil
        case .waitingForUnplug: return "wizard.notice.unplug"
        case .verifying: return "wizard.notice.verifying"
        case .done: return "wizard.notice.done"
        case .failed(let why, _): return Self.noticeKey(for: why)
        case .enablingWiFi, .cancelled: return nil
        }
    }

    public static func noticeKey(for why: AddDeviceFailure) -> String {
        switch why {
        case .denied: return "wizard.fail.denied"
        case .trustTimedOut: return "wizard.fail.trustTimeout"
        case .cableRemoved: return "wizard.fail.cableRemoved"
        case .wifiBlocked: return "wizard.fail.wifiBlocked"
        case .notAnswering: return "wizard.fail.notAnswering"
        case .serviceUnavailable: return "wizard.fail.service"
        case .pairingFailed: return "wizard.fail.pairing"
        }
    }

    /// Every key the wizard can show, so a test can prove the catalog covers them in both languages.
    public static var allKeys: [String] {
        ["wizard.notice.noDataCable", "wizard.notice.choose", "wizard.notice.unlock", "wizard.notice.unplug", "wizard.notice.verifying",
         "wizard.notice.done"]
        + [AddDeviceFailure.denied, .trustTimedOut, .cableRemoved, .wifiBlocked, .notAnswering, .serviceUnavailable,
           .pairingFailed].map(noticeKey(for:))
    }
}
