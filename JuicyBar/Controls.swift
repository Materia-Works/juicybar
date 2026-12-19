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
