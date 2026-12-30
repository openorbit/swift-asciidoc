// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL access dates during disambiguation")
struct CSLAccessDateAmbiguityTests {
    let names = #"<names variable="author"><name form="short"/></names>"#
    let dateOrNone = #"<group prefix=" "><choose><if variable="issued"><date variable="issued"><date-part name="year"/></date></if><else><text term="no date" form="short"/></else></choose><text variable="year-suffix" prefix="-"/></group>"#
    let accessed = #"<group prefix=" [" suffix="]" delimiter=" "><text term="accessed" text-case="capitalize-first" suffix=":"/><date variable="accessed"><date-part name="year"/></date></group>"#
    func date(_ year: Int) -> CSLValue { .object(["date-parts":.array([.array([.number(Decimal(year))])])]) }
    func item(_ id: String, accessed: Int? = nil, issued: Int? = nil, fields: [String:CSLValue] = [:]) throws -> CSLItem {
        var values: [String:CSLValue] = ["id":.string(id),"type":.string("book"),"author":.array([.object(["family":.string("Gray")])])]
        if let accessed { values["accessed"] = date(accessed) }
        if let issued { values["issued"] = date(issued) }
        values.merge(fields) { _,new in new }
        return try CSLItem(fields:values)
    }
    func style(_ rule: String? = nil, sort: String = "", citationSort: String = "", extra: String = "", enabled: Bool = true) throws -> CSLStyle {
        let rule = rule ?? names + dateOrNone + accessed
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(extra)<citation disambiguate-add-year-suffix=\"\(enabled)\">\(citationSort)<layout delimiter=\"; \">\(rule)</layout></citation><bibliography>\(sort)<layout>\(rule)</layout></bibliography></style>")
    }
    func format(_ records: [CSLItem], style: CSLStyle) throws -> CSLResult {
        try style.format(items:records,citations:[.init(items:records.map { .init(id:$0.id) })],linkCitations:false)
    }
    @Test(arguments:[false,true])
    func differingAccessDatesDoNotDistinguishDatedOrUndatedCites(_ issued: Bool) throws {
        let records = try [item("a",accessed:1965,issued:issued ? 2000 : nil),item("b",accessed:2065,issued:issued ? 2000 : nil)]
        let original = records
        let result = try format(records,style:style())
        let year = issued ? "2000" : "n.d."
        #expect(result.citations[0].plainText() == "Gray \(year)-a [Accessed: 1965]; Gray \(year)-b [Accessed: 2065]")
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray \(year)-a [Accessed: 1965]","Gray \(year)-b [Accessed: 2065]"])
        #expect(records == original)
    }
    @Test(arguments:[false,true])
    func accessDateSortKeysStillDetermineRealPresentationOrder(_ macro: Bool) throws {
        let records = try [item("late",accessed:2065),item("early",accessed:1965)]
        let key = macro ? #"macro="access""# : #"variable="accessed""#
        let extra = #"<macro name="access"><date variable="accessed"><date-part name="year"/></date></macro>"#
        let result = try format(records,style:style(sort:"<sort><key \(key)/></sort>",citationSort:"<sort><key \(key) sort=\"descending\"/></sort>",extra:extra))
        #expect(result.bibliography.map(\.id) == ["early","late"])
        #expect(result.citations[0].plainText() == "Gray n.d.-b [Accessed: 2065]; Gray n.d.-a [Accessed: 1965]")
    }
    @Test(arguments:["issued","original-date","event-date","submitted"])
    func otherRenderedDatesRemainDistinguishingContent(_ variable: String) throws {
        let records = try [item("a",fields:[variable:date(1965)]),item("b",fields:[variable:date(2065)])]
        let rule = names + "<date variable=\"\(variable)\" prefix=\" \"><date-part name=\"year\"/></date><text variable=\"year-suffix\"/>"
        #expect(try format(records,style:style(rule)).citations[0].plainText() == "Gray 1965; Gray 2065")
    }
    @Test func renderedMonthsAndDaysCanDistinguishCitesWithinTheSameYear() throws {
        let full = names + #"<date variable="issued" prefix=" " delimiter="/"><date-part name="year"/><date-part name="month"/><date-part name="day"/></date><text variable="year-suffix"/>"#
        let pair = try [item("a",fields:["issued":.object(["date-parts":.array([.array([.number(2000),.number(1),.number(1)])])])]),item("b",fields:["issued":.object(["date-parts":.array([.array([.number(2000),.number(2),.number(2)])])])])]
        #expect(try format(pair,style:style(full)).citations[0].plainText() == "Gray 2000/January/1; Gray 2000/February/2")
    }
    @Test func sourcePresenceConditionsAndOtherTextStillDistinguishCites() throws {
        let conditional = names + dateOrNone + #"<choose><if variable="accessed"><text value=" FOUND"/></if><else><text value=" ABSENT"/></else></choose>"# + accessed
        let records = try [item("a",accessed:1965),item("b")]
        #expect(try format(records,style:style(conditional)).citations[0].plainText() == "Gray n.d. FOUND [Accessed: 1965]; Gray n.d. ABSENT")
        let titled = try [item("a",accessed:1965,fields:["title":.string("Alpha")]),item("b",accessed:2065,fields:["title":.string("Beta")])]
        let rule = names + dateOrNone + #"<text variable="title" prefix=" "/>"# + accessed
        #expect(try format(titled,style:style(rule)).citations[0].plainText() == "Gray n.d. Alpha [Accessed: 1965]; Gray n.d. Beta [Accessed: 2065]")
    }
    @Test func implicitPlacementAndLiteralAccessDatesRemainVisible() throws {
        let records = try [item("a",accessed:1965),item("b",accessed:2065)]
        let implicitRule = names + #"<date variable="accessed" prefix=" "><date-part name="year"/></date>"#
        #expect(try format(records,style:style(implicitRule)).citations[0].plainText() == "Gray 1965a; Gray 2065b")
        let literal = try [item("a",fields:["accessed":.object(["literal":.string("yesterday")])]),item("b",fields:["accessed":.object(["literal":.string("today")])])]
        #expect(try format(literal,style:style()).citations[0].plainText() == "Gray n.d.-a [Accessed: yesterday]; Gray n.d.-b [Accessed: today]")
        #expect(try format(records,style:style(enabled:false)).citations[0].plainText() == "Gray n.d. [Accessed: 1965]; Gray n.d. [Accessed: 2065]")
    }
    @Test func uncitedRecordsAndCitationEditsParticipateWithoutRemovingAccessDates() throws {
        let records = try [item("a",accessed:1965),item("b",accessed:2065)]
        let style = try self.style()
        let uncited = try style.format(items:records,citations:[.init(items:[.init(id:"a")])],includeUncited:true,linkCitations:false)
        #expect(uncited.citations[0].plainText() == "Gray n.d.-a [Accessed: 1965]")
        var session = try CSLCitationSession(style:style,items:records,linkCitations:false)
        _ = try session.update(id:"one",citation:.init(items:[.init(id:"a")]))
        #expect(session.result.citations[0].plainText() == "Gray n.d. [Accessed: 1965]")
        let addition = try session.update(id:"two",citation:.init(items:[.init(id:"b")]),before:[.init(id:"one")])
        #expect(addition.changes.map(\.id) == ["one","two"])
        #expect(addition.result.citations[0].plainText() == "Gray n.d.-a [Accessed: 1965]")
        let removal = try session.reorder([.init(id:"one")])
        #expect(removal.result.citations[0].plainText() == "Gray n.d. [Accessed: 1965]")
    }
    @Test func disambiguatedAccessDatesReachAllPublicationBackends() throws {
        let records = try [item("a",accessed:1965),item("b",accessed:2065)]
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:records)]),contexts:[.init(style:style())])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("n.d.-a [Accessed: 1965]"))
            #expect(output.contains("n.d.-b [Accessed: 2065]"))
        }
        let json = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(json.contains("n.d.-a [Accessed: 1965]"))
        #expect(json.contains("n.d.-b [Accessed: 2065]"))
    }
}
