// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial
// Ported from FluidAudio's CoherePipeline (Apache-2.0, FluidInference).

import Accelerate
import Foundation

/// The log-mel features of one window, mel-major: `values[mel * frameCount + frame]`.
struct ForkCohereFeatures {
    var values: [Float]
    /// Every STFT frame: one per hop plus the centred last one.
    var frameCount: Int
    /// Frames that hold audio (`samples / hop`); the frames after them are 0.
    var validFrames: Int

    func value(mel: Int, frame: Int) -> Float { values[mel * frameCount + frame] }
}

/// Cohere Transcribe's front end, the same numbers as upstream
/// `CohereAsrFeatureExtractor` (NeMo FilterbankFeatures) without its dither:
/// pre-emphasis 0.97 over the audio, centred STFT (n_fft 512, symmetric Hann
/// window of 400 zero-padded to 512, hop 160), power spectrum, 128 Slaney
/// mel filters (0–8 kHz, Slaney norm), natural log with a 2^-24 guard, then
/// per-mel mean and standard deviation (ddof 1) over the audio frames.
///
/// Not thread-safe: one instance per queue (it reuses its FFT buffers).
final class ForkCohereMel {
    static let sampleRate = 16_000
    static let windowLength = 400
    static let hopLength = 160
    static let fftLength = 512
    static let binCount = fftLength / 2 + 1
    static let melCount = 128
    static let preemphasis: Float = 0.97
    static let logGuard: Float = 5.960_464_5e-08  // 2^-24
    static let normalizationEpsilon: Float = 1e-5

    private let window: [Float]
    /// `[melCount, binCount]`, row-major: the left operand of the mel product.
    private let filters: [Float]
    private let fftSetup: FFTSetup
    private let log2Length = vDSP_Length(9)
    private var real = [Float](repeating: 0, count: fftLength / 2)
    private var imaginary = [Float](repeating: 0, count: fftLength / 2)
    private var windowed = [Float](repeating: 0, count: fftLength)

    init() {
        // Symmetric Hann (torch periodic=false), centred in the 512-point frame.
        var window = [Float](repeating: 0, count: Self.fftLength)
        let offset = (Self.fftLength - Self.windowLength) / 2
        let denominator = Float(Self.windowLength - 1)
        for n in 0..<Self.windowLength {
            window[offset + n] = 0.5 * (1 - cos(2 * Float.pi * Float(n) / denominator))
        }
        self.window = window
        filters = Self.slaneyFilters()
        guard let setup = vDSP_create_fftsetup(log2Length, FFTRadix(kFFTRadix2)) else {
            fatalError("vDSP FFT setup failed")
        }
        fftSetup = setup
    }

    deinit {
        vDSP_destroy_fftsetup(fftSetup)
    }

    static func frameCount(forSamples count: Int) -> Int { max(0, count) / hopLength + 1 }

    static func validFrames(forSamples count: Int) -> Int { max(0, count) / hopLength }

    func features(of samples: ArraySlice<Float>) -> ForkCohereFeatures {
        let count = samples.count
        let frames = Self.frameCount(forSamples: count)
        let valid = Self.validFrames(forSamples: count)
        let bins = Self.binCount
        let half = Self.fftLength / 2

        // Pre-emphasis, written straight into the centred (zero-padded) signal.
        var padded = [Float](repeating: 0, count: count + Self.fftLength)
        samples.withUnsafeBufferPointer { source in
            guard let base = source.baseAddress, count > 0 else { return }
            padded[half] = base[0]
            for index in 1..<max(1, count) {
                padded[half + index] = base[index] - Self.preemphasis * base[index - 1]
            }
        }

        // Power spectrum, bin-major: power[bin * frames + frame].
        var power = [Float](repeating: 0, count: bins * frames)
        padded.withUnsafeBufferPointer { signal in
            power.withUnsafeMutableBufferPointer { power in
                real.withUnsafeMutableBufferPointer { real in
                    imaginary.withUnsafeMutableBufferPointer { imaginary in
                        windowed.withUnsafeMutableBufferPointer { windowed in
                            guard let signal = signal.baseAddress, let power = power.baseAddress,
                                  let real = real.baseAddress, let imaginary = imaginary.baseAddress,
                                  let windowed = windowed.baseAddress else { return }
                            var split = DSPSplitComplex(realp: real, imagp: imaginary)
                            for frame in 0..<frames {
                                vDSP_vmul(signal + frame * Self.hopLength, 1, window, 1, windowed, 1,
                                          vDSP_Length(Self.fftLength))
                                windowed.withMemoryRebound(to: DSPComplex.self, capacity: half) { complex in
                                    vDSP_ctoz(complex, 2, &split, 1, vDSP_Length(half))
                                }
                                vDSP_fft_zrip(fftSetup, &split, 1, log2Length, FFTDirection(FFT_FORWARD))
                                // vDSP doubles the spectrum; realp[0] is DC and
                                // imagp[0] the Nyquist bin.
                                let dc = real[0] * 0.5
                                let nyquist = imaginary[0] * 0.5
                                power[frame] = dc * dc
                                power[(bins - 1) * frames + frame] = nyquist * nyquist
                                for bin in 1..<half {
                                    let re = real[bin] * 0.5
                                    let im = imaginary[bin] * 0.5
                                    power[bin * frames + frame] = re * re + im * im
                                }
                            }
                        }
                    }
                }
            }
        }

        // [melCount, bins] x [bins, frames], then log(x + 2^-24).
        var values = [Float](repeating: 0, count: Self.melCount * frames)
        vDSP_mmul(filters, 1, power, 1, &values, 1, vDSP_Length(Self.melCount), vDSP_Length(frames),
                  vDSP_Length(bins))
        values.withUnsafeMutableBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            var guardValue = Self.logGuard
            var total = Int32(buffer.count)
            vDSP_vsadd(base, 1, &guardValue, base, 1, vDSP_Length(buffer.count))
            vvlogf(base, base, &total)

            for mel in 0..<Self.melCount {
                let row = base + mel * frames
                if valid > 1 {
                    var mean: Float = 0
                    vDSP_meanv(row, 1, &mean, vDSP_Length(valid))
                    var negativeMean = -mean
                    vDSP_vsadd(row, 1, &negativeMean, row, 1, vDSP_Length(valid))
                    var squares: Float = 0
                    vDSP_svesq(row, 1, &squares, vDSP_Length(valid))
                    var deviation = sqrt(squares / Float(valid - 1))
                    if !deviation.isFinite { deviation = 0 }
                    var scale = 1 / (deviation + Self.normalizationEpsilon)
                    vDSP_vsmul(row, 1, &scale, row, 1, vDSP_Length(valid))
                }
                if valid < frames {
                    (row + valid).update(repeating: 0, count: frames - valid)
                }
            }
        }
        return ForkCohereFeatures(values: values, frameCount: frames, validFrames: valid)
    }

    // MARK: Slaney mel filters

    /// librosa `filters.mel(sr=16000, n_fft=512, n_mels=128, fmin=0, fmax=8000,
    /// htk=False, norm="slaney")`, flattened row by row.
    static func slaneyFilters() -> [Float] {
        let bins = binCount
        let low = hertzToMel(0)
        let high = hertzToMel(Float(sampleRate) / 2)
        let step = (high - low) / Float(melCount + 1)
        let corners = (0..<(melCount + 2)).map { melToHertz(low + Float($0) * step) }
        var filters = [Float](repeating: 0, count: melCount * bins)
        for mel in 0..<melCount {
            let lower = corners[mel]
            let centre = corners[mel + 1]
            let upper = corners[mel + 2]
            let rise = max(centre - lower, 1e-10)
            let fall = max(upper - centre, 1e-10)
            let norm = 2 / max(upper - lower, 1e-10)
            for bin in 0..<bins {
                let frequency = Float(sampleRate) * Float(bin) / Float(fftLength)
                guard frequency >= lower, frequency <= upper else { continue }
                let weight = frequency <= centre ? (frequency - lower) / rise : (upper - frequency) / fall
                filters[mel * bins + bin] = weight * norm
            }
        }
        return filters
    }

    private static let linearStep: Float = 200.0 / 3.0
    private static let logStartHertz: Float = 1000
    private static let logStartMel: Float = 15
    private static let logStep: Float = 0.068_751_777_42  // log(6.4) / 27

    static func hertzToMel(_ hertz: Float) -> Float {
        hertz >= logStartHertz ? logStartMel + log(hertz / logStartHertz) / logStep : hertz / linearStep
    }

    static func melToHertz(_ mel: Float) -> Float {
        mel >= logStartMel ? logStartHertz * exp(logStep * (mel - logStartMel)) : mel * linearStep
    }
}
