// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Bundled Khmer CSL locale")
struct CSLKhmerLocaleTests {
    func item() throws -> CSLItem { try CSLItem(fields:["id":.string("a"),"type":.string("book"),"issued":.object(["date-parts":.array([.array([.number(1998),.number(4),.number(10)])])]),"title":.string("a lower title")]) }
    func style(_ rule: String, locale: String = "km", extra: String = "", external: String? = nil) throws -> CSLStyle {
        try CSLLanguageLocaleTests().style(rule,language:locale,extra:extra,external:external)
    }
    @Test(arguments:[("text","year-month-day","10\u{200b}មេសា\u{200b}1998"),("text","year-month","មេសា\u{200b}1998"),("text","year","1998"),("numeric","year-month-day","10/04/1998"),("numeric","year-month","04/1998"),("numeric","year","1998")])
    func allSixDateFormsWorkWithSchemaValidData(_ example: (String,String,String)) throws {
        for locale in ["km","km-KH"] {
            let selected = try style("<date variable=\"issued\" form=\"\(example.0)\" date-parts=\"\(example.1)\"/>",locale:locale)
            #expect(selected.locale == locale)
            let result = try selected.format(items:[item()],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
            #expect(result.citations[0].plainText() == example.2)
            #expect(result.bibliography[0].body.plainText() == example.2)
        }
    }
    @Test func fallbackOverridesAndTitleCaseKeepTheirExistingSemantics() throws {
        let date = #"<date variable="issued" form="text"/>"#
        let source = try item()
        func text(_ selected: CSLStyle) throws -> String { try selected.format(items:[source],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() }
        #expect(try text(style(date,locale:"km-US")) == "10\u{200b}មេសា\u{200b}1998")
        #expect(try text(style(#"<text variable="title" text-case="title"/>"#)) == "a lower title")
        let extra = #"<locale><terms><term name="and">generic</term></terms></locale><locale xml:lang="km"><terms><term name="and">language</term></terms></locale><locale xml:lang="km-KH"><terms><term name="and">exact</term></terms></locale>"#
        #expect(try text(style(#"<text term="and"/>"#,extra:extra)) == "exact")
        let external = #"<locale xmlns="http://purl.org/net/xbiblio/csl" xml:lang="km"><terms><term name="and">custom</term></terms></locale>"#
        #expect(try text(style(date,external:external)) == "April 10, 1998")
    }
    @Test func semanticDatesReachAllBackendsAndNativeLoweringWithoutChangingSource() throws {
        let source = try item(), original = source.fields
        let selected = try style(#"<date variable="issued" form="text"/>"#)
        let result = try selected.format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        let expected = "10\u{200b}មេសា\u{200b}1998"
        #expect(try SemanticFlow.runs(result.bibliography[0].body,style:.regular).map(\.text).joined() == expected)
        let document = try CSLBlockLayoutTests().document([source],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains(expected))
        }
        #expect(source.fields == original)
    }
}
