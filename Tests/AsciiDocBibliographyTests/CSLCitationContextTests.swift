// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Explicit CSL citation occurrence context")
struct CSLCitationContextTests {
    let helper = CSLCitationPositionTests()
    func items() throws -> [CSLItem] { try CSLCitationHistoryTests().items() }
    let context = #"<choose><if position="ibid-with-locator"><text value="changed"/></if><else-if position="ibid"><text value="ibid"/></else-if><else-if position="subsequent"><text value="repeat"/></else-if><else-if position="first"><text value="first"/></else-if><else><text value="neutral"/></else></choose><choose><if position="near-note"><text value=":near"/></if></choose><number variable="first-reference-note-number" prefix=":"/>"#

    @Test(arguments:[false,true])
    func explicitPositionsPreserveTheirLogicalImplications(_ note: Bool) throws {
        let rule = #"<choose><if position="subsequent ibid ibid-with-locator" match="all"><text value="changed"/></if><else-if position="subsequent ibid" match="all"><text value="ibid"/></else-if><else-if position="subsequent"><text value="repeat"/></else-if><else-if position="first"><text value="first"/></else-if></choose>"#
        let citations: [CSLCitation] = [CSLCitationPosition.first,.subsequent,.ibid,.ibidWithLocator].map { position in
            .init(items:[.init(id:"a",position:position)])
        }
        let result = try helper.style(note:note,rule:rule).format(items:items(),citations:citations,linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["first","repeat","ibid","changed"])
    }
    @Test func displayOverridesDoNotRewriteAutomaticHistoryOrFirstNotes() throws {
        let citations: [CSLCitation] = [
            .init(items:[.init(id:"a",position:.subsequent,nearNote:true,firstReferenceNoteNumber:7)],noteIndex:10),
            .init(items:[.init(id:"b")],noteIndex:11),
            .init(items:[.init(id:"a")],noteIndex:12)]
        let result = try helper.style(note:true,rule:context).format(items:items(),citations:citations,linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["repeat:near:7","first","repeat:near:10"])
        #expect(result.bibliography.allSatisfy { $0.body.plainText() == "neutral" && $0.citation.plainText() == "neutral" })
    }
    @Test func firstAndNearNoteOverridesReplaceOnlyTheirOwnOccurrence() throws {
        let citations: [CSLCitation] = [
            .init(items:[.init(id:"a")],noteIndex:1),
            .init(items:[.init(id:"a",position:.first)],noteIndex:2),
            .init(items:[.init(id:"a",nearNote:false)],noteIndex:3),
            .init(items:[.init(id:"b",nearNote:true)],noteIndex:4)]
        let rule = context.replacingOccurrences(of:#"<number variable="first-reference-note-number" prefix=":"/>"#,with:"")
        let result = try helper.style(note:true,rule:rule).format(items:items(),citations:citations,linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["first","first","ibid","repeat:near"])
    }
    @Test func sortingAndRegistrationHelpersDoNotUseOccurrenceConditions() throws {
        let source = try items(), original = source.map(\.fields)
        var registration = CSLCitation(items:[.init(id:"a",position:.ibidWithLocator,nearNote:true,firstReferenceNoteNumber:8)])
        registration.recordsHistory = false
        let citations: [CSLCitation] = [.init(items:[.init(id:"a",position:.subsequent),.init(id:"b",position:.ibidWithLocator)]),registration]
        let result = try helper.style(sort:true).format(items:source,citations:citations,linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["changed; repeat","neutral"])
        #expect(result.bibliography.allSatisfy { $0.body.plainText() == "neutral" && $0.citation.plainText() == "neutral" })
        #expect(source.map(\.fields) == original)
        let sorted = try CSLStyle(xml:#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation><sort><key variable="first-reference-note-number"/></sort><layout delimiter="; "><text variable="title"/><number variable="first-reference-note-number" prefix=":"/></layout></citation></style>"#)
        let numbered = try sorted.format(items:source,citations:[.init(items:[.init(id:"a",firstReferenceNoteNumber:9),.init(id:"b",firstReferenceNoteNumber:2)])])
        #expect(numbered.citations[0].plainText() == "Alpha:2; Zebra:9")
    }
    @Test func suppliedNoteNumbersDoNotDistinguishGenericAmbiguityProbes() throws {
        let people: CSLValue = .array([.object(["family":.string("Gray")])])
        let source = try ["a","b"].map { id in
            try CSLItem(fields:["id":.string(id),"type":.string("book"),"author":people,"issued":.object(["date-parts":.array([.array([.number(2000)])])])])
        }
        let style = try CSLStyle(xml:#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="note"><citation disambiguate-add-year-suffix="true"><layout><names variable="author"/><date variable="issued" prefix=" "><date-part name="year"/></date><number variable="first-reference-note-number" prefix=":"/></layout></citation></style>"#)
        let result = try style.format(items:source,citations:[.init(items:[.init(id:"a",firstReferenceNoteNumber:3)]),.init(items:[.init(id:"b",firstReferenceNoteNumber:4)])])
        #expect(result.citations.map { $0.plainText() } == ["Gray 2000a:3","Gray 2000b:4"])
    }
    @Test func incrementalEditsCanSetAndRemoveOverridesAtomically() throws {
        var session = try CSLCitationSession(style:helper.style(rule:context),items:items(),linkCitations:false)
        let supplied = try session.update(id:"one",citation:.init(items:[.init(id:"a",position:.ibidWithLocator,firstReferenceNoteNumber:4)]))
        #expect(supplied.changes[0].inlines.plainText() == "changed:4")
        let automatic = try session.update(id:"one",citation:.init(items:[.init(id:"a")]))
        #expect(automatic.changes[0].inlines.plainText() == "first")
        let before = session.result
        #expect(throws:CSLError.self) {
            try session.update(id:"one",citation:.init(items:[.init(id:"a",position:.first,nearNote:true)]))
        }
        #expect(session.result == before)
        for number in [0,-1] {
            #expect(throws:CSLError.self) {
                try session.update(id:"one",citation:.init(items:[.init(id:"a",firstReferenceNoteNumber:number)]))
            }
        }
    }
    @Test func explicitContextRetainsSemanticFontsForEveryBackend() throws {
        let rule = #"<choose><if position="ibid"><text value="repeat" font-style="italic"/></if><else><text value="first"/></else></choose>"#
        let result = try helper.style(rule:rule).format(items:items(),citations:[.init(items:[.init(id:"a",position:.ibid)])],linkCitations:false)
        let nodes = result.visibleCitations[0]
        #expect(HtmlInlineRenderer().render(nodes,context:.init()) == "<em>repeat</em>")
        #expect(DocBookInlineRenderer().render(nodes,context:.init()) == "<emphasis>repeat</emphasis>")
        #expect(LatexInlineRenderer().render(nodes,context:.init()) == #"\textit{repeat}"#)
        let runs = try SemanticFlow.runs(nodes,style:.regular)
        #expect(runs.map(\.text).joined() == "repeat")
        #expect(runs.allSatisfy { $0.style == .italic })
    }
    @Test func fixtureAdapterValidatesAndHonorsExplicitContext() throws {
        let adapter = CSLConformanceAdapterTests()
        let fields: [String:CSLValue] = ["id":.string("one"),"position":.number(3),"near-note":.bool(true),"first-reference-note-number":.number(6)]
        func fixture(_ item: [String:CSLValue]) throws -> Data {
            try adapter.fixture(expected:"changed:near:6",rule:context,extra:["citation_items":.array([.array([.object(item)])])])
        }
        #expect(CSLConformance.run(id:"context_explicit",data:try fixture(fields)).status == .passed)
        for (field,value) in [("position",CSLValue.number(4)),("position",.string("3")),("near-note",.number(1))] {
            var invalid = fields; invalid[field] = value
            #expect(CSLConformance.run(id:"context_invalid",data:try fixture(invalid)).status == .unadapted)
        }
    }
}
