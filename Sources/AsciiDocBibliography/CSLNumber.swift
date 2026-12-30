// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// CSL numeric values consist of integers with optional attached letter affixes,
/// separated by ranges, commas or ampersands. Parsing is shared with is-numeric.
struct CSLNumber {
    private let parts: [String]
    var tokens: [String] { parts.filter { !["-","–",",","&"].contains($0) } }
    init?(_ text: String) {
        let token = #"\p{L}*[0-9]+\p{L}*"#
        let pattern = "^\\s*" + token + "(?:\\s*[-–,&]\\s*" + token + ")*\\s*$"
        guard text.range(of:pattern,options:.regularExpression) != nil else { return nil }
        let expression = try! NSRegularExpression(pattern:token + "|[-–,&]")
        parts = expression.matches(in:text,range:NSRange(text.startIndex...,in:text)).compactMap {
            Range($0.range,in:text).map { String(text[$0]) }
        }
    }

    func formatted(form: String, variable: String, gender: String?, locale: CSLLocaleRules) -> String {
        parts.map { part in
            switch part {
            case ",": return ", "
            case "&": return " & "
            // Page-range decisions run after rich input parsing; keep their
            // source hyphens here. Other number variables use en dashes.
            case "-": return variable == "page" ? "-" : "–"
            case "–": return "–"
            default:
                guard form != "numeric", part.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(part) else { return part }
                switch form {
                case "ordinal": return locale.ordinal(number,gender:gender)
                case "long-ordinal": return locale.longOrdinal(number,gender:gender)
                case "roman": return Self.roman(number) ?? part
                default: return part
                }
            }
        }.joined()
    }

    /// Apply a number form to endpoints after range edits, while keeping all
    /// coordinates in the original input. Locale delimiter/symbol text is never
    /// parsed for digits, and unchanged digits retain their rich formatting.
    func rangeFormattedEdits(in text: String, edits: [CSLPageRanges.Edit], form: String,
                             gender: String?, locale: CSLLocaleRules, preserveRangeHyphens: Bool = false) -> [CSLPageRanges.Edit] {
        let expression = try! NSRegularExpression(pattern:#"\p{L}*[0-9]+\p{L}*"#)
        var result = edits
        func separator(_ span: Range<String.Index>, symbol: Character, replacement: String) {
            let start = text.distance(from:text.startIndex,to:span.lowerBound)
            let end = text.distance(from:text.startIndex,to:span.upperBound)
            let index = text.distance(from:text.startIndex,to:text[span].firstIndex(of:symbol)!)
            // Remove padding independently so the separator keeps its own font.
            if start < index { result.append(.init(range:start..<index,replacement:"")) }
            result.append(.init(range:index..<(index+1),replacement:replacement))
            if index+1 < end { result.append(.init(range:(index+1)..<end,replacement:"")) }
        }
        // Range edits already chosen by the page/locator rules take priority.
        // Other numeric ranges still normalize spacing and use an en dash;
        // a page field without page-range-format retains its source hyphen.
        let ranges = try! NSRegularExpression(pattern:#"\s*[-–]\s*"#)
        for match in ranges.matches(in:text,range:NSRange(text.startIndex...,in:text)) {
            guard let span = Range(match.range,in:text) else { continue }
            let range = text.distance(from:text.startIndex,to:span.lowerBound)..<text.distance(from:text.startIndex,to:span.upperBound)
            guard !edits.contains(where:{ $0.range.overlaps(range) }) else { continue }
            let symbol: Character = text[span].contains("-") ? "-" : "–"
            let delimiter = preserveRangeHyphens ? String(symbol) : "–"
            separator(span,symbol:symbol,replacement:delimiter)
        }
        for match in expression.matches(in:text,range:NSRange(text.startIndex...,in:text)) {
            guard let span = Range(match.range,in:text) else { continue }
            let start = text.distance(from:text.startIndex,to:span.lowerBound)
            let end = text.distance(from:text.startIndex,to:span.upperBound)
            var inner = edits.filter { !$0.range.isEmpty && $0.range.lowerBound >= start && $0.range.upperBound <= end }
            var chars = Array(text[span])
            for edit in inner.sorted(by:{ $0.range.lowerBound > $1.range.lowerBound }) {
                chars.replaceSubrange((edit.range.lowerBound-start)..<(edit.range.upperBound-start),with:Array(edit.replacement))
            }
            var value = String(chars)
            guard let number = CSLNumber(value) else { continue }
            let formatted = number.formatted(form:form,variable:"page",gender:gender,locale:locale)
            guard formatted != value else { continue }
            // Numeric conversion removes zero padding. Keep those deletions
            // separate from the replacement so discarded zeros cannot supply
            // the font of an ordinal's digits or a generated word/Roman form.
            var retained = start
            for edit in inner.sorted(by:{ $0.range.lowerBound < $1.range.lowerBound }) where edit.range.lowerBound == retained && edit.replacement.isEmpty {
                retained = edit.range.upperBound
            }
            if String(text[span].dropFirst(retained-start)) == value,
               value.allSatisfy({ $0.isASCII && $0.isNumber }) {
                let padding = min(value.prefix(while:{ $0 == "0" }).count,value.count-1)
                if padding > 0 {
                    inner.append(.init(range:retained..<(retained+padding),replacement:""))
                    value = String(value.dropFirst(padding))
                }
            }
            result.removeAll { !$0.range.isEmpty && $0.range.lowerBound >= start && $0.range.upperBound <= end }
            if formatted.hasPrefix(value) {
                // Ordinal suffixes belong to the last retained digit. If range
                // expansion already replaces that digit, combine the edits.
                let suffix = String(formatted.dropFirst(value.count))
                var appended = false
                for edit in inner {
                    if edit.range.upperBound == end && !edit.replacement.isEmpty {
                        result.append(.init(range:edit.range,replacement:edit.replacement+suffix)); appended = true
                    } else { result.append(edit) }
                }
                if !appended {
                    result.append(.init(range:(end-1)..<end,replacement:String(text[span].suffix(1))+suffix))
                }
            } else {
                // Word/Roman replacements inherit the first retained digit,
                // rather than a prefix that range abbreviation has removed.
                var retained = start
                for edit in inner.sorted(by:{ $0.range.lowerBound < $1.range.lowerBound }) where edit.range.lowerBound == retained && edit.replacement.isEmpty {
                    result.append(edit); retained = edit.range.upperBound
                }
                result.append(.init(range:retained..<end,replacement:formatted))
            }
        }
        // Number extraction also normalizes commas and outer whitespace.
        let separators = try! NSRegularExpression(pattern:#"\s*,\s*|^\s+|\s+$"#)
        for match in separators.matches(in:text,range:NSRange(text.startIndex...,in:text)) {
            guard let span = Range(match.range,in:text) else { continue }
            if text[span].contains(",") { separator(span,symbol:",",replacement:", ") }
            else { result.append(.init(range:text.distance(from:text.startIndex,to:span.lowerBound)..<text.distance(from:text.startIndex,to:span.upperBound),replacement:"")) }
        }
        return result
    }

    private static func roman(_ number: Int) -> String? {
        // Bound output size and preserve values outside conventional Roman use.
        guard (1...3999).contains(number) else { return nil }
        var remainder = number, result = ""
        for (value, symbol) in [(1000,"m"),(900,"cm"),(500,"d"),(400,"cd"),(100,"c"),(90,"xc"),(50,"l"),(40,"xl"),(10,"x"),(9,"ix"),(5,"v"),(4,"iv"),(1,"i")] {
            while remainder >= value { result += symbol; remainder -= value }
        }
        return result
    }
}
