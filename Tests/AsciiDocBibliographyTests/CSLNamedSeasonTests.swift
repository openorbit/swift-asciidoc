// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Literal CSL season labels")
struct CSLNamedSeasonTests {
    let helper = CSLSeasonTests()
    func date(_ endpoints: [[Int]] = [[2000]], label: String = "Trinity") -> CSLValue {
        helper.date(endpoints,season:.string(label))
    }

    @Test func namedSeasonsUseTheMonthSlotWithoutLocaleTranslationOrNumericConversion() throws {
        let locale = #"<locale><terms><term name="season-01">Printemps</term><term name="season-01" form="short">Pr.</term></terms></locale>"#
        for form in ["long","short","numeric","numeric-leading-zeros"] {
            let rule = "<date variable=\"issued\" delimiter=\" \"><date-part name=\"month\" form=\"\(form)\"/><date-part name=\"year\"/></date>"
            #expect(try helper.result(date(),rule:rule,extra:locale).citations[0].plainText() == "[Trinity 2000]")
            #expect(try helper.result(date(label:"Spring"),rule:rule,extra:locale).citations[0].plainText() == "[Spring 2000]")
        }
        #expect(try helper.result(helper.date([[2000]],season:.string("1")),extra:locale).citations[0].plainText() == "[Printemps 2000]")
        let year = #"<date variable="issued" form="text" date-parts="year"/>"#
        #expect(try helper.result(date(),rule:year).citations[0].plainText() == "[2000]")
    }

    @Test func labelTextStaysLiteralInsideDatePartFontsAndAffixes() throws {
        let label = "Trinity <i>term</i> &amp; summer"
        let rule = #"<date variable="issued"><date-part name="month" font-style="italic" prefix="(" suffix=")"/></date>"#
        let output = try helper.result(date(label:label),rule:rule)
        #expect(HtmlInlineRenderer().render(output.citations[0],context:.init()) == "[(<em>Trinity &lt;i&gt;term&lt;/i&gt; &amp;amp; summer</em>)]")
        let short = #"<date variable="issued"><date-part name="month" form="short" strip-periods="true" text-case="uppercase"/></date>"#
        #expect(try helper.result(date(label:"Trin."),rule:short).citations[0].plainText() == "[TRIN]")
    }

    @Test func explicitDatesKeepPrecedenceAndInvalidSeasonShapesStillFail() throws {
        #expect(try helper.result(date([[2000,5]])).citations[0].plainText() == "[May 2000]")
        let literal: CSLValue = .object(["literal":.string("Summer term"),"season":.string("Trinity")])
        #expect(try helper.result(literal).citations[0].plainText() == "[Summer term]")
        let empty: CSLValue = .object(["literal":.string(""),"date-parts":.array([.array([.number(2000)])]),"season":.string("Trinity")])
        #expect(try helper.result(empty).citations[0].isEmpty)
        for value in [CSLValue.null,.bool(true),.array([]),.object([:]),.number(0),.number(5),.number(Decimal(string:"1.5")!),.string(""),.string("0"),.string("5")] {
            #expect(throws:CSLError.self) { try helper.result(helper.date([[2000]],season:value)) }
        }
    }

    @Test func finiteAndOpenRangesKeepTheirNamedSeasonsAndPrecision() throws {
        for (endpoints,expected) in [([[1999],[2001]],"Trinity 1999–Trinity 2001"),([[1999],[1999]],"Trinity 1999"),([[1999],[0]],"Trinity 1999–"),([[0],[1999]],"–Trinity 1999"),([[1999],[2000,6]],"Trinity 1999–June 2000")] {
            #expect(try helper.result(date(endpoints)).citations[0].plainText() == "[\(expected)]")
        }
        let month = #"<date variable="issued"><date-part name="month"/></date>"#
        #expect(try helper.result(date([[1999],[2001]]),rule:month).citations[0].plainText() == "[Trinity]")
        let custom = #"<date variable="issued" delimiter=" "><date-part name="month"/><date-part name="year" range-delimiter=" to "/></date>"#
        #expect(try helper.result(date([[1999],[0]]),rule:custom).citations[0].plainText() == "[Trinity 1999 to ]")
    }

    @Test(arguments:[false,true])
    func directAndMacroSortsDoNotInventMonthPositionsForNamedSeasons(_ descending: Bool) throws {
        let items = try [helper.item("custom",date()),helper.item("indexed",helper.date([[2000]],season:.number(1))),helper.item("year",helper.date([[2000]])),helper.item("month",helper.date([[2000,1]])),helper.item("earlier",date([[1999]],label:"Michaelmas"))]
        let original = items
        let expected = descending ? ["month","custom","indexed","year","earlier"] : ["earlier","custom","indexed","year","month"]
        for macro in [nil,Optional(#"<date variable="issued" form="text"/>"#)] {
            let selected = try CSLEmptySortKeyTests().style("issued",macro:macro,descending:descending)
            let output = try selected.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })])
            #expect(output.citations[0].plainText() == expected.joined(separator:", "))
            #expect(output.bibliography.map(\.id) == expected)
        }
        #expect(items == original)
    }

    @Test func sessionsAndEveryPublicationBackendRetainTheSourceLabel() throws {
        let source = try helper.item("a",date()), original = source.fields
        let selected = try CSLEnglishLabelTests().style(#"<date variable="issued" form="text"/>"#)
        var session = try CSLCitationSession(style:selected,items:[source],linkCitations:false)
        let added = try session.update(id:"first",citation:.init(items:[.init(id:"a")]))
        #expect(added.result.citations[0].plainText() == "Trinity 2000")
        #expect(added.result.bibliography[0].body.plainText() == "Trinity 2000")
        let document = try CSLBlockLayoutTests().document([source],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Trinity 2000"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Trinity 2000"))
        #expect(source.fields == original)
    }
}
