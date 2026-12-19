// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Recognize empty legacy date representations without parsing or rewriting data.
enum CSLDateContent {
    static let variables: Set<String> = ["accessed","available-date","event-date","issued","original-date","submitted"]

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
        // Nonempty raw prose remains unsupported rather than being discarded.
        return date["date-parts"] == .array([]) &&
            (date["raw"] == nil || date["raw"] == .string("")) &&
            (date["literal"] == nil || date["literal"] == .string(""))
    }
}
