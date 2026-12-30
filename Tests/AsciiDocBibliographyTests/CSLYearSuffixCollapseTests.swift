// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL year suffix collapsing")
struct CSLYearSuffixCollapseTests {
    let helper = CSLYearSuffixTests()
    let grouping = CSLCiteGroupingTests()
    func style(_ body: String? = nil, options: String = "", enabled: Bool = true) throws -> CSLStyle {
        try grouping.style(delimiter:nil,rule:body,options:"collapse=\"year-suffix\" disambiguate-add-year-suffix=\"\(enabled)\" \(options)")
    }
    @Test func implicitSuffixesKeepTheirYearGroupsAndBibliography() throws {
        let records = try [helper.item("a"),helper.item("b"),helper.item("c",year:2001),helper.item("d",family:"Chen")]
        let result = try helper.format(records,style:style(options:#"year-suffix-delimiter="," after-collapse-delimiter=" / ""#))
        #expect(result.citations[0].plainText() == "Gray 2000a,b, 2001 / Chen 2000")
        #expect(result.bibliography.map(\.id) == ["a","b","c","d"])
    }
    @Test(arguments:["",",","  /  "])
    func explicitDelimiterRetainsEmptyAndWhitespace(_ delimiter: String) throws {
        let records = try [helper.item("a"),helper.item("b")]
        #expect(try helper.format(records,style:style(options:"year-suffix-delimiter=\"\(delimiter)\"")).citations[0].plainText() == "Gray 2000a"+delimiter+"b")
    }
    @Test func defaultDelimiterComesFromLayoutAndExplicitSuffixesRemainSemantic() throws {
        let records = try [helper.item("a"),helper.item("b")]
        #expect(try helper.format(records,style:style()).citations[0].plainText() == "Gray 2000a; b")
        let body = #"<group delimiter=" "><names variable="author"><name form="short"/></names><group><date variable="issued"><date-part name="year"/></date><text variable="year-suffix" font-style="italic"/></group></group>"#
        let result = try helper.format(records,style:style(body,options:#"year-suffix-delimiter=",""#))
        #expect(result.citations[0].plainText() == "Gray 2000a,b")
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()).contains("<em>b</em>"))
    }
    @Test func locatorsBreakSuffixRunsAndLinksAndAffixesRemainAttached() throws {
        let records = try [helper.item("a"),helper.item("b"),helper.item("c"),helper.item("d")]
        let body = #"<group delimiter=", "><group delimiter=" "><names variable="author"><name form="short"/></names><date variable="issued"><date-part name="year"/></date></group><text variable="locator"/></group>"#
        let cites = CSLCitation(items:[.init(id:"a"),.init(id:"b",locator:"5"),.init(id:"c"),.init(id:"d",prefix:"<i>see</i> ",suffix:"!")])
        let result = try style(body,options:#"year-suffix-delimiter=",""#).format(items:records,citations:[cites])
        #expect(result.citations[0].plainText() == "Gray 2000a, 2000b, 5, 2000c,see d!")
        let links = result.citations[0].compactMap { node -> String? in if case .xref(_,let children,_) = node { return children.plainText() }; return nil }
        #expect(links == ["Gray 2000a","2000b, 5","2000c","see d!"])
    }
    @Test func disabledDisambiguationFallsBackToYearCollapse() throws {
        let records = try [helper.item("a"),helper.item("b")]
        #expect(try helper.format(records,style:style(enabled:false)).citations[0].plainText() == "Gray 2000, 2000")
    }
    @Test func dateOnlyStylesCanCollapseAndDoNotAlterIdenticalTitleText() throws {
        let records = try [helper.item("a",title:"2000"),helper.item("b",title:"2000")]
        let date = #"<date variable="issued"><date-part name="year" font-style="italic"/></date>"#
        #expect(try helper.format(records,style:style(date,options:#"year-suffix-delimiter=",""#)).citations[0].plainText() == "2000a,b")
        let body = "<group delimiter=\" \"><names variable=\"author\"><name form=\"short\"/></names><text variable=\"title\"/>\(date)</group>"
        #expect(try helper.format(records,style:style(body,options:#"year-suffix-delimiter=",""#)).citations[0].plainText() == "Gray 2000 2000a,2000 b")
    }
    @Test func explicitGroupDelimiterIsUsedUnlessSuffixDelimiterOverridesIt() throws {
        let records = try [helper.item("a"),helper.item("b")]
        #expect(try helper.format(records,style:style(options:#"cite-group-delimiter=",""#)).citations[0].plainText() == "Gray 2000a,b")
        #expect(try helper.format(records,style:style(options:#"cite-group-delimiter="," year-suffix-delimiter=" / ""#)).citations[0].plainText() == "Gray 2000a / b")
    }
    @Test func unavailableSuffixesDoNotSuppressYears() throws {
        let records = try [helper.item("a"),helper.item("b")]
        // A reachable explicit call disables automatic placement, even when its
        // branch is not selected. No rendered suffix means no suffix-only cite.
        let body = grouping.names + grouping.year + #"<choose><if type="book"><text variable="year-suffix"/></if></choose>"#
        let recordsWithoutBook = try records.map { try CSLItem(fields:$0.fields.merging(["type":.string("article-journal")]) { _,new in new }) }
        #expect(try helper.format(recordsWithoutBook,style:style(body)).citations[0].plainText() == "Gray2000, 2000")
    }
    @Test func literalMissingAndRangedDatesDoNotBecomeSuffixOnly() throws {
        let literal: CSLValue = .object(["literal":.string("circa 2000")])
        let ranged: CSLValue = .object(["date-parts":.array([.array([.number(2000)]),.array([.number(2001)])])])
        for date in [literal,ranged,.object(["date-parts":.array([])])] {
            let records = try [helper.item("a",extra:["issued":date]),helper.item("b",extra:["issued":date])]
            let result = try helper.format(records,style:style()).citations[0].plainText()
            if date == literal { #expect(result == "Gray circa 2000, circa 2000") }
            else if date == ranged { #expect(result == "Gray 2000a–2001, 2000b–2001") }
            else { #expect(result == "Gray") }
        }
    }
    @Test func suffixesPastZRemainSeparateAndSessionEditsRecomputeThem() throws {
        let records = try (0..<28).map { try helper.item("id"+String($0)) }
        let style = try self.style(options:#"year-suffix-delimiter=",""#)
        let result = try helper.format(records,style:style).citations[0].plainText()
        #expect(result.hasPrefix("Gray 2000a,b,c,"))
        #expect(result.hasSuffix(",z,aa,ab"))
        var session = try CSLCitationSession(style:style,items:Array(records.prefix(2)),linkCitations:false)
        _ = try session.update(id:"one",citation:.init(items:[.init(id:"id0"),.init(id:"id1")]))
        let edit = try session.update(id:"one",citation:.init(items:[.init(id:"id1")]))
        #expect(edit.result.citations[0].plainText() == "Gray 2000")
    }
    @Test func deepMacrosRetainImplicitSuffixStyling() throws {
        var macros = #"<macro name="m0"><date variable="issued"><date-part name="year" font-style="italic"/></date></macro>"#
        for n in 1...12 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\"/></macro>" }
        let style = try grouping.style(delimiter:nil,rule:grouping.names + #"<text macro="m12"/>"#,extra:macros,options:#"collapse="year-suffix" disambiguate-add-year-suffix="true" year-suffix-delimiter=",""#)
        let result = try helper.format([helper.item("a"),helper.item("b")],style:style).citations[0]
        #expect(result.plainText() == "Gray2000a,b")
        #expect(HtmlInlineRenderer().render(result,context:.init()).contains("<em>b</em>"))
    }
    @Test func suffixCollapsingReachesAllPublicationBackends() throws {
        let records = try [helper.item("a"),helper.item("b")]
        let style = try self.style(options:#"year-suffix-delimiter=",""#)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:records)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains(">b<"))
            #expect(output.contains("2000a"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("2000a"))
    }

    @Test func dateOnlyStylesWithDisambiguationDisabledKeepLayoutDelimiters() throws {
        let records = try [helper.item("a"),helper.item("b")]
        #expect(try helper.format(records,style:style(grouping.year,enabled:false)).citations[0].plainText() == "2000; 2000")
    }
    @Test func suppressedNameDatesDoNotChangeTheVisibleDateDelimiter() throws {
        let original: CSLValue = .object(["date-parts":.array([.array([.number(2001)])])])
        let records = try [helper.item("a",extra:["author":.array([]),"original-date":original]),helper.item("b",extra:["author":.array([]),"original-date":original])]
        let body = #"<group delimiter=" "><names variable="author"><substitute><date variable="issued"><date-part name="year"/></date></substitute></names><date variable="original-date"><date-part name="year"/></date></group>"#
        let result = try style(body,options:#"year-suffix-delimiter="/""#).format(items:records,citations:[.init(items:[.init(id:"a"),.init(id:"a")]),.init(items:[.init(id:"b")])],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["2000a 2001, 2001a","2000b 2001"])
    }

}
