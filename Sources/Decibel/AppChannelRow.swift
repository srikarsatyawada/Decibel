import SwiftUI
import AppKit
import CoreAudio
import DecibelCore

/// Maps an `AudioOutputDevice` to a crisp native SF Symbol.
enum AudioDeviceSymbol {
    static func symbolName(for device: AudioOutputDevice?) -> String {
        guard let device else { return "hifispeaker.fill" }
        let lower = device.name.lowercased()
        if lower.contains("airpods pro") { return "airpodspro" }
        if lower.contains("airpods max") { return "airpodsmax" }
        if lower.contains("airpods") { return "airpods" }
        if lower.contains("headphone") || lower.contains("beats") { return "headphones" }
        if lower.contains("macbook") || lower.contains("speakers") { return "laptopcomputer" }
        switch device.transportType {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return "headphones"
        case kAudioDeviceTransportTypeAirPlay:
            return "airplayaudio"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return "display"
        case kAudioDeviceTransportTypeUSB:
            return "cable.connector"
        default:
            return "hifispeaker.fill"
        }
    }
}

/// Caches resolved `NSImage` app icons by app ID so the 25 Hz meter updates never reload icons.
@MainActor
final class AppIconCache {
    static let shared = AppIconCache()
    private var cache: [String: NSImage] = [:]

    func icon(for app: AudioApp) -> NSImage {
        if let cached = cache[app.id] {
            return cached
        }
        let image: NSImage
        if let bundlePath = app.appBundlePath {
            image = NSWorkspace.shared.icon(forFile: bundlePath)
        } else if let runningIcon = NSRunningApplication(processIdentifier: app.primaryPID)?.icon {
            image = runningIcon
        } else {
            image = NSImage(systemSymbolName: "app.fill", accessibilityDescription: app.name)
                ?? NSImage()
        }
        image.size = NSSize(width: 28, height: 28)
        cache[app.id] = image
        return image
    }
}

/// A single per-app mixer channel row with click-to-mute icon, Option-click/button solo,
/// per-app output routing menu, live percentage badge, and a Control Center pill slider with integrated RMS meter.
struct AppChannelRow: View {
    let channel: AppChannelState
    let outputDevices: [AudioOutputDevice]
    let defaultOutputDevice: AudioOutputDevice?
    let allowBoost: Bool
    let isHovering: Bool
    let onHoverChanged: (Bool) -> Void
    let onVolumeChange: (Float) -> Void
    let onToggleMute: () -> Void
    let onToggleSolo: () -> Void
    let onSelectOutputDevice: (String?) -> Void

    private var isSilenced: Bool {
        channel.isMuted || channel.isEffectivelySilencedBySolo || channel.volume <= 0.001
    }

    private var activeCustomDevice: AudioOutputDevice? {
        guard let uid = channel.customOutputDeviceUID else { return nil }
        return outputDevices.first(where: { $0.uid == uid })
    }

    private var isRoutedToCustomDevice: Bool {
        guard let custom = activeCustomDevice else { return false }
        return custom.uid != defaultOutputDevice?.uid
    }

    private var percentageLabel: String {
        if channel.isMuted {
            return "Muted"
        }
        if channel.isEffectivelySilencedBySolo {
            return "Dimmed"
        }
        return "\(Int(round(channel.volume * 100)))%"
    }

    var body: some View {
        HStack(spacing: 10) {
            // App icon button: click to mute, Option-click to solo
            Button {
                if NSEvent.modifierFlags.contains(.option) {
                    onToggleSolo()
                } else {
                    onToggleMute()
                }
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    Image(nsImage: AppIconCache.shared.icon(for: channel.app))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 30, height: 30)
                        .opacity(isSilenced ? 0.38 : 1.0)
                        .scaleEffect(isHovering ? 1.04 : 1.0)
                        .animation(.spring(response: 0.22, dampingFraction: 0.75), value: isHovering)

                    if channel.isMuted {
                        Image(systemName: "speaker.slash.circle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .red)
                            .offset(x: 3, y: 3)
                    } else if channel.isSoloed {
                        Text("S")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(.black)
                            .frame(width: 14, height: 14)
                            .background(Circle().fill(Color.yellow))
                            .shadow(color: .black.opacity(0.25), radius: 1, x: 0, y: 1)
                            .offset(x: 3, y: 3)
                    }
                }
                .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .help("Click to mute · Option-click to solo")

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Text(channel.app.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(isSilenced ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 4)

                    // Per-app output device routing pill (always visible when output devices are available)
                    if !outputDevices.isEmpty {
                        Menu {
                            Button {
                                onSelectOutputDevice(nil)
                            } label: {
                                let defaultLabel = defaultOutputDevice.map { "System Default (\($0.name))" } ?? "System Default"
                                if channel.customOutputDeviceUID == nil {
                                    Label(defaultLabel, systemImage: "checkmark")
                                } else {
                                    Text(defaultLabel)
                                }
                            }

                            Divider()

                            ForEach(outputDevices) { device in
                                Button {
                                    onSelectOutputDevice(device.uid)
                                } label: {
                                    if channel.customOutputDeviceUID == device.uid {
                                        Label(device.name, systemImage: "checkmark")
                                    } else {
                                        Label(device.name, systemImage: AudioDeviceSymbol.symbolName(for: device))
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 3.5) {
                                Image(systemName: AudioDeviceSymbol.symbolName(for: activeCustomDevice ?? defaultOutputDevice))
                                    .font(.system(size: 9.5, weight: .semibold))

                                Text(isRoutedToCustomDevice
                                     ? shortDeviceName(activeCustomDevice?.name ?? "Output")
                                     : "Default")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .lineLimit(1)

                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 7.5, weight: .bold))
                                    .opacity(0.7)
                            }
                            .foregroundStyle(isRoutedToCustomDevice ? Color.accentColor : .primary.opacity(0.75))
                            .padding(.horizontal, 6)
                            .frame(height: 18)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(isRoutedToCustomDevice
                                          ? Color.accentColor.opacity(0.16)
                                          : Color.primary.opacity(isHovering ? 0.11 : 0.07))
                                    .overlay(
                                        Capsule(style: .continuous)
                                            .strokeBorder(
                                                isRoutedToCustomDevice
                                                    ? Color.accentColor.opacity(0.35)
                                                    : Color.primary.opacity(0.10),
                                                lineWidth: 0.5
                                            )
                                    )
                            )
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help(isRoutedToCustomDevice
                              ? "Routed to \(activeCustomDevice?.name ?? "Custom Output") — click to switch"
                              : "Output: System Default — click to route \(channel.app.name) to another device")
                    }

                    // Subtle Solo pill button (visible on hover or when soloed)
                    if isHovering || channel.isSoloed {
                        Button {
                            onToggleSolo()
                        } label: {
                            Text("S")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundStyle(channel.isSoloed ? .black : .secondary)
                                .frame(width: 18, height: 16)
                                .background(
                                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                                        .fill(channel.isSoloed ? Color.yellow : Color.primary.opacity(0.10))
                                )
                        }
                        .buttonStyle(.plain)
                        .help(channel.isSoloed ? "Unsolo \(channel.app.name)" : "Solo \(channel.app.name)")
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }

                    Text(percentageLabel)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(channel.isMuted ? .red.opacity(0.85) : .secondary)
                        .frame(minWidth: 38, alignment: .trailing)
                }

                ControlCenterSlider(
                    value: channel.volume,
                    range: 0.0...(allowBoost ? 1.5 : 1.0),
                    meterLevel: isSilenced ? 0.0 : channel.meterLevel,
                    isDimmed: isSilenced,
                    isBoosted: allowBoost,
                    isHighlighted: isHovering,
                    onEditingChanged: { newValue in
                        onVolumeChange(newValue)
                    },
                    onDoubleTap: {
                        onVolumeChange(1.0)
                    }
                )
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(isHovering ? Color.primary.opacity(0.055) : Color.clear)
        )
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                onHoverChanged(hovering)
            }
        }
    }

    private func shortDeviceName(_ name: String) -> String {
        if name.count <= 12 { return name }
        if name.lowercased().contains("macbook") { return "Speakers" }
        return String(name.prefix(10)) + "…"
    }
}
