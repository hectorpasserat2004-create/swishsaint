// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial

import Foundation

/// The engine the person picked on the Dictation page.
enum ForkDictationEngineSetting: String, CaseIterable {
    /// The best model installed that knows the language (Cohere, then
    /// Parakeet Ultra, then Parakeet v3), else Apple.
    case auto
    case parakeet
    case parakeetUltra
    case cohere
    case apple

    static let fallback: ForkDictationEngineSetting = .auto

    /// The model this setting asks for alone, nil for Automatic and Apple.
    var localModel: ForkDictationEngineKind? {
        switch self {
        case .parakeet: return .parakeet
        case .parakeetUltra: return .parakeetUltra
        case .cohere: return .cohere
        case .auto, .apple: return nil
        }
    }
}

enum ForkDictationEngineKind: Equatable, CaseIterable {
    /// NVIDIA Parakeet TDT 0.6B v3, on this Mac.
    case parakeet
    /// NVIDIA Parakeet Ultra: same languages and speed, fewer errors.
    case parakeetUltra
    /// Cohere Transcribe 2.0 Nano, on this Mac.
    case cohere
    /// Apple's speech recognition, on this Mac or on Apple's servers.
    case apple

    /// The models that run on this Mac, best first.
    static let localModels: [ForkDictationEngineKind] = [.cohere, .parakeetUltra, .parakeet]

    var isLocalModel: Bool { self != .apple }

    /// How a record names its engine.
    var storedName: String {
        switch self {
        case .parakeet: return "parakeet"
        case .parakeetUltra: return "parakeet-ultra"
        case .cohere: return "cohere"
        case .apple: return "apple"
        }
    }

    /// The setting that asks for this engine alone.
    var setting: ForkDictationEngineSetting {
        switch self {
        case .parakeet: return .parakeet
        case .parakeetUltra: return .parakeetUltra
        case .cohere: return .cohere
        case .apple: return .apple
        }
    }
}

/// Which models are on this Mac.
struct ForkDictationInstalledModels: Equatable {
    var parakeet = false
    var parakeetUltra = false
    var cohere = false

    func contains(_ kind: ForkDictationEngineKind) -> Bool {
        switch kind {
        case .parakeet: return parakeet
        case .parakeetUltra: return parakeetUltra
        case .cohere: return cohere
        case .apple: return true
        }
    }

    var any: Bool { parakeet || parakeetUltra || cohere }
}

enum ForkDictationEngineChoice {
    /// The 25 European languages Parakeet v3 was trained on (ISO 639-1).
    /// Parakeet finds the language by itself among them.
    static var parakeetLanguages: Set<String> { ForkParakeetLanguages.supported }

    /// Whether Parakeet knows `language` (BCP 47). An empty language is the
    /// automatic one, which Parakeet detects.
    static func parakeetKnows(_ language: String) -> Bool {
        ForkParakeetLanguages.baseCode(language).isEmpty || ForkParakeetLanguages.isSupported(language)
    }

    /// The 14 languages Cohere Transcribe 2.0 was trained on (ISO 639-1).
    static let cohereLanguages: Set<String> = [
        "ar", "de", "el", "en", "es", "fr", "it", "ja", "ko", "nl", "pl", "pt", "vi", "zh",
    ]

    /// Whether Cohere knows `language` (BCP 47). An empty language is the
    /// automatic one: Cohere is then told nothing and finds it.
    static func cohereKnows(_ language: String) -> Bool {
        let base = ForkParakeetLanguages.baseCode(language)
        return base.isEmpty || cohereLanguages.contains(base)
    }

    /// The code handed to Cohere: the language when it knows it, else nil.
    static func cohereCode(_ language: String) -> String? {
        let base = ForkParakeetLanguages.baseCode(language)
        return cohereLanguages.contains(base) ? base : nil
    }

    static func knows(_ kind: ForkDictationEngineKind, _ language: String) -> Bool {
        switch kind {
        case .parakeet, .parakeetUltra: return parakeetKnows(language)
        case .cohere: return cohereKnows(language)
        case .apple: return true
        }
    }

    /// The language that picks the engine: `language` when one is chosen,
    /// else the first of the person's own. Parakeet still detects the
    /// language itself; this only keeps Automatic from handing it Japanese.
    static func choiceLanguage(_ language: String, preferred: [String]) -> String {
        language.isEmpty ? (preferred.first ?? "") : language
    }

    /// The engine for one dictation. `language`: the shortcut's own, else
    /// the dictation's, else the system's.
    static func resolve(setting: ForkDictationEngineSetting, installed: ForkDictationInstalledModels,
                        language: String) -> Result<ForkDictationEngineKind, ForkDictationFailure> {
        switch setting {
        case .apple:
            return .success(.apple)
        case .parakeet:
            return installed.parakeet ? .success(.parakeet) : .failure(.modelMissing)
        case .parakeetUltra:
            return installed.parakeetUltra ? .success(.parakeetUltra) : .failure(.modelMissing)
        case .cohere:
            return installed.cohere ? .success(.cohere) : .failure(.modelMissing)
        case .auto:
            let model = ForkDictationEngineKind.localModels.first {
                installed.contains($0) && knows($0, language)
            }
            return .success(model ?? .apple)
        }
    }

    /// The model dictation still needs for `setting`: the one it names,
    /// or Parakeet v3 for Automatic while no model is on this Mac.
    static func modelToInstall(setting: ForkDictationEngineSetting,
                               installed: ForkDictationInstalledModels) -> ForkDictationEngineKind? {
        switch setting {
        case .apple:
            return nil
        case .auto:
            return installed.any ? nil : .parakeet
        case .parakeet, .parakeetUltra, .cohere:
            guard let model = setting.localModel, !installed.contains(model) else { return nil }
            return model
        }
    }

    /// Parakeet v3 alone installed (or none): the rule before other models.
    static func resolve(setting: ForkDictationEngineSetting, parakeetInstalled: Bool,
                        language: String) -> Result<ForkDictationEngineKind, ForkDictationFailure> {
        resolve(setting: setting, installed: ForkDictationInstalledModels(parakeet: parakeetInstalled),
                language: language)
    }
}
