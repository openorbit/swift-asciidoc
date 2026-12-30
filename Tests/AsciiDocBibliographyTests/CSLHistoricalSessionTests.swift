// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Testing
@testable import AsciiDocBibliography

@Suite("Historical CSL registry dependencies")
struct CSLHistoricalSessionTests {
    func style(_ citation: String, note: Bool = false, historical: Bool) throws -> CSLStyle {
        try .init(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(note ? "note" : "in-text")\">\(citation)</style>",inputOptions:historical ? .historicalFormatting : [])
    }
    func item(_ id: String, families: [String] = [], title: String = "") throws -> CSLItem {
        try .init(fields:["id":.string(id),"type":.string("book"),"title":.string(title),"author":.array(families.map { .object(["family":.string($0),"given":.string("John")]) }),"issued":.object(["date-parts":.array([.array([.number(2000)])])])])
    }
    @Test func renumberingInvalidatesCollapsedCitationsEvenWhenTheRangeLooksIdentical() throws {
        let xml = #"<citation collapse="citation-number"><sort><key variable="citation-number"/></sort><layout delimiter=", "><text variable="citation-number"/></layout></citation>"#
        for historical in [false,true] {
            var session = try CSLCitationSession(style:style(xml,historical:historical),items:[item("a"),item("b"),item("c")],includeBibliography:false)
            let first = try session.update(id:"range",citation:.init(items:[.init(id:"b"),.init(id:"c"),.init(id:"a")],noteIndex:1))
            #expect(first.result.citations[0].plainText() == "1–3")
            let next = try session.update(id:"insert",citation:.init(items:[.init(id:"a")],noteIndex:1),after:[.init(id:"range",noteIndex:2)])
            #expect(next.result.citations.map { $0.plainText() } == ["1","1–3"])
            #expect(next.changes.map(\.id) == (historical ? ["insert","range"] : ["insert"]))
        }
    }
    @Test func conditionalNoteCountsInvalidateEarlierOccurrencesOnlyInHistoricalMode() throws {
        let xml = #"<citation><layout delimiter="; "><names variable="author"><name form="short"/></names><choose><if position="subsequent"><choose><if disambiguate="true"><text variable="title" prefix=", "/></if></choose></if><else><text variable="title" prefix=", "/></else></choose></layout></citation>"#
        for historical in [false,true] {
            var session = try CSLCitationSession(style:style(xml,note:true,historical:historical),items:[item("a",families:["Doe"],title:"One"),item("b",families:["Doe"],title:"Two")],includeBibliography:false)
            let cluster = CSLCitation(items:[.init(id:"a"),.init(id:"b")],noteIndex:1)
            _ = try session.update(id:"first",citation:cluster)
            var repeated = cluster; repeated.noteIndex = 2
            let next = try session.update(id:"repeat",citation:repeated,before:[.init(id:"first",noteIndex:1)])
            #expect(next.result.citations.map { $0.plainText() } == ["Doe, One; Doe, Two","Doe, One; Doe, Two"])
            #expect(next.changes.map(\.id) == (historical ? ["first","repeat"] : ["repeat"]))
        }
    }
    @Test func newlyDistinguishingSubsequentNameMetadataInvalidatesUnchangedFullNames() throws {
        let xml = #"<citation et-al-min="6" et-al-use-first="1" et-al-subsequent-min="3" et-al-subsequent-use-first="1" disambiguate-add-names="true" disambiguate-add-year-suffix="true"><layout><names variable="author"><name form="short" and="text"/></names><date variable="issued" prefix=" "><date-part name="year"/></date></layout></citation>"#
        let items = try [item("a",families:["Alpha","Beta","Gamma","Delta","Epsilon"]),item("b",families:["Alpha","Beta","Gamma","Delta","Epsilon"]),item("c",families:["Alpha","Beta","Other"])]
        for historical in [false,true] {
            var session = try CSLCitationSession(style:style(xml,historical:historical),items:items,includeBibliography:false)
            _ = try session.update(id:"one",citation:.init(items:[.init(id:"a")],noteIndex:1))
            let second = try session.update(id:"two",citation:.init(items:[.init(id:"b")],noteIndex:2),before:[.init(id:"one",noteIndex:1)])
            let third = try session.update(id:"three",citation:.init(items:[.init(id:"c")],noteIndex:3),before:[.init(id:"one",noteIndex:1),.init(id:"two",noteIndex:2)])
            #expect(Array(third.result.citations.prefix(2)) == second.result.citations)
            #expect(third.changes.map(\.id) == (historical ? ["one","two","three"] : ["three"]))
        }
    }
    @Test func speculativeNamesAfterAConditionalDoNotChangeHistoricalPrintedNames() throws {
        let xml = #"<citation disambiguate-add-names="true"><layout><choose><if position="subsequent"><text variable="first-reference-note-number"/><choose><if disambiguate="true"><names variable="author" prefix=", "><name form="short" et-al-min="3" et-al-use-first="1"/></names></if></choose><choose><if disambiguate="true"><text variable="title" prefix=", "/></if></choose></if><else><text variable="title"/></else></choose></layout></citation>"#
        let items = try [item("a",families:["Alpha","Beta","Gamma"],title:"One"),item("b",families:["Alpha","Other","Gamma"],title:"Two")]
        for historical in [false,true] {
            let selected = try style(xml,note:true,historical:historical)
            let result = try selected.format(items:items,citations:[.init(items:[.init(id:"a"),.init(id:"b")],noteIndex:1),.init(items:[.init(id:"a"),.init(id:"b")],noteIndex:2)],includeBibliography:false)
            let text = result.citations[1].plainText()
            #expect(text == (historical ? "1, Alpha et al.1, Alpha et al." : "1, Alpha et al., One1, Alpha et al., Two"))
        }
    }
}
