// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Explicit historical CSL input conventions")
struct CSLHistoricalInputTests {
    func style(_ rule: String, options: CSLStyle.InputOptions = [], extra: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(extra)<citation><layout>\(rule)</layout></citation><bibliography><layout>\(rule)</layout></bibliography></style>",inputOptions:options)
    }
    func result(_ rule: String, value: String = "A", variable: String = "title", options: CSLStyle.InputOptions = [], extra: String = "") throws -> CSLResult {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),variable:.string(value)])
        let original = source.fields
        let result = try style(rule,options:options,extra:extra).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(source.fields == original)
        return result
    }
    func html(_ result: CSLResult) -> String { HtmlInlineRenderer().render(result.citations[0],context:.init()) }

    @Test func styleLiteralMarkupAndQuotesAreAnIndependentExplicitOptIn() throws {
        let markup = #"<text value="&lt;b&gt;friend&lt;/b&gt;"/>"#
        #expect(html(try result(markup)) == "&lt;b&gt;friend&lt;/b&gt;")
        #expect(html(try result(markup,options:.richStyleLiterals)) == "<strong>friend</strong>")
        let quote = #"<text value="'friend'"/>"#
        #expect(try result(quote).citations[0].plainText() == "'friend'")
        #expect(try result(quote,options:.richStyleLiterals).citations[0].plainText() == "“friend”")
        #expect(try result(quote,options:.curveUnmatchedApostrophes).citations[0].plainText() == "'friend'")
        let encoded = #"<text value="&amp;lt;b&amp;gt;friend&amp;lt;/b&amp;gt;"/>"#
        #expect(html(try result(encoded,options:.richStyleLiterals)) == "&lt;b&gt;friend&lt;/b&gt;")
    }

    @Test func unmatchedApostrophesCurveWithoutChangingPairedQuotesMeasurementsOrTagAttributes() throws {
        let rule = #"<text variable="title"/>"#
        for (source,expected) in [("<span class='nocase'>l'''</span>","l’’’"),("ETFA '09","ETFA ’09"),("d ' eau","d ’ eau"),("6'2\"","6'2\"")] {
            #expect(try result(rule,value:source,options:.curveUnmatchedApostrophes).citations[0].plainText() == expected)
        }
        #expect(try result(rule,value:"ETFA '09").citations[0].plainText() == "ETFA '09")
        let asciiQuotes = #"<locale><terms><term name="open-quote">'</term><term name="close-quote">'</term></terms></locale>"#
        #expect(try result(rule,value:"'word'",options:.curveUnmatchedApostrophes,extra:asciiQuotes).citations[0].plainText() == "'word'")
        let tag = "<unknown class='x'>ETFA '09</unknown>"
        #expect(try result(rule,value:tag,options:.curveUnmatchedApostrophes).citations[0].plainText() == "<unknown class='x'>ETFA ’09</unknown>")
    }

    @Test func literalNumberMarkupDecodesOnceAndGeneratedTermsRemainLiteral() throws {
        let rule = #"<number variable="number"/>"#
        let value = "1<sup>er</sup> &amp; rest"
        #expect(html(try result(rule,value:value,variable:"number")) == "1<sup>er</sup> &amp; rest")
        #expect(html(try result(rule,value:value,variable:"number",options:.literalNumberMarkup)) == "1&lt;sup&gt;er&lt;/sup&gt; &amp; rest")
        let ordinal = #"<number variable="number" form="ordinal"/>"#
        let locale = #"<locale><terms><term name="ordinal">&lt;i&gt;e&lt;/i&gt;</term></terms></locale>"#
        for options in [CSLStyle.InputOptions(),.literalNumberMarkup] {
            #expect(html(try result(ordinal,value:"1",variable:"number",options:options,extra:locale)) == "1&lt;i&gt;e&lt;/i&gt;")
        }
    }

    @Test func nodecorCaseProtectionDoesNotChangeTheDefaultOrOtherOptions() throws {
        let rule = #"<text variable="title" text-case="uppercase" font-style="italic"/>"#
        let value = "alpha <span class='nodecor'>v.</span> beta"
        #expect(try result(rule,value:value).citations[0].plainText() == "ALPHA V. BETA")
        #expect(try result(rule,value:value,options:.literalNumberMarkup).citations[0].plainText() == "ALPHA V. BETA")
        let output = try result(rule,value:value,options:.nodecorProtectsCase)
        #expect(output.citations[0].plainText() == "ALPHA v. BETA")
        #expect(html(output).contains("font-style:normal;"))
    }

    @Test func historicalInputOptionsReachSessionsAndEveryPublicationBackend() throws {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("ETFA '09")]), original = source.fields
        let rule = #"<text value="&lt;b&gt;Note&lt;/b&gt;: "/><text variable="title"/>"#
        let options: CSLStyle.InputOptions = [.richStyleLiterals,.curveUnmatchedApostrophes,.literalNumberMarkup,.nodecorProtectsCase]
        let style = try style(rule,options:options)
        var session = try CSLCitationSession(style:style,items:[source],linkCitations:false)
        let added = try session.update(id:"first",citation:.init(items:[.init(id:"a")]))
        #expect(html(added.result) == "<strong>Note</strong>: ETFA ’09")
        #expect(added.result.bibliography[0].body.plainText() == "Note: ETFA ’09")
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("ETFA ’09") && !output.contains("ETFA '09"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("ETFA ’09"))
        #expect(source.fields == original)
    }
}
