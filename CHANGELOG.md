# Changelog

## Unreleased

- **Menu-bar app with this Mac's battery (#2).** First end-to-end path: glass panel from the menu bar showing the MacBook's level, colour band and charging state, refreshed every 5 minutes or on demand, in Italian and English. Lays down the UI-free battery model (`JuicyCore`) every later source plugs into, and its test harness. _tests: green_
- **Bluetooth accessories in the panel (#4).** Keyboard, mouse, trackpad and third-party Bluetooth devices that report a battery level now show under Accessories, named after the paired device (the registry leaves the name empty). Wired devices with no battery are left out. Adds the Bluetooth permission prompt text in Italian and English. _tests: green_
- **AirPods in one row (#5).** Connected AirPods show left, right and case levels side by side; the row's colour follows the lower earbud. Levels come from the system Bluetooth report (measured under 0.1 s per refresh). _tests: green_
- **iPhones and iPads over Wi-Fi (#6).** Authorized iPhones and iPads on the same network show under Devices, read natively in Swift over the lockdown protocol (no Python helper). Devices are matched by their Bonjour auth tag, so private Wi-Fi addresses don't matter; a device that isn't announcing gets one direct try at its last known address. Pair records are fetched from usbmuxd per sweep and kept in memory only. Adds the local-network permission prompt; permission texts now live in one Italian/English catalog. _review: security-hardener ~94k + code-reviewer-max ~103k tokens, 3 non-blocking findings, approved_
