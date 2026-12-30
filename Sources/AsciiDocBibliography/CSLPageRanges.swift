// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Page-range arithmetic uses decimal strings rather than machine integers, so
/// long identifiers and leading zeros survive expansion and abbreviation.
enum CSLPageRanges {
    enum Format: String, Sendable {
        case expanded, minimal
        case minimalTwo = "minimal-two", chicago, chicago15 = "chicago-15", chicago16 = "chicago-16"
    }
    struct Edit { let range: Range<Int>; let replacement: String }
    private struct Endpoint {
        let prefix: String
        let digits: String
        let suffix: String
        let digitRange: Range<Int>
        let prefixRange: Range<Int>
    }

    static func edits(_ text: String, format: Format?, delimiter: String, normalize: Bool) -> [Edit] {
        var edits: [Edit] = []
        let chars = Array(text)
        var escaped = Set<Int>()
        for i in chars.indices where chars[i] == "\\" && i+1 < chars.count && chars[i+1] == "-" {
            escaped.insert(i+1)
            edits.append(.init(range:i..<(i+1),replacement:""))
        }
        guard normalize else { return edits }
        let token = #"[\p{L}\p{M}0-9]+(?:\.[\p{L}\p{M}0-9]+)*"#
        let expression = try! NSRegularExpression(pattern:#"(?<![\p{L}\p{M}0-9.\-–])("# + token + #")(\s*[-–]\s*)("# + token + #")(?![\p{L}\p{M}0-9.\-–])"#)
        func range(_ ns: NSRange) -> Range<Int>? {
            guard let span = Range(ns,in:text) else { return nil }
            return text.distance(from:text.startIndex,to:span.lowerBound)..<text.distance(from:text.startIndex,to:span.upperBound)
        }
        for match in expression.matches(in:text,range:NSRange(text.startIndex...,in:text)) {
            guard let left = range(match.range(at:1)), let separator = range(match.range(at:2)), let right = range(match.range(at:3)),
                  !escaped.contains(where:separator.contains) else { continue }
            let a = String(chars[left]), b = String(chars[right])
            if roman(a) && roman(b) {
                edits.append(.init(range:separator,replacement:delimiter)); continue
            }
            guard let first = endpoint(a,offset:left.lowerBound), let last = endpoint(b,offset:right.lowerBound) else { continue }
            guard first.prefix == last.prefix && first.suffix == last.suffix else {
                // Different affixes identify literal hyphens, not a page range.
                edits.append(.init(range:separator,replacement:String(chars[separator].filter { !$0.isWhitespace })))
                continue
            }
            edits.append(.init(range:separator,replacement:delimiter))
            guard let format, first.suffix.isEmpty else { continue }
            let end = expanded(first.digits,last.digits)
            // Equal or descending endpoints do not license invented rollover.
            guard compare(first.digits,end) == .orderedAscending else { continue }
            let result: String
            switch format {
            case .expanded: result = end
            case .minimal: result = minimal(first.digits,end,keep:1)
            case .minimalTwo: result = minimal(first.digits,end,keep:2)
            case .chicago, .chicago15, .chicago16:
                let canonical = canonical(first.digits)
                let lastTwo = Int(canonical.suffix(2)) ?? 0
                if canonical.count < 3 || lastTwo == 0 { result = end }
                else if (1...9).contains(lastTwo) { result = minimal(first.digits,end,keep:1) }
                else {
                    let short = minimal(first.digits,end,keep:2)
                    result = format != .chicago16 && canonical.count == 4 && end.count == 4 && short.count == 3 ? end : short
                }
            }
            if result != last.digits {
                if last.digits.hasSuffix(result) {
                    // Delete only the omitted prefix so retained digits keep
                    // their original rich-text styling.
                    edits.append(.init(range:last.digitRange.lowerBound..<(last.digitRange.upperBound-result.count),replacement:""))
                } else if result.hasSuffix(last.digits) {
                    let prefix = String(result.dropLast(last.digits.count))
                    let firstDigit = String(last.digits.prefix(1))
                    edits.append(.init(range:last.digitRange.lowerBound..<(last.digitRange.lowerBound+1),replacement:prefix+firstDigit))
                } else { edits.append(.init(range:last.digitRange,replacement:result)) }
            }
            if format != .expanded && !last.prefix.isEmpty {
                edits.append(.init(range:last.prefixRange,replacement:""))
            }
        }
        return edits
    }

    private static func endpoint(_ token: String, offset: Int) -> Endpoint? {
        let chars = Array(token)
        var end = chars.count
        while end > 0 && chars[end-1].isLetter { end -= 1 }
        var start = end
        while start > 0 && chars[start-1].isASCII && chars[start-1].isNumber { start -= 1 }
        guard start < end else { return nil }
        return .init(prefix:String(chars[..<start]),digits:String(chars[start..<end]),suffix:String(chars[end...]),
                     digitRange:(offset+start)..<(offset+end),prefixRange:offset..<(offset+start))
    }
    private static func roman(_ text: String) -> Bool {
        text.range(of:#"^(?=[MDCLXVI])M{0,3}(CM|CD|D?C{0,3})(XC|XL|L?X{0,3})(IX|IV|V?I{0,3})$"#,options:[.regularExpression,.caseInsensitive]) != nil
    }
    private static func canonical(_ number: String) -> String {
        let value = number.drop(while:{ $0 == "0" })
        return value.isEmpty ? "0" : String(value)
    }
    private static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let a = canonical(a), b = canonical(b)
        if a.count != b.count { return a.count < b.count ? .orderedAscending : .orderedDescending }
        return a == b ? .orderedSame : a.lexicographicallyPrecedes(b) ? .orderedAscending : .orderedDescending
    }
    private static func expanded(_ first: String, _ last: String) -> String {
        guard last.count < first.count else { return last }
        let candidate = String(first.prefix(first.count-last.count))+last
        return compare(first,candidate) == .orderedAscending ? candidate : last
    }
    private static func minimal(_ first: String, _ last: String, keep: Int) -> String {
        guard first.count == last.count else { return last }
        let a = Array(first), b = Array(last)
        var common = 0
        while common < a.count && a[common] == b[common] { common += 1 }
        return String(b.suffix(max(min(keep,b.count),b.count-common)))
    }
}
