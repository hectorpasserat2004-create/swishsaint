// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Martial

/// The languages the official app speaks and the fork's texts do not yet
/// (Dutch, Czech and Catalan, added in December 2026): each of the fork's
/// strings tables answers them with its closest translated language instead
/// of failing to build. Czech reads Slovak, Catalan reads Spanish, Dutch gets
/// English. A table that gains its own translation adds its `case` before
/// this fallback, which then no longer applies to it.
extension AppLanguage {
    var forkFallback: AppLanguage {
        switch self {
        case .cs: return .sk
        case .ca: return .es
        case .nl: return .enUS
        default: return self
        }
    }

    /// The languages answered through `forkFallback`.
    static let forkUntranslated: Set<AppLanguage> = [.nl, .cs, .ca]

    /// The languages the fork's texts are written in: what its translation
    /// tests check, every one of them really translated.
    static let forkTranslated = allCases.filter { !forkUntranslated.contains($0) }
}
