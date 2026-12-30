// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import AsciiDocCore

/// A registered citation's position and document note number after an edit.
public struct CSLCitationReference: Sendable, Equatable {
    public var id: String
    public var noteIndex: Int
    public init(id: String, noteIndex: Int = 0) { self.id = id; self.noteIndex = noteIndex }
}

public struct CSLCitationChange: Sendable, Equatable {
    public let id: String
    public let index: Int
    /// Publication text, including missing-form diagnostics. Raw text remains
    /// available in the update result's citations array.
    public let inlines: [AdocInline]
}

public struct CSLCitationUpdate: Sendable {
    /// Complete active order and note numbers, including position-only changes.
    public let order: [CSLCitationReference]
    public let result: CSLResult
    /// The edited citation, newly visible or differently rendered citations, and
    /// citations whose referenced first-note dependency changed. Position-only
    /// moves are represented by order and do not by themselves require new content.
    public let changes: [CSLCitationChange]
    public let removedIDs: [String]
    public let bibliographyChanged: Bool
}

/// One independent bibliography context. Transactions recompute the full active
/// order through the batch formatter; failed transactions never change the session.
/// No renderer, executable, or external processor is involved.
public struct CSLCitationSession: Sendable {
    public private(set) var order: [CSLCitationReference] = []
    public private(set) var result: CSLResult
    private var registered: [String:CSLCitation] = [:]
    private var dependencies: [String:[String]] = [:]
    private let tracksFirstNoteReferences: Bool
    private let style: CSLStyle
    private let items: [CSLItem]
    private let includeUncited: Bool
    private let includeBibliography: Bool
    private let linkCitations: Bool
    private let destination: @Sendable (String) -> String

    public init(style: CSLStyle, items: [CSLItem], includeUncited: Bool = false,
                includeBibliography: Bool = true, linkCitations: Bool = true,
                destination: @escaping @Sendable (String) -> String = { $0 }) throws {
        tracksFirstNoteReferences = (style.citationClass == .note || style.inputOptions.contains(.historicalFormatting)) && style.citationUsesVariable("first-reference-note-number")
        self.style = style; self.items = items; self.includeUncited = includeUncited
        self.includeBibliography = includeBibliography; self.linkCitations = linkCitations
        self.destination = destination
        result = try style.format(items:items,citations:[],includeUncited:includeUncited,
                                  includeBibliography:includeBibliography,linkCitations:linkCitations,destination:destination)
    }

    /// Insert or replace a citation. Before/after describe the entire new active
    /// order, excluding this citation. Omitted IDs leave the document but remain
    /// registered, allowing an undo/reinsertion without supplying their content again.
    public mutating func update(id: String, citation: CSLCitation,
                                before: [CSLCitationReference] = [], after: [CSLCitationReference] = []) throws -> CSLCitationUpdate {
        guard !id.isEmpty else { throw CSLError("A CSL citation ID must not be empty.") }
        var candidate = registered
        candidate[id] = citation
        return try apply(before + [.init(id:id,noteIndex:citation.noteIndex)] + after,registered:candidate,editedID:id)
    }

    /// Reorder, renumber, restore, or remove registered citations, including all
    /// citations. Note indices belong to the document and are supplied by the caller.
    public mutating func reorder(_ references: [CSLCitationReference]) throws -> CSLCitationUpdate {
        try apply(references,registered:registered,editedID:nil)
    }

    private mutating func apply(_ references: [CSLCitationReference], registered candidate: [String:CSLCitation], editedID: String?) throws -> CSLCitationUpdate {
        guard Set(references.map(\.id)).count == references.count else { throw CSLError("Duplicate CSL citation IDs in the document order.") }
        let citations = try references.map { reference -> CSLCitation in
            guard !reference.id.isEmpty, var citation = candidate[reference.id] else {
                throw CSLError("Unknown CSL citation ID \(reference.id).")
            }
            citation.noteIndex = reference.noteIndex
            return citation
        }
        let snapshot = try style.formatForSession(items:items,citations:citations,includeUncited:includeUncited,
                                         includeBibliography:includeBibliography,linkCitations:linkCitations,destination:destination)
        let formatted = snapshot.result
        var invalidated = Set<String>()
        if style.inputOptions.contains(.historicalFormatting) {
            for id in Set(dependencies.keys).union(snapshot.dependencies.keys) where dependencies[id] != snapshot.dependencies[id] {
                invalidated.insert(id)
            }
            // Legacy note disambiguation is recomputed when an item crosses
            // between a single occurrence and subsequent citation contexts.
            if style.citationClass == .note && style.citationUsesDisambiguation() {
                func counts(_ refs: [CSLCitationReference], _ registry: [String:CSLCitation]) -> [String:Int] {
                    var result: [String:Int] = [:]
                    for ref in refs {
                        for id in Set(registry[ref.id]!.items.map(\.id)) { result[id,default:0] += 1 }
                    }
                    return result
                }
                let old = counts(order,registered), new = counts(references,candidate)
                for id in Set(old.keys).union(new.keys) where (old[id,default:0] < 2) != (new[id,default:0] < 2) { invalidated.insert(id) }
            }
        }
        var changedFirstNotes = Set<String>()
        if tracksFirstNoteReferences {
            let old = firstNotes(order,registered:registered), new = firstNotes(references,registered:candidate)
            for id in Set(old.keys).union(new.keys) where old[id] != new[id] { changedFirstNotes.insert(id) }
        }
        let oldIndices = Dictionary(uniqueKeysWithValues:order.enumerated().map { ($0.element.id,$0.offset) })
        let previousVisible = result.visibleCitations, visible = formatted.visibleCitations
        let changes = references.enumerated().compactMap { index, reference -> CSLCitationChange? in
            let old = oldIndices[reference.id]
            let dependencyChanged = !changedFirstNotes.isEmpty && reference.noteIndex > 0 && candidate[reference.id]!.recordsHistory
                && candidate[reference.id]!.items.contains { changedFirstNotes.contains($0.id) }
            guard reference.id == editedID || old == nil || dependencyChanged || candidate[reference.id]!.items.contains(where:{ invalidated.contains($0.id) }) || old.map({ previousVisible[$0] != visible[index] }) == true else { return nil }
            return .init(id:reference.id,index:index,inlines:visible[index])
        }
        let active = Set(references.map(\.id))
        let update = CSLCitationUpdate(order:references,result:formatted,changes:changes,
            removedIDs:order.map(\.id).filter { !active.contains($0) },bibliographyChanged:result.bibliography != formatted.bibliography)
        registered = candidate; order = references; result = formatted; dependencies = snapshot.dependencies
        return update
    }
    private func firstNotes(_ references: [CSLCitationReference], registered: [String:CSLCitation]) -> [String:Int] {
        var notes: [String:Int] = [:]
        for reference in references where reference.noteIndex > 0 {
            guard let citation = registered[reference.id], citation.recordsHistory else { continue }
            for item in citation.items { notes[item.id] = min(notes[item.id] ?? reference.noteIndex,reference.noteIndex) }
        }
        return notes
    }

}
