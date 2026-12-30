// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL style-space boundaries")
struct CSLStyleSpaceTests {
    func style(_ rule: String, extra: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(extra)<citation><layout delimiter=\" \">\(rule)</layout></citation><bibliography><layout>\(rule)</layout></bibliography></style>")
    }
    func output(_ rule: String, fields: [String:CSLValue] = [:], extra: String = "") throws -> [AdocInline] {
        try style(rule,extra:extra).format(items:[item(fields)],citations:[.init(items:[.init(id:"a")])],linkCitations:false).citations[0]
    }
    func item(_ fields: [String:CSLValue] = [:]) throws -> CSLItem {
        try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("Title")].merging(fields,uniquingKeysWith:{ _,new in new }))
    }
    @Test(arguments:[
        #"<group delimiter=" "><text value="A" suffix=" "/><text value="B"/></group>"#,
        #"<group delimiter=" "><text value="A"/><text value="B" prefix=" "/></group>"#,
        #"<group delimiter=" "><text value="A" suffix=" "/><text value="B" prefix=" "/></group>"#,
        #"<text value="A" suffix=" "/><text value="B" prefix=" "/>"#,
        #"<text value="A"/><group prefix=" "><text value="B" prefix=" "/></group>"#,
        #"<group suffix=" "><text value="A" suffix=" "/></group><text value="B"/>"#
    ])
    func collidingStyleAffixesAndDelimitersLoseOneSpacePerBoundary(_ rule: String) throws {
        #expect(try output(rule).plainText() == "A B")
    }
    @Test func punctuationDelimitersAndRepeatedExplicitSpacesRetainTheirContents() throws {
        #expect(try output(#"<group delimiter=", "><text value="A"/><text value="B" prefix=" "/></group>"#).plainText() == "A, B")
        #expect(try output(#"<group delimiter="  "><text value="A" suffix="  "/><text value="B" prefix="  "/></group>"#).plainText() == "A    B")
        #expect(try output(#"<text value="A" suffix=". "/><text value="B" prefix=" "/>"#).plainText() == "A. B")
    }
    @Test func fieldAndLiteralSpacesAndOtherWhitespaceRemainUnchanged() throws {
        let fields: [String:CSLValue] = ["title":.string(" A  B  ")]
        #expect(try output(#"<text variable="title" suffix=" "/>"#,fields:fields).plainText() == " A  B   ")
        #expect(try output(#"<text value="A  "/><text value="  B"/>"#).plainText() == "A    B")
        #expect(try output(#"<text value="A&#160;" suffix="&#160;"/><text value="B" prefix=" "/>"#).plainText() == "A\u{a0}\u{a0} B")
        #expect(try output(#"<text value="A" suffix="&#10;"/><text value="B" prefix=" "/>"#).plainText() == "A\n B")
    }
    @Test func macroBoundariesRetainRichFormattingAndCaseProtection() throws {
        let macro = #"<macro name="inner"><text variable="title" prefix=" "/></macro>"#
        let rule = #"<group text-case="uppercase"><text value="see" suffix=": "/><text macro="inner" font-style="italic"/></group>"#
        let value = try output(rule,fields:["title":.string("<span class='nocase'>iPad</span> &amp; eBay")],extra:macro)
        #expect(value.plainText() == "SEE: iPad & EBAY")
        #expect(HtmlInlineRenderer().render(value,context:.init()) == "SEE: <em>iPad &amp; EBAY</em>")
    }
    @Test func citationAffixesStayLiteralWhileStyleSpaceMetadataSurvivesLinks() throws {
        let style = try self.style(#"<text variable="title" prefix=" " suffix=" "/>"#)
        let result = try style.format(items:[item()],citations:[.init(items:[.init(id:"a",prefix:" ",suffix:" "),.init(id:"a")])])
        #expect(result.citations[0].plainText() == "  Title   Title ")
        #expect(result.citations[0].compactMap { if case .xref(let target,_,_) = $0 { return target.raw }; return nil } == ["a","a"])
    }
    @Test func styledSpaceBoundariesReachEveryBackend() throws {
        let rule = #"<text value="In" suffix=": "/><group prefix=" "><text variable="title" font-style="italic" prefix=" "/></group>"#
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item()])]),contexts:[.init(style:style(rule))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(!rendered.contains("In:  "))
            #expect(rendered.contains("In: "))
        }
        let json = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(!json.contains("In:  "))
        #expect(json.contains("In: "))
    }
}
