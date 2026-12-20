import Foundation
import CoreAudio

/// Pure DSP math helpers for perceptual volume tapering, gain smoothing, soft limiting, and RMS metering.
public enum AudioDSP: Sendable {
    /// Converts a normalized UI slider value (`0.0 ... 1.5`, where `1.0` is 100%)
    /// into a linear amplitude gain factor using a perceptual taper.
    public static func sliderToLinearGain(_ slider: Float) -> Float {
        let clamped = max(0.0, min(slider, 1.5))
        if clamped <= 0.0005 {
            return 0.0
        }
        if clamped <= 1.0 {
            // Quadratic perceptual curve: 0.5 slider -> 0.25 amplitude (-12 dB)
            return clamped * clamped
        }
        // Gentle boost above 100%: 1.0...1.5 maps smoothly up to ~2.0x (+6 dB)
        let extra = clamped - 1.0
        return 1.0 + extra * 2.0
    }

    /// Inverse of `sliderToLinearGain`, useful for initializing UI sliders from a linear gain.
    public static func linearGainToSlider(_ gain: Float) -> Float {
        let clamped = max(0.0, min(gain, 2.0))
        if clamped <= 0.0001 {
            return 0.0
        }
        if clamped <= 1.0 {
            return sqrt(clamped)
        }
        return 1.0 + (clamped - 1.0) / 2.0
    }

    /// Converts linear RMS amplitude (`0.0...1.0+`) into a normalized visual meter level (`0.0...1.0`)
    /// using a -54 dB to 0 dB floor so quiet media still animates subtly.
    public static func rmsToMeterLevel(_ rms: Float) -> Float {
        guard rms > 0.00001 else { return 0.0 }
        let db = 20.0 * log10(rms)
        let minDB: Float = -54.0
        let maxDB: Float = 0.0
        let normalized = (db - minDB) / (maxDB - minDB)
        return max(0.0, min(1.0, normalized))
    }

    /// Processes an interleaved or non-interleaved float buffer in-place from `input` to `output`,
    /// applying click-free exponential gain smoothing and soft limiting when boosted above unity.
    /// Returns the post-fader RMS level of the processed frame block.
    @inline(__always)
    public static func processBuffer(
        input: UnsafePointer<Float>,
        output: UnsafeMutablePointer<Float>,
        frameCount: Int,
        channels: Int,
        targetGain: Float,
        currentGain: inout Float,
        smoothingCoeff: Float = 0.0025
    ) -> Float {
        guard frameCount > 0, channels > 0 else { return 0.0 }

        var sumSquares: Float = 0.0
        let totalSamples = frameCount * channels

        // Fast path for complete silence once smoothed down
        if targetGain == 0.0 && currentGain < 0.00001 {
            currentGain = 0.0
            output.initialize(repeating: 0.0, count: totalSamples)
            return 0.0
        }

        let needsSoftLimit = targetGain > 1.0 || currentGain > 1.0

        for frame in 0..<frameCount {
            currentGain += (targetGain - currentGain) * smoothingCoeff
            let g = currentGain
            let base = frame * channels
            for ch in 0..<channels {
                var sample = input[base + ch] * g
                if needsSoftLimit {
                    // Smooth tanh soft clipper only engages near full scale (> 0.9)
                    if sample > 0.9 || sample < -0.9 {
                        sample = tanh(sample)
                    }
                }
                output[base + ch] = sample
                sumSquares += sample * sample
            }
        }

        return sqrt(sumSquares / Float(totalSamples))
    }
}
