import AppKit

/// The JuicyBar drop shown in the menu bar (asset `MenuBarDrop`, a vector template image).
enum MenuBarGlyph {
    /// Menu-bar height of the drop, in points; the width follows the artwork's aspect.
    private static let height: CGFloat = 17

    /// Neutral state: a template image, so macOS tints it for light/dark menu bars.
    static func neutral(label: String) -> NSImage? {
        guard let image = base() else { return nil }
        image.isTemplate = true
        image.accessibilityDescription = label
        return image
    }

    /// Below-Soglia state: the same drop filled with `color` (not a template).
    static func tinted(_ color: NSColor, label: String) -> NSImage? {
        guard let base = base() else { return nil }
        let image = NSImage(size: base.size, flipped: false) { rect in
            base.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = label
        return image
    }

    private static func base() -> NSImage? {
        guard let image = NSImage(named: "MenuBarDrop")?.copy() as? NSImage else { return nil }
        let aspect = image.size.height > 0 ? image.size.width / image.size.height : 1
        image.size = NSSize(width: height * aspect, height: height)
        return image
    }
}
