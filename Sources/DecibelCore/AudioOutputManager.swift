import Foundation
import CoreAudio
import AudioToolbox

/// Reads and controls macOS system output devices, master volume, and master mute.
public enum AudioOutputManager {
    public static func defaultOutputDeviceID() -> AudioDeviceID? {
        guard let deviceID: AudioDeviceID = CoreAudioHelpers.getProperty(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            selector: kAudioHardwarePropertyDefaultOutputDevice,
            defaultValue: kAudioObjectUnknown
        ), deviceID != kAudioObjectUnknown else {
            return nil
        }
        return deviceID
    }

    public static func defaultOutputDeviceUID() -> String? {
        guard let deviceID = defaultOutputDeviceID() else { return nil }
        return CoreAudioHelpers.getStringProperty(
            objectID: deviceID,
            selector: kAudioDevicePropertyDeviceUID
        )
    }

    /// Lists all non-private audio output devices (filtering out Decibel's own aggregate tap devices).
    public static func listOutputDevices() -> [AudioOutputDevice] {
        let defaultID = defaultOutputDeviceID() ?? kAudioObjectUnknown
        let deviceIDs: [AudioDeviceID] = CoreAudioHelpers.getArrayProperty(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            selector: kAudioHardwarePropertyDevices
        )

        var results: [AudioOutputDevice] = []
        for deviceID in deviceIDs {
            // Must have at least one output stream
            guard let streamDataSize = CoreAudioHelpers.getPropertyDataSize(
                objectID: deviceID,
                selector: kAudioDevicePropertyStreams,
                scope: kAudioDevicePropertyScopeOutput
            ), streamDataSize > 0 else {
                continue
            }

            guard let uid = CoreAudioHelpers.getStringProperty(
                objectID: deviceID,
                selector: kAudioDevicePropertyDeviceUID
            ) else {
                continue
            }

            // Exclude our own internal aggregate devices
            if uid.hasPrefix("com.srikar.Decibel.agg.") {
                continue
            }

            let name = CoreAudioHelpers.getStringProperty(
                objectID: deviceID,
                selector: kAudioObjectPropertyName
            ) ?? "Unknown Output"

            let transportType: UInt32 = CoreAudioHelpers.getProperty(
                objectID: deviceID,
                selector: kAudioDevicePropertyTransportType,
                defaultValue: kAudioDeviceTransportTypeUnknown
            ) ?? kAudioDeviceTransportTypeUnknown

            results.append(
                AudioOutputDevice(
                    id: deviceID,
                    uid: uid,
                    name: name,
                    transportType: transportType,
                    isDefault: deviceID == defaultID
                )
            )
        }

        return results.sorted { lhs, rhs in
            if lhs.isDefault != rhs.isDefault { return lhs.isDefault }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    @discardableResult
    public static func setDefaultOutputDevice(_ deviceID: AudioDeviceID) -> Bool {
        let status = CoreAudioHelpers.setProperty(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            selector: kAudioHardwarePropertyDefaultOutputDevice,
            value: deviceID
        )
        return status == noErr
    }

    public static func getMasterVolume() -> Float {
        guard let deviceID = defaultOutputDeviceID() else { return 0.5 }
        if CoreAudioHelpers.hasProperty(
            objectID: deviceID,
            selector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            scope: kAudioDevicePropertyScopeOutput,
            element: kAudioObjectPropertyElementMain
        ), let vol: Float32 = CoreAudioHelpers.getProperty(
            objectID: deviceID,
            selector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            scope: kAudioDevicePropertyScopeOutput,
            element: kAudioObjectPropertyElementMain,
            defaultValue: 0.5
        ) {
            return max(0.0, min(1.0, vol))
        }

        // Fallback to channel 1 volume scalar
        if let vol: Float32 = CoreAudioHelpers.getProperty(
            objectID: deviceID,
            selector: kAudioDevicePropertyVolumeScalar,
            scope: kAudioDevicePropertyScopeOutput,
            element: 1,
            defaultValue: 0.5
        ) {
            return max(0.0, min(1.0, vol))
        }
        return 1.0
    }

    @discardableResult
    public static func setMasterVolume(_ volume: Float) -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        let clamped = Float32(max(0.0, min(1.0, volume)))

        if CoreAudioHelpers.hasProperty(
            objectID: deviceID,
            selector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            scope: kAudioDevicePropertyScopeOutput,
            element: kAudioObjectPropertyElementMain
        ) {
            let status = CoreAudioHelpers.setProperty(
                objectID: deviceID,
                selector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                scope: kAudioDevicePropertyScopeOutput,
                element: kAudioObjectPropertyElementMain,
                value: clamped
            )
            return status == noErr
        }

        var succeeded = false
        for channel: UInt32 in [1, 2] {
            if CoreAudioHelpers.hasProperty(
                objectID: deviceID,
                selector: kAudioDevicePropertyVolumeScalar,
                scope: kAudioDevicePropertyScopeOutput,
                element: channel
            ) {
                let status = CoreAudioHelpers.setProperty(
                    objectID: deviceID,
                    selector: kAudioDevicePropertyVolumeScalar,
                    scope: kAudioDevicePropertyScopeOutput,
                    element: channel,
                    value: clamped
                )
                if status == noErr { succeeded = true }
            }
        }
        return succeeded
    }

    public static func isMasterMuted() -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        if let muted: UInt32 = CoreAudioHelpers.getProperty(
            objectID: deviceID,
            selector: kAudioDevicePropertyMute,
            scope: kAudioDevicePropertyScopeOutput,
            element: kAudioObjectPropertyElementMain,
            defaultValue: 0
        ) {
            return muted != 0
        }
        return false
    }

    @discardableResult
    public static func setMasterMuted(_ muted: Bool) -> Bool {
        guard let deviceID = defaultOutputDeviceID() else { return false }
        let value: UInt32 = muted ? 1 : 0
        let status = CoreAudioHelpers.setProperty(
            objectID: deviceID,
            selector: kAudioDevicePropertyMute,
            scope: kAudioDevicePropertyScopeOutput,
            element: kAudioObjectPropertyElementMain,
            value: value
        )
        return status == noErr
    }
}
