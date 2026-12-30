// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL name counts and sort abbreviation overrides")
struct CSLNameCountTests {
    func item(_ id: String, names: [String] = [], role: String = "author") throws -> CSLItem {
        var fields: [String:CSLValue] = ["id":.string(id),"type":.string("book"),"title":.string(id)]
        if !names.isEmpty { fields[role] = .array(names.map { .object(["family":.string($0)]) }) }
        return try .init(fields:fields)
    }
    func style(_ rule: String, attributes: String = "", macros: String = "", sort: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\" \(attributes)>\(macros)<citation>\(sort)<layout delimiter=\", \">\(rule)</layout></citation><bibliography>\(sort)<layout>\(rule)</layout></bibliography></style>")
    }
    func check(_ items: [CSLItem], style: CSLStyle, expected: [String]) throws {
        let result = try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })])
        #expect(result.citations[0].plainText() == expected.joined(separator:", "))
        #expect(result.bibliography.map(\.id) == expected)
    }
    @Test(arguments:[("",4),("et-al-min=\"3\" et-al-use-first=\"1\"",1),("et-al-min=\"3\" et-al-use-first=\"1\" et-al-use-last=\"true\"",2),("et-al-min=\"4\" et-al-use-first=\"3\" et-al-use-last=\"true\"",4)])
    func countsFollowRenderedNamesWithoutCountingEtAlOrEllipses(_ example: (String,Int)) throws {
        let rule = "<names variable=\"author\"><name form=\"count\" \(example.0)/><et-al term=\"and others\"/></names>"
        let result = try style(rule).format(items:[item("one",names:["Gray","Chen","Park","Lind"])],citations:[.init(items:[.init(id:"one")])])
        #expect(result.citations[0].plainText() == String(example.1))
        #expect(result.bibliography[0].body.plainText() == String(example.1))
    }
    @Test func inheritedCountSubstitutesAndEmptyGroupsKeepTheirMeaning() throws {
        let rule = #"<group prefix="[" suffix="]"><names variable="author"><substitute><names variable="editor"/></substitute></names><text value=" contributors"/></group>"#
        let items = try [item("one",names:["Gray","Chen"],role:"editor"),item("missing")]
        let result = try style(rule,attributes:#"name-form="count""#).format(items:items,citations:[.init(items:[.init(id:"one")]),.init(items:[.init(id:"missing")])])
        #expect(result.citations.map { $0.plainText() } == ["[2 contributors]",""])
        #expect(result.bibliography.map { $0.body.plainText() } == ["[2 contributors]",""])
        let literal = try CSLItem(fields:["id":.string("org"),"type":.string("book"),"author":.array([.object(["literal":.string("Research Group")])])])
        #expect(try style(#"<names variable="author"><name form="count"/></names>"#).format(items:[literal],citations:[.init(items:[.init(id:"org")])]).citations[0].plainText() == "1")
    }
    @Test func countsUseNormalFormattingAndAffixScope() throws {
        let rule = #"<names variable="author" prefix="[" suffix="]"><name form="count" prefix="(" suffix=")" font-style="italic"/></names>"#
        let result = try style(rule).format(items:[item("one",names:["Gray","Chen"])],citations:[.init(items:[.init(id:"one")])],linkCitations:false)
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()) == "[(<em>2</em>)]")
    }
    @Test(arguments:[false,true]) func macroCountsSortNumericallyAndMissingCountsStayLast(_ descending: Bool) throws {
        let items = try [item("ten",names:(1...10).map { "Name\($0)" }),item("missing"),item("three",names:["Gray","Chen","Park"],role:"editor"),item("two",names:["Gray","Chen"])]
        let macro = #"<macro name="count"><names variable="author"><name form="count"/><substitute><names variable="editor"/></substitute></names></macro>"#
        let sort = "<sort><key macro=\"count\" sort=\"\(descending ? "descending" : "ascending")\"/><key variable=\"title\"/></sort>"
        try check(items,style:style(#"<text variable="title"/>"#,macros:macro,sort:sort),expected:descending ? ["ten","three","two","missing"] : ["two","three","ten","missing"])
    }
    @Test func keyOverridesReachNestedMacrosAndDoNotLeakToOtherKeysOrDisplay() throws {
        let items = try [item("zeta",names:["Smith","Zulu"]),item("alpha",names:["Smith","Alpha"]),item("single",names:["Smith"])]
        let macros = #"<macro name="inner"><names variable="author"><name form="short" et-al-min="10" et-al-use-first="5"/></names></macro><macro name="outer"><text macro="inner"/></macro>"#
        let key = #"<key macro="outer" names-min="1" names-use-first="1"/>"#
        let rule = #"<text variable="title"/>"#
        try check(items,style:style(rule,macros:macros,sort:"<sort>\(key)<key variable=\"title\"/></sort>"),expected:["alpha","single","zeta"])
        try check(items,style:style(rule,macros:macros,sort:"<sort>\(key)<key macro=\"outer\"/></sort>"),expected:["single","alpha","zeta"])
        let rendered = try style(#"<text macro="outer"/>"#,macros:macros,sort:"<sort>\(key)</sort>").format(items:[items[0]],citations:[.init(items:[.init(id:"zeta")])])
        #expect(rendered.citations[0].plainText() == "Smith, Zulu")
        #expect(rendered.bibliography[0].body.plainText() == "Smith, Zulu")
        try check(items,style:style(rule,macros:macros,sort:#"<sort><key variable="author" names-min="1" names-use-first="1"/></sort>"#),expected:["single","alpha","zeta"])
    }
    @Test(arguments:[false,true]) func keyLastNameOverrideWinsOverLocalRulesAndAppliesToSubstitutes(_ useLast: Bool) throws {
        let items = try [item("long",names:["A","B","C","D"],role:"editor"),item("pair",names:["A","B"])]
        let macro = #"<macro name="count"><names variable="author"><name form="count" et-al-min="10" et-al-use-first="5" et-al-use-last="true"/><substitute><names variable="editor"/></substitute></names></macro>"#
        let sort = "<sort><key macro=\"count\" names-min=\"3\" names-use-first=\"1\" names-use-last=\"\(useLast)\" sort=\"descending\"/></sort>"
        try check(items,style:style(#"<text variable="title"/>"#,macros:macro,sort:sort),expected:useLast ? ["long","pair"] : ["pair","long"])
    }
    @Test(arguments:["names-min=\"0\"","names-min=\"many\"","names-use-first=\"0\"","names-use-first=\"101\"","names-use-last=\"yes\""])
    func invalidSortOverridesFailEvenInUnusedBibliography(_ option: String) {
        #expect(throws:CSLError.self) {
            try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout><text value=\"unused bibliography\"/></layout></citation><bibliography><sort><key variable=\"title\" \(option)/></sort><layout><text variable=\"title\"/></layout></bibliography></style>")
        }
    }
    @Test func subsequentCountsLeaveBibliographyAndHelperCitationsNeutral() throws {
        let rule = #"<names variable="author"><name form="count" et-al-min="4" et-al-use-first="3" et-al-subsequent-min="3" et-al-subsequent-use-first="1"/></names>"#
        let result = try style(rule).format(items:[item("one",names:["Gray","Chen","Park","Lind"])],citations:[.init(items:[.init(id:"one")]),.init(items:[.init(id:"one")])])
        #expect(result.citations.map { $0.plainText() } == ["3","1"])
        #expect(result.bibliography[0].body.plainText() == "3")
        #expect(result.bibliography[0].citation.plainText() == "3")
    }
    @Test func sortedCountsReachAllBackends() throws {
        let items = try [item("Many",names:["Gray","Chen","Park"]),item("Few",names:["Gray"])]
        let macro = #"<macro name="count"><names variable="author"><name form="count"/></names></macro>"#
        let rule = #"<group delimiter=": "><text variable="title"/><text macro="count"/></group>"#
        let style = try style(rule,macros:macro,sort:#"<sort><key macro="count"/></sort>"#)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[Many,Few].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            let few = try #require(rendered.range(of:"Few: 1")), many = try #require(rendered.range(of:"Many: 3"))
            #expect(few.lowerBound < many.lowerBound)
        }
        let layout = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(layout.contains("Few: 1")); #expect(layout.contains("Many: 3"))
    }
}
