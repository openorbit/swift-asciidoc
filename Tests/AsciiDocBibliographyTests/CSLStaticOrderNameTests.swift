// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Explicit CSL fixed-order names")
struct CSLStaticOrderNameTests {
    let helper = CSLRepeatedAuthorTests()
    let trueFlags = CSLNameFlagTests().trueFlags
    func person(_ flag: CSLValue? = nil, family: String = "Murakami", given: String = "Haruki") -> [String:CSLValue] {
        var result: [String:CSLValue] = ["family":.string(family),"given":.string(given)]
        result["static-ordering"] = flag
        return result
    }
    func item(_ id: String, _ name: [String:CSLValue]) throws -> CSLItem {
        try helper.item(id,["author":.array([.object(name)])])
    }
    func style(_ options: String = "", parts: String = "", sort: String = "", rootOptions: String = "", citationOptions: String = "", bibliographyOptions: String = "") throws -> CSLStyle {
        try CSLStyle(xml:"""
        <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text" \(rootOptions)>
        <macro name="people"><names variable="author"><name \(options)>\(parts)</name></names></macro>
        <citation \(citationOptions)>\(sort)<layout delimiter="; "><text macro="people"/></layout></citation>
        <bibliography \(bibliographyOptions)>\(sort)<layout><text macro="people"/></layout></bibliography></style>
        """)
    }

    @Test func trueFlagsKeepFamilyFirstWhileStyleInitializationStillApplies() throws {
        for flag in trueFlags {
            let source = try item("a",person(flag)), original = source.fields
            for order in ["first","all"] {
                let selected = try style(#"name-as-sort-order="\#(order)" sort-separator=" / " initialize-with=". ""#)
                let result = try helper.format([source],style:selected)
                #expect(result.citations[0].plainText() == "Murakami H.")
                #expect(result.bibliography[0].body.plainText() == "Murakami H.")
            }
            #expect(try helper.format([source],style:style()).citations[0].plainText() == "Murakami Haruki")
            #expect(try helper.format([source],style:style(#"form="short""#)).citations[0].plainText() == "Murakami")
            #expect(source.fields == original)
        }
    }

    @Test func falseFlagsLiteralInstitutionsAndNativeScriptDetectionKeepTheirOwnRules() throws {
        let flags: [CSLValue?] = [nil,.null,.bool(false),.number(0),.number(2),.string("false"),.string("0"),.string(""),.array([]),.object([:])]
        for flag in flags {
            let source = try item("a",person(flag))
            #expect(try helper.format([source],style:style()).citations[0].plainText() == "Haruki Murakami")
            #expect(try helper.format([source],style:style(#"name-as-sort-order="all" initialize-with=". ""#)).citations[0].plainText() == "Murakami, H.")
        }
        let native = try item("a",person(.bool(false),family:"山田",given:"太郎"))
        #expect(try helper.format([native],style:style(#"initialize-with=". ""#)).citations[0].plainText() == "山田太郎")
        let literal = try item("a",["literal":.string("A Group"),"given":.string("ignored"),"static-ordering":.bool(true)])
        #expect(try helper.format([literal],style:style()).citations[0].plainText() == "A Group")
    }

    @Test func particlesSuffixesAndPartAffixesRemainVisibleAndKeepTheirScopes() throws {
        var name = person(.bool(true),family:"Gogh",given:"Vincent")
        name["non-dropping-particle"] = .string("van"); name["dropping-particle"] = .string("de")
        name["suffix"] = .string("Jr."); name["comma-suffix"] = .string("true")
        let parts = #"<name-part name="family" font-weight="bold" text-case="uppercase" prefix="[" suffix="]"/><name-part name="given" font-style="italic" prefix="(" suffix=")"/>"#
        for demotion in ["never","sort-only","display-and-sort"] {
            let result = try helper.format([item("a",name)],style:style(#"name-as-sort-order="all" sort-separator=" / ""#,parts:parts,rootOptions:"demote-non-dropping-particle=\"\(demotion)\""))
            #expect(result.citations[0].plainText() == "[VAN GOGH] (Vincent de), Jr.")
            let html = HtmlInlineRenderer().render(result.citations[0],context:.init())
            #expect(html.contains("<strong>VAN</strong>") && html.contains("<strong>GOGH</strong>"))
            #expect(html.contains("<em>Vincent</em>") && html.contains("<em>de</em>"))
            #expect(!html.contains("<strong>Jr.</strong>"))
        }
    }

    @Test func directAndMacroSortsKeepParticlesWithTheFixedFamilyName() throws {
        var fixed = person(.number(1),family:"Gogh",given:"Vincent"); fixed["non-dropping-particle"] = .string("van")
        #expect(CSLNameParts.sortKey(fixed,demotion:"display-and-sort") == ["van Gogh","","Vincent",""])
        #expect(CSLNameParts.sortKey(fixed,demotion:"display-and-sort",initializeWith:". ") == ["van Gogh","","V",""])
        let items = try [item("v",fixed),item("z",person(nil,family:"Zulu",given:"Amy")),item("a",person(nil,family:"Alpha",given:"Zoe"))]
        let original = items
        for key in [#"variable="author""#,#"macro="people""#] {
            for descending in [false,true] {
                let sort = "<sort><key \(key) sort=\"\(descending ? "descending" : "ascending")\"/></sort>"
                let selected = try style(#"initialize-with=". ""#,sort:sort,rootOptions:#"demote-non-dropping-particle="display-and-sort""#)
                #expect(try helper.format(items,style:selected).bibliography.map(\.id) == (descending ? ["z","v","a"] : ["a","v","z"]))
            }
        }
        #expect(items == original)
    }

    @Test(arguments:["complete-all","complete-each","partial-each","partial-first"])
    func repeatedAuthorIdentityTracksEffectiveOrderAndEquivalentFlags(_ mode: String) throws {
        let options = "subsequent-author-substitute=\"—\" subsequent-author-substitute-rule=\"\(mode)\""
        let items = try trueFlags.enumerated().map { try item(String($0.offset),person($0.element)) }
        #expect(try helper.format(items,style:style(bibliographyOptions:options)).bibliography.map { $0.body.plainText() } == ["Murakami Haruki"] + Array(repeating:"—",count:items.count-1))
        let changed = try [item("a",person(.bool(true))),item("b",person(.bool(false)))]
        #expect(try helper.format(changed,style:style(bibliographyOptions:options)).bibliography.map { $0.body.plainText() } == ["Murakami Haruki","Haruki Murakami"])
        let native = try [item("a",person(.bool(true),family:"山田",given:"太郎")),item("b",person(nil,family:"山田",given:"太郎"))]
        #expect(try helper.format(native,style:style(bibliographyOptions:options)).bibliography.map { $0.body.plainText() } == ["山田太郎","—"])
    }

    @Test func givenNameDisambiguationAndSessionEditsRetainTheFixedOrder() throws {
        let items = try [item("a",person(.bool(true))),item("b",person(.string("true"),given:"Hana"))]
        let selected = try style(#"form="short" initialize-with=". ""#,citationOptions:#"disambiguate-add-givenname="true" givenname-disambiguation-rule="all-names""#)
        var session = try CSLCitationSession(style:selected,items:items,linkCitations:false)
        let added = try session.update(id:"first",citation:.init(items:[.init(id:"a"),.init(id:"b")]))
        #expect(added.result.citations[0].plainText() == "Murakami Haruki; Murakami Hana")
        let removed = try session.update(id:"first",citation:.init(items:[.init(id:"a")]))
        #expect(removed.result.citations[0].plainText() == "Murakami")
    }

    @Test func fixedOrderNamesReachEveryPublicationBackend() throws {
        let source = try item("a",person(.string("true")))
        let selected = try style(#"name-as-sort-order="all" initialize-with=". ""#)
        let document = try CSLBlockLayoutTests().document([source],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Murakami H."))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Murakami H."))
        #expect(source["author"]?.array?.first?.object?["static-ordering"] == .string("true"))
    }
}
