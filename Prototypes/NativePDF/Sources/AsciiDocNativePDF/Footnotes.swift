// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

struct FootnoteReference: Equatable, Codable, Sendable {
    let noteID: String
    let occurrenceID: String
    let number: Int
}

struct FootnoteDefinition {
    let id: String
    let number: Int
    let runs: [StyledRun]
}

/// Resolve named references after lowering the whole document, including forward
/// references. Each invocation owns its sequence; generated lists never add notes.
final class FootnoteCollector {
    private var names: [String: String] = [:]
    private var order: [String] = []
    private var bodies: [String: [StyledRun]] = [:]
    private var occurrences = 0

    func reference(content: [AdocInline], name: String?) throws -> StyledRun {
        let name = name.flatMap { $0.isEmpty ? nil : $0 }
        let id: String
        if let name, let existing = names[name] { id = existing }
        else {
            id = String(order.count + 1)
            order.append(id)
            if let name { names[name] = id }
        }
        if !content.isEmpty {
            guard bodies[id] == nil else { throw NativePDFError.unsupported("Duplicate named footnote definition: \(name ?? id)") }
            let runs = try SemanticFlow.runs(content, style: .regular)
            guard !runs.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw NativePDFError.unsupported("Footnotes need nonempty text.")
            }
            bodies[id] = runs
        } else if name == nil { throw NativePDFError.unsupported("An anonymous footnote needs text.") }
        let reference = FootnoteReference(noteID: id, occurrenceID: "reference-\(occurrences)", number: Int(id)!)
        occurrences += 1
        return .init(text: id, style: .regular, link: .init(kind: .footnote, value: reference.occurrenceID), footnote: reference)
    }

    func definitions(labels: [String: String]) throws -> [FootnoteDefinition] {
        try order.map { id in
            guard let runs = bodies[id] else { throw NativePDFError.unsupported("Unresolved named footnote: \(names.first { $0.value == id }?.key ?? id)") }
            return try .init(id: id, number: Int(id)!, runs: NavigationResolver.resolve(runs, labels: labels))
        }
    }
}

struct PositionedFootnote: Codable {
    let id: String
    let number: Int
    let page: Int
    let column: Int
    let top: Double
    let height: Double
    let separatorTop: Double
    let referenceIDs: [String]
    let lineIndices: [Int]
}

struct MeasuredFootnotes {
    struct Note { let definition: FootnoteDefinition; let label: String; let gutter: Double; let lines: [[StyledRun]] }
    let notes: [String: Note]
    let style: NativePDFTextStyle
    static let separation = 10.0

    init(_ definitions: [FootnoteDefinition], fonts: FontCatalog, width: Double, style: NativePDFTextStyle) throws {
        self.style = style
        var notes: [String: Note] = [:]
        for definition in definitions {
            let label = "\(definition.number). "
            let gutter = fonts[.regular].pdf.width(of: label, size: style.size)
            guard width - gutter >= 24 else { throw NativePDFError.unsupported("Footnote labels leave no usable text width.") }
            let lines = try LineBreaker(fonts: fonts).wrap(definition.runs, size: style.size, width: width - gutter)
            notes[definition.id] = .init(definition: definition, label: label, gutter: gutter, lines: lines)
        }
        self.notes = notes
    }

    func orderedIDs(_ references: [FootnoteReference]) -> [String] {
        var seen: Set<String> = []
        return references.compactMap { seen.insert($0.noteID).inserted ? $0.noteID : nil }
    }
    func height(_ references: [FootnoteReference]) -> Double {
        let ids = orderedIDs(references)
        guard !ids.isEmpty else { return 0 }
        return Self.separation + ids.reduce(0) { $0 + Double(notes[$1]!.lines.count) * style.leading }
            + Double(ids.count - 1) * style.spaceAfter
    }

    func place(_ references: [FootnoteReference], page: Int, column: Int, layout: inout PageLayout, fonts: FontCatalog) {
        guard !references.isEmpty else { return }
        let separator = layout.height - layout.bottom - height(references) + 3
        var y = separator - 3 + Self.separation
        let x = layout.columnX(column)
        for id in orderedIDs(references) {
            let note = notes[id]!
            let refs = references.filter { $0.noteID == id }.map(\.occurrenceID)
            let first = layout.lines.count
            let top = y
            for (index, body) in note.lines.enumerated() {
                var runs = body
                if index == 0 { runs.insert(.init(text: note.label, style: .regular,
                    link: .init(kind: .footnoteBacklink, value: refs[0])), at: 0) }
                let indent = index == 0 ? 0 : note.gutter
                layout.lines.append(.init(blockID: -note.definition.number, kind: .footnote, page: page, column: column,
                    x: x + indent, baseline: y + style.size, size: style.size, leading: style.leading,
                    width: fonts.width(runs, size: style.size), indent: indent, availableWidth: layout.columnWidth - indent, rightInset: 0,
                    sourceLine: nil, sourceFragment: nil, listID: nil, listItemID: nil, listDepth: 0, marker: nil, runs: runs))
                y += style.leading
            }
            layout.footnotes.append(.init(id: id, number: note.definition.number, page: page, column: column,
                top: top, height: y - top, separatorTop: separator, referenceIDs: refs,
                lineIndices: Array(first..<layout.lines.count)))
            for ref in refs {
                layout.noteDestinations.append(.init(id: ref, label: note.label, blockID: -note.definition.number,
                    page: page, column: column, x: x, top: top))
            }
            y += style.spaceAfter
        }
    }
}

// Titles and generated lists describe the object, rather than copying note
// bodies or creating additional note references in navigation furniture.
extension Array where Element == AdocInline {
    var nativeLabelText: String {
        map { node -> String in
            switch node {
            case .footnote: return ""
            case .strong(let nodes, _), .emphasis(let nodes, _), .mono(let nodes, _),
                 .mark(let nodes, _), .superscript(let nodes, _), .subscript(let nodes, _):
                return nodes.nativeLabelText
            case .link(_, let nodes, _), .xref(_, let nodes, _): return nodes.nativeLabelText
            default: return [node].plainText()
            }
        }.joined()
    }
}
