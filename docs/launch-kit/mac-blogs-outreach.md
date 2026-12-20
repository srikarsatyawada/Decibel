# Mac Blog & Newsletter Tip Email

**Good targets:**
- 9to5Mac (`tips@9to5mac.com`)
- MacRumors (`tips@macrumors.com`)
- MacStories (`tips@macstories.net`)
- AppAddict / Indie Mac newsletters

---

## Subject
`Tip: Decibel — free, open-source, driverless per-app volume mixer for macOS 14.2+`

## Body
Hi team,

I'm a university student and indie Mac developer, and I just released **Decibel v1.0** — a free, open-source (Apache 2.0), pure-Swift menu bar per-app volume mixer and output router for macOS 14.2+.

Unlike older free mixers that rely on virtual audio drivers, Decibel uses Apple's modern **CoreAudio Process Tap API** so it's completely driverless, groups browser/Electron helper processes automatically, includes live RMS level meters inside Control Center-style pill sliders, and supports per-app output routing (e.g., Discord on AirPods while Spotify plays on Speakers).

- GitHub & screenshots: https://github.com/srikarsatyawada/Decibel
- Homebrew: `brew install --cask srikarsatyawada/tap/decibel`

Thought your readers might enjoy a lightweight open-source alternative to paid mixers!

Best,
Srikar
