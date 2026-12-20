import SwiftUI
import CoreAudio
import ServiceManagement
import DecibelCore

/// Observable UI state for the Control Center popover (kept in an ObservableObject so Decibel
/// builds cleanly with Swift Command Line Tools without requiring Xcode's SwiftUIMacros plugin).
@MainActor
final class PopoverUIState: ObservableObject {
    @Published var showDevicePicker: Bool = false
    @Published var hoveredAppID: String?
    @Published var isHoveringMasterSlider: Bool = false
    @Published var isHoveringOutputHeader: Bool = false
    @Published var allowBoost: Bool {
        didSet { UserDefaults.standard.set(allowBoost, forKey: "Decibel.AllowBoost") }
    }
    @Published var launchAtLogin: Bool

    init() {
        self.allowBoost = UserDefaults.standard.bool(forKey: "Decibel.AllowBoost")
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
    }

    func toggleLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }
}

/// Main Control Center-style popover for Decibel.
struct MixerPopoverView: View {
    @ObservedObject var engine: MixerEngine
    @ObservedObject var uiState: PopoverUIState

    private var hasAnyCustomMix: Bool {
        engine.channels.contains {
            abs($0.volume - 1.0) > 0.01 || $0.isMuted || $0.isSoloed || $0.customOutputDeviceUID != nil
        }
    }

    private var hasSoloActive: Bool {
        engine.channels.contains { $0.isSoloed }
    }

    var body: some View {
        VStack(spacing: 10) {
            masterCard

            if engine.permissionState == .needsPermission {
                permissionBanner
            }

            appsSection

            footerBar
        }
        .padding(12)
        .frame(width: 332)
        .background(VisualEffectBackground(material: .popover, blendingMode: .behindWindow))
    }

    // MARK: - Master Volume & Output Switcher Card

    private var masterCard: some View {
        VStack(spacing: 10) {
            // Tactile output device switcher button
            Button {
                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                    uiState.showDevicePicker.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: AudioDeviceSymbol.symbolName(for: engine.defaultOutputDevice))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.primary.opacity(0.11)))

                    VStack(alignment: .leading, spacing: 1) {
                        Text("Output")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(engine.defaultOutputDevice?.name ?? "System Output")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    Spacer()

                    HStack(spacing: 3) {
                        if engine.outputDevices.count > 1 {
                            Text("\(engine.outputDevices.count)")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                        Image(systemName: uiState.showDevicePicker ? "chevron.up" : "chevron.up.chevron.down")
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(
                        Capsule(style: .continuous)
                            .fill(Color.primary.opacity(uiState.showDevicePicker ? 0.14 : 0.08))
                    )
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(uiState.isHoveringOutputHeader || uiState.showDevicePicker ? 0.07 : 0.035))
                        .overlay(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                        )
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                withAnimation(.easeInOut(duration: 0.12)) {
                    uiState.isHoveringOutputHeader = hovering
                }
            }

            // Inline expandable output device picker
            if uiState.showDevicePicker {
                VStack(spacing: 3) {
                    ForEach(engine.outputDevices) { device in
                        Button {
                            engine.selectOutputDevice(device)
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                                uiState.showDevicePicker = false
                            }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: AudioDeviceSymbol.symbolName(for: device))
                                    .font(.system(size: 12))
                                    .foregroundStyle(device.isDefault ? Color.accentColor : .secondary)
                                    .frame(width: 18)

                                Text(device.name)
                                    .font(.system(size: 12, weight: device.isDefault ? .semibold : .regular))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)

                                Spacer()

                                if device.isDefault {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(device.isDefault ? Color.accentColor.opacity(0.14) : Color.clear)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Master volume slider row
            HStack(spacing: 8) {
                Button {
                    engine.toggleMasterMute()
                } label: {
                    Image(systemName: masterSpeakerSymbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(engine.isMasterMuted ? .red : .secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help(engine.isMasterMuted ? "Unmute system audio" : "Mute system audio")

                ControlCenterSlider(
                    value: engine.masterVolume,
                    range: 0.0...1.0,
                    isDimmed: engine.isMasterMuted || engine.masterVolume <= 0.001,
                    isHighlighted: uiState.isHoveringMasterSlider,
                    onEditingChanged: { newVal in
                        engine.setMasterVolume(newVal)
                    },
                    onHoverChanged: { hovering in
                        uiState.isHoveringMasterSlider = hovering
                    }
                )

                Text(engine.isMasterMuted ? "Off" : "\(Int(round(engine.masterVolume * 100)))%")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 34, alignment: .trailing)
            }
        }
        .padding(11)
        .background(cardBackground)
    }

    // MARK: - Permission Onboarding Banner

    private var permissionBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.badge.exclamationmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.orange)
                Text("System Audio Permission Needed")
                    .font(.system(size: 12.5, weight: .semibold))
            }

            Text("Allow Decibel under Privacy & Security → Screen & System Audio Recording (“System Audio Recording Only”) to adjust per-app volume locally.")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Button("Open System Settings") {
                    engine.openSystemAudioSettings()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Button("Retry") {
                    engine.refreshAll()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.orange.opacity(0.12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.28), lineWidth: 0.75)
                )
        )
    }

    // MARK: - Active Apps Mixer List

    private var appsSection: some View {
        VStack(spacing: 6) {
            HStack {
                Text("APPS")
                    .font(.system(size: 10.5, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)

                Spacer()

                if hasSoloActive {
                    Button {
                        engine.clearSolo()
                    } label: {
                        Text("Clear Solo")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.black)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.yellow))
                    }
                    .buttonStyle(.plain)
                }

                if hasAnyCustomMix {
                    Button {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            engine.resetAllAppVolumes()
                        }
                    } label: {
                        Text("Reset")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)

            if engine.channels.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "waveform")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(.tertiary)
                    Text("No apps playing audio")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("Start playing media in Chrome, Spotify, or any app to mix it here.")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(cardBackground)
            } else {
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(engine.channels) { channel in
                            AppChannelRow(
                                channel: channel,
                                outputDevices: engine.outputDevices,
                                defaultOutputDevice: engine.defaultOutputDevice,
                                allowBoost: uiState.allowBoost,
                                isHovering: uiState.hoveredAppID == channel.id,
                                onHoverChanged: { hovering in
                                    if hovering {
                                        uiState.hoveredAppID = channel.id
                                    } else if uiState.hoveredAppID == channel.id {
                                        uiState.hoveredAppID = nil
                                    }
                                },
                                onVolumeChange: { newVolume in
                                    engine.setAppVolume(appID: channel.id, volume: newVolume)
                                },
                                onToggleMute: {
                                    engine.toggleMute(appID: channel.id)
                                },
                                onToggleSolo: {
                                    engine.toggleSolo(appID: channel.id)
                                },
                                onSelectOutputDevice: { deviceUID in
                                    engine.setAppOutputDevice(appID: channel.id, deviceUID: deviceUID)
                                }
                            )
                        }
                    }
                    .padding(4)
                }
                .frame(maxHeight: 280)
                .background(cardBackground)
            }
        }
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack(spacing: 8) {
            Text("Decibel")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)

            Spacer()

            Menu {
                Toggle("Volume Boost (up to 150%)", isOn: $uiState.allowBoost)

                Toggle("Launch at Login", isOn: Binding(
                    get: { uiState.launchAtLogin },
                    set: { enabled in
                        uiState.toggleLaunchAtLogin(enabled)
                    }
                ))

                Divider()

                Button("System Audio Settings…") {
                    engine.openSystemAudioSettings()
                }

                Divider()

                Button("Quit Decibel") {
                    engine.stopAllTaps()
                    NSApplication.shared.terminate(nil)
                }
                .keyboardShortcut("q")
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
    }

    // MARK: - Helpers

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.primary.opacity(0.045))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            )
    }

    private var masterSpeakerSymbol: String {
        if engine.isMasterMuted || engine.masterVolume <= 0.001 {
            return "speaker.slash.fill"
        } else if engine.masterVolume < 0.35 {
            return "speaker.wave.1.fill"
        } else if engine.masterVolume < 0.72 {
            return "speaker.wave.2.fill"
        } else {
            return "speaker.wave.3.fill"
        }
    }
}

/// Native AppKit vibrancy backdrop for a crisp Control Center popover look.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}
