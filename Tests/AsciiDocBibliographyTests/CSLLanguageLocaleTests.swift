// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL language-only locale selection")
struct CSLLanguageLocaleTests {
    func style(_ rule: String, language: String = "fr", selected: String? = nil, extra: String = "", external: String? = nil) throws -> CSLStyle {
        try CSLStyle(xml:"""
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text" default-locale="\(language)">
        \(extra)<citation><layout>\(rule)</layout></citation>
        <bibliography><layout>\(rule)</layout></bibliography></style>
        """,locale:selected,localeXML:external)
    }
    func output(_ style: CSLStyle) throws -> CSLResult {
        try CSLBritishLocaleTests().output(style)
    }
    @Test(arguments:[("en","June 2, 2024"),("fr","2 juin 2024"),("de","2. Juni 2024")])
    func defaultAndForcedLanguagesSelectTheirPrimaryDialect(_ example: (String,String)) throws {
        let rule = #"<date variable="issued" form="text"/>"#
        for style in try [style(rule,language:example.0),style(rule,language:"en-GB",selected:example.0)] {
            #expect(style.locale == example.0)
            let result = try output(style)
            #expect(result.citations[0].plainText() == example.1)
            #expect(result.bibliography[0].body.plainText() == example.1)
        }
    }
    @Test(arguments:[("en","en-US"),("fr","fr-FR"),("de","de-DE")])
    func dialectOverridesBeatLanguageAndGenericOverridesIncludingEmptyTerms(_ example: (String,String)) throws {
        let extra = """
        <locale xml:lang="\(example.1)"><terms><term name="editor">exact</term><term name="page"/></terms></locale>
        <locale xml:lang="\(example.0)"><terms><term name="editor">language</term><term name="page">language page</term></terms></locale>
        <locale><terms><term name="editor">generic</term><term name="page">generic page</term></terms></locale>
        """
        #expect(try output(style(#"<text term="editor"/><text term="page" prefix=" / "/>"#,language:example.0,extra:extra)).citations[0].plainText() == "exact")
        let languageOnly = #"<locale xml:lang="fr"><terms><term name="editor">language</term></terms></locale><locale><terms><term name="editor">generic</term></terms></locale><locale xml:lang="fr-CA"><terms><term name="editor">unrelated</term></terms></locale>"#
        #expect(try output(style(#"<text term="editor"/>"#,extra:languageOnly)).citations[0].plainText() == "language")
    }
    @Test(arguments:["fr","fr-FR"])
    func externalXMLAcceptsRequestedLanguageOrResolvedDialectAndKeepsPrecedence(_ tag: String) throws {
        let external = "<locale xmlns=\"http://purl.org/net/xbiblio/csl\" xml:lang=\"\(tag)\"><terms><term name=\"editor\">custom</term></terms></locale>"
        #expect(try output(style(#"<text term="editor"/>"#,external:external)).citations[0].plainText() == "custom")
        let exact = #"<locale xml:lang="fr-FR"><terms><term name="editor">style</term></terms></locale>"#
        #expect(try output(style(#"<text term="editor"/>"#,extra:exact,external:external)).citations[0].plainText() == "style")
    }
    @Test func unrelatedOrSecondaryLocaleXMLAndUnavailableLocalesStillFail() throws {
        let rule = #"<text variable="title"/>"#
        for tag in ["de-DE","fr-CA"] {
            let external = "<locale xmlns=\"http://purl.org/net/xbiblio/csl\" xml:lang=\"\(tag)\"/>"
            #expect(throws:CSLError.self) { try style(rule,external:external) }
        }
        for language in ["fr-Latn-CA","de-CH-x-private","zz",""] {
            #expect(throws:CSLError.self) { try style(rule,language:language) }
        }
    }
    @Test(arguments:[("fr","fr-FR"),("de","de-DE"),("en","en-US")])
    func aliasesAndDialectSelectionsProduceIdenticalEntriesWithoutChangingSource(_ example: (String,String)) throws {
        let source = try CSLEtAlTests().item(5), original = source.fields
        let rule = #"<names variable="author"><name form="short" and="text"/></names><text term="editor" prefix=" / "/>"#
        let alias = try style(rule,language:example.0), dialect = try style(rule,language:example.1)
        let citations: [CSLCitation] = [.init(items:[.init(id:"one")]),.init(items:[.init(id:"one")])]
        let first = try alias.format(items:[source],citations:citations)
        let second = try dialect.format(items:[source],citations:citations)
        #expect(first.citations == second.citations)
        #expect(first.bibliography[0].body == second.bibliography[0].body)
        #expect(source.fields == original)
    }
    @Test func dateTemplatesAndGrammarOptionsFollowTheSameOverrideOrder() throws {
        let overrides = #"<locale xml:lang="fr-FR"><date form="numeric"><date-part name="year"/></date><style-options punctuation-in-quote="false"/></locale><locale xml:lang="fr"><style-options punctuation-in-quote="true"/></locale>"#
        let rule = #"<date variable="issued" form="numeric"/><text variable="title" quotes="true" prefix=" / " suffix="."/>"#
        #expect(try output(style(rule,extra:overrides)).citations[0].plainText() == "2024 / «\u{00a0}A title\u{00a0}».")
    }
    @Test(arguments:[("fr","2 juin 2024"),("de","2. Juni 2024")])
    func languageOnlyDatesReachEveryPublicationBackend(_ example: (String,String)) throws {
        let document = try CSLBlockLayoutTests().document([CSLBritishLocaleTests().item()],style:style(#"<date variable="issued" form="text"/>"#,language:example.0))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains(example.1))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains(example.1))
    }
}
