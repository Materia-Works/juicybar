import AppKit
import Sparkle

/// App updates through Sparkle: a daily check of the appcast (`SUFeedURL`), and the "check now" button in
/// Settings → Info. Sparkle asks before installing anything and refuses an archive not signed with our key.
@MainActor
final class Updater {
    private let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil,
                                                          userDriverDelegate: nil)

    func checkNow() { controller.checkForUpdates(nil) }
}
