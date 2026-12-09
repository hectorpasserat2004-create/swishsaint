// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial

import Foundation

enum ForkCohereTests {
    static func run(_ suite: TestSuite) {
        mel(suite)
        tokenizer(suite)
        prompt(suite)
        masks(suite)
        greedy(suite)
        windows(suite)
    }

    // MARK: Mel front end

    /// 0.5 s: a 440 Hz tone plus a 1234.5 Hz one that fades in, so no mel row
    /// is flat.
    private static func syntheticSignal() -> [Float] {
        let count = 8_000
        return (0..<count).map { index in
            let time = Double(index) / 16_000
            let tone = 0.5 * sin(2 * Double.pi * 440 * time)
            let rising = 0.25 * (Double(index) / Double(count)) * sin(2 * Double.pi * 1234.5 * time + 0.3)
            return Float(tone + rising)
        }
    }

    private static func mel(_ suite: TestSuite) {
        let features = ForkCohereMel().features(of: syntheticSignal()[...])
        suite.expect(features.frameCount == 51 && features.validFrames == 50
                         && features.values.count == 128 * 51,
                     "0.5 s gives 50 audio frames and the centred last one, 128 mels each")

        // Reference: transformers 5.27 CohereAsrFeatureExtractor(dither=0) on
        // the same signal (input_features[frame, mel]).
        let golden: [(mel: Int, frame: Int, value: Double)] = [
            (0, 0, 5.781633), (5, 10, -0.337734), (10, 25, -0.247355), (20, 3, -0.151020),
            (40, 49, 2.397866), (64, 30, -0.211234), (100, 12, -0.227592), (127, 49, 2.302390),
        ]
        for point in golden {
            suite.expectClose(Double(features.value(mel: point.mel, frame: point.frame)), point.value,
                              "mel[\(point.mel)][\(point.frame)] matches the upstream extractor", tol: 2e-3)
        }
        var absoluteSum: Double = 0
        for mel in 0..<128 {
            for frame in 0..<50 { absoluteSum += Double(abs(features.value(mel: mel, frame: frame))) }
        }
        suite.expectClose(absoluteSum, 3046.93, "the whole matrix matches the upstream extractor", tol: 1.5)

        var normalised = true
        for mel in 0..<128 {
            let row = (0..<50).map { Double(features.value(mel: mel, frame: $0)) }
            let mean = row.reduce(0, +) / 50
            let deviation = (row.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / 49).squareRoot()
            if abs(mean) > 1e-3 || abs(deviation - 1) > 1e-3 || features.value(mel: mel, frame: 50) != 0 {
                normalised = false
            }
        }
        suite.expect(normalised, "each mel has zero mean and unit deviation over the audio, the padding frame is 0")

        let silence = ForkCohereMel().features(of: [Float](repeating: 0, count: 16_000)[...])
        suite.expect(silence.validFrames == 100 && silence.values.allSatisfy(\.isFinite),
                     "digital silence stays finite")
        let empty = ForkCohereMel().features(of: [Float]()[...])
        suite.expect(empty.frameCount == 1 && empty.validFrames == 0 && empty.values.allSatisfy { $0 == 0 },
                     "no audio gives one zero frame")

        let filters = ForkCohereMel.slaneyFilters()
        suite.expect(filters.count == 128 * 257 && filters.allSatisfy { $0 >= 0 }
                         && (0..<128).allSatisfy { mel in (0..<257).contains { filters[mel * 257 + $0] > 0 } },
                     "128 Slaney filters over 257 bins, none empty")
        suite.expectClose(Double(ForkCohereMel.hertzToMel(1000)), 15, "1 kHz is mel 15 on the Slaney scale")
        suite.expectClose(Double(ForkCohereMel.melToHertz(ForkCohereMel.hertzToMel(6000))), 6000,
                          "mel and hertz convert back", tol: 0.05)
    }

    // MARK: Tokens to text

    private static func tokenizer(_ suite: TestSuite) {
        let vocabulary = ForkCohereVocabulary(pieces: [
            0: "<unk>", 1: "<|nospeech|>", 2: "<pad>", 3: "<|endoftext|>", 4: "<|startoftranscript|>",
            21: "<|unklang|>", 69: "<|fr|>", 222: "<|clean|>", 13_764: "\u{2581}",
            300: "\u{2581}Bonjour", 301: "\u{2581}caf", 302: "<0xC3>", 303: "<0xA9>", 304: ",",
            305: "\u{2581}ça", 306: "\u{2581}va", 307: "<0x3F>", 308: "<0xE2>", 309: "<0x82>", 310: "<0xAC>",
        ])
        suite.expect(vocabulary.text(of: [300, 301, 302, 303, 304, 305, 306, 307]) == "Bonjour café, ça va?",
                     "▁ becomes a space, byte pieces join into UTF-8, the leading space is trimmed")
        suite.expect(vocabulary.text(of: [0, 1, 2, 4, 21, 69, 222, 13_764, 300, 999, 3]) == "Bonjour",
                     "control, special and unknown tokens are skipped")
        suite.expect(vocabulary.text(of: [306, 308, 309, 310]) == "va€",
                     "a three-byte character spread over three pieces")
        suite.expect(vocabulary.text(of: [302, 300]) == "\u{FFFD} Bonjour",
                     "a byte cut short by a piece is flushed as a replacement character")
        suite.expect(vocabulary.text(of: []).isEmpty, "no token, no text")

        suite.expect(ForkCohereVocabulary.byte(of: "<0x41>") == 0x41 && ForkCohereVocabulary.byte(of: "<0xff>") == 0xFF,
                     "byte pieces are read in hexadecimal")
        suite.expect(ForkCohereVocabulary.byte(of: "<0x1G>") == nil && ForkCohereVocabulary.byte(of: "<0x411>") == nil
                         && ForkCohereVocabulary.byte(of: "\u{2581}a") == nil,
                     "anything else is not a byte")

        let data = Data(#"{"0": "<unk>", "300": "▁Bonjour", "x": "ignored"}"#.utf8)
        let loaded = try? ForkCohereVocabulary(data: data)
        suite.expect(loaded?.count == 2 && loaded?.pieces[300] == "\u{2581}Bonjour",
                     "vocab.json maps ids to pieces")
        suite.expect((try? ForkCohereVocabulary(data: Data("[1, 2]".utf8))) == nil
                         && (try? ForkCohereVocabulary(data: Data("{}".utf8))) == nil,
                     "a file that is no id-to-piece map is refused")
    }

    // MARK: Prompt

    private static func prompt(_ suite: TestSuite) {
        suite.expect(ForkCoherePrompt.tokens(languageCode: "fr", clean: true) == [13_764, 7, 4, 5, 222, 69],
                     "French clean prompt")
        suite.expect(ForkCoherePrompt.tokens(languageCode: "en", clean: false) == [13_764, 7, 4, 5, 221, 62],
                     "English verbatim prompt")
        suite.expect(ForkCoherePrompt.tokens(languageCode: nil, clean: true).last == 21,
                     "no language: the model detects it")
        suite.expect(ForkCoherePrompt.tokens(languageCode: "ru", clean: true).last == 21
                         && ForkCoherePrompt.tokens(languageCode: "", clean: true).last == 21,
                     "a language the model does not know: it detects one")
        suite.expect(ForkCohereTokens.language("fr-FR") == 69 && ForkCohereTokens.language("EN_us") == 62
                         && ForkCohereTokens.language("de-CH") == 76,
                     "regions and case are ignored")
        let expected: [String: Int] = [
            "en": 62, "fr": 69, "de": 76, "es": 169, "it": 97, "pt": 149, "nl": 60,
            "pl": 148, "el": 77, "ar": 28, "ja": 98, "zh": 50, "vi": 194, "ko": 110,
        ]
        suite.expect(expected.allSatisfy { ForkCohereTokens.language($0.key) == $0.value }
                         && ForkCohereTokens.languages.count == 14,
                     "the 14 language tokens of the vocabulary")
    }

    // MARK: Masks

    private static func masks(_ suite: TestSuite) {
        suite.expect(ForkCohereMasks.encoderValidFrames(featureLength: 3_500, encoderFrames: 438) == 438,
                     "35 s fill the encoder")
        suite.expect(ForkCohereMasks.encoderValidFrames(featureLength: 3_000, encoderFrames: 438) == 375,
                     "30 s: three stride-2 convolutions")
        suite.expect(ForkCohereMasks.encoderValidFrames(featureLength: 100, encoderFrames: 438) == 13
                         && ForkCohereMasks.encoderValidFrames(featureLength: 0, encoderFrames: 438) == 1,
                     "short audio keeps at least one frame")
        let masked = ForkCohereMasks.masked
        suite.expect(ForkCohereMasks.cross(validFrames: 2, encoderFrames: 4) == [0, 0, masked, masked],
                     "cross attention: the encoder padding is masked")
        suite.expect(ForkCohereMasks.selfAttention(step: 2, cacheLength: 5) == [0, 0, 0, masked, masked]
                         && ForkCohereMasks.selfAttention(step: -1, cacheLength: 2) == [masked, masked],
                     "self attention: slots up to this step are open")
    }

    // MARK: Greedy loop

    private final class ScriptedDecoder: ForkCohereDecoderStepping {
        var answers: [Int]
        var fed: [(token: Int, position: Int, wantsToken: Bool)] = []

        init(_ answers: [Int]) {
            self.answers = answers
        }

        func step(token: Int, position: Int, wantsToken: Bool) throws -> Int? {
            fed.append((token, position, wantsToken))
            guard wantsToken else { return nil }
            return answers.count > 1 ? answers.removeFirst() : answers.first
        }
    }

    private static func greedy(_ suite: TestSuite) {
        let prompt = ForkCoherePrompt.tokens(languageCode: "fr", clean: true)
        let decoder = ScriptedDecoder([500, 501, ForkCohereTokens.endOfText])
        let result = try? ForkCohereGreedy.decode(prompt: prompt, cacheLength: 256, stepper: decoder)
        suite.expect(result?.tokens == [500, 501] && result?.hitCap == false,
                     "tokens come until <|endoftext|>, which is not kept")
        suite.expect(decoder.fed.map(\.token) == prompt + [500, 501]
                         && decoder.fed.map(\.position) == Array(0..<8)
                         && decoder.fed.map(\.wantsToken) == [false, false, false, false, false, true, true, true],
                     "the prompt is fed one token per position, the last prompt step gives the first output")

        let capped = try? ForkCohereGreedy.decode(prompt: prompt, cacheLength: 8, stepper: ScriptedDecoder([42]))
        suite.expect(capped?.tokens == [42, 42, 42] && capped?.hitCap == true,
                     "a full cache stops the window and says so")
        suite.expect(ForkCohereGreedy.budget(cacheLength: 256, promptCount: 6) == 251,
                     "251 output tokens per window with the 256-slot cache")
    }

    // MARK: Windows

    private static func windows(_ suite: TestSuite) {
        let rate = 16_000
        // 70 s of tone with two 0.3 s silences, at 27 s and 55.5 s.
        var audio = (0..<(70 * rate)).map { Float(0.5 * sin(Double($0) * 0.2)) }
        for start in [27 * rate, 55 * rate + rate / 2] {
            for index in start..<(start + 3 * rate / 10) { audio[index] = 0 }
        }
        let plan = ForkCohereWindows.plan(audio)
        suite.expect(plan == [0..<(27 * rate), (27 * rate)..<(55 * rate + rate / 2), (55 * rate + rate / 2)..<audio.count],
                     "each window ends in the silence found in its last 5 s")

        let toneOnly = (0..<(95 * rate)).map { Float(0.5 * sin(Double($0) * 0.2)) }
        let forced = ForkCohereWindows.plan(toneOnly)
        let contiguous = zip(forced, forced.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound }
        suite.expect(forced.first?.lowerBound == 0 && forced.last?.upperBound == toneOnly.count && contiguous
                         && forced.allSatisfy { $0.count <= 30 * rate }
                         && forced.dropLast().allSatisfy { $0.count >= 25 * rate },
                     "without a pause, windows still cover everything, 25 to 30 s each")

        suite.expect(ForkCohereWindows.plan([Float](repeating: 0.1, count: 30 * rate)) == [0..<(30 * rate)],
                     "30 s is one window")
        suite.expect(ForkCohereWindows.plan([]).isEmpty, "no audio, no window")
        suite.expect(ForkCohereWindows.quietestWindowStart([1, 1, 1], from: 0, to: 3, windowSamples: 1_600) == 1,
                     "a search range shorter than one stretch cuts in its middle")

        suite.expect(ForkCohereWindows.join(["  Bonjour.", "", " ", "Ça va ? "]) == "Bonjour. Ça va ?",
                     "window texts are joined with one space")
    }
}
