import XCTest
@testable import JuicyCore

/// The app has ONE string table (`Localizable.xcstrings`): a `Text("key")` looks its key up there, so a key
/// kept in another catalog shows up on screen as the raw key. These tests read the app's sources and the
/// catalog straight from the repository (plain `swift test`, no Xcode needed).
final class LocalizationGuardTests: XCTestCase {
    private let languages = ["it", "en"]

    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
    private var resources: URL { repoRoot.appendingPathComponent("JuicyBar/Resources") }

    private func catalog(_ url: URL) throws -> [String: [String: Any]] {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        return try XCTUnwrap(json["strings"] as? [String: [String: Any]])
    }

    /// The text of `key` in `lang`, from a plain value or from the first plural / device variation.
    private func value(_ entry: [String: Any], _ lang: String) -> (text: String?, state: String?) {
        let loc = (entry["localizations"] as? [String: [String: Any]])?[lang]
        func unit(_ d: [String: Any]?) -> (String?, String?)? {
            guard let u = d?["stringUnit"] as? [String: Any] else { return nil }
            return (u["value"] as? String, u["state"] as? String)
        }
        if let u = unit(loc) { return u }
        for group in (loc?["variations"] as? [String: [String: [String: Any]]] ?? [:]).values {
            if let u = group.values.lazy.compactMap({ unit($0) }).first { return u }
        }
        return (nil, nil)
    }

    private func appSources() throws -> [(name: String, text: String)] {
        let dir = repoRoot.appendingPathComponent("JuicyBar")
        let walker = try XCTUnwrap(FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil))
        return try walker.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.map {
            ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8))
        }
    }

    // MARK: - One table

    func testTheAppHasASingleStringTable() throws {
        let catalogs = try FileManager.default.contentsOfDirectory(atPath: resources.path)
            .filter { $0.hasSuffix(".xcstrings") }.sorted()
        XCTAssertEqual(catalogs, ["InfoPlist.xcstrings", "Localizable.xcstrings"],
                       "a key in any other table is not found by Text(\"key\") and shows raw")
        for (name, text) in try appSources() {
            XCTAssertFalse(text.contains("tableName:") || text.contains("table:"), "\(name) names a string table")
        }
    }

    // MARK: - Every entry is complete

    func testEveryEntryHasTranslatedItalianAndEnglishText() throws {
        let strings = try catalog(resources.appendingPathComponent("Localizable.xcstrings"))
        XCTAssertFalse(strings.isEmpty)
        for (key, entry) in strings.sorted(by: { $0.key < $1.key }) {
            for lang in languages {
                let v = value(entry, lang)
                XCTAssertFalse(v.text?.isEmpty ?? true, "\(key) has no \(lang) text")
                XCTAssertEqual(v.state, "translated", "\(key) is not marked translated in \(lang)")
            }
        }
    }

    // MARK: - Every key the UI uses exists

    /// String literals in the app sources that look like one of our keys: a dotted lowercase identifier
    /// whose first segment is a prefix the catalog already uses (so a typo in a key is caught, while
    /// "com.apple.…" and the like are not mistaken for keys).
    func testEveryKeyUsedByTheUIIsInTheCatalog() throws {
        let strings = try catalog(resources.appendingPathComponent("Localizable.xcstrings"))
        let prefixes = Set(strings.keys.compactMap { $0.split(separator: ".").first.map(String.init) })
        // group 1: the dotted key; group 2: what follows it up to the closing quote (an interpolation, or nothing)
        let literal = try NSRegularExpression(pattern: #""([a-z][A-Za-z0-9]*(?:\.[A-Za-z0-9]+)+)((?:[ .]?\\\(.*?\))*)""#)

        var used = Set<String>(AddDeviceState.allKeys)
        used.formUnion(AccentPalette.allCases.map { "accent.\($0.rawValue)" })
        for (_, source) in try appSources() {
            let code = source.split(separator: "\n", omittingEmptySubsequences: false)
                .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
            let range = NSRange(code.startIndex..., in: code)
            for m in literal.matches(in: code, range: range) {
                let key = String(code[Range(m.range(at: 1), in: code)!])
                let tail = String(code[Range(m.range(at: 2), in: code)!])
                guard let first = key.split(separator: ".").first, prefixes.contains(String(first)) else { continue }
                if tail.hasPrefix(".") { continue }   // "accent.\(name)": a dynamic suffix, covered by the explicit lists above
                // "footer.updated \(time)" is looked up as "footer.updated %@": the catalog must hold THAT key.
                used.insert(tail.isEmpty ? key : key + " %")
            }
        }
        for key in used.sorted() {
            let found = key.hasSuffix(" %") ? strings.keys.contains { $0.hasPrefix(key) } : strings[key] != nil
            XCTAssertTrue(found, "the UI uses \"\(key)\" but Localizable.xcstrings has no such key")
        }
        XCTAssertGreaterThan(used.count, 40, "the scan found suspiciously few keys")
    }

    /// Welcome rows build `<key>.desc` from the row key, so those never appear as a literal.
    func testComposedWelcomeKeysExist() throws {
        let strings = try catalog(resources.appendingPathComponent("Localizable.xcstrings"))
        for row in ["bluetooth", "network", "notifications"] {
            XCTAssertNotNil(strings["welcome.\(row)"], "welcome.\(row)")
            XCTAssertNotNil(strings["welcome.\(row).desc"], "welcome.\(row).desc")
        }
    }
}
