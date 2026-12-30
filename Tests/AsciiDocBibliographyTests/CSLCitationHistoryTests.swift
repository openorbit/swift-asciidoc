// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL subsequent citation abbreviation")
struct CSLCitationHistoryTests {
    func style(_ subsequent: String = "et-al-subsequent-min=\"3\" et-al-subsequent-use-first=\"1\"", name: String = "", sort: Bool = false, note: Bool = false) throws -> CSLStyle {
        let rule = "<names variable=\"author\"><name form=\"short\" \(name)/></names>"
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(note ? "note" : "in-text")\" et-al-min=\"4\" et-al-use-first=\"2\" \(subsequent)><citation>\(sort ? "<sort><key variable=\"title\"/></sort>" : "")<layout delimiter=\"; \">\(rule)</layout></citation><bibliography><sort><key variable=\"title\"/></sort><layout>\(rule)</layout></bibliography></style>")
    }
    func items() throws -> [CSLItem] {
        try ["a","b"].map { id in
            try CSLItem(fields:["id":.string(id),"type":.string("book"),"title":.string(id == "a" ? "Zebra" : "Alpha"),"categories":.array([.string("ad"),.string("rd")]),"author":.array(["Gray","Chen","Park"].map { .object(["family":.string($0)]) })])
        }
    }
    @Test func historyIsByItemAndBibliographyAndHelpersKeepNormalThresholds() throws {
        let s = try style(), input = try items()
        let cites: [CSLCitation] = ["a","b","a","b"].map { .init(items:[.init(id:$0)]) }
        let result = try s.format(items:input,citations:cites)
        #expect(result.citations.map { $0.plainText() } == ["Gray, Chen, Park","Gray, Chen, Park","Gray et al.","Gray et al."])
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray, Chen, Park","Gray, Chen, Park"])
        #expect(result.bibliography.map { $0.citation.plainText() } == ["Gray, Chen, Park","Gray, Chen, Park"])
        #expect(try s.format(items:input,citations:cites).citations == result.citations)
    }
    @Test func repeatedOccurrencesAndSortedClusters() throws {
        let cites: [CSLCitation] = [.init(items:[.init(id:"a"),.init(id:"b")]),.init(items:[.init(id:"a"),.init(id:"a")])]
        let result = try style(sort:true).format(items:items(),citations:cites)
        #expect(result.citations.map { $0.plainText() } == ["Gray, Chen, Park; Gray, Chen, Park","Gray et al.; Gray et al."])
        let repeated = try style().format(items:items(),citations:[.init(items:[.init(id:"a"),.init(id:"a")])])
        #expect(repeated.citations[0].plainText() == "Gray, Chen, Park; Gray et al.")
    }
    @Test func overridesCanBeIndependentAndLocal() throws {
        let cites: [CSLCitation] = [.init(items:[.init(id:"a")]),.init(items:[.init(id:"a")])]
        let result = try style("et-al-subsequent-min=\"3\"").format(items:items(),citations:cites)
        #expect(result.citations[1].plainText() == "Gray, Chen, et al.")
        let override = try style(name:"et-al-subsequent-use-first=\"2\"").format(items:items(),citations:cites)
        #expect(override.citations[1].plainText() == "Gray, Chen, et al.")
    }
    @Test func bibliographyOnlyRegistrationDoesNotBecomeAFirstCitation() throws {
        let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items())]),contexts:[.init(style:style())])
        let document = try p.process(AdocParser().parse(text:"bibitem:[a] / cite:[a] / cite:[a]\n\nbibliography::[]"))
        guard case .paragraph(let paragraph) = document.blocks.first else { Issue.record("Missing paragraph"); return }
        #expect(paragraph.text.plain == "Gray, Chen, Park / Gray, Chen, Park / Gray et al.")
    }
    @Test func categoriesOwnIndependentHistories() throws {
        let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items())]),contexts:[.init(category:"ad",style:style()),.init(category:"rd",style:style())])
        let document = try p.process(AdocParser().parse(text:"cite:ad[a] / cite:rd[a] / cite:ad[a]"))
        guard case .paragraph(let paragraph) = document.blocks.first else { Issue.record("Missing paragraph"); return }
        #expect(paragraph.text.plain == "Gray, Chen, Park / Gray, Chen, Park / Gray et al.")
    }
    @Test func subsequentFormsReachAllBackends() throws {
        let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items())]),contexts:[.init(style:style())])
        let document = try p.process(AdocParser().parse(text:"cite:[a] then cite:[a]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            #expect(try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document).contains("Gray, Chen, Park then Gray et al."))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Gray et al."))
    }
    @Test func noteStyleHistoryAlsoAppliesInsideExistingNotes() throws {
        let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items())]),contexts:[.init(style:style(note:true))])
        let document = try p.process(AdocParser().parse(text:"First cite:[a]. Then footnote:[See cite:[a]]"))
        let notes = FootnoteResolver().resolve(document).definitions
        #expect(notes.map { $0.content.plainText() } == ["Gray, Chen, Park","See Gray et al."])
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Gray et al."))
    }
    @Test(arguments:["et-al-subsequent-min=\"0\"","et-al-subsequent-use-first=\"bad\""])
    func invalidRulesFail(_ option: String) {
        #expect(throws:CSLError.self) { try style(option) }
    }
}
