// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL first reference note numbers")
struct CSLFirstReferenceNoteTests {
    let rule = "<choose><if variable=\"first-reference-note-number\"><group delimiter=\" \"><text value=\"see note\"/><number variable=\"first-reference-note-number\"/></group></if><else><text variable=\"title\"/></else></choose>"
    func style(note: Bool = true, sort: String = "", rule: String? = nil) throws -> CSLStyle {
        let content = rule ?? self.rule
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(note ? "note" : "in-text")\"><macro name=\"first-note\"><number variable=\"first-reference-note-number\"/></macro><citation>\(sort)<layout delimiter=\"; \">\(content)</layout></citation><bibliography><sort><key macro=\"first-note\"/><key variable=\"title\"/></sort><layout>\(content)</layout></bibliography></style>")
    }
    @Test func firstNoteIsStableAndOnlyVisibleFromALaterNote() throws {
        let s = try style(), items = try CSLCitationHistoryTests().items()
        let cites: [CSLCitation] = [
            .init(items:[.init(id:"a")],noteIndex:0),
            .init(items:[.init(id:"a"),.init(id:"a")],noteIndex:2),
            .init(items:[.init(id:"a")],noteIndex:2),
            .init(items:[.init(id:"b")],noteIndex:4),
            .init(items:[.init(id:"a")],noteIndex:5),
            .init(items:[.init(id:"a")],noteIndex:5),
            .init(items:[.init(id:"a")],noteIndex:0),
            .init(items:[.init(id:"b")],noteIndex:6)
        ]
        let result = try s.format(items:items,citations:cites)
        #expect(result.citations.map { $0.plainText() } == ["Zebra","Zebra; Zebra","Zebra","Alpha","see note 2","see note 2","Zebra","see note 4"])
        #expect(try s.format(items:items,citations:cites).citations == result.citations)
        #expect(try s.format(items:items,citations:[.init(items:[.init(id:"a")],noteIndex:9)]).citations[0].plainText() == "Zebra")
    }
    @Test func registrationsBibliographiesAndHelpersDoNotAcquireNoteNumbers() throws {
        var registration = CSLCitation(items:[.init(id:"a")],noteIndex:1); registration.recordsHistory = false
        let result = try style().format(items:CSLCitationHistoryTests().items(),citations:[registration,.init(items:[.init(id:"a")],noteIndex:3),.init(items:[.init(id:"a")],noteIndex:4)],includeUncited:true)
        #expect(result.citations.map { $0.plainText() } == ["Zebra","Zebra","see note 3"])
        #expect(result.bibliography.map { $0.body.plainText() } == ["Alpha","Zebra"])
        #expect(result.bibliography.map { $0.citation.plainText() } == ["Alpha","Zebra"])
    }
    @Test(arguments:["variable=\"first-reference-note-number\"","macro=\"first-note\""])
    func citationSortKeysUseEachItemsComputedNumber(_ key: String) throws {
        let result = try style(sort:"<sort><key \(key)/></sort>").format(items:CSLCitationHistoryTests().items(),citations:[
            .init(items:[.init(id:"b")],noteIndex:2),.init(items:[.init(id:"a")],noteIndex:10),
            .init(items:[.init(id:"a"),.init(id:"b")],noteIndex:12)
        ])
        #expect(result.citations.map { $0.plainText() } == ["Alpha","Zebra","see note 2; see note 10"])
    }
    @Test(arguments:[CSLValue.string("999"),.array([.string("999")]),.object(["injected":.string("999")])])
    func metadataCannotSupplyComputedValuesOrConditions(_ fake: CSLValue) throws {
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("Title"),"first-reference-note-number":fake])
        let rule = "<choose><if is-numeric=\"first-reference-note-number\"><text variable=\"first-reference-note-number\"/></if><else-if variable=\"first-reference-note-number\"><text value=\"injected\"/></else-if><else><text variable=\"title\"/></else></choose>"
        let cites: [CSLCitation] = [.init(items:[.init(id:"a")],noteIndex:1),.init(items:[.init(id:"a")],noteIndex:2)]
        #expect(try style(rule:rule).format(items:[item],citations:cites).citations.map { $0.plainText() } == ["Title","1"])
        #expect(try style(note:false,rule:rule).format(items:[item],citations:cites).citations.map { $0.plainText() } == ["Title","Title"])
    }
    @Test func forwardNamedDefinitionsUseTheirResolvedNoteNumber() throws {
        let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLCitationHistoryTests().items())]),contexts:[.init(style:style())])
        let document = try p.process(AdocParser().parse(text:"footnote:n[] cite:[a] footnote:n[cite:[a]] cite:[a]"))
        #expect(FootnoteResolver().resolve(document).definitions.map { $0.content.plainText() } == ["Zebra","see note 1","see note 1"])
    }
    @Test func categoriesUseTheirOwnFirstReferenceAndSharedDocumentNoteNumbers() throws {
        let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLCitationHistoryTests().items())]),contexts:[.init(category:"ad",style:style()),.init(category:"rd",style:style())])
        let document = try p.process(AdocParser().parse(text:"cite:ad[a] cite:rd[a] cite:ad[a] cite:rd[a]"))
        #expect(FootnoteResolver().resolve(document).definitions.map { $0.content.plainText() } == ["Zebra","Zebra","see note 1","see note 2"])
    }
    @Test func firstReferenceNumbersReachAllBackends() throws {
        let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLCitationHistoryTests().items())]),contexts:[.init(style:style())])
        let document = try p.process(AdocParser().parse(text:"footnote:[ordinary] cite:[a] footnote:[cite:[b]] cite:[a] cite:[b]"))
        #expect(FootnoteResolver().resolve(document).definitions.map { $0.content.plainText() } == ["ordinary","Zebra","Alpha","see note 2","see note 3"])
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("see note 2")); #expect(rendered.contains("see note 3"))
        }
        let layout = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(layout.contains("see note 2")); #expect(layout.contains("see note 3"))
    }
}
