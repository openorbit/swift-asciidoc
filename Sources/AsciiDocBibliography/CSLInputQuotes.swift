// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0

/// Recognize balanced quotation spans in one literal text value. Unmatched marks,
/// word-internal apostrophes and measurement marks are preserved as text.
enum CSLInputQuotes {
    indirect enum Part {
        case text(String)
        case quote([Part], open: Character, close: Character)
    }
    static func parse(_ text: String) -> [Part] {
        let chars = Array(text)
        var stack: [(kind:Int,index:Int)] = []
        var pairs: [Int:Int] = [:]
        func word(_ c: Character?) -> Bool { c.map { $0.isLetter || $0.isNumber } ?? false }
        func boundary(_ c: Character?, opening: Bool) -> Bool {
            guard let c else { return true }
            return c.isWhitespace || (opening ? "([{—–:;\"'“‘«‹" : ")]}.,;:!?\"'”’»›").contains(c)
        }
        for i in chars.indices {
            let c = chars[i]
            let kind: Int
            switch c {
            case "\"", "“", "”", "«", "»": kind = 0
            case "'", "‘", "’", "‹", "›": kind = 1
            default: continue
            }
            let before = i > 0 ? chars[i-1] : nil
            let after = i+1 < chars.count ? chars[i+1] : nil
            if kind == 1 && word(before) && word(after) { continue }
            let closes = c != "“" && c != "‘" && c != "«" && c != "‹" && before.map { !$0.isWhitespace } == true && boundary(after,opening:false)
            if closes, let match = stack.lastIndex(where: { $0.kind == kind }), i > stack[match].index+1 {
                pairs[stack[match].index] = i
                stack.removeSubrange(match...)
                continue
            }
            let opens = c != "”" && c != "’" && c != "»" && c != "›" && boundary(before,opening:true) && after.map { !$0.isWhitespace } == true
            if opens && stack.count < 64 { stack.append((kind,i)) }
        }
        func build(_ range: Range<Int>) -> [Part] {
            var parts: [Part] = [], cursor = range.lowerBound, start = cursor
            while cursor < range.upperBound {
                if let close = pairs[cursor], close < range.upperBound {
                    if start < cursor { parts.append(.text(String(chars[start..<cursor]))) }
                    parts.append(.quote(build((cursor+1)..<close),open:chars[cursor],close:chars[close]))
                    cursor = close+1; start = cursor
                } else { cursor += 1 }
            }
            if start < range.upperBound { parts.append(.text(String(chars[start..<range.upperBound]))) }
            return parts
        }
        return build(chars.indices)
    }
}
