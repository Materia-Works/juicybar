import AppKit
import SwiftUI
import JuicyCore

/// What the PNGs can and cannot show of the glass. The window blur is an AppKit NSVisualEffectView, which
/// draws nothing offscreen. The renderer therefore puts a stand-in under the REAL glass layers: a flat fill
/// taken from the mockup's `--glass` over its `--stage` wallpaper. Tint, 1 px stroke, radii, colours, type
/// and layout are the app's own code; only the blur itself is approximated (no desktop shows through).

struct StageBackground: View {
    let dark: Bool
    private func c(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    var body: some View {
        let (base, a, b, d) = dark ? (0x1b1828, 0x3b2a6e, 0x173f66, 0x5a2c22) : (0xd9d3ea, 0xc9b6ff, 0x9fd4ff, 0xffc8a8)
        ZStack {
            c(UInt32(base))
            RadialGradient(colors: [c(UInt32(a)), .clear], center: UnitPoint(x: 0.08, y: 0), startRadius: 0, endRadius: 520)
            RadialGradient(colors: [c(UInt32(b)), .clear], center: UnitPoint(x: 0.92, y: 0.15), startRadius: 0, endRadius: 460)
            RadialGradient(colors: [c(UInt32(d)), .clear], center: UnitPoint(x: 0.5, y: 1.2), startRadius: 0, endRadius: 520)
        }
    }
}

/// Stand-in for the system blur: the mockup's `--glass` colour.
struct BlurStandIn: View {
    let dark: Bool
    var body: some View {
        (dark ? Color(.sRGB, red: 28 / 255, green: 28 / 255, blue: 34 / 255, opacity: 0.62)
              : Color(.sRGB, red: 250 / 255, green: 250 / 255, blue: 255 / 255, opacity: 0.58))
            .background(dark ? Color(.sRGB, red: 0.10, green: 0.09, blue: 0.14) : Color(.sRGB, red: 0.90, green: 0.88, blue: 0.95))
    }
}

struct TrafficLights: View {
    var body: some View {
        HStack(spacing: 8) {
            ForEach([0xFF5E57, 0xFFBD2E, 0x29C740], id: \.self) { hex in
                Circle().fill(Color(.sRGB, red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                                    blue: Double(hex & 255) / 255)).frame(width: 12, height: 12)
            }
        }
        .padding(.leading, 20).padding(.top, 18)
    }
}

enum Chrome {
    /// A window: the app's own `GlassWindowRoot` (so a missing environment object traps here too), with the stand-in blur.
    static func window<C: View>(_ appearance: AppearanceSettings, dark: Bool, size: CGSize? = nil,
                                @ViewBuilder content: @escaping () -> C) -> AnyView {
        let root = GlassWindowRoot(appearance: appearance, backdrop: { BlurStandIn(dark: dark) }) {
            Group {
                if let size { content().frame(width: size.width, height: size.height, alignment: .topLeading) } else { content() }
            }
        }
        .overlay(alignment: .topLeading) { TrafficLights() }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(dark ? 0.6 : 0.3), radius: 24, y: 12)
        return stage(root, dark: dark)
    }

    /// The menu-bar panel, wrapped exactly as `PanelController` wraps it (glass inside, environment outside).
    static func panel(_ appearance: AppearanceSettings, model: PanelViewModel, dark: Bool) -> AnyView {
        let root = PanelView(model: model)
            .background(GlassBackground())
            .background(BlurStandIn(dark: dark))
            .environmentObject(appearance)
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .shadow(color: .black.opacity(dark ? 0.6 : 0.3), radius: 24, y: 12)
        return stage(root, dark: dark)
    }

    private static func stage<V: View>(_ v: V, dark: Bool) -> AnyView {
        AnyView(v.padding(40).background(StageBackground(dark: dark)))
    }
}
