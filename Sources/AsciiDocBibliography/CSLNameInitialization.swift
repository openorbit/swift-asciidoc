// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

enum CSLNameInitialization {
    private struct Token {
        let source: Range<Int>
        let retained: Int
        let text: String
        let initial: Bool
        let hyphen: Bool
    }
    private struct Segment {
        let token: Token
        let separator: String
        let separatorSource: Int?
        let suffix: String
    }
    // Capital runs followed by lowercase text encode multi-letter initials.
    private static func initial(_ word: String) -> String {
        let capitals = word.prefix(while: \.isUppercase)
        guard capitals.count > 1, word.dropFirst(capitals.count).first?.isLowercase == true else {
            return String(word.prefix(1))
        }
        return String(capitals.prefix(1)) + capitals.dropFirst().lowercased()
    }
    private static func segments(_ given: String, with terminator: String, initialize: Bool, hyphenate: Bool) -> [Segment] {
        var positions = Dictionary(uniqueKeysWithValues:given.indices.enumerated().map { ($0.element,$0.offset) })
        positions[given.endIndex] = given.count
        var tokens: [Token] = []
        func token(_ part: Substring, text: String, initial: Bool, hyphen: Bool) -> Token {
            .init(source:positions[part.startIndex]!..<positions[part.endIndex]!,retained:initial && initialize ? min(part.count,text.count) : part.count,text:text,initial:initial,hyphen:hyphen)
        }
        for word in given.split(whereSeparator: \.isWhitespace) {
            if word.first?.isLowercase == true {
                tokens.append(token(word,text:String(word),initial:false,hyphen:false))
                continue
            }
            for (index,part) in word.split(separator:"-").enumerated() {
                if initialize && index > 0 && part.first?.isLowercase == true { continue }
                let pieces = part.split(separator:".")
                let initials = !pieces.isEmpty && (part.contains(".") || pieces.allSatisfy { $0.count == 1 && $0.first!.isLetter })
                if initials {
                    for (n,piece) in pieces.enumerated() {
                        tokens.append(token(piece,text:String(piece),initial:true,hyphen:index > 0 && n == 0))
                    }
                } else {
                    tokens.append(token(part,text:initialize ? initial(String(part)) : String(part),initial:initialize,hyphen:index > 0))
                }
            }
        }
        // Keep leading separator characters inside the initial; only trailing
        // whitespace belongs to the gap before the next token.
        let trailingCount = terminator.unicodeScalars.reversed().prefix { CharacterSet.whitespaces.contains($0) }.count
        let core = String(String.UnicodeScalarView(terminator.unicodeScalars.dropLast(trailingCount)))
        let tail = String(String.UnicodeScalarView(terminator.unicodeScalars.suffix(trailingCount)))
        var result: [Segment] = [], pending = "", previousInitial = false, previousEnd = 0
        let chars = Array(given)
        for token in tokens {
            var separator = pending
            if !result.isEmpty {
                if token.hyphen && (hyphenate || !token.initial || !previousInitial) { separator = "-" }
                else if !previousInitial || !token.initial {
                    let last = separator.last ?? result.last.flatMap { ($0.token.text+$0.suffix).last }
                    if last?.isWhitespace != true { separator += " " }
                }
            }
            let gap = previousEnd..<token.source.lowerBound
            let anchor = gap.last(where:{ chars[$0].isWhitespace || chars[$0] == "-" }) ?? gap.last
            result.append(.init(token:token,separator:result.isEmpty ? "" : separator,separatorSource:anchor,suffix:token.initial ? core : ""))
            pending = token.initial ? tail : ""
            previousInitial = token.initial; previousEnd = token.source.upperBound
        }
        return result
    }
    static func format(_ given: String, with terminator: String, initialize: Bool, hyphenate: Bool) -> String {
        segments(given,with:terminator,initialize:initialize,hyphenate:hyphenate)
            .map { $0.separator+$0.token.text+$0.suffix }.joined().trimmingCharacters(in:.whitespaces)
    }
    static func apply(_ nodes: [AdocInline], protectedCase: inout Set<Int>, with terminator: String, initialize: Bool, hyphenate: Bool) -> [AdocInline] {
        if nodes.count == 1, case .text(let text,let span) = nodes[0], protectedCase.isEmpty {
            let result = format(text,with:terminator,initialize:initialize,hyphenate:hyphenate)
            return result.isEmpty ? [] : [.text(result,span:span)]
        }
        let plain = nodes.plainText()
        var output: [AdocInline] = [], protection = Set<Int>(), offset = 0
        for segment in segments(plain,with:terminator,initialize:initialize,hyphenate:hyphenate) {
            if !segment.separator.isEmpty {
                output += segment.separatorSource.map { CSLInlineBoundary.inheritingStyle(at:$0,in:nodes,text:segment.separator) } ?? [.text(segment.separator,span:nil)]
                offset += segment.separator.count
            }
            let range = segment.token.source.lowerBound..<(segment.token.source.lowerBound+segment.token.retained)
            var part = CSLInlineBoundary.slice(range,in:nodes)
            var protected = Set(protectedCase.filter(range.contains).map { $0-range.lowerBound })
            let edits = Dictionary(uniqueKeysWithValues:segment.token.text.enumerated().map { ($0.offset,String($0.element)) })
            part = CSLWordCase.rewrite(part,edits:edits,protectedCase:&protected)
            protection.formUnion(protected.map { $0+offset })
            let length = part.plainText().count
            if !segment.suffix.isEmpty {
                part += CSLInlineBoundary.inheritingStyle(at:range.upperBound-1,in:nodes,text:segment.suffix)
                if protected.contains(length-1) { protection.formUnion((offset+length)..<(offset+length+segment.suffix.count)) }
            }
            output += part; offset += length+segment.suffix.count
        }
        protectedCase = protection
        return CSLInlineBoundary.coalesced(output)
    }
}
