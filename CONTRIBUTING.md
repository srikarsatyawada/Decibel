# Contributing to Decibel

Thanks for your interest in contributing to **Decibel**! Decibel is a lightweight, driverless, native macOS-only Swift app with zero third-party dependencies.

## Development Setup

- **macOS 14.2 (Sonoma) or later** (required for CoreAudio Process Taps)
- **Swift 6.0+** (via Xcode or Apple Command Line Tools)

## Running Locally

```bash
# Run unit tests
swift test

# Build release Decibel.app bundle
./scripts/bundle.sh

# Launch the built app
open build/Decibel.app
```

## Pull Request Guidelines

1. Keep the app **macOS-native**, **driverless**, and **zero-dependency** unless there is a strong reason otherwise.
2. Never block or allocate on the real-time CoreAudio IOProc thread (`ProcessTap.swift`).
3. Add or update unit tests in `Tests/DecibelTests/` for any DSP, process discovery, or routing logic changes.
4. Ensure `swift test` and `./scripts/bundle.sh` succeed cleanly before opening a PR.
5. Keep PRs focused and include screenshots or a short clip for any UI changes.
