// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Unparsed raw CSL date display")
struct CSLRawLiteralDateTests {
    func item(_ date: [String:CSLValue], variable: String = "issued", id: String = "a") throws -> CSLItem {
        try CSLItem(fields:["id":.string(id),"type":.string("book"),"title":.string(id),variable:.object(date)])
    }
    func output(_ item: CSLItem, rule: String) throws -> CSLResult {
        try CSLTests().style(rule,bibliography:rule).format(items:[item],citations:[.init(items:[.init(id:item.id)])],linkCitations:false)
    }
    @Test(arguments:["accessed","available-date","event-date","issued","original-date","submitted"])
    func proseFallbackIsIndependentOfDatePartSelection(_ variable: String) throws {
        for parts in [nil,Optional(CSLValue.array([]))] {
            var date: [String:CSLValue] = ["raw":.string("Bogus Date")]
            date["date-parts"] = parts
            let source = try item(date,variable:variable), original = source.fields
            for selection in [#"form="text" date-parts="year""#,#"form="numeric""#,"",#"delimiter="/""#] {
                let rule = "<date variable=\"\(variable)\" \(selection) prefix=\"date: \" suffix=\"!\">\(selection.contains("form=") ? "" : "<date-part name=\"month\" prefix=\"month=\"/>")</date>"
                let result = try output(source,rule:rule)
                #expect(result.citations[0].plainText() == "[date: Bogus Date!]")
                #expect(result.bibliography[0].body.plainText() == "date: Bogus Date!")
            }
            #expect(source.fields == original)
        }
    }
    @Test func explicitRepresentationsRetainPrecedenceAndMalformedPartsStillFail() throws {
        let rule = #"<date variable="issued"><date-part name="year"/></date>"#
        #expect(try output(item(["literal":.string("forthcoming"),"raw":.string("Bogus Date")]),rule:rule).bibliography[0].body.plainText() == "forthcoming")
        #expect(try output(item(["literal":.string(""),"raw":.string("Bogus Date")]),rule:rule).bibliography[0].body.isEmpty)
        #expect(try output(item(["date-parts":.array([.array([.number(1999)])]),"raw":.string("Bogus Date")]),rule:rule).bibliography[0].body.plainText() == "1999")
        for malformed: CSLValue in [.string(""),.null,.array([.array([])])] {
            #expect(throws:CSLError.self) { try output(item(["date-parts":malformed,"raw":.string("Bogus Date")]),rule:rule) }
        }
        let malformedYear = try item(["date-parts":.array([.array([.string("bad")])]),"raw":.string("Bogus Date")])
        #expect(throws:CSLError.self) { try output(malformedYear,rule:rule) }
    }
    @Test func emptyPartsDoNotAcquireGuessedComponentsOrUncertainty() throws {
        let rule = #"<choose><if is-uncertain-date="issued"><text value="uncertain "/></if></choose><date variable="issued"><date-part name="year"/></date>"#
        let source = try item(["date-parts":.array([]),"raw":.string("2024?")])
        #expect(try CSLRawDate.project(source) == source)
        #expect(try output(source,rule:rule).bibliography[0].body.plainText() == "2024?")
        let flagged = try item(["raw":.string("late 2024"),"circa":.bool(true)])
        #expect(try output(flagged,rule:rule).bibliography[0].body.plainText() == "uncertain late 2024")
    }
    @Test func rawProseMatchesExplicitLiteralSortBehaviorWithoutInventingChronology() throws {
        let raw = try [item(["raw":.string("around 2024")],id:"b"),item(["raw":.string("before 1900")],id:"a"),item(["date-parts":.array([.array([.number(2000)])])],id:"known")]
        let literal = try [item(["literal":.string("around 2024")],id:"b"),item(["literal":.string("before 1900")],id:"a"),raw[2]]
        for descending in [false,true] {
            for macro in [nil,Optional(#"<date variable="issued"><date-part name="year"/></date>"#)] {
                let style = try CSLEmptySortKeyTests().style("issued",macro:macro,descending:descending)
                func format(_ values: [CSLItem]) throws -> CSLResult { try style.format(items:values,citations:[.init(items:values.map { .init(id:$0.id) })]) }
                #expect(try format(raw) == format(literal))
            }
        }
    }
    @Test func sourcePresenceAndSubstitutionTreatFallbackAsPrintableDateData() throws {
        let source = try item(["date-parts":.array([]),"raw":.string("undated")])
        let rule = #"<choose><if variable="issued"><text value="present "/></if></choose><names variable="author"><substitute><date variable="issued"><date-part name="year"/></date><text value="missing"/></substitute></names><date variable="issued" prefix="duplicate: "><date-part name="year"/></date>"#
        #expect(try output(source,rule:rule).bibliography[0].body.plainText() == "present undated")
    }
    @Test func rawMarkupStaysLiteralAcrossEveryPublicationBackend() throws {
        let source = try item(["date-parts":.array([]),"raw":.string("before <i>spring</i> & summer")]), original = source.fields
        let rule = #"<date variable="issued" font-style="italic" prefix="(" suffix=")"><date-part name="year"/></date>"#
        let formatted = try output(source,rule:rule)
        #expect(formatted.bibliography[0].body.plainText() == "(before <i>spring</i> & summer)")
        let document = try CSLBlockLayoutTests().document([source],style:CSLTests().style(rule,bibliography:rule))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let result = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(result.contains(backend == .latex ? #"before <i>spring</i> \& summer"# : "before &lt;i&gt;spring&lt;/i&gt; &amp; summer"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("before <i>spring</i> & summer"))
        #expect(source.fields == original)
    }
}
