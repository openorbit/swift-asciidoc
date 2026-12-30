// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL empty partial-date output")
struct CSLPartialDateTests {
    let month = #"<date variable="issued" prefix="{" suffix="}"><date-part name="month"/></date>"#
    func item(_ date: CSLValue?) throws -> CSLItem {
        var fields: [String:CSLValue] = ["id":.string("a"),"type":.string("book")]
        fields["issued"] = date
        return try .init(fields:fields)
    }
    func result(_ date: CSLValue?, rule: String? = nil, extra: String = "") throws -> CSLResult {
        let rule = rule ?? month
        let body = "<text value=\"Keep\"/><group prefix=\"(\" suffix=\")\" delimiter=\" \"><text value=\"in\"/>\(rule)</group>"
        let source = try item(date)
        let output = try CSLTests().style(body,bibliography:body,extra:extra).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(source["issued"] == date)
        return output
    }
    @Test func missingAndUnrenderedPartsSuppressTheWholeDescriptiveGroup() throws {
        for date in [nil,Optional(CSLSeasonTests().date([[2000]])),Optional(CSLSeasonTests().date([[1999],[2001]])),Optional(.object(["literal":.string("")]))] {
            let output = try result(date)
            #expect(output.citations[0].plainText() == "[Keep]")
            #expect(output.bibliography[0].body.plainText() == "Keep")
        }
        let day = #"<date variable="issued"><date-part name="day" prefix="!" suffix="!"/></date>"#
        #expect(try result(CSLSeasonTests().date([[2000,6]]),rule:day).citations[0].plainText() == "[Keep]")
    }
    @Test func availablePartsAndOtherVariablesKeepGroupsVisible() throws {
        #expect(try result(CSLSeasonTests().date([[2000,6]])).citations[0].plainText() == "[Keep(in {June})]")
        #expect(try result(CSLSeasonTests().date([[1999],[2000,6]])).citations[0].plainText() == "[Keep(in {June})]")
        let year = #"<date variable="issued"><date-part name="year"/></date>"#
        #expect(try result(CSLSeasonTests().date([[2000]]),rule:year).citations[0].plainText() == "[Keep(in 2000)]")
        let other = month + #"<text variable="type"/>"#
        #expect(try result(CSLSeasonTests().date([[2000]]),rule:other).citations[0].plainText() == "[Keep(in book)]")
        #expect(try result(.object(["literal":.string("undated")])).citations[0].plainText() == "[Keep(in {undated})]")
    }
    @Test func emptyLocalizedMonthAndSeasonTermsDoNotLeaveAffixes() throws {
        let locale = #"<locale><terms><term name="month-06"></term><term name="season-01"></term></terms></locale>"#
        for date in [CSLSeasonTests().date([[2000,6]]),CSLSeasonTests().date([[2000,21]])] {
            #expect(try result(date,extra:locale).citations[0].plainText() == "[Keep]")
        }
    }
    @Test func nestedMacrosAndLocalizedDateTemplatesPreserveSuppression() throws {
        let macro = "<macro name=\"partial\"><group prefix=\"!\" suffix=\"!\">\(month)</group></macro>"
        #expect(try result(CSLSeasonTests().date([[2000]]),rule:#"<text macro="partial"/>"#,extra:macro).citations[0].plainText() == "[Keep]")
        let locale = #"<locale><date form="text"><date-part name="day" prefix="!" suffix="!"/></date></locale>"#
        #expect(try result(CSLSeasonTests().date([[2000,6]]),rule:#"<date variable="issued" form="text"/>"#,extra:locale).citations[0].plainText() == "[Keep]")
    }
    @Test func sourcePresenceConditionsDoNotDependOnDisplayPrecision() throws {
        let rule = #"<choose><if variable="issued"><text value="source"/></if></choose>"# + "<group><text value=\"UNWANTED\"/>" + month + "</group>"
        let style = try CSLTests().style(rule)
        let output = try style.format(items:[item(CSLSeasonTests().date([[2000]]))],citations:[.init(items:[.init(id:"a")])])
        #expect(output.citations[0].plainText() == "[source]")
    }
    @Test(arguments:[false,true])
    func macrosWithoutAnyRenderedDatePartHaveMissingSortKeys(_ descending: Bool) throws {
        let items = try [CSLEraDateTests().item("year-only",[[1999]]),CSLEraDateTests().item("may",[[2000,5]]),CSLEraDateTests().item("january",[[2000,1]])]
        let style = try CSLEmptySortKeyTests().style("issued",macro:month,descending:descending)
        let output = try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })])
        let expected = (descending ? ["may","january"] : ["january","may"])+["year-only"]
        #expect(output.citations[0].plainText() == expected.joined(separator:", "))
        #expect(output.bibliography.map(\.id) == expected)
        let direct = try CSLEmptySortKeyTests().style("issued")
        #expect(try direct.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })]).citations[0].plainText() == "year-only, january, may")
    }
    @Test func datePartsThatProduceMarginLabelsStillCountAsPresent() throws {
        let bibliography = #"<group><text value="Body"/><date variable="issued"><date-part name="month" display="left-margin"/></date></group>"#
        let style = try CSLTests().style(#"<text value="Keep"/>"#,bibliography:bibliography)
        let output = try style.format(items:[item(CSLSeasonTests().date([[2000,6]]))],citations:[.init(items:[.init(id:"a")])])
        #expect(output.bibliography[0].label.plainText() == "June")
        #expect(output.bibliography[0].body.plainText() == "Body")
    }
    @Test func sharedPreparationDoesNotEmitDescriptiveArtifactsInAnyBackend() throws {
        let rule = #"<text value="Keep"/><group prefix="(" suffix=")"><text value="UNWANTED"/><date variable="issued"><date-part name="month"/></date></group>"#
        let style = try CSLTests().style(rule,bibliography:rule)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item(CSLSeasonTests().date([[2000]]))])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"Keep").count >= 3)
            #expect(!rendered.contains("UNWANTED"))
        }
        let layout = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(layout.contains("Keep"))
        #expect(!layout.contains("UNWANTED"))
    }
}
