// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Bundled Danish Greek Romanian and Portuguese CSL locales")
struct CSLEuropeanLocaleTests {
    func style(_ rule: String, locale: String, extra: String = "", external: String? = nil) throws -> CSLStyle {
        try CSLLanguageLocaleTests().style(rule,language:locale,extra:extra,external:external)
    }
    func output(_ style: CSLStyle, day: Int = 2) throws -> CSLResult {
        try CSLDialectLocaleTests().output(style,day:day)
    }
    @Test(arguments:[("da","da-DK","2. januar 2024"),("el","el-GR","2 Ιανουάριος 2024"),("ro","ro-RO","2 ianuarie 2024"),("pt","pt-PT","2 de janeiro de 2024")])
    func languageAndPrimaryDialectSelectionsHaveMatchingDates(_ example: (String,String,String)) throws {
        for tag in [example.0,example.1] {
            let style = try style(#"<date variable="issued" form="text"/>"#,locale:tag)
            #expect(style.locale == tag)
            let result = try output(style)
            #expect(result.citations[0].plainText() == example.2)
            #expect(result.bibliography[0].body.plainText() == example.2)
        }
    }
    @Test(arguments:[("da","og"),("el","και"),("ro","și"),("pt","e")])
    func conjunctionsAreLocalizedAndTitleCaseStaysNonEnglish(_ example: (String,String)) throws {
        let rule = #"<text term="and"/><text variable="title" prefix=" / " text-case="title"/>"#
        let source = try CSLInputMarkupTests().item("a lower title")
        let result = try style(rule,locale:example.0).format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == example.1+" / a lower title")
    }
    @Test func BrazilianOverridesAndFirstDayOrdinalsStayDistinctFromPortugal() throws {
        let rule = #"<text variable="title" quotes="true" suffix="."/>"#
        #expect(try output(style(rule,locale:"pt")).citations[0].plainText() == "«A title».")
        #expect(try output(style(rule,locale:"pt-BR")).citations[0].plainText() == "“A title”.")
        let date = #"<date variable="issued" form="text"/>"#
        #expect(try output(style(date,locale:"pt-BR"),day:2).citations[0].plainText() == "2 de janeiro de 2024")
        let first = try output(style(date,locale:"pt-BR"),day:1).citations[0]
        #expect(HtmlInlineRenderer().render(first,context:.init()) == "1<sup>o</sup> de janeiro de 2024")
        #expect(try output(style(date,locale:"pt"),day:1).citations[0].plainText() == "1 de janeiro de 2024")
    }
    @Test func PortugueseFallbackAndExplicitXMLUseThePrimaryLocale() throws {
        let date = #"<date variable="issued" form="text"/>"#
        #expect(try output(style(date,locale:"pt-MO")).citations[0].plainText() == "2 de janeiro de 2024")
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="pt-BR"><terms><term name="editor">custom</term></terms></locale>"#
        let result = try output(style(date + #"<text term="editor" prefix=" / "/>"#,locale:"pt-BR",external:external),day:1)
        #expect(result.citations[0].plainText() == "1 de janeiro de 2024 / custom")
    }
    @Test func exactPrimaryAndDialectOverridesAndSourceIsolationRemainIntact() throws {
        let extra = #"<locale xml:lang="pt-PT"><terms><term name="editor">primary</term></terms></locale><locale xml:lang="pt"><terms><term name="editor">language</term></terms></locale><locale><terms><term name="editor">generic</term></terms></locale>"#
        #expect(try output(style(#"<text term="editor"/>"#,locale:"pt",extra:extra)).citations[0].plainText() == "primary")
        #expect(try output(style(#"<text term="editor"/>"#,locale:"pt-BR",extra:extra)).citations[0].plainText() == "language")
        let source = try CSLDialectLocaleTests().item(), original = source.fields
        for tag in ["pt-BR","el","ro","da","en-US","pt-BR"] {
            _ = try style(#"<date variable="issued" form="text"/>"#,locale:tag).format(items:[source],citations:[.init(items:[.init(id:"a")])])
        }
        #expect(source.fields == original)
    }
    @Test(arguments:[("da-DK","2. januar 2024"),("el-GR","2 Ιανουάριος 2024"),("ro-RO","2 ianuarie 2024"),("pt-PT","2 de janeiro de 2024"),("pt-BR","2 de janeiro de 2024")])
    func localizedDatesReachEveryPublicationBackend(_ example: (String,String)) throws {
        let document = try CSLBlockLayoutTests().document([CSLDialectLocaleTests().item()],style:style(#"<date variable="issued" form="text"/>"#,locale:example.0))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains(example.1))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains(example.1))
    }
}
