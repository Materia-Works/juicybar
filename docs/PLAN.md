# JuicyBar — plan

Decisions settled in the design interview of 2026-12-18. Vocabulary: [GLOSSARY.md](../GLOSSARY.md). Why-records: [docs/adr/](adr/).

## Product

- **What:** menu-bar app (+ desktop/Notification Center widget) showing the battery of every Dispositivo and Accessorio, nothing installed on them.
- **Covers:** iPhone, iPad (over Wi-Fi, after one Autorizzazione by cable); AirPods (L/R/case), Magic Keyboard/Mouse/Trackpad, third-party Bluetooth accessories that report battery; this Mac's own battery. Apple Watch: in scope **if** readable through its iPhone — unverified (watch was flat during the probe).
- **Out of scope:** other Macs (would need software installed on them); App Store.
- **Menu bar:** icon only; turns red and shows the % when anything is below the Soglia.
- **Stale data:** show the Ultima lettura greyed out with its age ("78% · 40 min fa").
- **Low-battery notification:** one global Soglia, adjustable.
- **Continuity Camera boost:** while a Dispositivo is in use as Continuity Camera (the Mac knows this), read it every minute instead of the normal interval, so low battery during a call is caught early.
- **Hide devices:** per-device toggle in settings (e.g. someone else's AirPods).
- **Onboarding a new Dispositivo:** user plugs it in once and taps "Autorizza"; the app turns on Wi-Fi access itself (no Finder step).
- **Style:** Bifrost palette and structure (light/dark tokens, violet accent, mint/honey/coral status) + UsageBar glass (tinted vibrancy, radius 30 popover / 34 windows) and heavy rounded numerals. Status colours: green ≥ 40%, amber ≥ 15%, red below. Mockup: `docs/mockup/index.html` (+ `shots/`).
- **Screens:** menu-bar panel, widgets (small 4 rings, medium 5 rows, large with section titles; all in panel order), Welcome (permissions), Add device wizard, Settings (Generale, Aspetto, Dispositivi, Notifiche, Licenza, Info), Trial expired. No history chart in v1, but readings are stored so it can come later.
- **Customisation:** theme light/dark/auto, accent colour, indicators bars/rings, density normal/compact, app icon palette (6). Status colours are not customisable.
- **Languages:** Italian + English.
- **Minimum OS:** macOS 14 Sonoma.

## Technology

- Swift-native throughout; Wi-Fi reading of Dispositivi via Bonjour `_apple-mobdev2._tcp` + TLS lockdown session with the Mac's existing pair record, queried **per UDID** (ADR 0001).
- Accessories via IOKit / Bluetooth system data.
- pymobiledevice3 (the open-source Python library used in the feasibility tests) is the reference behaviour until the Swift client matches it.

## Distribution and sale (ADR 0002)

- Developer ID signed + notarized from the first release; GitHub Releases + Sparkle updates. Developer ID certificate is present on the build Mac; a notarytool keychain profile still has to be created.
- €2.99 one-time via Polar; Licenza checked online once at activation, then offline. 7-day full trial.
- Source public on GitHub.
- Before first sale: commercialista on Italian tax status.

## Open

- **Refresh interval** — waits on the Wi-Fi reliability test. Early data: iPad always reachable; iPhones often stop advertising when locked (work iPhone 1/6 in the first run; asleep within minutes of locking, not even answering ping). **But while used as Continuity Camera, locked and cable-free, the work iPhone answered 10/10 reads at 30 s intervals (~1.5 s each, 2026-12-18)** — the key use case is covered; idle-in-pocket readings will be stale and shown greyed. Retrying a sleeping iPhone at its last known address (port 62078, short timeout) does sometimes work: in the 2-hour run at 5-minute cadence the iPad was read 22/23 times via Bonjour, the personal iPhone 18 times via Bonjour plus 4 via the direct retry, and the work iPhone 4 via Bonjour plus 4 via the direct retry (15 timeouts). So when a Dispositivo is not announced, the reader makes ONE direct attempt at its last known address. Default normal cadence: 5 minutes.
- **Apple Watch** — retry reading it through its iPhone (companion service) once it is charged.

## Perimeter

- **Rollout / kill switch:** Sparkle channel; a bad build is pulled by publishing a newer appcast entry. Polar can disable sales/keys.
- **Observability:** local only — a diagnostics view showing per-device last success, last error and reachability; no telemetry leaves the Mac.
- **Testing:** three seams, agreed 2026-12-18 — (A) the battery model fed by fake sources and a fake clock (primary); (B) the Swift lockdown client against recorded device exchanges; (C) trial and Licenza with a fake clock and fake Polar responses. UI checked by hand against the mockup; manual end-to-end checklist against real devices per release.
- **Data lifecycle & compliance:** pair records are credentials granting full lockdown access to the user's phones — read in memory only, never copied, logged or sent anywhere. Readings stay on the Mac. Only network traffic besides the LAN: Polar license activation and Sparkle update checks.
- **Ops owner:** the developer (sole); Polar handles payments, VAT and refunds.
- **Revisit triggers:** iOS/macOS release changes mobdev2/lockdown behaviour; Polar pricing or terms change; Apple trademark complaint about the name.
