// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL selected date precision in compact ranges")
struct CSLSelectedDatePrecisionTests {
    let helper = CSLSeasonTests()
    let rule = #"<date variable="issued" delimiter=" "><date-part name="month" range-delimiter=" through "/><date-part name="year" range-delimiter=" / "/></date>"#

    @Test func unselectedDaysDoNotPreventSharedYearCompactionInEitherEndpointOrder() throws {
        let source = [[2000,5],[2000,6,2]], selected = [[2000,5],[2000,6]]
        for (original,projected,expected) in [(source,selected,"May through June 2000"),(Array(source.reversed()),Array(selected.reversed()),"June through May 2000")] {
            let output = try helper.result(helper.date(original),rule:rule)
            let reference = try helper.result(helper.date(projected),rule:rule)
            #expect(output.citations[0].plainText() == "["+expected+"]")
            #expect(output.citations == reference.citations)
            #expect(output.bibliography == reference.bibliography)
        }
        #expect(try helper.result(helper.date([[2000,5],[2001,6,2]]),rule:rule).citations[0].plainText() == "[May 2000 / June 2001]")
    }

    @Test func localizedSelectionsAndSeasonCodesUseOnlySelectedPrecision() throws {
        for (first,last) in [(5,6),(21,24),(13,22)] {
            let source = helper.date([[2000,first],[2000,last,2]])
            let projected = helper.date([[2000,first],[2000,last]])
            for call in [#"<date variable="issued" form="text" date-parts="year-month"/>"#,#"<date variable="issued" form="numeric" date-parts="year-month"/>"#] {
                #expect(try helper.result(source,rule:call).citations == helper.result(projected,rule:call).citations)
            }
        }
        let locale = #"<locale><date form="numeric" delimiter="-"><date-part name="year"/><date-part name="month" form="numeric-leading-zeros"/><date-part name="day" form="numeric-leading-zeros"/></date></locale>"#
        let call = #"<date variable="issued" form="numeric" date-parts="year-month"><date-part name="month" range-delimiter=" to "/></date>"#
        #expect(try helper.result(helper.date([[2000,5],[2000,6,2]]),rule:call,extra:locale).citations[0].plainText() == "[2000-05 to 06]")
    }

    @Test func selectedMissingFieldsAndFullDateRequestsRetainCompleteAvailableEndpoints() throws {
        #expect(try helper.result(helper.date([[2000],[2000,6,2]]),rule:rule).citations[0].plainText() == "[2000 through June 2000]")
        #expect(try helper.result(helper.date([[2000,5],[2000,6,2]])).citations[0].plainText() == "[May 2000–June 2, 2000]")
        let styled = #"<date variable="issued" delimiter=" " prefix="[" suffix="]"><date-part name="month" font-style="italic" prefix="(" suffix=")" range-delimiter=" &lt;to&gt; &amp; "/><date-part name="year" font-weight="bold"/></date>"#
        let output = try helper.result(helper.date([[2000,5],[2000,6,2]]),rule:styled)
        let reference = try helper.result(helper.date([[2000,5],[2000,6]]),rule:styled)
        #expect(output.citations == reference.citations)
        #expect(HtmlInlineRenderer().render(output.citations[0],context:.init()) == "[[(<em>May</em> &lt;to&gt; &amp; <em>June</em>) <strong>2000</strong>]]")
    }

    @Test func rawProjectionAndChronologicalKeysKeepTheOriginalEndpointPrecision() throws {
        let raw: CSLValue = .object(["raw":.string("2000-05/2000-06-02")])
        #expect(try helper.result(raw,rule:rule).citations[0].plainText() == "[May through June 2000]")
        let items = try [helper.item("a-later",helper.date([[2000,5],[2000,6,2]])),helper.item("z-earlier",helper.date([[2000,5],[2000,6,1]])),helper.item("single",helper.date([[2000,5]]))]
        let original = items
        for descending in [false,true] {
            for macro in [nil,Optional(rule)] {
                let expected: [String]
                if macro == nil { expected = descending ? ["a-later","z-earlier","single"] : ["single","z-earlier","a-later"] }
                else { expected = descending ? ["a-later","z-earlier","single"] : ["single","a-later","z-earlier"] }
                try CSLEmptySortKeyTests().check(items,style:CSLEmptySortKeyTests().style("issued",macro:macro,descending:descending),expected:expected)
            }
        }
        #expect(items == original)
    }

    @Test func sessionsAndAllPublicationBackendsCompactOnlyTheRequestedDateParts() throws {
        let source = try helper.item("a",helper.date([[2000,5],[2000,6,2]])), original = source.fields
        let body = rule.replacingOccurrences(of:" through ",with:" to ")
        let style = try CSLEnglishLabelTests().style(body)
        var session = try CSLCitationSession(style:style,items:[source],linkCitations:false)
        let added = try session.update(id:"first",citation:.init(items:[.init(id:"a")]))
        #expect(added.result.citations[0].plainText() == "May to June 2000")
        #expect(added.result.bibliography[0].body.plainText() == "May to June 2000")
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("May to June 2000"))
            #expect(!output.contains("May 2000 to June 2000"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("May to June 2000"))
        #expect(source.fields == original)
    }
}
