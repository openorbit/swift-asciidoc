// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Padded CSL open date boundaries")
struct CSLPaddedOpenDateRangeTests {
    let helper = CSLOpenDateRangeTests()
    let boundaries = [[0],[0,0],[0,0,0]]

    @Test func zeroPaddingKeepsTheExistingOpenRangeRenderingAndPartSelection() throws {
        for boundary in boundaries {
            for rule in [#"<date variable="issued" form="text"/>"#,#"<date variable="issued" form="numeric"/>"#,#"<date variable="issued"><date-part name="month" range-delimiter=" / "/></date>"#] {
                for openStart in [false,true] {
                    let endpoints = openStart ? [boundary,[2000,6,2]] : [[2000,6,2],boundary]
                    let canonical = openStart ? [[0],[2000,6,2]] : [[2000,6,2],[0]]
                    let output = try helper.result(endpoints,rule:rule), expected = try helper.result(canonical,rule:rule)
                    #expect(output.citations == expected.citations)
                    #expect(output.bibliography == expected.bibliography)
                }
            }
        }
    }

    @Test func stringZeroPaddingAndLegacyTrailingEmptyFieldsRetainTheirSource() throws {
        let issued: CSLValue = .object(["date-parts":.array([.array([.string("2000"),.string("6"),.string("2")]),.array([.string("00"),.number(0),.string("0")])])])
        let source = try CSLSeasonTests().item("a",issued), original = source.fields
        let selected = try CSLEnglishLabelTests().style(#"<date variable="issued" form="text"/>"#)
        #expect(try selected.format(items:[source],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "June 2, 2000–")
        #expect(source.fields == original)
        let legacy: CSLValue = .object(["date-parts":.array([.array([.number(2000),.string(""),.string("")]),.array([.number(0),.string("")])]),"season":.string("Trinity")])
        #expect(try CSLSeasonTests().result(legacy).citations[0].plainText() == "[Trinity 2000–]")
    }

    @Test func entirelyUnknownRangesStayEmptyAndStandaloneYearZeroStaysFinite() throws {
        for first in boundaries {
            for last in boundaries {
                #expect(try helper.result([first,last]).citations[0].isEmpty)
                #expect(CSLDateSort.key([first,last]).isEmpty)
            }
            #expect(!CSLDateSort.isOpen(first,endpointCount:1))
        }
        #expect(try helper.result([[0]]).citations[0].plainText() == "[0]")
        #expect(!CSLDateSort.key([[0]]).isEmpty)
        #expect(throws:CSLError.self) { try helper.result([[0,0]]) }
    }

    @Test func nonzeroAndMalformedComponentsCannotMasqueradeAsOpenBounds() throws {
        for parts in [[],[0,1],[0,0,1],[1,0,0],[-1,0],[0,0,0,0]] {
            #expect(!CSLDateSort.isOpen(parts,endpointCount:2))
        }
        #expect(try helper.result([[0,1],[2000]]).citations[0].plainText() == "[January 0–2000]")
        for invalid in [CSLValue.null,.bool(false),.number(Decimal(string:"0.5")!),.string("unknown"),.array([]),.object([:])] {
            let source = try CSLSeasonTests().item("a",.object(["date-parts":.array([.array([.number(2000)]),.array([.number(0),invalid])])]))
            for macro in [nil,Optional(#"<date variable="issued"><date-part name="year"/></date>"#)] {
                let selected = try CSLEmptySortKeyTests().style("issued",macro:macro)
                #expect(throws:CSLError.self) { try selected.format(items:[source],citations:[.init(items:[.init(id:"a")])]) }
            }
            #expect(throws:CSLError.self) { try CSLEnglishLabelTests().style(#"<date variable="issued" form="text"/>"#).format(items:[source],citations:[.init(items:[.init(id:"a")])]) }
        }
        for invalid in [[CSLValue.number(2000),.string(""),.number(1)],[.string(""),.string("")]] {
            #expect(CSLDateContent.components(.array(invalid)) == nil)
        }
    }

    @Test(arguments:[false,true])
    func directAndMacroSortsAgreeOnPaddedUnboundedKeys(_ descending: Bool) throws {
        let dates = [("ongoing3",[[2000],[0,0,0]]),("openstart2",[[0,0],[1999]]),("single",[[2000]]),("unknown",[[0,0],[0,0,0]]),("ongoing2",[[2000],[0,0]]),("closed",[[2000],[2005]]),("openstart3",[[0,0,0],[1999]])]
        let items = try dates.map { try CSLEraDateTests().item($0.0,$0.1) }, original = try JSONEncoder().encode(items)
        let expected = descending ? ["ongoing2","ongoing3","closed","single","openstart2","openstart3","unknown"] : ["openstart2","openstart3","single","closed","ongoing2","ongoing3","unknown"]
        for macro in [nil,Optional(#"<date variable="issued" form="text"/>"#)] {
            let selected = try CSLEmptySortKeyTests().style("issued",macro:macro,descending:descending)
            let output = try selected.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })])
            #expect(output.citations[0].plainText() == expected.joined(separator:", "))
            #expect(output.bibliography.map(\.id) == expected)
        }
        #expect(try JSONDecoder().decode([CSLItem].self,from:original) == items)
    }

    @Test func sessionsAndEveryPublicationBackendKeepPaddedNamedSeasonRanges() throws {
        let source = try CSLSeasonTests().item("a",CSLSeasonTests().date([[1999],[0,0,0]],season:.string("Trinity"))), original = source.fields
        let selected = try CSLEnglishLabelTests().style(#"<date variable="issued" form="text"/>"#)
        var session = try CSLCitationSession(style:selected,items:[source],linkCitations:false)
        let added = try session.update(id:"first",citation:.init(items:[.init(id:"a")]))
        #expect(added.result.citations[0].plainText() == "Trinity 1999–")
        let document = try CSLBlockLayoutTests().document([source],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Trinity 1999–"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Trinity 1999–"))
        #expect(source.fields == original)
    }
}
