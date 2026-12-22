// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL global given-name disambiguation")
struct CSLGlobalGivenNameTests {
    let helper = CSLYearSuffixTests()
    let given = CSLByCiteGivenNameTests()
    let names = #"<names variable="author"><name form="short" initialize-with=". "/></names>"#
    let year = #"<date variable="issued" prefix=" "><date-part name="year"/></date>"#
    func item(_ id: String, _ people: [(String,String)], year: Int = 2000) throws -> CSLItem {
        try helper.item(id,year:year,extra:["author":given.people(people)])
    }
    func style(_ mode: String, rule: String? = nil, name: String? = nil, addNames: Bool = false, suffixes: Bool = false, bibliography: String? = nil) throws -> CSLStyle {
        try given.style(name:name,rule:rule, bibliography:bibliography,addNames:addNames,suffixes:suffixes,mode:mode)
    }
    @Test(arguments:["all-names","primary-name"])
    func namesExpandEvenWhenYearsAlreadyDistinguishCites(_ mode: String) throws {
        let items = try [item("a",[("Gray","John")],year:1950),item("b",[("Gray","Jane")],year:2000),item("c",[("Park","John")],year:2001)]
        let original = items
        let result = try helper.format(items,style:style(mode,rule:names+year))
        #expect(result.citations[0].plainText() == "John Gray 1950; Jane Gray 2000; Park 2001")
        #expect(result.bibliography.map { $0.body.plainText() } == ["John Gray 1950","Jane Gray 2000","Park 2001"])
        #expect(items == original)
        #expect(try helper.format(items,style:given.style(rule:names+year)).citations[0].plainText() == "Gray 1950; Gray 2000; Park 2001")
    }
    @Test func allNamesExpandsEveryAmbiguousPersonAndPrimaryOnlyTheFirst() throws {
        let items = try [item("a",[("Gray","John"),("Chen","Ada")],year:1950),item("b",[("Gray","Jane"),("Chen","Beth")],year:2000)]
        #expect(try helper.format(items,style:style("all-names",rule:names+year)).citations[0].plainText() == "John Gray, A. Chen 1950; Jane Gray, B. Chen 2000")
        #expect(try helper.format(items,style:style("primary-name",rule:names+year)).citations[0].plainText() == "John Gray, Chen 1950; Jane Gray, Chen 2000")
    }
    @Test func initialsOnlyRulesRollbackEntireFailuresAndKeepPartialSplits() throws {
        let items = try [item("a",[("Gray","John")]),item("b",[("Gray","Jane")]),item("c",[("Park","Ada")]),item("d",[("Park","Beth")])]
        for mode in ["all-names-with-initials","primary-name-with-initials"] {
            #expect(try helper.format(items,style:style(mode)).citations[0].plainText() == "Gray; Gray; A. Park; B. Park")
            let partial = try [item("a",[("Gray","John")]),item("b",[("Gray","Jane")]),item("c",[("Gray","Ada")])]
            #expect(try helper.format(partial,style:style(mode)).citations[0].plainText() == "J. Gray; J. Gray; A. Gray")
            for name in [#"form="short""#,#"form="short" initialize-with=". " initialize="false""#] {
                #expect(try helper.format(items,style:style(mode,name:name)).citations[0].plainText() == "Gray; Gray; Park; Park")
            }
        }
    }
    @Test func repeatedIdentitiesUseTheSameDetailOnlyInEligiblePositions() throws {
        let items = try [item("a",[("Gray","Ada")]),item("b",[("Gray","Beth")]),item("c",[("Park","John"),("Gray","Ada")])]
        #expect(try helper.format(items,style:style("all-names")).citations[0].plainText() == "A. Gray; B. Gray; Park, A. Gray")
        #expect(try helper.format(items,style:style("primary-name")).citations[0].plainText() == "A. Gray; B. Gray; Park, Gray")
    }
    @Test func oneCiteCanContainAmbiguousPeopleButByCiteDoesNotExpandThem() throws {
        let items = try [item("a",[("Gray","Ada"),("Gray","Beth")])]
        #expect(try helper.format(items,style:style("all-names")).citations[0].plainText() == "A. Gray, B. Gray")
        #expect(try helper.format(items,style:style("primary-name")).citations[0].plainText() == "Gray, Gray")
        #expect(try helper.format(items,style:given.style()).citations[0].plainText() == "Gray, Gray")
    }
    @Test func hiddenNamesDoNotInitiateGlobalExpansion() throws {
        let items = try [item("a",[("Gray","John"),("Chen","Ada"),("Other","One")]),item("b",[("Park","Jane"),("Chen","Beth"),("Other","Two")])]
        #expect(try helper.format(items,style:style("all-names")).citations[0].plainText() == "Gray et al.; Park et al.")
        let collisions = try [item("a",[("Gray","John"),("Chen","Ada"),("Other","One")]),item("b",[("Gray","John"),("Chen","Beth"),("Other","Two")])]
        #expect(try helper.format(collisions,style:style("all-names",addNames:true)).citations[0].plainText() == "Gray, A. Chen et al.; Gray, B. Chen et al.")
    }
    @Test func primaryMeansFirstRenderedPersonAcrossRolesAndSubstitutes() throws {
        let items = try [helper.item("a",extra:["author":.array([]),"editor":given.people([("Gray","Ada")]),"translator":given.people([("Chen","Ada")])]),helper.item("b",extra:["author":.array([]),"editor":given.people([("Gray","Beth")]),"translator":given.people([("Chen","Beth")])])]
        let rule = #"<names variable="author"><name form="short" initialize-with=". "/><substitute><names variable="editor"/></substitute></names><names variable="translator" prefix=" / "><name form="short" initialize-with=". "/></names>"#
        #expect(try helper.format(items,style:style("primary-name",rule:rule)).citations[0].plainText() == "A. Gray / Chen; B. Gray / Chen")
        #expect(try helper.format(items,style:style("all-names",rule:rule)).citations[0].plainText() == "A. Gray / A. Chen; B. Gray / B. Chen")
    }
    @Test func sessionSelectionAndUncitedItemsRecomputeGlobalAmbiguity() throws {
        let items = try [item("a",[("Gray","Ada")],year:1950),item("b",[("Gray","Beth")],year:2000)]
        let style = try style("all-names",rule:names+year)
        let first = CSLCitation(items:[.init(id:"a")])
        #expect(try style.format(items:items,citations:[first],linkCitations:false).citations[0].plainText() == "Gray 1950")
        #expect(try style.format(items:items,citations:[first],includeUncited:true,linkCitations:false).citations[0].plainText() == "A. Gray 1950")
        var session = try CSLCitationSession(style:style,items:items)
        _ = try session.update(id:"one",citation:first)
        let added = try session.update(id:"two",citation:.init(items:[.init(id:"b")]),before:[.init(id:"one")])
        #expect(added.result.citations[0].plainText() == "A. Gray 1950")
        #expect(try session.reorder([.init(id:"one")]).result.citations[0].plainText() == "Gray 1950")
    }
    @Test func subsequentFormsAndDeepMacrosParticipateWithoutConsumingHistory() throws {
        var macros = "<macro name=\"m0\">\(names)</macro>"
        for n in 1...12 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\"/></macro>" }
        let rule = #"<choose><if position="first"><text variable="title"/></if><else><text macro="m12"/></else></choose>"#
        let style = try given.style(rule:rule,mode:"primary-name",extra:macros)
        let items = try [item("a",[("Gray","John")]),item("b",[("Gray","Jane")])]
        let result = try style.format(items:items,citations:[.init(items:[.init(id:"a")]),.init(items:[.init(id:"b")]),.init(items:[.init(id:"a")]),.init(items:[.init(id:"b")])],linkCitations:false)
        #expect(result.citations.map { $0.plainText() } == ["a","b","John Gray","Jane Gray"])
    }
    @Test(arguments:[false,true])
    func globalRulesInspectBothEtAlSequences(_ longerFirst: Bool) throws {
        let attributes = longerFirst ? #"et-al-min="4" et-al-subsequent-min="3" et-al-subsequent-use-first="1""# : #"et-al-min="3" et-al-use-first="1" et-al-subsequent-min="4""#
        let rule = "<names variable=\"author\"><name form=\"short\" initialize-with=\". \" \(attributes)/></names>"
        let items = try [item("a",[("Gray","John"),("Chen","Ada"),("Other","One")]),item("b",[("Park","Jane"),("Chen","Beth"),("Another","Two")])]
        let style = try self.style("all-names",rule:rule)
        let result = try style.format(items:items,citations:[.init(items:[.init(id:"a"),.init(id:"b")]),.init(items:[.init(id:"a"),.init(id:"b")])],linkCitations:false)
        let full = "Gray, A. Chen, Other; Park, B. Chen, Another"
        let short = "Gray et al.; Park et al."
        #expect(result.citations.map { $0.plainText() } == (longerFirst ? [full,short] : [short,full]))
    }
    @Test func repeatedRolesWithDifferentInitializationRequireTheStrongestForm() throws {
        let rule = names + #"<names variable="author" prefix=" / "><name form="short" initialize-with=". " initialize="false"/></names>"#
        let items = try [item("a",[("Gray","John")]),item("b",[("Gray","Jane")])]
        #expect(try helper.format(items,style:style("all-names",rule:rule)).citations[0].plainText() == "John Gray / John Gray; Jane Gray / Jane Gray")
    }
    @Test func corporateFirstNamesDoNotPromoteLaterPeopleToPrimary() throws {
        let peopleA: CSLValue = .array([.object(["literal":.string("Company")]),.object(["family":.string("Gray"),"given":.string("Ada")])])
        let peopleB: CSLValue = .array([.object(["literal":.string("Company")]),.object(["family":.string("Gray"),"given":.string("Beth")])])
        let items = try [helper.item("a",extra:["author":peopleA]),helper.item("b",extra:["author":peopleB])]
        #expect(try helper.format(items,style:style("primary-name")).citations[0].plainText() == "Company, Gray; Company, Gray")
        #expect(try helper.format(items,style:style("all-names")).citations[0].plainText() == "Company, A. Gray; Company, B. Gray")
    }
    @Test(arguments:["all-names","all-names-with-initials","primary-name","primary-name-with-initials"])
    func globalRulesDoNothingWhenExpansionIsDisabled(_ mode: String) throws {
        let items = try [item("a",[("Gray","Ada")]),item("b",[("Gray","Beth")])]
        #expect(try helper.format(items,style:given.style(enabled:"false",mode:mode)).citations[0].plainText() == "Gray; Gray")
    }
    @Test func richGlobalNamesReachEveryBackendWithoutShrinkingBibliography() throws {
        let items = try [item("a",[("Gray","<b>John</b>")],year:1950),item("b",[("Gray","Jane")],year:2000)]
        let style = try style("all-names",rule:names+year,bibliography:#"<names variable="author"><name name-as-sort-order="all"/></names>"#)
        let result = try helper.format(items,style:style)
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()) == "<strong>John</strong> Gray 1950; Jane Gray 2000")
        #expect(result.bibliography.map { $0.body.plainText() } == ["Gray, John","Gray, Jane"])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a,b].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("John"))
            #expect(!rendered.contains("&lt;b&gt;"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("John"))
    }
}
