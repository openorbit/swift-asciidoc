// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Bundled Arabic CSL locale")
struct CSLArabicLocaleTests {
    func item() throws -> CSLItem { try CSLKhmerLocaleTests().item() }
    func style(_ rule: String, locale: String = "ar", extra: String = "", external: String? = nil) throws -> CSLStyle {
        try CSLLanguageLocaleTests().style(rule,language:locale,extra:extra,external:external)
    }
    func text(_ selected: CSLStyle, source: CSLItem? = nil) throws -> String {
        try selected.format(items:[source ?? item()],citations:[.init(items:[.init(id:"a")])],linkCitations:false).citations[0].plainText()
    }
    @Test(arguments:[("text","year-month-day","10 أبريل، 1998"),("text","year-month","أبريل، 1998"),("text","year","1998"),("numeric","year-month-day","10/4/1998"),("numeric","year-month","4/1998"),("numeric","year","1998")])
    func dateFormsUseTheUpstreamLanguageLocaleAndRegionalFallback(_ example: (String,String,String)) throws {
        for locale in ["ar","ar-EG","ar-AR"] {
            let selected = try style("<date variable=\"issued\" form=\"\(example.0)\" date-parts=\"\(example.1)\"/>",locale:locale)
            #expect(selected.locale == locale)
            let result = try selected.format(items:[item()],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
            #expect(result.citations[0].plainText() == example.2)
            #expect(result.bibliography[0].body.plainText() == example.2)
        }
    }
    @Test func abbreviatedNamesRetainArabicTermsAndSourceData() throws {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"author":.array([
            .object(["given":.string("Jonathan"),"family":.string("Chang")]),
            .object(["given":.string("Sean"),"family":.string("Gerrish")]),
            .object(["given":.string("Chong"),"family":.string("Wang")])])])
        let original = source.fields
        let selected = try style(#"<names variable="author"><name et-al-min="3" et-al-use-first="1"/></names><text value="."/>"#)
        #expect(try text(selected,source:source) == "Jonathan Chang وآخرون.")
        #expect(source.fields == original)
    }
    @Test func explicitLocalesAndStyleOverridesKeepPrecedenceAndEmptyTerms() throws {
        let rule = #"<text term="and"/><date variable="issued" form="text" prefix=" / "/>"#
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="ar"><terms><term name="and">custom</term></terms></locale>"#
        #expect(try text(style(rule,external:external)) == "custom / April 10, 1998")
        let regional = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="ar-EG"><terms><term name="and">custom</term></terms></locale>"#
        #expect(try text(style(rule,locale:"ar-EG",external:regional)) == "custom / 10 أبريل، 1998")
        let overrides = #"<locale xml:lang="ar-EG"><terms><term name="and"/></terms></locale><locale xml:lang="ar"><terms><term name="and">language</term></terms></locale><locale><terms><term name="and">generic</term></terms></locale>"#
        #expect(try text(style(#"<text term="and"/>"#,locale:"ar-EG",extra:overrides)).isEmpty)
        #expect(try text(style(#"<text variable="title" text-case="title"/>"#)) == "a lower title")
        #expect(throws:CSLError.self) { try style(rule,locale:"ar-Arab-EG") }
    }
    @Test func textDatesReachPublicationAndNumericDatesReachNativePDF() throws {
        let source = try item(), original = source.fields
        let selected = try style(#"<date variable="issued" form="text"/>"#)
        let result = try selected.format(items:[source],citations:[.init(items:[.init(id:"a")])])
        let expected = "10 أبريل، 1998"
        #expect(try SemanticFlow.runs(result.bibliography[0].body,style:.regular).map(\.text).joined() == expected)
        let document = try CSLBlockLayoutTests().document([source],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains(expected))
        }
        let numeric = try CSLBlockLayoutTests().document([source],style:style(#"<date variable="issued" form="numeric"/>"#))
        #expect(String(decoding:try NativePDFRenderer().render(numeric).layoutJSON,as:UTF8.self).contains("10/4/1998"))
        #expect(source.fields == original)
    }
}
