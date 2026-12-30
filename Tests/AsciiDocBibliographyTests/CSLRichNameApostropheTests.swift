// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL decoded personal-name apostrophes")
struct CSLRichNameApostropheTests {
    let helper = CSLNameParsingTests()
    func html(_ person: [String:CSLValue], options: String = "", parts: String = "") throws -> String {
        HtmlInlineRenderer().render(try helper.output(person,options:options,parts:parts).citations[0],context:.init())
    }

    @Test func equivalentEntitySpellingsUseTheSamePersonalNameTypography() throws {
        for mark in ["'","&#39;","&#x27;","&apos;","’"] {
            let person: [String:CSLValue] = ["family":.string("O\(mark)Vale"),"given":.string("Shun\(mark)ichi")]
            #expect(try html(person) == "[Shun’ichi O’Vale]")
            #expect(try html(person,options:#"name-as-sort-order="all""#) == "[O’Vale, Shun’ichi]")
        }
    }

    @Test func splitFontBoundariesCaseProtectionAndInitializationKeepTheirScopes() throws {
        let person: [String:CSLValue] = ["family":.string("O<b>'</b>Vale"),"given":.string("Shun<i>&apos;</i>ichi")]
        #expect(try html(person) == "[Shun<em>’</em>ichi O<strong>’</strong>Vale]")
        #expect(try html(person,parts:#"<name-part name="family" text-case="uppercase"/>"#) == "[Shun<em>’</em>ichi O<strong>’</strong>VALE]")
        #expect(try html(person,options:#"initialize-with=". ""#) == "[S. O<strong>’</strong>Vale]")
        let protected: [String:CSLValue] = ["family":.string("<span class='nocase'>O&#39;Vale</span>"),"given":.string("Ada")]
        #expect(try html(protected,parts:#"<name-part name="family" text-case="uppercase"/>"#) == "[Ada O’Vale]")
        #expect(try html(["family":.string("E<i>\u{301}</i><b>&apos;</b>Vale")]) == "[E<em>\u{301}</em><strong>’</strong>Vale]")
    }

    @Test func explicitParticlesSuffixesAndDisplayOnlyOptOutsRetainTheirPolicies() throws {
        let person: [String:CSLValue] = ["family":.string("Vale"),"given":.string("Ada"),"dropping-particle":.string("d<i>&#39;</i>"),"suffix":.string("D&apos;Phil"),"parse-names":.bool(false)]
        #expect(try html(person) == "[Ada d<em>’</em>Vale D’Phil]")
        #expect(try html(["family":.string("Vale"),"given":.string("Ada"),"non-dropping-particle":.string("<b>&apos;</b>t")]) == "[Ada <strong>’</strong>t Vale]")
        #expect(try html(["literal":.string("O&#39;Vale Society")]) == "[O&#39;Vale Society]")
        #expect(try html(["family":.string("O&amp;apos;Vale")]) == "[O&amp;apos;Vale]")
        #expect(try html(["family":.string("O&#39;Vale 1'2")]) == "[O’Vale 1&#39;2]")
        #expect(try html(["family":.string("<unknown class='x'>O&#39;Vale</unknown>")]) == "[&lt;unknown class=&#39;x&#39;&gt;O’Vale&lt;/unknown&gt;]")
    }

    @Test func decodedTypographyKeepsDirectAndMacroSortsAndSourceRecordsIndependent() throws {
        let a: [String:CSLValue] = ["family":.string("O&#39;Vale"),"given":.string("Ada")]
        let b: [String:CSLValue] = ["family":.string("OVale"),"given":.string("Zoe")]
        let items = try [CSLNamePartTests().item([b],id:"b"),CSLNamePartTests().item([a],id:"a")]
        let original = items
        let rule = #"<names variable="author"><name name-as-sort-order="all"/></names>"#
        for key in [#"variable="author""#,#"macro="people""#] {
            let xml = "<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><macro name=\"people\">\(rule)</macro><citation><sort><key \(key)/></sort><layout delimiter=\"; \">\(rule)</layout></citation></style>"
            let result = try CSLStyle(xml:xml).format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })],linkCitations:false)
            #expect(result.citations[0].plainText() == "O’Vale, Ada; OVale, Zoe")
        }
        #expect(CSLNameParts.sortKey(a,demotion:"never") == ["OVale","","Ada",""])
        #expect(items == original)
    }

    @Test func equivalentFamilySpellingsParticipateInGivenNameDisambiguation() throws {
        let names = CSLByCiteGivenNameTests()
        let items = try [names.item("a",given:"Ada",family:"O&#39;Vale"),names.item("b",given:"Ann",family:"O<b>'</b>Vale")]
        let original = items
        let style = try names.style(name:#"initialize-with=". ""#)
        let result = try names.helper.format(items,style:style)
        #expect(result.citations[0].plainText() == "Ada O’Vale; Ann O’Vale")
        #expect(result.bibliography.map { $0.body.plainText() } == ["Ada O’Vale","Ann O’Vale"])
        var session = try CSLCitationSession(style:style,items:items,linkCitations:false)
        _ = try session.update(id:"first",citation:.init(items:[.init(id:"a")]))
        let added = try session.update(id:"second",citation:.init(items:[.init(id:"b")]),before:[.init(id:"first")])
        #expect(added.result.citations.map { $0.plainText() } == ["Ada O’Vale","Ann O’Vale"])
        #expect(items == original)
    }

    @Test func sessionsAndAllPublicationBackendsShareDecodedNameTypography() throws {
        let person: [String:CSLValue] = ["family":.string("O&#39;Vale"),"given":.string("Ada")]
        let source = try CSLNamePartTests().item([person]), original = source.fields
        let rule = #"<names variable="author"><name/></names>"#
        let style = try CSLNameCountTests().style(rule)
        var session = try CSLCitationSession(style:style,items:[source],linkCitations:false)
        let added = try session.update(id:"first",citation:.init(items:[.init(id:"a")]))
        #expect(added.result.citations[0].plainText() == "Ada O’Vale")
        #expect(added.result.bibliography[0].body.plainText() == "Ada O’Vale")
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Ada O’Vale"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Ada O’Vale"))
        #expect(source.fields == original)
    }
}
