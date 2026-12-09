// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial
// Ported from FluidAudio's CoherePipeline (Apache-2.0, FluidInference).

import Foundation

/// The 16,384 SentencePiece pieces of Cohere Transcribe, by token id, and the
/// way back from tokens to text.
struct ForkCohereVocabulary {
    static let fileName = "vocab.json"

    let pieces: [Int: String]

    var count: Int { pieces.count }

    init(pieces: [Int: String]) {
        self.pieces = pieces
    }

    /// Reads `{"0": "<unk>", "1": "<|nospeech|>", …}`.
    init(data: Data) throws {
        guard let dictionary = try JSONSerialization.jsonObject(with: data) as? [String: String] else {
            throw ForkCohereError.unexpectedOutput("vocab.json is not an id-to-piece map")
        }
        var pieces: [Int: String] = [:]
        pieces.reserveCapacity(dictionary.count)
        for (key, value) in dictionary {
            if let id = Int(key) { pieces[id] = value }
        }
        guard !pieces.isEmpty else { throw ForkCohereError.unexpectedOutput("vocab.json is empty") }
        self.pieces = pieces
    }

    /// The text of generated tokens. Skipped: ids 0–4 (`<unk>`,
    /// `<|nospeech|>`, `<pad>`, `<|endoftext|>`, `<|startoftranscript|>`),
    /// every `<|…|>` control piece and unknown ids. Byte pieces (`<0xC3>`)
    /// are gathered and decoded as UTF-8 together; `▁` becomes a space.
    func text(of tokens: [Int]) -> String {
        var text = ""
        var bytes: [UInt8] = []

        func flushBytes() {
            guard !bytes.isEmpty else { return }
            text += String(decoding: bytes, as: UTF8.self)
            bytes.removeAll(keepingCapacity: true)
        }

        for token in tokens where token > ForkCohereTokens.startOfTranscript {
            guard let piece = pieces[token], !piece.isEmpty, !piece.hasPrefix("<|") else { continue }
            if let byte = Self.byte(of: piece) {
                bytes.append(byte)
                continue
            }
            flushBytes()
            text += piece
        }
        flushBytes()
        return text.replacingOccurrences(of: "\u{2581}", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The byte of a SentencePiece byte-fallback piece, `<0x00>`…`<0xFF>`.
    static func byte(of piece: String) -> UInt8? {
        let scalars = piece.unicodeScalars
        guard scalars.count == 6, piece.hasPrefix("<0x"), piece.hasSuffix(">") else { return nil }
        return UInt8(piece.dropFirst(3).dropLast(), radix: 16)
    }
}
