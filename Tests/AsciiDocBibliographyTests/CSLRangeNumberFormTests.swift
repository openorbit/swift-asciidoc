// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL number forms after page-range formatting")
struct CSLRangeNumberFormTests {
    func result(_ page: String, format: String = "minimal", form: String = "ordinal", variable: String = "page", label: String = "page", locale: String = "", attributes: String = "") throws -> CSLResult {
        try CSLPageRangeTests().result(page,format:format,node:"<number variable=\"\(variable)\" form=\"\(form)\" \(attributes)/>",label:label,locale:locale)
    }
    func output(_ page: String, format: String = "minimal", form: String = "ordinal", variable: String = "page", label: String = "page", locale: String = "") throws -> String {
        try result(page,format:format,form:form,variable:variable,label:label,locale:locale).citations[0].plainText()
    }

    @Test(arguments:[("expanded","321st–328th","cccxxi–cccxxviii"),("minimal","321st–8th","cccxxi–viii"),("minimal-two","321st–28th","cccxxi–xxviii"),("chicago","321st–28th","cccxxi–xxviii"),("chicago-15","321st–28th","cccxxi–xxviii"),("chicago-16","321st–28th","cccxxi–xxviii")])
    func rangesPrecedeNumberForms(_ example: (String,String,String)) throws {
        for variable in ["page","locator"] {
            #expect(try output("321-8",format:example.0,variable:variable) == example.1)
            #expect(try output("321-328",format:example.0,form:"roman",variable:variable) == example.2)
            let longOrdinal = example.0 == "minimal" ? "321st–eighth" : example.1
            #expect(try output("321-328",format:example.0,form:"long-ordinal",variable:variable) == longOrdinal)
        }
        #expect(try output("1496-1500",format:"chicago-15") == "1496th–1500th")
        #expect(try output("1496-1500",format:"chicago-16") == "1496th–500th")
    }

    @Test func listsSpacingAndAffixesAreInterpretedAfterAbbreviation() throws {
        #expect(try output(" 2 ,3&4 - 5 ",form:"long-ordinal") == "second, third & fourth–fifth")
        #expect(try output("N110-N115, S213-S235") == "N110–5th, S213–35th")
        #expect(try output("N110-N115",format:"expanded",form:"roman") == "N110–N115")
        #expect(try output("112-12, 199-03, 99-2") == "112th–12th, 199th–3rd, 99th–2nd")
        #expect(try output("01790-1795",format:"expanded") == "1790th–1795th")
        #expect(try output("4000-4002",format:"expanded",form:"roman") == "4000–4002")
        #expect(try output("999999999999999999999999999999999991-95",form:"roman") == "999999999999999999999999999999999991–v")
    }

    @Test func otherLocatorsDoNotAcquireAbbreviationAndLiteralsStayLiteral() throws {
        #expect(try output("321-328",variable:"locator",label:"chapter") == "321st–328th")
        #expect(try output("321-8",form:"roman",variable:"locator",label:"chapter") == "cccxxi–viii")
        for text in ["327\\-30","Front-cover","2 and 3","3-B"] {
            let expected = text == "327\\-30" ? "327-30" : text
            #expect(try output(text,form:"roman") == expected)
        }
    }

    @Test func localeTermsAreLiteralAndUseLocatorGender() throws {
        let locale = #"<locale><terms><term name="page-range-delimiter"> 42 &amp; &lt;i&gt; </term><term name="and" form="symbol">99</term><term name="page" gender="feminine">page</term><term name="ordinal">e</term><term name="ordinal-01" gender-form="feminine" match="whole-number">re</term><term name="long-ordinal-01" gender-form="feminine">première</term></terms></locale>"#
        #expect(try output("1-2 & 3",form:"long-ordinal",variable:"locator",locale:locale) == "première 42 & <i> second 99 third")
        #expect(try output("1-2",variable:"locator",locale:locale) == "1re 42 & <i> 2e")
        let value = try result("321-328",form:"roman",locale:locale)
        #expect(HtmlInlineRenderer().render(value.citations[0],context:.init()) == "cccxxi 42 &amp; &lt;i&gt; viii")
    }

    @Test func suffixesAndRomanWordsInheritRetainedDigitStyles() throws {
        let ordinal = try result("3<b>21</b>-<i>32</i><b>8</b>")
        #expect(HtmlInlineRenderer().render(ordinal.citations[0],context:.init()) == "3<strong>21st</strong>–<strong>8th</strong>")
        let expanded = try result("321-<b>8</b>",format:"expanded")
        #expect(HtmlInlineRenderer().render(expanded.citations[0],context:.init()) == "321st–<strong>328th</strong>")
        let roman = try result("321-<i>32</i><b>8</b>",form:"roman")
        #expect(HtmlInlineRenderer().render(roman.citations[0],context:.init()) == "cccxxi–<strong>viii</strong>")
        let protected = try result("321-<span class='nocase'>328</span>",form:"roman",attributes:#"text-case="uppercase""#)
        #expect(protected.citations[0].plainText() == "CCCXXI–viii")
    }

    @Test func sortingAndMetadataKeepOriginalValues() throws {
        let style = try CSLStyle(xml:#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text" page-range-format="minimal"><macro name="pages"><number variable="page" form="roman"/></macro><citation><sort><key macro="pages"/></sort><layout delimiter=", "><text macro="pages"/></layout></citation></style>"#)
        let items = try [CSLPageFieldTests().item(["page":.string("9-11")],id:"a"),CSLPageFieldTests().item(["page":.string("2-4")],id:"b")]
        #expect(try style.format(items:items,citations:[.init(items:[.init(id:"a"),.init(id:"b")])]).citations[0].plainText() == "ii–iv, ix–xi")
        #expect(items[0]["page"] == .string("9-11"))
    }

    @Test func formsReachBibliographiesAndAllBackends() throws {
        let rule = #"<number variable="page" form="roman"/>"#
        let style = try CSLPageRangeTests().style("minimal",node:rule)
        let item = try CSLPageFieldTests().item(["page":.string("321-328")])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"cccxxi–viii").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("cccxxi–viii"))
    }
}
