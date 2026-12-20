import Foundation
import CoreAudio
import AudioToolbox
import os

/// Real-time-safe shared state between the CoreAudio IOProc audio thread and the UI/controller threads.
/// Uses `os_unfair_lock_trylock` on the audio thread so the real-time thread never blocks.
final class TapAudioState: @unchecked Sendable {
    private var lock = os_unfair_lock_s()
    private var _targetGain: Float = 1.0
    private var _rmsLevel: Float = 0.0
    private var _hasReceivedNonZeroAudio: Bool = false

    // Accessed exclusively on the CoreAudio IOProc thread
    var currentGain: Float = 1.0

    init(initialGain: Float) {
        self._targetGain = initialGain
        self.currentGain = initialGain
    }

    func setTargetGain(_ gain: Float) {
        os_unfair_lock_lock(&lock)
        _targetGain = gain
        os_unfair_lock_unlock(&lock)
    }

    func readMeterLevel() -> Float {
        os_unfair_lock_lock(&lock)
        let rms = _rmsLevel
        os_unfair_lock_unlock(&lock)
        return AudioDSP.rmsToMeterLevel(rms)
    }

    func hasReceivedAudio() -> Bool {
        os_unfair_lock_lock(&lock)
        let value = _hasReceivedNonZeroAudio
        os_unfair_lock_unlock(&lock)
        return value
    }

    /// Non-blocking snapshot for the real-time audio callback.
    @inline(__always)
    func tryReadTargetGain(fallback: Float) -> Float {
        guard os_unfair_lock_trylock(&lock) else { return fallback }
        let g = _targetGain
        os_unfair_lock_unlock(&lock)
        return g
    }

    /// Non-blocking publish of the computed RMS level from the real-time audio callback.
    @inline(__always)
    func tryWriteRMS(_ rms: Float) {
        guard os_unfair_lock_trylock(&lock) else { return }
        // Fast attack, smooth release for a crisp Control Center meter feel
        if rms > _rmsLevel {
            _rmsLevel = rms
        } else {
            _rmsLevel = _rmsLevel * 0.82 + rms * 0.18
        }
        if rms > 0.0001 {
            _hasReceivedNonZeroAudio = true
        }
        os_unfair_lock_unlock(&lock)
    }
}

/// Manages a single macOS 14.2+ CoreAudio Process Tap and its private aggregate device
/// to intercept, gain-scale, meter, and forward an app's audio to the system output device.
public final class ProcessTap: @unchecked Sendable {
    public let appID: String
    public private(set) var processObjectIDs: [AudioObjectID]
    public private(set) var outputDeviceUID: String

    private var tapID: AudioObjectID = kAudioObjectUnknown
    private var aggregateDeviceID: AudioDeviceID = kAudioObjectUnknown
    private var ioProcID: AudioDeviceIOProcID?
    private let state: TapAudioState
    private var isStarted = false

    public init(
        appID: String,
        processObjectIDs: [AudioObjectID],
        outputDeviceUID: String,
        initialLinearGain: Float = 1.0
    ) {
        self.appID = appID
        self.processObjectIDs = processObjectIDs
        self.outputDeviceUID = outputDeviceUID
        self.state = TapAudioState(initialGain: initialLinearGain)
    }

    deinit {
        stop()
    }

    public func setLinearGain(_ gain: Float) {
        state.setTargetGain(max(0.0, gain))
    }

    public var meterLevel: Float {
        state.readMeterLevel()
    }

    public func start() throws {
        guard !isStarted else { return }

        // 1. Create the CoreAudio Process Tap targeting this app's process objects.
        let tapDesc = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        let tapUUID = UUID()
        tapDesc.uuid = tapUUID
        tapDesc.name = "Decibel-\(appID)"
        tapDesc.muteBehavior = .mutedWhenTapped
        tapDesc.isPrivate = true
        tapDesc.isExclusive = false

        var createdTapID: AudioObjectID = kAudioObjectUnknown
        let tapStatus = AudioHardwareCreateProcessTap(tapDesc, &createdTapID)
        guard tapStatus == noErr, createdTapID != kAudioObjectUnknown else {
            if tapStatus == OSStatus(kAudioHardwareIllegalOperationError) {
                throw AudioEngineError.permissionDenied(tapStatus)
            }
            throw AudioEngineError.tapCreationFailed(tapStatus)
        }
        self.tapID = createdTapID

        // 2. Create a private aggregate device combining the default output device + our tap.
        let tapUID = CoreAudioHelpers.getStringProperty(
            objectID: createdTapID,
            selector: kAudioTapPropertyUID
        ) ?? tapUUID.uuidString

        let aggregateUID = "com.srikar.Decibel.agg.\(UUID().uuidString)"
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Decibel-\(appID)",
            kAudioAggregateDeviceUIDKey: aggregateUID,
            kAudioAggregateDeviceMainSubDeviceKey: outputDeviceUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [
                [
                    kAudioSubDeviceUIDKey: outputDeviceUID
                ]
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: tapUID
                ]
            ]
        ]

        var createdAggID: AudioDeviceID = kAudioObjectUnknown
        let aggStatus = AudioHardwareCreateAggregateDevice(description as CFDictionary, &createdAggID)
        guard aggStatus == noErr, createdAggID != kAudioObjectUnknown else {
            cleanup()
            throw AudioEngineError.coreAudioError(operation: "CreateAggregateDevice", status: aggStatus)
        }
        self.aggregateDeviceID = createdAggID

        // 3. Install real-time IOProc block that scales tapped input -> output and updates RMS meter.
        let sharedState = self.state
        var createdIOProcID: AudioDeviceIOProcID?
        let ioStatus = AudioDeviceCreateIOProcIDWithBlock(&createdIOProcID, createdAggID, nil) {
            _, inInputData, _, outOutputData, _ in

            let targetGain = sharedState.tryReadTargetGain(fallback: sharedState.currentGain)
            let inputBuffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
            let outputBuffers = UnsafeMutableAudioBufferListPointer(outOutputData)

            guard !outputBuffers.isEmpty else { return }

            // If input is missing, zero out output to prevent garbage noise.
            if inputBuffers.isEmpty {
                for outBuf in outputBuffers {
                    if let data = outBuf.mData {
                        memset(data, 0, Int(outBuf.mDataByteSize))
                    }
                }
                sharedState.tryWriteRMS(0.0)
                return
            }

            var blockRMSMax: Float = 0.0
            let pairCount = min(inputBuffers.count, outputBuffers.count)

            for i in 0..<pairCount {
                let inBuf = inputBuffers[i]
                let outBuf = outputBuffers[i]
                guard let inPtr = inBuf.mData?.assumingMemoryBound(to: Float.self),
                      let outPtr = outBuf.mData?.assumingMemoryBound(to: Float.self) else {
                    continue
                }

                let byteCount = min(Int(inBuf.mDataByteSize), Int(outBuf.mDataByteSize))
                let sampleCount = byteCount / MemoryLayout<Float>.size
                let channels = max(1, Int(outBuf.mNumberChannels))
                let frameCount = sampleCount / channels

                var localGain = sharedState.currentGain
                let rms = AudioDSP.processBuffer(
                    input: inPtr,
                    output: outPtr,
                    frameCount: frameCount,
                    channels: channels,
                    targetGain: targetGain,
                    currentGain: &localGain
                )
                if i == 0 {
                    sharedState.currentGain = localGain
                }
                if rms > blockRMSMax {
                    blockRMSMax = rms
                }
            }

            // Handle case where input is interleaved stereo (1 buffer) and output has more buffers
            if outputBuffers.count > pairCount {
                for i in pairCount..<outputBuffers.count {
                    if let data = outputBuffers[i].mData {
                        memset(data, 0, Int(outputBuffers[i].mDataByteSize))
                    }
                }
            }

            sharedState.tryWriteRMS(blockRMSMax)
        }

        guard ioStatus == noErr, let procID = createdIOProcID else {
            cleanup()
            throw AudioEngineError.coreAudioError(operation: "CreateIOProcID", status: ioStatus)
        }
        self.ioProcID = procID

        // 4. Start the aggregate device.
        let startStatus = AudioDeviceStart(createdAggID, procID)
        guard startStatus == noErr else {
            cleanup()
            throw AudioEngineError.coreAudioError(operation: "AudioDeviceStart", status: startStatus)
        }

        isStarted = true
    }

    public func stop() {
        cleanup()
        isStarted = false
    }

    private func cleanup() {
        if let procID = ioProcID, aggregateDeviceID != kAudioObjectUnknown {
            AudioDeviceStop(aggregateDeviceID, procID)
            AudioDeviceDestroyIOProcID(aggregateDeviceID, procID)
            ioProcID = nil
        }
        if aggregateDeviceID != kAudioObjectUnknown {
            AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
            aggregateDeviceID = kAudioObjectUnknown
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
            tapID = kAudioObjectUnknown
        }
    }
}
