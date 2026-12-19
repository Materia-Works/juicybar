import AppKit
import SwiftUI
import JuicyCore

/// Opens the Add-device wizard window (from the panel, or by itself for a never-seen device) and
/// watches the cable for such devices. One window at a time; closing it cancels the wizard.
@MainActor
final class AddDeviceCoordinator: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var model: AddDeviceModel?
    private var watcher: NewDeviceWatcher?
    /// Asked before a cabled never-seen device opens the wizard by itself (false while Welcome is open).
    var canAutoOpen: () -> Bool = { true }

    /// Starts watching the cable: a never-seen iPhone/iPad opens the wizard.
    func startWatching() {
        let watcher = NewDeviceWatcher { [weak self] device in
            Task { @MainActor in
                guard self?.canAutoOpen() ?? false else { return }
                self?.show(preferring: device.udid)
            }
        }
        self.watcher = watcher
        watcher.start()
    }

    func show(preferring udid: String? = nil) {
        if let window, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let model = AddDeviceModel()
        model.onClose = { [weak self] in self?.window?.close() }
        let host = NSHostingController(rootView: AddDeviceView(model: model))
        let window = NSWindow(contentViewController: host)
        window.title = String(localized: "wizard.title", table: "AddDevice")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        self.model = model
        self.window = window
        model.start(preferring: udid)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        model?.cancel()
        model = nil
        window = nil
    }
}
