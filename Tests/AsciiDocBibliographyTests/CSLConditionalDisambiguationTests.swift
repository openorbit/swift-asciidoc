// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL conditional disambiguation")
struct CSLConditionalDisambiguationTests {
    let helper = CSLYearSuffixTests()
    let names = #"<names variable="author"><name form="short"/></names>"#
    let title = #"<choose><if disambiguate="true"><text variable="title"/></if></choose>"#
    var rule: String { "<group delimiter=\", \">\(names)\(title)</group>" }
    func style(_ rule: String? = nil, suffixes: Bool = false, extra: String = "", sort: String = "") throws -> CSLStyle {
        try helper.style(rule ?? self.rule,bibliography:rule ?? self.rule,sort:sort,extra:extra,enabled:String(suffixes))
    }
    @Test func onlyAmbiguousItemsExpandAndBibliographiesReflectTheirState() throws {
        let items = try [helper.item("a",title:"First"),helper.item("b",title:"Second"),helper.item("c",title:"Third",family:"Park",extra:["disambiguate":.bool(true)])]
        let original = items
        let result = try helper.format(items,style:style())
        #expect(result.citations[0].plainText() == "Gray, First; Gray, Second; Park")
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray, First","Gray, Second","Park"])
        #expect(result.bibliography.map { $0.citation.plainText() } == result.bibliography.map { $0.body.plainText() })
        #expect(items == original)
    }
    @Test func laterConditionsOnlyExpandGroupsStillAmbiguous() throws {
        let edition = #"<choose><if disambiguate="true"><text variable="edition" prefix="ed. "/></if></choose>"#
        let rule = "<group delimiter=\", \">\(names)\(title)\(edition)</group>"
        let items = try [helper.item("a",title:"First",extra:["edition":.number(1)]),helper.item("b",title:"Second",extra:["edition":.number(2)]),helper.item("c",title:"Collected",extra:["edition":.number(3)]),helper.item("d",title:"Collected",extra:["edition":.number(4)])]
        #expect(try helper.format(items,style:style(rule)).citations[0].plainText() == "Gray, First; Gray, Second; Gray, Collected, ed. 3; Gray, Collected, ed. 4")
    }
    @Test func nestedConditionsAndRepeatedMacroCallsAreBoundedAndProgressive() throws {
        let nested = #"<choose><if disambiguate="true"><group delimiter=": "><text variable="title"/><choose><if disambiguate="true"><text variable="edition"/></if></choose></group></if></choose>"#
        var macros = "<macro name=\"m0\">\(names)\(nested)</macro>"
        for n in 1...12 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\"/></macro>" }
        let items = try [helper.item("a",title:"Same",extra:["edition":.number(1)]),helper.item("b",title:"Same",extra:["edition":.number(2)])]
        let result = try helper.format(items,style:style(#"<text macro="m12"/>"#,extra:macros))
        #expect(result.citations[0].plainText() == "GraySame: 1; GraySame: 2")
        let repeated = "<text macro=\"detail\"/><text macro=\"detail\"/>"
        let extra = "<macro name=\"detail\">\(rule)</macro>"
        #expect(try helper.format(items,style:style(repeated,extra:extra)).citations[0].plainText() == "Gray, SameGray, Same; Gray, SameGray, Same")
    }
    @Test func remainingAmbiguityReceivesYearSuffixesAfterConditionalExpansion() throws {
        let dated = "<group delimiter=\", \">\(names)\(title)<date variable=\"issued\"><date-part name=\"year\"/></date></group>"
        let items = try [helper.item("b",title:"Same"),helper.item("a",title:"Same"),helper.item("c",title:"Different")]
        let result = try helper.format(items,style:style(dated,suffixes:true,sort:#"<sort><key variable="id"/></sort>"#))
        #expect(result.citations[0].plainText() == "Gray, Same, 2000b; Gray, Same, 2000a; Gray, Different, 2000")
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray, Same, 2000a","Gray, Same, 2000b","Gray, Different, 2000"])
    }
    @Test func uncitedSelectionAndRepeatedIdsUseDerivedContextState() throws {
        let items = try [helper.item("a",title:"First"),helper.item("b",title:"Second")]
        let style = try style()
        let cites: [CSLCitation] = [.init(items:[.init(id:"a"),.init(id:"a")])]
        #expect(try style.format(items:items,citations:cites,linkCitations:false).citations[0].plainText() == "Gray; Gray")
        #expect(try style.format(items:items,citations:cites,includeUncited:true,includeBibliography:false).citations[0].plainText() == "Gray, First; Gray, First")
        #expect(try style.format(items:items,citations:cites,linkCitations:false).citations[0].plainText() == "Gray; Gray")
    }
    @Test func probesDoNotConsumeHistoryOrUseOccurrenceAffixesAndLocators() throws {
        let items = try [helper.item("a",title:"First"),helper.item("b",title:"Second")]
        let conditional = "<choose><if position=\"subsequent\"><text value=\"later\"/></if><else>\(rule)</else></choose>"
        let style = try style(conditional)
        let citations: [CSLCitation] = [.init(items:[.init(id:"a",locator:"1",prefix:"see ",suffix:"!")]),.init(items:[.init(id:"b",locator:"2")]),.init(items:[.init(id:"a")])]
        let result = try style.format(items:items,citations:citations,linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["see Gray, First!","Gray, Second","later"])
    }
    @Test func matchSemanticsAndSortMacrosDoNotConsumeConditionPositions() throws {
        let conditional = #"<choose><if disambiguate="true" type="book" match="all"><text variable="title"/></if><else><text value="base"/></else></choose>"#
        let extra = "<macro name=\"detail\">\(conditional)</macro>"
        let items = try [helper.item("b",title:"Beta"),helper.item("a",title:"Alpha")]
        let style = try style(#"<text macro="detail"/>"#,extra:extra,sort:#"<sort><key macro="detail"/><key variable="id"/></sort>"#)
        let result = try helper.format(items,style:style)
        #expect(result.citations[0].plainText() == "Beta; Alpha")
        #expect(result.bibliography.map(\.id) == ["a","b"])
        #expect(result.bibliography.map { $0.body.plainText() } == ["Alpha","Beta"])
        let none = #"<choose><if disambiguate="true" match="none"><text value="base"/></if><else><text variable="title"/></else></choose>"#
        #expect(try helper.format(items,style:self.style(none)).citations[0].plainText() == "Beta; Alpha")
    }
    @Test func newlyExpandedTextIsComparedWithPreviouslyDistinctCites() throws {
        let items = try [helper.item("a",title:"First"),helper.item("b",title:"Second"),helper.item("c",title:"Third",family:"Gray, First")]
        #expect(try helper.format(items,style:style()).citations[0].plainText() == "Gray, First; Gray, Second; Gray, First, Third")
    }
    @Test func sessionEditsExpandAndContractEarlierCitations() throws {
        let items = try [helper.item("a",title:"First"),helper.item("b",title:"Second")]
        var session = try CSLCitationSession(style:style(),items:items)
        let first = try session.update(id:"one",citation:.init(items:[.init(id:"a")]))
        #expect(first.result.citations[0].plainText() == "Gray")
        let added = try session.update(id:"two",citation:.init(items:[.init(id:"b")]),before:[.init(id:"one")])
        #expect(added.result.citations.map { $0.plainText() } == ["Gray, First","Gray, Second"])
        let removed = try session.reorder([.init(id:"one")])
        #expect(removed.result.citations.map { $0.plainText() } == ["Gray"])
    }
    @Test(arguments:["false","1","true false",""])
    func invalidFlagsFailEvenInUnusedBranches(_ flag: String) {
        #expect(throws:CSLError.self) { try CSLTests().style("<choose><if type=\"book\"><text value=\"ok\"/></if><else-if disambiguate=\"\(flag)\"><text value=\"bad\"/></else-if></choose>") }
    }
    @Test func conditionalTextReachesAllPublicationBackends() throws {
        let items = try [helper.item("a",title:"First"),helper.item("b",title:"Second")]
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style())])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"Gray, First").count >= 3)
            #expect(rendered.components(separatedBy:"Gray, Second").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Gray, First"))
    }
}
