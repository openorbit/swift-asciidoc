// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL eras and chronological date sorting")
struct CSLEraDateTests {
    func item(_ id: String, _ dates: [[Int]], title: String? = nil) throws -> CSLItem {
        try .init(fields:["id":.string(id),"type":.string("book"),"title":.string(title ?? id),"issued":.object(["date-parts":.array(dates.map { .array($0.map { .string(String($0)) }) })])])
    }
    func output(_ year: Int, form: String = "long", extra: String = "") throws -> String {
        let style = try CSLTests().style("<date variable=\"issued\"><date-part name=\"year\" form=\"\(form)\"/></date>",extra:extra)
        return try style.format(items:[item("a",[[year]])],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText()
    }
    func order(_ items: [CSLItem], macro: String? = nil, descending: Bool = false) throws -> CSLResult {
        let key = macro == nil ? #"variable="issued""# : #"macro="date""#
        let definition = macro.map { "<macro name=\"date\">\($0)</macro>" } ?? ""
        let direction = descending ? "descending" : "ascending"
        let sort = "<sort><key \(key) sort=\"\(direction)\"/><key variable=\"title\"/></sort>"
        let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(definition)<citation>\(sort)<layout delimiter=\", \"><text variable=\"title\"/></layout></citation><bibliography>\(sort)<layout><text variable=\"title\"/></layout></bibliography></style>")
        return try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })])
    }

    @Test(arguments:[(-2500,"2500BC"),(-1,"1BC"),(1,"1AD"),(79,"79AD"),(999,"999AD"),(1000,"1000"),(2024,"2024"),(0,"0"),(Int.min,String(Int.min.magnitude)+"BC")])
    func eraBoundariesAndFullIntegerMagnitude(_ example: (Int,String)) throws {
        #expect(try output(example.0) == "[\(example.1)]")
    }
    @Test func shortYearsAndLocaleTerms() throws {
        #expect(try output(-2500,form:"short") == "[00BC]")
        #expect(try output(-1,form:"short") == "[01BC]")
        #expect(try output(79,form:"short") == "[79AD]")
        #expect(try output(2024,form:"short") == "[24]")
        #expect(try output(Int.min,form:"short") == "[08BC]")
        let locale = #"<locale><terms><term name="ad"> CE</term><term name="bc"> BCE</term></terms></locale>"#
        #expect(try output(79,extra:locale) == "[79 CE]")
        #expect(try output(-79,extra:locale) == "[79 BCE]")
        #expect(try output(-79,extra:#"<locale><terms><term name="bc"></term></terms></locale>"#) == "[79]")
    }
    @Test func eraTermsKeepDatePartFormattingAndRemainLiteral() throws {
        let locale = #"<locale><terms><term name="bc"> &lt;b&gt;&amp;</term></terms></locale>"#
        let style = try CSLTests().style(#"<date variable="issued" prefix="(" suffix=")"><date-part name="year" font-style="italic" suffix="!"/></date>"#,extra:locale)
        let result = try style.format(items:[item("a",[[-79]])],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()) == "[(<em>79 &lt;b&gt;&amp;</em>!)]")
    }
    @Test(arguments:[false,true])
    func directAndMacroSortsUseSignedYears(_ descending: Bool) throws {
        let items = try [item("late",[[79]]),item("early",[[-250]]),item("laterBC",[[-44]]),item("modern",[[2024]]),item("ancient",[[Int.min]])]
        let rule = #"<date variable="issued"><date-part name="year" form="short"/></date>"#
        for macro in [nil,Optional(rule)] {
            let result = try order(items,macro:macro,descending:descending)
            let expected = descending ? "modern, late, laterBC, early, ancient" : "ancient, early, laterBC, late, modern"
            #expect(result.citations[0].plainText() == expected)
            #expect(result.bibliography.map(\.id).joined(separator:", ") == expected)
        }
        #expect(items[1]["issued"]?.object?["date-parts"]?.array?.first?.array?.first == .string("-250"))
    }
    @Test func macroPrecisionIgnoresUnrenderedDaysAndUsesChronologicalMonths() throws {
        let items = try [item("b",[[-100,7,13]]),item("a",[[-100,7,14]]),item("d",[[68,3,15]]),item("c",[[68,3,16]])]
        let rule = #"<date variable="issued"><date-part name="month"/><date-part name="year" form="short"/></date>"#
        #expect(try order(items,macro:rule).citations[0].plainText() == "a, b, c, d")
        #expect(try order(items).citations[0].plainText() == "b, a, d, c")
        let months = try [item("dec",[[2024,12]]),item("jan",[[2024,1]]),item("mar",[[2024,3]])]
        #expect(try order(months,macro:rule).citations[0].plainText() == "jan, mar, dec")
        let localized = #"<date variable="issued" form="text" date-parts="year-month"/>"#
        #expect(try order(items,macro:localized).citations[0].plainText() == "a, b, c, d")
    }
    @Test func missingPartsAndRangeEndsHaveSeparateSortPositions() throws {
        let items = try [item("long",[[2000],[2005]]),item("month",[[2000,5]]),item("short",[[2000],[2001]]),item("day",[[2000,5,1]]),item("single",[[2000]])]
        let rule = #"<date variable="issued"><date-part name="year"/><date-part name="month"/><date-part name="day"/></date>"#
        for macro in [nil,Optional(rule)] {
            #expect(try order(items,macro:macro).citations[0].plainText() == "single, short, long, month, day")
        }
    }
    @Test func rangesCrossingErasRetainBothLabels() throws {
        let style = try CSLTests().style(#"<date variable="issued"><date-part name="year"/></date>"#)
        let result = try style.format(items:[item("a",[[-79],[79]])],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == "[79BC–79AD]")
    }
    @Test func sharedPreparationReachesAllBackendsAndBibliography() throws {
        let rule = #"<date variable="issued"><date-part name="year"/></date>"#
        let style = try CSLTests().style(rule,bibliography:rule)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item("a",[[-79]])])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"79BC").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("79BC"))
    }
}
