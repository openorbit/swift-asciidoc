// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

/// Word-based CSL casing across semantic leaves, with scalar edits so combining
/// marks retain their own styling and case expansion preserves protection masks.
enum CSLWordCase {
    enum Form: String { case title, capitalizeFirst = "capitalize-first", capitalizeAll = "capitalize-all", sentence }
    static func isEnglish(language: String?, defaultLocale: String?) -> Bool {
        (language ?? defaultLocale ?? "en").lowercased().hasPrefix("en")
    }
    static func apply(_ nodes: [AdocInline], form: Form? = .title, stripPeriods: Bool = false, locale: Locale? = nil) -> [AdocInline] {
        var protection = Set<Int>()
        return apply(nodes,protectedCase:&protection,form:form,stripPeriods:stripPeriods,locale:locale)
    }
    static func apply(_ nodes: [AdocInline], protectedCase: inout Set<Int>, form: Form? = .title, stripPeriods: Bool = false, locale: Locale? = nil, historical: Bool = false, additionalStopWords: Set<String> = []) -> [AdocInline] {
        var result = nodes
        if stripPeriods {
            let chars = Array(result.plainText())
            let edits = Dictionary(uniqueKeysWithValues:chars.indices.filter { chars[$0] == "." }.map { ($0,"") })
            result = rewrite(result,edits:edits,protectedCase:&protectedCase)
        }
        guard let form else { return result }
        let plain = result.plainText(), chars = Array(plain)
        var scalarProtection: [Bool] = []
        func collect(_ nodes: [AdocInline], protected: Bool = false) {
            for node in nodes {
                switch node {
                case .text(let text,_): scalarProtection += Array(repeating:protected,count:text.unicodeScalars.count)
                case .styled(let xs,_,_), .strong(let xs,_), .emphasis(let xs,_), .mark(let xs,_): collect(xs,protected:protected)
                case .link(_,let xs,_), .xref(_,let xs,_): collect(xs,protected:protected)
                case .superscript(let xs,_), .subscript(let xs,_), .mono(let xs,_): collect(xs,protected:true)
                default: scalarProtection += Array(repeating:true,count:[node].plainText().unicodeScalars.count)
                }
            }
        }
        collect(AdocInlineAlignment.resolved(result))
        var offset = 0
        let editable = chars.indices.map { index -> Bool in
            let count = String(chars[index]).unicodeScalars.count
            defer { offset += count }
            return !protectedCase.contains(index) && !scalarProtection[offset..<(offset+count)].contains(true)
        }
        return rewrite(result,edits:plan(chars,editable:editable,form:form,locale:locale,historical:historical,additionalStopWords:additionalStopWords),protectedCase:&protectedCase)
    }
    private static func plan(_ chars: [Character], editable: [Bool], form: Form, locale: Locale?, historical: Bool, additionalStopWords: Set<String>) -> [Int:String] {
        func upper(_ text: String) -> String { locale.map { text.uppercased(with:$0) } ?? text.uppercased() }
        func lower(_ text: String) -> String { locale.map { text.lowercased(with:$0) } ?? text.lowercased() }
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
            if cursor < chars.count, chars[cursor] == ".", ["v","vs"].contains(lower(String(chars[start..<cursor]))) { cursor += 1 }
            words.append(start..<cursor)
        }
        guard !words.isEmpty else { return [:] }
        if form == .capitalizeFirst {
            let first = words[0], word = String(chars[words[0]])
            guard first.allSatisfy({ editable[$0] }), word == lower(word) else { return [:] }
            return [first.lowerBound:upper(String(chars[first.lowerBound]))]
        }
        if form == .capitalizeAll {
            var edits: [Int:String] = [:]
            for range in words where range.allSatisfy({ editable[$0] }) {
                let word = String(chars[range])
                if word == lower(word) { edits[range.lowerBound] = upper(String(chars[range.lowerBound])) }
            }
            return edits
        }
        if form == .sentence {
            if historical {
                var edits: [Int:String] = [:]
                let first = words[0]
                for index in chars.indices where editable[index] && !first.contains(index) { edits[index] = lower(String(chars[index])) }
                if editable[first.lowerBound] { edits[first.lowerBound] = upper(String(chars[first.lowerBound])) }
                return edits
            }
            let hasLower = chars.indices.contains { editable[$0] && String(chars[$0]) != upper(String(chars[$0])) }
            var edits: [Int:String] = [:]
            if !hasLower {
                for i in chars.indices where editable[i] { edits[i] = lower(String(chars[i])) }
            }
            if let first = words.first, editable[first.lowerBound] {
                let word = String(chars[first])
                if !hasLower || word == lower(word) { edits[first.lowerBound] = upper(String(chars[first.lowerBound])) }
            }
            return edits
        }
        let lowercaseWords = words.map { lower(String(chars[$0])).replacingOccurrences(of:"’",with:"'") }
        var stops = Set<Int>(), compoundStops = Set<Int>()
        for i in words.indices {
            var phrase = lowercaseWords[i]
            for j in i..<min(words.count,i+3) {
                if j > i {
                    let gap = chars[words[j-1].upperBound..<words[j].lowerBound]
                    if gap.allSatisfy(\.isWhitespace) { phrase += " " }
                    else if gap.count == 1, gap.first == "-" { phrase += "-" }
                    else { break }
                    phrase += lowercaseWords[j]
                }
                if CSLTitleCaseStopWords.entries.contains(phrase) || additionalStopWords.contains(phrase) {
                    stops.formUnion(i...j)
                    if phrase.contains("-") { compoundStops.formUnion(i...j) }
                }
            }
        }
        let hasLower = historical || chars.contains { String($0) != upper(String($0)) }
        var edits: [Int:String] = [:]
        for (i,range) in words.enumerated() {
            guard range.allSatisfy({ editable[$0] }) else { continue }
            let word = String(chars[range])
            let before = i == 0 ? chars[..<range.lowerBound] : chars[words[i-1].upperBound..<range.lowerBound]
            let after = i+1 == words.count ? chars[range.upperBound...] : chars[range.upperBound..<words[i+1].lowerBound]
            let startsCompound = after.contains("-") && !before.contains("-") && !compoundStops.contains(i)
            let initial = i == 0 || i == words.count-1 || before.contains(where:{ ":!?".contains($0) }) || (!historical && before.contains(".")) || startsCompound
            if historical {
                let loneGreek = range.count == 1 && chars[range.lowerBound].unicodeScalars.count == 1 &&
                    (0x0370...0x03FF).contains(chars[range.lowerBound].unicodeScalars.first!.value)
                let canCapitalize = range.count > 1 || i == 0 || before.contains(where:{ ":!?".contains($0) }) || after.contains("-")
                if loneGreek || !canCapitalize { continue }
            }
            if stops.contains(i) && !initial {
                if !historical { for n in range { edits[n] = lower(String(chars[n])) } }
            } else if !hasLower || word == lower(word) {
                if !hasLower { for n in range { edits[n] = lower(String(chars[n])) } }
                edits[range.lowerBound] = upper(String(chars[range.lowerBound]))
            }
        }
        return edits
    }

    static func rewrite(_ nodes: [AdocInline], edits: [Int:String], protectedCase: inout Set<Int>) -> [AdocInline] {
        guard !edits.isEmpty else { return nodes }
        let chars = Array(nodes.plainText())
        var replacements: [Int:String] = [:], protectedScalars = Set<Int>(), scalarOffset = 0
        for i in chars.indices {
            let original = Array(String(chars[i]).unicodeScalars)
            if protectedCase.contains(i) { protectedScalars.formUnion(scalarOffset..<(scalarOffset+original.count)) }
            if let edit = edits[i] {
                let changed = Array(edit.unicodeScalars)
                var prefix = 0, suffix = 0
                while prefix < min(original.count,changed.count) && original[prefix] == changed[prefix] { prefix += 1 }
                while suffix < min(original.count,changed.count)-prefix && original[original.count-1-suffix] == changed[changed.count-1-suffix] { suffix += 1 }
                if prefix < original.count-suffix {
                    replacements[scalarOffset+prefix] = String(String.UnicodeScalarView(changed[prefix..<(changed.count-suffix)]))
                    for n in (prefix+1)..<(original.count-suffix) { replacements[scalarOffset+n] = "" }
                }
            }
            scalarOffset += original.count
        }
        var cursor = 0, outputOffset = 0, outputProtection = Set<Int>()
        func transform(_ nodes: [AdocInline]) -> [AdocInline] {
            nodes.map { node in
                switch node {
                case .text(let text,let span):
                    var result = ""
                    for scalar in text.unicodeScalars {
                        let replacement = replacements[cursor] ?? String(scalar)
                        if protectedScalars.contains(cursor) { outputProtection.formUnion(outputOffset..<(outputOffset+replacement.unicodeScalars.count)) }
                        result += replacement; cursor += 1; outputOffset += replacement.unicodeScalars.count
                    }
                    return .text(result,span:span)
                case .styled(let xs,let style,let span): return .styled(transform(xs),style:style,span:span)
                case .strong(let xs,let span): return .strong(transform(xs),span:span)
                case .emphasis(let xs,let span): return .emphasis(transform(xs),span:span)
                case .mark(let xs,let span): return .mark(transform(xs),span:span)
                case .mono(let xs,let span): return .mono(transform(xs),span:span)
                case .superscript(let xs,let span): return .superscript(transform(xs),span:span)
                case .subscript(let xs,let span): return .subscript(transform(xs),span:span)
                case .link(let target,let xs,let span): return .link(target:target,text:transform(xs),span:span)
                case .xref(let target,let xs,let span): return .xref(target:target,text:transform(xs),span:span)
                default:
                    let count = [node].plainText().unicodeScalars.count
                    for n in 0..<count where protectedScalars.contains(cursor+n) { outputProtection.insert(outputOffset+n) }
                    cursor += count; outputOffset += count; return node
                }
            }
        }
        let result = transform(nodes)
        var outputCursor = 0
        protectedCase = Set(result.plainText().enumerated().compactMap { index,character in
            let count = String(character).unicodeScalars.count
            defer { outputCursor += count }
            return (outputCursor..<(outputCursor+count)).contains(where:outputProtection.contains) ? index : nil
        })
        return result
    }
}
