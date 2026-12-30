// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL year-suffix disambiguation")
struct CSLYearSuffixTests {
    let rule = #"<names variable="author"><name form="short"/></names><date variable="issued" prefix=" "><date-part name="year"/></date>"#
    func item(_ id: String, title: String? = nil, year: Int = 2000, family: String = "Gray", extra: [String:CSLValue] = [:]) throws -> CSLItem {
        var fields: [String:CSLValue] = ["id":.string(id),"type":.string("book"),"title":.string(title ?? id),"author":.array([.object(["family":.string(family)])]),"issued":.object(["date-parts":.array([.array([.number(Decimal(year))])])])]
        fields.merge(extra) { _, value in value }
        return try CSLItem(fields:fields)
    }
    func style(_ citation: String? = nil, bibliography: String? = nil, sort: String = "", citationSort: String = "", extra: String = "", enabled: String = "true", hasBibliography: Bool = true) throws -> CSLStyle {
        let bib = hasBibliography ? "<bibliography>\(sort)<layout>\(bibliography ?? rule)</layout></bibliography>" : ""
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(extra)<citation disambiguate-add-year-suffix=\"\(enabled)\">\(citationSort)<layout delimiter=\"; \">\(citation ?? rule)</layout></citation>\(bib)</style>")
    }
    func format(_ items: [CSLItem], style: CSLStyle) throws -> CSLResult {
        try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })],linkCitations:false)
    }
    @Test func assignsOnlyAmbiguousCitationsInBibliographyOrderAndPreservesSource() throws {
        let items = try [item("b"),item("a"),item("c",year:2001),item("d",family:"Chen")]
        let original = items
        let result = try format(items,style:style(sort:#"<sort><key variable="title"/></sort>"#))
        #expect(result.citations[0].plainText() == "Gray 2000b; Gray 2000a; Gray 2001; Chen 2000")
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray 2000a","Gray 2000b","Gray 2001","Chen 2000"])
        #expect(result.bibliography.map { $0.citation.plainText() } == result.bibliography.map { $0.body.plainText() })
        #expect(items == original)
    }
    @Test func uncitedEntriesAndHiddenBibliographiesParticipateButRepeatedIDsDoNotCollide() throws {
        let items = try [item("b"),item("a")]
        let style = try style(sort:#"<sort><key variable="title"/></sort>"#)
        let citations: [CSLCitation] = [.init(items:[.init(id:"b"),.init(id:"b")])]
        #expect(try style.format(items:items,citations:citations,linkCitations:false).citations[0].plainText() == "Gray 2000; Gray 2000")
        let result = try style.format(items:items,citations:citations,includeUncited:true,includeBibliography:false)
        #expect(result.citations[0].plainText() == "Gray 2000b; Gray 2000b")
        #expect(result.bibliography.isEmpty)
        #expect(try format(items,style:self.style(hasBibliography:false)).citations[0].plainText() == "Gray 2000a; Gray 2000b")
    }
    @Test func implicitSuffixFollowsOnlyTheFirstRenderedYearAndKeepsItsFormatting() throws {
        let first = #"<date variable="issued"><date-part name="month"/></date><date variable="issued" prefix="[" suffix="]"><date-part name="year" font-style="italic" suffix="!"/></date><date variable="issued" prefix="/"><date-part name="year"/></date>"#
        let result = try format([item("a"),item("b")],style:style(first))
        #expect(result.citations[0].plainText() == "[2000a!]/2000; [2000b!]/2000")
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()) == "[<em>2000a</em>!]/2000; [<em>2000b</em>!]/2000")
    }
    @Test func automaticPlacementDoesNotInventMissingYearsAndRangesConsumeOnlyOnce() throws {
        let explicit = #"<date variable="issued"><date-part name="year"/></date><text variable="year-suffix"/>"#
        let missing: CSLValue = .object(["literal":.string("undated")])
        let records = try [item("a",extra:["issued":missing]),item("b",extra:["issued":missing])]
        #expect(try format(records,style:style()).citations[0].plainText() == "Gray undated; Gray undated")
        #expect(try format(records,style:style(explicit,bibliography:explicit)).citations[0].plainText() == "undateda; undatedb")
        let range: CSLValue = .object(["date-parts":.array([.array([.number(2000)]),.array([.number(2001)])])])
        let ranged = try [item("a",extra:["issued":range]),item("b",extra:["issued":range])]
        #expect(try format(ranged,style:style()).citations[0].plainText() == "Gray 2000a–2001; Gray 2000b–2001")
    }
    @Test func explicitTextInEitherScopeDisablesImplicitPlacementInBothScopes() throws {
        let items = try [item("a"),item("b")]
        let explicit = rule + #"<text variable="year-suffix" prefix="(" suffix=")"/>"#
        let citationOnly = try format(items,style:style(explicit))
        #expect(citationOnly.citations[0].plainText() == "Gray 2000(a); Gray 2000(b)")
        #expect(citationOnly.bibliography.map { $0.body.plainText() } == ["Gray 2000","Gray 2000"])
        let bibliographyOnly = try format(items,style:style(bibliography:explicit))
        #expect(bibliographyOnly.citations[0].plainText() == "Gray 2000; Gray 2000")
        #expect(bibliographyOnly.bibliography.map { $0.body.plainText() } == ["Gray 2000(a)","Gray 2000(b)"])
    }
    @Test func onlyReachableOutputTextDisablesAutomaticPlacement() throws {
        let macro = #"<macro name="suffix"><text variable="year-suffix"/></macro>"#
        let condition = #"<choose><if variable="year-suffix"><text value="!"/></if></choose>"#
        let sort = #"<sort><key macro="suffix"/></sort>"#
        let records = try [item("a"),item("b")]
        #expect(try format(records,style:style(rule+condition,citationSort:sort,extra:macro)).citations[0].plainText() == "Gray 2000a!; Gray 2000b!")
        #expect(try format(records,style:style(rule + #"<text macro="suffix" prefix="/"/>"#,extra:macro)).citations[0].plainText() == "Gray 2000/a; Gray 2000/b")
    }
    @Test(arguments:[(0,"a"),(25,"z"),(26,"aa"),(51,"az"),(52,"ba"),(701,"zz"),(702,"aaa")])
    func suffixAlphabetContinuesBeyondZ(_ pair: (Int,String)) { #expect(CSLYearSuffix.label(pair.0) == pair.1) }
    @Test(arguments:[false,true])
    func suffixSortUsesAssignmentOrderPastZ(_ macro: Bool) throws {
        let items = try (0..<28).reversed().map { try item(String(format:"%02d",$0)) }
        let explicit = #"<date variable="issued"><date-part name="year"/></date><text variable="year-suffix"/>"#
        let key = macro ? #"<key macro="suffix"/>"# : #"<key variable="year-suffix"/>"#
        let result = try format(items,style:style(explicit,sort:#"<sort><key variable="title"/></sort>"#,citationSort:"<sort>\(key)</sort>",extra:#"<macro name="suffix"><text variable="year-suffix"/></macro>"#))
        #expect(result.citations[0].plainText() == (0..<28).map { "2000" + CSLYearSuffix.label($0) }.joined(separator:"; "))
    }
    @Test func ambiguityUsesFirstPositionWithoutLocatorsOrHistoryAndCanUseNameFallbacks() throws {
        let rule = #"<choose><if position="first"><names variable="author"><substitute><names variable="editor"/></substitute></names><date variable="issued" prefix=" "><date-part name="year"/></date></if><else><text value="later"/><text variable="year-suffix"/></else></choose><text variable="locator" prefix=":"/>"#
        let style = try self.style(rule,bibliography:rule)
        // Explicit suffix in the later-position branch disables automatic placement.
        let items = try [item("a"),item("b",extra:["author":.array([]),"editor":.array([.object(["family":.string("Gray")])])])]
        let result = try style.format(items:items,citations:[.init(items:[.init(id:"a",locator:"10")]),.init(items:[.init(id:"a")]),.init(items:[.init(id:"b",locator:"20")])],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["Gray 2000:10","latera","Gray 2000:20"])
    }
    @Test func sessionEditsAddAndRemoveSuffixesOnPreviouslyRenderedCitations() throws {
        let style = try self.style(sort:#"<sort><key variable="title"/></sort>"#)
        var session = try CSLCitationSession(style:style,items:[item("a"),item("b")],linkCitations:false)
        _ = try session.update(id:"first",citation:.init(items:[.init(id:"b")]))
        #expect(session.result.citations[0].plainText() == "Gray 2000")
        let addition = try session.update(id:"second",citation:.init(items:[.init(id:"a")]),before:[.init(id:"first")])
        #expect(addition.changes.map(\.id) == ["first","second"])
        #expect(addition.result.citations.map { $0.plainText() } == ["Gray 2000b","Gray 2000a"])
        #expect(addition.bibliographyChanged)
        let removal = try session.reorder([.init(id:"first")])
        #expect(removal.changes.map(\.id) == ["first"])
        #expect(removal.result.citations[0].plainText() == "Gray 2000")
    }
    @Test func generatedValuesIgnoreSourceFieldsAndTheFeatureCanBeDisabled() throws {
        let items = try [item("a",extra:["year-suffix":.string("forged")]),item("b")]
        let explicit = rule + #"<text variable="year-suffix"/>"#
        #expect(try format(items,style:style(explicit,enabled:"false")).citations[0].plainText() == "Gray 2000; Gray 2000")
        #expect(throws:CSLError.self) { try style(enabled:"yes") }
        #expect(try format(items,style:style(explicit)).citations[0].plainText() == "Gray 2000a; Gray 2000b")
    }
    @Test func independentAmbiguityGroupsRestartAndBibliographyOnlyMatchesDoNotAssign() throws {
        let items = try [item("a"),item("b"),item("c",family:"Chen"),item("d",family:"Chen")]
        #expect(try format(items,style:style()).citations[0].plainText() == "Gray 2000a; Gray 2000b; Chen 2000a; Chen 2000b")
        let distinct = try style(#"<text variable="title"/>"#)
        #expect(try format(items,style:distinct).bibliography.map { $0.body.plainText() } == ["Gray 2000","Gray 2000","Chen 2000","Chen 2000"])
    }
    @Test func mostRestrictiveNameSettingsDisambiguateFirstCitesToo() throws {
        let people = CSLRepeatedAuthorTests().people
        let items = try [item("a",extra:["author":people(["Gray","Chen"])]),item("b",extra:["author":people(["Gray","Chen"]),"type":.string("article-journal")]),item("c",extra:["author":people(["Gray","Park"])])]
        let ordinary = #"<names variable="author"><name form="short" et-al-min="2" et-al-use-first="2" et-al-subsequent-min="2" et-al-subsequent-use-first="1"/></names>"#
        let special = #"<names variable="author"><name form="short" et-al-min="2" et-al-use-first="2" et-al-subsequent-min="2" et-al-subsequent-use-first="2"/></names>"#
        let rule = "<choose><if type=\"article-journal\">\(special)</if><else>\(ordinary)</else></choose>" + #"<date variable="issued" prefix=" "><date-part name="year"/></date>"#
        let style = try self.style(rule)
        let result = try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) }),.init(items:items.map { .init(id:$0.id) })],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["Gray, Chen 2000a; Gray, Chen 2000; Gray, Park 2000b","Gray et al. 2000a; Gray, Chen 2000; Gray et al. 2000b"])
        // A style that expands subsequent names still disambiguates its shorter first form.
        let expanded = rule.replacingOccurrences(of:"et-al-use-first=\"2\"",with:"et-al-use-first=\"1\"").replacingOccurrences(of:"et-al-subsequent-use-first=\"1\"",with:"et-al-subsequent-use-first=\"2\"")
        let pair = [items[0],items[2]]
        let cites = [CSLCitation(items:pair.map { .init(id:$0.id) }),CSLCitation(items:pair.map { .init(id:$0.id) })]
        let expansion = try self.style(expanded).format(items:pair,citations:cites,linkCitations:false)
        #expect(expansion.citations.map { $0.plainText() } == ["Gray et al. 2000a; Gray et al. 2000b","Gray, Chen 2000a; Gray, Park 2000b"])
    }
    @Test func deeplyNestedMacrosCanProbeAndRenderExplicitSuffixes() throws {
        let macros = (0..<12).map { index in
            let body = index == 11 ? rule + #"<text variable="year-suffix"/>"# : "<text macro=\"m\(index+1)\"/>"
            return "<macro name=\"m\(index)\"><group>\(body)</group></macro>"
        }.joined()
        let result = try format([item("a"),item("b")],style:style(#"<text macro="m0"/>"#,bibliography:#"<text macro="m0"/>"#,extra:macros))
        #expect(result.citations[0].plainText() == "Gray 2000a; Gray 2000b")
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray 2000a","Gray 2000b"])
    }
    @Test func sharedSuffixOutputReachesHTMLDocBookAndPDF() throws {
        let items = try [item("a"),item("b")]
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style())])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("2000a"))
            #expect(rendered.contains("2000b"))
        }
        let pdf = try NativePDFRenderer().render(document)
        let json = String(decoding:pdf.layoutJSON,as:UTF8.self)
        #expect(json.contains("2000a"))
        #expect(json.contains("2000b"))
    }
}
