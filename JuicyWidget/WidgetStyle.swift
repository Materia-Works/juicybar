import SwiftUI
import JuicyCore

/// The widgets' colours: the app's own `Theme` (compiled into this target too), so they match the panel.
struct WidgetStyle {
    private let theme: Theme

    init(_ scheme: ColorScheme) { theme = Theme(scheme) }

    var text: Color { theme.text }
    var secondary: Color { theme.text2 }
    var track: Color { theme.fill2 }
    /// Everything about a stale row is drawn in this one grey.
    var stale: Color { theme.text3 }

    func band(_ band: ColourBand) -> Color { theme.band(band) }

    /// Ring / bar colour of an item: its band, or grey when stale.
    func tint(_ item: WidgetItem) -> Color { item.isStale ? stale : band(item.band) }

    /// The panel's glass body and indigo tint. Opaque: a widget has no window blur to let through.
    var background: some View {
        ZStack {
            theme.glassBase
            theme.glass
            theme.glassTint
        }
    }
}
