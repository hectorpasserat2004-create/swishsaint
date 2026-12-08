// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial
// Ported from FluidAudio's CoherePipeline (Apache-2.0, FluidInference).

import Accelerate
import CoreML
import Foundation

/// What Cohere Transcribe heard, with how it went.
struct ForkCohereTranscript: Equatable {
    var text: String
    var windowCount: Int
    /// Windows whose decoding filled the cache before `<|endoftext|>`: their
    /// end is missing from the text.
    var cappedWindows: Int
    var tokenCount: Int
    var audioDuration: TimeInterval
    var processingTime: TimeInterval
}

/// Cohere Transcribe 2.0 Nano on Core ML (FluidInference export, q8 folder):
/// the mel front end on the CPU (ForkCohereMel), then the INT8 encoder and
/// the FP16 cache-external decoder on the Neural Engine, plain greedy.
///
/// Every model call runs on one private serial queue. The blocking methods
/// (`load`, `transcribe`) must not be called from the main thread; the
/// completion variants hop to that queue and answer on the main queue.
final class ForkCohereEngine: ForkLocalSpeechCore, @unchecked Sendable {
    static let encoderFile = "q8/cohere_encoder.mlmodelc"
    static let decoderFile = "q8/cohere_decoder_cache_external_v3.mlmodelc"
    static let vocabularyFile = "q8/vocab.json"
    static let modelFiles = [encoderFile, decoderFile, vocabularyFile]
    /// The Nano decoder: 4 layers of 4 KV heads.
    static let decoderLayers = 4
    static let decoderHeads = 4

    private let queue: DispatchQueue
    private let lock = NSLock()
    // Only touched on `queue`.
    private var models: Models?
    // Mirrors `models != nil` for other threads; guarded by `lock`.
    private var loadedDirectory: URL?

    /// The dictation runs at `.userInitiated`; a background transcription
    /// loads an instance of its own at a lower QoS.
    init(qos: DispatchQoS = .userInitiated) {
        let label = qos == .userInitiated ? "vorssaint.fork.dictation.cohere" : "vorssaint.fork.cohere.long"
        queue = DispatchQueue(label: label, qos: qos)
    }

    var isLoaded: Bool {
        lock.lock()
        defer { lock.unlock() }
        return loadedDirectory != nil
    }

    // MARK: Loading

    /// Loads the models of `directory` (the repository's folder: the files
    /// sit in its `q8/`). The first load on a Mac also compiles them for its
    /// Neural Engine, which takes a few seconds.
    func load(from directory: URL) throws {
        try queue.sync { try loadOnQueue(from: directory) }
    }

    /// Loads, then runs one second of silence so the first dictation does not
    /// pay for the Neural Engine's first run either.
    func prepare(from directory: URL, completion: @escaping (Error?) -> Void) {
        queue.async {
            var failure: Error?
            do {
                try self.loadOnQueue(from: directory)
                _ = try self.transcribeOnQueue([Float](repeating: 0, count: ForkCohereShape.sampleRate),
                                               languageCode: nil, clean: true)
            } catch {
                failure = error
            }
            DispatchQueue.main.async { completion(failure) }
        }
    }

    /// Frees the models (about 0.5 GB). A transcription in progress ends first.
    func unload() {
        queue.async {
            self.models = nil
            self.setLoadedDirectory(nil)
        }
    }

    func isMissingModel(_ error: Error) -> Bool {
        if case .missingModel = error as? ForkCohereError { return true }
        return false
    }

    private func loadOnQueue(from directory: URL) throws {
        if models?.directory == directory { return }
        models = nil
        setLoadedDirectory(nil)
        for file in Self.modelFiles where !FileManager.default.fileExists(
            atPath: directory.appendingPathComponent(file).path) {
            throw ForkCohereError.missingModel(file)
        }
        let vocabulary = try ForkCohereVocabulary(
            data: Data(contentsOf: directory.appendingPathComponent(Self.vocabularyFile)))

        func model(_ file: String) throws -> MLModel {
            let configuration = MLModelConfiguration()
            // On the GPU the INT8 encoder is expanded to full precision
            // (gigabytes, a minute's first run): FluidAudio keeps both models
            // on the Neural Engine.
            configuration.computeUnits = .cpuAndNeuralEngine
            return try MLModel(contentsOf: directory.appendingPathComponent(file), configuration: configuration)
        }
        let encoder = try model(Self.encoderFile)
        let decoder = try model(Self.decoderFile)
        models = try Models(directory: directory, encoder: encoder, decoder: decoder, vocabulary: vocabulary)
        setLoadedDirectory(directory)
    }

    private func setLoadedDirectory(_ directory: URL?) {
        lock.lock()
        loadedDirectory = directory
        lock.unlock()
    }

    // MARK: Transcribing

    /// Transcribes 16 kHz mono samples of any length. `languageCode` ("fr",
    /// "de-CH"…) names one of the 14 languages; nil, or any other, lets the
    /// model detect it. `clean` drops fillers and repetitions.
    func transcribe(_ samples: [Float], languageCode: String?, clean: Bool = true) throws -> String {
        try transcribeDetailed(samples, languageCode: languageCode, clean: clean).text
    }

    func transcribeDetailed(_ samples: [Float], languageCode: String?, clean: Bool = true) throws
        -> ForkCohereTranscript {
        try queue.sync { try transcribeOnQueue(samples, languageCode: languageCode, clean: clean) }
    }

    func transcribeText(_ samples: [Float], languageCode: String?,
                        completion: @escaping (Result<String, Error>) -> Void) {
        queue.async {
            let result = Result { try self.transcribeOnQueue(samples, languageCode: languageCode, clean: true).text }
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func transcribeOnQueue(_ samples: [Float], languageCode: String?, clean: Bool) throws
        -> ForkCohereTranscript {
        guard let models else { throw ForkCohereError.notLoaded }
        let started = Date()
        let prompt = ForkCoherePrompt.tokens(languageCode: languageCode, clean: clean)
        var texts: [String] = []
        var capped = 0
        var tokenCount = 0
        let windows = ForkCohereWindows.plan(samples)
        for window in windows where window.count >= ForkCohereShape.minimumSamples {
            let decoded = try autoreleasepool { () throws -> (tokens: [Int], hitCap: Bool) in
                try models.decode(samples[window], prompt: prompt)
            }
            texts.append(models.vocabulary.text(of: decoded.tokens))
            tokenCount += decoded.tokens.count
            if decoded.hitCap { capped += 1 }
        }
        return ForkCohereTranscript(text: ForkCohereWindows.join(texts), windowCount: windows.count,
                                    cappedWindows: capped, tokenCount: tokenCount,
                                    audioDuration: Double(samples.count) / Double(ForkCohereShape.sampleRate),
                                    processingTime: Date().timeIntervalSince(started))
    }

    // MARK: Models

    private final class Models {
        let directory: URL
        let encoder: MLModel
        let vocabulary: ForkCohereVocabulary
        let mel = ForkCohereMel()
        /// The encoder's input, reused from one window to the next.
        let features: MLMultiArray
        let featureLength: MLMultiArray
        let encoderFrames: Int
        let steps: ForkCohereDecoderSteps

        init(directory: URL, encoder: MLModel, decoder: MLModel, vocabulary: ForkCohereVocabulary) throws {
            self.directory = directory
            self.encoder = encoder
            self.vocabulary = vocabulary
            features = try MLMultiArray(
                shape: [1, NSNumber(value: ForkCohereMel.melCount), NSNumber(value: ForkCohereShape.melFrames)],
                dataType: .float32)
            featureLength = try MLMultiArray(shape: [1], dataType: .int32)
            guard let hidden = encoder.modelDescription.outputDescriptionsByName["hidden_states"]?
                .multiArrayConstraint, hidden.shape.count == 3 else {
                throw ForkCohereError.unexpectedOutput("encoder hidden_states")
            }
            encoderFrames = hidden.shape[1].intValue
            steps = try ForkCohereDecoderSteps(decoder: decoder, encoderFrames: encoderFrames)
        }

        /// Mel, encoder, then greedy decoding of one window (at most 35 s).
        func decode(_ samples: ArraySlice<Float>, prompt: [Int]) throws -> (tokens: [Int], hitCap: Bool) {
            let computed = mel.features(of: samples)
            let frames = min(computed.frameCount, ForkCohereShape.melFrames)
            let length = min(computed.validFrames, ForkCohereShape.melFrames)
            let destination = features.dataPointer.bindMemory(to: Float.self, capacity: features.count)
            let melStride = features.strides[1].intValue
            let frameStride = features.strides[2].intValue
            computed.values.withUnsafeBufferPointer { source in
                guard let source = source.baseAddress else { return }
                for mel in 0..<ForkCohereMel.melCount {
                    let row = destination + mel * melStride
                    let input = source + mel * computed.frameCount
                    if frameStride == 1 {
                        row.update(from: input, count: frames)
                        (row + frames).update(repeating: 0, count: ForkCohereShape.melFrames - frames)
                    } else {
                        for frame in 0..<ForkCohereShape.melFrames {
                            row[frame * frameStride] = frame < frames ? input[frame] : 0
                        }
                    }
                }
            }
            featureLength[0] = NSNumber(value: length)
            let output = try encoder.prediction(from: MLDictionaryFeatureProvider(dictionary: [
                "input_features": MLFeatureValue(multiArray: features),
                "feature_length": MLFeatureValue(multiArray: featureLength),
            ]))
            guard let hidden = output.featureValue(for: "hidden_states")?.multiArrayValue else {
                throw ForkCohereError.unexpectedOutput("encoder hidden_states")
            }
            try steps.start(encoded: hidden, validFrames: ForkCohereMasks.encoderValidFrames(
                featureLength: length, encoderFrames: encoderFrames))
            defer { steps.finish() }
            return try ForkCohereGreedy.decode(prompt: prompt, cacheLength: steps.cacheLength, stepper: steps)
        }
    }
}

/// The cache-external decoder, one call per token: the KV caches go out and
/// come back as Core ML arrays, the self-attention mask opens one slot a step.
final class ForkCohereDecoderSteps: ForkCohereDecoderStepping {
    let cacheLength: Int

    private let decoder: MLModel
    private let layers: Int
    private let inputId: MLMultiArray
    private let positionId: MLMultiArray
    private let selfMask: MLMultiArray
    private let crossMask: MLMultiArray
    /// Zeroed caches every window starts from; Core ML only reads them.
    private let emptyCaches: [MLMultiArray]
    private var caches: [MLMultiArray] = []
    private var encoded: MLFeatureValue?
    private let keyInputs: [String]
    private let valueInputs: [String]
    private let keyOutputs: [String]
    private let valueOutputs: [String]

    init(decoder: MLModel, encoderFrames: Int) throws {
        self.decoder = decoder
        let inputs = decoder.modelDescription.inputDescriptionsByName
        var layers = 0
        while inputs["k_cache_\(layers)"] != nil, inputs["v_cache_\(layers)"] != nil { layers += 1 }
        guard let cache = inputs["k_cache_0"]?.multiArrayConstraint, cache.shape.count == 4,
              layers == ForkCohereEngine.decoderLayers,
              cache.shape[1].intValue == ForkCohereEngine.decoderHeads else {
            throw ForkCohereError.unexpectedOutput("decoder layout: not Cohere Transcribe 2.0 Nano")
        }
        cacheLength = cache.shape[2].intValue
        guard let mask = inputs["attention_mask"]?.multiArrayConstraint,
              mask.shape.last?.intValue == cacheLength,
              let cross = inputs["cross_attention_mask"]?.multiArrayConstraint,
              cross.shape.last?.intValue == encoderFrames else {
            throw ForkCohereError.unexpectedOutput("decoder masks")
        }
        self.layers = layers
        inputId = try MLMultiArray(shape: [1, 1], dataType: .int32)
        positionId = try MLMultiArray(shape: [1, 1], dataType: .int32)
        selfMask = try MLMultiArray(shape: [1, 1, 1, NSNumber(value: cacheLength)], dataType: mask.dataType)
        crossMask = try MLMultiArray(shape: [1, 1, 1, NSNumber(value: encoderFrames)], dataType: cross.dataType)
        emptyCaches = try (0..<(2 * layers)).map { _ in
            let array = try MLMultiArray(shape: cache.shape, dataType: cache.dataType)
            Self.write([Float](repeating: 0, count: array.count), into: array)
            return array
        }
        keyInputs = (0..<layers).map { "k_cache_\($0)" }
        valueInputs = (0..<layers).map { "v_cache_\($0)" }
        keyOutputs = (0..<layers).map { "k_cache_\($0)_out" }
        valueOutputs = (0..<layers).map { "v_cache_\($0)_out" }
    }

    /// A new window: empty caches, every slot masked, the encoder's frames
    /// after `validFrames` masked.
    func start(encoded hidden: MLMultiArray, validFrames: Int) throws {
        guard hidden.shape.count == 3, hidden.shape[1].intValue == crossMask.count else {
            throw ForkCohereError.unexpectedOutput("encoder shape \(hidden.shape)")
        }
        encoded = MLFeatureValue(multiArray: hidden)
        caches = emptyCaches
        Self.write(ForkCohereMasks.selfAttention(step: -1, cacheLength: cacheLength), into: selfMask)
        Self.write(ForkCohereMasks.cross(validFrames: validFrames, encoderFrames: crossMask.count), into: crossMask)
    }

    /// Lets go of the window's encoder output and caches.
    func finish() {
        encoded = nil
        caches = []
    }

    func step(token: Int, position: Int, wantsToken: Bool) throws -> Int? {
        try autoreleasepool { try stepInPool(token: token, position: position, wantsToken: wantsToken) }
    }

    // Each prediction autoreleases IOSurface-backed outputs (logits and
    // eight caches): every step drains its own pool.
    private func stepInPool(token: Int, position: Int, wantsToken: Bool) throws -> Int? {
        guard let encoded, position < cacheLength else { throw ForkCohereError.notLoaded }
        inputId[0] = NSNumber(value: token)
        positionId[0] = NSNumber(value: position)
        Self.open(slot: position, of: selfMask)
        var inputs: [String: MLFeatureValue] = [
            "input_id": MLFeatureValue(multiArray: inputId),
            "position_id": MLFeatureValue(multiArray: positionId),
            "encoder_hidden_states": encoded,
            "cross_attention_mask": MLFeatureValue(multiArray: crossMask),
            "attention_mask": MLFeatureValue(multiArray: selfMask),
        ]
        for layer in 0..<layers {
            inputs[keyInputs[layer]] = MLFeatureValue(multiArray: caches[2 * layer])
            inputs[valueInputs[layer]] = MLFeatureValue(multiArray: caches[2 * layer + 1])
        }
        let output = try decoder.prediction(from: MLDictionaryFeatureProvider(dictionary: inputs))
        for layer in 0..<layers {
            guard let key = output.featureValue(for: keyOutputs[layer])?.multiArrayValue,
                  let value = output.featureValue(for: valueOutputs[layer])?.multiArrayValue else {
                throw ForkCohereError.unexpectedOutput("decoder cache \(layer)")
            }
            caches[2 * layer] = key
            caches[2 * layer + 1] = value
        }
        guard wantsToken else { return nil }
        guard let logits = output.featureValue(for: "logits")?.multiArrayValue else {
            throw ForkCohereError.unexpectedOutput("decoder logits")
        }
        return Self.argmax(logits)
    }

    /// Index of the first largest logit.
    private static func argmax(_ logits: MLMultiArray) -> Int {
        let count = logits.count
        guard count > 0 else { return 0 }
        if logits.dataType == .float32, logits.strides.last?.intValue == 1 {
            let pointer = logits.dataPointer.bindMemory(to: Float.self, capacity: count)
            var best: Float = 0
            var index: vDSP_Length = 0
            vDSP_maxvi(pointer, 1, &best, &index, vDSP_Length(count))
            return Int(index)
        }
        var bestIndex = 0
        var best = -Float.infinity
        for index in 0..<count {
            let value = logits[index].floatValue
            if value > best {
                best = value
                bestIndex = index
            }
        }
        return bestIndex
    }

    /// Writes `values` into a contiguous fp16 or fp32 array.
    private static func write(_ values: [Float], into array: MLMultiArray) {
        let count = min(values.count, array.count)
        switch array.dataType {
        case .float16:
            let pointer = array.dataPointer.bindMemory(to: Float16.self, capacity: array.count)
            for index in 0..<count { pointer[index] = Float16(values[index]) }
        case .float32:
            let pointer = array.dataPointer.bindMemory(to: Float.self, capacity: array.count)
            values.withUnsafeBufferPointer { source in
                if let base = source.baseAddress { pointer.update(from: base, count: count) }
            }
        default:
            for index in 0..<count { array[index] = NSNumber(value: values[index]) }
        }
    }

    private static func open(slot: Int, of mask: MLMultiArray) {
        switch mask.dataType {
        case .float16:
            mask.dataPointer.bindMemory(to: Float16.self, capacity: mask.count)[slot] = 0
        case .float32:
            mask.dataPointer.bindMemory(to: Float.self, capacity: mask.count)[slot] = 0
        default:
            mask[slot] = 0
        }
    }
}
