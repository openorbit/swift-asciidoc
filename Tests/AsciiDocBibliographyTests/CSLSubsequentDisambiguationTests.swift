// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL ambiguity in subsequent citation forms")
struct CSLSubsequentDisambiguationTests {
    let helper = CSLYearSuffixTests()
    let names = #"<names variable="author"><name form="short"/></names>"#
    let title = #"<choose><if disambiguate="true"><text variable="title"/></if></choose>"#
    var first: String { "<group delimiter=\", \">\(names)<text variable=\"title\"/></group>" }
    var short: String { "<group delimiter=\", \">\(names)\(title)<group delimiter=\" \"><text value=\"note\"/><text variable=\"first-reference-note-number\"/></group></group>" }
    func style(kind: String = "note", first: String? = nil, short: String? = nil, suffixes: Bool = false, extra: String = "") throws -> CSLStyle {
        let rule = "<choose><if position=\"first\">\(first ?? self.first)</if><else>\(short ?? self.short)</else></choose>"
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(kind)\">\(extra)<citation disambiguate-add-year-suffix=\"\(suffixes)\"><layout delimiter=\"; \">\(rule)</layout></citation><bibliography><sort><key variable=\"id\"/></sort><layout>\(self.short)</layout></bibliography></style>")
    }
    func cite(_ ids: [String], note: Int = 0) -> CSLCitation { .init(items:ids.map { .init(id:$0) },noteIndex:note) }
    @Test func shortenedFormsExpandWhenFullFirstFormsAreDistinct() throws {
        let records = try [helper.item("a",title:"First"),helper.item("b",title:"Second"),helper.item("c",title:"Other",family:"Park")]
        let original = records
        let result = try style().format(items:records,citations:[cite(["a","b"],note:1),cite(["c"],note:2),cite(["a","c"],note:4)],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["Gray, First; Gray, Second","Park, Other","Gray, First, note 1; Park, note 2"])
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray, First","Gray, Second","Park"])
        #expect(records == original)
    }
    @Test func differentFirstNotesCanDisambiguateWithoutExtraText() throws {
        let records = try [helper.item("a",title:"First"),helper.item("b",title:"Second")]
        let result = try style().format(items:records,citations:[cite(["a"],note:1),cite(["b"],note:2),cite(["a","b"],note:4)],linkCitations:false)
        #expect(result.citations[2].plainText() == "Gray, note 1; Gray, note 2")
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray","Gray"])
    }
    @Test func sessionNoteMovesExpandAndContractBackReferences() throws {
        let records = try [helper.item("a",title:"First"),helper.item("b",title:"Second")]
        var session = try CSLCitationSession(style:style(),items:records)
        _ = try session.update(id:"one",citation:cite(["a"],note:1))
        _ = try session.update(id:"two",citation:cite(["b"],note:2),before:[.init(id:"one",noteIndex:1)])
        let initial = try session.update(id:"three",citation:cite(["a"],note:4),before:[.init(id:"one",noteIndex:1),.init(id:"two",noteIndex:2)])
        #expect(initial.result.citations[2].plainText() == "Gray, note 1")
        let moved = try session.reorder([.init(id:"one",noteIndex:1),.init(id:"two",noteIndex:1),.init(id:"three",noteIndex:4)])
        #expect(moved.result.citations[2].plainText() == "Gray, First, note 1")
        #expect(moved.changes.contains { $0.id == "three" })
        let restored = try session.reorder([.init(id:"one",noteIndex:1),.init(id:"two",noteIndex:2),.init(id:"three",noteIndex:4)])
        #expect(restored.result.citations[2].plainText() == "Gray, note 1")
    }
    @Test func mainTextInNoteStylesIsComparedWithoutNoteBackReferences() throws {
        let records = try [helper.item("a",title:"First"),helper.item("b",title:"Second")]
        let result = try style().format(items:records,citations:[cite(["a"],note:1),cite(["b"],note:2),cite(["a","b"]),cite(["a","b"])],linkCitations:false)
        #expect(result.citations[3].plainText() == "Gray, First; Gray, Second")
        #expect(result.citations[0].plainText() == "Gray, First")
        #expect(result.citations[1].plainText() == "Gray, Second")
    }
    @Test func overlappingFirstAndSubsequentGroupsShareOneSuffixSequence() throws {
        let records = try [helper.item("a",family:"Gray",extra:["publisher":.string("Left")]),helper.item("b",family:"Gray",extra:["publisher":.string("Right")]),helper.item("c",family:"Park",extra:["publisher":.string("Right")])]
        let date = #"<date variable="issued" prefix=" "><date-part name="year"/></date>"#
        let style = try style(kind:"in-text",first:names+date,short:#"<text variable="publisher"/>"#+date,suffixes:true)
        let result = try style.format(items:records,citations:[cite(["a","b","c"]),cite(["a","b","c"])],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["Gray 2000a; Gray 2000b; Park 2000c","Left 2000a; Right 2000b; Right 2000c"])
    }
    @Test func anItemInBothProbeGroupsAdvancesOnlyOncePerRound() throws {
        let edition = #"<choose><if disambiguate="true"><text variable="edition" prefix="ed. "/></if></choose>"#
        let rule = "<group delimiter=\", \">\(names)\(title)\(edition)</group>"
        let records = try [helper.item("a",title:"First",extra:["edition":.number(1)]),helper.item("b",title:"Second",extra:["edition":.number(2)])]
        let result = try style(kind:"in-text",first:rule,short:rule).format(items:records,citations:[cite(["a","b"]),cite(["a","b"])],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["Gray, First; Gray, Second","Gray, First; Gray, Second"])
    }
    @Test func conditionsInAnUnambiguousFormDoNotExtendAnExhaustedProbe() throws {
        let records = try [helper.item("a",title:"Same",extra:["publisher":.string("Left")]),helper.item("b",title:"Same",extra:["publisher":.string("Right")])]
        let first = "<group delimiter=\", \">\(names)\(title)</group>"
        let short = #"<text variable="publisher"/><choose><if disambiguate="true"><text value=" expanded"/></if></choose><choose><if disambiguate="true"><text value=" UNNEEDED"/></if></choose>"#
        let result = try style(kind:"in-text",first:first,short:short).format(items:records,citations:[cite(["a","b"]),cite(["a","b"])],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["Gray, Same; Gray, Same","Left expanded; Right expanded"])
    }
    @Test func ibidIsNotAnAmbiguityComparisonForm() throws {
        let rule = "<choose><if position=\"ibid\"><text value=\"ibid\"/></if><else>\(names)<date variable=\"issued\" prefix=\" \"><date-part name=\"year\"/></date></else></choose>"
        let style = try CSLYearSuffixTests().style(rule)
        let records = try [helper.item("a",family:"Gray"),helper.item("b",family:"Park")]
        let result = try style.format(items:records,citations:[cite(["a"]),cite(["a"]),cite(["b"])],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["Gray 2000","ibid","Park 2000"])
    }
    @Test func includedUncitedEntriesParticipateWithoutConsumingRealHistory() throws {
        let records = try [helper.item("a",title:"First"),helper.item("b",title:"Second")]
        let style = try style(kind:"in-text")
        let citations = [cite(["a"]),cite(["a"])]
        #expect(try style.format(items:records,citations:citations,linkCitations:false).citations.map { $0.plainText() } == ["Gray, First","Gray"])
        #expect(try style.format(items:records,citations:citations,includeUncited:true,linkCitations:false).citations.map { $0.plainText() } == ["Gray, First","Gray, First"])
    }
    @Test func shortenedDisambiguatedTextReachesAllPublicationBackends() throws {
        let records = try [helper.item("a",title:"First"),helper.item("b",title:"Second")]
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:records)]),contexts:[.init(style:style(kind:"in-text"))])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b]. Again cite:[a,b].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"Gray, First").count >= 3)
            #expect(rendered.components(separatedBy:"Gray, Second").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Gray, First"))
    }
}
