// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL year collapsing")
struct CSLYearCollapseTests {
    let helper = CSLYearSuffixTests()
    let grouping = CSLCiteGroupingTests()
    let names = #"<names variable="author"><name form="short"/></names>"#
    let year = #"<date variable="issued"><date-part name="year"/></date>"#
    func style(_ rule: String? = nil, delimiter: String? = nil, options: String = "", sort: String = "", extra: String = "", note: Bool = false) throws -> CSLStyle {
        try grouping.style(delimiter:delimiter,sort:sort,rule:rule,note:note,extra:extra,options:"collapse=\"year\" \(options)")
    }
    @Test func collapsesRepeatedNamesAfterSortingAndGroupingWithoutChangingBibliography() throws {
        let records = try grouping.items(), original = records
        let result = try helper.format(records,style:style(sort:#"<sort><key variable="issued"/></sort>"#))
        #expect(result.citations[0].plainText() == "Park 1998; Chen 1999, 2002; Gray 2000, 2001")
        #expect(result.bibliography.map(\.id) == ["a","b","c","d","e"])
        #expect(records == original)
    }
    @Test func onlyTheFirstNamesElementAndItsOwnAffixesAreSuppressed() throws {
        let records = try [helper.item("a",extra:["editor":CSLNameLabelTests().people(["Gray"])]),helper.item("b",year:2001,extra:["editor":CSLNameLabelTests().people(["Gray"])])]
        let rule = #"<group delimiter=" | "><group><text value="by "/><names variable="author" prefix="(" suffix=")"><name form="short"/></names></group><names variable="editor"><name form="short"/></names><text variable="title"/><date variable="issued"><date-part name="year"/></date></group>"#
        #expect(try helper.format(records,style:style(rule)).citations[0].plainText() == "by (Gray) | Gray | a | 2000, Gray | b | 2001")
    }
    @Test func textMatchingTheAuthorElsewhereIsPreserved() throws {
        let records = try [helper.item("a",title:"Gray studies"),helper.item("b",title:"Gray studies",year:2001)]
        let rule = "<group delimiter=\" \">\(names)<text variable=\"title\"/>\(year)</group>"
        #expect(try helper.format(records,style:style(rule)).citations[0].plainText() == "Gray Gray studies 2000, Gray studies 2001")
    }
    @Test func nestedFallbackConsumptionSurvivesSuppressionOfItsWrapper() throws {
        let records = try [helper.item("a",extra:["author":.array([]),"publisher":.string("Same")]),helper.item("b",year:2001,extra:["author":.array([]),"publisher":.string("Same")])]
        let rule = #"<group delimiter=" "><group><names variable="author"><substitute><text variable="publisher"/></substitute></names></group><text variable="publisher" prefix="UNWANTED"/><date variable="issued"><date-part name="year"/></date></group>"#
        #expect(try helper.format(records,style:style(rule)).citations[0].plainText() == "Same 2000, 2001")
    }
    @Test func groupAndAfterCollapseDelimitersRetainTheirOwnScopes() throws {
        let records = Array(try grouping.items().prefix(3))
        #expect(try helper.format(records,style:style(delimiter:" / ",options:#"after-collapse-delimiter=" — ""#)).citations[0].plainText() == "Gray 2000 / 2001 — Chen 1999")
        #expect(try helper.format(records,style:style(delimiter:"",options:#"after-collapse-delimiter="""#)).citations[0].plainText() == "Gray 20002001Chen 1999")
        #expect(try helper.format(Array(records.prefix(2)),style:style(options:#"after-collapse-delimiter=" / ""#)).citations[0].plainText() == "Gray 2000; Chen 1999")
    }
    @Test func missingYearsDoNotAcquireInventedOutput() throws {
        let unknown: CSLValue = .object(["date-parts":.array([])])
        let records = try [helper.item("a"),helper.item("b",extra:["issued":unknown]),helper.item("c",year:2002)]
        #expect(try helper.format(records,style:style()).citations[0].plainText() == "Gray 2000, 2002")
        let first = try [helper.item("a",extra:["issued":unknown]),helper.item("b",year:2001)]
        #expect(try helper.format(first,style:style()).citations[0].plainText() == "Gray, 2001")
    }
    @Test func locatorsRichAffixesAndLinksRemainAttachedToEachVisibleCite() throws {
        let records = try [helper.item("a"),helper.item("b",year:2001)]
        let body = "<group delimiter=\", \"><group delimiter=\" \">\(names)\(year)</group><text variable=\"locator\"/></group>"
        let citation = CSLCitation(items:[.init(id:"a",locator:"5"),.init(id:"b",locator:"9",prefix:"<i>see</i> ",suffix:"!")])
        let result = try style(body).format(items:records,citations:[citation])
        #expect(result.citations[0].plainText() == "Gray 2000, 5, see 2001, 9!")
        let links = result.citations[0].compactMap { node -> (String,String)? in if case .xref(let target,let children,_) = node { return (target.raw,children.plainText()) }; return nil }
        #expect(links.map(\.0) == ["a","b"])
        #expect(links.map(\.1) == ["Gray 2000, 5","see 2001, 9!"])
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()).contains("<em>see</em>"))
        #expect(citation.items[1].prefix == "<i>see</i> ")
        let separated = try style(body,options:#"after-collapse-delimiter=" / ""#).format(items:records,citations:[citation],linkCitations:false)
        #expect(separated.citations[0].plainText() == "Gray 2000, 5 / see 2001, 9!")
    }
    @Test func yearSuffixesAndGivenNameDisambiguationAreComputedBeforeCollapse() throws {
        let records = try [helper.item("a"),helper.item("b")]
        #expect(try helper.format(records,style:style(options:#"disambiguate-add-year-suffix="true""#)).citations[0].plainText() == "Gray 2000a, 2000b")
        let given = CSLByCiteGivenNameTests()
        let authors = try [given.item("a",given:"Ada"),given.item("b",given:"Beth"),given.item("c",given:"Ada")]
        let rule = #"<group delimiter=" "><names variable="author"><name form="short" initialize-with=". "/></names><date variable="issued"><date-part name="year"/></date></group>"#
        #expect(try helper.format(authors,style:style(rule,options:#"disambiguate-add-givenname="true""#)).citations[0].plainText() == "A. Gray 2000, 2000; B. Gray 2000")
    }
    @Test func suffixAssignmentUsesBibliographyOrderWhileUnsortedCitesKeepInputOrder() throws {
        let records = try [helper.item("b"),helper.item("a")]
        let xml = #"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation collapse="year" disambiguate-add-year-suffix="true"><layout delimiter="; "><group delimiter=" "><names variable="author"><name form="short"/></names><date variable="issued"><date-part name="year"/></date></group></layout></citation><bibliography><sort><key variable="title"/></sort><layout><text variable="title"/></layout></bibliography></style>"#
        let result = try helper.format(records,style:CSLStyle(xml:xml))
        #expect(result.citations[0].plainText() == "Gray 2000b, 2000a")
        #expect(result.bibliography.map(\.id) == ["a","b"])
    }
    @Test func suppressedDateFallbackDoesNotConsumeTheFirstVisibleYearSuffix() throws {
        let original: CSLValue = .object(["date-parts":.array([.array([.number(2001)])])])
        let records = try [helper.item("a",extra:["author":.array([]),"original-date":original]),helper.item("b",extra:["author":.array([]),"original-date":original])]
        let body = #"<group delimiter=" "><names variable="author"><substitute><date variable="issued"><date-part name="year"/></date></substitute></names><date variable="original-date"><date-part name="year"/></date></group>"#
        let style = try self.style(body,options:#"disambiguate-add-year-suffix="true""#)
        let result = try style.format(items:records,citations:[.init(items:[.init(id:"a"),.init(id:"a")]),.init(items:[.init(id:"b")])],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["2000a 2001, 2001a","2000b 2001"])
    }
    @Test func firstSubsequentHistoryAndSessionEditsRemainIndependentOfDisplayCollapse() throws {
        let records = Array(try grouping.items().prefix(3))
        let body = names + year + #"<choose><if position="first"><text value=":F"/></if><else><text value=":S"/></else></choose>"#
        let style = try self.style(body)
        let cluster = CSLCitation(items:[.init(id:"a"),.init(id:"b"),.init(id:"c"),.init(id:"a")])
        let result = try style.format(items:records,citations:[cluster,.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["Gray2000:F, 2001:F, 2000:S; Chen1999:F","Gray2000:S"])
        var session = try CSLCitationSession(style:style,items:records,linkCitations:false)
        _ = try session.update(id:"one",citation:cluster)
        let edit = try session.update(id:"one",citation:.init(items:[.init(id:"b"),.init(id:"c"),.init(id:"a")]))
        #expect(edit.result.citations[0].plainText() == "Chen1999:F; Gray2001:F, 2000:F")
    }
    @Test func deepMacrosAndNoteStylesKeepTheirScope() throws {
        var macros = "<macro name=\"m0\">\(names)</macro>"
        for n in 1...12 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\"/></macro>" }
        let records = try [helper.item("a"),helper.item("b",year:2001)]
        #expect(try helper.format(records,style:style(#"<group delimiter=" "><text macro="m12"/><date variable="issued"><date-part name="year"/></date></group>"#,extra:macros)).citations[0].plainText() == "Gray 2000, 2001")
        #expect(try helper.format(records,style:style(note:true)).citations[0].plainText() == "Gray 2000; 2001")
    }
    @Test func noteStyleCollapseUsesAdjacentNamesWithoutReordering() throws {
        let records = try [helper.item("a"),helper.item("b",year:1999,family:"Chen"),helper.item("c",year:2001),helper.item("d",year:2002)]
        #expect(try helper.format(records,style:style(note:true)).citations[0].plainText() == "Gray 2000; Chen 1999; Gray 2001; 2002")
        #expect(try helper.format(records,style:style(delimiter:" / ",note:true)).citations[0].plainText() == "Gray 2000; Chen 1999; Gray 2001 / 2002")
        #expect(try helper.format(records,style:style(sort:#"<sort><key variable="issued"/></sort>"#,note:true)).citations[0].plainText() == "Chen 1999; Gray 2000; 2001; 2002")
        #expect(try helper.format(records,style:grouping.style(note:true)).citations[0].plainText() == "Gray 2000; Chen 1999; Gray 2001, Gray 2002")
    }
    @Test func collapsedYearsReachAllBackendsWhileBibliographyCitationsKeepNames() throws {
        let records = try [helper.item("a"),helper.item("b",year:2001)]
        let style = try self.style()
        let result = try helper.format(records,style:style)
        #expect(result.bibliography.map { $0.citation.plainText() } == ["Gray 2000","Gray 2001"])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:records)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("2001"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("2001"))
    }
}
