import AppKit

/// The app menu macOS shows while JuicyBar has a Dock icon and is frontmost, and the Dock switch itself.
@MainActor
enum AppMenu {
    /// About, Settings… (⌘,) and Quit (⌘Q). `settings` is sent to `target`.
    static func make(target: AnyObject, settings: Selector) -> NSMenu {
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: String(localized: "menu.about"),
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let prefs = appMenu.addItem(withTitle: String(localized: "menu.settings"), action: settings, keyEquivalent: ",")
        prefs.target = target
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: String(localized: "menu.quit"),
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let root = NSMenu()
        let appItem = root.addItem(withTitle: "JuicyBar", action: nil, keyEquivalent: "")
        appItem.submenu = appMenu
        return root
    }

    /// Shows or hides the Dock icon. Switching to menu-bar-only deactivates the app, so the window
    /// the user was in (Settings) is brought back to the front.
    static func applyDockPolicy(show: Bool) {
        let policy: NSApplication.ActivationPolicy = show ? .regular : .accessory
        guard NSApp.activationPolicy() != policy else { return }
        let front = NSApp.keyWindow
        NSApp.setActivationPolicy(policy)
        if let front {
            NSApp.activate()
            front.makeKeyAndOrderFront(nil)
        }
    }
}
