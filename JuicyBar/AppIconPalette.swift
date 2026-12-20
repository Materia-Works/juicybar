import AppKit
import os
import JuicyCore

/// Makes the running app's icon (Dock, app switcher, About panel) follow the accent palette.
@MainActor
enum AppIconPalette {
    private static let log = Logger(subsystem: "com.vahn84.juicybar", category: "icon")

    /// Iris is the bundled icon (setting nil restores it, with the system's dark and tinted styles);
    /// the other palettes are alternate icons compiled into the asset catalog.
    static func apply(_ palette: AccentPalette) {
        guard let name = palette.appIconName else {
            NSApp.applicationIconImage = nil
            return
        }
        guard let image = NSImage(named: name) else {
            log.error("alternate app icon \(name, privacy: .public) not found; keeping the current icon")
            return
        }
        NSApp.applicationIconImage = image
    }
}
