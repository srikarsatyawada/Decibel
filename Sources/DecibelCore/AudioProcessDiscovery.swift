import Foundation
import CoreAudio
import AppKit

/// Discovers running macOS apps via CoreAudio's process object list and groups helper/renderer
/// sub-processes (e.g., Chrome Helper, Safari Web Content, Electron Helpers) under their parent app.
public enum AudioProcessDiscovery {
    /// Extracts the outermost `.app` bundle path from an executable or nested helper bundle path.
    /// Example: `/Applications/Google Chrome.app/Contents/Frameworks/.../Google Chrome Helper.app`
    /// -> `/Applications/Google Chrome.app`
    public static func enclosingAppBundlePath(from path: String) -> String? {
        let components = (path as NSString).pathComponents
        for (index, component) in components.enumerated() where component.hasSuffix(".app") {
            let prefix = Array(components.prefix(index + 1))
            return NSString.path(withComponents: prefix)
        }
        return nil
    }

    /// Queries CoreAudio for all process objects and groups them into `AudioApp` entries.
    /// - Parameter includeInactive: When `false` (default), returns only apps currently outputting audio.
    public static func discoverApps(includeInactive: Bool = false) -> [AudioApp] {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let processIDs: [AudioObjectID] = CoreAudioHelpers.getArrayProperty(
            objectID: AudioObjectID(kAudioObjectSystemObject),
            selector: kAudioHardwarePropertyProcessObjectList
        )

        struct GroupBuilder {
            var id: String
            var name: String
            var bundleIdentifier: String?
            var appBundlePath: String?
            var primaryPID: pid_t
            var processObjectIDs: [AudioObjectID]
            var isRunningOutput: Bool
        }

        var groups: [String: GroupBuilder] = [:]

        for objID in processIDs {
            guard let pid: pid_t = CoreAudioHelpers.getProperty(
                objectID: objID,
                selector: kAudioProcessPropertyPID,
                defaultValue: 0
            ), pid > 0, pid != ownPID else {
                continue
            }

            let isRunningVal: UInt32 = CoreAudioHelpers.getProperty(
                objectID: objID,
                selector: kAudioProcessPropertyIsRunningOutput,
                defaultValue: 0
            ) ?? 0
            let isRunningOutput = isRunningVal != 0

            if !includeInactive && !isRunningOutput {
                continue
            }

            let caBundleID = CoreAudioHelpers.getStringProperty(
                objectID: objID,
                selector: kAudioProcessPropertyBundleID
            )

            // Skip system audio daemons that shouldn't be tapped directly
            if let bid = caBundleID, bid == "com.apple.audio.coreaudiod" {
                continue
            }

            let resolved = resolveAppIdentity(pid: pid, fallbackBundleID: caBundleID)

            if var existing = groups[resolved.groupID] {
                if !existing.processObjectIDs.contains(objID) {
                    existing.processObjectIDs.append(objID)
                }
                existing.isRunningOutput = existing.isRunningOutput || isRunningOutput
                groups[resolved.groupID] = existing
            } else {
                groups[resolved.groupID] = GroupBuilder(
                    id: resolved.groupID,
                    name: resolved.name,
                    bundleIdentifier: resolved.bundleID,
                    appBundlePath: resolved.appBundlePath,
                    primaryPID: pid,
                    processObjectIDs: [objID],
                    isRunningOutput: isRunningOutput
                )
            }
        }

        return groups.values
            .map {
                AudioApp(
                    id: $0.id,
                    name: $0.name,
                    bundleIdentifier: $0.bundleIdentifier,
                    appBundlePath: $0.appBundlePath,
                    primaryPID: $0.primaryPID,
                    processObjectIDs: $0.processObjectIDs.sorted(),
                    isRunningOutput: $0.isRunningOutput
                )
            }
            .sorted { lhs, rhs in
                lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
    }

    private struct ResolvedIdentity {
        let groupID: String
        let name: String
        let bundleID: String?
        let appBundlePath: String?
    }

    private static func resolveAppIdentity(pid: pid_t, fallbackBundleID: String?) -> ResolvedIdentity {
        let runningApp = NSRunningApplication(processIdentifier: pid)

        // Try to locate the outermost enclosing .app bundle (handles Chrome/Electron/WebKit helpers)
        let candidatePath = runningApp?.bundleURL?.path ?? runningApp?.executableURL?.path ?? executablePath(for: pid)
        if let path = candidatePath, let appPath = enclosingAppBundlePath(from: path) {
            let bundle = Bundle(path: appPath)
            let bundleID = bundle?.bundleIdentifier ?? runningApp?.bundleIdentifier ?? fallbackBundleID
            let displayName = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? URL(fileURLWithPath: appPath).deletingPathExtension().lastPathComponent

            // Special handling for Safari WebKit GPU/Networking processes
            if let bid = bundleID, bid.hasPrefix("com.apple.WebKit.") {
                return ResolvedIdentity(
                    groupID: "com.apple.Safari",
                    name: "Safari",
                    bundleID: "com.apple.Safari",
                    appBundlePath: "/Applications/Safari.app"
                )
            }

            let groupID = bundleID ?? appPath
            return ResolvedIdentity(
                groupID: groupID,
                name: displayName,
                bundleID: bundleID,
                appBundlePath: appPath
            )
        }

        // Special case: Safari WebKit helper without enclosing Safari.app path
        if let bid = fallbackBundleID ?? runningApp?.bundleIdentifier,
           bid.hasPrefix("com.apple.WebKit.") {
            return ResolvedIdentity(
                groupID: "com.apple.Safari",
                name: "Safari",
                bundleID: "com.apple.Safari",
                appBundlePath: "/Applications/Safari.app"
            )
        }

        let bundleID = runningApp?.bundleIdentifier ?? fallbackBundleID
        let name = runningApp?.localizedName
            ?? bundleID?.split(separator: ".").last.map(String.init)
            ?? "Process \(pid)"
        let groupID = bundleID ?? "pid-\(pid)"

        return ResolvedIdentity(
            groupID: groupID,
            name: name,
            bundleID: bundleID,
            appBundlePath: runningApp?.bundleURL?.path
        )
    }

    private static func executablePath(for pid: pid_t) -> String? {
        var buffer = [UInt8](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)), as: UTF8.self)
    }
}
