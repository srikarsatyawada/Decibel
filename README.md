<p align="center">
  <img src="docs/icon.png" width="128" height="128" alt="Decibel App Icon" />
</p>

<h1 align="center">Decibel</h1>

<p align="center">
  <strong>Minimal, driverless macOS menu bar per-app volume mixer &amp; output router with a native Control Center UI.</strong>
</p>

<p align="center">
  <a href="https://github.com/srikarsatyawada/Decibel/releases"><img src="https://img.shields.io/github/v/release/srikarsatyawada/Decibel?label=release&color=0A84FF" alt="Latest Release" /></a>
  <img src="https://img.shields.io/badge/platform-macOS%2014.2%2B-black?logo=apple&logoColor=white" alt="macOS 14.2+" />
  <img src="https://img.shields.io/badge/Swift-6.0-F05138?logo=swift&logoColor=white" alt="Swift 6" />
  <img src="https://img.shields.io/badge/CoreAudio-Process%20Taps-34C759" alt="CoreAudio Process Taps" />
  <img src="https://img.shields.io/badge/Driverless-Zero%20Kexts-5856D6" alt="Driverless" />
  <img src="https://img.shields.io/badge/License-Apache%202.0-blue.svg" alt="Apache 2.0 License" />
</p>

<p align="center">
  <img src="docs/demo/decibel-demo.gif" alt="Decibel Control Center per-app volume mixer demo" width="88%" />
</p>

---

## Why Decibel?

macOS still doesn't include a built-in per-app volume mixer — turning down a loud YouTube tab in Chrome while keeping Spotify, Discord, or VLC louder usually means paying $49+ for a commercial suite or installing flaky virtual audio drivers.

**Decibel** is a tiny, 100% local, open-source native Swift utility built on Apple's modern **macOS 14.2+ CoreAudio Process Tap API**. No kernel extensions, no virtual audio drivers, no Electron, no accounts, and no Dock icon (`LSUIElement`).

### Features
- **Driverless per-app volume control** — Uses `CATapDescription` and `AudioHardwareCreateProcessTap` with click-free per-sample gain smoothing, a perceptual volume curve, and optional **150% Volume Boost** (with soft-clipping protection).
- **Per-app output device routing** — Route any app to its own output device (e.g., send Discord to AirPods Pro while Spotify plays on Speakers) with automatic fallback if a device disconnects.
- **Smart app discovery & helper grouping** — Only shows apps actively producing audio, automatically grouping browser and Electron helper processes (Chrome Helper, Safari WebKit, Discord Helper) under their parent app.
- **One-click Mute & Solo** — Click any app icon to mute/unmute, Option-click (or click **`S`**) to solo, and double-click any slider to snap back to 100%.
- **Live micro RMS level meters** — Subtle real-time audio level meters built directly into each Control Center pill slider, polled only while the popover is open for minimal CPU/battery impact.
- **Master volume & output switcher** — Control system volume, toggle master mute, and switch your default macOS output device right from the top card.
- **Pure macOS native & local-first** — Built with Swift 6, SwiftUI, AppKit, and CoreAudio with zero third-party dependencies. Supports **Launch at Login** via `SMAppService` and remembers per-app volumes & routing across relaunches.

---

## Screenshots

### Per-App Mixing & Output Routing
Adjust each app's volume independently with live RMS meters, one-click mute, and inline per-app output routing pills:

<p align="center">
  <img src="docs/screenshots/hero-mixer-popover.png" alt="Decibel per-app mixer with live meters and AirPods Pro routing" width="82%" />
</p>

### Output Device Switcher & Solo Mode
Switch your system output device inline and solo any app to instantly dim everything else without losing your mix:

<p align="center">
  <img src="docs/screenshots/output-switcher-solo.png" alt="Decibel output device switcher and Solo mode" width="82%" />
</p>

---

## Requirements

- **macOS 14.2 (Sonoma) or later** *(required for Apple's CoreAudio Process Tap API — Apple Silicon & Intel)*

---

## Installation

### Option 1: Install via Homebrew (Recommended)

```bash
brew install --cask srikarsatyawada/tap/decibel
```

### Option 2: Download Prebuilt Release

1. Download **`Decibel.dmg`** (or **`Decibel.zip`**) from the [Releases](https://github.com/srikarsatyawada/Decibel/releases) page.
2. Open `Decibel.dmg` and drag **Decibel.app** into your **Applications** folder.
3. Launch **Decibel** from Spotlight (`⌘ + Space → Decibel`) or `/Applications`.
4. When prompted on first audio playback, allow **System Audio Recording Only** permission — Decibel uses this CoreAudio Process Tap capability strictly locally to scale and route per-app audio in real time. Audio is never recorded or transmitted.

> **Note on macOS Gatekeeper (Unsigned Open-Source Build)**
> Because Decibel is distributed as an open-source, ad-hoc signed app without a paid Apple Developer ID certificate, macOS may show a warning on first launch. To open it:
> - **Right-click** `Decibel.app` in `/Applications` → click **Open** → click **Open** again, **or**
> - Run in Terminal:
>   ```bash
>   xattr -cr /Applications/Decibel.app
>   ```

### Option 3: Build from Source

Requires Swift 6.0+ (Apple Command Line Tools or Xcode):

```bash
git clone https://github.com/srikarsatyawada/Decibel.git
cd Decibel
./scripts/bundle.sh
cp -R build/Decibel.app /Applications/
open /Applications/Decibel.app
```

---

## Tips

- **Mute an app**: Click its app icon.
- **Solo an app**: **Option-click** its app icon (or click the **`S`** button on hover). Click **Clear Solo** to restore all apps.
- **Snap to 100%**: **Double-click** any app slider to jump straight back to 100%.
- **Enable 150% Boost**: Open the `•••` menu in the footer and toggle **Volume Boost (up to 150%)**.
- **Reposition in the menu bar**: Hold **⌘ (Command)** and drag Decibel's 3-fader icon anywhere in your menu bar.

---

## Development & Testing

```bash
# Run unit tests
swift test

# Build release Decibel.app bundle
./scripts/bundle.sh

# Build release Decibel.dmg, Decibel.zip, and SHA-256 checksums in dist/
./scripts/release.sh
```

See [CHANGELOG.md](CHANGELOG.md) for release history and [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines on opening pull requests.

---

## License

Licensed under the [Apache License 2.0](LICENSE).
