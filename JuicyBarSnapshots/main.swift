import AppKit
import Foundation

// Developer-only: writes PNGs of every screen from synthetic data. It never starts the app, a source,
// Bluetooth, the network or a login item; it only draws views into bitmaps.
//   JuicyBarSnapshots <output-dir> [--only <substring>]      (language comes from -AppleLanguages "(it)")

@MainActor
func run() -> Int32 {
    var args = Array(CommandLine.arguments.dropFirst())
    // Cocoa-style launch options (-AppleLanguages "(it)") are consumed by the system; skip them here.
    var positional: [String] = [], only: String?
    while !args.isEmpty {
        let a = args.removeFirst()
        if a == "--only", !args.isEmpty { only = args.removeFirst() }
        else if a.hasPrefix("-Apple"), !args.isEmpty { _ = args.removeFirst() }
        else { positional.append(a) }
    }
    guard let outDir = positional.first else {
        FileHandle.standardError.write(Data("usage: JuicyBarSnapshots <output-dir> [--only <substring>]\n".utf8))
        return 2
    }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let lang = Bundle.main.preferredLocalizations.first ?? "?"
    var failures = 0, count = 0
    for scene in Scenes.all where only == nil || scene.name.contains(only!) {
        for dark in [false, true] {
            let url = URL(fileURLWithPath: outDir).appendingPathComponent("\(lang)/\(dark ? "dark" : "light")/\(scene.name).png")
            do { try Render.png(scene.build(dark), dark: dark, to: url); count += 1 }
            catch { failures += 1; FileHandle.standardError.write(Data("FAILED \(url.path): \(error)\n".utf8)) }
        }
    }
    print("[\(lang)] wrote \(count) PNGs to \(outDir)/\(lang)")
    return failures == 0 ? 0 : 1
}

exit(MainActor.assumeIsolated { run() })
