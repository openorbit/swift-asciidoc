// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import AsciiDocCore

struct FootnoteReference: Equatable, Codable, Sendable {
    var noteID: String
    let occurrenceID: String
    var number: Int
    var numberLabel: String? = nil
    var counter: String? = nil
    var displayLabel: String { numberLabel ?? String(number) }
}

struct FootnoteDefinition {
    let id: String
    let number: Int
    let runs: [StyledRun]
    var numberLabel: String? = nil
    var counter: String? = nil
    var ordinal: Int = 0
    var displayLabel: String { numberLabel ?? String(number) }
    var bodyLabel: String { NoteLabels.body(displayLabel, number: number) }
    var layoutBlockID: Int { -ordinal }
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
            bodies[id] = runs
        } else if name == nil { throw NativePDFError.unsupported("An anonymous footnote needs text.") }
        let reference = FootnoteReference(noteID: id, occurrenceID: "reference-\(occurrences)", number: Int(id)!)
        occurrences += 1
        return .init(text: id, style: .regular, link: .init(kind: .footnote, value: reference.occurrenceID), footnote: reference)
    }

    func definitions(labels: [String: String]) throws -> [FootnoteDefinition] {
        try order.map { id in
            guard let runs = bodies[id] else { throw NativePDFError.unsupported("Unresolved named footnote: \(names.first { $0.value == id }?.key ?? id)") }
            let resolved = try NavigationResolver.resolve(runs, labels: labels)
            guard !resolved.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw NativePDFError.unsupported("Footnotes need nonempty text.")
            }
            return .init(id: id, number: Int(id)!, runs: resolved, ordinal: Int(id)!)
        }
    }
}

struct PositionedFootnote: Codable {
    let id: String
    let number: Int
    let sequenceID: String
    let numberLabel: String?
    let counter: String?
    var page: Int
    let column: Int
    let top: Double
    let height: Double
    let separatorTop: Double
    let referenceIDs: [String]
    let backlinkReferenceID: String
    let sourceStart: Int
    let sourceEnd: Int
    let continuesFromPrevious: Bool
    let continuesOnNext: Bool
    let continuationLineIndex: Int?
    let lineIndices: [Int]
    var spansColumns: Bool = false
}

struct FootnoteSource: Codable {
    let id: String
    let number: Int
    let lines: [[StyledRun]]
    let numberLabel: String?
    let counter: String?
}

struct MeasuredFootnotes {
    struct Note { let definition: FootnoteDefinition; let label: String; let continuationLabel: String; let gutter: Double; let lines: [[StyledRun]]; let heightPrefix: [Double] }
    struct Request {
        let id: String
        var start: Int
        let sequenceID: String
        let backlinkReferenceID: String
    }
    struct Fragment {
        let request: Request
        var count: Int
        let referenceIDs: [String]
    }
    struct Plan {
        var fragments: [Fragment]
        let deferred: [Request]
    }
    let notes: [String: Note]
    let style: NativePDFTextStyle
    static let separation = 10.0

    init(_ definitions: [FootnoteDefinition], fonts: FontCatalog, width: Double, style: NativePDFTextStyle) throws {
        self.style = style
        var notes: [String: Note] = [:]
        for definition in definitions {
            let label = definition.bodyLabel
            let gutter = fonts[.regular].pdf.width(of: label, size: style.size)
            guard width - gutter >= 24 else { throw NativePDFError.unsupported("Footnote labels leave no usable text width.") }
            let lines = try LineBreaker(fonts: fonts).wrap(definition.runs, size: style.size, width: width - gutter)
            let continuation = [label + "(continued)", label + "cont.", label + "+"].first {
                fonts[.regular].pdf.width(of: $0, size: style.size) <= width
            }
            guard let continuation else { throw NativePDFError.unsupported("A continuation label cannot fit the note region.") }
            let metrics = lines.map { TextRowMetrics($0, size: style.size, leading: style.leading, fonts: fonts) }
            let prefix = metrics.reduce(into: [0.0]) { $0.append($0.last! + $1.height) }
            notes[definition.id] = .init(definition: definition, label: label, continuationLabel: continuation, gutter: gutter, lines: lines,
                heightPrefix: prefix)
        }
        self.notes = notes
    }

    var sources: [FootnoteSource] {
        notes.values.sorted { $0.definition.ordinal < $1.definition.ordinal }.map {
            .init(id: $0.definition.id, number: $0.definition.number, lines: $0.lines, numberLabel: $0.definition.numberLabel, counter: $0.definition.counter)
        }
    }
    func height(_ plan: Plan) -> Double {
        guard !plan.fragments.isEmpty else { return 0 }
        return Self.separation + plan.fragments.reduce(0) {
            $0 + textHeight($1.request.id, start: $1.request.start, count: $1.count) + ($1.request.start > 0 ? style.leading : 0)
        } + Double(plan.fragments.count - 1) * style.spaceAfter
    }

    func textHeight(_ id: String, start: Int, count: Int) -> Double {
        let values = notes[id]!.heightPrefix
        return values[start+count]-values[start]
    }

    /// Candidate plans are values. Rejected body lines cannot mutate the queue,
    /// allocate a destination, or leave a reservation behind.
    func plan(pending: [Request], references: [FootnoteReference], maximumHeight: Double, atomicHeight: Double) -> Plan? {
        var groups: [String: [String]] = [:]
        var ids: [String] = []
        for ref in references {
            if groups[ref.noteID] == nil { ids.append(ref.noteID) }
            if !(groups[ref.noteID] ?? []).contains(ref.occurrenceID) { groups[ref.noteID, default: []].append(ref.occurrenceID) }
        }
        let pendingIDs = Set(pending.map(\.id))
        let fresh = ids.filter { !pendingIDs.contains($0) }.map {
            Request(id: $0, start: 0, sequenceID: groups[$0]![0], backlinkReferenceID: groups[$0]![0])
        }
        func fragment(_ request: Request) -> Fragment {
            let remaining = notes[request.id]!.lines.count - request.start
            let completeHeight = Self.separation + textHeight(request.id, start: request.start, count: remaining)
            let count = remaining <= 3 || (request.start == 0 && completeHeight <= atomicHeight + 0.00001) ? remaining : 2
            return .init(request: request, count: count, referenceIDs: groups[request.id] ?? [])
        }
        let required = pending.enumerated().filter { groups[$0.element.id] != nil }.map { $0.offset + 1 }.max() ?? 0
        var count = required
        var result = Plan(fragments: (Array(pending.prefix(count)) + fresh).map(fragment), deferred: [])
        guard height(result) <= maximumHeight + 0.00001 else { return nil }
        while count < pending.count {
            let candidate = Plan(fragments: (Array(pending.prefix(count + 1)) + fresh).map(fragment), deferred: [])
            guard height(candidate) <= maximumHeight + 0.00001 else { break }
            result = candidate; count += 1
        }
        // A new note cannot jump an older continuation that cannot start here.
        guard pending.isEmpty || count > 0 || fresh.isEmpty else { return nil }
        result = .init(fragments: result.fragments, deferred: Array(pending.dropFirst(count)))
        for index in result.fragments.indices {
            let request = result.fragments[index].request
            let remaining = notes[request.id]!.lines.count - request.start
            var take = result.fragments[index].count
            while take < remaining {
                var candidate = result
                candidate.fragments[index].count = take + 1
                guard height(candidate) <= maximumHeight + 0.00001 else { break }
                take += 1
            }
            if remaining - take == 1 { take -= 1 }
            result.fragments[index].count = take
        }
        return result
    }

    func place(_ plan: Plan, page: Int, column: Int, layout: inout PageLayout, fonts: FontCatalog, spansColumns: Bool = false) -> [Request] {
        let separator = layout.height - layout.bottom - height(plan) + 3
        var y = separator - 3 + Self.separation
        let x = spansColumns ? layout.left : layout.columnX(column)
        let width = spansColumns ? layout.contentWidth : layout.columnWidth
        var pending: [Request] = []
        for fragment in plan.fragments {
            let request = fragment.request
            let note = notes[request.id]!
            let top = y
            let end = request.start + fragment.count
            let continued = request.start > 0
            let continues = end < note.lines.count
            let backlink = LinkTarget(kind: .footnoteBacklink, value: request.backlinkReferenceID)
            func line(_ runs: [StyledRun], indent: Double) {
                let metrics = TextRowMetrics(runs, size: style.size, leading: style.leading, fonts: fonts)
                layout.lines.append(.init(blockID: note.definition.layoutBlockID, kind: .footnote, page: page, column: column,
                    x: x + indent, baseline: y + metrics.baseline, size: style.size, leading: metrics.height,
                    width: fonts.width(runs, size: style.size), indent: indent, availableWidth: width - indent, rightInset: 0,
                    sourceLine: nil, sourceFragment: nil, listID: nil, listItemID: nil, listDepth: 0, marker: nil, runs: runs, spansColumns: spansColumns,
                    baselineOffset: metrics.baseline == style.size ? nil : metrics.baseline))
                y += metrics.height
            }
            var headingIndex: Int?
            if continued {
                headingIndex = layout.lines.count
                line([.init(text: note.continuationLabel, style: .regular, link: backlink)], indent: 0)
            }
            let first = layout.lines.count
            for index in request.start..<end {
                var runs = note.lines[index]
                if index == 0 { runs.insert(.init(text: note.label, style: .regular, link: backlink), at: 0) }
                line(runs, indent: index == 0 ? 0 : note.gutter)
            }
            layout.footnotes.append(.init(id: request.id, number: note.definition.number, sequenceID: request.sequenceID, numberLabel: note.definition.numberLabel, counter: note.definition.counter,
                page: page, column: column, top: top, height: y - top, separatorTop: separator,
                referenceIDs: fragment.referenceIDs, backlinkReferenceID: request.backlinkReferenceID,
                sourceStart: request.start, sourceEnd: end, continuesFromPrevious: continued, continuesOnNext: continues,
                continuationLineIndex: headingIndex, lineIndices: Array(first..<layout.lines.count), spansColumns: spansColumns))
            for ref in fragment.referenceIDs {
                layout.noteDestinations.append(.init(id: ref, label: note.label, blockID: note.definition.layoutBlockID,
                    page: page, column: column, x: x, top: top))
            }
            if continues { var next = request; next.start = end; pending.append(next) }
            y += style.spaceAfter
        }
        return pending + plan.deferred
    }
}

// Titles and generated lists describe the object, rather than copying note
// bodies or creating additional note references in navigation furniture.
extension Array where Element == AdocInline {
    var nativeLabelText: String {
        map { node -> String in
            switch node {
            case .footnote: return ""
            case .styled(let nodes, _, _), .strong(let nodes, _), .emphasis(let nodes, _), .mono(let nodes, _),
                 .mark(let nodes, _), .superscript(let nodes, _), .subscript(let nodes, _):
                return nodes.nativeLabelText
            case .link(_, let nodes, _), .xref(_, let nodes, _): return nodes.nativeLabelText
            default: return [node].plainText()
            }
        }.joined()
    }
}
