// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL empty structured dates")
struct CSLEmptyDateTests {
    let helper = CSLPartialDateTests()
    let empty: CSLValue = .object(["date-parts":.array([])])
    @Test func emptyRepresentationsSuppressDatesAndTheirDescriptiveGroups() throws {
        let dates: [CSLValue] = [empty,.object([:]),.object(["date-parts":.array([]),"raw":.string("")]),.object(["date-parts":.array([]),"circa":.bool(true)])]
        for date in dates {
            for rule in [#"<date variable="issued" prefix="(" suffix=")"><date-part name="year"/></date>"#,#"<date variable="issued" form="text"/>"#,#"<date variable="issued" form="numeric"/>"#] {
                let output = try helper.result(date,rule:rule)
                #expect(output.citations[0].plainText() == "[Keep]")
                #expect(output.bibliography[0].body.plainText() == "Keep")
            }
        }
    }
    @Test(arguments:["accessed","available-date","event-date","issued","original-date","submitted"])
    func sourcePresenceRecognizesEmptyDatesWithoutDiscardingOtherMetadata(_ variable: String) throws {
        let rule = "<choose><if variable=\"\(variable)\"><text value=\"present\"/></if><else><text value=\"missing\"/></else></choose>"
        let style = try CSLTests().style(rule)
        for date in [empty,.object([:]),.object(["literal":.string("")]),.object(["raw":.string("")])] {
            let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),variable:date])
            #expect(try style.format(items:[item],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "[missing]")
            #expect(item[variable] == date)
        }
        for date in [CSLSeasonTests().date([[2000]]),.object(["literal":.string("undated")]),.object(["date-parts":.array([]),"circa":.bool(true)])] {
            let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),variable:date])
            #expect(try style.format(items:[item],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "[present]")
        }
    }
    @Test func literalDatesKeepPrecedenceAndEmptyDatesDoNotConsumeSubstitutes() throws {
        let literal: CSLValue = .object(["literal":.string("undated"),"date-parts":.array([])])
        #expect(try helper.result(literal).citations[0].plainText() == "[Keep(in {undated})]")
        let rule = #"<names variable="author"><substitute><date variable="issued"><date-part name="year"/></date><text variable="title"/></substitute></names>"#
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("Fallback"),"issued":empty])
        #expect(try CSLTests().style(rule).format(items:[item],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == "[Fallback]")
    }
    @Test(arguments:[false,true])
    func directAndNestedMacroSortsPutEmptyDatesLast(_ descending: Bool) throws {
        let items = try [CSLEmptySortKeyTests().item("empty",["issued":empty]),CSLEraDateTests().item("old",[[1999]]),CSLEraDateTests().item("new",[[2001]])]
        for macro in [nil,Optional(#"<group prefix="(" suffix=")"><date variable="issued"><date-part name="year"/></date></group>"#)] {
            let style = try CSLEmptySortKeyTests().style("issued",macro:macro,descending:descending)
            let output = try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })])
            let expected = (descending ? ["new","old"] : ["old","new"])+["empty"]
            #expect(output.bibliography.map(\.id) == expected)
            #expect(output.citations[0].plainText() == expected.joined(separator:", "))
        }
    }
    @Test func malformedEndpointsAndUnparsedRawProseStillFailExplicitly() throws {
        let invalid: [CSLValue] = [.object(["date-parts":.array([]),"literal":.number(1)]),.object(["date-parts":.array([]),"raw":.number(1)]),.object(["date-parts":.string("")]),.object(["date-parts":.array([.array([])])]),.object(["date-parts":.array([.array([.number(2000)]),.array([])])]),.object(["date-parts":.array([]),"raw":.string("Bogus Date")])]
        for date in invalid { #expect(throws:CSLError.self) { try helper.result(date) } }
    }
    @Test func emptyDatesReachEveryBackendWithoutChangingSource() throws {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"issued":empty])
        let original = source.fields
        let rule = #"<text value="Only Me"/><date variable="issued" prefix="(" suffix=")"><date-part name="year"/></date>"#
        let style = try CSLTests().style(rule,bibliography:rule)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[source])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.components(separatedBy:"Only Me").count >= 3)
            #expect(!output.contains("Only Me()"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Only Me"))
        #expect(source.fields == original)
    }
}
