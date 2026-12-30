// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL main-text and note history")
struct CSLMixedHistoryTests {
    @Test func firstSubsequentAndIbidUseSeparateStreams() throws {
        let cites: [CSLCitation] = [
            .init(items:[.init(id:"a")]),.init(items:[.init(id:"a")],noteIndex:1),
            .init(items:[.init(id:"b")],noteIndex:2),.init(items:[.init(id:"a")]),
            .init(items:[.init(id:"a")],noteIndex:3),.init(items:[.init(id:"b")]),
            .init(items:[.init(id:"a")],noteIndex:4)
        ]
        let s = try CSLCitationPositionTests().style()
        let result = try s.format(items:CSLCitationHistoryTests().items(),citations:cites)
        #expect(result.citations.map { $0.plainText() } == ["first","first","first","ibid","repeat","first","ibid"])
        #expect(try s.format(items:CSLCitationHistoryTests().items(),citations:cites).citations == result.citations)
    }
    @Test func subsequentNameAbbreviationDoesNotCrossStreams() throws {
        let result = try CSLCitationHistoryTests().style().format(items:CSLCitationHistoryTests().items(),citations:[
            .init(items:[.init(id:"a")]),.init(items:[.init(id:"a")],noteIndex:1),
            .init(items:[.init(id:"a")]),.init(items:[.init(id:"a")],noteIndex:2)
        ])
        #expect(result.citations.map { $0.plainText() } == ["Gray, Chen, Park","Gray, Chen, Park","Gray et al.","Gray et al."])
    }
    @Test func locatorComparisonsUseThePreviousCitationInTheSameStream() throws {
        let result = try CSLCitationPositionTests().style().format(items:CSLCitationHistoryTests().items(),citations:[
            .init(items:[.init(id:"a",locator:"1")]),.init(items:[.init(id:"a",locator:"9")],noteIndex:1),
            .init(items:[.init(id:"a",locator:"1")]),.init(items:[.init(id:"a",locator:"10")],noteIndex:2)
        ])
        #expect(result.citations.map { $0.plainText() } == ["first","first","ibid","changed"])
    }
    @Test func movingCitationBetweenStreamsRecomputesBothHistories() throws {
        var session = try CSLCitationSession(style:CSLCitationPositionTests().style(),items:CSLCitationHistoryTests().items(),includeBibliography:false)
        _ = try session.update(id:"text-first",citation:.init(items:[.init(id:"a")]))
        _ = try session.update(id:"note",citation:.init(items:[.init(id:"b")],noteIndex:1),before:session.order)
        let added = try session.update(id:"text-repeat",citation:.init(items:[.init(id:"a")]),before:session.order)
        #expect(added.result.citations.map { $0.plainText() } == ["first","first","ibid"])
        let moved = try session.reorder([.init(id:"text-first"),.init(id:"note"),.init(id:"text-repeat")])
        #expect(moved.result.citations.map { $0.plainText() } == ["first","first","repeat"])
        #expect(moved.changes.map(\.id) == ["text-repeat"])
        let restored = try session.reorder(added.order)
        #expect(restored.result == added.result)
    }
    @Test func defaultIbidTermReachesAllBackendsWithItsFormatting() throws {
        let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"note\"><citation><layout suffix=\".\"><choose><if position=\"ibid\"><text term=\"ibid\" font-style=\"italic\"/></if><else><text variable=\"title\"/></else></choose></layout></citation></style>")
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLCitationHistoryTests().items())]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"cite:[a] cite:[a]"))
        #expect(FootnoteResolver().resolve(document).definitions.map { $0.content.plainText() } == ["Zebra.","Ibid."])
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains(backend == .html5 ? "<em>Ibid.</em>" : "<emphasis>Ibid.</emphasis>"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Ibid."))
    }
    @Test func existingNotesDoNotInterruptMainTextAcrossBackends() throws {
        let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLCitationHistoryTests().items())]),contexts:[.init(style:CSLCitationPositionTests().style())])
        let document = try p.process(AdocParser().parse(text:"cite:[a] footnote:[cite:[b]] cite:[a]"))
        guard case .paragraph(let paragraph) = document.blocks.first else { Issue.record("Missing paragraph"); return }
        #expect(paragraph.text.plain.contains("ibid"))
        #expect(FootnoteResolver().resolve(document).definitions.map { $0.content.plainText() } == ["first"])
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            #expect(try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document).contains("ibid"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("ibid"))
    }
}
