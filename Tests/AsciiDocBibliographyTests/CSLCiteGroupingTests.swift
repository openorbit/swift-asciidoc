// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL citation grouping")
struct CSLCiteGroupingTests {
    let helper = CSLYearSuffixTests()
    let names = #"<names variable="author"><name form="short"/></names>"#
    let year = #"<date variable="issued"><date-part name="year"/></date>"#
    func items() throws -> [CSLItem] {
        try [helper.item("a",year:2000,family:"Gray"),helper.item("b",year:1999,family:"Chen"),helper.item("c",year:2001,family:"Gray"),helper.item("d",year:1998,family:"Park"),helper.item("e",year:2002,family:"Chen")]
    }
    func style(delimiter: String? = ", ", sort: String = "", rule: String? = nil, note: Bool = false, extra: String = "", options: String = "") throws -> CSLStyle {
        let attributes = delimiter.map { "cite-group-delimiter=\"\($0)\"" } ?? ""
        let body = rule ?? "<group delimiter=\" \">\(names)\(year)</group>"
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(note ? "note" : "in-text")\">\(extra)<citation \(attributes) \(options)>\(sort)<layout delimiter=\"; \">\(body)</layout></citation><bibliography><layout><text variable=\"title\"/></layout></bibliography></style>")
    }
    @Test func groupsKeepFirstLocationsAndRelativeOrderWithoutSuppressingNames() throws {
        let records = try items(), original = records
        let result = try helper.format(records,style:style())
        #expect(result.citations[0].plainText() == "Gray 2000, Gray 2001; Chen 1999, Chen 2002; Park 1998")
        #expect(result.bibliography.map(\.id) == ["a","b","c","d","e"])
        #expect(records == original)
        #expect(try helper.format(records,style:style(delimiter:nil)).citations[0].plainText() == "Gray 2000; Chen 1999; Gray 2001; Park 1998; Chen 2002")
    }
    @Test func citationSortingRunsBeforeGrouping() throws {
        let result = try helper.format(items(),style:style(sort:#"<sort><key variable="issued"/></sort>"#))
        #expect(result.citations[0].plainText() == "Park 1998; Chen 1999, Chen 2002; Gray 2000, Gray 2001")
    }
    @Test(arguments:["",",","  /  ","&#xA0;•&#xA0;"])
    func groupDelimiterPreservesExplicitEmptyAndWhitespace(_ delimiter: String) throws {
        let records = Array(try items().prefix(3))
        let decoded = CSLInputMarkup.decode(delimiter)
        #expect(try helper.format(records,style:style(delimiter:delimiter)).citations[0].plainText() == "Gray 2000"+decoded+"Gray 2001; Chen 1999")
    }
    @Test func onlyTheFirstRenderedNamesElementControlsTheGroup() throws {
        let records = try items().prefix(3).map { record in try CSLItem(fields:record.fields.merging(["editor":CSLNameLabelTests().people(["Same"])]) { _,new in new }) }
        let body = "<group delimiter=\" \">\(names)<names variable=\"editor\"><name form=\"short\"/></names>\(year)</group>"
        #expect(try helper.format(records,style:style(rule:body)).citations[0].plainText() == "Gray Same 2000, Gray Same 2001; Chen Same 1999")
        let noNames = "<text variable=\"title\"/><text value=\" \"/>\(year)"
        #expect(try helper.format(records,style:style(rule:noNames)).citations[0].plainText() == "a 2000; b 1999; c 2001")
    }
    @Test func nameSubstitutesIncludingFieldFallbacksParticipate() throws {
        let records = try [helper.item("a",extra:["author":.array([]),"editor":CSLNameLabelTests().people(["Gray"])]),helper.item("b",family:"Chen"),helper.item("c",extra:["author":.array([]),"publisher":.string("Gray")])]
        let body = #"<group delimiter=" "><names variable="author"><name form="short"/><substitute><names variable="editor"/><text variable="publisher"/></substitute></names><text variable="title"/></group>"#
        #expect(try helper.format(records,style:style(rule:body)).citations[0].plainText() == "Gray a, Gray c; Chen b")
    }
    @Test func groupingUsesTheDisambiguatedDisplayRatherThanRawFamilyNames() throws {
        let people = CSLByCiteGivenNameTests()
        let records = try [people.item("a",given:"Ada"),people.item("b",given:"Beth"),people.item("c",given:"Ada")]
        #expect(try helper.format(records,style:style(rule:names+year)).citations[0].plainText() == "Gray2000, Gray2000, Gray2000")
        let expandedNames = #"<names variable="author"><name form="short" initialize-with=". "/></names>"#
        #expect(try helper.format(records,style:style(rule:expandedNames+year,options:#"disambiguate-add-givenname="true""#)).citations[0].plainText() == "A. Gray2000, A. Gray2000; B. Gray2000")
    }
    @Test func linksLocatorsAndOccurrenceAffixesMoveWithTheirCite() throws {
        let records = Array(try items().prefix(3))
        let style = try self.style(rule:names+year+#"<text variable="locator" prefix=":"/>"#)
        let citation = CSLCitation(items:[.init(id:"a"),.init(id:"b"),.init(id:"c",locator:"9",prefix:"<i>see</i> ",suffix:"!")])
        let result = try style.format(items:records,citations:[citation])
        #expect(result.citations[0].plainText() == "Gray2000, see Gray2001:9!; Chen1999")
        let targets = result.citations[0].compactMap { node -> String? in if case .xref(let target,_,_) = node { return target.raw }; return nil }
        #expect(targets == ["a","c","b"])
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()).contains("<em>see</em>"))
        #expect(citation.items.map(\.id) == ["a","b","c"])
    }
    @Test func noteStylesDoNotRegroupAndNumericRangesStillCollapse() throws {
        let records = Array(try items().prefix(3))
        #expect(try helper.format(records,style:style(note:true)).citations[0].plainText() == "Gray 2000; Chen 1999; Gray 2001")
        #expect(try helper.format(records,style:style(rule:#"<text variable="citation-number"/>"#,options:#"collapse="citation-number""#)).citations[0].plainText() == "1–3")
    }
    @Test func sessionsRecomputeGroupsAndDeepMacrosKeepTheirNames() throws {
        let records = Array(try items().prefix(3))
        var macros = "<macro name=\"m0\">\(names)</macro>"
        for n in 1...12 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\"/></macro>" }
        let style = try self.style(rule:#"<text macro="m12"/><text variable="title"/>"#,extra:macros)
        var session = try CSLCitationSession(style:style,items:records,linkCitations:false)
        let first = try session.update(id:"one",citation:.init(items:records.map { .init(id:$0.id) }))
        #expect(first.result.citations[0].plainText() == "Graya, Grayc; Chenb")
        let edit = try session.update(id:"one",citation:.init(items:[.init(id:"b"),.init(id:"c"),.init(id:"a")]))
        #expect(edit.result.citations[0].plainText() == "Chenb; Grayc, Graya")
    }
    @Test func abbreviationGroupsIdenticalDisplayEvenWhenHiddenCoauthorsDiffer() throws {
        let people = CSLByCiteGivenNameTests()
        let records = try [helper.item("a",extra:["author":people.people([("Gray","Ada"),("One","First"),("Two","Second")])]),helper.item("b",family:"Chen"),helper.item("c",extra:["author":people.people([("Gray","Ada"),("Three","Third"),("Four","Fourth")])])]
        let body = #"<names variable="author"><name form="short" et-al-min="3" et-al-use-first="1" delimiter-precedes-et-al="never"/></names><text variable="title" prefix=":"/>"#
        #expect(try helper.format(records,style:style(rule:body)).citations[0].plainText() == "Gray et al.:a, Gray et al.:c; Chen:b")
    }
    @Test func regroupingDoesNotChangeSourceOccurrencePositionsOrHistory() throws {
        let records = Array(try items().prefix(3))
        let body = names + #"<text variable="title"/><choose><if position="first"><text value=":F"/></if><else><text value=":S"/></else></choose>"#
        let cluster = CSLCitation(items:[.init(id:"a"),.init(id:"b"),.init(id:"c"),.init(id:"a")])
        let result = try style(rule:body).format(items:records,citations:[cluster,.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["Graya:F, Grayc:F, Graya:S; Chenb:F","Graya:S"])
    }
    @Test func groupedCitationOutputReachesEveryBackend() throws {
        let records = Array(try items().prefix(3))
        let style = try self.style()
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:records)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b,c].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.range(of:"Gray 2001")!.lowerBound < output.range(of:"Chen 1999")!.lowerBound)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Gray"))
    }
}
