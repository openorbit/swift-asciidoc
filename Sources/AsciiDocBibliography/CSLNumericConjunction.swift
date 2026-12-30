// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Localize numeric-list symbols without reparsing locale text as input markup
/// or losing the ampersand's rich formatting.
enum CSLNumericConjunction {
    static func edits(_ text: String, symbol: String) -> [CSLPageRanges.Edit] {
        let chars = Array(text)
        var edits: [CSLPageRanges.Edit] = []
        for i in chars.indices where chars[i] == "&" {
            var start = i, end = i+1
            while start > 0 && chars[start-1].isWhitespace { start -= 1 }
            while end < chars.count && chars[end].isWhitespace { end += 1 }
            if start < i { edits.append(.init(range:start..<i,replacement:"")) }
            edits.append(.init(range:i..<(i+1),replacement:" "+symbol+" "))
            if end > i+1 { edits.append(.init(range:(i+1)..<end,replacement:"")) }
        }
        return edits
    }
}
