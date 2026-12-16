// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL given/family name-part formatting")
struct CSLNamePartTests {
    let person: [String:CSLValue] = ["given":.string("Ada"),"dropping-particle":.string("de"),"non-dropping-particle":.string("la"),"family":.string("Rue"),"suffix":.string("Jr.")]
    let affixes = #"<name-part name="given" prefix="[" suffix="]"/><name-part name="family" prefix="(" suffix=")" text-case="uppercase"/>"#
    func item(_ people: [[String:CSLValue]], variable: String = "author", id: String = "a") throws -> CSLItem {
        try .init(fields:["id":.string(id),"type":.string("book"),variable:.array(people.map(CSLValue.object))])
    }
    func result(_ parts: String, people: [[String:CSLValue]]? = nil, options: String = "", extra: String = "", namesOptions: String = "", tail: String = "") throws -> CSLResult {
        let rule = "<names variable=\"author\" \(namesOptions)><name \(options)>\(parts)</name>\(tail)</names>"
        let source = try item(people ?? [person])
        let output = try CSLTests().style(rule,bibliography:rule,extra:extra).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(source["author"] == .array((people ?? [person]).map(CSLValue.object)))
        return output
    }
    @Test func naturalAffixesEncloseParticlesAndSuffixWithoutFormattingSuffix() throws {
        #expect(try result(affixes).citations[0].plainText() == "[[Ada] (de LA RUE Jr.)]")
        var comma = person; comma["comma-suffix"] = .bool(true)
        #expect(try result(affixes,people:[comma]).citations[0].plainText() == "[[Ada] (de LA RUE, Jr.)]")
        let short = try result(affixes,options:#"form="short""#)
        #expect(short.citations[0].plainText() == "[(LA RUE)]")
    }
    @Test(arguments:[("never","(LA RUE), [Ada de], Jr."),("sort-only","(LA RUE), [Ada de], Jr."),("display-and-sort","(RUE), [Ada de LA], Jr.")])
    func invertedAffixesFollowDemotionButParticleFormattingKeepsItsOwnRule(_ example: (String,String)) throws {
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\" demote-non-dropping-particle=\"\(example.0)\"><citation><layout><names variable=\"author\"><name name-as-sort-order=\"all\">\(affixes)</name></names></layout></citation></style>"
        let style = try CSLStyle(xml:xml)
        #expect(try style.format(items:[item([person])],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == example.1)
        var nullable = person; nullable["literal"] = .null
        #expect(try style.format(items:[item([nullable])],citations:[.init(items:[.init(id:"a")])]).citations[0].plainText() == example.1)
    }
    @Test func fieldStylesDoNotLeakIntoSuffixesConjunctionsOrEtAl() throws {
        let parts = #"<name-part name="given" font-style="italic"/><name-part name="family" font-weight="bold"/>"#
        let people: [[String:CSLValue]] = [["given":.string("Ada"),"family":.string("Rue"),"suffix":.string("Jr.")],["given":.string("Grace"),"family":.string("Hopper")]]
        let output = try result(parts,people:people,options:#"and="text""#)
        #expect(HtmlInlineRenderer().render(output.citations[0],context:.init()) == "[<em>Ada</em> <strong>Rue</strong> Jr. and <em>Grace</em> <strong>Hopper</strong>]")
        let abbreviated = try result(parts,people:people,options:#"et-al-min="2" et-al-use-first="1""#,tail:#"<et-al font-style="italic"/>"#)
        #expect(HtmlInlineRenderer().render(abbreviated.citations[0],context:.init()) == "[<em>Ada</em> <strong>Rue</strong> Jr. <em>et al.</em>]")
    }
    @Test func initializationEmptyPartsAndTightParticlesRetainTheirSemantics() throws {
        var initialized = person; initialized["given"] = .string("Anne Marie")
        #expect(try result(affixes,people:[initialized],options:#"initialize-with=". ""#).citations[0].plainText() == "[[A. M.] (de LA RUE Jr.)]")
        let familyOnly: [String:CSLValue] = ["family":.string("Rue")]
        #expect(try result(affixes,people:[familyOnly]).citations[0].plainText() == "[(RUE)]")
        let tight: [String:CSLValue] = ["given":.string("Ada"),"dropping-particle":.string("d'"),"family":.string("Rue")]
        #expect(try result(affixes,people:[tight]).citations[0].plainText() == "[[Ada] (d'RUE)]")
    }
    @Test func literalNamesUseFamilyFormattingWithoutPersonalAffixes() throws {
        #expect(try result(affixes,people:[["literal":.string("Widget Inc.")]]).citations[0].plainText() == "[WIDGET INC.]")
    }
    @Test func shorthandSubstitutionInheritsPartRulesAndKeepsRoleLabelSeparate() throws {
        let rule = #"<names variable="author"><name><name-part name="family" font-weight="bold"/></name><label form="short" prefix=", "/><substitute><names variable="editor"/></substitute></names>"#
        let source = try item([["given":.string("Ada"),"family":.string("Rue")]],variable:"editor")
        let output = try CSLTests().style(rule).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(HtmlInlineRenderer().render(output.citations[0],context:.init()) == "[Ada <strong>Rue</strong>, ed.]")
    }
    @Test func partAffixesAndCaseDoNotEnterMacroSortKeys() throws {
        let rule = #"<names variable="author"><name><name-part name="given" prefix="(" suffix=")"/><name-part name="family" text-case="uppercase"/></name></names>"#
        let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><macro name=\"people\">\(rule)</macro><citation><sort><key macro=\"people\"/></sort><layout delimiter=\"; \"><text macro=\"people\"/></layout></citation></style>"
        let items = try [item([["given":.string("Ada"),"family":.string("Zulu")]],id:"a"),item([["given":.string("Zoe"),"family":.string("Alpha")]],id:"b")]
        #expect(try CSLStyle(xml:xml).format(items:items,citations:[.init(items:[.init(id:"a"),.init(id:"b")])]).citations[0].plainText() == "(Zoe) ALPHA; (Ada) ZULU")
    }
    @Test func invalidPartNamesDuplicatesAndUnsupportedAttributesFailAtLoad() {
        for parts in [#"<name-part name="middle"/>"#,#"<name-part/>"#,#"<name-part name="given"/><name-part name="given"/>"#,#"<name-part name="given" display="left-margin"/>"#] {
            #expect(throws:CSLError.self) { try CSLTests().style("<names variable=\"author\"><name>\(parts)</name></names>") }
        }
    }
    @Test func formattedNamesReachCitationsBibliographiesAndAllBackends() throws {
        let rule = #"<names variable="author"><name><name-part name="given" font-style="italic"/><name-part name="family" font-weight="bold"/></name></names>"#
        let style = try CSLTests().style(rule,bibliography:rule)
        let source = try item([["given":.string("Ada"),"family":.string("Rue")]])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[source])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:">Ada<").count >= 3)
            #expect(rendered.components(separatedBy:">Rue<").count >= 3)
        }
        let layout = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(layout.contains("Ada") && layout.contains("Rue"))
    }
}
