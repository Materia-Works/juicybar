import XCTest
@testable import JuicyCore

private final class MemoryStrings: StringSettingsStore {
    var values: [String: String] = [:]
    func string(forKey key: String) -> String? { values[key] }
    func set(_ value: String, forKey key: String) { values[key] = value }
}

final class AppearanceSettingsTests: XCTestCase {
    func testDefaults() {
        let s = AppearanceSettings(store: MemoryStrings())
        XCTAssertEqual(s.theme, .auto)
        XCTAssertEqual(s.accent, .iris)
        XCTAssertEqual(s.indicator, .bars)
        XCTAssertEqual(s.density, .normal)
    }

    func testChoicesSurviveARestart() {
        let store = MemoryStrings()
        let first = AppearanceSettings(store: store)
        first.theme = .dark
        first.accent = .citrus
        first.indicator = .rings
        first.density = .compact
        let second = AppearanceSettings(store: store)
        XCTAssertEqual(second.theme, .dark)
        XCTAssertEqual(second.accent, .citrus)
        XCTAssertEqual(second.indicator, .rings)
        XCTAssertEqual(second.density, .compact)
    }

    func testUnrecognisedStoredValuesFallBackToDefaults() {
        let store = MemoryStrings()
        store.values = ["appearance.theme": "sepia", "appearance.accent": "", "appearance.indicator": "pie",
                        "appearance.density": "COMPACT"]
        let s = AppearanceSettings(store: store)
        XCTAssertEqual(s.theme, .auto)
        XCTAssertEqual(s.accent, .iris)
        XCTAssertEqual(s.indicator, .bars)
        XCTAssertEqual(s.density, .normal)
    }

    func testOneBadValueDoesNotResetTheOthers() {
        let store = MemoryStrings()
        store.values = ["appearance.theme": "light", "appearance.accent": "nope", "appearance.density": "compact"]
        let s = AppearanceSettings(store: store)
        XCTAssertEqual(s.theme, .light)
        XCTAssertEqual(s.accent, .iris)
        XCTAssertEqual(s.density, .compact)
    }

    func testCompactHidesTheSecondLine() {
        XCTAssertTrue(Density.normal.showsSubtitle)
        XCTAssertFalse(Density.compact.showsSubtitle)
    }

    func testPaletteMatchesTheMockup() {
        XCTAssertEqual(AccentPalette.allCases.map(\.italianName), ["Iris", "Agrumi", "Lime", "Frutti di bosco", "Oceano", "Grafite"])
        XCTAssertEqual(AccentPalette.citrus.gradient.start, 0xffb347)
        XCTAssertEqual(AccentPalette.iris.solid(dark: false), 0x6b5bff)
        XCTAssertEqual(AccentPalette.iris.solid(dark: true), 0x8f82ff)
    }

    func testAppIconNames() {
        XCTAssertNil(AccentPalette.iris.appIconName)
        XCTAssertEqual(AccentPalette.allCases.dropFirst().map(\.appIconName),
                       ["AppIcon-citrus", "AppIcon-lime", "AppIcon-berry", "AppIcon-ocean", "AppIcon-graphite"])
    }
}
