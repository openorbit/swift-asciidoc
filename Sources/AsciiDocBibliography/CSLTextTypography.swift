// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

/// Display typography for prose fields. Identifiers, locators, name records,
/// style literals and occurrence affixes keep their separate rendering policies.
enum CSLTextTypography {
    static let proseVariables: Set<String> = [
        "abstract", "annote", "archive", "archive-place", "archive_location", "archive-collection",
        "authority", "collection-title", "container-title", "container-title-short", "event", "event-title",
        "event-place", "genre", "jurisdiction", "keyword", "medium", "note", "original-publisher",
        "original-publisher-place", "original-title", "part-title", "publisher", "publisher-place",
        "references", "reviewed-title", "source", "status", "title", "title-short", "volume-title", "volume-title-short"
    ]

    /// Comparison-only prose text. Keep whitespace, symbols and numeric order;
    /// remove decoded Unicode punctuation without changing the source/display.
    static func comparisonText(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter {
            !CharacterSet.punctuationCharacters.contains($0)
        }))
    }

    /// Historical typography for unpaired quote-parser text segments. Numeric
    /// measurement marks and literal tag attributes retain their source spelling.
    static func unmatchedApostropheEdits(_ text: String) -> [Int:String] {
        let chars = Array(text)
        var edits: [Int:String] = [:], inTag = false
        for index in chars.indices {
            if chars[index] == "<" { inTag = true }
            if !inTag, chars[index] == "'", index == 0 || !chars[index-1].isNumber { edits[index] = "’" }
            if chars[index] == ">" { inTag = false }
        }
        return edits
    }

    /// Recognize word boundaries over the visible field, then replace in one
    /// scalar pass. A replacement keeps the apostrophe's own font and span;
    /// its scalar/grapheme length and all protected-case offsets stay unchanged.
    static func apostrophes(_ nodes: [AdocInline]) -> [AdocInline] {
        let chars = Array(nodes.plainText())
        guard chars.count >= 3 else { return nodes }
        var positions = Set<Int>(), offset = 0
        for index in chars.indices {
            if chars[index] == "'", index > 0, chars[index-1].isLetter {
                let internalMark = index+1 < chars.count && chars[index+1].isLetter
                let after = index+1 < chars.count ? chars[index+1] : nil
                let boundary = after == nil || after!.isWhitespace || ".,;:!?)]}\"”’»›—–…".contains(after!)
                // A trailing s-apostrophe in an alphabetic word is a bounded
                // possessive spelling. Numeric and unmatched other endings
                // retain their literal meaning; quotation pairing runs next.
                var start = index-1
                while start > 0 && chars[start-1].isLetter { start -= 1 }
                let possessive = boundary && chars[index-1].lowercased() == "s"
                    && index-start > 1 && (start == 0 || !chars[start-1].isNumber)
                if internalMark || possessive { positions.insert(offset) }
            }
            offset += chars[index].unicodeScalars.count
        }
        guard !positions.isEmpty else { return nodes }
        var cursor = 0
        func walk(_ nodes: [AdocInline]) -> [AdocInline] {
            nodes.map { node in
                switch node {
                case .text(let text,let span):
                    let scalars = text.unicodeScalars.map { scalar -> Unicode.Scalar in
                        defer { cursor += 1 }
                        return positions.contains(cursor) ? "’" : scalar
                    }
                    return .text(String(String.UnicodeScalarView(scalars)),span:span)
                case .styled(let children,let style,let span): return .styled(walk(children),style:style,span:span)
                case .emphasis(let children,let span): return .emphasis(walk(children),span:span)
                case .strong(let children,let span): return .strong(walk(children),span:span)
                case .mono(let children,let span): return .mono(walk(children),span:span)
                case .mark(let children,let span): return .mark(walk(children),span:span)
                case .superscript(let children,let span): return .superscript(walk(children),span:span)
                case .subscript(let children,let span): return .subscript(walk(children),span:span)
                case .xref(let target,let children,let span): return .xref(target:target,text:walk(children),span:span)
                case .link(let target,let children,let span): return .link(target:target,text:walk(children),span:span)
                default: cursor += [node].plainText().unicodeScalars.count; return node
                }
            }
        }
        return walk(nodes)
    }
}
