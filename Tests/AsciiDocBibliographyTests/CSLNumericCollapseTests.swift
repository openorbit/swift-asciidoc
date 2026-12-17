// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL numeric citation collapsing")
struct CSLNumericCollapseTests {
    func records(_ count: Int = 12) throws -> [CSLItem] {
        try (1...count).map { try .init(fields:["id":.string("r\($0)"),"type":.string("book"),"title":.string("Reference \($0)")]) }
    }
    func cite(_ numbers: [Int]) -> CSLCitation { .init(items:numbers.map { .init(id:"r\($0)") }) }
    func style(rule: String = #"<text variable="citation-number"/>"#, attributes: String = #"collapse="citation-number""#, layout: String = #"prefix="[" suffix="]" delimiter=", ""#, sort: Bool = false, macros: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(macros)<citation \(attributes)>\(sort ? "<sort><key variable=\"citation-number\"/></sort>" : "")<layout \(layout)>\(rule)</layout></citation><bibliography><layout><text variable=\"title\"/></layout></bibliography></style>")
    }
    func output(_ citation: CSLCitation, style: CSLStyle, linked: Bool = false) throws -> [AdocInline] {
        var registration = cite(Array(1...12)); registration.recordsHistory = false
        return try style.format(items:records(),citations:[registration,citation],linkCitations:linked).citations[1]
    }
    @Test(arguments:[([1,2],"[1, 2]"),([1,2,3],"[1–3]"),([3,2,1],"[3, 2, 1]"),([1,3,4,5,7,9,10,11],"[1, 3–5, 7, 9–11]"),([1,2,2,3,4],"[1, 2, 2–4]"),([1,2,3,3,4,5],"[1–3, 3–5]")])
    func increasingRunsRequireThreeCitesAndPreserveDuplicates(_ example: ([Int],String)) throws {
        #expect(try output(cite(example.0),style:style()).plainText() == example.1)
    }
    @Test func sortingControlsPresentationAndCollapsingIsOptIn() throws {
        #expect(try output(cite([3,1,2]),style:style(sort:true)).plainText() == "[1–3]")
        #expect(try output(cite([1,2,3]),style:style(attributes:"")).plainText() == "[1, 2, 3]")
    }
    @Test func afterCollapseDelimiterPreservesWhitespaceAndOnlyFollowsRealRanges() throws {
        let attributes = #"collapse="citation-number" after-collapse-delimiter=" ; ""#
        #expect(try output(cite([1,2,3,5,7,8,9,11]),style:style(attributes:attributes)).plainText() == "[1–3 ; 5, 7–9 ; 11]")
        #expect(try output(cite([1,2,4]),style:style(attributes:attributes)).plainText() == "[1, 2, 4]")
        #expect(try output(cite([1,2,3,5]),style:style(attributes:#"collapse="citation-number" after-collapse-delimiter="""#)).plainText() == "[1–35]")
    }
    @Test func macroGroupsAndEndpointAffixesKeepTheirFormatting() throws {
        let macros = #"<macro name="number"><text variable="citation-number" font-style="italic"/></macro>"#
        let rule = #"<group prefix="[" suffix="]"><text macro="number"/></group>"#
        let result = try output(cite([1,2,3]),style:style(rule:rule,layout:#"prefix="(" suffix=")" delimiter="," font-weight="bold""#,macros:macros))
        #expect(HtmlInlineRenderer().render(result,context:.init()) == "<strong>([<em>1</em>]–[<em>3</em>])</strong>")
        let digitsInAffixes = #"<text variable="citation-number" prefix="ref1:" suffix=":9"/>"#
        #expect(try output(cite([9,10,11]),style:style(rule:digitsInAffixes)).plainText() == "[ref1:9:9–ref1:11:9]")
    }
    @Test func layoutAffixesParticipateInCasingAndPeriodStrippingButElementAffixesDoNot() throws {
        let layout = #"prefix="pre." suffix=".post" text-case="uppercase" strip-periods="true" delimiter=", ""#
        #expect(try output(cite([1,2,3]),style:style(layout:layout)).plainText() == "PRE1–3POST")
        let rule = #"<text variable="citation-number" prefix="pre." suffix=".post" text-case="uppercase" strip-periods="true"/>"#
        #expect(try output(cite([1,2,3]),style:style(rule:rule)).plainText() == "[pre.1.post–pre.3.post]")
    }
    @Test func locatorsAndItemAffixesBreakRunsWithoutLosingTheirText() throws {
        var citation = cite([1,2,3,4,5]); citation.items[1].locator = "23"
        let rule = #"<text variable="citation-number"/><text variable="locator" prefix=", p. "/>"#
        #expect(try output(citation,style:style(rule:rule)).plainText() == "[1, 2, p. 23, 3–5]")
        for affix in ["prefix","suffix"] {
            var citation = cite([1,2,3])
            if affix == "prefix" { citation.items[1].prefix = "see " }
            else { citation.items[1].suffix = " note" }
            #expect(try output(citation,style:style()).plainText() == (affix == "prefix" ? "[1, see 2, 3]" : "[1, 2 note, 3]"))
        }
    }
    @Test func otherVariablesRepeatedNumbersAndNonNumericFormsRemainSeparate() throws {
        let rules = [#"<text variable="citation-number"/><text variable="title" prefix=": "/>"#,#"<text variable="citation-number"/><text variable="citation-number" prefix="/"/>"#,#"<number variable="citation-number" form="roman"/>"#]
        let expected = ["[1: Reference 1, 2: Reference 2, 3: Reference 3]","[1/1, 2/2, 3/3]","[i, ii, iii]"]
        for (rule,text) in zip(rules,expected) { #expect(try output(cite([1,2,3]),style:style(rule:rule)).plainText() == text) }
        let marginOnlyNumber = #"<text variable="citation-number" display="left-margin"/><text value="same"/>"#
        #expect(try output(cite([1,2,3]),style:style(rule:marginOnlyNumber)).plainText() == "[same, same, same]")
        let literalOnly = #"<text value="same"/>"#
        #expect(try output(cite([1,2,3]),style:style(rule:literalOnly)).plainText() == "[same, same, same]")
        #expect(try output(cite([1,2,3]),style:style(rule:#"<number variable="citation-number"/>"#)).plainText() == "[1–3]")
    }
    @Test func renderedShapeIncludesConditionalLiteralsAndHiddenCitesStillEnterHistory() throws {
        let rule = #"<text variable="citation-number"/><choose><if position="subsequent"><text value=" again"/></if></choose>"#
        var registration = cite(Array(1...12)); registration.recordsHistory = false
        let result = try style(rule:rule).format(items:records(),citations:[registration,cite([1,2,3]),cite([2])],linkCitations:false)
        #expect(result.citations.map { $0.plainText() }.suffix(2) == ["[1–3]","[2 again]"])
        let mixed = try style(rule:rule).format(items:records(),citations:[registration,cite([2]),cite([1,2,3])],linkCitations:false)
        #expect(mixed.citations[2].plainText() == "[1, 2 again, 3]")
    }
    @Test func linkedEndpointsKeepTheirOwnTargetsAndDashStaysOutsideLinks() throws {
        let result = try output(cite([1,2,3]),style:style(),linked:true)
        #expect(HtmlInlineRenderer().render(result,context:.init()) == ##"[<a href="#r1" class="xref">1</a>–<a href="#r3" class="xref">3</a>]"##)
    }
    @Test func citationTransactionsRecomputeRunsAfterReplacement() throws {
        var session = try CSLCitationSession(style:style(sort:true),items:records(4),linkCitations:false)
        let initial = try session.update(id:"cluster",citation:cite([1,2,3]))
        #expect(initial.result.citations[0].plainText() == "[1–3]")
        let replaced = try session.update(id:"cluster",citation:cite([1,2]))
        #expect(replaced.result.citations[0].plainText() == "[1, 2]")
        #expect(replaced.changes.map(\.id) == ["cluster"])
        let restored = try session.update(id:"cluster",citation:cite([1,2,3,4]))
        #expect(restored.result.citations[0].plainText() == "[1–4]")
    }
    @Test(arguments:["year","year-suffix","year-suffix-ranged","unknown"])
    func unimplementedCollapseModesStillFailAtLoad(_ mode: String) {
        #expect(throws:CSLError.self) { try style(attributes:"collapse=\"\(mode)\"") }
    }
    @Test func collapsedCitationsReachEveryPublicationBackend() throws {
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:records(3))]),contexts:[.init(style:style())])
        let document = try processor.process(AdocParser().parse(text:"See cite:[r1,r2,r3].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains(backend == .html5 ? ">1</a>–<a " : ">1</link>–<link "))
            for title in ["Reference 1","Reference 2","Reference 3"] { #expect(rendered.contains(title)) }
        }
        let pdf = try NativePDFRenderer().render(document)
        let layout = try #require(JSONSerialization.jsonObject(with:pdf.layoutJSON) as? [String:Any])
        let entries = try #require(layout["bibliographyEntries"] as? [[String:Any]])
        #expect(entries.count == 3)
        #expect(String(decoding:pdf.layoutJSON,as:UTF8.self).contains("–"))
    }
}
