import SwiftUI
import AppKit
import JuicyCore

/// Visual tokens from docs/mockup/index.html (light/dark variables).
struct Theme {
    let dark: Bool
    let palette: AccentPalette

    init(_ scheme: ColorScheme, accent: AccentPalette = AppearanceSettings.defaultAccent) {
        dark = scheme == .dark
        palette = accent
    }

    /// The user's accent colour. Never used for the status bands below.
    var accent: Color { c(palette.solid(dark: dark)) }
    var accentGradient: LinearGradient {
        let g = palette.gradient
        return LinearGradient(colors: [c(g.start), c(g.end)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private func c(_ hex: UInt32, _ a: Double = 1) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
              blue: Double(hex & 255) / 255, opacity: a)
    }

    var text: Color { dark ? c(0xf5f5f7) : c(0x1d1d1f) }
    var text2: Color { dark ? c(0xa1a1a6) : c(0x6e6e73) }
    var text3: Color { dark ? c(0x6e6e73) : c(0xa1a1a6) }
    var sep: Color { dark ? .white.opacity(0.09) : .black.opacity(0.08) }
    var fill: Color { dark ? .white.opacity(0.07) : .black.opacity(0.045) }
    var fill2: Color { dark ? .white.opacity(0.12) : .black.opacity(0.07) }
    var hover: Color { dark ? .white.opacity(0.06) : .black.opacity(0.05) }
    var tile: Color { dark ? .white.opacity(0.07) : .white.opacity(0.55) }
    var tileLine: Color { dark ? .white.opacity(0.13) : .black.opacity(0.06) }
    var glassLine: Color { dark ? .white.opacity(0.16) : .white.opacity(0.7) }
    /// Mockup `.btn.pri` shadow and the selected-segment shadow tint.
    var accentShadow: Color { accent.opacity(0.40) }
    /// The glass body: the mockup's `--glass` (dark rgba(28,28,34,.62), light rgba(250,250,255,.58)) laid over
    /// the backdrop the snapshots were approved on. Drawn by `GlassBackground` at `glassCoverage`, so every
    /// window looks like the mockup whatever the desktop is, with only a hint of the system blur showing through.
    var glassBase: Color { dark ? Color(.sRGB, red: 0.10, green: 0.09, blue: 0.14) : Color(.sRGB, red: 0.90, green: 0.88, blue: 0.95) }
    var glass: Color { dark ? c(0x1c1c22, 0.62) : c(0xfafaff, 0.58) }
    /// How much of the window the glass body covers; the rest is the system blur.
    static let glassCoverage = 0.9
    var glassTint: LinearGradient {
        let (a, b) = dark ? (c(0x4f5cd6, 0.30), c(0x1a738c, 0.14))
                          : (c(0x6b5bff, 0.16), c(0x1a738c, 0.06))
        return LinearGradient(colors: [a, b], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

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
}

extension ThemeChoice {
    /// nil = follow the system ("Automatico").
    var nsAppearance: NSAppearance? {
        switch self {
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        case .auto: return nil
        }
    }
}
