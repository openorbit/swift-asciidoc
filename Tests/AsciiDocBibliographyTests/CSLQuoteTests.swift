// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL quote punctuation")
struct CSLQuoteTests {
    func style(_ rule: String, suffix: String = ".", locale: String = "", extra: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(locale)\(extra)<citation><layout suffix=\"\(suffix)\">\(rule)</layout></citation></style>")
    }
    func format(_ style: CSLStyle) throws -> [AdocInline] {
        try style.format(items:CSLTests().items(),citations:[.init(items:[.init(id:"a")])]).citations[0]
    }
    let quoted = "<text value=\"Hello\" quotes=\"true\"/>"
    @Test(arguments:[("true","“Hello.”"),("false","“Hello”.")])
    func localeOptionControlsPlacement(_ example: (String,String)) throws {
        let locale = "<locale><style-options punctuation-in-quote=\"\(example.0)\"/></locale>"
        #expect(try format(style(quoted,locale:locale)).plainText() == example.1)
    }
    @Test func literalQuotesStayLiteralAndOtherPunctuationStaysOutside() throws {
        #expect(try format(style("<text value=\"“Hello”\"/>")).plainText() == "“Hello”.")
        #expect(try format(style(quoted,suffix:"; ")).plainText() == "“Hello”; ")
        #expect(try format(style("<text value=\"Hello?\" quotes=\"true\"/>")).plainText() == "“Hello?”")
    }
    @Test func macrosDelimitersAndFollowingPrefixes() throws {
        let extra = "<macro name=\"title\">\(quoted)</macro>"
        #expect(try format(style("<text macro=\"title\"/>",extra:extra)).plainText() == "“Hello.”")
        #expect(try format(style("<group delimiter=\", \">\(quoted)<text value=\"world\"/></group>")).plainText() == "“Hello,” world.")
        #expect(try format(style(quoted+"<text value=\"world\" prefix=\", \"/>")).plainText() == "“Hello,” world.")
    }
    @Test func customQuotesAndLocalePrecedence() throws {
        let locale = "<locale xml:lang=\"en-US\"><style-options punctuation-in-quote=\"false\"/></locale><locale><style-options punctuation-in-quote=\"true\"/><terms><term name=\"open-quote\">«</term><term name=\"close-quote\">»</term></terms></locale>"
        #expect(try format(style(quoted,locale:locale)).plainText() == "«Hello».")
    }
    @Test func generatedQuotesAlternateThroughMacrosAndStyles() throws {
        let macro = "<macro name=\"inner\"><text value=\"Hello\" quotes=\"true\" font-style=\"italic\"/></macro>"
        let value = try format(style("<text macro=\"inner\" quotes=\"true\"/>",extra:macro))
        #expect(value.plainText() == "“‘Hello.’”")
        #expect(HtmlInlineRenderer().render(value,context:.init()).contains("<em>Hello.</em>"))
        let custom = "<locale><terms><term name=\"open-quote\">«</term><term name=\"close-quote\">»</term><term name=\"open-inner-quote\">‹</term><term name=\"close-inner-quote\">›</term></terms></locale>"
        #expect(try format(style("<text macro=\"inner\" quotes=\"true\"/>",locale:custom,extra:macro)).plainText() == "«‹Hello.›»")
    }
    @Test(arguments:[(":",":",":"),(";",":",";"),(":",".",":"),("?",".","?"),(";","!","!"),(".",";",".;"),("?","!","?!"),("!","?","!?"),(",",",",",")])
    func adjoiningPunctuationIsNormalized(_ example: (String,String,String)) throws {
        let rule = "<text value=\"Hello\" suffix=\"\(example.0)\"/><text value=\"world\" prefix=\"\(example.1) \"/>"
        #expect(try format(style(rule,suffix:"")).plainText() == "Hello"+example.2+" world")
    }
    @Test func replacedPunctuationReturnsInsideGeneratedQuotes() throws {
        let rule = "<text value=\"Hello\" quotes=\"true\" suffix=\":\"/><text value=\"world\" prefix=\"! \"/>"
        #expect(try format(style(rule,suffix:"")).plainText() == "“Hello!” world")
    }
    @Test func nestedQuotesReachAllBackends() throws {
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><macro name=\"title\"><text variable=\"title\" quotes=\"true\"/></macro><citation><layout suffix=\".\"><text macro=\"title\" quotes=\"true\"/></layout></citation></style>"
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLTests().items())]),contexts:[.init(style:CSLStyle(xml:xml))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            #expect(try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document).contains("honest title.’”"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("honest title.’”"))
    }
    @Test func stylesAndLinksKeepTheirSemanticStructure() throws {
        let value = try format(style("<group font-style=\"italic\">\(quoted)</group>"))
        #expect(HtmlInlineRenderer().render(value,context:.init()) == "<em>“Hello.”</em>")
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout suffix=\".\"><text variable=\"title\" quotes=\"true\"/></layout></citation><bibliography><layout><text variable=\"title\"/></layout></bibliography></style>"
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLTests().items())]),contexts:[.init(style:CSLStyle(xml:xml))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a]\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("honest title.”</a>") || rendered.contains("honest title.”</link>"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("honest title.”"))
    }
}
