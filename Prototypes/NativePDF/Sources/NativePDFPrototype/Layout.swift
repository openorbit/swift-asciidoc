// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

struct StyledRun: Equatable, Codable, Sendable {
    var text: String
    var style: FontStyle
}

enum BlockKind: Equatable {
    case title, heading, paragraph, pageBreak, columnBreak
    var size: Double { switch self { case .title: 25; case .heading: 14.5; case .paragraph: 11.2; default: 0 } }
    var leading: Double { switch self { case .title: 33; case .heading: 22; case .paragraph: 17; default: 0 } }
    var isBreak: Bool { self == .pageBreak || self == .columnBreak }
    var before: Double { self == .heading ? 16 : 0 }
    var after: Double { self == .title ? 18 : self == .heading ? 7 : 10 }
}

struct FlowBlock {
    let id: Int
    let kind: BlockKind
    let runs: [StyledRun]
}

struct PositionedLine: Codable {
    let blockID: Int
    let page: Int
    let column: Int
    let x: Double
    let baseline: Double
    let size: Double
    let leading: Double
    let width: Double
    let runs: [StyledRun]
    var text: String { runs.map(\.text).joined() }
}

struct PageLayout: Codable {
    let width: Double
    let height: Double
    let left: Double
    let right: Double
    let top: Double
    let bottom: Double
    let columns: Int
    let columnGap: Double
    var lines: [PositionedLine]
    var pageCount: Int { (lines.map(\.page).max() ?? -1) + 1 }
    var contentWidth: Double { width - left - right }
    var columnWidth: Double { (contentWidth - Double(columns - 1) * columnGap) / Double(columns) }
    func columnX(_ column: Int) -> Double { left + Double(column) * (columnWidth + columnGap) }
}

enum SemanticFlow {
    static func blocks(from document: AdocDocument) throws -> [FlowBlock] {
        var result: [FlowBlock] = []
        func append(_ kind: BlockKind, _ inlines: [AdocInline]) throws {
            result.append(FlowBlock(id: result.count, kind: kind,
                runs: try runs(inlines, style: kind == .paragraph ? .regular : .bold)))
        }
        func visit(_ blocks: [AdocBlock]) throws {
            for block in blocks {
                switch block {
                case .section(let section):
                    try append(.heading, section.title.inlines)
                    try visit(section.blocks)
                case .paragraph(let paragraph): try append(.paragraph, paragraph.text.inlines)
                case .blockMacro(let macro) where macro.name == "pagebreak" || macro.name == "columnbreak":
                    guard macro.target?.isEmpty ?? true, macro.attributes.isEmpty, macro.meta.attributes.isEmpty else {
                        throw PrototypeError.unsupported("Break macros take no target or attributes.")
                    }
                    result.append(.init(id: result.count,
                        kind: macro.name == "pagebreak" ? .pageBreak : .columnBreak, runs: []))
                default: throw PrototypeError.unsupported("This spike supports headings, paragraphs, and break macros only.")
                }
            }
        }
        if let title = document.header?.title { try append(.title, title.inlines) }
        try visit(document.blocks)
        return result
    }

    private static func runs(_ nodes: [AdocInline], style: FontStyle) throws -> [StyledRun] {
        func restyled(_ children: [AdocInline], as next: FontStyle) throws -> [StyledRun] {
            guard style == .regular || style == next else {
                throw PrototypeError.unsupported("Combined inline font styles are outside this spike.")
            }
            return try runs(children, style: next)
        }
        return try nodes.flatMap { node -> [StyledRun] in
            switch node {
            case .text(let text, _): return [.init(text: text, style: style)]
            case .strong(let children, _): return try restyled(children, as: .bold)
            case .emphasis(let children, _): return try restyled(children, as: .italic)
            case .mono(let children, _): return try restyled(children, as: .code)
            default: throw PrototypeError.unsupported("Unsupported inline node in native PDF spike: \(node)")
            }
        }
    }
}

struct LineBreaker {
    let fonts: FontCatalog

    /// Keep a word together even when its styles change; split oversized words
    /// only at extended grapheme boundaries, never inside a combining sequence.
    func wrap(_ runs: [StyledRun], size: Double, width: Double) throws -> [[StyledRun]] {
        var tokens: [(runs: [StyledRun], whitespace: Bool, newline: Bool)] = []
        for run in runs {
            for character in run.text {
                let newline = character == "\n"
                let whitespace = character.isWhitespace && character != "\u{00A0}" && character != "\u{202F}"
                let value = character == "\t" ? "    " : String(character)
                if !newline, let last = tokens.indices.last, !tokens[last].newline,
                   tokens[last].whitespace == whitespace {
                    Self.append(.init(text: value, style: run.style), to: &tokens[last].runs)
                } else {
                    tokens.append(([.init(text: value, style: run.style)], whitespace, newline))
                }
            }
        }
        var lines: [[StyledRun]] = []
        var line: [StyledRun] = []
        var spaces: [StyledRun] = []
        func merged(_ a: [StyledRun], _ b: [StyledRun]) -> [StyledRun] {
            var value = a
            for run in b { Self.append(run, to: &value) }
            return value
        }
        for token in tokens {
            if token.newline {
                lines.append(line); line = []; spaces = []
            } else if token.whitespace {
                spaces = merged(spaces, token.runs)
            } else {
                let candidate = merged(merged(line, line.isEmpty ? [] : spaces), token.runs)
                if fonts.width(candidate, size: size) <= width {
                    line = candidate
                } else {
                    if !line.isEmpty { lines.append(line); line = [] }
                    if fonts.width(token.runs, size: size) <= width {
                        line = token.runs
                    } else {
                        for run in token.runs {
                            for character in run.text {
                                let fragment = StyledRun(text: String(character), style: run.style)
                                let candidate = merged(line, [fragment])
                                if fonts.width(candidate, size: size) > width {
                                    guard !line.isEmpty else { throw PrototypeError.cannotFitGrapheme(fragment.text) }
                                    lines.append(line); line = []
                                }
                                guard fonts.width([fragment], size: size) <= width else {
                                    throw PrototypeError.cannotFitGrapheme(fragment.text)
                                }
                                Self.append(fragment, to: &line)
                            }
                        }
                    }
                }
                spaces = []
            }
        }
        if !line.isEmpty { lines.append(line) }
        return lines
    }

    private static func append(_ run: StyledRun, to runs: inout [StyledRun]) {
        if let last = runs.indices.last, runs[last].style == run.style { runs[last].text += run.text }
        else { runs.append(run) }
    }
}

struct Paginator {
    let fonts: FontCatalog

    func layout(_ blocks: [FlowBlock], geometry: PageGeometry = .init()) throws -> PageLayout {
        try geometry.validate()
        var output = PageLayout(width: geometry.width, height: geometry.height,
            left: geometry.left, right: geometry.right, top: geometry.top, bottom: geometry.bottom,
            columns: geometry.columns, columnGap: geometry.columnGap, lines: [])
        let breaker = LineBreaker(fonts: fonts)
        let prepared = try blocks.map { block in
            block.kind.isBreak ? [] : try breaker.wrap(block.runs, size: block.kind.size, width: output.columnWidth)
        }
        var page = 0
        var column = 0
        var y = output.top
        let end = output.height - output.bottom
        let capacity = end - output.top
        func advanceRegion() {
            column += 1
            if column == output.columns { column = 0; page += 1 }
            y = output.top
        }
        for (blockIndex, block) in blocks.enumerated() {
            if block.kind == .pageBreak {
                if y > output.top || column > 0 { page += 1; column = 0; y = output.top }
                continue
            }
            if block.kind == .columnBreak {
                if y > output.top { advanceRegion() }
                continue
            }
            let lines = prepared[blockIndex]
            guard !lines.isEmpty else { continue }
            var minimum = Double(min(2, lines.count)) * block.kind.leading
            if block.kind != .paragraph {
                // Keep a heading chain together with the first two lines of
                // following prose. Explicit breaks take precedence over keeps.
                minimum = Double(lines.count) * block.kind.leading
                var previous = block
                for next in blocks.indices.dropFirst(blockIndex + 1) {
                    if blocks[next].kind.isBreak { break }
                    guard !prepared[next].isEmpty else { continue }
                    minimum += previous.kind.after + blocks[next].kind.before
                    if blocks[next].kind == .paragraph {
                        minimum += Double(min(2, prepared[next].count)) * blocks[next].kind.leading
                        break
                    }
                    minimum += Double(prepared[next].count) * blocks[next].kind.leading
                    previous = blocks[next]
                }
                guard minimum <= capacity else {
                    throw PrototypeError.unsupported("Heading keep group is taller than a column.")
                }
            }
            let before = y > output.top ? block.kind.before : 0
            if y > output.top, y + before + minimum > end { advanceRegion() }
            if y > output.top { y += block.kind.before }
            var index = 0
            while index < lines.count {
                var fit = max(0, Int((end - y) / block.kind.leading))
                if fit == 0 { advanceRegion(); continue }
                let remaining = lines.count - index
                if block.kind == .paragraph, remaining > fit {
                    if fit < 2 || (remaining - fit == 1 && fit == 2) { advanceRegion(); continue }
                    if remaining - fit == 1 { fit -= 1 }
                }
                let take = min(fit, remaining)
                for line in lines[index..<(index + take)] {
                    output.lines.append(PositionedLine(blockID: block.id, page: page, column: column,
                        x: output.columnX(column), baseline: y + block.kind.size,
                        size: block.kind.size, leading: block.kind.leading,
                        width: fonts.width(line, size: block.kind.size), runs: line))
                    y += block.kind.leading
                }
                index += take
                if index < lines.count { advanceRegion() }
            }
            y += block.kind.after
        }
        guard !output.lines.isEmpty else { throw PrototypeError.unsupported("Document has no renderable text.") }
        return output
    }
}
