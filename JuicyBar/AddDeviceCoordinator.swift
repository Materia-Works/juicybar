import AppKit
import SwiftUI
import JuicyCore

/// Opens the Add-device wizard window (from the panel, or by itself for a never-seen device) and
/// watches the cable for such devices. One window at a time; closing it cancels the wizard.
@MainActor
final class AddDeviceCoordinator: NSObject, NSWindowDelegate {
    private let appearance: AppearanceSettings
    private var glass: GlassWindow?
    private var window: NSWindow? { glass?.window }
    private var model: AddDeviceModel?
    private var watcher: NewDeviceWatcher?
    /// Asked before a cabled never-seen device opens the wizard by itself (false while Welcome is open).
    var canAutoOpen: () -> Bool = { true }
    /// A device just added (its UDID): read it at once instead of waiting for the next sweep.
    var onDeviceAdded: (String) -> Void = { _ in }

    init(appearance: AppearanceSettings) { self.appearance = appearance }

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
        model.onDone = { [weak self] udid in self?.onDeviceAdded(udid) }
        let glass = GlassWindow(title: String(localized: "wizard.title"), appearance: appearance) {
            AddDeviceView(model: model)
        }
        glass.window.delegate = self
        glass.window.center()
        self.glass = glass
        self.model = model
        model.start(preferring: udid)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        model?.cancel()
        model = nil
        glass = nil
    }
}
