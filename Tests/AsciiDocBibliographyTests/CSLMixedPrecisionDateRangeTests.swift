// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL mixed-precision date range delimiters")
struct CSLMixedPrecisionDateRangeTests {
    let helper = CSLSeasonTests()
    let rule = #"<date variable="issued" delimiter="-"><date-part name="year" range-delimiter=" / "/><date-part name="month" form="numeric" range-delimiter=" through "/><date-part name="day" range-delimiter=" to "/></date>"#

    @Test func largestDifferingPartSelectsTheDelimiterInEitherPrecisionOrder() throws {
        let cases: [([[Int]],String)] = [
            ([[2000],[2001,5]],"2000 / 2001-5"),
            ([[2001,5],[2000]],"2001-5 / 2000"),
            ([[2000],[2000,5]],"2000 through 2000-5"),
            ([[2000,5],[2000]],"2000-5 through 2000"),
            ([[2000,5],[2000,5,2]],"2000-5 to 2000-5-2"),
            ([[2000,5,2],[2000,5]],"2000-5-2 to 2000-5"),
            ([[2000],[2000,5,2]],"2000 through 2000-5-2"),
            ([[2000,5],[2001,6,2]],"2000-5 / 2001-6-2")
        ]
        for (endpoints,expected) in cases {
            let result = try helper.result(helper.date(endpoints),rule:rule)
            #expect(result.citations[0].plainText() == "["+expected+"]")
            #expect(result.bibliography[0].body.plainText() == expected)
        }
    }

    @Test func localizedTemplatesAndOverridesUseTheSameDelimiterSelection() throws {
        let locale = #"<locale><date form="numeric" delimiter="-"><date-part name="year" range-delimiter=" / "/><date-part name="month" form="numeric" range-delimiter=" through "/><date-part name="day" range-delimiter=" to "/></date></locale>"#
        let call = #"<date variable="issued" form="numeric"><date-part name="month" range-delimiter=" via "/></date>"#
        #expect(try helper.result(helper.date([[2000],[2000,5]]),rule:call,extra:locale).citations[0].plainText() == "[2000 via 2000-5]")
        #expect(try helper.result(helper.date([[2000],[2001,5]]),rule:call,extra:locale).citations[0].plainText() == "[2000 / 2001-5]")
        let reversed = #"<locale><date form="text" delimiter=" "><date-part name="day" range-delimiter=" to "/><date-part name="month" range-delimiter=" through "/><date-part name="year" range-delimiter=" / "/></date></locale>"#
        #expect(try helper.result(helper.date([[2000],[2001,5]]),extra:reversed).citations[0].plainText() == "[2000 / May 2001]")
    }

    @Test func literalEmptyAndDefaultDelimitersPreservePartFontsAndPartialOutput() throws {
        let styled = #"<date variable="issued" delimiter=" " prefix="(" suffix=")"><date-part name="year" font-weight="bold" range-delimiter=" / "/><date-part name="month" font-style="italic" range-delimiter=" &lt;to&gt; &amp; "/></date>"#
        let result = try helper.result(helper.date([[2000],[2000,5]]),rule:styled)
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()) == "[(<strong>2000</strong> &lt;to&gt; &amp; <strong>2000</strong> <em>May</em>)]")
        let empty = #"<date variable="issued" delimiter=" "><date-part name="year"/><date-part name="month" range-delimiter=""/></date>"#
        #expect(try helper.result(helper.date([[2000],[2000,5]]),rule:empty).citations[0].plainText() == "[20002000 May]")
        let month = #"<date variable="issued" prefix="(" suffix=")"><date-part name="month" range-delimiter=" through "/></date>"#
        #expect(try helper.result(helper.date([[2000],[2000,5]]),rule:month).citations[0].plainText() == "[(May)]")
        #expect(try helper.result(helper.date([[2000],[2001,5]])).citations[0].plainText() == "[2000–May 2001]")
    }

    @Test func rawProjectionAndChronologicalSortKeysStayIndependentOfDelimiters() throws {
        let raw: CSLValue = .object(["raw":.string("2000/2001-05")])
        #expect(try helper.result(raw,rule:rule).citations[0].plainText() == "[2000 / 2001-5]")
        let items = try [helper.item("later",helper.date([[2000],[2001,5]])),helper.item("earlier",helper.date([[2000],[2001]])),helper.item("single",helper.date([[2000]]))]
        let original = items
        for descending in [false,true] {
            let expected = descending ? ["later","earlier","single"] : ["single","earlier","later"]
            for macro in [nil,Optional(rule)] {
                let selected = try CSLEmptySortKeyTests().style("issued",macro:macro,descending:descending)
                let output = try selected.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })],linkCitations:false)
                #expect(output.citations[0].plainText() == expected.joined(separator:", "))
                #expect(output.bibliography.map(\.id) == expected)
            }
        }
        #expect(items == original)
    }

    @Test func sessionsAndAllPublicationBackendsShareMixedPrecisionDelimiters() throws {
        let source = try helper.item("a",helper.date([[2000],[2001,5]])), original = source.fields
        let style = try CSLEnglishLabelTests().style(rule)
        var session = try CSLCitationSession(style:style,items:[source],linkCitations:false)
        let added = try session.update(id:"first",citation:.init(items:[.init(id:"a")]))
        #expect(added.result.citations[0].plainText() == "2000 / 2001-5")
        #expect(added.result.bibliography[0].body.plainText() == "2000 / 2001-5")
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("2000 / 2001-5"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("2000 / 2001-5"))
        #expect(source.fields == original)
    }
}
