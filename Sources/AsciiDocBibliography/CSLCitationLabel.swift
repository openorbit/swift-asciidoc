// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Default citeproc-style name/year labels, derived without changing CSL-JSON.
/// Pattern widths: Aaaa00:AaAa00:AaAA00:AAAA00. Explicit labels take priority.
enum CSLCitationLabel {
    static func base(_ item: CSLItem) -> String {
        if let supplied = item["citation-label"]?.scalar, !supplied.isEmpty { return supplied }
        var names: [[String:CSLValue]] = []
        for role in ["author","editor","translator"] {
            let candidates = item[role]?.array?.compactMap(\.object) ?? []
            if !candidates.isEmpty { names = candidates; break }
        }
        let widths: [Int]
        switch names.count { case 0,1: widths = [4]; case 2: widths = [2,2]; case 3: widths = [2,1,1]; default: widths = [1,1,1,1] }
        var prefix = ""
        for (name,width) in zip(names,widths) {
            let text: String
            if let literal = name["literal"]?.string { text = droppingArticle(CSLInputMarkup.plain(literal)) }
            else if let family = name["family"]?.string, !family.isEmpty {
                let words = CSLInputMarkup.plain(family).split(whereSeparator: \.isWhitespace).map(String.init)
                // Lowercase leading words in raw family values are label-only
                // particles; this does not enable display/name parsing.
                let particles = words.dropLast().prefix { $0.first?.isLowercase == true }.count
                text = droppingArticle(words.dropFirst(particles).joined(separator:" "))
            } else { text = CSLInputMarkup.plain(name["given"]?.string ?? "") }
            prefix += abbreviation(text,width:width)
        }
        if prefix.isEmpty, let title = item["title"]?.string {
            let words = CSLInputMarkup.plain(title).split(whereSeparator: \.isWhitespace).map(String.init)
            prefix = abbreviation(words.filter { !CSLTitleCaseStopWords.entries.contains($0) }.joined(),width:4)
        }
        let year = item["issued"]?.object?["date-parts"]?.array?.first?.array?.first?.scalar.flatMap(Int.init)
        return prefix + (year.flatMap { $0 == 0 ? nil : String(String($0.magnitude).suffix(2)) } ?? "00")
    }
    private static func droppingArticle(_ text: String) -> String {
        for article in ["the ","an ","a "] where text.lowercased().hasPrefix(article) { return String(text.dropFirst(article.count)) }
        return text
    }
    private static func abbreviation(_ text: String, width: Int) -> String {
        let letters = String(text.filter { $0.isLetter || $0.isNumber }.prefix(width))
        return String(letters.prefix(1)).uppercased() + letters.dropFirst().lowercased()
    }
}
