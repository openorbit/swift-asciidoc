// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0

/// Only an immediately adjoining automatic punctuation mark is displaced.
/// Spaces and non-punctuation delimiter text retain their supplied positions.
enum CSLCitationSuffix {
    static func replacesDelimiterPunctuation(_ suffix: String) -> Bool {
        suffix.last.map { ".,;".contains($0) } ?? false
    }
    static func followingDelimiter(_ delimiter: String) -> String {
        delimiter.first.map { ".,;".contains($0) } == true ? String(delimiter.dropFirst()) : delimiter
    }
}
