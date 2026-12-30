// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL sort macros containing only season components")
struct CSLSeasonOnlySortTests {
    let helper = CSLSeasonTests()
    let month = #"<date variable="issued"><date-part name="month"/></date>"#

    @Test func monthOnlyMacrosPutIgnoredSeasonsWithMissingKeysInBothDirections() throws {
        let empty = try [helper.item("a-spring",helper.date([[2000,21]])),helper.item("b-winter",helper.date([[2000,16]])),helper.item("c-index",helper.date([[2000]],season:.number(2))),helper.item("d-named",helper.date([[2000]],season:.string("Trinity"))),helper.item("e-year",helper.date([[2000]])),CSLEmptySortKeyTests().item("f-missing")]
        let items = try [helper.item("may",helper.date([[2000,5]]))]+empty+[helper.item("january",helper.date([[2000,1]]))]
        let original = items
        for descending in [false,true] {
            let expected = (descending ? ["may","january"] : ["january","may"])+empty.map(\.id)
            let style = try CSLEmptySortKeyTests().style("issued",macro:month,descending:descending)
            try CSLEmptySortKeyTests().check(items,style:style,expected:expected)
        }
        #expect(items == original)
    }

    @Test func seasonalDayComponentsAndOpenBoundsDoNotCreateArtificialKeys() throws {
        for code in [13,14,15,16,21,22,23,24] {
            #expect(CSLDateSort.key([[2000,code]],selected:[1]).isEmpty)
            #expect(CSLDateSort.key([[2000,code,5]],selected:[2]).isEmpty)
            #expect(CSLDateSort.key([[0],[2000,code]],selected:[1]).isEmpty)
            #expect(CSLDateSort.key([[2000,code],[0,0,0]],selected:[1]).isEmpty)
            #expect(!CSLDateSort.key([[2000,code]],selected:[0,1]).isEmpty)
        }
        #expect(!CSLDateSort.key([[0]],selected:[0]).isEmpty)
        #expect(!CSLDateSort.key([[0],[2000,5]],selected:[1]).isEmpty)
        #expect(!CSLDateSort.key([[2000,21],[2000,6]],selected:[1]).isEmpty)
        let items = try [helper.item("season",helper.date([[2000,21,5]])),helper.item("calendar",helper.date([[2000,5,2]])),helper.item("year",helper.date([[2000]]))]
        let day = #"<date variable="issued"><date-part name="day"/></date>"#
        for descending in [false,true] {
            try CSLEmptySortKeyTests().check(items,style:CSLEmptySortKeyTests().style("issued",macro:day,descending:descending),expected:["calendar","season","year"])
        }
    }

    @Test func missingSeasonKeysStayStableAndFullDatesRetainTheirYears() throws {
        let items = try [helper.item("winter",helper.date([[2000,24]])),helper.item("spring",helper.date([[2000,21]])),CSLEmptySortKeyTests().item("missing")]
        for descending in [false,true] {
            try CSLEmptySortKeyTests().check(items,style:CSLEmptySortKeyTests().style("issued",macro:month,descending:descending,secondary:false),expected:items.map(\.id))
        }
        let dated = try [helper.item("calendar",helper.date([[2000,1]])),helper.item("season",helper.date([[2000,21]])),helper.item("earlier",helper.date([[1999,24]]))]
        for macro in [nil,Optional(#"<date variable="issued" form="text"/>"#)] {
            try CSLEmptySortKeyTests().check(dated,style:CSLEmptySortKeyTests().style("issued",macro:macro),expected:["earlier","season","calendar"])
        }
    }

    @Test func ignoredSeasonPartsDoNotContaminateCompositeMacroKeys() throws {
        let records = [("season-z","Zulu",Optional(helper.date([[2000,21]]))),("missing-a","Alpha",nil),("season-b","Beta",Optional(helper.date([[2000]],season:.string("Trinity"))))]
        let items = try records.map { id,publisher,date in
            var fields: [String:CSLValue] = ["publisher":.string(publisher)]
            fields["issued"] = date
            return try CSLEmptySortKeyTests().item(id,fields)
        }
        let macro = "<group delimiter=\" \">\(month)<text variable=\"publisher\"/></group>"
        for descending in [false,true] {
            let expected = descending ? ["season-z","season-b","missing-a"] : ["missing-a","season-b","season-z"]
            try CSLEmptySortKeyTests().check(items,style:CSLEmptySortKeyTests().style("issued",macro:macro,descending:descending),expected:expected)
        }
    }

    @Test func sessionsAndPublicationBackendsKeepSeasonDisplayAndCalendarFirstOrder() throws {
        let items = try [helper.item("Season",helper.date([[2000,21]])),helper.item("Month",helper.date([[2000,5]]))], original = items
        let sort = #"<sort><key macro="month"/></sort>"#
        let body = #"<group delimiter=": "><text variable="title"/><date variable="issued" form="text"/></group>"#
        let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><macro name=\"month\">\(month)</macro><citation>\(sort)<layout delimiter=\"; \">\(body)</layout></citation><bibliography>\(sort)<layout>\(body)</layout></bibliography></style>")
        var session = try CSLCitationSession(style:style,items:items,linkCitations:false)
        let added = try session.update(id:"first",citation:.init(items:items.map { .init(id:$0.id) }))
        #expect(added.result.citations[0].plainText() == "Month: May 2000; Season: Spring 2000")
        #expect(added.result.bibliography.map(\.id) == ["Month","Season"])
        let document = try CSLBlockLayoutTests().document(items,style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            let calendar = try #require(output.range(of:"Month: May 2000"))
            let season = try #require(output.range(of:"Season: Spring 2000"))
            #expect(calendar.lowerBound < season.lowerBound)
        }
        let layout = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(layout.contains("Spring 2000") && layout.contains("May 2000"))
        #expect(items == original)
    }
}
