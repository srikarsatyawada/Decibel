import Testing
@testable import DecibelCore

@Suite("DecibelCore")
struct DecibelCoreTests {
    @Test("Perceptual slider-to-gain curve and clamping")
    func sliderToLinearGainPerceptualCurve() {
        #expect(abs(AudioDSP.sliderToLinearGain(0.0) - 0.0) < 0.0001)
        #expect(abs(AudioDSP.sliderToLinearGain(0.5) - 0.25) < 0.0001)
        #expect(abs(AudioDSP.sliderToLinearGain(1.0) - 1.0) < 0.0001)
        #expect(abs(AudioDSP.sliderToLinearGain(1.5) - 2.0) < 0.0001)
        #expect(abs(AudioDSP.sliderToLinearGain(-0.2) - 0.0) < 0.0001)
        #expect(abs(AudioDSP.sliderToLinearGain(2.5) - 2.0) < 0.0001)
    }

    @Test("Slider and linear gain round-trip")
    func sliderLinearGainRoundTrip() {
        for slider in stride(from: Float(0.0), through: 1.5, by: 0.15) {
            let gain = AudioDSP.sliderToLinearGain(slider)
            let recovered = AudioDSP.linearGainToSlider(gain)
            #expect(abs(recovered - slider) < 0.001)
        }
    }

    @Test("RMS-to-meter dB scaling bounds")
    func rmsToMeterLevelBounds() {
        #expect(abs(AudioDSP.rmsToMeterLevel(0.0) - 0.0) < 0.0001)
        #expect(abs(AudioDSP.rmsToMeterLevel(1.0) - 1.0) < 0.0001)
        let quiet = AudioDSP.rmsToMeterLevel(0.01) // -40 dB
        #expect(quiet > 0.2 && quiet < 0.35)
    }

    @Test("Buffer DSP silence fast-path and smooth gain ramping")
    func processBufferSmoothingAndSilence() {
        let frames = 256
        let channels = 2
        let input = [Float](repeating: 0.5, count: frames * channels)
        var output = [Float](repeating: 1.0, count: frames * channels)
        var currentGain: Float = 0.0

        let silentRMS = AudioDSP.processBuffer(
            input: input,
            output: &output,
            frameCount: frames,
            channels: channels,
            targetGain: 0.0,
            currentGain: &currentGain
        )
        #expect(abs(silentRMS) < 0.0001)
        #expect(output.allSatisfy { $0 == 0.0 })

        let rms = AudioDSP.processBuffer(
            input: input,
            output: &output,
            frameCount: frames,
            channels: channels,
            targetGain: 1.0,
            currentGain: &currentGain,
            smoothingCoeff: 0.02
        )
        #expect(rms > 0.0)
        #expect(output.last! > output.first!)
        #expect(output.last! <= 0.5)
    }

    @Test("Boosted audio is soft-limited below full scale")
    func processBufferSoftLimitsBoost() {
        let frames = 64
        let channels = 1
        let input = [Float](repeating: 0.95, count: frames)
        var output = [Float](repeating: 0.0, count: frames)
        var currentGain: Float = 2.0

        _ = AudioDSP.processBuffer(
            input: input,
            output: &output,
            frameCount: frames,
            channels: channels,
            targetGain: 2.0,
            currentGain: &currentGain
        )
        #expect(output.allSatisfy { abs($0) < 1.0 })
    }

    @Test("Enclosing .app bundle path extraction groups helper processes")
    func enclosingAppBundlePathExtraction() {
        let chromeHelper = "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/130/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
        #expect(AudioProcessDiscovery.enclosingAppBundlePath(from: chromeHelper) == "/Applications/Google Chrome.app")

        let spotify = "/Applications/Spotify.app/Contents/MacOS/Spotify"
        #expect(AudioProcessDiscovery.enclosingAppBundlePath(from: spotify) == "/Applications/Spotify.app")

        let cliBinary = "/usr/local/bin/ffmpeg"
        #expect(AudioProcessDiscovery.enclosingAppBundlePath(from: cliBinary) == nil)
    }

    @Test("Mixer routing logic handles mute, solo, and multi-solo")
    func mixerRoutingLogicSoloAndMute() {
        #expect(abs(MixerRoutingLogic.effectiveLinearGain(sliderVolume: 0.5, isMuted: false, isSoloed: false, anyChannelSoloed: false) - 0.25) < 0.0001)
        #expect(abs(MixerRoutingLogic.effectiveLinearGain(sliderVolume: 1.0, isMuted: true, isSoloed: true, anyChannelSoloed: true) - 0.0) < 0.0001)
        #expect(abs(MixerRoutingLogic.effectiveLinearGain(sliderVolume: 1.0, isMuted: false, isSoloed: false, anyChannelSoloed: true) - 0.0) < 0.0001)
        #expect(abs(MixerRoutingLogic.effectiveLinearGain(sliderVolume: 1.0, isMuted: false, isSoloed: true, anyChannelSoloed: true) - 1.0) < 0.0001)
    }

    @Test("Per-app output routing resolves custom device and falls back when disconnected")
    func perAppOutputDeviceRoutingFallback() {
        let available: Set<String> = ["speakers-uid", "airpods-uid"]

        // System default when nil
        #expect(
            MixerRoutingLogic.resolvedOutputDeviceUID(
                customOutputDeviceUID: nil,
                availableDeviceUIDs: available,
                defaultOutputDeviceUID: "speakers-uid"
            ) == "speakers-uid"
        )

        // Routes to custom device when connected
        #expect(
            MixerRoutingLogic.resolvedOutputDeviceUID(
                customOutputDeviceUID: "airpods-uid",
                availableDeviceUIDs: available,
                defaultOutputDeviceUID: "speakers-uid"
            ) == "airpods-uid"
        )

        // Gracefully falls back to system default when custom device disconnects
        #expect(
            MixerRoutingLogic.resolvedOutputDeviceUID(
                customOutputDeviceUID: "usb-dac-uid",
                availableDeviceUIDs: available,
                defaultOutputDeviceUID: "speakers-uid"
            ) == "speakers-uid"
        )
    }
}
