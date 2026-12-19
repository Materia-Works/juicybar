import AppKit
import SwiftUI

/// Draws a SwiftUI tree into a PNG through an NSHostingView in a window that is never shown.
/// (`ImageRenderer` cannot draw AppKit-backed controls such as sliders; a hosting view can.)
@MainActor
enum Render {
    static let scale = 2

    static func png<V: View>(_ root: V, dark: Bool, to url: URL) throws {
        let hosting = NSHostingView(rootView: root.environment(\.colorScheme, dark ? .dark : .light))
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        hosting.appearance = appearance
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: .borderless,
                              backing: .buffered, defer: false)
        window.appearance = appearance
        window.contentView = hosting
        let size = hosting.fittingSize
        window.setContentSize(size)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))   // let SwiftUI settle (onAppear, focus, layout)
        hosting.layoutSubtreeIfNeeded()

        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
                                         pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { throw RenderError.bitmap }
        rep.size = size
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw RenderError.encode }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    enum RenderError: Error { case bitmap, encode }
}
