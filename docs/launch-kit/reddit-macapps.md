# Reddit Launch Copy — r/macapps (and r/MacOS)

**Attachment:** Upload `docs/demo/decibel-demo.mp4` as a native Reddit Video post (native video autoplays in the feed and gets 5–10x more engagement than link posts), then immediately paste the body below as the top comment (or post text).

---

## Title
**I built Decibel — a free, open-source, driverless per-app volume mixer & output router for macOS (Swift 6 + CoreAudio Process Taps)**

## Body / First Comment
Hey r/macapps!

macOS still doesn't have a built-in way to turn down a loud YouTube tab in Chrome while keeping Spotify, Discord, or VLC louder — and most options are either \$49+ paid suites or virtual audio driver hacks that can break audio routing.

So I built **Decibel**, a tiny, 100% local, pure-Swift menu bar app using Apple's modern **macOS 14.2+ CoreAudio Process Tap API** (`CATapDescription` + `AudioHardwareCreateProcessTap`) — no kernel extensions, no virtual audio drivers, no Electron, and no Dock icon.

**What it does:**
- **Per-app volume control** with click-free gain smoothing, a perceptual volume curve, and optional **150% Boost** (with soft-clipping protection).
- **Per-app output device routing** — send Discord to your AirPods Pro while Spotify plays on your Speakers (falls back cleanly if a device disconnects).
- **Smart helper grouping** — automatically groups Chrome Helper, Safari WebKit, and Electron helper processes under their parent app.
- **One-click Mute & Solo** — click any app icon to mute, Option-click (or hover `S`) to solo, double-click any slider to snap back to 100%.
- **Live micro RMS level meters** built right into each Control Center pill slider (only polled while the popover is open so idle CPU stays near zero).
- **Master volume & inline output switcher** right at the top.

**Install (free & Apache 2.0 open source):**
- **GitHub & DMG:** https://github.com/srikarsatyawada/Decibel
- **Homebrew:** `brew install --cask srikarsatyawada/tap/decibel`

*(Note: It's currently ad-hoc signed since I'm a uni student and haven't grabbed an Apple Developer account yet — right-click → Open or `xattr -cr /Applications/Decibel.app` on first launch. If enough people find it useful, I'll get it notarized!)*

Would love any feedback, bug reports, or ideas for v1.1 (thinking about global shortcuts or a compact 3-band EQ next).
