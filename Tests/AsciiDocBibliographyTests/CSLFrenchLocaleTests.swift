// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Bundled French CSL locale")
struct CSLFrenchLocaleTests {
    func style(_ rule: String, locale: String? = nil, extra: String = "", external: String? = nil) throws -> CSLStyle {
        try CSLStyle(xml:"""
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text" default-locale="fr-FR">
        \(extra)<citation><layout>\(rule)</layout></citation>
        <bibliography><layout>\(rule)</layout></bibliography></style>
        """,locale:locale,localeXML:external)
    }
    func item(day: Int = 2) throws -> CSLItem {
        try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("un titre français"),
                            "author":.array(["Dupont","Durand"].map { .object(["family":.string($0)]) }),
                            "issued":.object(["date-parts":.array([.array([.number(2024),.number(6),.number(Decimal(day))])])])])
    }
    func output(_ style: CSLStyle, day: Int = 2) throws -> CSLResult {
        try style.format(items:[item(day:day)],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test func defaultAndExplicitSelectionLoadFrenchDates() throws {
        let rule = #"<date variable="issued" form="text"/><date variable="issued" form="numeric" prefix=" / "/>"#
        for locale in [nil,"fr-FR"] as [String?] {
            let style = try style(rule,locale:locale)
            #expect(style.locale == "fr-FR")
            let result = try output(style)
            #expect(result.citations[0].plainText() == "2 juin 2024 / 02/06/2024")
            #expect(result.bibliography[0].body.plainText() == "2 juin 2024 / 02/06/2024")
        }
    }
    @Test(arguments:[(1,"1er juin 2024"),(2,"2 juin 2024"),(11,"11 juin 2024")])
    func ordinalDaysHonorMonthGenderAndFirstDayLimit(_ example: (Int,String)) throws {
        let rule = #"<date variable="issued" form="text"><date-part name="day" form="ordinal"/></date>"#
        let nodes = try output(style(rule),day:example.0).citations[0]
        #expect(nodes.plainText() == example.1)
        if example.0 == 1 { #expect(HtmlInlineRenderer().render(nodes,context:.init()) == "1<sup>e</sup><sup>r</sup> juin 2024") }
    }
    @Test func nestedQuotesPreserveNonbreakingSpacesAndOutsidePunctuation() throws {
        let rule = #"<group quotes="true" suffix="."><text variable="title" quotes="true"/></group>"#
        #expect(try output(style(rule)).citations[0].plainText() == "«\u{00a0}“un titre français”\u{00a0}».")
    }
    @Test func localizedConjunctionsLabelsAndTitleCaseUseFrenchRules() throws {
        let rule = #"<names variable="author"><name form="short" and="text"/></names><text term="page" plural="true" prefix=" / "/><text variable="title" text-case="title" prefix=" / "/>"#
        #expect(try output(style(rule)).citations[0].plainText() == "Dupont et Durand / pages / un titre français")
    }
    @Test func inlineSpecificityAndExternalLocalePrecedenceStillApply() throws {
        let overrides = #"<locale xml:lang="fr-FR"><terms><term name="editor">exact</term><term name="page"/></terms></locale><locale xml:lang="fr"><terms><term name="editor">language</term></terms></locale><locale><terms><term name="editor">generic</term></terms></locale>"#
        let rule = #"<text term="editor"/><text term="page" prefix=" / "/>"#
        #expect(try output(style(rule,extra:overrides)).citations[0].plainText() == "exact")
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="fr-FR"><terms><term name="editor">custom</term></terms></locale>"#
        #expect(try output(style(#"<text term="editor"/>"#,external:external)).citations[0].plainText() == "custom")
        #expect(throws:CSLError.self) { try style(rule,external:external.replacingOccurrences(of:"fr-FR",with:"en-GB")) }
        #expect(try output(style(#"<text term="editor"/>"#,locale:"zz-ZZ")).citations[0].plainText() == "editor")
    }
    @Test func localeInstancesRemainIndependentAndPreserveCatalogData() throws {
        let source = try item(), original = source.fields
        let rule = #"<date variable="issued" form="text"/>"#
        for (locale,expected) in [("fr-FR","2 juin 2024"),("en-GB","2 June 2024"),("en-US","June 2, 2024"),("fr-FR","2 juin 2024")] {
            let result = try style(rule,locale:locale).format(items:[source],citations:[.init(items:[.init(id:"a")])])
            #expect(result.citations[0].plainText() == expected)
        }
        #expect(source.fields == original)
    }
    @Test func frenchDatesAndQuotesReachEveryPublicationBackend() throws {
        let rule = #"<date variable="issued" form="text"/><text variable="title" quotes="true" prefix=" / "/>"#
        let document = try CSLBlockLayoutTests().document([item()],style:style(rule))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("2 juin 2024"))
            #expect(rendered.contains("un titre français"))
        }
        let native = try NativePDFRenderer().render(document)
        #expect(String(decoding:native.layoutJSON,as:UTF8.self).contains("2 juin 2024"))
    }
}
