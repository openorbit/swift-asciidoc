// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Bundled British English CSL locale")
struct CSLBritishLocaleTests {
    func style(_ rule: String, locale: String? = nil, extra: String = "", external: String? = nil) throws -> CSLStyle {
        try CSLStyle(xml:"""
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text" default-locale="en-GB">
        \(extra)<citation><layout>\(rule)</layout></citation>
        <bibliography><layout>\(rule)</layout></bibliography></style>
        """,locale:locale,localeXML:external)
    }
    func item() throws -> CSLItem {
        try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("A title"),
                            "issued":.object(["date-parts":.array([.array([.number(2024),.number(6),.number(2)])])])])
    }
    func output(_ style: CSLStyle) throws -> CSLResult {
        try style.format(items:[item()],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test func defaultAndExplicitSelectionUseBritishDates() throws {
        let rule = #"<date variable="issued" form="text"/><date variable="issued" form="numeric" prefix=" / "/>"#
        for locale in [nil,"en-GB"] as [String?] {
            let style = try style(rule,locale:locale)
            #expect(style.locale == "en-GB")
            let result = try output(style)
            #expect(result.citations[0].plainText() == "2 June 2024 / 02/06/2024")
            #expect(result.bibliography[0].body.plainText() == "2 June 2024 / 02/06/2024")
        }
    }
    @Test func quoteNestingAndPunctuationFollowTheBundledLocale() throws {
        let rule = #"<group quotes="true" suffix="."><text variable="title" quotes="true"/></group>"#
        #expect(try output(style(rule)).citations[0].plainText() == "‘“A title”’.")
        #expect(try output(style(#"<text term="editor" form="short"/>"#)).citations[0].plainText() == "ed.")
    }
    @Test func inlineSpecificityAndEmptyTermsOverrideTheBundle() throws {
        let overrides = #"<locale xml:lang="en-GB"><terms><term name="editor">exact</term><term name="page"/></terms></locale><locale xml:lang="en"><terms><term name="editor">language</term></terms></locale><locale><terms><term name="editor">generic</term></terms></locale>"#
        let rule = #"<text term="editor"/><text term="page" prefix=" / "/>"#
        #expect(try output(style(rule,extra:overrides)).citations[0].plainText() == "exact")
        let generic = #"<locale><style-options punctuation-in-quote="true"/><terms><term name="open-quote">«</term><term name="close-quote">»</term></terms></locale>"#
        #expect(try output(style(#"<text variable="title" quotes="true" suffix="."/>"#,extra:generic)).citations[0].plainText() == "«A title.»")
    }
    @Test func externalLocaleTakesPrecedenceAndStillValidatesItsLanguage() throws {
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="en-GB"><terms><term name="editor">custom</term></terms></locale>"#
        #expect(try output(style(#"<text term="editor"/>"#,external:external)).citations[0].plainText() == "custom")
        #expect(throws:CSLError.self) { try style(#"<text variable="title"/>"#,external:external.replacingOccurrences(of:"en-GB",with:"en-US")) }
        #expect(try output(style(#"<text term="editor"/>"#,locale:"zz-ZZ")).citations[0].plainText() == "editor")
    }
    @Test func americanEnglishSelectionRetainsExistingDates() throws {
        for locale in ["en","en-US"] {
            #expect(try output(style(#"<date variable="issued" form="text"/>"#,locale:locale)).citations[0].plainText() == "June 2, 2024")
        }
    }
    @Test func simultaneousLocaleInstancesAndCatalogRecordsStayIndependent() throws {
        let source = try item(), original = source.fields
        let british = try style(#"<date variable="issued" form="numeric"/>"#)
        let american = try style(#"<date variable="issued" form="numeric"/>"#,locale:"en-US")
        for selected in [british,american,british] {
            let result = try selected.format(items:[source],citations:[.init(items:[.init(id:"a")])])
            #expect(result.citations[0].plainText() == (selected.locale == "en-GB" ? "02/06/2024" : "06/02/2024"))
        }
        #expect(source.fields == original)
    }
    @Test func bundledDatesReachEveryPublicationBackend() throws {
        let document = try CSLBlockLayoutTests().document([item()],style:style(#"<date variable="issued" form="text"/>"#))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("2 June 2024"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("2 June 2024"))
    }
}
