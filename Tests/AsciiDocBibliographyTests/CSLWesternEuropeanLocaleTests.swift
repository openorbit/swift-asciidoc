// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Bundled Spanish Italian and Dutch CSL locales")
struct CSLWesternEuropeanLocaleTests {
    func item(_ fields: [String:CSLValue] = [:]) throws -> CSLItem {
        try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("a lower title"),"issued":.object(["date-parts":.array([.array([.number(1998),.number(4),.number(2)])])])].merging(fields,uniquingKeysWith: { _,new in new }))
    }
    func style(_ rule: String, locale: String, extra: String = "", external: String? = nil) throws -> CSLStyle {
        try CSLLanguageLocaleTests().style(rule,language:locale,extra:extra,external:external)
    }
    func text(_ selected: CSLStyle, source: CSLItem? = nil) throws -> String {
        try selected.format(items:[source ?? item()],citations:[.init(items:[.init(id:"a")])],linkCitations:false).citations[0].plainText()
    }
    @Test(arguments:[
        ("es","text","year-month-day","2 de abril de 1998"),("es","text","year-month","abril de 1998"),("es","text","year","1998"),
        ("es","numeric","year-month-day","02/04/1998"),("es","numeric","year-month","04/1998"),("es","numeric","year","1998"),
        ("it","text","year-month-day","2 aprile 1998"),("it","text","year-month","aprile 1998"),("it","text","year","1998"),
        ("it","numeric","year-month-day","02/04/1998"),("it","numeric","year-month","04/1998"),("it","numeric","year","1998"),
        ("nl","text","year-month-day","2 april 1998"),("nl","text","year-month","april 1998"),("nl","text","year","1998"),
        ("nl","numeric","year-month-day","2-4-1998"),("nl","numeric","year-month","4-1998"),("nl","numeric","year","1998")])
    func sixDateFormsWorkForLanguageAndPrimaryDialect(_ example: (String,String,String,String)) throws {
        let dialects = ["es":"es-ES","it":"it-IT","nl":"nl-NL"]
        for locale in [example.0,dialects[example.0]!] {
            let selected = try style("<date variable=\"issued\" form=\"\(example.1)\" date-parts=\"\(example.2)\"/>",locale:locale)
            #expect(selected.locale == locale)
            let result = try selected.format(items:[item()],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
            #expect(result.citations[0].plainText() == example.3)
            #expect(result.bibliography[0].body.plainText() == example.3)
        }
    }
    @Test(arguments:[("es","y","editores","et\u{00a0}al."),("it","e","curatori","et al."),("nl","en","redacteuren","e.a.")])
    func nameListsAndPluralRoleLabelsUseTheirOwnTerms(_ example: (String,String,String,String)) throws {
        let people = CSLNameLabelTests().people(["Gray","Chen"])
        let source = try item(["editor":people])
        let rule = #"<names variable="editor"><name form="short" and="text" delimiter-precedes-last="never"/><label prefix=" (" suffix=")"/></names>"#
        #expect(try text(style(rule,locale:example.0),source:source) == "Gray \(example.1) Chen (\(example.2))")
        let names = #"<names variable="editor"><name form="short" et-al-min="2" et-al-use-first="1"/></names>"#
        #expect(try text(style(names,locale:example.0),source:source) == "Gray \(example.3)")
    }
    @Test(arguments:[("es","«a lower title»."),("it","«a lower title»."),("nl","“a lower title”.")])
    func quoteRulesAndItemLanguageControlTitleCasing(_ example: (String,String)) throws {
        #expect(try text(style(#"<text variable="title" text-case="title" quotes="true" suffix="."/>"#,locale:example.0)) == example.1)
        #expect(try text(style(#"<text variable="title" text-case="title"/>"#,locale:example.0),source:item(["language":.string("en")])) == "A Lower Title")
    }
    @Test(arguments:[("es","es-ES","es-MX","2 de abril de 1998"),("it","it-IT","it-CH","2 aprile 1998"),("nl","nl-NL","nl-BE","2 april 1998")])
    func regionalFallbackAndExplicitLocalePrecedenceStayConsistent(_ example: (String,String,String,String)) throws {
        let date = #"<date variable="issued" form="text"/>"#
        #expect(try text(style(date,locale:example.2)) == example.3)
        let primary = "<locale xmlns=\"http://purl.org/net/xbiblio/csl\" xml:lang=\"\(example.0)\"><terms><term name=\"and\">custom</term></terms></locale>"
        #expect(try text(style(date,locale:example.0,external:primary)) == "April 2, 1998")
        let regional = primary.replacingOccurrences(of:"xml:lang=\"\(example.0)\"",with:"xml:lang=\"\(example.2)\"")
        #expect(try text(style(date,locale:example.2,external:regional)) == example.3)
        let overrides = "<locale xml:lang=\"\(example.1)\"><terms><term name=\"and\">exact</term><term name=\"page\"/></terms></locale><locale xml:lang=\"\(example.0)\"><terms><term name=\"and\">language</term></terms></locale><locale><terms><term name=\"and\">generic</term></terms></locale>"
        #expect(try text(style(#"<text term="and"/><text term="page" prefix=" / "/>"#,locale:example.0,extra:overrides)) == "exact")
        #expect(throws:CSLError.self) { try style(date,locale:example.0+"-Latn-XX") }
    }
    @Test func dutchNumericRangesRetainTheBundledPartDelimiter() throws {
        let source = try item(["issued":.object(["date-parts":.array([.array([.number(1998),.number(4),.number(2)]),.array([.number(1998),.number(4),.number(4)])])])])
        #expect(try text(style(#"<date variable="issued" form="numeric"/>"#,locale:"nl"),source:source) == "2/4-4-1998")
    }
    @Test(arguments:[("es","2 de abril de 1998"),("it","2 aprile 1998"),("nl","2 april 1998")])
    func localizedDatesReachEveryPublicationBackendWithoutChangingData(_ example: (String,String)) throws {
        let source = try item(), original = source.fields
        let selected = try style(#"<date variable="issued" form="text"/>"#,locale:example.0)
        let document = try CSLBlockLayoutTests().document([source],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains(example.1))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains(example.1))
        #expect(source.fields == original)
    }
}
