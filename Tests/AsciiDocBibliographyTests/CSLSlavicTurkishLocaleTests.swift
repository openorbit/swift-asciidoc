// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Bundled Czech Polish Slovak and Turkish CSL locales")
struct CSLSlavicTurkishLocaleTests {
    let helper = CSLWesternEuropeanLocaleTests()
    @Test(arguments:[
        ("cs","text","year-month-day","2. duben 1998"),("cs","text","year-month","duben 1998"),("cs","text","year","1998"),
        ("cs","numeric","year-month-day","2. 4. 1998"),("cs","numeric","year-month","4. 1998"),("cs","numeric","year","1998"),
        ("pl","text","year-month-day","2 kwietnia 1998"),("pl","text","year-month","kwietnia 1998"),("pl","text","year","1998"),
        ("pl","numeric","year-month-day","02.04.1998"),("pl","numeric","year-month","04.1998"),("pl","numeric","year","1998"),
        ("sk","text","year-month-day","02. apríl 1998"),("sk","text","year-month","apríl 1998"),("sk","text","year","1998"),
        ("sk","numeric","year-month-day","2.4.1998"),("sk","numeric","year-month","4.1998"),("sk","numeric","year","1998"),
        ("tr","text","year-month-day","02 Nisan 1998"),("tr","text","year-month","Nisan 1998"),("tr","text","year","1998"),
        ("tr","numeric","year-month-day","02.04.1998"),("tr","numeric","year-month","04.1998"),("tr","numeric","year","1998")])
    func sixDateFormsFollowThePinnedTemplates(_ example: (String,String,String,String)) throws {
        let dialects = ["cs":"cs-CZ","pl":"pl-PL","sk":"sk-SK","tr":"tr-TR"]
        for locale in [example.0,dialects[example.0]!] {
            let selected = try helper.style("<date variable=\"issued\" form=\"\(example.1)\" date-parts=\"\(example.2)\"/>",locale:locale)
            #expect(selected.locale == locale)
            let result = try selected.format(items:[helper.item()],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
            #expect(result.citations[0].plainText() == example.3)
            #expect(result.bibliography[0].body.plainText() == example.3)
        }
    }
    @Test(arguments:[("cs","a","editoři","et al."),("pl","i","redaktorzy","et al."),("sk","a","editori","et al."),("tr","ve","editörler","vd.")])
    func conjunctionsRoleLabelsAndAbbreviationsUseLocalizedTerms(_ example: (String,String,String,String)) throws {
        let source = try helper.item(["editor":CSLNameLabelTests().people(["Gray","Chen"])])
        let rule = #"<names variable="editor"><name form="short" and="text" delimiter-precedes-last="never"/><label prefix=" (" suffix=")"/></names>"#
        #expect(try helper.text(helper.style(rule,locale:example.0),source:source) == "Gray \(example.1) Chen (\(example.2))")
        let names = #"<names variable="editor"><name form="short" et-al-min="2" et-al-use-first="1"/></names>"#
        #expect(try helper.text(helper.style(names,locale:example.0),source:source) == "Gray \(example.3)")
    }
    @Test(arguments:[("cs","2."),("pl","2."),("sk","2nd"),("tr","2.")])
    func ordinalDataAndStyleOverridesRemainExplicit(_ example: (String,String)) throws {
        let source = try helper.item(["edition":.number(2)])
        let rule = #"<number variable="edition" form="ordinal"/>"#
        #expect(try helper.text(helper.style(rule,locale:example.0),source:source) == example.1)
        let override = #"<locale><terms><term name="ordinal">.</term></terms></locale>"#
        #expect(try helper.text(helper.style(rule,locale:example.0,extra:override),source:source) == "2.")
    }
    @Test func turkishCasingUsesTheLocaleAndRespectsItemLanguage() throws {
        let source = try helper.item(["title":.string("iki ılık")]), original = source.fields
        for (form,expected) in [("uppercase","İKİ ILIK"),("capitalize-first","İki ılık"),("capitalize-all","İki Ilık")] {
            #expect(try helper.text(helper.style("<text variable=\"title\" text-case=\"\(form)\"/>",locale:"tr"),source:source) == expected)
        }
        #expect(try helper.text(helper.style(#"<text variable="title" text-case="lowercase"/>"#,locale:"tr"),source:helper.item(["title":.string("İKİ ILIK")])) == "iki ılık")
        let english = try helper.item(["title":.string("inside istanbul"),"language":.string("en")])
        #expect(try helper.text(helper.style(#"<text variable="title" text-case="title"/>"#,locale:"tr"),source:english) == "Inside Istanbul")
        #expect(try helper.text(helper.style(#"<text variable="title" text-case="title"/>"#,locale:"tr"),source:source) == "iki ılık")
        #expect(source.fields == original)
    }
    @Test(arguments:[("cs","cs-CZ","cs-SK","2. duben 1998","„a lower title“."),("pl","pl-PL","pl-CZ","2 kwietnia 1998","„a lower title”."),("sk","sk-SK","sk-CZ","02. apríl 1998","“a lower title”."),("tr","tr-TR","tr-CY","02 Nisan 1998","“a lower title”.")])
    func fallbackQuotesAndExplicitLocalePrecedenceRemainConsistent(_ example: (String,String,String,String,String)) throws {
        let date = #"<date variable="issued" form="text"/>"#
        #expect(try helper.text(helper.style(date,locale:example.2)) == example.3)
        #expect(try helper.text(helper.style(#"<text variable="title" quotes="true" suffix="."/>"#,locale:example.0)) == example.4)
        let primary = "<locale xmlns=\"http://purl.org/net/xbiblio/csl\" xml:lang=\"\(example.0)\"><terms><term name=\"and\">custom</term></terms></locale>"
        #expect(try helper.text(helper.style(date,locale:example.0,external:primary)) == "April 2, 1998")
        let regional = primary.replacingOccurrences(of:"xml:lang=\"\(example.0)\"",with:"xml:lang=\"\(example.2)\"")
        #expect(try helper.text(helper.style(date,locale:example.2,external:regional)) == example.3)
        let override = "<locale xml:lang=\"\(example.1)\"><terms><term name=\"and\">exact</term><term name=\"page\"/></terms></locale><locale xml:lang=\"\(example.0)\"><terms><term name=\"and\">language</term></terms></locale>"
        #expect(try helper.text(helper.style(#"<text term="and"/><text term="page" prefix=" / "/>"#,locale:example.0,extra:override)) == "exact")
    }
    @Test(arguments:[("cs","2. duben 1998"),("pl","2 kwietnia 1998"),("sk","02. apríl 1998"),("tr","02 Nisan 1998")])
    func datesReachEveryPublicationBackendWithoutChangingData(_ example: (String,String)) throws {
        let source = try helper.item(), original = source.fields
        let selected = try helper.style(#"<date variable="issued" form="text"/>"#,locale:example.0)
        let document = try CSLBlockLayoutTests().document([source],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains(example.1))
            if backend == .latex {
                let expression = try NSRegularExpression(pattern:#"\\hyperref\[([^\]]+)\]"#)
                let match = try #require(expression.firstMatch(in:output,range:NSRange(output.startIndex...,in:output)))
                let range = try #require(Range(match.range(at:1),in:output))
                #expect(output.contains("\\phantomsection\\label{\(output[range])}"))
            }
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains(example.1))
        #expect(source.fields == original)
    }
}
