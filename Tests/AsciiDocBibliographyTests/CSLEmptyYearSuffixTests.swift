// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL empty year-suffix group activation")
struct CSLEmptyYearSuffixTests {
    func item(_ id: String, _ fields: [String:CSLValue] = [:]) throws -> CSLItem {
        try CSLItem(fields:["id":.string(id),"type":.string("book")].merging(fields,uniquingKeysWith:{ _,new in new }))
    }
    func style(_ rule: String, enabled: Bool = false, extra: String = "", sort: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(extra)<citation disambiguate-add-year-suffix=\"\(enabled)\"><layout delimiter=\"; \">\(rule)</layout></citation><bibliography>\(sort)<layout>\(rule)</layout></bibliography></style>")
    }
    func format(_ records: [CSLItem], style: CSLStyle) throws -> CSLResult {
        try style.format(items:records,citations:[.init(items:records.map { .init(id:$0.id) })],linkCitations:false)
    }
    let noDate = #"<group prefix="[" suffix="]"><choose><if variable="issued"><date variable="issued"><date-part name="year"/></date></if><else><text term="no date" form="short"/></else></choose><text variable="year-suffix" prefix="-"/></group>"#
    @Test(arguments:[false,true])
    func uniqueNoDateTextSurvivesWithoutInventedSuffixAffixes(_ enabled: Bool) throws {
        let result = try format([item("a")],style:style(noDate,enabled:enabled))
        #expect(result.citations[0].plainText() == "[n.d.]")
        #expect(result.bibliography[0].body.plainText() == "[n.d.]")
        #expect(result.bibliography[0].citation.plainText() == "[n.d.]")
    }
    @Test func missingOrdinaryVariablesStillSuppressGroupsWithoutSuffixCalls() throws {
        let plain = #"<group><text value="note"/><text variable="title"/></group>"#
        let suffix = #"<group><text value="note"/><text variable="title"/><text variable="year-suffix" prefix="-"/></group>"#
        #expect(try format([item("a")],style:style(plain)).citations[0].plainText().isEmpty)
        #expect(try format([item("a")],style:style(suffix)).citations[0].plainText() == "note")
        let conditional = #"<group><choose><if variable="year-suffix"><text value="BAD"/></if><else><text value="no-suffix"/></else></choose><text variable="year-suffix"/></group>"#
        #expect(try format([item("a",["year-suffix":.string("forged")])],style:style(conditional)).citations[0].plainText() == "no-suffix")
    }
    @Test func emptyNestedSuffixCallsActivateGroupsWithoutRenderingContainerAffixes() throws {
        let macro = #"<macro name="suffix"><group prefix="BAD" suffix="BAD"><text variable="year-suffix"/></group></macro>"#
        let rule = #"<group prefix="[" suffix="]"><text value="note"/><text variable="title"/><text macro="suffix" prefix="BAD"/></group>"#
        #expect(try format([item("a")],style:style(rule,extra:macro)).citations[0].plainText() == "[note]")
        #expect(try format([item("a")],style:style(#"<text macro="suffix" prefix="BAD"/>"#,extra:macro)).citations[0].plainText().isEmpty)
    }
    @Test func ambiguousNoDateEntriesAcquireSuffixesAndRecomputeAfterEdits() throws {
        let records = try [item("b"),item("a")]
        let original = records
        let style = try self.style(noDate,enabled:true,sort:#"<sort><key variable="id"/></sort>"#)
        var session = try CSLCitationSession(style:style,items:records,linkCitations:false)
        _ = try session.update(id:"first",citation:.init(items:[.init(id:"b")]))
        #expect(session.result.citations[0].plainText() == "[n.d.]")
        let addition = try session.update(id:"second",citation:.init(items:[.init(id:"a")]),before:[.init(id:"first")])
        #expect(addition.result.citations.map { $0.plainText() } == ["[n.d.-b]","[n.d.-a]"])
        #expect(addition.changes.map(\.id) == ["first","second"])
        #expect(addition.bibliographyChanged)
        let removal = try session.reorder([.init(id:"first")])
        #expect(removal.result.citations[0].plainText() == "[n.d.]")
        #expect(records == original)
    }
    @Test func invisibleSuffixMacrosKeepMissingSortKeysAndNormalSubstituteFallbacks() throws {
        let macro = #"<macro name="suffix"><group><text variable="year-suffix"/></group></macro>"#
        let rule = #"<names variable="author"><substitute><text macro="suffix"/><text value="fallback"/></substitute></names>"#
        let style = try self.style(rule,extra:macro,sort:#"<sort><key macro="suffix"/><key variable="id"/></sort>"#)
        let result = try format([item("b"),item("a")],style:style)
        #expect(result.citations[0].plainText() == "fallback; fallback")
        #expect(result.bibliography.map(\.id) == ["a","b"])
    }
    @Test func noDateGroupsKeepCaseProtectionAndReachAllBackends() throws {
        let rule = #"<group delimiter=" " text-case="uppercase"><text variable="title"/><group font-style="italic"><text term="no date" form="short"/><text variable="year-suffix" prefix="-"/></group></group>"#
        let item = try item("a",["title":.string("<span class='nocase'>iPad</span>")])
        let style = try self.style(rule,enabled:true)
        let result = try format([item],style:style)
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()) == "iPad <em>N.D.</em>")
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("iPad")); #expect(output.contains("N.D."))
        }
        let json = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(json.contains("N.D."))
    }
}
