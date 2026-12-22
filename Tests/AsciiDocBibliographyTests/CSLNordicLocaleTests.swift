// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Bundled Swedish Norwegian Finnish and Icelandic CSL locales")
struct CSLNordicLocaleTests {
    static let dates = [
        ("sv","sv-SE","02 januari 2024","2024-01-02"),
        ("nb","nb-NO","2. januar 2024","2024-01-02"),
        ("nn","nn-NO","2. januar 2024","2024-01-02"),
        ("fi","fi-FI","2. tammikuuta 2024","2.1.2024"),
        ("is","is-IS","2. janúar 2024","2. janúar.2024")
    ]
    func style(_ rule: String, locale: String, extra: String = "", external: String? = nil) throws -> CSLStyle {
        try CSLLanguageLocaleTests().style(rule,language:locale,extra:extra,external:external)
    }
    func output(_ style: CSLStyle) throws -> CSLResult { try CSLDialectLocaleTests().output(style) }
    @Test(arguments:dates)
    func languageAndDialectDatesFollowThePinnedTemplates(_ example: (String,String,String,String)) throws {
        for tag in [example.0,example.1] {
            let style = try style(#"<date variable="issued" form="text"/><date variable="issued" form="numeric" prefix=" / "/>"#,locale:tag)
            #expect(style.locale == tag)
            let result = try output(style)
            #expect(result.citations[0].plainText() == example.2+" / "+example.3)
            #expect(result.bibliography[0].body.plainText() == example.2+" / "+example.3)
        }
    }
    @Test(arguments:[("sv","och","sidor"),("nb","og","side"),("nn","og","side"),("fi","ja","sivut"),("is","og","blaðsíður")])
    func termsAndLanguageDefaultsRemainLocalToTheSelectedStyle(_ example: (String,String,String)) throws {
        let source = try CSLInputMarkupTests().item("a lower title"), original = source.fields
        let rule = #"<text term="and"/><text term="page" plural="true" prefix=" / "/><text variable="title" text-case="title" prefix=" / "/>"#
        let result = try style(rule,locale:example.0).format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == example.1+" / "+example.2+" / a lower title")
        _ = try style(rule,locale:"en-US").format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(source.fields == original)
    }
    @Test(arguments:[("sv","”’A title’”."),("nb","«‘A title’»."),("nn","«‘A title’»."),("fi","”’A title’”."),("is","„‘A title’“.")])
    func nestedQuotesUseLocalMarksAndOutsidePunctuation(_ example: (String,String)) throws {
        let rule = #"<group quotes="true" suffix="."><text variable="title" quotes="true"/></group>"#
        #expect(try output(style(rule,locale:example.0)).citations[0].plainText() == example.1)
    }
    @Test(arguments:[(1,"1:a"),(2,"2:a"),(3,"3:e"),(11,"11:e"),(12,"12:e"),(21,"21:a"),(22,"22:a"),(111,"111:e")])
    func SwedishOrdinalsRespectTheTeenExceptions(_ example: (Int,String)) throws {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"edition":.number(Decimal(example.0))])
        let result = try style(#"<number variable="edition" form="ordinal"/>"#,locale:"sv").format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == example.1)
    }
    @Test func NorwegianWrittenStandardsKeepDistinctTermsAndSeasons() throws {
        let terms = #"<text term="and others"/><text term="translator" form="verb" prefix=" / "/><text term="season-02" prefix=" / "/>"#
        #expect(try output(style(terms,locale:"nb")).citations[0].plainText() == "med flere / oversatt av / sommer")
        #expect(try output(style(terms,locale:"nn")).citations[0].plainText() == "med fleire / omsett av / sommar")
    }
    @Test func regionFallbackAndExplicitXMLRetainTheExistingPrecedence() throws {
        let date = #"<date variable="issued" form="text"/>"#
        #expect(try output(style(date,locale:"sv-FI")).citations[0].plainText() == "02 januari 2024")
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="sv-FI"><terms><term name="and">custom</term><term name="page"/></terms></locale>"#
        #expect(try output(style(date + #"<text term="and" prefix=" / "/><text term="page" prefix=" / "/>"#,locale:"sv-FI",external:external)).citations[0].plainText() == "02 januari 2024 / custom")
        let primary = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="sv"><terms><term name="and">primary</term></terms></locale>"#
        #expect(try output(style(date,locale:"sv",external:primary)).citations[0].plainText() == "January 2, 2024")
        let overrides = #"<locale><terms><term name="and">generic</term></terms></locale><locale xml:lang="sv"><terms><term name="and">language</term></terms></locale><locale xml:lang="sv-SE"><terms><term name="and">exact</term></terms></locale>"#
        #expect(try output(style(#"<text term="and"/>"#,locale:"sv",extra:overrides)).citations[0].plainText() == "exact")
        #expect(throws:CSLError.self) { try style(date,locale:"sv-Latn-SE") }
    }
    @Test(arguments:dates)
    func localizedDatesReachEveryPublicationBackend(_ example: (String,String,String,String)) throws {
        let document = try CSLBlockLayoutTests().document([CSLDialectLocaleTests().item()],style:style(#"<date variable="issued" form="text"/>"#,locale:example.1))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let result = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(result.contains(example.2))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains(example.2))
    }
}
