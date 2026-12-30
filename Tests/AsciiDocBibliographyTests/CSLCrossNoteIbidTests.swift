// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL ibid across notes")
struct CSLCrossNoteIbidTests {
    func output(_ citations: [CSLCitation]) throws -> [String] {
        try CSLCitationPositionTests().style(note:true).format(items:CSLCitationHistoryTests().items(),citations:citations).citations.map { $0.plainText() }
    }
    @Test func crossNoteIbidRequiresConsecutiveNoteNumbers() throws {
        #expect(try output([
            .init(items:[.init(id:"a")],noteIndex:1),
            .init(items:[.init(id:"a")],noteIndex:3),
            .init(items:[.init(id:"a")],noteIndex:4),
            .init(items:[.init(id:"a")],noteIndex:2)
        ]) == ["first","repeat","ibid","repeat"])
    }
    @Test func multipleSeparateClustersInThePreviousNotePreventIbid() throws {
        #expect(try output([
            .init(items:[.init(id:"a")],noteIndex:1),
            .init(items:[.init(id:"b")],noteIndex:1),
            .init(items:[.init(id:"b")],noteIndex:2),
            .init(items:[.init(id:"b")],noteIndex:3)
        ]) == ["first","first","repeat","ibid"])
        #expect(try output([
            .init(items:[.init(id:"a")],noteIndex:1),
            .init(items:[.init(id:"a")],noteIndex:1),
            .init(items:[.init(id:"a")],noteIndex:2)
        ]) == ["first","ibid","repeat"])
    }
    @Test func multiItemClusterPreventsCrossNoteIbidEvenForOneRepeatedItem() throws {
        #expect(try output([
            .init(items:[.init(id:"a"),.init(id:"b")],noteIndex:1),
            .init(items:[.init(id:"b")],noteIndex:2),
            .init(items:[.init(id:"b"),.init(id:"b")],noteIndex:3),
            .init(items:[.init(id:"b")],noteIndex:4)
        ]) == ["first; first","repeat","ibid; ibid","repeat"])
    }
    @Test func sameNoteClustersFollowTheLastCiteAndItsLocator() throws {
        #expect(try output([
            .init(items:[.init(id:"a"),.init(id:"b",locator:"9")],noteIndex:1),
            .init(items:[.init(id:"b",locator:"9")],noteIndex:1),
            .init(items:[.init(id:"b",locator:"10")],noteIndex:1),
            .init(items:[.init(id:"b")],noteIndex:1),
            .init(items:[.init(id:"b")],noteIndex:1)
        ]) == ["first; first","ibid","changed","repeat","ibid"])
    }
    @Test func consecutiveSingleCitesKeepLocatorAndNearNoteRules() throws {
        #expect(try output([
            .init(items:[.init(id:"a")],noteIndex:1),
            .init(items:[.init(id:"a",locator:"7")],noteIndex:2),
            .init(items:[.init(id:"a",locator:"7",label:"section")],noteIndex:3),
            .init(items:[.init(id:"a")],noteIndex:4)
        ]) == ["first","changed","changed","repeat"])
        let rule = "<choose><if position=\"ibid\"><text value=\"ibid\"/></if><else-if position=\"near-note subsequent\" match=\"all\"><text value=\"near\"/></else-if><else><text value=\"first\"/></else></choose>"
        let s = try CSLCitationPositionTests().style(note:true,rule:rule)
        let result = try s.format(items:CSLCitationHistoryTests().items(),citations:[.init(items:[.init(id:"a")],noteIndex:1),.init(items:[.init(id:"a")],noteIndex:3)])
        #expect(result.citations.map { $0.plainText() } == ["first","near"])
    }
    @Test func mainTextAndRegistrationsDoNotInflateThePreviousNote() throws {
        var registration = CSLCitation(items:[.init(id:"b")],noteIndex:1); registration.recordsHistory = false
        #expect(try output([
            .init(items:[.init(id:"a")],noteIndex:1), registration,
            .init(items:[.init(id:"b")]),.init(items:[.init(id:"a")],noteIndex:2),
            .init(items:[.init(id:"b")])
        ]) == ["first","neutral","first","ibid","ibid"])
    }
    @Test func editingAnEarlierNoteUpdatesFollowingIbidAndUndoRestoresIt() throws {
        var session = try CSLCitationSession(style:CSLCitationPositionTests().style(note:true),items:CSLCitationHistoryTests().items(),includeBibliography:false)
        _ = try session.update(id:"first",citation:.init(items:[.init(id:"a")],noteIndex:1))
        let original = try session.update(id:"later",citation:.init(items:[.init(id:"a")],noteIndex:2),before:session.order)
        #expect(original.result.citations.map { $0.plainText() } == ["first","ibid"])
        let inserted = try session.update(id:"extra",citation:.init(items:[.init(id:"a")],noteIndex:1),before:[.init(id:"first",noteIndex:1)],after:[.init(id:"later",noteIndex:2)])
        #expect(inserted.result.citations.map { $0.plainText() } == ["first","ibid","repeat"])
        #expect(inserted.changes.map(\.id) == ["extra","later"])
        #expect(try session.reorder(original.order).result == original.result)
        let gap = try session.reorder([.init(id:"first",noteIndex:1),.init(id:"later",noteIndex:3)])
        #expect(gap.result.citations.map { $0.plainText() } == ["first","repeat"])
    }
    @Test func allCategoriesContributeToThePreviousNotesCiteCount() throws {
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLCitationHistoryTests().items())]),contexts:[.init(category:"ad",style:CSLCitationPositionTests().style(note:true)),.init(category:"rd",style:CSLCitationPositionTests().style(note:true))])
        let document = try processor.process(AdocParser().parse(text:"footnote:[cite:ad[a] and cite:rd[b]] cite:ad[a] cite:ad[a] cite:rd[b]"))
        #expect(FootnoteResolver().resolve(document).definitions.map { $0.content.plainText() } == ["first and first","repeat","ibid","repeat"])
    }
    @Test func documentNotesRenderTheSameRuleAcrossBackends() throws {
        let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"note\"><citation><layout><choose><if position=\"ibid\"><text term=\"ibid\"/></if><else><text variable=\"title\"/></else></choose></layout></citation></style>")
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLCitationHistoryTests().items())]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"footnote:[cite:[a] and cite:[b]] cite:[b] cite:[b] footnote:[ordinary] cite:[b]"))
        #expect(FootnoteResolver().resolve(document).definitions.map { $0.content.plainText() } == ["Zebra and Alpha","Alpha","Ibid.","ordinary","Alpha"])
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"Ibid.").count == 2)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Ibid."))
    }
}
