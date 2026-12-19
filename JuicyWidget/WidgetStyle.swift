import SwiftUI
import JuicyCore

/// Colours for the widgets, the single place to change when the app's accent and palette (Aspetto) are
/// shared with the widget. Values mirror `JuicyBar/Theme.swift`; the widget extension cannot import the
/// app target, so they are repeated here on purpose until a shared palette exists in JuicyCore.
struct WidgetStyle {
    let dark: Bool

    private func c(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
              blue: Double(hex & 255) / 255)
    }

    var text: Color { dark ? c(0xf5f5f7) : c(0x1d1d1f) }
    var secondary: Color { dark ? c(0xa1a1a6) : c(0x6e6e73) }
    var track: Color { dark ? .white.opacity(0.12) : .black.opacity(0.07) }
    /// Everything about a stale row is drawn in this one grey.
    var stale: Color { dark ? c(0x6e6e73) : c(0xa1a1a6) }

    func band(_ band: ColourBand) -> Color {
        switch (band, dark) {
        case (.ok, false): return c(0x12b386)
        case (.warn, false): return c(0xe9a23b)
        case (.bad, false): return c(0xec5a72)
        case (.ok, true): return c(0x3ddcaa)
        case (.warn, true): return c(0xffbf5e)
        case (.bad, true): return c(0xff7b90)
        }
    }

    /// Ring / bar colour of an item: its band, or grey when stale.
    func tint(_ item: WidgetItem) -> Color { item.isStale ? stale : band(item.band) }
}
