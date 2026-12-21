import CoreGraphics

/// Size of the menu-bar drop for a given height, keeping the artwork's aspect to the nearest whole point.
public enum MenuBarGlyphSize {
    /// The width must be whole. macOS sizes the status-item window from it, rounding to the screen's pixels: a
    /// fractional width gives a different window on 1x and 2x screens. At the edge between two such screens the
    /// window then flips from one to the other forever, and AppKit aborts the app.
    public static func fitting(_ artwork: CGSize, height: CGFloat) -> CGSize {
        let aspect = artwork.height > 0 ? artwork.width / artwork.height : 1
        return CGSize(width: max(1, (height * aspect).rounded()), height: height)
    }
}
