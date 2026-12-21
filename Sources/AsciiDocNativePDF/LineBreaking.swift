// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

struct ParagraphSource: Codable { let blockID: Int; let runs: [StyledRun] }

struct LineBreaker {
    let fonts: FontCatalog
    func wrap(_ runs: [StyledRun], size: Double, width: Double) throws -> [[StyledRun]] {
        try detailed(runs, size: size, width: width, honorDiscretionary: false).map(\.runs)
    }

    func detailed(_ runs: [StyledRun], size: Double, width: Double, hyphenator: NativePDFHyphenator? = nil, honorDiscretionary: Bool = true) throws -> [PreparedLine] {
        var tokens: [(runs: [StyledRun], whitespace: Bool, newline: Bool)] = []
        for run in runs {
            if run.footnote != nil || run.equation != nil {
                if let last = tokens.indices.last, !tokens[last].whitespace, !tokens[last].newline { Self.append(run, to: &tokens[last].runs) }
                else { tokens.append(([run], false, false)) }
                continue
            }
            for char in run.text {
                let newline = char.isNewline
                let whitespace = char.isWhitespace && char != "\u{00A0}" && char != "\u{202F}"
                let value = char == "\t" ? "    " : String(char)
                let fragment = StyledRun(text: value, style: run.style, link: run.link, script: run.script, smallCaps:run.smallCaps,oblique:run.oblique,underline:run.underline)
                if !newline, let last = tokens.indices.last, !tokens[last].newline, tokens[last].whitespace == whitespace {
                    Self.append(fragment, to: &tokens[last].runs)
                } else { tokens.append(([fragment], whitespace, newline)) }
            }
        }
        var output: [PreparedLine] = [], line: [StyledRun] = [], spaces: [StyledRun] = []
        func emit(final: Bool, hyphenated: Bool = false) {
            output.append(.init(runs: line, endsParagraph: final, hyphenated: hyphenated)); line = []; spaces = []
        }
        for token in tokens {
            if token.newline { emit(final: true); continue }
            if token.whitespace { spaces = Self.merged(spaces, token.runs); continue }
            var (remaining, positions) = Self.word(token.runs, hyphenator: hyphenator, enabled: honorDiscretionary)
            while !remaining.isEmpty {
                let gap = line.isEmpty ? [] : spaces
                let candidate = Self.merged(Self.merged(line, gap), remaining)
                if fonts.width(candidate, size: size) <= width { line = candidate; break }
                var chosen: (prefix: [StyledRun], suffix: [StyledRun], position: Int)?
                for position in positions.reversed() {
                    let (prefix, suffix) = Self.split(remaining, at: position)
                    guard let last = prefix.last else { continue }
                    let hyphen = StyledRun(text: "-", style: last.style, link: last.link, script: last.script, smallCaps:last.smallCaps, oblique:last.oblique, underline:last.underline, sourceText: "")
                    if fonts.width(Self.merged(Self.merged(line, gap), prefix + [hyphen]), size: size) <= width {
                        chosen = (prefix + [hyphen], suffix, position); break
                    }
                }
                if let chosen {
                    let source = remaining.map(\.logicalText).joined()
                    var prefix = chosen.prefix, suffix = chosen.suffix
                    for i in prefix.indices { prefix[i].sourceText = i == 0 ? source : "" }
                    for i in suffix.indices { suffix[i].sourceText = "" }
                    line = Self.merged(Self.merged(line, gap), prefix)
                    emit(final: false, hyphenated: true)
                    remaining = suffix; positions = positions.filter { $0 > chosen.position }.map { $0 - chosen.position }
                    continue
                }
                if !line.isEmpty { emit(final: false); continue }
                // Preserve the existing last-resort grapheme wrapping for words
                // without a usable discretionary break, and keep note markers atomic.
                for run in remaining {
                    let fragments = run.footnote == nil && run.equation == nil ? run.text.map(String.init) : [run.text]
                    for text in fragments {
                        var fragment = run; fragment.text = text
                        let candidate = Self.merged(line, [fragment])
                        if fonts.width(candidate, size: size) > width {
                            guard !line.isEmpty else {
                                if run.equation != nil { throw NativePDFError.unsupported("An equation is wider than its text region; equations are not split or scaled down.") }
                                throw NativePDFError.cannotFitGrapheme(text)
                            }
                            emit(final: false)
                        }
                        guard fonts.width([fragment], size: size) <= width else {
                            if run.equation != nil { throw NativePDFError.unsupported("An equation is wider than its text region; equations are not split or scaled down.") }
                            throw NativePDFError.cannotFitGrapheme(text)
                        }
                        Self.append(fragment, to: &line)
                    }
                }
                break
            }
            spaces = []
        }
        if !line.isEmpty { emit(final: true) }
        return output
    }

    private static func word(_ input: [StyledRun], hyphenator: NativePDFHyphenator?, enabled: Bool) -> ([StyledRun], [Int]) {
        guard enabled, !input.contains(where: { $0.style == .code || $0.footnote != nil || $0.equation != nil }) else { return (input, []) }
        var runs = input, manual: [Int] = [], offset = 0
        for i in runs.indices where runs[i].footnote == nil {
            var clean = ""
            for char in runs[i].text {
                if char == "\u{00AD}" { manual.append(offset) }
                else { clean.append(char); offset += 1 }
            }
            runs[i].text = clean
        }
        let text = runs.filter { $0.footnote == nil }.map(\.text).joined()
        let chars = Array(text)
        manual = manual.filter { $0 > 0 && $0 < chars.count && chars[$0-1].isLetter && chars[$0].isLetter }
        var automatic: [Int] = []
        if let hyphenator, let first = chars.firstIndex(where: \.isLetter), let last = chars.lastIndex(where: \.isLetter) {
            let core = String(chars[first...last])
            // Avoid acronyms, digits, URLs, and punctuation within words.
            if core != core.uppercased(), !chars.contains(where: \.isNumber), core.allSatisfy(\.isLetter) {
                automatic = hyphenator.breakPositions(in: core).map { $0 + first }
            }
        }
        return (runs.filter { !$0.text.isEmpty }, Array(Set(manual + automatic)).sorted())
    }

    private static func split(_ runs: [StyledRun], at position: Int) -> ([StyledRun], [StyledRun]) {
        var left: [StyledRun] = [], right: [StyledRun] = [], offset = 0
        for run in runs {
            let take = max(0, min(position - offset, run.text.count))
            if take > 0 { var part = run; part.text = String(run.text.prefix(take)); left.append(part) }
            if take < run.text.count { var part = run; part.text = String(run.text.dropFirst(take)); right.append(part) }
            offset += run.text.count
        }
        return (left, right)
    }

    static func merged(_ a: [StyledRun], _ b: [StyledRun]) -> [StyledRun] {
        var result = a
        for run in b { append(run, to: &result) }
        return result
    }
    static func append(_ run: StyledRun, to runs: inout [StyledRun]) {
        if let last = runs.indices.last, runs[last].style == run.style, runs[last].link == run.link, runs[last].script == run.script, runs[last].smallCaps == run.smallCaps, runs[last].oblique == run.oblique, runs[last].underline == run.underline,
           runs[last].footnote == run.footnote, runs[last].equation == nil, run.equation == nil, runs[last].sourceText == nil, run.sourceText == nil { runs[last].text += run.text }
        else { runs.append(run) }
    }
}

enum ParagraphGeometry {
    struct Result { let runs: [StyledRun]; let width: Double; let naturalWidth: Double; let wordSpacing: Double; let limited: Bool }
    static func resolve(_ line: PreparedLine, width: Double, size: Double, fonts: FontCatalog, style: NativePDFStyle) -> Result {
        let original = fonts.width(line.runs, size: size)
        func ragged(_ limited: Bool = false) -> Result { .init(runs: line.runs, width: original, naturalWidth: original, wordSpacing: 0, limited: limited) }
        guard style.paragraphAlignment == .justified, !line.endsParagraph else { return ragged() }
        var chunks: [StyledRun] = []
        for run in line.runs {
            guard run.footnote == nil, run.equation == nil, run.style != .code else { chunks.append(run); continue }
            var current = "", space: Bool?
            for char in run.text {
                let next = char == " "
                if let space, space != next {
                    var part = run; part.text = current; chunks.append(part); current = ""
                }
                current.append(char); space = next
            }
            if !current.isEmpty { var part = run; part.text = current; chunks.append(part) }
        }
        let count = chunks.reduce(0) { $0 + $1.stretchableSpaces }
        guard count > 0 else { return ragged() }
        let natural = fonts.width(chunks, size: size)
        let extra = (width - natural) / Double(count)
        let smallest = chunks.filter { $0.stretchableSpaces > 0 }.map { fonts[$0.style].pdf.width(of: " ", size: size) }.min() ?? 0
        guard extra > 0, extra <= smallest * style.maximumWordSpaceExpansion else { return ragged(extra > 0) }
        return .init(runs: chunks, width: width, naturalWidth: natural, wordSpacing: extra, limited: false)
    }
}
