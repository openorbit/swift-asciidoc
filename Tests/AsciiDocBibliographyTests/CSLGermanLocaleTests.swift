// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Bundled German CSL locale")
struct CSLGermanLocaleTests {
    func style(_ rule: String, locale: String? = nil, extra: String = "", external: String? = nil) throws -> CSLStyle {
        try CSLStyle(xml:"""
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text" default-locale="de-DE">
        \(extra)<citation><layout>\(rule)</layout></citation>
        <bibliography><layout>\(rule)</layout></bibliography></style>
        """,locale:locale,localeXML:external)
    }
    func item(range: Bool = false) throws -> CSLItem {
        let dates: [CSLValue] = [.array([.number(2024),.number(3),.number(2)])] +
            (range ? [.array([.number(2024),.number(3),.number(5)])] : [])
        return try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("ein Überblick"),
                                   "issued":.object(["date-parts":.array(dates)])])
    }
    func output(_ style: CSLStyle, range: Bool = false) throws -> CSLResult {
        try style.format(items:[item(range:range)],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test func defaultAndExplicitSelectionLoadGermanDateFormats() throws {
        let rule = #"<date variable="issued" form="text"/><date variable="issued" form="numeric" prefix=" / "/>"#
        for locale in [nil,"de-DE"] as [String?] {
            let style = try style(rule,locale:locale)
            #expect(style.locale == "de-DE")
            let result = try output(style)
            #expect(result.citations[0].plainText() == "2. März 2024 / 02.03.2024")
            #expect(result.bibliography[0].body.plainText() == "2. März 2024 / 02.03.2024")
        }
    }
    @Test func ordinalDateRangesAndPartialDatesRetainTheirLocaleRules() throws {
        #expect(try output(style(#"<date variable="issued" form="text"/>"#),range:true).citations[0].plainText() == "2.–5. März 2024")
        #expect(try output(style(#"<date variable="issued" form="text" date-parts="year-month"/>"#)).citations[0].plainText() == "März 2024")
    }
    @Test func nestedQuotesAndNonEnglishTitleCaseUseGermanRules() throws {
        let rule = #"<group quotes="true" suffix="."><text variable="title" quotes="true" text-case="title"/></group>"#
        #expect(try output(style(rule)).citations[0].plainText() == "„‚ein Überblick‘“.")
    }
    @Test func localizedNamesUseConjunctionAndNonbreakingEtAlTerm() throws {
        let source = try CSLEtAlTests().item(5)
        let full = try style(#"<names variable="author"><name form="short" and="text" delimiter-precedes-last="never"/></names>"#)
        #expect(try full.format(items:[source],citations:[.init(items:[.init(id:"one")])]).citations[0].plainText() == "Gray, Chen, Park, Lind und Smith")
        let abbreviated = try style(#"<names variable="author"><name form="short" et-al-min="3" et-al-use-first="1"/></names>"#)
        #expect(try abbreviated.format(items:[source],citations:[.init(items:[.init(id:"one")])]).citations[0].plainText() == "Gray u.\u{00a0}a.")
    }
    @Test func overridesLanguageChecksAndIndependentInstancesPreserveSource() throws {
        let rule = #"<text term="editor"/>"#
        let overrides = #"<locale xml:lang="de-DE"><terms><term name="editor">exact</term></terms></locale><locale xml:lang="de"><terms><term name="editor">language</term></terms></locale><locale><terms><term name="editor">generic</term></terms></locale>"#
        #expect(try output(style(rule,extra:overrides)).citations[0].plainText() == "exact")
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="de-DE"><terms><term name="editor">custom</term></terms></locale>"#
        #expect(try output(style(rule,external:external)).citations[0].plainText() == "custom")
        #expect(throws:CSLError.self) { try style(rule,external:external.replacingOccurrences(of:"de-DE",with:"fr-FR")) }
        let source = try item(), original = source.fields
        for (locale,expected) in [("de-DE","2. März 2024"),("fr-FR","2 mars 2024"),("en-US","March 2, 2024"),("de-DE","2. März 2024")] {
            let result = try style(#"<date variable="issued" form="text"/>"#,locale:locale).format(items:[source],citations:[.init(items:[.init(id:"a")])])
            #expect(result.citations[0].plainText() == expected)
        }
        #expect(source.fields == original)
    }
    @Test func germanDatesAndUmlautsReachEveryPublicationBackend() throws {
        let rule = #"<date variable="issued" form="text"/><text variable="title" quotes="true" prefix=" / "/>"#
        let document = try CSLBlockLayoutTests().document([item()],style:style(rule))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("2. März 2024"))
            #expect(rendered.contains("ein Überblick"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("2. März 2024"))
    }
}
