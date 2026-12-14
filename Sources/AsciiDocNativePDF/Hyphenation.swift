// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Liang patterns in whitespace-separated form (for example `hy3phen`).
/// Positions and minima count extended graphemes. Exceptions use authored
/// hyphens, for example `hy-phen-ation`; an unhyphenated exception forbids breaks.
public struct NativePDFHyphenator: Sendable {
    private struct Node: Sendable { var children: [Character: Int] = [:]; var weights: [Int] = [] }
    public let language: String
    public let leftMinimum: Int
    public let rightMinimum: Int
    private var nodes: [Node] = [Node()]
    private var exceptions: [String: [Int]] = [:]

    public init(language: String, patterns: String, exceptions: [String] = [], leftMinimum: Int = 2, rightMinimum: Int = 3) throws {
        guard !language.isEmpty, language.count <= 64,
              language.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }),
              (1...16).contains(leftMinimum), (1...16).contains(rightMinimum), patterns.utf8.count <= 4_000_000 else {
            throw NativePDFError.invalidStyle("Hyphenation needs a language tag, minima of 1...16, and bounded pattern data.")
        }
        self.language = Self.normalized(language); self.leftMinimum = leftMinimum; self.rightMinimum = rightMinimum
        for raw in patterns.split(whereSeparator: \.isWhitespace) {
            let token = String(raw).lowercased().precomposedStringWithCanonicalMapping
            var letters: [Character] = [], weights = [0]
            guard token.count <= 128 else { throw NativePDFError.invalidStyle("Hyphenation patterns are limited to 128 characters.") }
            for char in token {
                if let digit = char.asciiValue, (48...57).contains(digit) { weights[weights.count - 1] = Int(digit - 48) }
                else {
                    guard char.isLetter || char == "." else { throw NativePDFError.invalidStyle("Hyphenation patterns contain letters, boundary dots, and ASCII weights only.") }
                    letters.append(char); weights.append(0)
                }
            }
            guard !letters.isEmpty else { throw NativePDFError.invalidStyle("Empty hyphenation pattern.") }
            var node = 0
            for letter in letters {
                if let next = nodes[node].children[letter] { node = next }
                else {
                    let next = nodes.count; nodes.append(Node()); nodes[node].children[letter] = next; node = next
                }
            }
            if nodes[node].weights.isEmpty { nodes[node].weights = weights }
            else { nodes[node].weights = zip(nodes[node].weights, weights).map { max($0.0, $0.1) } }
        }
        for exception in exceptions {
            var letters = "", positions: [Int] = []
            for char in exception {
                if char == "-" { positions.append(letters.count) }
                else {
                    guard char.isLetter else { throw NativePDFError.invalidStyle("Hyphenation exceptions contain letters and hyphens only.") }
                    letters.append(char)
                }
            }
            guard !letters.isEmpty else { throw NativePDFError.invalidStyle("Empty hyphenation exception.") }
            self.exceptions[letters.lowercased().precomposedStringWithCanonicalMapping] = positions
        }
    }

    public func breakPositions(in word: String) -> [Int] {
        let count = word.count
        let folded = word.lowercased().precomposedStringWithCanonicalMapping
        guard count >= leftMinimum + rightMinimum, count <= 128,
              word.allSatisfy(\.isLetter), folded.count == count else { return [] }
        let allowed = leftMinimum...(count - rightMinimum)
        if let values = exceptions[folded] { return values.filter { allowed.contains($0) } }
        let letters = Array("." + folded + ".")
        var scores = Array(repeating: 0, count: letters.count + 1)
        for start in letters.indices {
            var node = 0
            for end in start..<letters.count {
                guard let next = nodes[node].children[letters[end]] else { break }
                node = next
                for (offset, weight) in nodes[node].weights.enumerated() {
                    scores[start + offset] = max(scores[start + offset], weight)
                }
            }
        }
        return allowed.filter { scores[$0 + 1] % 2 == 1 }
    }

    public static func bundled(language: String = "en-US") throws -> Self {
        guard normalized(language) == "en-us" else {
            throw NativePDFError.unsupported("No bundled hyphenation patterns for \(language). Supply a matching NativePDFHyphenator or disable automatic hyphenation.")
        }
        guard let url = Bundle.module.url(forResource: "hyph-en-us", withExtension: "tex", subdirectory: "Resources/Hyphenation") else {
            throw NativePDFError.missingResource("hyph-en-us.tex")
        }
        let source = try String(contentsOf: url, encoding: .utf8).components(separatedBy: .newlines)
            .map { $0.split(separator: "%", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? "" }.joined(separator: "\n")
        func group(_ name: String) throws -> String {
            let regex = try NSRegularExpression(pattern: "\\\\" + name + "\\s*\\{([^{}]*)\\}", options: [.dotMatchesLineSeparators])
            guard let match = regex.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
                  let range = Range(match.range(at: 1), in: source) else { throw NativePDFError.unsupported("Missing hyphenation data group: \(name)") }
            return String(source[range])
        }
        return try Self(language: "en-US", patterns: group("patterns"),
            exceptions: group("hyphenation").split(whereSeparator: \.isWhitespace).map(String.init))
    }

    static func normalized(_ language: String) -> String {
        let tag = language.replacingOccurrences(of: "_", with: "-").lowercased()
        return tag == "en" ? "en-us" : tag
    }
}
