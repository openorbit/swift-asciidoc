// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Testing
import AsciiDocCore
@testable import AsciiDocBibliography

@Suite("CSL citation change reporting")
struct CSLCitationChangeTests {
    func titleSession() throws -> CSLCitationSession {
        // This dependency belongs only to the bibliography, not the citation.
        let s = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"note\"><macro name=\"unused\"><number variable=\"first-reference-note-number\"/></macro><citation><layout><text variable=\"title\"/></layout></citation><bibliography><layout><text macro=\"unused\"/></layout></bibliography></style>")
        return try .init(style:s,items:CSLCitationHistoryTests().items(),includeBibliography:false,linkCitations:false)
    }
    func citation(_ id: String, _ note: Int) -> CSLCitation { .init(items:[.init(id:id)],noteIndex:note) }

    @Test func positionOnlyInsertionsAndDeletionsDoNotResendExistingContent() throws {
        var session = try titleSession()
        _ = try session.update(id:"a",citation:citation("a",1))
        _ = try session.update(id:"b",citation:citation("b",2),before:session.order)
        let inserted = try session.update(id:"inserted",citation:citation("a",1),after:[.init(id:"a",noteIndex:2),.init(id:"b",noteIndex:3)])
        #expect(inserted.order.map(\.id) == ["inserted","a","b"])
        #expect(inserted.order.map(\.noteIndex) == [1,2,3])
        #expect(inserted.result.citations.map { $0.plainText() } == ["Zebra","Zebra","Alpha"])
        #expect(inserted.changes.map(\.id) == ["inserted"])
        #expect(inserted.changes.map(\.index) == [0])
        let removed = try session.reorder([.init(id:"a",noteIndex:1),.init(id:"b",noteIndex:2)])
        #expect(removed.changes.isEmpty && removed.removedIDs == ["inserted"])
        #expect(removed.result.citations.map { $0.plainText() } == ["Zebra","Alpha"])
    }
    @Test func reorderingUsesStableIDsAndTheCompleteSnapshotStillMoves() throws {
        var session = try titleSession()
        _ = try session.update(id:"a",citation:citation("a",1))
        _ = try session.update(id:"b",citation:citation("b",2),before:session.order)
        let moved = try session.reorder([.init(id:"b",noteIndex:1),.init(id:"a",noteIndex:2)])
        #expect(moved.changes.isEmpty && moved.removedIDs.isEmpty)
        #expect(moved.order.map(\.id) == ["b","a"])
        #expect(moved.result.citations.map { $0.plainText() } == ["Alpha","Zebra"])
        #expect(!moved.bibliographyChanged)
        let edited = try session.update(id:"a",citation:citation("a",1),after:[.init(id:"b",noteIndex:2)])
        #expect(edited.changes.map(\.id) == ["a"])
        #expect(edited.changes.map(\.index) == [0])
    }
    @Test func formattingChangesAreReportedEvenWhenPlainTextIsIdentical() throws {
        let s = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout><choose><if position=\"first\"><text value=\"same\"/></if><else><text value=\"same\" font-style=\"italic\"/></else></choose></layout></citation></style>")
        var session = try CSLCitationSession(style:s,items:CSLCitationHistoryTests().items(),includeBibliography:false)
        _ = try session.update(id:"first",citation:citation("a",0))
        _ = try session.update(id:"later",citation:citation("a",0),before:session.order)
        let inserted = try session.update(id:"inserted",citation:citation("a",0),after:session.order)
        #expect(inserted.result.citations.map { $0.plainText() } == ["same","same","same"])
        #expect(inserted.changes.map(\.id) == ["inserted","first"])
        #expect(inserted.changes.map(\.index) == [0,1])
        guard case .emphasis = inserted.changes[1].inlines.first else { Issue.record("Missing changed emphasis"); return }
    }
    @Test(arguments:[
        "<choose><if position=\"first\"><text variable=\"title\"/></if><else><text macro=\"first-note\"/></else></choose>",
        "<choose><if is-numeric=\"first-reference-note-number\"><text value=\"later\"/></if><else><text variable=\"title\"/></else></choose>"
    ])
    func firstNoteDependenciesThroughMacrosAndConditionsStillNotify(_ rule: String) throws {
        var session = try CSLCitationSession(style:CSLFirstReferenceNoteTests().style(rule:rule),items:CSLCitationHistoryTests().items(),linkCitations:false)
        _ = try session.update(id:"first",citation:citation("a",1))
        _ = try session.update(id:"repeat",citation:citation("a",2),before:session.order)
        let first = session.result.citations[0]
        let inserted = try session.update(id:"inserted",citation:citation("b",1),after:[.init(id:"first",noteIndex:2),.init(id:"repeat",noteIndex:3)])
        #expect(inserted.result.citations[1] == first)
        #expect(inserted.changes.map(\.id) == ["inserted","first","repeat"])
        #expect(inserted.changes.map(\.index) == [0,1,2])
    }
    @Test func clientsCanReconstructSnapshotsUsingOrderAndContentChanges() throws {
        var session = try titleSession()
        var cache: [String:[AdocInline]] = [:]
        func consume(_ update: CSLCitationUpdate) throws {
            for id in update.removedIDs { cache.removeValue(forKey:id) }
            for change in update.changes { cache[change.id] = change.inlines }
            let rebuilt = try update.order.map { try #require(cache[$0.id]) }
            #expect(rebuilt == update.result.citations)
        }
        try consume(session.update(id:"a",citation:citation("a",1)))
        try consume(session.update(id:"b",citation:citation("b",2),before:session.order))
        try consume(session.update(id:"inserted",citation:citation("a",1),after:[.init(id:"a",noteIndex:2),.init(id:"b",noteIndex:3)]))
        try consume(session.reorder([.init(id:"b",noteIndex:1),.init(id:"a",noteIndex:2),.init(id:"inserted",noteIndex:3)]))
        try consume(session.reorder([.init(id:"a",noteIndex:1)]))
        try consume(session.reorder([]))
        let restored = try session.reorder([.init(id:"inserted",noteIndex:1),.init(id:"b",noteIndex:2)])
        #expect(restored.changes.map(\.id) == ["inserted","b"])
        try consume(restored)
    }
}
