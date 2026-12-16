// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL localized numeric and name conjunctions")
struct CSLConjunctionTests {
    let locale = #"<locale><terms><term name="and">et</term><term name="and" form="symbol">plus</term></terms></locale>"#

    func result(_ value: String, variable: String = "page", node: String? = nil, extra: String? = nil) throws -> CSLResult {
        let rule = node ?? "<text variable=\"\(variable)\"/>"
        let style = try CSLTests().style(rule,bibliography:rule,extra:extra ?? locale)
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),variable:.string(value)])
        let output = try style.format(items:[item],citations:[.init(items:[.init(id:"a",locator:value)])],linkCitations:false)
        #expect(item[variable] == .string(value))
        return output
    }

    @Test(arguments:["page","locator","edition"])
    func numericListsUseTheSymbolTerm(_ variable: String) throws {
        for form in ["numeric","ordinal","long-ordinal","roman"] {
            let rule = "<number variable=\"\(variable)\" form=\"\(form)\"/>"
            let expected: String
            switch form {
            case "ordinal": expected = "2nd plus 3rd"
            case "long-ordinal": expected = "second plus third"
            case "roman": expected = "ii plus iii"
            default: expected = "2 plus 3"
            }
            let actual = try result("2&3",variable:variable,node:rule).citations[0].plainText()
            #expect(actual == "[\(expected)]")
        }
        if variable != "edition" {
            #expect(try result("S2  &\n S3",variable:variable).citations[0].plainText() == "[S2 plus S3]")
            #expect(try result("ii & iv",variable:variable).citations[0].plainText() == "[ii plus iv]")
        }
    }

    @Test func writtenConjunctionsAndLiteralContentStaySupplied() throws {
        for value in ["2 and 3","2 et 3","2, et 3","Front&Back","2 & appendix","2,,3 & 4"] {
            #expect(try result(value).citations[0].plainText() == "[\(value)]")
        }
        #expect(try result("2&3",variable:"title").citations[0].plainText() == "[2&3]")
        #expect(try result("2&3",variable:"edition").citations[0].plainText() == "[2&3]")
        let rule = #"<choose><if is-numeric="page"><text value="numeric"/></if><else><text value="literal"/></else></choose>"#
        #expect(try result("2 et 3",node:rule).citations[0].plainText() == "[literal]")
        let label = #"<label variable="page" suffix=" "/><text variable="page-first"/>"#
        #expect(try result("2, et 3",node:label).citations[0].plainText() == "[pages 2]")
    }

    @Test func replacementIsLiteralAndKeepsSymbolFormattingAndProtection() throws {
        let extra = #"<locale><terms><term name="and" form="symbol">&lt;i&gt; &amp;amp;</term></terms></locale>"#
        let output = try result("2 <b>&amp;</b> 3",extra:extra)
        #expect(HtmlInlineRenderer().render(output.citations[0],context:.init()) == "[2<strong> &lt;i&gt; &amp;amp; </strong>3]")
        let rule = #"<text variable="page" text-case="uppercase"/>"#
        #expect(try result("2 <span class='nocase'>&amp;</span> 3",node:rule).citations[0].plainText() == "[2 plus 3]")
    }

    @Test func rangeAndSymbolTermsAreNotReparsedAsInput() throws {
        #expect(try result("327\\-30 & 427-30").citations[0].plainText() == "[327-30 plus 427-30]")
        let style = try CSLStyle(xml:#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text" page-range-format="minimal"><locale><terms><term name="and" form="symbol"> - </term><term name="page-range-delimiter">&amp;</term></terms></locale><citation><layout><text variable="page"/></layout></citation></style>"#)
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"page":.string("321-328 & 331-339")])
        #expect(try style.format(items:[item],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "321&8  -  331&9")
    }

    @Test func namesUseSymbolOrLongTermsAndKeepEnglishSymbolFallback() throws {
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"author":.array([.object(["family":.string("Alpha")]),.object(["family":.string("Beta")])])])
        for (option,expected) in [("symbol","plus"),("text","et")] {
            let style = try CSLTests().style("<names variable=\"author\"><name and=\"\(option)\"/></names>",extra:locale)
            #expect(try style.format(items:[item],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "[Alpha \(expected) Beta]")
        }
        #expect(try result("2&3",extra:#"<locale><terms><term name="and">et</term></terms></locale>"#).citations[0].plainText() == "[2 & 3]")
    }

    @Test func textTermsAcceptStandardFormsAndFallbackChains() throws {
        let extra = #"<locale><terms><term name="test">long</term><term name="test" form="short">short</term><term name="test" form="verb">verb</term></terms></locale>"#
        for (form,expected) in [("long","long"),("short","short"),("symbol","short"),("verb","verb"),("verb-short","verb")] {
            let rule = "<text term=\"test\" form=\"\(form)\"/>"
            #expect(try result("",node:rule,extra:extra).citations[0].plainText() == "[\(expected)]")
        }
        #expect(throws:CSLError.self) { try CSLTests().style(#"<text variable="page" form="symbol"/>"#) }
        #expect(throws:CSLError.self) { try CSLTests().style(#"<text term="and" form="invented"/>"#) }
    }

    @Test func allBackendsReceiveTheSameLiteralSymbol() throws {
        let rule = #"<text variable="page"/>"#
        let style = try CSLTests().style(rule,bibliography:rule,extra:locale)
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"page":.string("2&3")])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"2 plus 3").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("2 plus 3"))
    }
}
