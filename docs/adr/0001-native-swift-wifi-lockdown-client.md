# Native Swift client for reading Dispositivi over Wi-Fi

Dispositivi (iPhone/iPad) are read by a small Swift-native client that discovers them via Bonjour (`_apple-mobdev2._tcp`), opens a TLS lockdown session with the Mac's existing pair record for that UDID, and asks for the `com.apple.mobile.battery` domain. We chose this over libimobiledevice because its Wi-Fi listing (via Apple's usbmuxd) found nothing on 2026-12-18 — the iPad advertises a private, rotating Wi-Fi MAC that doesn't match its pair record — and over an embedded Python helper (pymobiledevice3, which the feasibility tests used successfully) because the app is notarized and distributed from day one, where a bundled Python runtime adds 50–80 MB and a signing/update burden.

## Consequences

- Each Dispositivo must be queried by UDID, iterating the pair records the Mac holds; an untargeted Bonjour sweep misidentifies private-MAC devices as unpaired.
- The TLS client-identity setup from a PEM pair record is the riskiest part of the port; pymobiledevice3 stays as the reference behaviour until the Swift client matches it.
- No App Store: the pair records and usbmuxd socket are unreachable from the App Sandbox.
