# Changelog

All notable changes to Decibel are documented in this file.

## [Unreleased]

### Added
- Automated 2x Retina demo video (`docs/demo/decibel-demo.mp4`) and README GIF (`docs/demo/decibel-demo.gif`) generator (`scripts/render-demo.swift`).
- Homebrew Cask installation instructions (`brew install --cask srikarsatyawada/tap/decibel`), `.github/FUNDING.yml` (GitHub Sponsors & Ko-fi), and multi-channel launch kit (`docs/launch-kit/`).

## [v1.0.0] - 2026-12-20

### Added
- **Driverless per-app volume control** powered by macOS 14.2+ CoreAudio Process Taps (`CATapDescription` + `AudioHardwareCreateProcessTap`) with click-free per-sample gain smoothing, perceptual volume tapering, and optional 150% Volume Boost with soft limiting.
- **Per-app output device routing** via an inline output pill on each app row, with automatic fallback if a routed device (e.g., AirPods) disconnects.
- **Smart active app discovery** that groups browser and Electron helper processes (Chrome Helper, Safari WebKit, Discord Helper) under their parent app.
- **One-click Mute & Solo** (click app icon to mute, Option-click or `S` button to solo, double-click slider to reset to 100%).
- **Live micro RMS level meters** built directly inside each Control Center pill slider, polled at 25 Hz only while the popover is open.
- **Master volume & inline output device switcher** at the top of the popover.
- **Native macOS polish**: custom 3-fader vertical menu bar template glyph, `AppIcon.icns`, Launch at Login (`SMAppService`), persisted per-app volumes & routing, and System Audio Recording permission onboarding.
- **Release tooling & CI**: `scripts/bundle.sh`, `scripts/release.sh` (`.dmg`, `.zip`, SHA-256 checksums), GitHub Actions CI/Release workflows, and Swift Testing unit tests.
