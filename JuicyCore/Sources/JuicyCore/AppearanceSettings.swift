import Foundation
import Combine

/// String-valued preferences store (kept apart from `SettingsStore` so existing stores are untouched).
public protocol StringSettingsStore: AnyObject {
    func string(forKey key: String) -> String?
    func set(_ value: String, forKey key: String)
}

extension UserDefaults: StringSettingsStore {
    public func set(_ value: String, forKey key: String) { set(value as Any, forKey: key) }
}

public enum ThemeChoice: String, CaseIterable, Sendable { case light, dark, auto }

public enum IndicatorStyle: String, CaseIterable, Sendable { case bars, rings }

public enum Density: String, CaseIterable, Sendable {
    case normal, compact
    /// Compact hides the second line (charging state / last reading) under the name.
    public var showsSubtitle: Bool { self == .normal }
}

/// The 6 accent swatches of the mockup's Aspetto screen. Plain values, so a widget target can reuse them.
/// Status colours (green/amber/red) are deliberately not part of this.
public enum AccentPalette: String, CaseIterable, Sendable {
    case iris, citrus, lime, berry, ocean, graphite

    /// Names as in the mockup (Italian; the app localises them by key `accent.<rawValue>`).
    public var italianName: String {
        switch self {
        case .iris: return "Iris"
        case .citrus: return "Agrumi"
        case .lime: return "Lime"
        case .berry: return "Frutti di bosco"
        case .ocean: return "Oceano"
        case .graphite: return "Grafite"
        }
    }

    /// Name of the alternate app icon in the asset catalog; nil for iris, the bundled default icon.
    public var appIconName: String? { self == .iris ? nil : "AppIcon-\(rawValue)" }

    /// Swatch gradient start/end (0xRRGGBB), from the mockup swatches.
    public var gradient: (start: UInt32, end: UInt32) {
        switch self {
        case .iris: return (0x8a63ff, 0x4f7dff)
        case .citrus: return (0xffb347, 0xec5a3c)
        case .lime: return (0x5ee7a0, 0x0e8f9f)
        case .berry: return (0xff7eb3, 0x9b4dff)
        case .ocean: return (0x4facfe, 0x00c6c2)
        case .graphite: return (0x6e6e78, 0x2c2c33)
        }
    }

    /// Solid accent (0xRRGGBB). Iris is the mockup's --acc light/dark; citrus, lime and berry are its
    /// `.acc-*` overrides (same in both themes); ocean has no mockup override: mid-point of its swatch;
    /// graphite (the app-icon palette of the mockup) is a dark grey in light mode, a light grey in dark mode.
    public func solid(dark: Bool) -> UInt32 {
        switch self {
        case .iris: return dark ? 0x8f82ff : 0x6b5bff
        case .citrus: return 0xf08a24
        case .lime: return 0x12a37a
        case .berry: return 0xd6408f
        case .ocean: return 0x1a9be0
        case .graphite: return dark ? 0xa8a8b4 : 0x4a4a54
        }
    }
}

/// Theme, accent, indicator style and density. Persisted on every change; a missing or unrecognised
/// stored value falls back to the default.
public final class AppearanceSettings: ObservableObject {
    public static let defaultTheme = ThemeChoice.auto
    public static let defaultAccent = AccentPalette.iris
    public static let defaultIndicator = IndicatorStyle.bars
    public static let defaultDensity = Density.normal

    private let store: StringSettingsStore

    @Published public var theme: ThemeChoice { didSet { store.set(theme.rawValue, forKey: Key.theme) } }
    @Published public var accent: AccentPalette { didSet { store.set(accent.rawValue, forKey: Key.accent) } }
    @Published public var indicator: IndicatorStyle { didSet { store.set(indicator.rawValue, forKey: Key.indicator) } }
    @Published public var density: Density { didSet { store.set(density.rawValue, forKey: Key.density) } }

    public init(store: StringSettingsStore) {
        self.store = store
        theme = store.string(forKey: Key.theme).flatMap(ThemeChoice.init) ?? Self.defaultTheme
        accent = store.string(forKey: Key.accent).flatMap(AccentPalette.init) ?? Self.defaultAccent
        indicator = store.string(forKey: Key.indicator).flatMap(IndicatorStyle.init) ?? Self.defaultIndicator
        density = store.string(forKey: Key.density).flatMap(Density.init) ?? Self.defaultDensity
    }

    enum Key {
        static let theme = "appearance.theme"
        static let accent = "appearance.accent"
        static let indicator = "appearance.indicator"
        static let density = "appearance.density"
    }
}
