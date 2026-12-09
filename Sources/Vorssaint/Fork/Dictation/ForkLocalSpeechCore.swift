// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial

import Foundation

/// A speech model that runs on this Mac from a downloaded folder: Parakeet
/// (`ForkParakeetEngine`) or Cohere Transcribe (`ForkCohereEngine`). The
/// dictation drives either through `ForkLocalSpeechEngine`, which loads it,
/// shares it and frees it when idle.
///
/// The model runs on the core's own serial queue; every completion comes
/// back on the main thread.
protocol ForkLocalSpeechCore: AnyObject {
    /// Loads the models of `directory`, then runs a short silence through
    /// them, so the first dictation pays neither the load nor the Neural
    /// Engine's first run.
    func prepare(from directory: URL, completion: @escaping (Error?) -> Void)

    /// Transcribes 16 kHz mono audio. `languageCode`: ISO 639-1 the model
    /// knows, nil to let it find the language.
    func transcribeText(_ samples: [Float], languageCode: String?,
                        completion: @escaping (Result<String, Error>) -> Void)

    /// Frees the models. A transcription in progress ends first.
    func unload()

    /// Whether `error` means files of the model are missing.
    func isMissingModel(_ error: Error) -> Bool
}

extension ForkParakeetEngine: ForkLocalSpeechCore {
    func transcribeText(_ samples: [Float], languageCode: String?,
                        completion: @escaping (Result<String, Error>) -> Void) {
        transcribe(samples, languageCode: languageCode) { result in completion(result.map(\.text)) }
    }

    func isMissingModel(_ error: Error) -> Bool {
        if case .missingModel = error as? ForkParakeetError { return true }
        return false
    }
}
