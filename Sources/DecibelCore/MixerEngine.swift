import Foundation
import CoreAudio
import AppKit

/// Pure routing logic for computing an app channel's effective linear gain
/// given its volume slider, mute state, and whether any channel in the mixer is soloed.
public enum MixerRoutingLogic: Sendable {
    public static func effectiveLinearGain(
        sliderVolume: Float,
        isMuted: Bool,
        isSoloed: Bool,
        anyChannelSoloed: Bool
    ) -> Float {
        if isMuted {
            return 0.0
        }
        if anyChannelSoloed && !isSoloed {
            return 0.0
        }
        return AudioDSP.sliderToLinearGain(sliderVolume)
    }

    /// Resolves which output device UID an app should route to, falling back gracefully to
    /// the system default if the preferred custom device is disconnected.
    public static func resolvedOutputDeviceUID(
        customOutputDeviceUID: String?,
        availableDeviceUIDs: Set<String>,
        defaultOutputDeviceUID: String
    ) -> String {
        if let customUID = customOutputDeviceUID, availableDeviceUIDs.contains(customUID) {
            return customUID
        }
        return defaultOutputDeviceUID
    }
}

/// Snapshot of a single app row in the mixer UI.
public struct AppChannelState: Identifiable, Equatable, Sendable {
    public let id: String
    public let app: AudioApp
    public var volume: Float
    public var isMuted: Bool
    public var isSoloed: Bool
    public var meterLevel: Float
    public var isEffectivelySilencedBySolo: Bool
    /// `nil` means follow the macOS System Default output device.
    public var customOutputDeviceUID: String?

    public init(
        app: AudioApp,
        volume: Float = 1.0,
        isMuted: Bool = false,
        isSoloed: Bool = false,
        meterLevel: Float = 0.0,
        isEffectivelySilencedBySolo: Bool = false,
        customOutputDeviceUID: String? = nil
    ) {
        self.id = app.id
        self.app = app
        self.volume = volume
        self.isMuted = isMuted
        self.isSoloed = isSoloed
        self.meterLevel = meterLevel
        self.isEffectivelySilencedBySolo = isEffectivelySilencedBySolo
        self.customOutputDeviceUID = customOutputDeviceUID
    }
}

public enum AudioPermissionState: Equatable, Sendable {
    case unknown
    case granted
    case needsPermission
}

/// Central controller for Decibel's per-app mixer, master volume, output device switching,
/// CoreAudio Process Tap lifecycle, and real-time level metering.
@MainActor
public final class MixerEngine: ObservableObject {
    @Published public private(set) var channels: [AppChannelState] = []
    @Published public private(set) var outputDevices: [AudioOutputDevice] = []
    @Published public private(set) var defaultOutputDevice: AudioOutputDevice?
    @Published public var masterVolume: Float = 0.5
    @Published public var isMasterMuted: Bool = false
    @Published public private(set) var permissionState: AudioPermissionState = .unknown
    @Published public private(set) var lastErrorMessage: String?

    /// When true (e.g. while the menu bar popover is open), Decibel polls live meters at ~25 Hz
    /// and pre-warms taps for visible active audio apps.
    public var isPopoverOpen: Bool = false {
        didSet {
            guard isPopoverOpen != oldValue else { return }
            updateMeterTimer()
            if isPopoverOpen {
                refreshAll()
            } else {
                syncTaps()
            }
        }
    }

    private struct StoredAppPrefs: Codable {
        var volume: Float
        var isMuted: Bool
        var outputDeviceUID: String?
    }

    private var appPrefs: [String: StoredAppPrefs] = [:]
    private var soloedAppIDs: Set<String> = []
    private var activeTaps: [String: ProcessTap] = [:]
    private var lastSeenActiveAt: [String: Date] = [:]
    private var knownApps: [String: AudioApp] = [:]

    private var discoveryTask: Task<Void, Never>?
    private var meterTask: Task<Void, Never>?
    private var defaultDeviceListenerBlock: AudioObjectPropertyListenerBlock?
    private var devicesListenerBlock: AudioObjectPropertyListenerBlock?
    private var processListListenerBlock: AudioObjectPropertyListenerBlock?

    private let gracePeriodSeconds: TimeInterval = 3.0
    private let prefsDefaultsKey = "Decibel.SavedAppVolumes.v1"

    public init() {
        loadSavedPreferences()
        refreshOutputDevicesAndMaster()
        refreshDiscoveredApps()
        installCoreAudioListeners()
        startDiscoveryTimer()
    }

    deinit {
        discoveryTask?.cancel()
        meterTask?.cancel()
        for tap in activeTaps.values {
            tap.stop()
        }
    }

    // MARK: - User Actions

    public func setAppVolume(appID: String, volume: Float) {
        let clamped = max(0.0, min(volume, 1.5))
        var prefs = appPrefs[appID] ?? StoredAppPrefs(volume: 1.0, isMuted: false)
        prefs.volume = clamped
        if clamped > 0.001 && prefs.isMuted {
            prefs.isMuted = false
        }
        appPrefs[appID] = prefs
        savePreferences()

        if let idx = channels.firstIndex(where: { $0.id == appID }) {
            channels[idx].volume = clamped
            channels[idx].isMuted = prefs.isMuted
        }
        applyEffectiveGains()
    }

    public func toggleMute(appID: String) {
        var prefs = appPrefs[appID] ?? StoredAppPrefs(volume: 1.0, isMuted: false)
        prefs.isMuted.toggle()
        appPrefs[appID] = prefs
        savePreferences()

        if let idx = channels.firstIndex(where: { $0.id == appID }) {
            channels[idx].isMuted = prefs.isMuted
        }
        applyEffectiveGains()
    }

    public func toggleSolo(appID: String) {
        if soloedAppIDs.contains(appID) {
            soloedAppIDs.remove(appID)
        } else {
            soloedAppIDs.insert(appID)
        }
        updateSoloFlagsInChannels()
        applyEffectiveGains()
    }

    public func clearSolo() {
        guard !soloedAppIDs.isEmpty else { return }
        soloedAppIDs.removeAll()
        updateSoloFlagsInChannels()
        applyEffectiveGains()
    }

    public func setAppOutputDevice(appID: String, deviceUID: String?) {
        var prefs = appPrefs[appID] ?? StoredAppPrefs(volume: 1.0, isMuted: false, outputDeviceUID: nil)
        prefs.outputDeviceUID = deviceUID
        appPrefs[appID] = prefs
        savePreferences()

        if let idx = channels.firstIndex(where: { $0.id == appID }) {
            channels[idx].customOutputDeviceUID = deviceUID
        }
        syncTaps()
    }

    public func resetAllAppVolumes() {
        soloedAppIDs.removeAll()
        for key in appPrefs.keys {
            appPrefs[key] = StoredAppPrefs(volume: 1.0, isMuted: false, outputDeviceUID: nil)
        }
        savePreferences()
        for idx in channels.indices {
            channels[idx].volume = 1.0
            channels[idx].isMuted = false
            channels[idx].isSoloed = false
            channels[idx].isEffectivelySilencedBySolo = false
            channels[idx].customOutputDeviceUID = nil
        }
        applyEffectiveGains()
    }

    public func setMasterVolume(_ volume: Float) {
        let clamped = max(0.0, min(1.0, volume))
        masterVolume = clamped
        if clamped > 0.001 && isMasterMuted {
            isMasterMuted = false
            AudioOutputManager.setMasterMuted(false)
        }
        AudioOutputManager.setMasterVolume(clamped)
    }

    public func toggleMasterMute() {
        let next = !isMasterMuted
        isMasterMuted = next
        AudioOutputManager.setMasterMuted(next)
    }

    public func selectOutputDevice(_ device: AudioOutputDevice) {
        guard device.id != defaultOutputDevice?.id else { return }
        if AudioOutputManager.setDefaultOutputDevice(device.id) {
            refreshOutputDevicesAndMaster()
            rebuildAllTapsForNewOutputDevice()
        }
    }

    public func openSystemAudioSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    public func refreshAll() {
        refreshOutputDevicesAndMaster()
        refreshDiscoveredApps()
    }

    public func stopAllTaps() {
        for tap in activeTaps.values {
            tap.stop()
        }
        activeTaps.removeAll()
    }

    // MARK: - Discovery & Tap Sync

    private func refreshOutputDevicesAndMaster() {
        let devices = AudioOutputManager.listOutputDevices()
        outputDevices = devices
        defaultOutputDevice = devices.first(where: { $0.isDefault }) ?? devices.first
        masterVolume = AudioOutputManager.getMasterVolume()
        isMasterMuted = AudioOutputManager.isMasterMuted()
    }

    private func refreshDiscoveredApps() {
        let now = Date()
        let activeApps = AudioProcessDiscovery.discoverApps(includeInactive: false)

        for app in activeApps {
            knownApps[app.id] = app
            lastSeenActiveAt[app.id] = now
        }

        // Prune apps that have been silent longer than the grace period
        let expiredIDs = lastSeenActiveAt.compactMap { id, lastSeen -> String? in
            now.timeIntervalSince(lastSeen) > gracePeriodSeconds ? id : nil
        }
        for id in expiredIDs {
            lastSeenActiveAt.removeValue(forKey: id)
            knownApps.removeValue(forKey: id)
            soloedAppIDs.remove(id)
            if let tap = activeTaps.removeValue(forKey: id) {
                tap.stop()
            }
        }

        let anySoloed = !soloedAppIDs.isEmpty
        let sortedApps = knownApps.values.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }

        channels = sortedApps.map { app in
            let prefs = appPrefs[app.id] ?? StoredAppPrefs(volume: 1.0, isMuted: false, outputDeviceUID: nil)
            let isSoloed = soloedAppIDs.contains(app.id)
            let meter = activeTaps[app.id]?.meterLevel ?? 0.0
            return AppChannelState(
                app: app,
                volume: prefs.volume,
                isMuted: prefs.isMuted,
                isSoloed: isSoloed,
                meterLevel: meter,
                isEffectivelySilencedBySolo: anySoloed && !isSoloed,
                customOutputDeviceUID: prefs.outputDeviceUID
            )
        }

        syncTaps()
    }

    private func syncTaps() {
        guard let defaultOutputUID = AudioOutputManager.defaultOutputDeviceUID() else {
            return
        }

        let availableUIDs = Set(outputDevices.map(\.uid))
        let anySoloed = !soloedAppIDs.isEmpty
        var desiredAppIDs = Set<String>()

        for channel in channels {
            let effectiveGain = MixerRoutingLogic.effectiveLinearGain(
                sliderVolume: channel.volume,
                isMuted: channel.isMuted,
                isSoloed: channel.isSoloed,
                anyChannelSoloed: anySoloed
            )

            let targetOutputUID = MixerRoutingLogic.resolvedOutputDeviceUID(
                customOutputDeviceUID: channel.customOutputDeviceUID,
                availableDeviceUIDs: availableUIDs,
                defaultOutputDeviceUID: defaultOutputUID
            )
            let hasCustomRouting = targetOutputUID != defaultOutputUID

            // Keep a tap running if:
            // - the user adjusted volume away from 100%, muted, soloed another app, or routed to another output device, OR
            // - the popover is currently open (for live level meters and glitch-free instant dragging).
            let needsAudioModification = abs(effectiveGain - 1.0) > 0.002 || hasCustomRouting
            let shouldTap = !channel.app.processObjectIDs.isEmpty && (needsAudioModification || isPopoverOpen)

            if shouldTap {
                desiredAppIDs.insert(channel.id)
                ensureTap(
                    for: channel.app,
                    outputDeviceUID: targetOutputUID,
                    linearGain: effectiveGain
                )
            }
        }

        // Tear down taps no longer needed
        for (appID, tap) in activeTaps where !desiredAppIDs.contains(appID) {
            tap.stop()
            activeTaps.removeValue(forKey: appID)
        }
    }

    private func ensureTap(for app: AudioApp, outputDeviceUID: String, linearGain: Float) {
        if let existing = activeTaps[app.id] {
            if existing.processObjectIDs == app.processObjectIDs && existing.outputDeviceUID == outputDeviceUID {
                existing.setLinearGain(linearGain)
                return
            }
            // Process IDs or output device changed — recreate cleanly
            existing.stop()
            activeTaps.removeValue(forKey: app.id)
        }

        let tap = ProcessTap(
            appID: app.id,
            processObjectIDs: app.processObjectIDs,
            outputDeviceUID: outputDeviceUID,
            initialLinearGain: linearGain
        )
        do {
            try tap.start()
            activeTaps[app.id] = tap
            if permissionState != .granted {
                permissionState = .granted
            }
            lastErrorMessage = nil
        } catch let error as AudioEngineError {
            if case .permissionDenied = error {
                permissionState = .needsPermission
            } else if case .tapCreationFailed = error {
                permissionState = .needsPermission
            }
            lastErrorMessage = error.localizedDescription
        } catch {
            lastErrorMessage = error.localizedDescription
        }
    }

    private func applyEffectiveGains() {
        let anySoloed = !soloedAppIDs.isEmpty
        for channel in channels {
            let gain = MixerRoutingLogic.effectiveLinearGain(
                sliderVolume: channel.volume,
                isMuted: channel.isMuted,
                isSoloed: channel.isSoloed,
                anyChannelSoloed: anySoloed
            )
            activeTaps[channel.id]?.setLinearGain(gain)
        }
        syncTaps()
    }

    private func updateSoloFlagsInChannels() {
        let anySoloed = !soloedAppIDs.isEmpty
        for idx in channels.indices {
            let isSolo = soloedAppIDs.contains(channels[idx].id)
            channels[idx].isSoloed = isSolo
            channels[idx].isEffectivelySilencedBySolo = anySoloed && !isSolo
        }
    }

    private func rebuildAllTapsForNewOutputDevice() {
        stopAllTaps()
        syncTaps()
    }

    // MARK: - Timers & CoreAudio Listeners

    private func startDiscoveryTimer() {
        discoveryTask?.cancel()
        discoveryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { break }
                self.refreshDiscoveredApps()
                if self.isPopoverOpen {
                    self.masterVolume = AudioOutputManager.getMasterVolume()
                    self.isMasterMuted = AudioOutputManager.isMasterMuted()
                }
            }
        }
    }

    private func updateMeterTimer() {
        meterTask?.cancel()
        meterTask = nil

        guard isPopoverOpen else { return }

        meterTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled, let self else { break }
                self.pollMeters()
            }
        }
    }

    private func pollMeters() {
        for idx in channels.indices {
            let id = channels[idx].id
            let level = activeTaps[id]?.meterLevel ?? 0.0
            if abs(channels[idx].meterLevel - level) > 0.005 || (level == 0.0 && channels[idx].meterLevel != 0.0) {
                channels[idx].meterLevel = level
            }
        }
    }

    private func installCoreAudioListeners() {
        let systemObj = AudioObjectID(kAudioObjectSystemObject)

        var defaultDeviceAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let defaultBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.refreshOutputDevicesAndMaster()
                self?.rebuildAllTapsForNewOutputDevice()
            }
        }
        defaultDeviceListenerBlock = defaultBlock
        AudioObjectAddPropertyListenerBlock(systemObj, &defaultDeviceAddr, DispatchQueue.main, defaultBlock)

        var devicesAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let devicesBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.refreshOutputDevicesAndMaster()
                self?.syncTaps()
            }
        }
        devicesListenerBlock = devicesBlock
        AudioObjectAddPropertyListenerBlock(systemObj, &devicesAddr, DispatchQueue.main, devicesBlock)

        var processAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let processBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                self?.refreshDiscoveredApps()
            }
        }
        processListListenerBlock = processBlock
        AudioObjectAddPropertyListenerBlock(systemObj, &processAddr, DispatchQueue.main, processBlock)
    }

    // MARK: - Persistence

    private func loadSavedPreferences() {
        guard let data = UserDefaults.standard.data(forKey: prefsDefaultsKey),
              let decoded = try? JSONDecoder().decode([String: StoredAppPrefs].self, from: data) else {
            return
        }
        appPrefs = decoded
    }

    private func savePreferences() {
        if let data = try? JSONEncoder().encode(appPrefs) {
            UserDefaults.standard.set(data, forKey: prefsDefaultsKey)
        }
    }
}
