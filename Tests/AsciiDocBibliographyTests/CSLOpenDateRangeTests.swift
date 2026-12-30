// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL open date ranges")
struct CSLOpenDateRangeTests {
    func result(_ endpoints: [[Int]], rule: String = #"<date variable="issued" form="text"/>"#, season: CSLValue? = nil) throws -> CSLResult {
        let source = CSLSeasonTests().date(endpoints,season:season)
        let item = try CSLSeasonTests().item("a",source)
        let output = try CSLTests().style(rule,bibliography:rule).format(items:[item],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(item["issued"] == source)
        return output
    }
    @Test func openBoundariesKeepTheVisibleEndpointAndRangeMark() throws {
        #expect(try result([[1987],[0]]).citations[0].plainText() == "[1987–]")
        #expect(try result([[0],[1987]]).citations[0].plainText() == "[–1987]")
        #expect(try result([[2000,6,2],[0]]).citations[0].plainText() == "[June 2, 2000–]")
        #expect(try result([[0],[2000,6,2]]).citations[0].plainText() == "[–June 2, 2000]")
        #expect(try result([[-79],[0]]).citations[0].plainText() == "[79BC–]")
        #expect(try result([[2000],[0]],season:.number(4)).citations[0].plainText() == "[Winter 2000–]")
    }
    @Test func localizedNumericAndSelectedDatePartsRetainOpenRanges() throws {
        let numeric = #"<date variable="issued" form="numeric"/>"#
        #expect(try result([[2000,6,2],[0]],rule:numeric).citations[0].plainText() == "[06/02/2000–]")
        let month = #"<date variable="issued"><date-part name="month" range-delimiter="/"/></date>"#
        #expect(try result([[0],[2000,6]],rule:month).citations[0].plainText() == "[/June]")
        let year = #"<date variable="issued" form="text" date-parts="year"/>"#
        #expect(try result([[2000,6,2],[0]],rule:year).citations[0].plainText() == "[2000–]")
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"issued":.object(["date-parts":.array([.array([.string("2000")]),.array([.string("0")])])])])
        #expect(try CSLTests().style(year).format(items:[source],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "[2000–]")
    }
    @Test func boundaryAffixesAndLiteralCustomDelimitersStayScoped() throws {
        let rule = #"<date variable="issued" prefix="(" suffix=")"><date-part name="year" prefix="Y" suffix="!" range-delimiter=" / "/></date>"#
        #expect(try result([[2000],[0]],rule:rule).citations[0].plainText() == "[(Y2000 / )]")
        #expect(try result([[0],[2000]],rule:rule).citations[0].plainText() == "[( / 2000!)]")
        let styled = #"<date variable="issued"><date-part name="year" font-style="italic" range-delimiter=" to &lt;end&gt;&amp;"/></date>"#
        let output = try result([[2000],[0]],rule:styled)
        #expect(HtmlInlineRenderer().render(output.citations[0],context:.init()) == "[<em>2000</em> to &lt;end&gt;&amp;]")
    }
    @Test func entirelyUnknownOrUnrenderedRangesDoNotEmitNakedDelimiters() throws {
        let rule = #"<text value="Keep"/><group prefix="(" suffix=")"><text value="in "/><date variable="issued"><date-part name="month"/></date></group>"#
        #expect(try result([[2000],[0]],rule:rule).citations[0].plainText() == "[Keep]")
        #expect(try result([[0],[0]],rule:rule).citations[0].plainText() == "[Keep]")
        #expect(try result([[0]]).citations[0].plainText() == "[0]")
        #expect(throws:CSLError.self) { try result([[2000],[]]) }
    }
    @Test(arguments:[false,true])
    func directAndMacroSortsTreatOpenBoundsAsUnbounded(_ descending: Bool) throws {
        let dates = [("open-start",[[0],[2001]]),("ancient",[[Int.min]]),("single",[[2000]]),("closed",[[2000],[2005]]),("ongoing",[[2000],[0]]),("future",[[Int.max]]),("unknown",[[0],[0]])]
        let items = try dates.reversed().map { try CSLEraDateTests().item($0.0,$0.1) }
        let expected = descending ? ["future","ongoing","closed","single","ancient","open-start","unknown"] : ["open-start","ancient","single","closed","ongoing","future","unknown"]
        for macro in [nil,Optional(#"<date variable="issued"><date-part name="year"/></date>"#)] {
            let style = try CSLEmptySortKeyTests().style("issued",macro:macro,descending:descending)
            let output = try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })])
            #expect(output.citations[0].plainText() == expected.joined(separator:", "))
            #expect(output.bibliography.map(\.id) == expected)
        }
    }
    @Test func sharedPreparationReachesCitationsBibliographiesAndAllBackends() throws {
        let rule = #"<date variable="issued" form="text"/>"#
        let style = try CSLTests().style(rule,bibliography:rule)
        let item = try CSLEraDateTests().item("a",[[1987],[0]])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"1987–").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("1987–"))
    }
}
