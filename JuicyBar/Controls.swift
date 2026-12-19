import SwiftUI

/// Mockup `.btn`: 30 pt tall, radius 12, 13 pt semibold. `.pri` is the accent gradient with a soft accent glow.
struct ThemedButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary }
    enum Size { case regular, wide, small }
    let theme: Theme
    var kind: Kind = .secondary
    var size: Size = .regular
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let radius: CGFloat = size == .small ? 9 : 12
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        configuration.label
            .font(.system(size: size == .small ? 12 : (size == .wide ? 13.5 : 13), weight: .semibold))
            .foregroundStyle(kind == .primary ? Color.white : theme.text)
            .padding(.horizontal, size == .small ? 10 : 16)
            .frame(maxWidth: size == .wide ? .infinity : nil)
            .frame(height: size == .small ? 24 : (size == .wide ? 36 : 30))
            .background {
                if kind == .primary { shape.fill(theme.accentGradient).shadow(color: theme.accentShadow, radius: 7, y: 4) }
                else { shape.fill(theme.fill2) }
            }
            .overlay(shape.fill(Color.black.opacity(configuration.isPressed ? 0.12 : 0)))
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(shape)
    }
}

extension ButtonStyle where Self == ThemedButtonStyle {
    static func themed(_ theme: Theme, _ kind: ThemedButtonStyle.Kind = .secondary,
                       size: ThemedButtonStyle.Size = .regular) -> ThemedButtonStyle {
        ThemedButtonStyle(theme: theme, kind: kind, size: size)
    }
}

/// Mockup `.toggle`: 34 x 20 pill, accent gradient when on, white knob.
struct ThemedToggleStyle: ToggleStyle {
    let theme: Theme

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule().fill(configuration.isOn ? AnyShapeStyle(theme.accentGradient) : AnyShapeStyle(theme.fill2))
                    .frame(width: 34, height: 20)
                Circle().fill(.white).frame(width: 16, height: 16).shadow(color: .black.opacity(0.25), radius: 1, y: 1)
                    .padding(2)
            }
            .animation(.easeOut(duration: 0.12), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(configuration.isOn ? "1" : "0")
        .accessibilityAddTraits(.isButton)
    }
}

extension ToggleStyle where Self == ThemedToggleStyle {
    static func themed(_ theme: Theme) -> ThemedToggleStyle { ThemedToggleStyle(theme: theme) }
}

/// Mockup `.field`: 26 pt, radius 9, a faint fill instead of the system's dark bezel; the accent outlines it while editing.
struct ThemedField: ViewModifier {
    let theme: Theme
    var focused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.system(size: 12.5)).foregroundStyle(theme.text)
            .padding(.horizontal, 9).frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.fill))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(focused ? theme.accent : .clear, lineWidth: 1.5))
    }
}

extension View {
    func themedField(_ theme: Theme, focused: Bool) -> some View { modifier(ThemedField(theme: theme, focused: focused)) }
}

/// An accent-coloured slider (the AppKit one ignores the app accent): a 6 pt track, the accent gradient up to
/// a white knob. Drag or use the accessibility increment/decrement; the value moves in whole steps.
struct ThemedSlider: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let theme: Theme
    private let knob: CGFloat = 16

    var body: some View {
        GeometryReader { geo in
            let span = max(geo.size.width - knob, 1)
            let fraction = CGFloat(value - range.lowerBound) / CGFloat(range.upperBound - range.lowerBound)
            ZStack(alignment: .leading) {
                Capsule().fill(theme.fill2).frame(height: 6)
                Capsule().fill(theme.accentGradient).frame(width: knob / 2 + span * fraction, height: 6)
                Circle().fill(.white).frame(width: knob, height: knob)
                    .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                    .offset(x: span * fraction)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                let f = min(max((g.location.x - knob / 2) / span, 0), 1)
                value = range.lowerBound + Int((f * CGFloat(range.upperBound - range.lowerBound)).rounded())
            })
        }
        .frame(height: 20)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text(verbatim: "\(value)"))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(value + 1, range.upperBound)
            case .decrement: value = max(value - 1, range.lowerBound)
            @unknown default: break
            }
        }
    }
}
