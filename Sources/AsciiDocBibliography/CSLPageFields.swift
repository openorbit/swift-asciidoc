// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Shared interpretation for the derived first page and contextual numeric
/// labels. Quantity variables differ from page/volume identifiers: volume 2 is
/// singular, whereas a total of two volumes is plural.
enum CSLPageFields {
    static func first(_ page: String, conjunction: String?) -> String {
        let text = CSLInputMarkup.plain(page).trimmingCharacters(in:.whitespacesAndNewlines)
        return components(text,conjunction:conjunction)?.first ?? text
    }

    static func isPlural(_ raw: String, variable: String, conjunction: String?) -> Bool {
        let text = CSLInputMarkup.plain(raw).trimmingCharacters(in:.whitespacesAndNewlines)
        if ["number-of-pages","number-of-volumes"].contains(variable),
           text.range(of:#"^[0-9]+(?:\.[0-9]+)?$"#,options:.regularExpression) != nil {
            let digits = text.split(separator:".")
            let whole = digits[0].drop(while:{ $0 == "0" })
            if whole.count > 1 || (whole.first ?? "0") > "1" { return true }
            if whole == "1", digits.count == 2, digits[1].contains(where:{ $0 != "0" }) { return true }
        }
        if let values = components(text,conjunction:conjunction) { return values.count > 1 }
        if variable == "locator" {
            // A trailing embedded label describes a different locator category;
            // retain the plurality of the leading page list/range.
            for boundary in text.indices.reversed() where text[boundary] == "," {
                if let values = components(String(text[..<boundary]),conjunction:conjunction) { return values.count > 1 }
            }
        }
        return false
    }

    private static func components(_ raw: String, conjunction: String?) -> [String]? {
        let text = raw.trimmingCharacters(in:.whitespacesAndNewlines)
        if let number = CSLNumber(text) { return number.tokens }
        // Labels may describe Roman page ranges and written conjunctions even
        // though these are outside CSL's digit-based is-numeric condition.
        var words = ["and"]
        if let conjunction = conjunction?.trimmingCharacters(in:.whitespacesAndNewlines), !conjunction.isEmpty {
            words.append(conjunction)
        }
        let conjunctions = words.map(NSRegularExpression.escapedPattern(for:)).joined(separator:"|")
        let pattern = #"\s*(?:,\s*(?:(?:"# + conjunctions + #")\s+|&\s*)?|[-–&])\s*|\s+(?:"# + conjunctions + #")\s+"#
        guard let separator = try? NSRegularExpression(pattern:pattern,options:.caseInsensitive) else { return nil }
        let range = NSRange(text.startIndex...,in:text)
        var cursor = text.startIndex, values: [String] = []
        for match in separator.matches(in:text,range:range) {
            guard let span = Range(match.range,in:text) else { return nil }
            values.append(String(text[cursor..<span.lowerBound]))
            cursor = span.upperBound
        }
        values.append(String(text[cursor...]))
        guard values.allSatisfy({ token in
            if let number = CSLNumber(token), number.tokens.count == 1 { return true }
            // Canonical Roman numerals, without treating arbitrary hyphenated
            // words or digit-free suffixes such as the B in 3-B as ranges.
            return token.range(of:#"^(?=[MDCLXVI])M{0,3}(CM|CD|D?C{0,3})(XC|XL|L?X{0,3})(IX|IV|V?I{0,3})$"#,options:[.regularExpression,.caseInsensitive]) != nil
        }) else { return nil }
        return values
    }
}
