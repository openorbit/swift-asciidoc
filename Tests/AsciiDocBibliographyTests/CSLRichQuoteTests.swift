// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL quotes across rich text")
struct CSLRichQuoteTests {
    func format(_ title: String, locale: String = "", rule: String = "<text variable=\"title\" quotes=\"true\"/>") throws -> [AdocInline] {
        let style = try CSLQuoteTests().style(rule,locale:locale)
        return try style.format(items:[CSLInputMarkupTests().item(title)],citations:[.init(items:[.init(id:"a")])]).citations[0]
    }
    func html(_ nodes: [AdocInline]) -> String { HtmlInlineRenderer().render(nodes,context:.init()) }
    @Test(arguments:[
        ("A “‘Remarkable’ <b>yet</b> Useful” Report","“A ‘“Remarkable” yet Useful’ Report.”"),
        ("A 'bold <b>middle</b> phrase'","“A ‘bold middle phrase.’”"),
        ("A <i>'mixed</i> style'","“A ‘mixed style.’”"),
        ("A 'mixed <i>style'</i>","“A ‘mixed style.’”"),
        ("Say '<b>Hello</b>', then go","“Say ‘Hello,’ then go.”"),
        ("A &quot;bold <b>middle</b>&quot; phrase","“A ‘bold middle’ phrase.”"),
        ("O'<i>Brien</i>'s 'bold <b>study</b>'","“O’Brien’s ‘bold study.’”"),
        ("A <i>5</i>\" by <b>7</b>\" panel","“A 5\" by 7\" panel.”"),
        ("A 'e<i>\u{0301}</i>lan <b>study</b>'","“A ‘e\u{0301}lan study.’”"),
        ("A 'broken <b>quote</b>","“A 'broken quote.”")])
    func pairsCrossFormattingBoundaries(_ example: (String,String)) throws {
        let actual = try format(example.0).plainText()
        #expect(actual == example.1)
    }
    @Test func delimitersKeepTheirOwnFontStateAndSplitContainersRejoin() throws {
        #expect(try html(format("A <i>'word'</i>")) == "“A <em>‘word.’</em>”")
        #expect(try html(format("A <i>'mixed</i> style'")) == "“A <em>‘mixed</em> style.’”")
        #expect(try html(format("A 'mixed <i>style'</i>")) == "“A ‘mixed <em>style.’</em>”")
        #expect(try html(format("A “‘Remarkable’ <b>yet</b> Useful” Report")) == "“A ‘“Remarkable” <strong>yet</strong> Useful’ Report.”")
    }
    @Test func localeTermsAndPunctuationApplyToTheWholeRichPair() throws {
        let terms = "<terms><term name=\"open-quote\">«</term><term name=\"close-quote\">»</term><term name=\"open-inner-quote\">‹</term><term name=\"close-inner-quote\">›</term></terms>"
        let title = "Say '<b>Hello</b>', then '<i>goodbye</i>'"
        #expect(try format(title,locale:"<locale>\(terms)</locale>").plainText() == "«Say ‹Hello,› then ‹goodbye.›»")
        #expect(try format(title,locale:"<locale><style-options punctuation-in-quote=\"false\"/>\(terms)</locale>").plainText() == "«Say ‹Hello›, then ‹goodbye›».")
    }
    @Test func nocaseAndSmallCapsSurviveLongQuoteTermsAndUnicodeExpansion() throws {
        let locale = "<locale><terms><term name=\"open-inner-quote\">[[</term><term name=\"close-inner-quote\">]]</term></terms></locale>"
        let rule = "<group text-case=\"uppercase\"><text variable=\"title\" quotes=\"true\"/></group>"
        #expect(try format("ßeta '<span class='nocase'>iPad</span> <b>résumé</b>'",locale:locale,rule:rule).plainText() == "“SSETA [[iPad RÉSUMÉ.]]”")
        #expect(try format("ßeta '<sc>iPad</sc> <b>résumé</b>'",locale:locale,rule:rule).plainText() == "“SSETA [[iPad RÉSUMÉ.]]”")
    }
    @Test func macrosContributeQuoteDepthWithoutChangingRichFontToggles() throws {
        let style = try CSLQuoteTests().style("<text macro=\"title\" quotes=\"true\"/>",extra:"<macro name=\"title\"><text variable=\"title\" quotes=\"true\" font-style=\"italic\"/></macro>")
        let result = try style.format(items:[CSLInputMarkupTests().item("A '<i>plain</i> <b>bold</b>'")],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == "“‘A “plain bold.”’”")
        let rendered = html(result.citations[0])
        #expect(rendered.contains("font-style:normal;"))
        #expect(rendered.contains("<strong>bold.</strong>"))
    }
    @Test func unquotedFieldsAndOpaqueMarkupKeepTheirLiteralPolicy() throws {
        #expect(try format("A '<i>study</i>'",rule:"<text variable=\"title\"/>").plainText() == "A 'study'.")
        #expect(try html(format("A '<i>study</i>'",rule:"<text variable=\"title\"/>")).contains("&#39;<em>study</em>&#39;"))
        #expect(try html(format("A '<unknown>study</unknown>'")).contains("&lt;unknown&gt;study&lt;/unknown&gt;"))
    }
    @Test func nestedRichQuotesReachEveryBackendAndKeepCitationLinks() throws {
        let rule = "<text variable=\"title\" quotes=\"true\"/>"
        let style = try CSLTests().style(rule,bibliography:rule)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[CSLInputMarkupTests().item("A “‘Remarkable’ <b>yet</b> Useful” Report")])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("‘“Remarkable”"))
            #expect(rendered.contains(backend == .html5 ? "<strong>yet</strong>" : "<emphasis role=\"strong\">yet</emphasis>"))
            #expect(rendered.contains(backend == .html5 ? "class=\"xref\"" : "<link linkend="))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("‘“Remarkable”"))
    }
}
