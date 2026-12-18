// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL by-cite given-name disambiguation")
struct CSLByCiteGivenNameTests {
    let helper = CSLYearSuffixTests()
    let defaultName = #"form="short" initialize-with=". " delimiter-precedes-et-al="never""#
    func people(_ names: [(String,String)]) -> CSLValue {
        .array(names.map { .object(["family":.string($0.0),"given":.string($0.1)]) })
    }
    func item(_ id: String, given: String, family: String = "Gray") throws -> CSLItem {
        try helper.item(id,extra:["author":people([(family,given)])])
    }
    func style(name: String? = nil, rule: String? = nil, bibliography: String? = nil, addNames: Bool = false, suffixes: Bool = false, enabled: String = "true", mode: String? = nil, extra: String = "", sort: String = "") throws -> CSLStyle {
        let body = rule ?? "<names variable=\"author\"><name \(name ?? defaultName)/></names>"
        let mode = mode.map { " givenname-disambiguation-rule=\"\($0)\"" } ?? ""
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(extra)<citation et-al-min=\"3\" et-al-use-first=\"1\" disambiguate-add-givenname=\"\(enabled)\" disambiguate-add-names=\"\(addNames)\" disambiguate-add-year-suffix=\"\(suffixes)\"\(mode)><layout delimiter=\"; \">\(body)</layout></citation><bibliography et-al-min=\"3\" et-al-use-first=\"1\">\(sort)<layout>\(bibliography ?? body)</layout></bibliography></style>")
    }
    @Test func initialsAreAddedOnlyToNamesInAmbiguousCites() throws {
        let items = try [item("a",given:"Ada"),item("b",given:"Beth"),item("c",given:"Ada",family:"Park")]
        let original = items
        let result = try helper.format(items,style:style(mode:"by-cite"))
        #expect(result.citations[0].plainText() == "A. Gray; B. Gray; Park")
        #expect(result.bibliography.map { $0.body.plainText() } == ["A. Gray","B. Gray","Park"])
        #expect(items == original)
    }
    @Test func collidingInitialsExpandToFullGivenNames() throws {
        let items = try [item("a",given:"John"),item("b",given:"Jane")]
        for name in [defaultName,#"initialize-with=". ""#,#"form="short""#,#"form="short" initialize-with=". " initialize="false""#] {
            #expect(try helper.format(items,style:style(name:name)).citations[0].plainText() == "John Gray; Jane Gray")
        }
        let identical = try [item("a",given:"John"),item("b",given:"John")]
        #expect(try helper.format(identical,style:style()).citations[0].plainText() == "Gray; Gray")
    }
    @Test func onlyTheFirstDistinguishingAmbiguousPersonExpands() throws {
        let items = try [helper.item("a",extra:["author":people([("Gray","John"),("Chen","Ada")])]),helper.item("b",extra:["author":people([("Gray","John"),("Chen","Beth")])])]
        #expect(try helper.format(items,style:style()).citations[0].plainText() == "Gray, A. Chen; Gray, B. Chen")
        let useLast = try [helper.item("a",extra:["author":people([("Gray","John"),("Middle","One"),("Other","Two"),("Chen","Ada")])]),helper.item("b",extra:["author":people([("Gray","John"),("Middle","One"),("Other","Two"),("Chen","Beth")])])]
        #expect(try helper.format(useLast,style:style(name:defaultName+#" et-al-use-last="true""#)).citations[0].plainText() == "Gray, … A. Chen; Gray, … B. Chen")
    }
    @Test func newlyRevealedCoauthorsTryGivenNamesBeforeAddingAnotherName() throws {
        let items = try [helper.item("a",extra:["author":people([("Gray","John"),("Chen","Ada"),("Lind","Lee")])]),helper.item("b",extra:["author":people([("Gray","John"),("Chen","Beth"),("Smith","Sam")])])]
        let result = try helper.format(items,style:style(addNames:true))
        #expect(result.citations[0].plainText() == "Gray, A. Chen et al.; Gray, B. Chen et al.")
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray, A. Chen et al.","Gray, B. Chen et al."])
    }
    @Test func givenNamesPrecedeConditionalTextAndYearSuffixes() throws {
        let names = "<names variable=\"author\"><name \(defaultName)/></names>"
        let rule = "<group delimiter=\"|\">\(names)<choose><if disambiguate=\"true\"><text variable=\"title\"/></if></choose><date variable=\"issued\"><date-part name=\"year\"/></date></group>"
        let distinct = try [item("a",given:"John"),item("b",given:"Jane")]
        #expect(try helper.format(distinct,style:style(rule:rule,suffixes:true)).citations[0].plainText() == "John Gray|2000; Jane Gray|2000")
        let same = try [item("a",given:"John"),item("b",given:"John")]
        #expect(try helper.format(same,style:style(rule:rule,suffixes:true)).citations[0].plainText() == "Gray|a|2000; Gray|b|2000")
    }
    @Test func bibliographiesHonorTheRequiredMinimumWithoutShrinkingFullNames() throws {
        let items = try [item("a",given:"John"),item("b",given:"Jane")]
        let bib = #"<names variable="author"><name form="short" name-as-sort-order="all"/></names>"#
        let result = try helper.format(items,style:style(bibliography:bib))
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray, John","Gray, Jane"])
        let initials = try [item("a",given:"Ada"),item("b",given:"Beth")]
        let full = try helper.format(initials,style:style(bibliography:#"<names variable="author"><name/></names>"#))
        #expect(full.bibliography.map { $0.body.plainText() } == ["Ada Gray","Beth Gray"])
    }
    @Test func selectionAndSessionEditsRecomputeGivenForms() throws {
        let items = try [item("a",given:"Ada"),item("b",given:"Beth")]
        let style = try style()
        let citations = [CSLCitation(items:[.init(id:"a")])]
        #expect(try style.format(items:items,citations:citations,linkCitations:false).citations[0].plainText() == "Gray")
        #expect(try style.format(items:items,citations:citations,includeUncited:true,linkCitations:false).citations[0].plainText() == "A. Gray")
        var session = try CSLCitationSession(style:style,items:items)
        _ = try session.update(id:"one",citation:citations[0])
        let added = try session.update(id:"two",citation:.init(items:[.init(id:"b")]),before:[.init(id:"one")])
        #expect(added.result.citations[0].plainText() == "A. Gray")
        #expect(try session.reorder([.init(id:"one")]).result.citations[0].plainText() == "Gray")
    }
    @Test func richNamesRetainFontsAndSortMacrosRetainTheirOwnRules() throws {
        let items = try [item("b",given:"<b>John</b>"),item("a",given:"Jane")]
        let extra = "<macro name=\"authors\"><names variable=\"author\"><name \(defaultName)/></names></macro>"
        let result = try helper.format(items,style:style(extra:extra,sort:#"<sort><key macro="authors"/><key variable="id" sort="descending"/></sort>"#))
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()) == "<strong>John</strong> Gray; Jane Gray")
        #expect(result.bibliography.map(\.id) == ["b","a"])
    }
    @Test(arguments:["all-names","all-names-with-initials","primary-name","primary-name-with-initials","bogus"])
    func otherGivenNameRulesRemainExplicitlyUnsupported(_ mode: String) {
        #expect(throws:CSLError.self) { try style(mode:mode) }
    }
    @Test func disabledExpansionRetainsOrdinaryAbbreviation() throws {
        let items = try [item("a",given:"Ada"),item("b",given:"Beth")]
        #expect(try helper.format(items,style:style(enabled:"false")).citations[0].plainText() == "Gray; Gray")
        #expect(throws:CSLError.self) { try style(enabled:"yes") }
    }
    @Test func deepMacrosCanProbeAndRenderGivenNameExpansions() throws {
        var macros = "<macro name=\"m0\"><names variable=\"author\"><name \(defaultName)/></names></macro>"
        for n in 1...12 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\"/></macro>" }
        let items = try [item("a",given:"John"),item("b",given:"Jane")]
        #expect(try helper.format(items,style:style(rule:#"<text macro="m12"/>"#,extra:macros)).citations[0].plainText() == "John Gray; Jane Gray")
    }
    @Test func expandedGivenNamesReachAllPublicationBackends() throws {
        let items = try [item("a",given:"Ada"),item("b",given:"Beth")]
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style())])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"A. Gray").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("A. Gray"))
    }
}
