// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL rich markup in corporate and family-only names")
struct CSLCorporateMarkupTests {
    func item(_ id: String = "a", literal: String, role: String = "author", field: String = "literal") throws -> CSLItem {
        var name: [String:CSLValue] = [field == "family-empty" ? "family" : field:.string(literal)]
        if field == "family-empty" { name["given"] = .string(""); name["isInstitution"] = .number(1) }
        return try CSLItem(fields:["id":.string(id),"type":.string("book"),role:.array([.object(name)])])
    }
    func result(_ literal: String, name: String = "", names: String = "", parts: String = "", role: String = "author", field: String = "literal") throws -> CSLResult {
        let rule = "<names variable=\"\(role)\" \(names)><name \(name)>\(parts)</name></names>"
        return try CSLNameCountTests().style(rule).format(items:[item(literal:literal,role:role,field:field)],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    @Test(arguments:["literal","family","family-empty"])
    func unadornedNameRulesPreserveCorporateInlineStructure(_ field: String) throws {
        let value = try result("Center <sup>for</sup> History <sub>and</sub> New <b>Media</b>",field:field)
        #expect(value.citations[0].plainText() == "Center for History and New Media")
        #expect(HtmlInlineRenderer().render(value.citations[0],context:.init()) == "Center <sup>for</sup> History <sub>and</sub> New <strong>Media</strong>")
        #expect(value.bibliography[0].body == value.citations[0])
        #expect(value.bibliography[0].citation == value.citations[0])
    }
    @Test func namePartAndPlainPathsHaveTheSameMarkupSemantics() throws {
        let text = "<i>Academy <b>Research</b></i> <span class='nocase'>eBay</span>"
        let plain = try result(text)
        let parts = try result(text,parts:#"<name-part name="family"/>"#)
        #expect(plain.citations == parts.citations)
        #expect(plain.bibliography[0].body == parts.bibliography[0].body)
        let styled = try result(text,name:#"font-style="italic" font-weight="bold""#)
        let html = HtmlInlineRenderer().render(styled.citations[0],context:.init())
        #expect(html.contains("font-style:normal"))
        #expect(html.contains("font-weight:normal"))
    }
    @Test func protectedCaseAndScriptsSurviveOuterCaseRules() throws {
        let value = try result("<span class='nocase'>eBay</span> <sup>i</sup> research",names:#"text-case="uppercase""#)
        #expect(value.citations[0].plainText() == "eBay i RESEARCH")
        #expect(HtmlInlineRenderer().render(value.citations[0],context:.init()) == "eBay <sup>i</sup> RESEARCH")
        let small = try result("<sc>eBay</sc> research",names:#"text-case="uppercase""#)
        #expect(small.citations[0].plainText() == "eBay RESEARCH")
    }
    @Test func entitiesDecodeOnceAndUnsupportedMarkupRemainsLiteral() throws {
        let value = try result("A&amp;B &amp;amp; &lt;i&gt;C&lt;/i&gt; <unknown>D</unknown>")
        #expect(value.citations[0].plainText() == "A&B &amp; <i>C</i> <unknown>D</unknown>")
        #expect(HtmlInlineRenderer().render(value.citations[0],context:.init()) == "A&amp;B &amp;amp; &lt;i&gt;C&lt;/i&gt; &lt;unknown&gt;D&lt;/unknown&gt;")
        #expect(try result("O'Vale Society").citations[0].plainText() == "O'Vale Society")
    }
    @Test func rolesAbbreviationAndRepeatMarkersUseCorporateNamesWithoutChangingSource() throws {
        let literal = "Research <i>Group</i>"
        let source = try item(literal:literal,role:"editor"), original = source.fields
        let rule = #"<names variable="author"><name/><label prefix=" (" suffix=")"/><substitute><names variable="editor"/></substitute></names>"#
        let value = try CSLNameCountTests().style(rule).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(HtmlInlineRenderer().render(value.citations[0],context:.init()) == "Research <em>Group</em> (editor)")
        #expect(source.fields == original)
        let corporations = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"author":.array(["<i>One</i>","Two","Three"].map { .object(["literal":.string($0)]) })])
        let abbreviated = try CSLNameCountTests().style(#"<names variable="author"><name et-al-min="3" et-al-use-first="1"/></names>"#).format(items:[corporations],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(HtmlInlineRenderer().render(abbreviated.citations[0],context:.init()) == "<em>One</em> et al.")
        let records = try [item("a",literal:literal),item("b",literal:literal)]
        let style = try CSLStyle(xml:#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation><layout><names variable="author"><name/></names></layout></citation><bibliography subsequent-author-substitute="---"><layout><names variable="author"><name/></names></layout></bibliography></style>"#)
        let repeated = try style.format(items:records,citations:[.init(items:records.map { .init(id:$0.id) })],linkCitations:false)
        #expect(HtmlInlineRenderer().render(repeated.bibliography[0].body,context:.init()) == "Research <em>Group</em>")
        #expect(repeated.bibliography[1].body.plainText() == "---")
    }
    @Test func richDisplayDoesNotChangePlainCorporateSortKeysOrLiteralPriority() throws {
        let records = try [item("z",literal:"The <i>Zebra</i> Group"),item("a",literal:"<b>Alpha</b> Group")]
        let original = records
        for key in [#"variable="author""#,#"macro="names""#] {
            let style = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><macro name=\"names\"><names variable=\"author\"><name/></names></macro><citation><layout><text macro=\"names\"/></layout></citation><bibliography><sort><key \(key)/></sort><layout><text macro=\"names\"/></layout></bibliography></style>")
            #expect(try style.format(items:records,citations:[.init(items:records.map { .init(id:$0.id) })]).bibliography.map(\.id) == ["a","z"])
        }
        #expect(records == original)
        let source = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"author":.array([.object(["literal":.string("<i>Academy</i>"),"given":.string("Ada"),"family":.string("Gray")])])])
        let rule = #"<names variable="author"><name initialize-with=". " name-as-sort-order="all"/></names>"#
        let result = try CSLNameCountTests().style(rule).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()) == "<em>Academy</em>")
    }
    @Test func corporateScriptsAndFontsReachAllPublicationBackends() throws {
        let source = try item(literal:"Research <sup>for</sup> <i>History</i>")
        let style = try CSLNameCountTests().style(#"<names variable="author"><name/></names>"#)
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[source])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"History").count >= 3)
            #expect(!rendered.contains("&lt;sup&gt;"))
            #expect(!rendered.contains("&lt;i&gt;"))
        }
        let json = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(json.contains("History"))
        #expect(!json.contains("<sup>"))
    }
}
