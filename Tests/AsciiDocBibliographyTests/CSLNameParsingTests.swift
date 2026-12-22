// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL personal-name input rescue and apostrophes")
struct CSLNameParsingTests {
    func output(_ person: [String:CSLValue], options: String = #"name-as-sort-order="all""#, parts: String = "") throws -> CSLResult {
        let source = try CSLNamePartTests().item([person])
        let rule = "<names variable=\"author\"><name \(options)>\(parts)</name></names>"
        let output = try CSLTests().style(rule,bibliography:rule).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(source["author"] == .array([.object(person)]))
        return output
    }
    @Test func parsingIsOptInAndExplicitComponentsTakePrecedence() throws {
        let person: [String:CSLValue] = ["family":.string("van Vale"),"given":.string("Ada de")]
        #expect(try output(person).citations[0].plainText() == "[van Vale, Ada de]")
        for flag in [CSLValue.bool(false),.number(0),.string("false")] {
            #expect(try output(person.merging(["parse-names":flag],uniquingKeysWith:{ _,new in new })).citations[0].plainText() == "[van Vale, Ada de]")
        }
        for flag in [CSLValue.bool(true),.number(1),.string("true")] {
            #expect(try output(person.merging(["parse-names":flag],uniquingKeysWith:{ _,new in new })).citations[0].plainText() == "[Vale, Ada de van]")
        }
        var explicit = person; explicit["parse-names"] = .bool(true)
        explicit["non-dropping-particle"] = .string("")
        explicit["dropping-particle"] = .string("")
        #expect(try output(explicit).citations[0].plainText() == "[van Vale, Ada de]")
    }
    @Test func inferredParticlesFollowNamePartFormattingAndAffixScopes() throws {
        let parts = #"<name-part name="given" prefix="[" suffix="]"/><name-part name="family" text-case="uppercase" prefix="(" suffix=")"/>"#
        let person: [String:CSLValue] = ["family":.string("van Vale"),"given":.string("Ada de"),"parse-names":.bool(true)]
        #expect(try output(person,parts:parts).citations[0].plainText() == "[(VALE), [Ada de VAN]]")
        let dropping: [String:CSLValue] = ["family":.string("Rue"),"given":.string("Ada d'"),"parse-names":.bool(true)]
        let family = #"<name-part name="family" prefix="(" suffix=")"/>"#
        #expect(try output(dropping,options:"",parts:family).citations[0].plainText() == "[Ada (d’Rue)]")
    }
    @Test func apostropheAndHyphenPrefixesAreInferredWithoutAWordDictionary() throws {
        for (family,expected) in [("d'Vale","Vale, Ada d’"),("al-Vale","Vale, Ada al-"),("'t Vale","Vale, Ada ’t"),("de la Vale","Vale, Ada de la")] {
            #expect(try output(["family":.string(family),"given":.string("Ada"),"parse-names":.bool(true)]).citations[0].plainText() == "[\(expected)]")
        }
        #expect(try output(["family":.string("la vale"),"given":.string("Ada"),"parse-names":.bool(true)]).citations[0].plainText() == "[la vale, Ada]")
    }
    @Test func quotesProtectFamilyNamesAndLiteralInstitutionsRemainLiteral() throws {
        let quoted: [String:CSLValue] = ["family":.string("\"van Vale\""),"given":.string("Ada"),"parse-names":.bool(true)]
        #expect(try output(quoted).citations[0].plainText() == "[van Vale, Ada]")
        let literal: [String:CSLValue] = ["literal":.string("O'Vale Society"),"parse-names":.bool(true)]
        #expect(try output(literal).citations[0].plainText() == "[O'Vale Society]")
    }
    @Test func displayApostrophesPreserveSourceWhileComparisonIgnoresPunctuation() throws {
        let person: [String:CSLValue] = ["family":.string("O'Vale"),"given":.string("Shun'ichi")]
        #expect(try output(person,options:"").citations[0].plainText() == "[Shun’ichi O’Vale]")
        #expect(CSLNameParts.sortKey(person,demotion:"never") == ["OVale","","Shunichi",""])
        #expect(person["family"] == .string("O'Vale"))
        #expect(person["given"] == .string("Shun'ichi"))
        #expect(try output(["family":.string("Vale"),"given":.string("Ada"),"dropping-particle":.string("d'")],options:"").citations[0].plainText() == "[Ada d’Vale]")
        let markup = #"<span class='nocase'>O'Vale</span>"#
        let value = try output(["family":.string(markup),"given":.string("Ada")],options:"",parts:#"<name-part name="family" text-case="uppercase"/>"#)
        #expect(value.citations[0].plainText() == "[Ada O’Vale]")
    }
    @Test func directAndMacroSortsUseTheSameOptInParticleView() throws {
        let people: [[String:CSLValue]] = [["family":.string("van Vale"),"given":.string("Ada"),"parse-names":.bool(true)],["family":.string("Rue"),"given":.string("Zoe")],["family":.string("Grove"),"given":.string("Eric")]]
        let items = try people.enumerated().map { try CSLNamePartTests().item([$0.element],id:String($0.offset)) }
        let rule = #"<names variable="author"><name name-as-sort-order="all"/></names>"#
        for key in [#"variable="author""#,#"macro="people""#] {
            let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><macro name=\"people\">\(rule)</macro><citation><sort><key \(key)/></sort><layout delimiter=\"; \">\(rule)</layout></citation></style>"
            #expect(try CSLStyle(xml:xml).format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })]).citations[0].plainText() == "Grove, Eric; Rue, Zoe; Vale, Ada van")
        }
    }
    @Test func sharedPreparationReachesAllBackendsAndBibliographies() throws {
        let rule = #"<names variable="author"><name name-as-sort-order="all"/></names>"#
        let style = try CSLTests().style(rule,bibliography:rule)
        let person: [String:CSLValue] = ["family":.string("d'Vale"),"given":.string("Ada"),"parse-names":.bool(true)]
        let source = try CSLNamePartTests().item([person])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[source])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"Vale, Ada d’").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Vale, Ada d’"))
    }
}
