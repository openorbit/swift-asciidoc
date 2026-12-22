// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL missing sort keys")
struct CSLEmptySortKeyTests {
    func item(_ id: String, _ fields: [String:CSLValue] = [:]) throws -> CSLItem {
        try .init(fields:fields.merging(["id":.string(id),"type":.string("book"),"title":.string(id)],uniquingKeysWith:{ _,new in new }))
    }
    func style(_ variable: String, macro: String? = nil, descending: Bool = false, secondary: Bool = true) throws -> CSLStyle {
        let definition = macro.map { "<macro name=\"key\">\($0)</macro>" } ?? ""
        let key = macro == nil ? "variable=\"\(variable)\"" : "macro=\"key\""
        let direction = descending ? "descending" : "ascending"
        let sort = "<sort><key \(key) sort=\"\(direction)\"/>\(secondary ? "<key variable=\"title\"/>" : "")</sort>"
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(definition)<citation>\(sort)<layout delimiter=\", \"><text variable=\"title\"/></layout></citation><bibliography>\(sort)<layout><text variable=\"title\"/></layout></bibliography></style>")
    }
    func check(_ items: [CSLItem], style: CSLStyle, expected: [String]) throws {
        let result = try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })])
        #expect(result.citations[0].plainText() == expected.joined(separator:", "))
        #expect(result.bibliography.map(\.id) == expected)
    }

    @Test(arguments:[false,true])
    func directAndMacroKeysPutMissingValuesLast(_ descending: Bool) throws {
        for variable in ["edition","issued","author","publisher"] {
            let values: [CSLValue]
            let rule: String
            switch variable {
            case "issued":
                values = [1999,2000].map { .object(["date-parts":.array([.array([.number(Decimal($0))])])]) }
                rule = #"<date variable="issued"><date-part name="year"/></date>"#
            case "author":
                values = ["Alpha","Beta"].map { .array([.object(["family":.string($0)])]) }
                rule = #"<names variable="author"><name/></names>"#
            case "edition":
                values = [.number(1),.number(2)]
                rule = #"<number variable="edition"/>"#
            default:
                values = [.string("Alpha"),.string("Beta")]
                rule = #"<text variable="publisher"/>"#
            }
            let items = try [item("missing-z"),item("early",[variable:values[0]]),item("missing-a"),item("late",[variable:values[1]])]
            for macro in [nil,Optional(rule)] {
                let expected = (descending ? ["late","early"] : ["early","late"])+["missing-a","missing-z"]
                try check(items,style:style(variable,macro:macro,descending:descending),expected:expected)
            }
        }
    }

    @Test(arguments:[false,true])
    func emptyStructuredAndRichKeysStayStableWithoutSecondaryKeys(_ descending: Bool) throws {
        let cases: [(String,CSLValue)] = [("author",.array([])),("author",.array([.object(["family":.string(""),"given":.string("")])])),("publisher",.string("")),("publisher",.string("<i></i>"))]
        for (variable,empty) in cases {
            let present: CSLValue = variable == "author" ? .array([.object(["family":.string("Alpha")])]) : .string("Alpha")
            let items = try [item("missing-z",[variable:empty]),item("present",[variable:present]),item("missing-a")]
            try check(items,style:style(variable,descending:descending,secondary:false),expected:["present","missing-z","missing-a"])
        }
        let allMissing = try [item("z"),item("a"),item("m")]
        try check(allMissing,style:style("edition",descending:descending,secondary:false),expected:["z","a","m"])
    }

    @Test(arguments:[false,true])
    func populatedCompositeKeysKeepTheirComponentOrder(_ descending: Bool) throws {
        let items = try [item("given",["author":.array([.object(["family":.string("Alpha"),"given":.string("Zed")])])]),item("missing"),item("family",["author":.array([.object(["family":.string("Alpha")])])])]
        try check(items,style:style("author",descending:descending),expected:descending ? ["given","family","missing"] : ["family","given","missing"])
    }

    @Test func zeroAndExplicitMacroFallbacksAreRealKeys() throws {
        let items = try [item("missing"),item("one",["edition":.number(1)]),item("zero",["edition":.number(0)])]
        try check(items,style:style("edition"),expected:["zero","one","missing"])
        try check(items,style:style("edition",descending:true),expected:["one","zero","missing"])
        let fallback = #"<choose><if variable="edition"><number variable="edition"/></if><else><text value="2"/></else></choose>"#
        try check(items,style:style("edition",macro:fallback),expected:["zero","one","missing"])
        try check(items,style:style("edition",macro:fallback,descending:true),expected:["missing","one","zero"])
    }

    @Test func nestedMacroAffixesAndNameSubstitutesUseTheirRenderedKeys() throws {
        let items = try [item("missing-z"),item("named",["author":.array([.object(["family":.string("Alpha")])])]),item("fallback",["publisher":.string("Beta")]),item("missing-a")]
        let rule = #"<group><names variable="author"><name/><substitute><text variable="publisher"/></substitute></names></group>"#
        try check(items,style:style("author",macro:rule),expected:["named","fallback","missing-a","missing-z"])
        try check(items,style:style("author",macro:rule,descending:true),expected:["fallback","named","missing-a","missing-z"])
        let affixed = #"<group prefix="(" suffix=")"><text variable="publisher"/></group>"#
        let publishers = try [item("missing"),item("beta",["publisher":.string("Beta")]),item("alpha",["publisher":.string("Alpha")])]
        try check(publishers,style:style("publisher",macro:affixed),expected:["alpha","beta","missing"])
        try check(publishers,style:style("publisher",macro:affixed,descending:true),expected:["beta","alpha","missing"])
        #expect(items[2]["publisher"] == .string("Beta"))
    }

    @Test func sharedPreparationKeepsBackendCitationAndBibliographyOrder() throws {
        let items = try [item("Missing"),item("Late",["edition":.number(2)]),item("Early",["edition":.number(1)])]
        let style = try style("edition")
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:items)]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[Missing,Late,Early].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            let early = try #require(rendered.range(of:">Early<"))
            let late = try #require(rendered.range(of:">Late<"))
            let missing = try #require(rendered.range(of:">Missing<"))
            #expect(early.lowerBound < late.lowerBound && late.lowerBound < missing.lowerBound)
        }
        let layout = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        for title in ["Early","Late","Missing"] { #expect(layout.contains(title)) }
    }
}
