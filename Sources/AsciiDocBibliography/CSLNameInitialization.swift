// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

enum CSLNameInitialization {
    static func format(_ given: String, with terminator: String, initialize: Bool, hyphenate: Bool) -> String {
        struct Token { let text: String; let initial: Bool; let hyphen: Bool }
        var tokens: [Token] = []
        for word in given.split(whereSeparator: \.isWhitespace) {
            // Lowercase-leading words are particle text, not given-name
            // initials. Keep the whole word, including its punctuation/hyphens.
            if word.first?.isLowercase == true {
                tokens.append(.init(text:String(word),initial:false,hyphen:false))
                continue
            }
            for (index,part) in word.split(separator:"-").enumerated() {
                // Only capitalized parts of a compound given name initialize.
                if initialize && index > 0 && part.first?.isLowercase == true { continue }
                let pieces = part.split(separator:".")
                let initials = !pieces.isEmpty && (part.contains(".") || pieces.allSatisfy { $0.count == 1 && $0.first!.isLetter })
                if initials {
                    for (n,piece) in pieces.enumerated() { tokens.append(.init(text:String(piece),initial:true,hyphen:index > 0 && n == 0)) }
                } else {
                    tokens.append(.init(text:initialize ? String(part.prefix(1)) : String(part),initial:initialize,hyphen:index > 0))
                }
            }
        }
        var result = "", previousInitial = false
        for token in tokens {
            if !result.isEmpty {
                if token.hyphen && (hyphenate || !token.initial || !previousInitial) {
                    result = result.trimmingCharacters(in:.whitespaces)+"-"
                } else if !previousInitial || !token.initial {
                    if result.last?.isWhitespace != true { result += " " }
                }
            }
            result += token.text + (token.initial ? terminator : "")
            previousInitial = token.initial
        }
        return result.trimmingCharacters(in:.whitespaces)
    }
}
