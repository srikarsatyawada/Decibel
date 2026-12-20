#!/usr/bin/env swift
import AppKit
import SwiftUI
import CoreGraphics
import Foundation

// Deterministic 30fps 2x Retina demo video (.mp4) & README GIF (.gif) renderer for Decibel.
// Pipes raw RGBA frames directly into /opt/homebrew/bin/ffmpeg with zero temporary frame files.

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)

let rootDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : FileManager.default.currentDirectoryPath)
let outDir = rootDir.appendingPathComponent("docs/demo")
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let mp4Path = outDir.appendingPathComponent("decibel-demo.mp4").path
let gifPath = outDir.appendingPathComponent("decibel-demo.gif").path
let ffmpegPath = "/opt/homebrew/bin/ffmpeg"

// MARK: - Helpers

func easeInOut(_ t: Double) -> Double {
    let x = max(0, min(1, t))
    return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
}

func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
    a + (b - a) * max(0, min(1, t))
}

func appIcon(paths: [String], fallbackSymbol: String, fallbackColor: NSColor) -> NSImage {
    for p in paths where FileManager.default.fileExists(atPath: p) {
        let img = NSWorkspace.shared.icon(forFile: p)
        img.size = NSSize(width: 64, height: 64)
        return img
    }
    let size = NSSize(width: 64, height: 64)
    return NSImage(size: size, flipped: false) { rect in
        let path = NSBezierPath(roundedRect: rect.insetBy(dx: 4, dy: 4), xRadius: 14, yRadius: 14)
        fallbackColor.setFill()
        path.fill()
        if let sym = NSImage(systemSymbolName: fallbackSymbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 28, weight: .semibold)) {
            let tinted = NSImage(size: sym.size, flipped: false) { r in
                sym.draw(in: r)
                NSColor.white.set()
                r.fill(using: .sourceAtop)
                return true
            }
            let drawRect = NSRect(
                x: (rect.width - sym.size.width) / 2,
                y: (rect.height - sym.size.height) / 2,
                width: sym.size.width,
                height: sym.size.height
            )
            tinted.draw(in: drawRect)
        }
        return true
    }
}

struct DemoDevice: Identifiable {
    let id: String
    let name: String
    let symbol: String
    let isDefault: Bool
}

struct DemoChannel: Identifiable {
    let id: String
    let name: String
    let icon: NSImage
    let volume: Float
    let meterLevel: Float
    let isMuted: Bool
    let isSoloed: Bool
    let isDimmedBySolo: Bool
    let customDeviceName: String?
    let customDeviceSymbol: String?
    let isHighlighted: Bool
}

struct PillSlider: View {
    let value: Float
    let meterLevel: Float
    let isDimmed: Bool

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let norm = CGFloat(max(0, min(1, value)))
            let fillW = norm <= 0.001 ? 0 : max(h, norm * w)
            let meterW = isDimmed ? 0 : CGFloat(meterLevel) * fillW

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.13))
                    .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5))

                if fillW > 0 {
                    Capsule(style: .continuous)
                        .fill(isDimmed ? Color.white.opacity(0.24) : Color.white.opacity(0.92))
                        .frame(width: fillW, height: h)
                        .overlay(alignment: .leading) {
                            if meterW > 2 {
                                Capsule(style: .continuous)
                                    .fill(LinearGradient(
                                        colors: [Color(red: 0.16, green: 0.62, blue: 1.0).opacity(0.28),
                                                 Color(red: 0.22, green: 0.72, blue: 1.0).opacity(0.55)],
                                        startPoint: .leading, endPoint: .trailing
                                    ))
                                    .frame(width: meterW, height: h)
                            }
                        }
                        .overlay(Capsule(style: .continuous).strokeBorder(Color.white.opacity(isDimmed ? 0.08 : 0.35), lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.22), radius: 2, x: 0, y: 1)
                }

                if fillW >= h {
                    Circle()
                        .fill(Color.white.opacity(isDimmed ? 0.48 : 1.0))
                        .frame(width: h - 6, height: h - 6)
                        .shadow(color: .black.opacity(0.25), radius: 2, x: 0, y: 1)
                        .offset(x: max(3, fillW - h + 3))
                }
            }
        }
        .frame(height: 24)
    }
}

struct MenuBarFaderGlyph: View {
    var body: some View {
        Canvas { ctx, _ in
            let xs: [CGFloat] = [3.5, 8.5, 13.5]
            let ys: [CGFloat] = [6.0, 11.0, 4.5]
            for (x, y) in zip(xs, ys) {
                var top = Path()
                top.move(to: CGPoint(x: x, y: 2.0))
                top.addLine(to: CGPoint(x: x, y: max(2.0, y - 2.4)))
                ctx.stroke(top, with: .color(.white), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))

                var bot = Path()
                bot.move(to: CGPoint(x: x, y: min(15.0, y + 2.4)))
                bot.addLine(to: CGPoint(x: x, y: 15.0))
                ctx.stroke(bot, with: .color(.white), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))

                let knob = Path(roundedRect: CGRect(x: x - 1.8, y: y - 1.3, width: 3.6, height: 2.6), cornerRadius: 1.1)
                ctx.fill(knob, with: .color(.white))
            }
        }
        .frame(width: 17, height: 17)
    }
}

struct DemoFrameView: View {
    let time: Double
    let spotifyIcon: NSImage
    let chromeIcon: NSImage
    let discordIcon: NSImage
    let vlcIcon: NSImage

    var body: some View {
        // Storyboard (10.5 seconds):
        // 0.0 - 0.8s: Popover springs open smoothly
        // 0.8 - 3.4s: Chrome drags 100% -> 32% while live RMS meters animate
        // 3.4 - 5.8s: Discord switches output Default -> AirPods Pro (accent pill)
        // 5.8 - 8.6s: Spotify Soloed (yellow S badge, other apps dim)
        // 8.6 - 10.5s: Clear Solo -> balanced final mix

        let popProgress = easeInOut(time / 0.65)
        let chromeVol: Float = Float(lerp(1.0, 0.34, easeInOut((time - 1.1) / 1.9)))
        let discordRouted = time >= 4.2
        let isSolo = time >= 6.1 && time < 8.8
        let vlcMuted = time >= 2.2

        // Natural musical RMS pulses
        let pulseA = Float(0.55 + 0.28 * sin(time * 7.5) * cos(time * 3.1))
        let pulseB = Float(0.45 + 0.30 * sin(time * 5.2 + 1.2))
        let pulseC = Float(0.50 + 0.26 * sin(time * 6.4 + 2.4) * sin(time * 2.3))

        let devices = [
            DemoDevice(id: "spk", name: "MacBook Pro Speakers", symbol: "laptopcomputer", isDefault: true),
            DemoDevice(id: "ap", name: "AirPods Pro", symbol: "airpodspro", isDefault: false),
            DemoDevice(id: "dac", name: "Studio Display Audio", symbol: "display", isDefault: false)
        ]

        let channels: [DemoChannel] = [
            DemoChannel(
                id: "spotify", name: "Spotify", icon: spotifyIcon,
                volume: 1.0, meterLevel: max(0.2, min(0.95, pulseA)),
                isMuted: false, isSoloed: isSolo, isDimmedBySolo: false,
                customDeviceName: nil, customDeviceSymbol: nil,
                isHighlighted: isSolo
            ),
            DemoChannel(
                id: "chrome", name: "Chrome", icon: chromeIcon,
                volume: chromeVol, meterLevel: isSolo ? 0 : max(0.15, min(0.85, pulseB)),
                isMuted: false, isSoloed: false, isDimmedBySolo: isSolo,
                customDeviceName: nil, customDeviceSymbol: nil,
                isHighlighted: time >= 0.9 && time < 3.4
            ),
            DemoChannel(
                id: "discord", name: "Discord", icon: discordIcon,
                volume: 0.82, meterLevel: isSolo ? 0 : max(0.15, min(0.88, pulseC)),
                isMuted: false, isSoloed: false, isDimmedBySolo: isSolo,
                customDeviceName: discordRouted ? "AirPods Pro" : nil,
                customDeviceSymbol: discordRouted ? "airpodspro" : nil,
                isHighlighted: time >= 3.5 && time < 5.7
            ),
            DemoChannel(
                id: "vlc", name: "VLC", icon: vlcIcon,
                volume: 0.65, meterLevel: (vlcMuted || isSolo) ? 0 : 0.42,
                isMuted: vlcMuted, isSoloed: false, isDimmedBySolo: isSolo,
                customDeviceName: nil, customDeviceSymbol: nil,
                isHighlighted: false
            )
        ]

        // Subtle caption pill on bottom-left explaining the live action
        let captionText: String = {
            if time < 3.5 { return "Per-app volume & live RMS meters" }
            if time < 6.0 { return "Route any app to AirPods or Speakers" }
            if time < 8.8 { return "One-click Solo & Mute" }
            return "Driverless · Pure Swift 6 · macOS 14.2+"
        }()

        ZStack(alignment: .top) {
            LinearGradient(
                colors: [
                    Color(red: 0.04, green: 0.06, blue: 0.14),
                    Color(red: 0.07, green: 0.13, blue: 0.28),
                    Color(red: 0.06, green: 0.09, blue: 0.19)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .overlay(
                RadialGradient(
                    colors: [Color(red: 0.14, green: 0.48, blue: 0.95).opacity(0.42), Color.clear],
                    center: UnitPoint(x: 0.72, y: 0.25),
                    startRadius: 20, endRadius: 340
                )
            )
            .overlay(
                RadialGradient(
                    colors: [Color(red: 0.42, green: 0.18, blue: 0.80).opacity(0.32), Color.clear],
                    center: UnitPoint(x: 0.18, y: 0.78),
                    startRadius: 20, endRadius: 320
                )
            )

            VStack(spacing: 0) {
                // macOS Menu Bar
                HStack(spacing: 13) {
                    Image(systemName: "apple.logo").font(.system(size: 13, weight: .semibold))
                    Text("Finder").font(.system(size: 12.5, weight: .semibold))
                    Text("File").font(.system(size: 12.5)).opacity(0.88)
                    Text("Edit").font(.system(size: 12.5)).opacity(0.88)
                    Text("View").font(.system(size: 12.5)).opacity(0.88)
                    Spacer()
                    MenuBarFaderGlyph()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(0.24 * popProgress)))
                    Image(systemName: "wifi").font(.system(size: 12, weight: .medium))
                    Image(systemName: "switch.2").font(.system(size: 12, weight: .medium))
                    Text("Sun Dec 20  9:41 PM").font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .frame(height: 28)
                .background(Color.black.opacity(0.35))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Color.white.opacity(0.10)).frame(height: 0.5)
                }

                HStack(alignment: .top) {
                    // Left branding & live feature callout
                    VStack(alignment: .leading, spacing: 10) {
                        Spacer()
                        Text("Decibel")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                        Text("Driverless per-app volume\nmixer for macOS.")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.72))
                            .lineSpacing(3)

                        HStack(spacing: 6) {
                            Circle()
                                .fill(Color(red: 0.30, green: 0.78, blue: 1.0))
                                .frame(width: 7, height: 7)
                            Text(captionText)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.92))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule(style: .continuous)
                                .fill(Color.white.opacity(0.10))
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.5))
                        )
                        .padding(.top, 6)
                        Spacer()
                    }
                    .padding(.leading, 32)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // Animated Popover
                    VStack(spacing: 10) {
                        // Master Card
                        VStack(spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "laptopcomputer")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 26, height: 26)
                                    .background(Circle().fill(Color.white.opacity(0.14)))
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Output").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.62))
                                    Text("MacBook Pro Speakers").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.white)
                                }
                                Spacer()
                                HStack(spacing: 3) {
                                    Text("\(devices.count)").font(.system(size: 10, weight: .semibold, design: .rounded)).monospacedDigit()
                                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 9.5, weight: .bold))
                                }
                                .foregroundStyle(.white.opacity(0.85))
                                .padding(.horizontal, 7).padding(.vertical, 4)
                                .background(Capsule().fill(Color.white.opacity(0.13)))
                            }
                            .padding(.horizontal, 7).padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.06)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5)))

                            HStack(spacing: 8) {
                                Image(systemName: "speaker.wave.2.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.82)).frame(width: 24, height: 24)
                                PillSlider(value: 0.72, meterLevel: 0, isDimmed: false)
                                Text("72%").font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit().foregroundStyle(.white.opacity(0.78)).frame(width: 34, alignment: .trailing)
                            }
                        }
                        .padding(11)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.075)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.13), lineWidth: 0.5)))

                        // Apps Card
                        VStack(spacing: 6) {
                            HStack {
                                Text("APPS").font(.system(size: 10.5, weight: .semibold)).tracking(0.6).foregroundStyle(.white.opacity(0.62))
                                Spacer()
                                if isSolo {
                                    Text("Clear Solo").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.black).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(Color(red: 1.0, green: 0.84, blue: 0.04)))
                                }
                                Text("Reset").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                            }
                            .padding(.horizontal, 4)

                            VStack(spacing: 2) {
                                ForEach(channels) { ch in
                                    let silenced = ch.isMuted || ch.isDimmedBySolo
                                    let hasCustom = ch.customDeviceName != nil
                                    HStack(spacing: 10) {
                                        ZStack(alignment: .bottomTrailing) {
                                            Image(nsImage: ch.icon).resizable().interpolation(.high).frame(width: 30, height: 30).opacity(silenced ? 0.42 : 1.0)
                                            if ch.isMuted {
                                                Image(systemName: "speaker.slash.circle.fill").font(.system(size: 13, weight: .semibold)).symbolRenderingMode(.palette).foregroundStyle(.white, Color(red: 1.0, green: 0.27, blue: 0.23)).offset(x: 3, y: 3)
                                            } else if ch.isSoloed {
                                                Text("S").font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(.black).frame(width: 14, height: 14).background(Circle().fill(Color(red: 1.0, green: 0.84, blue: 0.04))).offset(x: 3, y: 3)
                                            }
                                        }
                                        .frame(width: 32, height: 32)

                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack(spacing: 5) {
                                                Text(ch.name).font(.system(size: 12.5, weight: .medium)).foregroundStyle(silenced ? .white.opacity(0.5) : .white).lineLimit(1)
                                                Spacer(minLength: 4)
                                                HStack(spacing: 3.5) {
                                                    Image(systemName: ch.customDeviceSymbol ?? "laptopcomputer").font(.system(size: 9.5, weight: .semibold))
                                                    Text(ch.customDeviceName ?? "Default").font(.system(size: 9.5, weight: .medium)).lineLimit(1)
                                                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 7.5, weight: .bold)).opacity(0.75)
                                                }
                                                .foregroundStyle(hasCustom ? Color(red: 0.40, green: 0.80, blue: 1.0) : .white.opacity(0.82))
                                                .padding(.horizontal, 6).frame(height: 18)
                                                .background(Capsule().fill(hasCustom ? Color(red: 0.22, green: 0.62, blue: 1.0).opacity(0.26) : Color.white.opacity(0.11)).overlay(Capsule().strokeBorder(hasCustom ? Color(red: 0.40, green: 0.80, blue: 1.0).opacity(0.48) : Color.white.opacity(0.15), lineWidth: 0.5)))

                                                if ch.isSoloed || ch.isHighlighted {
                                                    Text("S").font(.system(size: 9.5, weight: .bold, design: .rounded)).foregroundStyle(ch.isSoloed ? .black : .white.opacity(0.8)).frame(width: 18, height: 16).background(RoundedRectangle(cornerRadius: 4).fill(ch.isSoloed ? Color(red: 1.0, green: 0.84, blue: 0.04) : Color.white.opacity(0.14)))
                                                }

                                                Text(ch.isMuted ? "Muted" : (ch.isDimmedBySolo ? "Dimmed" : "\(Int(round(ch.volume * 100)))%"))
                                                    .font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit()
                                                    .foregroundStyle(ch.isMuted ? Color(red: 1.0, green: 0.35, blue: 0.32) : .white.opacity(0.75))
                                                    .frame(minWidth: 38, alignment: .trailing)
                                            }
                                            PillSlider(value: ch.volume, meterLevel: silenced ? 0 : ch.meterLevel, isDimmed: silenced)
                                        }
                                    }
                                    .padding(.horizontal, 10).padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(ch.isHighlighted ? Color.white.opacity(0.08) : Color.clear))
                                }
                            }
                            .padding(4)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.075)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.13), lineWidth: 0.5)))
                        }

                        HStack {
                            Text("Decibel").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.62))
                            Spacer()
                            Image(systemName: "ellipsis.circle").font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.62))
                        }
                        .padding(.horizontal, 4).padding(.top, 2)
                    }
                    .padding(12)
                    .frame(width: 348)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(Color(red: 0.12, green: 0.13, blue: 0.16).opacity(0.88))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.22), lineWidth: 0.75))
                            .shadow(color: .black.opacity(0.60), radius: 30, x: 0, y: 16)
                    )
                    .scaleEffect(0.95 + 0.05 * popProgress, anchor: .top)
                    .opacity(popProgress)
                    .padding(.top, 12)
                    .padding(.trailing, 42)
                }

                Spacer()
            }
        }
        .frame(width: 720, height: 500)
        .environment(\.colorScheme, .dark)
    }
}

MainActor.assumeIsolated {
    let spotifyIcon = appIcon(paths: ["/Applications/Spotify.app"], fallbackSymbol: "music.note", fallbackColor: NSColor(red: 0.11, green: 0.73, blue: 0.33, alpha: 1))
    let chromeIcon = appIcon(paths: ["/Applications/Google Chrome.app", "/Applications/Safari.app"], fallbackSymbol: "globe", fallbackColor: NSColor(red: 0.18, green: 0.52, blue: 0.96, alpha: 1))
    let discordIcon = appIcon(paths: ["/Applications/Discord.app", "/System/Applications/Messages.app"], fallbackSymbol: "bubble.left.and.bubble.right.fill", fallbackColor: NSColor(red: 0.35, green: 0.40, blue: 0.95, alpha: 1))
    let vlcIcon = appIcon(paths: ["/Applications/VLC.app", "/System/Applications/QuickTime Player.app"], fallbackSymbol: "play.rectangle.fill", fallbackColor: NSColor(red: 0.95, green: 0.48, blue: 0.12, alpha: 1))

    let fps = 30
    let duration = 10.5
    let totalFrames = Int(Double(fps) * duration)
    let pxWidth = 1440
    let pxHeight = 1000

    let pipe = Pipe()
    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: ffmpegPath)
    proc.arguments = [
        "-y", "-loglevel", "error",
        "-f", "rawvideo", "-pixel_format", "rgba",
        "-video_size", "\(pxWidth)x\(pxHeight)",
        "-framerate", "\(fps)",
        "-i", "-",
        "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", "18",
        "-movflags", "+faststart",
        mp4Path
    ]
    proc.standardInput = pipe
    try! proc.run()

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bytesPerRow = pxWidth * 4
    var rawBuffer = Data(count: pxHeight * bytesPerRow)

    for frame in 0..<totalFrames {
        let t = Double(frame) / Double(fps)
        let view = DemoFrameView(
            time: t,
            spotifyIcon: spotifyIcon,
            chromeIcon: chromeIcon,
            discordIcon: discordIcon,
            vlcIcon: vlcIcon
        )
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2.0
        guard let cg = renderer.cgImage else { continue }

        rawBuffer.withUnsafeMutableBytes { ptr in
            guard let ctx = CGContext(
                data: ptr.baseAddress,
                width: pxWidth,
                height: pxHeight,
                bitsPerComponent: 8,
                bytesPerRow: bytesPerRow,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: pxWidth, height: pxHeight))
        }
        pipe.fileHandleForWriting.write(rawBuffer)
    }

    pipe.fileHandleForWriting.closeFile()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else {
        fputs("ffmpeg MP4 encode failed\n", stderr)
        exit(1)
    }
    print("Rendered MP4: \(mp4Path)")

    // Generate crisp palette-optimized GIF for GitHub README (720px wide, 15fps)
    let gifProc = Process()
    gifProc.executableURL = URL(fileURLWithPath: ffmpegPath)
    gifProc.arguments = [
        "-y", "-loglevel", "error",
        "-i", mp4Path,
        "-vf", "fps=15,scale=720:-1:flags=lanczos,split[s0][s1];[s0]palettegen=max_colors=128[p];[s1][p]paletteuse=dither=bayer:bayer_scale=3",
        gifPath
    ]
    try! gifProc.run()
    gifProc.waitUntilExit()
    guard gifProc.terminationStatus == 0 else {
        fputs("ffmpeg GIF encode failed\n", stderr)
        exit(1)
    }
    print("Rendered GIF: \(gifPath)")
}
