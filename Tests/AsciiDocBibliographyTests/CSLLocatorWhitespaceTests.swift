// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL locator edge whitespace")
struct CSLLocatorWhitespaceTests {
    func item(_ id: String = "a", fields: [String:CSLValue] = [:]) throws -> CSLItem {
        try CSLItem(fields:["id":.string(id),"type":.string("book"),"title":.string("Title")].merging(fields,uniquingKeysWith:{ _,new in new }))
    }
    func style(_ rule: String = #"<group delimiter=":"><text variable="title"/><text variable="locator"/></group>"#) throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout>\(rule)</layout></citation></style>")
    }
    @Test(arguments:[(" 666","666"),("\t666 \n","666"),(" A ","A"),("\u{a0}iv\u{a0}","iv"),(" A B  C ","A B  C")])
    func displayedLocatorsTrimOnlyTheirStringEdges(_ example: (String,String)) throws {
        let citation = CSLCitation(items:[.init(id:"a",locator:example.0)])
        let original = citation
        let result = try style().format(items:[item()],citations:[citation])
        #expect(result.citations[0].plainText() == "Title:"+example.1)
        #expect(citation == original)
    }
    @Test func blankLocatorsHaveNoValueTypeOrPrintedLabel() throws {
        let rule = #"<choose><if variable="locator"><text value="BAD"/></if><else><text value="none"/></else></choose><text value="|"/><choose><if locator="page"><text value="BAD"/></if><else><text value="none"/></else></choose><label variable="locator" prefix="BAD"/><text variable="locator" prefix="BAD"/>"#
        for raw in [nil,Optional(""),Optional(" \t\n")] {
            let result = try style(rule).format(items:[item()],citations:[.init(items:[.init(id:"a",locator:raw)])])
            #expect(result.citations[0].plainText() == "none|none")
        }
    }
    @Test(arguments:[false,true])
    func historyComparesNormalizedLocatorsAndTreatsBlankAsAbsent(_ note: Bool) throws {
        let style = try CSLCitationPositionTests().style(note:note)
        let values: [String?] = [" 12 ","12","\t12\n"," 13 "," \t","",nil]
        let citations = values.enumerated().map { index,locator in CSLCitation(items:[.init(id:"a",locator:locator)],noteIndex:note ? index+1 : 0) }
        let original = citations
        let result = try style.format(items:[item()],citations:citations)
        #expect(result.citations.map { $0.plainText() } == ["first","ibid","ibid","changed","repeat","ibid","ibid"])
        #expect(citations == original)
    }
    @Test func blankLocatorsDoNotPreventNumericCollapse() throws {
        let style = try CSLStyle(xml:#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation collapse="citation-number"><layout prefix="[" suffix="]" delimiter=", "><text variable="citation-number"/></layout></citation></style>"#)
        let records = try (1...3).map { try item(String($0)) }
        for locator in [" \t"," 2 "] {
            let citation = CSLCitation(items:[.init(id:"1"),.init(id:"2",locator:locator),.init(id:"3")])
            let result = try style.format(items:records,citations:[citation])
            #expect(result.citations[0].plainText() == (locator == " \t" ? "[1–3]" : "[1, 2, 3]"))
        }
    }
    @Test func sessionsRecomputeHistoryFromTheNormalizedView() throws {
        var session = try CSLCitationSession(style:CSLCitationPositionTests().style(),items:[item()])
        _ = try session.update(id:"one",citation:.init(items:[.init(id:"a",locator:"12")]))
        let addition = try session.update(id:"two",citation:.init(items:[.init(id:"a",locator:" 12 ")]),before:[.init(id:"one")])
        #expect(addition.result.citations.map { $0.plainText() } == ["first","ibid"])
        let changed = try session.update(id:"one",citation:.init(items:[.init(id:"a",locator:" 13 ")]),after:[.init(id:"two")])
        #expect(changed.result.citations.map { $0.plainText() } == ["first","changed"])
        #expect(changed.changes.map(\.id) == ["one","two"])
    }
    @Test func otherFieldsAndCitationAffixesKeepTheirWhitespaceAcrossBackends() throws {
        let rule = #"<text variable="page"/><text value="|"/><text variable="locator"/>"#
        let citation = CSLCitation(items:[.init(id:"a",locator:" 666 ",prefix:" ",suffix:" ")])
        let source = try item(fields:["page":.string(" 12 ")])
        let result = try style(rule).format(items:[source],citations:[citation])
        #expect(result.citations[0].plainText() == "  12 |666 ")
        #expect(source["page"] == .string(" 12 "))
        var document = AdocParser().parse(text:"placeholder")
        guard case .paragraph(var paragraph) = document.blocks[0] else { Issue.record("Missing paragraph"); return }
        paragraph.text = .init(inlines:result.citations[0]); document.blocks = [.paragraph(paragraph)]
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("12 |666"))
        }
        let json = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(json.contains("12 |666"))
    }
}
