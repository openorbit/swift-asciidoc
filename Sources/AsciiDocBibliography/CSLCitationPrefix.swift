// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0

/// A conservative boundary heuristic for note-style term capitalization. A
/// single token ending in a period may be an abbreviation, rather than a sentence.
/// Prefix text remains literal; this neither parses markup nor rewrites punctuation.
enum CSLCitationPrefix {
    static func allowsInitialCapital(_ prefix: String) -> Bool {
        guard prefix.split(whereSeparator: \.isWhitespace).count > 1 else { return false }
        let terminal = prefix.reversed().drop { $0.isWhitespace || "\"'”’»".contains($0) }.first
        return terminal.map { ".!?;:".contains($0) } ?? false
    }
}
