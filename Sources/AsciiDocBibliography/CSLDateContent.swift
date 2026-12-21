// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Recognize empty legacy date representations without parsing or rewriting data.
enum CSLDateContent {
    static let variables: Set<String> = ["accessed","available-date","event-date","issued","original-date","submitted"]

    /// An explicit literal remains authoritative, including an empty literal.
    /// Unparsed raw text is a display fallback only when no populated structured
    /// date is supplied. Do not mask malformed structures or infer chronology.
    static func literalForRendering(_ date: [String:CSLValue]) -> String? {
        if let literal = date["literal"]?.string { return literal }
        guard date["literal"] == nil,
              date["date-parts"] == nil || date["date-parts"] == .array([]),
              let raw = date["raw"]?.string, !raw.isEmpty else { return nil }
        return raw
    }

    static func onlyEmptyRepresentations(_ date: [String:CSLValue]) -> Bool {
        date.allSatisfy { field,value in
            switch (field,value) {
            case ("date-parts",.array(let parts)): return parts.isEmpty
            case ("literal",.string(let text)), ("raw",.string(let text)): return text.isEmpty
            default: return false
            }
        }
    }
    static func emptyForRendering(_ date: [String:CSLValue]) -> Bool {
        if onlyEmptyRepresentations(date) { return true }
        // Auxiliary metadata such as circa does not supply a printable date.
        // Nonempty raw prose is retained by the literal display fallback.
        return date["date-parts"] == .array([]) &&
            (date["raw"] == nil || date["raw"] == .string("")) &&
            (date["literal"] == nil || date["literal"] == .string(""))
    }
}
