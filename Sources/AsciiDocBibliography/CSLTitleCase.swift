// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

/// English title casing over the complete semantic value, rather than individual
/// text leaves. Edits retain each character's formatting and link destination.
enum CSLTitleCase {
    static func isEnglish(language: String?, defaultLocale: String?) -> Bool {
        // CSL uses the style's default-locale for the assumption, independently
        // of a processor locale override. Explicit item metadata takes priority.
        (language ?? defaultLocale ?? "en").lowercased().hasPrefix("en")
    }

    static func apply(_ nodes: [AdocInline]) -> [AdocInline] {
        var protectedCase = Set<Int>()
        return apply(nodes,protectedCase:&protectedCase)
    }
    static func apply(_ nodes: [AdocInline], protectedCase: inout Set<Int>) -> [AdocInline] {
        var chars: [Character] = [], editable: [Bool] = []
        func collect(_ nodes: [AdocInline], protected: Bool = false) {
            for node in nodes {
                switch node {
                case .text(let text,_): chars += text; editable += Array(repeating:!protected,count:text.count)
                case .styled(let xs,_,_): collect(xs,protected:protected)
                case .strong(let xs,_), .emphasis(let xs,_), .mark(let xs,_): collect(xs,protected:protected)
                case .link(_,let xs,_), .xref(_,let xs,_): collect(xs,protected:protected)
                case .superscript(let xs,_), .subscript(let xs,_), .mono(let xs,_): collect(xs,protected:true)
                default:
                    let text = [node].plainText()
                    chars += text; editable += Array(repeating:false,count:text.count)
                }
            }
        }
        collect(nodes)
        for index in protectedCase where editable.indices.contains(index) { editable[index] = false }
        var words: [Range<Int>] = [], cursor = 0
        func alphanumeric(_ c: Character) -> Bool { c.isLetter || c.isNumber }
        while cursor < chars.count {
            guard alphanumeric(chars[cursor]) else { cursor += 1; continue }
            let start = cursor
            cursor += 1
            while cursor < chars.count {
                let c = chars[cursor]
                if alphanumeric(c) { cursor += 1 }
                else if "'’`.".contains(c), cursor+1 < chars.count, alphanumeric(chars[cursor+1]) { cursor += 1 }
                else { break }
            }
            // These period-bearing abbreviations are entries in the CSL list.
            if cursor < chars.count, chars[cursor] == ".", ["v","vs"].contains(String(chars[start..<cursor]).lowercased()) { cursor += 1 }
            words.append(start..<cursor)
        }
        guard !words.isEmpty else { return nodes }
        let lower = words.map { String(chars[$0]).lowercased().replacingOccurrences(of:"’",with:"'") }
        var stops = Set<Int>(), compoundStops = Set<Int>()
        for i in words.indices {
            var phrase = lower[i]
            for j in i..<min(words.count,i+3) {
                if j > i {
                    let gap = chars[words[j-1].upperBound..<words[j].lowerBound]
                    if gap.allSatisfy(\.isWhitespace) { phrase += " " }
                    else if gap.count == 1, gap.first == "-" { phrase += "-" }
                    else { break }
                    phrase += lower[j]
                }
                if CSLTitleCaseStopWords.entries.contains(phrase) {
                    stops.formUnion(i...j)
                    if phrase.contains("-") { compoundStops.formUnion(i...j) }
                }
            }
        }
        let hasLower = chars.contains { String($0) != String($0).uppercased() }
        var edits: [Int:String] = [:]
        for (i,range) in words.enumerated() {
            guard range.allSatisfy({ editable[$0] }) else { continue }
            let word = String(chars[range])
            let before = i == 0 ? chars[..<range.lowerBound] : chars[words[i-1].upperBound..<range.lowerBound]
            let after = i+1 == words.count ? chars[range.upperBound...] : chars[range.upperBound..<words[i+1].lowerBound]
            let startsCompound = after.contains("-") && !before.contains("-") && !compoundStops.contains(i)
            let initial = i == 0 || i == words.count-1 || before.contains(where:{ ":!?".contains($0) }) || before.contains(".") || startsCompound
            if stops.contains(i) && !initial {
                for n in range { edits[n] = String(chars[n]).lowercased() }
            } else if !hasLower || word == word.lowercased() {
                if !hasLower { for n in range { edits[n] = String(chars[n]).lowercased() } }
                edits[range.lowerBound] = String(chars[range.lowerBound]).uppercased()
            }
        }
        cursor = 0
        var outputCursor = 0, outputProtection = Set<Int>()
        func transform(_ nodes: [AdocInline]) -> [AdocInline] {
            nodes.map { node in
                switch node {
                case .text(let text,let span):
                    var result = ""
                    for c in text {
                        let replacement = edits[cursor] ?? String(c)
                        if protectedCase.contains(cursor) { outputProtection.formUnion(outputCursor..<(outputCursor+replacement.count)) }
                        result += replacement; cursor += 1; outputCursor += replacement.count
                    }
                    return .text(result,span:span)
                case .strong(let xs,let span): return .strong(transform(xs),span:span)
                case .styled(let xs,let style,let span): return .styled(transform(xs),style:style,span:span)
                case .emphasis(let xs,let span): return .emphasis(transform(xs),span:span)
                case .mark(let xs,let span): return .mark(transform(xs),span:span)
                case .mono(let xs,let span): return .mono(transform(xs),span:span)
                case .superscript(let xs,let span): return .superscript(transform(xs),span:span)
                case .subscript(let xs,let span): return .subscript(transform(xs),span:span)
                case .link(let target,let xs,let span): return .link(target:target,text:transform(xs),span:span)
                case .xref(let target,let xs,let span): return .xref(target:target,text:transform(xs),span:span)
                default:
                    let count = [node].plainText().count
                    for n in 0..<count where protectedCase.contains(cursor+n) { outputProtection.insert(outputCursor+n) }
                    cursor += count; outputCursor += count; return node
                }
            }
        }
        let result = transform(nodes)
        protectedCase = outputProtection
        return result
    }
}
