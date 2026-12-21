// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Bundled Chinese CSL locales")
struct CSLChineseLocaleTests {
    func style(_ rule: String, locale: String, extra: String = "", external: String? = nil) throws -> CSLStyle {
        try CSLLanguageLocaleTests().style(rule,language:locale,extra:extra,external:external)
    }
    func text(_ rule: String, locale: String, extra: String = "", external: String? = nil) throws -> String {
        try CSLDialectLocaleTests().output(style(rule,locale:locale,extra:extra,external:external)).citations[0].plainText()
    }
    @Test(arguments:[("zh","2024-01-02"),("zh-CN","2024-01-02"),("zh-TW","2024/01/02")])
    func datesUseTheRequestedDialectAndChineseAlias(_ example: (String,String)) throws {
        #expect(try text(#"<date variable="issued" form="text"/>"#,locale:example.0) == "2024年1月2日")
        #expect(try text(#"<date variable="issued" form="numeric"/>"#,locale:example.0) == example.1)
        #expect(try style(#"<text term="and"/>"#,locale:example.0).locale == example.0)
    }
    @Test(arguments:[("zh-CN","和","编辑","《A title》"),("zh-TW","及","編輯","「A title」")])
    func termsAndQuotesStayDistinct(_ example: (String,String,String,String)) throws {
        #expect(try text(#"<text term="and"/>"#,locale:example.0) == example.1)
        #expect(try text(#"<text term="editor"/>"#,locale:example.0) == example.2)
        #expect(try text(#"<text variable="title" quotes="true"/>"#,locale:example.0) == example.3)
        let source = try CSLInputMarkupTests().item("a lower title")
        let output = try style(#"<text variable="title" text-case="title"/>"#,locale:example.0).format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(output.citations[0].plainText() == "a lower title")
    }
    @Test func regionFallbackAndExplicitXMLRetainThePrimaryDateTemplate() throws {
        let rule = #"<date variable="issued" form="numeric"/>"#
        #expect(try text(rule,locale:"zh-HK") == "2024-01-02")
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="zh-TW"><terms><term name="editor">custom</term></terms></locale>"#
        #expect(try text(rule + #"<text term="editor" prefix=" / "/>"#,locale:"zh-TW",external:external) == "2024-01-02 / custom")
        let extra = #"<locale xml:lang="zh-CN"><terms><term name="and">primary</term></terms></locale><locale xml:lang="zh-TW"><terms><term name="and">dialect</term></terms></locale>"#
        #expect(try text(#"<text term="and"/>"#,locale:"zh",extra:extra) == "primary")
        #expect(try text(#"<text term="and"/>"#,locale:"zh-TW",extra:extra) == "dialect")
    }
    @Test func nameAbbreviationUsesChineseTermsWithoutChangingNamesOrSource() throws {
        let source = try CSLEtAlZeroTests().item(families:["王","李","张"]), original = source.fields
        let rule = #"<names variable="author"><name form="short" et-al-min="3" et-al-use-first="1"/></names>"#
        for locale in ["zh-CN","zh-TW","en-US","zh-TW"] {
            let result = try style(rule,locale:locale).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
            #expect(result.citations[0].plainText() == (locale == "en-US" ? "王 et al." : "王 等"))
        }
        #expect(source.fields == original)
    }
    @Test(arguments:["zh-CN","zh-TW"])
    func dateSemanticsReachPublicationBackendsAndNativeLowering(_ locale: String) throws {
        let rule = #"<date variable="issued" form="text"/>"#
        let source = try CSLDialectLocaleTests().item()
        let document = try CSLBlockLayoutTests().document([source],style:style(rule,locale:locale))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("2024年1月2日"))
        }
        let result = try CSLDialectLocaleTests().output(style(rule,locale:locale))
        #expect(try SemanticFlow.runs(result.bibliography[0].body,style:.regular).map(\.text).joined() == "2024年1月2日")
    }
}
