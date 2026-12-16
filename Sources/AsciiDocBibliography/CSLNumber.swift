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
            // Page-range normalization belongs to page-range-format, which is
            // not yet supported; other number variables use en dashes.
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
