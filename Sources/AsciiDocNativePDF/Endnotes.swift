// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation

/// Section endnotes collect the complete subtree of each top-level semantic
/// section. Notes before the first section form a separate preamble group.
public enum NativePDFNotePlacement: String, Codable, CaseIterable, Sendable {
    case footnotes
    case documentEndnotes = "document-endnotes"
    case sectionEndnotes = "section-endnotes"
}

struct EndnoteEntry: Codable {
    let noteID: String
    let number: Int
    let scopeID: String
    let scopeBlockID: Int?
    let headingBlockID: Int
    let referenceIDs: [String]
    let backlinkReferenceID: String
    var numberLabel: String? = nil
    var counter: String? = nil
    var label: String { NoteLabels.body(numberLabel ?? String(number), number: number) }
}

struct PositionedEndnote: Codable {
    let entry: EndnoteEntry
    let blockID: Int
    let lineIndices: [Int]
}

struct EndnoteSource: Codable {
    let blockID: Int
    let noteID: String
    let number: Int
    let runs: [StyledRun]
    var numberLabel: String? = nil
    var counter: String? = nil
}

enum EndnoteFlow {
    /// Numbering and local xrefs have already resolved in semantic source order.
    /// Allocate fresh block IDs without changing IDs used by the object registry.
    static func collect(_ blocks: [FlowBlock], placement: NativePDFNotePlacement) throws -> [FlowBlock] {
        guard placement != .footnotes else { return blocks }
        let definitions = Dictionary(uniqueKeysWithValues: blocks.flatMap(\.footnotes).map { ($0.id, $0) })
        var result: [FlowBlock] = []
        var group: [FlowBlock] = []
        var owner: Int?
        var nextID = (blocks.map(\.id).max() ?? -1) + 1
        func flush() throws {
            guard !group.isEmpty else { return }
            var references: [String: [String]] = [:]
            for block in group {
                let runs = block.runs + (block.table?.cellRuns?.flatMap { $0.flatMap { $0 } } ?? [])
                for reference in runs.compactMap(\.footnote) {
                    references[reference.noteID, default: []].append(reference.occurrenceID)
                }
            }
            // Authored trailing breaks still advance the following section;
            // endnotes belong before those breaks rather than after them.
            var breaks: [FlowBlock] = []
            while let last = group.last, last.kind.isBreak { breaks.insert(group.removeLast(), at: 0) }
            result += group
            if !references.isEmpty {
                let scope = placement == .documentEndnotes ? "document" : owner.map { "section-\($0)" } ?? "preamble"
                let heading = nextID; nextID += 1
                result.append(.init(id: heading, kind: .heading, runs: [.init(text: "Notes", style: .bold)]))
                var notes: [FootnoteDefinition] = try references.keys.map { id -> FootnoteDefinition in
                    guard let note = definitions[id] else { throw NativePDFError.unsupported("Missing endnote definition: \(id)") }
                    return note
                }
                notes.sort { first, second in
                    if first.number == second.number { return first.ordinal < second.ordinal }
                    return first.number < second.number
                }
                for note in notes {
                    let refs = references[note.id]!
                    result.append(.init(id: nextID, kind: .endnote, runs: note.runs,
                        endnote: .init(noteID: note.id, number: note.number, scopeID: scope, scopeBlockID: owner,
                            headingBlockID: heading, referenceIDs: refs, backlinkReferenceID: refs[0], numberLabel: note.numberLabel, counter: note.counter)))
                    nextID += 1
                }
            }
            result += breaks
            group = []
        }
        for var block in blocks {
            if placement == .sectionEndnotes, block.bookmarkLevel == 1, block.listPath.isEmpty {
                try flush()
                owner = block.id
            }
            block.footnotes = []
            group.append(block)
        }
        try flush()
        return result
    }
}
