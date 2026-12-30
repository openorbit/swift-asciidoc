// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL date ranges with shared selected parts")
struct CSLProjectedDateRangeTests {
    let helper = CSLSeasonTests()
    let year = #"<date variable="issued"><date-part name="year" range-delimiter=" / "/></date>"#

    @Test func hiddenPrecisionDoesNotRepeatSharedExplicitPartsInEitherEndpointOrder() throws {
        let cases: [([[Int]],String,String)] = [
            ([[2000],[2000,5]],year,"2000"),
            ([[2000],[2000,5,2]],year,"2000"),
            ([[2000,5],[2000,5,2]],#"<date variable="issued" delimiter=" "><date-part name="month"/><date-part name="year"/></date>"#,"May 2000"),
            ([[2000,5],[2001,5,2]],#"<date variable="issued"><date-part name="month"/></date>"#,"May"),
            ([[2000],[2000,21]],year,"2000")
        ]
        for (endpoints,rule,expected) in cases {
            for values in [endpoints,Array(endpoints.reversed())] {
                let output = try helper.result(helper.date(values),rule:rule)
                #expect(output.citations[0].plainText() == "["+expected+"]")
                #expect(output.bibliography[0].body.plainText() == expected)
            }
        }
        #expect(try helper.result(helper.date([[2000],[2001,5]]),rule:year).citations[0].plainText() == "[2000 / 2001]")
    }

    @Test func localizedSelectionsAndPartFormattingKeepTheirSingleVisibleCopy() throws {
        #expect(try helper.result(helper.date([[2000],[2000,5]]),rule:#"<date variable="issued" form="text" date-parts="year"/>"#).citations[0].plainText() == "[2000]")
        #expect(try helper.result(helper.date([[2000,5],[2000,5,2]]),rule:#"<date variable="issued" form="text" date-parts="year-month"/>"#).citations[0].plainText() == "[May 2000]")
        let locale = #"<locale><date form="numeric" delimiter="-"><date-part name="year"/><date-part name="month" form="numeric-leading-zeros"/><date-part name="day" form="numeric-leading-zeros"/></date></locale>"#
        #expect(try helper.result(helper.date([[2000,5],[2000,5,2]]),rule:#"<date variable="issued" form="numeric" date-parts="year-month"/>"#,extra:locale).citations[0].plainText() == "[2000-05]")
        let styled = #"<date variable="issued" prefix="(" suffix=")"><date-part name="year" font-weight="bold" prefix="Y" suffix="!" range-delimiter=" / "/></date>"#
        let output = try helper.result(helper.date([[2000],[2000,5]]),rule:styled)
        #expect(HtmlInlineRenderer().render(output.citations[0],context:.init()) == "[(Y<strong>2000</strong>!)]")
    }

    @Test func rawProjectionAndTrailingEmptyFieldsPreserveTheOriginalRange() throws {
        let values: [CSLValue] = [
            .object(["raw":.string("2000/2000-05")]),
            .object(["date-parts":.array([.array([.number(2000),.string(""),.string("")]),.array([.string("2000"),.number(5)])])])
        ]
        let style = try CSLEnglishLabelTests().style(year)
        for value in values {
            let item = try helper.item("a",value), original = item.fields
            let result = try style.format(items:[item],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
            #expect(result.citations[0].plainText() == "2000")
            #expect(item.fields == original)
        }
    }

    @Test func projectedDisplayDoesNotRemoveRangesFromChronologicalSortKeys() throws {
        let items = try [helper.item("later",helper.date([[2000],[2000,6]])),helper.item("earlier",helper.date([[2000],[2000,5]])),helper.item("single",helper.date([[2000]]))]
        let original = items
        for descending in [false,true] {
            for macro in [nil,Optional(year)] {
                let style = try CSLEmptySortKeyTests().style("issued",macro:macro,descending:descending)
                let result = try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })],linkCitations:false)
                // Projected range keys tie on years and use the title key;
                // direct keys retain the endpoints' differing months.
                let expected = macro == nil && descending ? ["later","earlier","single"] : descending ? ["earlier","later","single"] : ["single","earlier","later"]
                #expect(result.bibliography.map(\.id) == expected)
                #expect(result.citations[0].plainText() == expected.joined(separator:", "))
            }
        }
        #expect(items == original)
    }

    @Test func sessionsAndAllPublicationBackendsEmitSharedSelectedPartsOnce() throws {
        let source = try helper.item("a",helper.date([[2000],[2000,5]])), original = source.fields
        let style = try CSLEnglishLabelTests().style(year)
        var session = try CSLCitationSession(style:style,items:[source],linkCitations:false)
        let added = try session.update(id:"first",citation:.init(items:[.init(id:"a")]))
        #expect(added.result.citations[0].plainText() == "2000")
        #expect(added.result.bibliography[0].body.plainText() == "2000")
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("2000"))
            #expect(!output.contains("2000 / 2000"))
        }
        let layout = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(layout.contains("2000") && !layout.contains("2000 / 2000"))
        #expect(source.fields == original)
    }
}
