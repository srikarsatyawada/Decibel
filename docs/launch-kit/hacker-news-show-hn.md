# Hacker News Launch Copy — Show HN

**Submit URL:** https://news.ycombinator.com/submit
**URL field:** `https://github.com/srikarsatyawada/Decibel`

---

## Title (keep under 80 chars, factual, zero hype)
`Show HN: Decibel – Driverless macOS per-app volume mixer using CoreAudio Process Taps`

## First Comment (post immediately after submitting)
Hi HN! I built Decibel because macOS still lacks per-app volume control and output routing, and I wanted something minimal and completely driverless rather than installing virtual HAL audio drivers.

macOS 14.2 introduced the CoreAudio Process Tap API (`CATapDescription` + `AudioHardwareCreateProcessTap`), which lets a user-space app intercept audio from specific PIDs cleanly without kernel extensions or virtual audio devices.

A few implementation details that might be interesting to folks here:
- **Zero-double-audio interception:** Each tapped app uses `CATapDescription(stereoMixdownOfProcesses:)` with `.mutedWhenTapped` attached to a private aggregate device paired with the target output device. When Decibel quits or stops tapping, CoreAudio automatically unmutes the app.
- **Real-time-safe IOProc:** The audio callback uses `os_unfair_lock_trylock` (never blocking the real-time thread) to read target gain and publish post-fader RMS levels, with per-sample exponential smoothing (~10 ms ramp) to eliminate zipper noise and a `tanh` soft-limiter when boosting above 100%.
- **Helper-process grouping:** Browsers and Electron apps output audio from helper/renderer processes (`Google Chrome Helper (Renderer)`, `com.apple.WebKit.GPU`, etc.). Decibel walks up to the enclosing `.app` bundle and groups all related `AudioObjectID`s into a single tap and UI slider.
- **Per-app output routing:** Because each tap feeds its own private aggregate device, routing an app to a non-default output device (e.g., Discord → AirPods, Spotify → Speakers) just binds that aggregate device to the chosen output UID, with automatic fallback when a device disconnects.
- **Zero dependencies:** Pure Swift 6, SwiftUI, AppKit, and CoreAudio (~1.8 MB zip).

Repo & releases (Apache 2.0): https://github.com/srikarsatyawada/Decibel

Happy to answer questions on the CoreAudio Process Tap quirks we ran into or hear what you'd want in v1.1!
