// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL seasonal dates")
struct CSLSeasonTests {
    func date(_ endpoints: [[Int]], season: CSLValue? = nil) -> CSLValue {
        var fields: [String:CSLValue] = ["date-parts":.array(endpoints.map { .array($0.map { .number(Decimal($0)) }) })]
        fields["season"] = season
        return .object(fields)
    }
    func item(_ id: String, _ date: CSLValue) throws -> CSLItem {
        try .init(fields:["id":.string(id),"type":.string("book"),"title":.string(id),"issued":date])
    }
    func result(_ date: CSLValue, rule: String = #"<date variable="issued" form="text"/>"#, extra: String = "") throws -> CSLResult {
        let source = try item("a",date)
        let result = try CSLTests().style(rule,bibliography:rule,extra:extra).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(source["issued"] == date)
        return result
    }
    @Test(arguments:[(1,"Spring"),(2,"Summer"),(3,"Autumn"),(4,"Winter")])
    func allSeasonsShareExplicitLegacyAndEDTFRepresentations(_ example: (Int,String)) throws {
        let values = [date([[2000]],season:.number(Decimal(example.0))),date([[2000]],season:.string(String(example.0))),date([[2000,12+example.0]]),date([[2000,20+example.0]])]
        for value in values {
            #expect(try result(value).citations[0].plainText() == "[\(example.1) 2000]")
            #expect(try result(value,rule:#"<group prefix="(" suffix=")"><date variable="issued"><date-part name="month"/><date-part name="day" prefix=" "/></date></group>"#).citations[0].plainText() == "[(\(example.1))]")
        }
    }
    @Test func monthFormsUseSeasonTermsAndShortFormFallback() throws {
        let locale = #"<locale><terms><term name="season-01">Printemps</term><term name="season-01" form="short">Pr.</term></terms></locale>"#
        for monthForm in ["long","short","numeric","numeric-leading-zeros"] {
            let rule = "<date variable=\"issued\" delimiter=\" \"><date-part name=\"month\" form=\"\(monthForm)\"/><date-part name=\"year\"/></date>"
            let expected = monthForm == "short" ? "Pr." : "Printemps"
            for value in [date([[2000]],season:.number(1)),date([[2000,13]]),date([[2000,21]])] {
                #expect(try result(value,rule:rule,extra:locale).citations[0].plainText() == "[\(expected) 2000]")
            }
        }
        #expect(try result(date([[2000,24]]),rule:#"<date variable="issued"><date-part name="month" form="short"/></date>"#).citations[0].plainText() == "[Winter]")
    }
    @Test func realMonthsAndLiteralDatesTakePrecedence() throws {
        #expect(try result(date([[2000,5]],season:.number(3))).citations[0].plainText() == "[May 2000]")
        let literal: CSLValue = .object(["literal":.string("Summer term"),"season":.number(2)])
        #expect(try result(literal).citations[0].plainText() == "[Summer term]")
    }
    @Test func seasonRangesCollapseAndNormalizeEquivalentEncodings() throws {
        #expect(try result(date([[1999,21],[2001,22]])).citations[0].plainText() == "[Spring 1999–Summer 2001]")
        #expect(try result(date([[1999,22],[1999,21]])).citations[0].plainText() == "[Summer–Spring 1999]")
        #expect(try result(date([[1999,13],[1999,21]])).citations[0].plainText() == "[Spring 1999]")
        #expect(try result(date([[1999],[2001]],season:.number(4))).citations[0].plainText() == "[Winter 1999–Winter 2001]")
        let rule = #"<date variable="issued"><date-part name="month" range-delimiter=" to " suffix=" "/><date-part name="year"/></date>"#
        #expect(try result(date([[1999,21],[1999,24]]),rule:rule).citations[0].plainText() == "[Spring to Winter 1999]")
    }
    @Test func localizedTermsRemainLiteralAndKeepMonthFormatting() throws {
        let locale = #"<locale><terms><term name="season-01">&lt;i&gt;S&amp;</term></terms></locale>"#
        let rule = #"<date variable="issued"><date-part name="month" font-style="italic" prefix="(" suffix=")"/></date>"#
        let output = try result(date([[2000,21]]),rule:rule,extra:locale)
        #expect(HtmlInlineRenderer().render(output.citations[0],context:.init()) == "[(<em>&lt;i&gt;S&amp;</em>)]")
    }
    @Test(arguments:[false,true])
    func seasonsAreIgnoredByDirectAndMacroSorting(_ descending: Bool) throws {
        let items = try [item("spring",date([[2000,21]])),item("winter",date([[2000,16]])),item("fallback",date([[2000]],season:.number(2))),item("year",date([[2000]])),item("calendar",date([[2000,1]]))]
        let macro = #"<date variable="issued" form="text"/>"#
        let order = descending ? ["calendar","fallback","spring","winter","year"] : ["fallback","spring","winter","year","calendar"]
        for definition in [nil,Optional(macro)] {
            let style = try CSLEmptySortKeyTests().style("issued",macro:definition,descending:descending)
            let output = try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })])
            #expect(output.citations[0].plainText() == order.joined(separator:", "))
            #expect(output.bibliography.map(\.id) == order)
        }
    }
    @Test func invalidFallbackSeasonsAndUnknownMonthCodesFailExplicitly() throws {
        for season in [CSLValue.number(0),.number(5),.number(Decimal(string:"1.5")!),.bool(true),.string("Spring")] {
            #expect(throws:CSLError.self) { try result(date([[2000]],season:season)) }
        }
        for month in [0,17,20,25] {
            #expect(throws:CSLError.self) { try result(date([[2000,month]])) }
        }
    }
    @Test func sharedPreparationReachesCitationsBibliographiesAndAllBackends() throws {
        let rule = #"<date variable="issued" form="text"/>"#
        let style = try CSLTests().style(rule,bibliography:rule)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item("a",date([[1999,23]]))])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"Autumn 1999").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Autumn 1999"))
    }
}
