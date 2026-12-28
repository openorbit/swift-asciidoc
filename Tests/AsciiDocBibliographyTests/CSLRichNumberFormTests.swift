// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL rich number forms and literal generated terms")
struct CSLRichNumberFormTests {
    func result(_ value: String, form: String = "ordinal", variable: String = "edition", extra: String = "", attributes: String = "") throws -> CSLResult {
        let rule = "<number variable=\"\(variable)\" form=\"\(form)\" \(attributes)/>"
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),variable:.string(value)])
        return try CSLEnglishLabelTests().style(rule,extra:extra).format(items:[item],citations:[.init(items:[.init(id:"a",locator:value)])],linkCitations:false)
    }
    func html(_ value: String, form: String = "ordinal", extra: String = "", attributes: String = "") throws -> String {
        HtmlInlineRenderer().render(try result(value,form:form,extra:extra,attributes:attributes).citations[0],context:.init())
    }

    @Test func ordinalSuffixesAndWordFormsInheritTheSourceDigitFonts() throws {
        #expect(try html("3<b>21</b>") == "3<strong>21st</strong>")
        #expect(try html("<b>1</b><i>2</i>",form:"roman") == "<strong>xii</strong>")
        #expect(try html("<i>2</i>",form:"long-ordinal") == "<em>second</em>")
        #expect(try html("<span class='nocase'>2</span>",attributes:#"text-case="uppercase""#) == "2nd")
        #expect(try html("<b>2</b>",attributes:#"text-case="uppercase""#) == "<strong>2ND</strong>")
    }

    @Test func plainAndRichNumericListsShareTheirNumberFormsAndSpacing() throws {
        for (form,expected) in [("ordinal","2nd, 3rd & 4th–5th"),("long-ordinal","second, third & fourth–fifth"),("roman","ii, iii & iv–v")] {
            let rich = try result(" <b>2</b> , <i>3</i>&4 - <sc>5</sc> ",form:form)
            #expect(rich.citations[0].plainText() == expected)
            #expect(rich.bibliography[0].body.plainText() == expected)
            #expect(try result(" 2 , 3&4 - 5 ",form:form).citations[0].plainText() == expected)
        }
        #expect(try html("D2, <b>2b</b> & L2d-<i>3</i>") == "D2, <strong>2b</strong> &amp; L2d–<em>3rd</em>")
        #expect(try html("2 <b>-</b> 4") == "2nd<strong>–</strong>4th")
        #expect(try html("2 <b>,</b> 4") == "2nd<strong>, </strong>4th")
        #expect(try html("2 <b>&amp;</b> 4") == "2nd<strong> &amp; </strong>4th")
    }

    @Test func generatedOrdinalTermsAreLiteralForPlainAndRichNumbers() throws {
        let locale = #"<locale><terms><term name="ordinal">&lt;i&gt;e&lt;/i&gt;</term><term name="long-ordinal-01">&lt;b&gt;first&lt;/b&gt; &amp; only</term></terms></locale>"#
        for value in ["1","<b>1</b>"] {
            let ordinal = try result(value,extra:locale)
            #expect(ordinal.citations[0].plainText() == "1<i>e</i>")
            let rendered = HtmlInlineRenderer().render(ordinal.citations[0],context:.init())
            #expect(rendered.contains("&lt;i&gt;e&lt;/i&gt;") && !rendered.contains("<em>"))
            let word = try result(value,form:"long-ordinal",extra:locale)
            #expect(word.citations[0].plainText() == "<b>first</b> & only")
            #expect(HtmlInlineRenderer().render(word.citations[0],context:.init()).contains("&lt;b&gt;first&lt;/b&gt; &amp; only"))
        }
    }

    @Test(arguments:["edition","volume","issue","chapter-number","page","locator"])
    func numberFormsKeepTheVariableSpecificRangePolicy(_ variable: String) throws {
        let expected = variable == "page" ? "2nd-4th" : "2nd–4th"
        for value in [" 2 - 4 "," <b>2</b> - <i>4</i> "] {
            #expect(try result(value,variable:variable).citations[0].plainText() == expected)
        }
        let locale = #"<locale><terms><term name="page-range-delimiter"> via 42 &amp; &lt;i&gt; </term></terms></locale>"#
        #expect(try result("<b>2</b>-<i>4</i>",variable:"locator",extra:locale).citations[0].plainText() == "2nd via 42 & <i> 4th")
    }

    @Test func nonnumericContentAndEncodedTagsAreNotReparsed() throws {
        #expect(try html("2<i>nd edition</i>") == "2<em>nd edition</em>")
        #expect(try html("&lt;b&gt;2&lt;/b&gt;") == "&lt;b&gt;2&lt;/b&gt;")
        #expect(try html("<b>4000</b>",form:"roman") == "<strong>4000</strong>")
        #expect(try html("<b>0</b>",form:"roman") == "<strong>0</strong>")
    }

    @Test func sourceRecordsAndNumericMacroSortingRemainUnchanged() throws {
        let style = try CSLStyle(xml:#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><macro name="number"><number variable="edition" form="long-ordinal"/></macro><citation><sort><key macro="number"/></sort><layout delimiter=", "><text macro="number"/></layout></citation></style>"#)
        let items = try [CSLItem(fields:["id":.string("a"),"type":.string("book"),"edition":.string("<i>9</i>")]),CSLItem(fields:["id":.string("b"),"type":.string("book"),"edition":.string("<b>2</b>")])]
        let original = items
        let output = try style.format(items:items,citations:[.init(items:[.init(id:"a"),.init(id:"b")])],linkCitations:false)
        #expect(HtmlInlineRenderer().render(output.citations[0],context:.init()) == "<strong>second</strong>, <em>ninth</em>")
        #expect(items == original)
    }

    @Test func richGeneratedNumbersReachEveryPublicationBackend() throws {
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"edition":.string("<i>42</i>")])
        let style = try CSLEnglishLabelTests().style(#"<number variable="edition" form="roman" text-case="uppercase"/>"#)
        let document = try CSLBlockLayoutTests().document([item],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("XLII"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("XLII"))
        #expect(item["edition"] == .string("<i>42</i>"))
    }
}
