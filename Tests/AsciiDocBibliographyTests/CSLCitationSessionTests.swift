// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Testing
import AsciiDocCore
@testable import AsciiDocBibliography

@Suite("CSL citation transactions")
struct CSLCitationSessionTests {
    func session() throws -> CSLCitationSession {
        try .init(style:CSLFirstReferenceNoteTests().style(),items:CSLCitationHistoryTests().items(),linkCitations:false)
    }
    func citation(_ id: String, _ note: Int) -> CSLCitation { .init(items:[.init(id:id)],noteIndex:note) }
    @Test func insertionRenumbersExistingFirstReferences() throws {
        var session = try session()
        _ = try session.update(id:"first",citation:citation("a",1))
        _ = try session.update(id:"repeat",citation:citation("a",2),before:[.init(id:"first",noteIndex:1)])
        let update = try session.update(id:"inserted",citation:citation("b",1),after:[.init(id:"first",noteIndex:2),.init(id:"repeat",noteIndex:3)])
        #expect(update.result.citations.map { $0.plainText() } == ["Alpha","Zebra","see note 2"])
        #expect(update.changes.map(\.id) == ["inserted","first","repeat"])
        #expect(update.changes.map(\.index) == [0,1,2])
        #expect(update.removedIDs.isEmpty)
        #expect(update.bibliographyChanged)
        #expect(session.result == update.result && session.order == update.order)
    }
    @Test func deletionAndUndoRecomputeHistoryAndBibliography() throws {
        var session = try session()
        _ = try session.update(id:"first",citation:citation("a",1))
        _ = try session.update(id:"repeat",citation:citation("a",2),before:[.init(id:"first",noteIndex:1)])
        let deleted = try session.reorder([.init(id:"repeat",noteIndex:1)])
        #expect(deleted.removedIDs == ["first"])
        #expect(deleted.result.citations[0].plainText() == "Zebra")
        let empty = try session.reorder([])
        #expect(empty.result.citations.isEmpty && empty.result.bibliography.isEmpty)
        #expect(empty.removedIDs == ["repeat"] && empty.bibliographyChanged)
        let restored = try session.reorder([.init(id:"first",noteIndex:4),.init(id:"repeat",noteIndex:5)])
        #expect(restored.result.citations.map { $0.plainText() } == ["Zebra","see note 4"])
        #expect(restored.changes.map(\.id) == ["first","repeat"])
        #expect(restored.result.bibliography.count == 1)
    }
    @Test func replacingContentInvalidatesLaterBackReferences() throws {
        var session = try session()
        _ = try session.update(id:"first",citation:citation("a",1))
        _ = try session.update(id:"repeat",citation:citation("a",2),before:[.init(id:"first",noteIndex:1)])
        let edited = try session.update(id:"first",citation:citation("b",1),after:[.init(id:"repeat",noteIndex:2)])
        #expect(edited.result.citations.map { $0.plainText() } == ["Alpha","Zebra"])
        #expect(edited.changes.map(\.id) == ["first","repeat"])
        #expect(edited.result.bibliography.map(\.id) == ["b","a"])
    }
    @Test func noteDistanceChangesWithoutCitationTextEdits() throws {
        var session = try CSLCitationSession(style:CSLNearNoteTests().style(distance:"1"),items:CSLCitationHistoryTests().items(),includeBibliography:false)
        _ = try session.update(id:"first",citation:citation("a",1))
        _ = try session.update(id:"repeat",citation:citation("a",2),before:[.init(id:"first",noteIndex:1)])
        let moved = try session.reorder([.init(id:"first",noteIndex:1),.init(id:"repeat",noteIndex:4)])
        #expect(moved.result.citations.map { $0.plainText() } == ["far","far"])
        #expect(moved.changes.map(\.id) == ["repeat"])
        #expect(!moved.bibliographyChanged)
    }
    @Test func insertingAnotherItemBreaksIbidAdjacency() throws {
        var session = try CSLCitationSession(style:CSLCitationPositionTests().style(),items:CSLCitationHistoryTests().items(),includeBibliography:false)
        _ = try session.update(id:"first",citation:citation("a",1))
        _ = try session.update(id:"repeat",citation:citation("a",2),before:[.init(id:"first",noteIndex:1)])
        #expect(session.result.citations.map { $0.plainText() } == ["first","ibid"])
        let inserted = try session.update(id:"middle",citation:citation("b",2),before:[.init(id:"first",noteIndex:1)],after:[.init(id:"repeat",noteIndex:3)])
        #expect(inserted.result.citations.map { $0.plainText() } == ["first","first","repeat"])
        #expect(inserted.changes.map(\.id) == ["middle","repeat"])
    }
    @Test func unchangedEditsReturnTheEditedCitationAndCopiesRemainIndependent() throws {
        var original = try session()
        _ = try original.update(id:"first",citation:citation("a",1))
        var copy = original
        let unchanged = try copy.update(id:"first",citation:citation("a",1))
        #expect(unchanged.changes.map(\.id) == ["first"] && !unchanged.bibliographyChanged)
        #expect(try copy.reorder(copy.order).changes.isEmpty)
        _ = try copy.update(id:"first",citation:citation("b",1))
        #expect(original.result.citations[0].plainText() == "Zebra")
        #expect(copy.result.citations[0].plainText() == "Alpha")
    }
    @Test func renderingFailureDoesNotCommitCitationOrHistory() throws {
        let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"note\"><citation><layout><choose><if position=\"first\"><text variable=\"title\"/></if><else><text term=\"undefined-test-term\"/></else></choose></layout></citation></style>")
        var session = try CSLCitationSession(style:style,items:CSLCitationHistoryTests().items(),includeBibliography:false)
        _ = try session.update(id:"first",citation:citation("a",1))
        let original = session.result
        #expect(throws:CSLError.self) { try session.update(id:"second",citation:citation("a",2),before:session.order) }
        #expect(session.result == original && session.order.map(\.id) == ["first"])
        #expect(throws:CSLError.self) { try session.reorder([.init(id:"second",noteIndex:2)]) }
        #expect(try session.reorder(session.order).result == original)
    }
    @Test func rejectedTransactionsLeaveBothRegistryAndSnapshotIntact() throws {
        var session = try session()
        _ = try session.update(id:"first",citation:citation("a",1))
        let old = session.result, order = session.order
        #expect(throws:CSLError.self) { try session.update(id:"bad",citation:citation("missing",2),before:order) }
        #expect(throws:CSLError.self) { try session.reorder([.init(id:"bad",noteIndex:2)]) }
        #expect(throws:CSLError.self) { try session.update(id:"",citation:citation("a",2)) }
        #expect(throws:CSLError.self) { try session.update(id:"first",citation:citation("b",2),before:order) }
        #expect(throws:CSLError.self) { try session.reorder([.init(id:"unknown")]) }
        #expect(throws:CSLError.self) { try session.reorder([.init(id:"first",noteIndex:-1)]) }
        #expect(session.result == old && session.order == order)
    }
}
