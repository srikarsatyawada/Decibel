import Foundation
import CoreAudio

/// Represents a discovered macOS application (grouping any helper/renderer sub-processes)
/// that is actively producing audio or pinned in the mixer.
public struct AudioApp: Identifiable, Hashable, Sendable {
    /// Stable grouping identifier (enclosing `.app` bundle identifier, bundle path, or PID fallback).
    public let id: String
    public let name: String
    public let bundleIdentifier: String?
    public let appBundlePath: String?
    public let primaryPID: pid_t
    public let processObjectIDs: [AudioObjectID]
    public let isRunningOutput: Bool

    public init(
        id: String,
        name: String,
        bundleIdentifier: String?,
        appBundlePath: String?,
        primaryPID: pid_t,
        processObjectIDs: [AudioObjectID],
        isRunningOutput: Bool
    ) {
        self.id = id
        self.name = name
        self.bundleIdentifier = bundleIdentifier
        self.appBundlePath = appBundlePath
        self.primaryPID = primaryPID
        self.processObjectIDs = processObjectIDs
        self.isRunningOutput = isRunningOutput
    }
}

/// Represents a macOS audio output device (e.g., MacBook Pro Speakers, AirPods, External DAC).
public struct AudioOutputDevice: Identifiable, Hashable, Sendable {
    public let id: AudioDeviceID
    public let uid: String
    public let name: String
    public let transportType: UInt32
    public let isDefault: Bool

    public init(
        id: AudioDeviceID,
        uid: String,
        name: String,
        transportType: UInt32,
        isDefault: Bool
    ) {
        self.id = id
        self.uid = uid
        self.name = name
        self.transportType = transportType
        self.isDefault = isDefault
    }
}

/// Errors produced by CoreAudio operations in DecibelCore.
public enum AudioEngineError: Error, LocalizedError, Sendable {
    case permissionDenied(OSStatus)
    case coreAudioError(operation: String, status: OSStatus)
    case missingOutputDevice
    case tapCreationFailed(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied(let status):
            return "System Audio Recording permission is required (OSStatus \(status))."
        case .coreAudioError(let operation, let status):
            return "CoreAudio \(operation) failed with status \(status)."
        case .missingOutputDevice:
            return "No default audio output device is available."
        case .tapCreationFailed(let status):
            return "Failed to create CoreAudio Process Tap (OSStatus \(status))."
        }
    }
}
