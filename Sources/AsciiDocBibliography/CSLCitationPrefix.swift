// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0

/// Citation-item prefix rules, separate from style affixes. Prefix text remains
/// literal: these rules neither parse markup nor rewrite the supplied punctuation.
enum CSLCitationPrefix {
    /// Explicit leading punctuation replaces the automatic inter-cite delimiter.
    static func replacesDelimiter(_ prefix: String) -> Bool {
        prefix.first.map { ".,;".contains($0) } ?? false
    }

    /// A single token ending in a period may be an abbreviation rather than a sentence.
    static func allowsInitialCapital(_ prefix: String) -> Bool {
        guard prefix.split(whereSeparator: \.isWhitespace).count > 1 else { return false }
        let terminal = prefix.reversed().drop { $0.isWhitespace || "\"'”’»".contains($0) }.first
        return terminal.map { ".!?;:".contains($0) } ?? false
    }
}
