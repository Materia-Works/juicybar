import AppKit
import SwiftUI
import Combine
import JuicyCore

/// The system blur behind a window (`.hudWindow`, behind the window): the part of the glass the app cannot draw itself.
struct VisualEffectView: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// Glass window chrome shared by Welcome and Add-device: blur, then `GlassBackground` (tint + 1 px stroke),
/// the accent as `tint`. `appearance` is injected OUTSIDE the backgrounds, so `GlassBackground` can read it.
/// `backdrop` is the blur; developer snapshots swap in a stand-in because AppKit blur cannot be drawn offscreen.
struct GlassWindowRoot<Content: View, Backdrop: View>: View {
    @ObservedObject var appearance: AppearanceSettings
    @ViewBuilder let backdrop: () -> Backdrop
    @ViewBuilder let content: () -> Content
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        content()
            .tint(Theme(scheme, accent: appearance.accent).accent)
            .background(GlassBackground(cornerRadius: 0))
            .background(backdrop())
            .environmentObject(appearance)   // after the backgrounds, so GlassBackground sees it too
            .ignoresSafeArea()
    }
}

extension GlassWindowRoot where Backdrop == VisualEffectView {
    init(appearance: AppearanceSettings, @ViewBuilder content: @escaping () -> Content) {
        self.init(appearance: appearance, backdrop: { VisualEffectView() }, content: content)
    }
}

/// A titled window with the glass chrome: transparent title bar, full-size content, the Aspetto theme applied live.
@MainActor
final class GlassWindow {
    let window: NSWindow
    private var sub: AnyCancellable?

    init<Content: View>(title: String, appearance: AppearanceSettings, @ViewBuilder content: @escaping () -> Content) {
        let root = GlassWindowRoot(appearance: appearance, content: content)
        window = NSWindow(contentViewController: NSHostingController(rootView: root))
        window.title = title
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        sub = appearance.$theme.sink { [weak window] in window?.appearance = $0.nsAppearance }
    }
}
