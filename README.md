# JuicyBar

The battery of all your Apple devices, in the Mac menu bar.

![JuicyBar: the panel with an iPhone, an iPad, AirPods, a keyboard, a mouse and a MacBook](docs/images/juicybar.png)

**[Website](https://materia-works.github.io/juicybar/)** · **[Download the latest version](https://github.com/Materia-Works/juicybar/releases/latest)** (macOS 14 or later). Unzip it, move JuicyBar to Applications and open it.

- **iPhone and iPad over Wi-Fi**, with no app to install on them. Connect each one by cable once to authorize it.
- **AirPods** with left, right and case, plus Magic Keyboard, Mouse, Trackpad and other Bluetooth accessories that report a battery.
- **A red drop and a notification** when something runs low, at the level you choose.
- **Widgets** in three sizes, six accent colours, light and dark, in English and Italian.

Not supported yet: Apple Watch.

## Price

Free for 7 days with everything unlocked, then **€2.99 once**. No subscription, no account, use it on all your Macs. You buy it from the app; payments are handled by [Polar](https://polar.sh) and the license arrives by email.

## Privacy

Battery readings never leave your Mac. JuicyBar goes online only to check a license when you enter it, and to look for updates on GitHub.

## Source code

The code is open under the [GPL-3.0](LICENSE). To build it you need Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```
xcodegen
open JuicyBar.xcodeproj
```

Set your own signing team in `project.yml`. Tests: `cd JuicyCore && swift test`. Documents: [plan](docs/PLAN.md), [glossary](GLOSSARY.md), [decisions](docs/adr), [releasing](docs/RELEASING.md).

---

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/materia-works-dark.svg">
  <img src="docs/images/materia-works-light.svg" alt="Made by Materia Works" height="72">
</picture>
