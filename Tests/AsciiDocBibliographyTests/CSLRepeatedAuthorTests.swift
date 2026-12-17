// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL repeated bibliography authors")
struct CSLRepeatedAuthorTests {
    func people(_ names: [String]) -> CSLValue { CSLNameLabelTests().people(names) }
    func item(_ id: String, _ fields: [String:CSLValue] = [:]) throws -> CSLItem { try CSLEmptySortKeyTests().item(id,fields) }
    func style(_ rule: String = #"<names variable="author"><name and="text"/></names>"#, marker: String? = "—", ruleName: String? = nil, sort: String = "", extra: String = "", flush: Bool = false) throws -> CSLStyle {
        let attributes = (marker.map { "subsequent-author-substitute=\"\($0)\"" } ?? "") + (ruleName.map { " subsequent-author-substitute-rule=\"\($0)\"" } ?? "") + (flush ? " second-field-align=\"flush\"" : "")
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(extra)<citation>\(sort)<layout delimiter=\" | \">\(rule)</layout></citation><bibliography \(attributes)>\(sort)<layout>\(rule)</layout></bibliography></style>")
    }
    func format(_ records: [CSLItem], style: CSLStyle) throws -> CSLResult {
        try style.format(items:records,citations:[.init(items:records.map { .init(id:$0.id) })],linkCitations:false)
    }
    @Test func completeAllReplacesOnlyACompleteLeadingListAndRetainsIdentityAcrossRuns() throws {
        let records = try [item("a",["author":people(["Gray","Chen"])]),item("b",["author":people(["Gray","Chen"])]),item("c",["author":people(["Gray","Chen"])]),item("d",["author":people(["Gray","Park"])])]
        for rule in [nil,Optional("complete-all")] {
            let result = try format(records,style:style(ruleName:rule))
            #expect(result.bibliography.map { $0.body.plainText() } == ["Gray and Chen","—","—","Gray and Park"])
            #expect(result.citations[0].plainText() == "Gray and Chen | Gray and Chen | Gray and Chen | Gray and Park")
            #expect(result.bibliography.map { $0.citation.plainText() } == ["Gray and Chen","Gray and Chen","Gray and Chen","Gray and Park"])
        }
        #expect(try format(records,style:style(marker:nil)).bibliography.map { $0.body.plainText() } == ["Gray and Chen","Gray and Chen","Gray and Chen","Gray and Park"])
    }
    @Test func sortedBibliographyOrderControlsAdjacencyAndOnlyItsFirstNamesAreReplaced() throws {
        let records = try [item("a",["author":people(["Gray"]),"editor":people(["Park"])]),item("b",["author":people(["Chen"]),"editor":people(["Park"])]),item("c",["author":people(["Gray"]),"editor":people(["Park"])])]
        let rule = #"<group delimiter=" | "><names variable="author"/><text variable="title"/><names variable="editor"/></group>"#
        let result = try format(records,style:style(rule,sort:#"<sort><key variable="author"/></sort>"#))
        #expect(result.bibliography.map(\.id) == ["b","a","c"])
        #expect(result.bibliography.map { $0.body.plainText() } == ["Chen | b | Park","Gray | a | Park","— | c | Park"])
    }
    @Test func namesAffixesAndStylesApplyToTheMarkerButNameAffixesAndRoleLabelsAreReplaced() throws {
        let rule = #"<names variable="editor" prefix="[" suffix="]" font-weight="bold"><name prefix="(" suffix=")" font-style="italic"/><label prefix=" (" suffix=")"/></names>"#
        let result = try format([item("a",["editor":people(["Gray"])]),item("b",["editor":people(["Gray"])])],style:style(rule))
        #expect(HtmlInlineRenderer().render(result.bibliography[0].body,context:.init()) == "[<strong>(<em>Gray</em>) (editor)</strong>]")
        #expect(HtmlInlineRenderer().render(result.bibliography[1].body,context:.init()) == "[<strong>—</strong>]")
        #expect(try format([item("a",["editor":people(["Gray"])]),item("b",["editor":people(["Gray"])])],style:style(rule,marker:"")).bibliography[1].body.plainText() == "[]")
        let escaped = try format([item("a",["editor":people(["Gray"])]),item("b",["editor":people(["Gray"])])],style:style(rule,marker:"&lt;repeat &amp; ref&gt;"))
        #expect(HtmlInlineRenderer().render(escaped.bibliography[1].body,context:.init()) == "[<strong>&lt;repeat &amp; ref&gt;</strong>]")
    }
    @Test func editorFallbacksAndLiteralFallbacksUseTheirOriginalIdentity() throws {
        let rule = #"<names variable="author"><name/><label prefix=" (" suffix=")"/><substitute><names variable="editor"/><text variable="publisher"/></substitute></names>"#
        let records = try [item("a",["editor":people(["Gray"])]),item("b",["author":people(["Gray"])]),item("c",["publisher":.string("Same publisher")]),item("d",["publisher":.string("Same publisher")])]
        #expect(try format(records,style:style(rule)).bibliography.map { $0.body.plainText() } == ["Gray (editor)","—","Same publisher","—"])
        let wrapped = "<group>\(rule)</group><text variable=\"publisher\"/>"
        #expect(try format(Array(records.suffix(2)),style:style(wrapped,marker:"")).bibliography.map { $0.body.plainText() } == ["Same publisher",""])
    }
    @Test func missingNamesBreakTheRunAndDoNotCauseALaterRoleToBeHidden() throws {
        let records = try [item("a",["author":people(["Gray"])]),item("b"),item("c",["author":people(["Gray"])])]
        #expect(try format(records,style:style()).bibliography.map { $0.body.plainText() } == ["Gray","","Gray"])
        let rule = #"<group delimiter=" | "><names variable="author"/><names variable="editor"/></group>"#
        let editors = try [item("a",["editor":people(["Park"])]),item("b",["author":people(["Gray"]),"editor":people(["Park"])])]
        #expect(try format(editors,style:style(rule)).bibliography.map { $0.body.plainText() } == ["Park","Gray | Park"])
    }
    @Test func comparisonUsesFullPartsOfRenderedNamesRatherThanOnlyTheirDisplayedSurnames() throws {
        func name(_ given: String) -> CSLValue { .array([.object(["family":.string("Smith"),"given":.string(given)])]) }
        let records = try [item("a",["author":name("Amy")]),item("b",["author":name("Bob")])]
        #expect(try format(records,style:style(#"<names variable="author"><name form="short"/></names>"#)).bibliography.map { $0.body.plainText() } == ["Smith","Smith"])
        let abbreviated = try [item("a",["author":people(["Gray","Chen","Park"])]),item("b",["author":people(["Gray","Lind","Smith"])])]
        let rule = #"<names variable="author"><name et-al-min="3" et-al-use-first="1"/></names>"#
        #expect(try format(abbreviated,style:style(rule)).bibliography.map { $0.body.plainText() } == ["Gray et al.","—"])
        let last = rule.replacingOccurrences(of:"et-al-use-first=\"1\"",with:"et-al-use-first=\"1\" et-al-use-last=\"true\"")
        #expect(try format(abbreviated,style:style(last)).bibliography.map { $0.body.plainText() } == ["Gray, … Park","Gray, … Smith"])
    }
    @Test func canonicalPartsIgnoreParsingFlagsAndUnusedCorporatePersonalFields() throws {
        let parsed: CSLValue = .array([.object(["family":.string("van Gray"),"given":.string("Ada"),"parse-names":.bool(true)])])
        let explicit: CSLValue = .array([.object(["family":.string("Gray"),"given":.string("Ada"),"non-dropping-particle":.string("van"),"suffix":.string("")])])
        #expect(try format([item("a",["author":parsed]),item("b",["author":explicit])],style:style()).bibliography.map { $0.body.plainText() } == ["Ada van Gray","—"])
        let corporations = try [item("a",["author":.array([.object(["literal":.string("Research Group"),"family":.string("ignored")])])]),item("b",["author":.array([.object(["literal":.string("Research Group")])])])]
        #expect(try format(corporations,style:style()).bibliography.map { $0.body.plainText() } == ["Research Group","—"])
    }
    @Test func nestedMacrosMarginFieldsAndIndependentFormattingCallsStaySeparate() throws {
        let records = try [item("a",["author":people(["Gray"])]),item("b",["author":people(["Gray"])])]
        let macros = #"<macro name="inner"><names variable="author"/></macro><macro name="outer"><text macro="inner"/></macro>"#
        let rule = #"<text variable="citation-number" suffix=". "/><text macro="outer"/>"#
        let s = try style(rule,extra:macros,flush:true)
        let result = try format(records,style:s)
        #expect(result.bibliography.map { $0.label.plainText() } == ["1. ","2. "])
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray","—"])
        #expect(try format(records,style:s).bibliography == result.bibliography)
        #expect(records[1]["author"] == people(["Gray"]))
    }
    @Test func nestedStylesKeepTheRecursiveRendererStackSmall() throws {
        let nesting = 12
        let macros = (0..<nesting).map { index in
            let body = index+1 == nesting ? #"<names variable="author"/>"# : "<text macro=\"m\(index+1)\"/>"
            return "<macro name=\"m\(index)\"><group>\(body)</group></macro>"
        }.joined()
        let records = try [item("a",["author":people(["Gray"])]),item("b",["author":people(["Gray"])])]
        #expect(try format(records,style:style(#"<text macro="m0"/>"#,extra:macros)).bibliography.map { $0.body.plainText() } == ["Gray","—"])
    }
    @Test func bibliographyEditsRecomputeTheNeighbouringRepeatMarkers() throws {
        let records = try [item("a",["author":people(["Gray"])]),item("b",["author":people(["Gray"])]),item("c",["author":people(["Park"])])]
        var session = try CSLCitationSession(style:style(),items:records,linkCitations:false)
        _ = try session.update(id:"one",citation:.init(items:[.init(id:"a"),.init(id:"b")]))
        #expect(session.result.bibliography.map { $0.body.plainText() } == ["Gray","—"])
        let update = try session.update(id:"one",citation:.init(items:[.init(id:"a"),.init(id:"c"),.init(id:"b")]))
        #expect(update.result.bibliography.map { $0.body.plainText() } == ["Gray","Park","Gray"])
        #expect(update.bibliographyChanged)
    }
    @Test(arguments:["complete-each","partial-each","partial-first","unknown"])
    func unsupportedRulesFailEvenOnUnusedBibliographies(_ rule: String) {
        #expect(throws:CSLError.self) { try style(ruleName:rule) }
    }
    @Test func repeatedAuthorsReachAllBackendsAndKeepCitationNames() throws {
        let records = try [item("a",["author":people(["Gray"])]),item("b",["author":people(["Gray"])])]
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:records)]),contexts:[.init(style:style())])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("—"))
            #expect(rendered.components(separatedBy:"Gray").count == 4)
        }
        let pdf = try NativePDFRenderer().render(document)
        let layout = try #require(JSONSerialization.jsonObject(with:pdf.layoutJSON) as? [String:Any])
        let entries = try #require(layout["bibliographyEntries"] as? [[String:Any]])
        let bodies = entries.map { entry in
            ((entry["paragraphs"] as? [[String:Any]]) ?? []).map { paragraph in
                ((paragraph["runs"] as? [[String:Any]]) ?? []).compactMap { $0["text"] as? String }.joined()
            }.joined(separator:" ")
        }
        #expect(bodies == ["Gray","—"])
    }
}
