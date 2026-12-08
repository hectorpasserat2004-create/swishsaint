// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial
// Ported from FluidAudio's CoherePipeline (Apache-2.0, FluidInference).

import Accelerate
import Foundation

// The model-free half of Cohere Transcribe 2.0 Nano: the prompt, the
// attention masks, the greedy loop over the cache-external decoder and the
// windows of a long dictation. It follows FluidAudio's CoherePipeline (the
// 2.0 prompt, the v3 decoder's static masks, plain greedy with no penalty)
// and upstream's `split_audio_chunks_energy`; the CoreML half lives in
// ForkCohereEngine.

enum ForkCohereError: Error, Equatable {
    case notLoaded
    case missingModel(String)
    case unexpectedOutput(String)
}

/// The fixed shape of the Core ML export (FluidInference q8, v3 decoder).
enum ForkCohereShape {
    static let sampleRate = 16_000
    /// The encoder's mel input: `[1, 128, 3500]`, 35 s.
    static let melFrames = 3_500
    /// Under 0.1 s there is no word to find: the text is empty.
    static let minimumSamples = 1_600
}

/// Token ids of the Cohere Transcribe 2.0 vocabulary.
enum ForkCohereTokens {
    static let endOfText = 3
    static let startOfTranscript = 4
    static let punctuation = 5
    static let startOfContext = 7
    static let unknownLanguage = 21
    static let verbatim = 221
    static let clean = 222
    static let wordBoundary = 13_764

    /// `<|xx|>` of the 14 languages the model was trained on.
    static let languages: [String: Int] = [
        "ar": 28, "de": 76, "el": 77, "en": 62, "es": 169, "fr": 69, "it": 97,
        "ja": 98, "ko": 110, "nl": 60, "pl": 148, "pt": 149, "vi": 194, "zh": 50,
    ]

    /// The language token of "fr", "fr-FR", "FR_ca"…; nil for nil or a
    /// language the model does not know, which then detects it.
    static func language(_ code: String?) -> Int? {
        guard let code else { return nil }
        let base = code.lowercased().split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init)
        return base.flatMap { languages[$0] }
    }
}

enum ForkCoherePrompt {
    /// `▁ <|startofcontext|> <|startoftranscript|> <|pnc|> <|clean|>|<|verbatim|>
    /// <|xx|>|<|unklang|>` (upstream `processor_config.json` prompt_template).
    static func tokens(languageCode: String?, clean: Bool) -> [Int] {
        [
            ForkCohereTokens.wordBoundary,
            ForkCohereTokens.startOfContext,
            ForkCohereTokens.startOfTranscript,
            ForkCohereTokens.punctuation,
            clean ? ForkCohereTokens.clean : ForkCohereTokens.verbatim,
            ForkCohereTokens.language(languageCode) ?? ForkCohereTokens.unknownLanguage,
        ]
    }
}

enum ForkCohereMasks {
    /// Additive value of a position the decoder must not attend to: zeroes
    /// the softmax weight and still fits in fp16.
    static let masked: Float = -1.0e4

    /// Encoder frames that carry audio for `featureLength` mel frames: three
    /// stride-2 convolutions, `(n - 1) / 2 + 1` each, within `1...encoderFrames`.
    static func encoderValidFrames(featureLength: Int, encoderFrames: Int) -> Int {
        var frames = featureLength
        for _ in 0..<3 { frames = (frames - 1) / 2 + 1 }
        return max(1, min(frames, encoderFrames))
    }

    /// `cross_attention_mask` `[1, 1, 1, encoderFrames]`: 0 over the audio,
    /// masked over the padding.
    static func cross(validFrames: Int, encoderFrames: Int) -> [Float] {
        (0..<encoderFrames).map { $0 < validFrames ? 0 : masked }
    }

    /// The static `attention_mask` `[1, 1, 1, cacheLength]` of decode step
    /// `step`: the cache slots written so far, this step's included, are open.
    /// The engine keeps one mask per window and opens slot `step` at each step.
    static func selfAttention(step: Int, cacheLength: Int) -> [Float] {
        (0..<cacheLength).map { $0 <= step ? 0 : masked }
    }
}

/// One step of the cache-external decoder: feeds `token` at `position` and,
/// when `wantsToken`, answers the argmax of the next-token logits.
protocol ForkCohereDecoderStepping: AnyObject {
    func step(token: Int, position: Int, wantsToken: Bool) throws -> Int?
}

enum ForkCohereGreedy {
    /// Output tokens one window can hold: the prompt and the output share the
    /// cache, and the last prompt step already yields the first output, so
    /// 256 slots and a 6-token prompt leave 251.
    static func budget(cacheLength: Int, promptCount: Int) -> Int {
        max(0, cacheLength - promptCount + 1)
    }

    /// Feeds the prompt, then the model's own argmax, until `<|endoftext|>`
    /// or the cache is full (`hitCap`: the rest of the window is lost).
    static func decode(prompt: [Int], cacheLength: Int,
                       stepper: ForkCohereDecoderStepping) throws -> (tokens: [Int], hitCap: Bool) {
        guard !prompt.isEmpty else { return ([], false) }
        let budget = budget(cacheLength: cacheLength, promptCount: prompt.count)
        let steps = max(0, min(budget + prompt.count - 1, cacheLength))
        var output: [Int] = []
        output.reserveCapacity(budget)
        var current = prompt[0]
        for position in 0..<steps {
            if position < prompt.count { current = prompt[position] }
            let wantsToken = position >= prompt.count - 1
            let next = try stepper.step(token: current, position: position, wantsToken: wantsToken)
            guard wantsToken else { continue }
            guard let next else { throw ForkCohereError.unexpectedOutput("decoder logits") }
            if next == ForkCohereTokens.endOfText { return (output, false) }
            output.append(next)
            current = next
        }
        return (output, true)
    }
}

/// Windows of a long dictation: at most 30 s each (the encoder takes 35 s,
/// but fast French can fill the 251-token cap before), every cut at the
/// quietest 100 ms of the last 5 s before the limit. No overlap: each window
/// is decoded alone and the texts are joined with a space. Upstream
/// `split_audio_chunks_energy` with 30 s instead of 35.
enum ForkCohereWindows {
    static let maxSamples = 30 * ForkCohereShape.sampleRate
    static let searchSamples = 5 * ForkCohereShape.sampleRate
    static let energyWindowSamples = 1_600

    static func plan(_ samples: [Float], maxSamples: Int = maxSamples, searchSamples: Int = searchSamples,
                     energyWindowSamples: Int = energyWindowSamples) -> [Range<Int>] {
        guard !samples.isEmpty else { return [] }
        guard samples.count > maxSamples, maxSamples > 0 else { return [0..<samples.count] }
        var windows: [Range<Int>] = []
        var start = 0
        while start < samples.count {
            let limit = start + maxSamples
            if limit >= samples.count {
                windows.append(start..<samples.count)
                break
            }
            let cut = quietestWindowStart(samples, from: max(start, limit - searchSamples), to: limit,
                                          windowSamples: energyWindowSamples)
            // A cut at the window's start would never move on.
            let end = max(start + 1, cut)
            windows.append(start..<end)
            start = end
        }
        return windows
    }

    /// Start of the `windowSamples` stretch with the least energy, stepped by
    /// whole stretches through `[from, to)`; the middle when the range is
    /// shorter than one stretch.
    static func quietestWindowStart(_ samples: [Float], from: Int, to: Int, windowSamples: Int) -> Int {
        guard to - from > windowSamples, windowSamples > 0 else { return (from + to) / 2 }
        var quietest = from
        var lowest = Float.infinity
        samples.withUnsafeBufferPointer { buffer in
            guard let base = buffer.baseAddress else { return }
            var offset = from
            while offset + windowSamples < to {
                var energy: Float = 0
                vDSP_svesq(base + offset, 1, &energy, vDSP_Length(windowSamples))
                if energy < lowest {
                    lowest = energy
                    quietest = offset
                }
                offset += windowSamples
            }
        }
        return quietest
    }

    /// The windows' texts, one space between two, empty ones dropped.
    static func join(_ texts: [String]) -> String {
        texts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
