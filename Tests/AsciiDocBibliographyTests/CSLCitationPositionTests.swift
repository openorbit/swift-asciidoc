// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL citation positions")
struct CSLCitationPositionTests {
    let rule = "<choose><if position=\"ibid-with-locator\"><text value=\"changed\"/></if><else-if position=\"ibid\"><text value=\"ibid\"/></else-if><else-if position=\"subsequent\"><text value=\"repeat\"/></else-if><else-if position=\"first\"><text value=\"first\"/></else-if><else><text value=\"neutral\"/></else></choose>"
    func style(sort: Bool = false, note: Bool = false, rule: String? = nil) throws -> CSLStyle {
        let content = rule ?? self.rule
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(note ? "note" : "in-text")\"><citation>\(sort ? "<sort><key macro=\"key\"/><key variable=\"title\"/></sort>" : "")<layout delimiter=\"; \">\(content)</layout></citation><macro name=\"key\">\(content)</macro><bibliography><layout>\(content)</layout></bibliography></style>")
    }
    func output(_ clusters: [[CSLCitationItem]], sort: Bool = false) throws -> [String] {
        try style(sort:sort).format(items:CSLCitationHistoryTests().items(),citations:clusters.map { .init(items:$0) }).citations.map { $0.plainText() }
    }
    @Test func locatorTransitionsAndClusterAdjacency() throws {
        #expect(try output([
            [.init(id:"a")], [.init(id:"a")], [.init(id:"a",locator:"1")],
            [.init(id:"a",locator:"1")], [.init(id:"a",locator:"2")],
            [.init(id:"a",locator:"2",label:"section")], [.init(id:"a")],
            [.init(id:"b")], [.init(id:"a")], [.init(id:"a"),.init(id:"b")],
            [.init(id:"b")], [.init(id:"b"),.init(id:"b")]
        ]) == ["first","ibid","changed","ibid","changed","changed","repeat","first","repeat","ibid; repeat","repeat","ibid; ibid"])
    }
    @Test func sortedClustersKeepInputPositionsAndSortMacrosStayNeutral() throws {
        #expect(try output([[.init(id:"a"),.init(id:"a"),.init(id:"b")]],sort:true) == ["first; first; ibid"])
    }
    @Test func registrationsAndHelpersAreNeutralAndDoNotBreakHistory() throws {
        var registration = CSLCitation(items:[.init(id:"b")]); registration.recordsHistory = false
        let s = try style(), items = try CSLCitationHistoryTests().items()
        let cites: [CSLCitation] = [.init(items:[.init(id:"a")]),registration,.init(items:[.init(id:"a")])]
        let result = try s.format(items:items,citations:cites)
        #expect(result.citations.map { $0.plainText() } == ["first","neutral","ibid"])
        #expect(result.bibliography.map { $0.body.plainText() } == ["neutral","neutral"])
        #expect(result.bibliography.map { $0.citation.plainText() } == ["neutral","neutral"])
        #expect(try s.format(items:items,citations:cites).citations == result.citations)
    }
    @Test func conditionsRespectAllAnyNoneAndImplication() throws {
        let rule = "<choose><if position=\"subsequent ibid ibid-with-locator\" match=\"all\"><text value=\"all\"/></if><else-if position=\"first ibid\" match=\"any\"><text value=\"any\"/></else-if><else-if position=\"first ibid\" match=\"none\"><text value=\"none\"/></else-if></choose>"
        let cites: [CSLCitation] = [[CSLCitationItem(id:"a")],[.init(id:"a",locator:"1")],[.init(id:"b")],[.init(id:"a")]].map { .init(items:$0) }
        #expect(try style(rule:rule).format(items:CSLCitationHistoryTests().items(),citations:cites).citations.map { $0.plainText() } == ["any","all","any","none"])
    }
    @Test func positionsReachAllBackendsAndNotes() throws {
        for note in [false,true] {
            let p = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:CSLCitationHistoryTests().items())]),contexts:[.init(style:style(note:note))])
            let document = try p.process(AdocParser().parse(text:"cite:[a] then cite:[a]"))
            let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            for backend in [Backend.html5,.docbook5] {
                let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
                #expect(rendered.contains("first")); #expect(rendered.contains("ibid"))
            }
            #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("ibid"))
        }
    }
    @Test(arguments:["near-note","unknown","","first near-note"])
    func unsupportedPositionsFailEvenInUnusedBranches(_ position: String) {
        #expect(throws:CSLError.self) { try style(rule:"<choose><if type=\"book\"><text variable=\"title\"/></if><else-if position=\"\(position)\"><text value=\"unused\"/></else-if></choose>") }
    }
}
