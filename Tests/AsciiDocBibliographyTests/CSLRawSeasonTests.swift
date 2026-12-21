// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Raw EDTF seasonal dates")
struct CSLRawSeasonTests {
    let rule = #"<date variable="issued" form="text"/>"#
    func result(_ raw: String, extra: [String:CSLValue] = [:], rule: String? = nil, locale: String = "") throws -> CSLResult {
        let body = rule ?? self.rule
        return try CSLTests().style(body,bibliography:body,extra:locale).format(items:[CSLRawDateTests().item(raw,extra:extra)],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test(arguments:[(21,"Spring"),(22,"Summer"),(23,"Autumn"),(24,"Winter")])
    func seasonCodesUseLocalizedTermsAndRetainSource(_ example: (Int,String)) throws {
        let raw = "2024-\(example.0)", source = try CSLRawDateTests().item("2024-\(example.0)")
        #expect(CSLRawDate.parts(raw) == [[2024,example.0]])
        #expect(try result(raw).citations[0].plainText() == "[\(example.1) 2024]")
        #expect(try result(raw).bibliography[0].body.plainText() == "\(example.1) 2024")
        #expect(try CSLRawDate.project(source)["issued"]?.object?["raw"] == .string(raw))
        #expect(source["issued"]?.object?["date-parts"] == nil)
        let numeric = #"<date variable="issued"><date-part name="month" form="numeric"/></date>"#
        #expect(try result(raw,rule:numeric).citations[0].plainText() == "[\(example.1)]")
    }
    @Test(arguments:[("2024-21/2024-24",[[2024,21],[2024,24]]),("2024-21/..",[[2024,21],[0]]),("../2024-24",[[0],[2024,24]])])
    func closedAndOpenSeasonalIntervalsMatchStructuredRanges(_ example: (String,[[Int]])) throws {
        let actual = try result(example.0)
        let expected = try CSLOpenDateRangeTests().result(example.1)
        #expect(actual.citations == expected.citations)
        #expect(actual.bibliography[0].body == expected.bibliography[0].body)
    }
    @Test func qualificationsFallbackMetadataAndLocaleOverridesUseExistingRules() throws {
        let qualified = #"<choose><if is-uncertain-date="issued"><text term="circa" suffix=" "/></if></choose>"# + rule
        #expect(try result("2024-21~",rule:qualified).citations[0].plainText() == "[circa Spring 2024]")
        #expect(try result("2024-21",extra:["season":.number(4)]).citations[0].plainText() == "[Spring 2024]")
        let locale = #"<locale><terms><term name="season-01">Printemps</term></terms></locale>"#
        #expect(try result("2024-21",locale:locale).citations[0].plainText() == "[Printemps 2024]")
    }
    @Test(arguments:["2024-13","2024-16","2024-20","2024-25","2024-21-01","2024-24-31","2024-2","2024-21?/2025-22"])
    func invalidAndUnsupportedSeasonalFormsAreNotGuessed(_ raw: String) throws {
        let source = try CSLRawDateTests().item(raw)
        #expect(try CSLRawDate.project(source) == source)
        #expect(try result(raw).citations[0].plainText() == "[\(raw)]")
    }
    @Test func sortingDoesNotInventCalendarMonthsForSeasons() throws {
        let source = try [("z-spring","2024-21"),("a-winter","2024-24"),("earlier","2023-24")].map { id,raw in
            try CSLEmptySortKeyTests().item(id,CSLRawDateTests().item(raw,id:id).fields)
        }
        for macro in [nil,Optional(#"<date variable="issued"><date-part name="year"/><date-part name="month"/></date>"#)] {
            let result = try CSLEmptySortKeyTests().style("issued",macro:macro).format(items:source,citations:[.init(items:source.map { .init(id:$0.id) })])
            #expect(result.bibliography.map(\.id) == ["earlier","a-winter","z-spring"])
        }
    }
    @Test func rawSeasonsReachAllPublicationBackends() throws {
        let document = try CSLBlockLayoutTests().document([CSLRawDateTests().item("2024-21")],style:CSLTests().style(rule,bibliography:rule))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Spring 2024"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Spring 2024"))
    }
}
