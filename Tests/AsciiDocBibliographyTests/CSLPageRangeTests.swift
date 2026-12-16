// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL page-range formatting")
struct CSLPageRangeTests {
    func style(_ format: String?, node: String = "<text variable=\"page\"/>", locale: String = "") throws -> CSLStyle {
        let attribute = format.map { " page-range-format=\"\($0)\"" } ?? ""
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"\(attribute)>\(locale)<citation><layout>\(node)</layout></citation><bibliography><layout>\(node)</layout></bibliography></style>")
    }
    func result(_ page: String, format: String? = "minimal-two", node: String = "<text variable=\"page\"/>", label: String = "page", locale: String = "") throws -> CSLResult {
        try style(format,node:node,locale:locale).format(items:[CSLPageFieldTests().item(["page":.string(page)])],citations:[.init(items:[.init(id:"a",locator:page,label:label)])],linkCitations:false)
    }
    func output(_ page: String, format: String? = "minimal-two", node: String = "<text variable=\"page\"/>", label: String = "page", locale: String = "") throws -> String {
        try result(page,format:format,node:node,label:label,locale:locale).citations[0].plainText()
    }
    @Test(arguments:[("expanded","321–328"),("minimal","321–8"),("minimal-two","321–28"),("chicago","321–28"),("chicago-15","321–28"),("chicago-16","321–28")])
    func formatsExpandBeforeAbbreviating(_ example: (String,String)) throws {
        #expect(try output("321-8",format:example.0) == example.1)
        #expect(try output("321–328",format:example.0) == example.1)
        #expect(try output("321 - 328",format:example.0,node:"<number variable=\"page\"/>") == example.1)
    }
    @Test(arguments:[("71-2","71–72"),("100-4","100–104"),("1100-23","1100–1123"),("107-108","107–8"),("505-17","505–17"),("1002-1006","1002–6"),("1496-504","1496–1504"),("2787-816","2787–2816")])
    func chicagoFifteenRules(_ example: (String,String)) throws {
        #expect(try output(example.0,format:"chicago") == example.1)
        #expect(try output(example.0,format:"chicago-15") == example.1)
    }
    @Test func chicagoSixteenDiffersAtFourDigitCrossings() throws {
        #expect(try output("1496-1500",format:"chicago-16") == "1496–500")
        #expect(try output("2787-2816",format:"chicago-16") == "2787–816")
        #expect(try output("12991-123001",format:"chicago-16") == "12991–123001")
        #expect(try output("xxv-xxviii",format:"chicago-16") == "xxv–xxviii")
    }
    @Test func literalsAffixesListsAndEscapesStayDistinct() throws {
        #expect(try output("N110 - N5",format:"expanded") == "N110–N115")
        #expect(try output("n11564 - n1568",format:"minimal") == "n11564–8")
        #expect(try output("8n11564-8n1568",format:"chicago") == "8n11564–68")
        #expect(try output("123N110 - N5, 456K200 - 99",format:"expanded") == "123N110-N5, 456K200-99")
        #expect(try output("3-B, Front-cover",format:"expanded") == "3-B, Front-cover")
        #expect(try output("112-12, 199-03, 99-2",format:"expanded") == "112–12, 199–03, 99–2")
        #expect(try output("327\\-30, 427-30",format:"expanded") == "327-30, 427–430")
        #expect(try output("01790-1795",format:"expanded") == "01790–01795")
        #expect(try output("123456789012345678901234567890-95",format:"minimal-two") == "123456789012345678901234567890–95")
    }
    @Test func defaultsAndNonPageLocatorsDoNotAcquirePageAbbreviation() throws {
        #expect(try output("321-328",format:nil) == "321-328")
        #expect(try output("321-328",format:nil,node:"<text variable=\"locator\"/>") == "321–328")
        #expect(try output("321-328",format:"minimal",node:"<text variable=\"locator\"/>",label:"chapter") == "321–328")
        #expect(try output("321-328",format:"minimal",node:"<text variable=\"locator\"/>") == "321–8")
        #expect(try output("321-328",format:"minimal",node:"<text variable=\"page-first\"/>") == "321")
    }
    @Test func localeDelimiterIsOpaqueAndFirstPageAndPluralityUseTheSource() throws {
        let locale = "<locale><terms><term name=\"page-range-delimiter\"> &amp;to&lt; </term></terms></locale>"
        #expect(try output("321-328",format:"minimal-two",locale:locale) == "321 &to< 28")
        let rule = "<group delimiter=\" \"><label variable=\"locator\"/><text variable=\"locator\"/></group>"
        #expect(try output("327\\-30",format:"expanded",node:rule) == "page 327-30")
        #expect(try output("427-30",format:"expanded",node:rule) == "pages 427–430")
    }
    @Test func richEndpointsKeepRetainedAndInsertedDigitStylesAndCaseProtection() throws {
        let value = try result("321-<i>32</i>8",format:"minimal")
        let html = HtmlInlineRenderer().render(value.citations[0],context:.init())
        #expect(html == "321–8")
        let expanded = try result("321-<b>8</b>",format:"expanded")
        #expect(HtmlInlineRenderer().render(expanded.citations[0],context:.init()) == "321–<strong>328</strong>")
        #expect(try output("É321-É328",format:"minimal") == "É321–8")
        let protected = "<group text-case=\"uppercase\"><text variable=\"page\"/></group>"
        #expect(try output("<span class='nocase'>s321-s328</span>",format:"minimal",node:protected) == "s321–8")
    }
    @Test func pageRangePresentationDoesNotChangeSourceOrMacroSorting() throws {
        let items = try [CSLPageFieldTests().item(["page":.string("321-328")],id:"a"),CSLPageFieldTests().item(["page":.string("321-325")],id:"b")]
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\" page-range-format=\"minimal\"><macro name=\"page\"><text variable=\"page\"/></macro><citation><sort><key macro=\"page\"/></sort><layout delimiter=\", \"><text variable=\"page\"/></layout></citation></style>"
        #expect(try CSLStyle(xml:xml).format(items:items,citations:[.init(items:[.init(id:"a"),.init(id:"b")])]).citations[0].plainText() == "321–5, 321–8")
        #expect(items[0]["page"] == .string("321-328"))
    }
    @Test func unsupportedFormatsAndNonnumericPageRangeFormsFailAtStyleLoading() {
        #expect(throws:CSLError.self) { try style("invented") }
        #expect(throws:CSLError.self) { try style("minimal",node:"<number variable=\"page\" form=\"roman\"/>") }
    }
    @Test func rangesReachCitationsBibliographiesAndAllBackends() throws {
        let style = try style("chicago-16")
        let item = try CSLPageFieldTests().item(["page":.string("1496-1500")])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"1496–500").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("1496–500"))
    }
}
