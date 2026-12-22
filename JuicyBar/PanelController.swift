import AppKit
import SwiftUI
import Combine
import JuicyCore

/// Borderless, non-activating panel that can still take key focus (so it can lose it).
final class GlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Glass chrome over the system blur: the mockup's glass body at `Theme.glassCoverage`, then the indigo
/// gradient tint and a 1 px inner stroke, radius 30.
struct GlassBackground: View {
    var cornerRadius: CGFloat = 30
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var appearance: AppearanceSettings
    var body: some View {
        let theme = Theme(scheme, accent: appearance.accent)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            ZStack {
                shape.fill(theme.glassBase)
                shape.fill(theme.glass)
            }
            .compositingGroup()
            .opacity(Theme.glassCoverage)
            shape.fill(theme.glassTint)
            shape.strokeBorder(theme.glassLine, lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

/// The panel's SwiftUI root: glass inside, `AppearanceSettings` injected OUTSIDE it (after `.background`),
/// because `GlassBackground` reads it. Shared by the panel and the developer snapshots.
struct PanelRoot: View {
    let model: PanelViewModel
    let appearance: AppearanceSettings
    var body: some View {
        PanelView(model: model)
            .background(GlassBackground())
            .environmentObject(appearance)
    }
}

@MainActor
final class PanelController {
    private let panel: GlassPanel
    private let hosting: NSHostingView<AnyView>
    private var clickMonitor: Any?
    private var closedAt = Date.distantPast
    /// Called each time the panel appears.
    var onShow: () -> Void = {}

    private var appearanceSub: AnyCancellable?
    private var contentSub: AnyCancellable?
    /// Top edge and status-item centre the open panel hangs from, so a resize grows it downwards only.
    private var anchor: (top: CGFloat, midX: CGFloat)?

    init(viewModel: PanelViewModel, appearance: AppearanceSettings) {
        hosting = NSHostingView(rootView: AnyView(PanelRoot(model: viewModel, appearance: appearance)))
        hosting.sizingOptions = [.intrinsicContentSize]

        let effect = NSVisualEffectView()
        effect.material = .hudWindow
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 30
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true

        panel = GlassPanel(contentRect: NSRect(x: 0, y: 0, width: 352, height: 200),
                           styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isReleasedWhenClosed = false
        panel.contentView = effect

        hosting.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: effect.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])

        // Theme applies live; auto (nil) follows the system.
        appearanceSub = appearance.$theme.sink { [weak panel] in panel?.appearance = $0.nsAppearance }
        // Rows arrive while the panel is open (each source publishes as it answers) and Aspetto can change
        // the density: refit after SwiftUI has applied the change (`objectWillChange` fires before it).
        contentSub = viewModel.objectWillChange.merge(with: appearance.objectWillChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.fitToContent() } }

        NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: panel, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.close() } }
    }

    var isVisible: Bool { panel.isVisible }

    func toggle(below button: NSStatusBarButton) {
        if panel.isVisible { close(); return }
        // A click on the status item first makes the panel lose focus (closing it); don't reopen.
        if Date().timeIntervalSince(closedAt) < 0.25 { return }
        show(below: button)
    }

    func show(below button: NSStatusBarButton) {
        guard let window = button.window else { return }
        let item = window.convertToScreen(button.convert(button.bounds, to: nil))
        anchor = (top: item.minY - 8, midX: item.midX)
        place(on: window.screen)
        panel.makeKeyAndOrderFront(nil)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        onShow()
    }

    /// Sizes the panel to its content, hanging from `anchor`, kept inside the screen horizontally.
    private func place(on screen: NSScreen?) {
        guard let anchor else { return }
        let size = hosting.fittingSize
        var x = anchor.midX - size.width / 2
        if let screen {
            x = min(max(x, screen.visibleFrame.minX + 8), screen.visibleFrame.maxX - size.width - 8)
        }
        panel.setFrame(NSRect(x: x, y: anchor.top - size.height, width: size.width, height: size.height),
                       display: true)
    }

    private func fitToContent() {
        guard panel.isVisible, hosting.fittingSize != panel.frame.size else { return }
        place(on: panel.screen)
    }

    func close() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        closedAt = Date()
        if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
    }
}
