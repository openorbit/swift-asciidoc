// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL note distance")
struct CSLNearNoteTests {
    func style(distance: String? = nil, note: Bool = true) throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(note ? "note" : "in-text")\"><citation \(distance.map { "near-note-distance=\"\($0)\"" } ?? "")><layout delimiter=\"; \"><choose><if position=\"near-note subsequent\" match=\"all\"><text value=\"near\"/></if><else><text value=\"far\"/></else></choose></layout></citation></style>")
    }
    func results(_ notes: [Int], distance: String? = nil, note: Bool = true) throws -> [String] {
        try style(distance:distance,note:note).format(items:CSLCitationHistoryTests().items(),citations:notes.map { .init(items:[.init(id:"a")],noteIndex:$0) }).citations.map { $0.plainText() }
    }
    @Test func defaultAndCustomDistanceAreInclusiveAndRefreshOnEachNoteCitation() throws {
        #expect(try results([1,6,12,17]) == ["far","near","far","near"])
        #expect(try results([1,3,6,8],distance:"2") == ["far","near","far","near"])
        #expect(try results([1,1,2],distance:"0") == ["far","near","far"])
    }
    @Test func citationsOutsideNotesNeitherQualifyNorRefreshNoteHistory() throws {
        #expect(try results([0,2,0,8,0,9]) == ["far","far","far","far","far","near"])
        #expect(try results([0,0],note:false) == ["far","far"])
        #expect(try results([1,2],note:false) == ["far","near"])
    }
    @Test func itemsAndRegistrationsHaveIndependentHistory() throws {
        var registration = CSLCitation(items:[.init(id:"a")],noteIndex:5); registration.recordsHistory = false
        let s = try style(distance:"1")
        let cites: [CSLCitation] = [.init(items:[.init(id:"a"),.init(id:"a"),.init(id:"b")],noteIndex:1),registration,.init(items:[.init(id:"a"),.init(id:"b")],noteIndex:6)]
        let result = try s.format(items:CSLCitationHistoryTests().items(),citations:cites)
        #expect(result.citations.map { $0.plainText() } == ["far; near; far","far","far; far"])
        #expect(try s.format(items:CSLCitationHistoryTests().items(),citations:cites).citations == result.citations)
    }
    @Test func documentNotesIncludeInterveningOrdinaryAndNamedNotes() throws {
        let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLCitationHistoryTests().items())]),contexts:[.init(style:style(distance:"1"))])
        let document = try p.process(AdocParser().parse(text:"cite:[a] footnote:n[ordinary] footnote:n[] cite:[a] footnote:[cite:[a] and *cite:[a]*] cite:[a]"))
        let notes = FootnoteResolver().resolve(document).definitions
        #expect(notes.map(\.id) == [1,2,3,4,5])
        #expect(notes.map { $0.content.plainText() } == ["far","ordinary","far","near and near","near"])
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("near")); #expect(rendered.contains("far"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("near"))
    }
    @Test func categoriesShareDocumentNoteNumbersButKeepItemHistoriesSeparate() throws {
        let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLCitationHistoryTests().items())]),contexts:[.init(category:"ad",style:style(distance:"1")),.init(category:"rd",style:style(distance:"1"))])
        let document = try p.process(AdocParser().parse(text:"cite:ad[a] cite:rd[a] cite:ad[a] cite:ad[a]"))
        #expect(FootnoteResolver().resolve(document).definitions.map { $0.content.plainText() } == ["far","far","far","near"])
    }
    @Test func forwardNamedReferencesKeepTheResolvedNoteNumber() throws {
        let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLCitationHistoryTests().items())]),contexts:[.init(style:style(distance:"1"))])
        let document = try p.process(AdocParser().parse(text:"footnote:n[] footnote:n[cite:[a]] cite:[a]"))
        #expect(FootnoteResolver().resolve(document).definitions.map { $0.content.plainText() } == ["far","near"])
    }
    @Test func captionsAndCellsParticipateInDocumentNoteOrder() throws {
        let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLCitationHistoryTests().items())]),contexts:[.init(style:style(distance:"1"))])
        let source = """
        cite:[a]

        .Caption footnote:[ordinary]
        [cols="1"]
        |===
        |cite:[a]
        |===

        .Listing cite:[a]
        [source,swift]
        ----
        let literal = "cite:[a]"
        ----
        """
        let document = try p.process(AdocParser().parse(text:source))
        #expect(FootnoteResolver().resolve(document).definitions.map { $0.content.plainText() } == ["far","ordinary","far","near"])
    }
    @Test func bibliographyAndHelperTextHaveNoNotePosition() throws {
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"note\"><macro name=\"position\"><choose><if position=\"near-note\"><text value=\"near\"/></if><else><text value=\"far\"/></else></choose></macro><citation><layout><text macro=\"position\"/></layout></citation><bibliography><layout><text macro=\"position\"/></layout></bibliography></style>"
        let result = try CSLStyle(xml:xml).format(items:CSLCitationHistoryTests().items(),citations:[.init(items:[.init(id:"a")],noteIndex:1),.init(items:[.init(id:"a")],noteIndex:2)])
        #expect(result.citations.map { $0.plainText() } == ["far","near"])
        #expect(result.bibliography.map { $0.body.plainText() } == ["far"])
        #expect(result.bibliography.map { $0.citation.plainText() } == ["far"])
    }
    @Test(arguments:["-1","invalid","1.5",""])
    func invalidDistancesFail(_ distance: String) { #expect(throws:CSLError.self) { try style(distance:distance) } }
    @Test func negativeNoteIndicesFail() throws {
        let s = try style(), items = try CSLCitationHistoryTests().items()
        #expect(throws:CSLError.self) { try s.format(items:items,citations:[.init(items:[.init(id:"a")],noteIndex:-1)]) }
    }
}
