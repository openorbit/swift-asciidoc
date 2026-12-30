// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Recognize empty legacy date representations without parsing or rewriting data.
enum CSLDateContent {
    static let variables: Set<String> = ["accessed","available-date","event-date","issued","original-date","submitted"]

    /// Legacy optional month/day fields may be trailing empty strings. Other
    /// noninteger components must not disappear and change endpoint precision
    /// or turn malformed data into an apparently open, all-zero boundary.
    static func components(_ value: CSLValue) -> [CSLValue]? {
        guard var parts = value.array, (1...3).contains(parts.count) else { return nil }
        while parts.last == .string("") { parts.removeLast() }
        guard !parts.isEmpty, parts.allSatisfy({ $0.scalar.flatMap(Int.init) != nil }) else { return nil }
        return parts
    }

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
        let absentPartsWithOnlyMetadata = date["date-parts"] == nil &&
            Set(date.keys).isSubset(of:["circa","literal","raw"])
        return (date["date-parts"] == .array([]) || absentPartsWithOnlyMetadata) &&
            (date["raw"] == nil || date["raw"] == .string("")) &&
            (date["literal"] == nil || date["literal"] == .string(""))
    }
}
