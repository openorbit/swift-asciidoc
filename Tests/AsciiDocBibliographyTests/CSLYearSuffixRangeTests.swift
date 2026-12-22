// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL year suffix ranges")
struct CSLYearSuffixRangeTests {
    let helper = CSLYearSuffixTests()
    let grouping = CSLCiteGroupingTests()
    func records(_ count: Int) throws -> [CSLItem] {
        try (0..<count).map { try helper.item(String($0),title:String(format:"%03d",$0)) }
    }
    func style(_ body: String? = nil, options: String = "", enabled: Bool = true, note: Bool = false, extra: String = "") throws -> CSLStyle {
        let body = body ?? "<group delimiter=\" \">\(grouping.names)\(grouping.year)</group>"
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(note ? "note" : "in-text")\">\(extra)<citation collapse=\"year-suffix-ranged\" disambiguate-add-year-suffix=\"\(enabled)\" year-suffix-delimiter=\",\" \(options)><layout delimiter=\"; \">\(body)</layout></citation><bibliography><sort><key variable=\"title\"/></sort><layout><text variable=\"title\"/></layout></bibliography></style>")
    }
    func output(_ indices: [Int], records: [CSLItem], style: CSLStyle) throws -> [AdocInline] {
        try style.format(items:records,citations:[.init(items:indices.map { .init(id:String($0)) })],includeUncited:true,linkCitations:false).citations[0]
    }
    @Test func rangesRequireThreeIncreasingConsecutiveGeneratedSuffixes() throws {
        let records = try records(7), original = records, style = try style()
        #expect(try output([0,1],records:records,style:style).plainText() == "Gray 2000a,b")
        #expect(try output([0,1,2],records:records,style:style).plainText() == "Gray 2000a–c")
        #expect(try output([0,1,2,4,5,6],records:records,style:style).plainText() == "Gray 2000a–c,e–g")
        #expect(try output([0,2,3,4,6],records:records,style:style).plainText() == "Gray 2000a,c–e,g")
        #expect(try output([2,1,0],records:records,style:style).plainText() == "Gray 2000c,b,a")
        #expect(try output([0,0,1,2],records:records,style:style).plainText() == "Gray 2000a,a–c")
        #expect(records == original)
    }
    @Test func dateOnlyStylesAndSuffixesPastZUseAssignedNumbers() throws {
        let records = try records(29)
        #expect(try output([24,25,26,27,28],records:records,style:style()).plainText() == "Gray 2000y–ac")
        #expect(try output([0,1,2],records:records,style:style(grouping.year)).plainText() == "2000a–c")
    }
    @Test func explicitAndImplicitSuffixStylesArePreserved() throws {
        let records = try records(3)
        let implicit = grouping.names + #"<date variable="issued" prefix=" "><date-part name="year" font-style="italic"/></date>"#
        // The date's own prefix remains attached to each suffix, so these are
        // deliberately kept separate rather than losing repeated affixes.
        #expect(try helper.format(records,style:style(implicit)).citations[0].plainText() == "Gray 2000a, b, c")
        let explicit = #"<group delimiter=" "><names variable="author"><name form="short"/></names><group><date variable="issued"><date-part name="year"/></date><text variable="year-suffix" font-style="italic"/></group></group>"#
        let nodes = try helper.format(records,style:style(explicit)).citations[0]
        #expect(nodes.plainText() == "Gray 2000a–c")
        #expect(HtmlInlineRenderer().render(nodes,context:.init()).contains("<em>c</em>"))
    }
    @Test func formattingAndAdditionalFieldsBreakRanges() throws {
        let records = try records(3).enumerated().map { index, item in
            try CSLItem(fields:item.fields.merging(index == 1 ? ["volume":.string("1")] : [:]) { _,new in new })
        }
        let prefix = #"<group delimiter=" "><names variable="author"><name form="short"/></names><group><date variable="issued"><date-part name="year"/></date>"#
        let fonts = prefix + #"<choose><if variable="volume"><text variable="year-suffix" font-style="italic"/></if><else><text variable="year-suffix"/></else></choose></group></group>"#
        #expect(try helper.format(records,style:style(fonts)).citations[0].plainText() == "Gray 2000a,b,c")
        let fields = #"<group delimiter=" "><names variable="author"><name form="short"/></names><text variable="title"/><date variable="issued"><date-part name="year"/></date></group>"#
        #expect(try helper.format(records,style:style(fields)).citations[0].plainText() == "Gray 000 2000, 001 2000, 002 2000")
    }
    @Test func uppercaseSuffixesAreRangedWithoutChangingTheirCase() throws {
        let body = #"<group delimiter=" "><names variable="author"><name form="short"/></names><group><date variable="issued"><date-part name="year"/></date><text variable="year-suffix" text-case="uppercase"/></group></group>"#
        #expect(try helper.format(records(3),style:style(body)).citations[0].plainText() == "Gray 2000A–C")
    }
    @Test func locatorsAndRichOccurrenceAffixesKeepIndividualCites() throws {
        let records = try records(7)
        let body = #"<group delimiter=", "><group delimiter=" "><names variable="author"><name form="short"/></names><date variable="issued"><date-part name="year"/></date></group><text variable="locator"/></group>"#
        let citation = CSLCitation(items:[.init(id:"0"),.init(id:"1"),.init(id:"2",locator:"5"),.init(id:"3"),.init(id:"4"),.init(id:"5"),.init(id:"6",suffix:"!")])
        let result = try style(body).format(items:records,citations:[citation],linkCitations:false)
        #expect(result.citations[0].plainText() == "Gray 2000a,b, 2000c, 5, 2000d–f,g!")
        let affixed = CSLCitation(items:[.init(id:"0"),.init(id:"1",prefix:"<i>see</i> "),.init(id:"2")])
        #expect(try style().format(items:Array(records.prefix(3)),citations:[affixed],linkCitations:false).citations[0].plainText() == "Gray 2000a,see b,c")
    }
    @Test func endpointLinksRemainSeparateAndBibliographyHelperCitesStayComplete() throws {
        let records = try records(3)
        let result = try style().format(items:records,citations:[.init(items:records.map { .init(id:$0.id) })])
        let links = result.citations[0].compactMap { node -> (String,String)? in if case .xref(let target,let children,_) = node { return (target.raw,children.plainText()) }; return nil }
        #expect(links.map(\.0) == ["0","2"])
        #expect(links.map(\.1) == ["Gray 2000a","c"])
        #expect(result.bibliography.map { $0.citation.plainText() } == ["Gray 2000a","Gray 2000b","Gray 2000c"])
    }
    @Test func differentYearsAndAuthorsKeepTheirOwnGroupsAndDelimiters() throws {
        let records = try [helper.item("0"),helper.item("1"),helper.item("2"),helper.item("3",year:2001),helper.item("4",year:2001),helper.item("5",year:2001),helper.item("6",family:"Chen")]
        #expect(try helper.format(records,style:style(options:#"after-collapse-delimiter=" / ""#)).citations[0].plainText() == "Gray 2000a–c, 2001a–c / Chen 2000")
        #expect(try helper.format(records,style:style(enabled:false)).citations[0].plainText() == "Gray 2000, 2000, 2000, 2001, 2001, 2001; Chen 2000")
    }
    @Test func noteStylesKeepNonadjacentAuthorRunsSeparate() throws {
        let records = try [helper.item("0"),helper.item("1",family:"Chen"),helper.item("2"),helper.item("3"),helper.item("4")]
        #expect(try helper.format(records,style:style(note:true)).citations[0].plainText() == "Gray 2000a; Chen 2000; Gray 2000b–d")
    }
    @Test func sessionEditsRecomputeRangesAndPreserveSourceHistory() throws {
        let body = grouping.names + grouping.year + #"<choose><if position="subsequent"><text value=":S"/></if></choose>"#
        var session = try CSLCitationSession(style:style(body),items:records(3),linkCitations:false)
        let cluster = CSLCitation(items:[.init(id:"0"),.init(id:"1"),.init(id:"2")])
        let first = try session.update(id:"one",citation:cluster)
        #expect(first.result.citations[0].plainText() == "Gray2000a–c")
        let next = try session.update(id:"two",citation:.init(items:[.init(id:"1")]),before:[.init(id:"one")])
        #expect(next.result.citations[1].plainText() == "Gray2000b:S")
        let edited = try session.update(id:"one",citation:.init(items:[.init(id:"0"),.init(id:"2")]),after:[.init(id:"two")])
        #expect(edited.result.citations[0].plainText() == "Gray2000a,c")
    }
    @Test func deepMacrosAndAllPublicationBackendsRenderRanges() throws {
        var macros = #"<macro name="m0"><group delimiter=" "><names variable="author"><name form="short"/></names><date variable="issued"><date-part name="year"/></date></group></macro>"#
        for n in 1...12 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\"/></macro>" }
        let style = try self.style(#"<text macro="m12"/>"#,extra:macros), records = try records(3)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:records)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[0,1,2].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("2000a"))
            #expect(output.contains("–"))
            #expect(output.contains(">c<"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("–"))
    }
    @Test func multiLetterSuffixCaseDifferencesPreventRanges() throws {
        let records = try records(29).enumerated().map { index, item in
            try CSLItem(fields:item.fields.merging(index == 27 ? ["volume":.string("1")] : [:]) { _,new in new })
        }
        let body = #"<group delimiter=" "><names variable="author"><name form="short"/></names><group><date variable="issued"><date-part name="year"/></date><choose><if variable="volume"><text variable="year-suffix" text-case="uppercase"/></if><else><text variable="year-suffix" text-case="capitalize-first"/></else></choose></group></group>"#
        #expect(try output([26,27,28],records:records,style:style(body)).plainText() == "Gray 2000Aa,AB,Ac")
    }

}
