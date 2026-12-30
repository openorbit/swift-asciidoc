// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

struct PreparedLine {
    let runs: [StyledRun]
    var sourceLine: Int? = nil
    var sourceFragment: Int? = nil
    var extraIndent: Double = 0
    var endsParagraph: Bool = true
    var hyphenated: Bool = false
}

struct VerbatimSource: Codable {
    let blockID: Int
    let kind: BlockKind
    let language: String?
    let source: String
    let expandedLines: [String]
    let tabWidth: Int
}

struct VerbatimFragment: Codable {
    let blockID: Int
    var page: Int
    let column: Int
    var x: Double
    let top: Double
    let width: Double
    let height: Double
    let continuesFromPrevious: Bool
    let continuesOnNext: Bool
}

struct VerbatimBreaker {
    let fonts: FontCatalog
    var style: NativePDFStyle = .init()

    static func expandedLines(_ source: String, tabWidth: Int = 4) throws -> [String] {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        guard normalized.unicodeScalars.allSatisfy({
            $0.properties.generalCategory != .control || $0 == "\n" || $0 == "\t"
        }) else { throw NativePDFError.unsupported("Unsupported control character in verbatim text.") }
        return normalized.components(separatedBy: "\n").map { line in
            var result = ""
            var column = 0
            for character in line {
                if character == "\t" {
                    let spaces = tabWidth - column % tabWidth
                    result += String(repeating: " ", count: spaces)
                    column += spaces
                } else {
                    result.append(character)
                    column += 1
                }
            }
            return result
        }
    }

    func wrap(_ source: String, size: Double, width: Double) throws -> [PreparedLine] {
        var result: [PreparedLine] = []
        for (index, line) in try Self.expandedLines(source, tabWidth: style.verbatimTabWidth).enumerated() {
            let characters = Array(line)
            var start = 0
            var fragmentIndex = 0
            repeat {
                let inset = fragmentIndex == 0 ? 0 : style.verbatimContinuationInset
                let available = width - inset
                var end = start
                var fragment = ""
                while end < characters.count {
                    let candidate = fragment + String(characters[end])
                    if fonts[.code].pdf.width(of: candidate, size: size) > available { break }
                    fragment = candidate
                    end += 1
                }
                if start < characters.count, end == start {
                    throw NativePDFError.cannotFitGrapheme(String(characters[start]))
                }
                if end < characters.count {
                    // Prefer a whitespace boundary after content; indentation
                    // alone must not become an otherwise empty wrapped row.
                    var hasContent = false
                    var boundary: Int?
                    for index in start..<end {
                        if characters[index].isWhitespace {
                            if hasContent { boundary = index + 1 }
                        } else { hasContent = true }
                    }
                    if let boundary {
                        end = boundary
                        fragment = String(characters[start..<end])
                    }
                }
                result.append(.init(runs: [.init(text: fragment, style: .code)],
                    sourceLine: index + 1, sourceFragment: fragmentIndex, extraIndent: inset))
                start = end
                fragmentIndex += 1
            } while start < characters.count
        }
        return result
    }
}
