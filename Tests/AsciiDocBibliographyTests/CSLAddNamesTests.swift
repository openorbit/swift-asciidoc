// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL additional-name disambiguation")
struct CSLAddNamesTests {
    let helper = CSLYearSuffixTests()
    let names = #"<names variable="author"><name form="short" delimiter-precedes-et-al="never"/></names>"#
    func people(_ families: [String]) -> CSLValue { CSLNameLabelTests().people(families) }
    func item(_ id: String, _ families: [String], extra: [String:CSLValue] = [:]) throws -> CSLItem {
        try helper.item(id,extra:["author":people(families)].merging(extra,uniquingKeysWith: { _,new in new }))
    }
    func style(_ rule: String? = nil, bibliography: String? = nil, options: String = "", enabled: String = "true", suffixes: Bool = false, extra: String = "", sort: String = "") throws -> CSLStyle {
        let attrs = "et-al-min=\"3\" et-al-use-first=\"1\" \(options)"
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(extra)<citation \(attrs) disambiguate-add-names=\"\(enabled)\" disambiguate-add-year-suffix=\"\(suffixes)\"><layout delimiter=\"; \">\(rule ?? names)</layout></citation><bibliography \(attrs)>\(sort)<layout>\(bibliography ?? rule ?? names)</layout></bibliography></style>")
    }
    @Test func addsOnlyEnoughNamesAndReflectsThemInBibliographies() throws {
        let items = try [item("a",["Gray","Park","Lind"]),item("b",["Gray","Chen","Lind"]),item("c",["Smith","Park","Lind"])]
        let original = items
        let result = try helper.format(items,style:style())
        #expect(result.citations[0].plainText() == "Gray, Park et al.; Gray, Chen et al.; Smith et al.")
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray, Park et al.","Gray, Chen et al.","Smith et al."])
        #expect(items == original)
    }
    @Test func unsuccessfulAdditionsRevertAndResolvedSubsetsKeepUsefulNames() throws {
        let same = try [item("a",["Gray","Park","Lind"]),item("b",["Gray","Park","Lind"])]
        #expect(try helper.format(same,style:style()).citations[0].plainText() == "Gray et al.; Gray et al.")
        let items = try [item("a",["Gray","Park","Lind"]),item("b",["Gray","Chen","Lind"]),item("c",["Gray","Chen","Lind"])]
        #expect(try helper.format(items,style:style()).citations[0].plainText() == "Gray, Park et al.; Gray, Chen et al.; Gray, Chen et al.")
        let deeper = try [item("a",["Gray","Park","Lind"]),item("b",["Gray","Park","Chen"])]
        #expect(try helper.format(deeper,style:style()).citations[0].plainText() == "Gray, Park, Lind; Gray, Park, Chen")
    }
    @Test func triesNamesBeforeConditionalTextAndSuffixes() throws {
        let condition = #"<choose><if disambiguate="true"><text variable="title"/></if></choose>"#
        let date = #"<date variable="issued"><date-part name="year"/></date>"#
        let rule = "<group delimiter=\"|\">\(names)\(condition)\(date)</group>"
        let distinct = try [item("a",["Gray","Park","Lind"]),item("b",["Gray","Chen","Lind"])]
        #expect(try helper.format(distinct,style:style(rule,suffixes:true)).citations[0].plainText() == "Gray, Park et al.|2000; Gray, Chen et al.|2000")
        let same = try [item("a",["Gray","Park","Lind"]),item("b",["Gray","Park","Lind"])]
        #expect(try helper.format(same,style:style(rule,suffixes:true)).citations[0].plainText() == "Gray et al.|a|2000; Gray et al.|b|2000")
        let duplicates = try [item("a",["Gray","Park","Lind"],extra:["title":.string("Same")]),item("b",["Gray","Park","Lind"],extra:["title":.string("Same")])]
        #expect(try helper.format(duplicates,style:style(rule,suffixes:true)).citations[0].plainText() == "Gray et al.|Same|2000a; Gray et al.|Same|2000b")
    }
    @Test func useLastDoesNotRepeatTheLastNameWhenExpanding() throws {
        let rule = #"<names variable="author"><name form="short" et-al-use-last="true"/></names>"#
        let items = try [item("a",["Gray","Park","Lind","Smith"]),item("b",["Gray","Chen","Lind","Smith"])]
        #expect(try helper.format(items,style:style(rule)).citations[0].plainText() == "Gray, Park, … Smith; Gray, Chen, … Smith")
        let short = try [item("a",["Gray","Park","Smith"]),item("b",["Gray","Chen","Smith"])]
        #expect(try helper.format(short,style:style(rule)).citations[0].plainText() == "Gray, Park, Smith; Gray, Chen, Smith")
    }
    @Test func roleSubstitutionAndMultipleRolesUseIndependentCounts() throws {
        let fallback = #"<names variable="author"><name form="short" delimiter-precedes-et-al="never"/><substitute><names variable="editor"/></substitute></names>"#
        let items = try [item("a",[],extra:["editor":people(["Gray","Park","Lind"])]),item("b",[],extra:["editor":people(["Gray","Chen","Lind"])])]
        #expect(try helper.format(items,style:style(fallback)).citations[0].plainText() == "Gray, Park et al.; Gray, Chen et al.")
        let multiple = #"<names variable="author editor" delimiter=" / "><name form="short" delimiter-precedes-et-al="never"/></names>"#
        let roles = try [item("a",["Same","Same","Same"],extra:["editor":people(["Gray","Park","Lind"])]),item("b",["Same","Same","Same"],extra:["editor":people(["Gray","Chen","Lind"])])]
        #expect(try helper.format(roles,style:style(multiple)).citations[0].plainText() == "Same et al. / Gray, Park et al.; Same et al. / Gray, Chen et al.")
    }
    @Test func bibliographyCanAddFurtherNamesToKeepItsEntriesDistinguishable() throws {
        func full(_ second: String, last: String) -> CSLValue {
            .array([.object(["family":.string("Gray")]),.object(["family":.string("Park"),"given":.string(second)]),.object(["family":.string(last)])])
        }
        let items = try [item("a",[],extra:["author":full("Ada",last:"Lind")]),item("b",[],extra:["author":full("Beth",last:"Chen")])]
        let long = #"<names variable="author"><name delimiter-precedes-et-al="never"/></names>"#
        let result = try helper.format(items,style:style(long,bibliography:names))
        #expect(result.citations[0].plainText() == "Gray, Ada Park, Lind; Gray, Beth Park, Chen")
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray, Park, Lind","Gray, Park, Chen"])
    }
    @Test func expansionDoesNotAffectSortMacrosAndCanBeDisabled() throws {
        let items = try [item("b",["Gray","Park","Lind"]),item("a",["Gray","Chen","Lind"])]
        let extra = "<macro name=\"authors\">\(names)</macro>"
        let sorted = try style(extra:extra,sort:#"<sort><key macro="authors"/><key variable="id" sort="descending"/></sort>"#)
        let result = try helper.format(items,style:sorted)
        #expect(result.bibliography.map(\.id) == ["b","a"])
        #expect(try helper.format(items,style:style(enabled:"false")).citations[0].plainText() == "Gray et al.; Gray et al.")
        #expect(throws:CSLError.self) { try style(enabled:"yes") }
    }
    @Test func subsequentFormsAndUncitedItemsParticipateWithoutConsumingHistory() throws {
        let first = #"<text variable="title"/>"#
        let rule = "<choose><if position=\"first\">\(first)</if><else>\(names)</else></choose>"
        let items = try [item("a",["Gray","Park","Lind"]),item("b",["Gray","Chen","Lind"])]
        let style = try style(rule,options:#"et-al-subsequent-min="3" et-al-subsequent-use-first="1""#)
        let citations: [CSLCitation] = [.init(items:[.init(id:"a"),.init(id:"b")]),.init(items:[.init(id:"a"),.init(id:"b")])]
        let result = try style.format(items:items,citations:citations,linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["a; b","Gray, Park et al.; Gray, Chen et al."])
        let one = [CSLCitation(items:[.init(id:"a")]),CSLCitation(items:[.init(id:"a")])]
        #expect(try style.format(items:items,citations:one,includeUncited:true,linkCitations:false).citations.map { $0.plainText() } == ["a","Gray, Park et al."])
    }
    @Test func sessionsRecomputeNameExpansionAfterSelectionChanges() throws {
        let items = try [item("a",["Gray","Park","Lind"]),item("b",["Gray","Chen","Lind"])]
        var session = try CSLCitationSession(style:style(),items:items)
        _ = try session.update(id:"one",citation:.init(items:[.init(id:"a")]))
        let added = try session.update(id:"two",citation:.init(items:[.init(id:"b")]),before:[.init(id:"one")])
        #expect(added.result.citations[0].plainText() == "Gray, Park et al.")
        let removed = try session.reorder([.init(id:"one")])
        #expect(removed.result.citations[0].plainText() == "Gray et al.")
    }
    @Test func deepMacrosCanExpandAndRenderNames() throws {
        var macros = "<macro name=\"m0\">\(names)</macro>"
        for n in 1...12 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\"/></macro>" }
        let items = try [item("a",["Gray","Park","Lind"]),item("b",["Gray","Chen","Lind"])]
        #expect(try helper.format(items,style:style(#"<text macro="m12"/>"#,extra:macros)).citations[0].plainText() == "Gray, Park et al.; Gray, Chen et al.")
    }
    @Test func extraNamesReachAllPublicationBackends() throws {
        let items = try [item("a",["Gray","Park","Lind"]),item("b",["Gray","Chen","Lind"])]
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style())])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"Gray, Park et al.").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Gray, Park et al."))
    }
}
