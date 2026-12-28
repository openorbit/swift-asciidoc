// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL secondary dialect locale fallback")
struct CSLDialectLocaleTests {
    func style(_ rule: String, locale: String = "fr-CA", extra: String = "", external: String? = nil) throws -> CSLStyle {
        try CSLLanguageLocaleTests().style(rule,language:locale,extra:extra,external:external)
    }
    func item(day: Int = 2) throws -> CSLItem {
        var fields = try CSLBritishLocaleTests().item().fields
        fields["issued"] = .object(["date-parts":.array([.array([.number(2024),.number(1),.number(Decimal(day))])])])
        return try CSLItem(fields:fields)
    }
    func output(_ style: CSLStyle, day: Int = 2) throws -> CSLResult {
        try style.format(items:[item(day:day)],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test(arguments:[("de-AT","2. Jänner 2024"),("de-CH","2. Januar 2024"),("fr-CA","2 janvier 2024"),("fr-BE","2 janvier 2024"),("en-AU","January 2, 2024")])
    func bundledAndUnbundledRegionSelectionsUseTheirLocaleChain(_ example: (String,String)) throws {
        let style = try style(#"<date variable="issued" form="text"/>"#,locale:example.0)
        #expect(style.locale == example.0)
        let result = try output(style)
        #expect(result.citations[0].plainText() == example.1)
        #expect(result.bibliography[0].body.plainText() == example.1)
    }
    @Test func exactDialectTermsAndQuotesTakePrecedenceOverPrimaryData() throws {
        let rule = #"<text term="in"/><text term="editor" form="short" prefix=" / "/>"#
        #expect(try output(style(rule)).citations[0].plainText() == "dans / dir.")
        #expect(try output(style(rule,locale:"fr-FR")).citations[0].plainText() == "in / éd.")
        let quotes = #"<group quotes="true" suffix="."><text variable="title" quotes="true"/></group>"#
        #expect(try output(style(quotes,locale:"de-CH")).citations[0].plainText() == "«‹A title›».")
        #expect(try output(style(quotes,locale:"de-DE")).citations[0].plainText() == "„‚A title‘“.")
    }
    @Test func termsAbsentFromRealDialectFilesInheritFromPrimaryFiles() throws {
        #expect(try output(style(#"<text term="article"/>"#,locale:"de-AT")).citations[0].plainText() == "preprint")
        #expect(try output(style(#"<text term="hearing"/><text term="graphic" prefix=" / "/>"#,locale:"de-CH")).citations[0].plainText() == "Anhörung / Bild")
    }
    @Test func explicitPartialDialectXMLRetainsPrimaryFallbackAndEmptyTerms() throws {
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="fr-CA"><terms><term name="editor">custom</term><term name="page"/></terms></locale>"#
        let rule = #"<date variable="issued" form="text"><date-part name="day" form="ordinal"/></date><text term="editor" prefix=" / "/><text term="page" prefix=" / "/><text variable="title" quotes="true" prefix=" / " suffix="."/>"#
        let nodes = try output(style(rule,external:external),day:1).citations[0]
        #expect(nodes.plainText() == "1er janvier 2024 / custom / «\u{00a0}A title\u{00a0}».")
        #expect(HtmlInlineRenderer().render(nodes,context:.init()).contains("1<sup>e</sup><sup>r</sup> janvier 2024"))
        for tag in ["fr-FR","de-DE"] {
            #expect(throws:CSLError.self) { try style(rule,external:external.replacingOccurrences(of:"fr-CA",with:tag)) }
        }
        let invalid = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="fr-CA"><date form="text"><date-part name="day" font-style="sideways"/></date></locale>"#
        let override = #"<locale xml:lang="fr-CA"><date form="text"><date-part name="year"/></date></locale>"#
        #expect(throws:CSLError.self) { try style(rule,extra:override,external:invalid) }
    }
    @Test func inStyleOverridesRemainAboveAllLocaleFilesWithoutPrimaryStyleLeakage() throws {
        let rule = #"<text term="editor"/><date variable="issued" form="numeric" prefix=" / "/>"#
        let extra = #"<locale xml:lang="fr-CA"><terms><term name="editor">exact</term></terms><date form="numeric"><date-part name="year"/></date></locale><locale xml:lang="fr"><terms><term name="editor">language</term></terms></locale><locale><terms><term name="editor">generic</term></terms></locale><locale xml:lang="fr-FR"><terms><term name="editor">primary style</term></terms></locale>"#
        #expect(try output(style(rule,extra:extra)).citations[0].plainText() == "exact / 2024")
        let generic = #"<locale><terms><term name="editor">generic</term></terms></locale><locale xml:lang="fr-FR"><terms><term name="editor">primary style</term></terms></locale>"#
        #expect(try output(style(#"<text term="editor"/>"#,extra:generic)).citations[0].plainText() == "generic")
    }
    @Test func unsupportedComplexTagsAndMalformedSelectionsStillFail() {
        for locale in ["zz_ZZ","fr-Latn-CA","en-US-x-sort-ja-alalc97","de-DE&#xA;"] {
            #expect(throws:CSLError.self) { try style(#"<text variable="title"/>"#,locale:locale) }
        }
    }
    @Test func dialectTransactionsRemainIndependentAndPreserveSource() throws {
        let source = try item(), original = source.fields
        for (locale,expected) in [("de-AT","2. Jänner 2024"),("de-DE","2. Januar 2024"),("fr-CA","2 janvier 2024"),("de-AT","2. Jänner 2024")] {
            let result = try style(#"<date variable="issued" form="text"/>"#,locale:locale).format(items:[source],citations:[.init(items:[.init(id:"a")])])
            #expect(result.citations[0].plainText() == expected)
        }
        #expect(source.fields == original)
    }
    @Test(arguments:[("de-AT","2. Jänner 2024"),("de-CH","2. Januar 2024"),("fr-CA","2 janvier 2024")])
    func dialectDatesReachEveryPublicationBackend(_ example: (String,String)) throws {
        let document = try CSLBlockLayoutTests().document([item()],style:style(#"<date variable="issued" form="text"/>"#,locale:example.0))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains(example.1))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains(example.1))
    }
}
