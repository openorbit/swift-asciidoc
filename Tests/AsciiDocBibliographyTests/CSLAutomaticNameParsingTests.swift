// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("Caller-selected automatic CSL name parsing")
struct CSLAutomaticNameParsingTests {
    let rule = #"<names variable="author"><name name-as-sort-order="all"/></names>"#
    func style(_ rule: String? = nil, parsing: CSLStyle.NameParsing = .automatic, sort: Bool = false, demotion: String = "display-and-sort") throws -> CSLStyle {
        let body = rule ?? self.rule
        let key = sort ? #"<sort><key variable="author"/></sort>"# : ""
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\" demote-non-dropping-particle=\"\(demotion)\"><citation>\(key)<layout delimiter=\"; \">\(body)</layout></citation><bibliography>\(key)<layout>\(body)</layout></bibliography></style>",nameParsing:parsing)
    }
    func item(_ id: String = "a", family: String, given: String = "Alan", extra: [String:CSLValue] = [:]) throws -> CSLItem {
        try CSLItem(fields:["id":.string(id),"type":.string("book"),"author":.array([.object(["family":.string(family),"given":.string(given)].merging(extra,uniquingKeysWith: { _,new in new }))])])
    }
    func format(_ values: [CSLItem], style: CSLStyle) throws -> CSLResult {
        try style.format(items:values,citations:[.init(items:values.map { .init(id:$0.id) })],linkCitations:false)
    }
    @Test func automaticParticleDisplayAndSortingLeaveDefaultBehaviorAndSourcesIntact() throws {
        let originalConstructor = CSLStyle.init(xml:locale:localeXML:parentStyleResolver:)
        #expect(try originalConstructor(#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation><layout><text value="test"/></layout></citation></style>"#,nil,nil,nil).nameParsing == .explicit)
        let values = try [item(family:"al-One"),item("b",family:"Marple",given:"Mary"),item("c",family:"Participle",given:"Paul")]
        let original = values.map(\.fields)
        let automatic = try format(values,style:style(sort:true))
        #expect(automatic.bibliography.map(\.id) == ["b","a","c"])
        #expect(automatic.citations[0].plainText() == "Marple, Mary; One, Alan al-; Participle, Paul")
        let explicit = try format(values,style:style(parsing:.explicit,sort:true))
        #expect(explicit.bibliography.map(\.id) == ["a","b","c"])
        #expect(explicit.citations[0].plainText().hasPrefix("al-One, Alan"))
        #expect(values.map(\.fields) == original)
    }
    @Test func explicitOptOutsParticlesAndProtectedFamilyWrappersRemainAuthoritative() throws {
        for flag in [CSLValue.bool(false),.number(0),.string("false")] {
            let source = try item(family:"al-One",extra:["parse-names":flag])
            #expect(try format([source],style:style()).citations[0].plainText() == "al-One, Alan")
        }
        let explicit = try item(family:"al-One",extra:["non-dropping-particle":.string("")])
        #expect(try format([explicit],style:style()).citations[0].plainText() == "al-One, Alan")
        let protected = try item(family:#""van Gray""#)
        #expect(try format([protected],style:style()).citations[0].plainText() == "van Gray, Alan")
        let literal = try item(family:"ignored",extra:["literal":.string("al-One Society")])
        #expect(try format([literal],style:style()).citations[0].plainText() == "al-One Society")
        let nullLiteral = try item(family:"al-One",extra:["literal":.null])
        #expect(try format([nullLiteral],style:style()).citations[0].plainText() == "One, Alan al-")
        let spacedApostrophe = try item(family:"de' Frinkle")
        #expect(try format([spacedApostrophe],style:style()).citations[0].plainText() == "de’ Frinkle, Alan")
    }
    @Test(arguments:["v.d.","v."])
    func dottedParticlesKeepSeparateFamilyFormattingAndDemotion(_ particle: String) throws {
        let source = try item(family:particle+" Familyname",given:"Givenname"), original = source.fields
        let rule = #"<names variable="author"><name name-as-sort-order="all"><name-part name="family" font-weight="bold"/><name-part name="given" font-style="italic"/></name></names>"#
        let fixed = try format([source],style:style(rule,demotion:"never"))
        #expect(HtmlInlineRenderer().render(fixed.citations[0],context:.init()) == "<strong>\(particle)</strong> <strong>Familyname</strong>, <em>Givenname</em>")
        #expect(try format([source],style:style()).citations[0].plainText() == "Familyname, Givenname \(particle)")
        #expect(source.fields == original)
    }
    @Test func parsedApostrophesUseTheCorrectAffixAndFontScopes() throws {
        let dropping = try item(family:"Aubignac",given:"François Hédelin d'")
        let forward = #"<names variable="author"><name><name-part name="family" prefix="(" suffix=")"/></name></names>"#
        #expect(try format([dropping],style:style(forward)).citations[0].plainText() == "François Hédelin (d’Aubignac)")
        let particle = try item(family:"d'Aubignac",given:"François Hédelin")
        let inverse = #"<names variable="author"><name name-as-sort-order="all" sort-separator=" "><name-part name="given" prefix="(" suffix=")"/><name-part name="family" font-variant="small-caps"/></name></names>"#
        let nodes = try format([particle],style:style(inverse)).citations[0]
        #expect(nodes.plainText() == "Aubignac (François Hédelin d’)")
        #expect(HtmlInlineRenderer().render(nodes,context:.init()) == #"<span style="font-variant:small-caps;">Aubignac</span> (François Hédelin <span style="font-variant:small-caps;">d’</span>)"#)
    }
    @Test func customNameVariablesAndSessionsUseTheSelectedPolicy() throws {
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"guest":.array([.object(["family":.string("al-One"),"given":.string("Alan")])])])
        let selected = try style(#"<names variable="guest"><name name-as-sort-order="all"/></names>"#)
        var session = try CSLCitationSession(style:selected,items:[source],linkCitations:false)
        #expect(try session.update(id:"first",citation:.init(items:[.init(id:"a")])).changes[0].inlines.plainText() == "One, Alan al-")
        let document = try CSLBlockLayoutTests().document([source],style:selected)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("One, Alan al-"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("One, Alan al-"))
        #expect(source["guest"]?.array?.first?.object?["family"] == .string("al-One"))
    }
}
