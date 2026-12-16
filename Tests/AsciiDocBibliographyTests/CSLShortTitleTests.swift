// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL short-title field resolution")
struct CSLShortTitleTests {
    func item(_ fields: [String:CSLValue], id: String = "a") throws -> CSLItem {
        try .init(fields:fields.merging(["id":.string(id),"type":.string("book")],uniquingKeysWith:{ _,new in new }))
    }
    func output(_ fields: [String:CSLValue], variable: String = "title", rule: String? = nil) throws -> CSLResult {
        let rule = rule ?? "<group delimiter=\"/\"><text variable=\"\(variable)-short\"/><text variable=\"\(variable)\" form=\"short\"/><text variable=\"\(variable)\"/></group>"
        let source = try item(fields)
        let result = try CSLTests().style(rule,bibliography:rule).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        for (key,value) in fields { #expect(source[key] == value) }
        return result
    }
    @Test(arguments:[("title","shortTitle"),("container-title","journalAbbreviation")])
    func canonicalFieldsPrecedeAliasesAndMissingShortFormsFallBack(_ example: (String,String)) throws {
        let (base,alias) = example
        let field = base+"-short"
        #expect(try output([base:.string("Long"),alias:.string("Legacy")],variable:base).citations[0].plainText() == "[Legacy/Legacy/Long]")
        #expect(try output([base:.string("Long"),field:.string("Canonical"),alias:.string("Legacy")],variable:base).citations[0].plainText() == "[Canonical/Canonical/Long]")
        for unavailable in [CSLValue.string(""),.null] {
            #expect(try output([base:.string("Long"),field:unavailable,alias:.string("Legacy")],variable:base).citations[0].plainText() == "[Legacy/Legacy/Long]")
            #expect(try output([base:.string("Long"),field:unavailable],variable:base).citations[0].plainText() == "[Long/Long]")
        }
        #expect(try output([alias:.string("Legacy")],variable:base).citations[0].plainText() == "[Legacy/Legacy]")
    }
    @Test func explicitShortConditionsDoNotInventValuesFromLongTitles() throws {
        let rule = #"<choose><if variable="title-short"><text value="short"/></if><else><text value="no-short"/></else></choose><choose><if variable="title"><text value="/long"/></if><else><text value="/no-long"/></else></choose><text variable="title" form="short" prefix="/"/>"#
        #expect(try output(["title":.string("Full")],rule:rule).citations[0].plainText() == "[no-short/long/Full]")
        #expect(try output(["shortTitle":.string("Brief")],rule:rule).citations[0].plainText() == "[short/no-long/Brief]")
        #expect(try output(["title":.string("Full"),"title-short":.string("")],rule:rule).citations[0].plainText() == "[no-short/long/Full]")
        #expect(try output(["title":.string("Full"),"title-short":.number(0)],rule:rule).citations[0].plainText() == "[short/long/0]")
        let numeric = #"<choose><if is-numeric="title-short"><text value="numeric"/></if></choose>"#
        #expect(try output(["shortTitle":.string("42")],rule:numeric).citations[0].plainText() == "[numeric]")
    }
    @Test func richAliasesKeepTheirFormattingAndNodeTransformations() throws {
        let rule = #"<text variable="container-title" form="short" strip-periods="true"/>"#
        let result = try output(["container-title":.string("Journal"),"journalAbbreviation":.string("<i>J.</i> &amp; C.")],rule:rule)
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()) == "[<em>J</em> &amp; C]")
        let uppercase = #"<text variable="title" form="short" text-case="uppercase"/>"#
        #expect(try output(["shortTitle":.string("<span class='nocase'>eBay</span> journal")],rule:uppercase).citations[0].plainText() == "[eBay JOURNAL]")
    }
    @Test func JSONImportsKeepAliasNamesAndValuesWithoutAddingCanonicalFields() throws {
        let data = Data(#"[{"id":"a","type":"book","title":"Full","shortTitle":"Brief","journalAbbreviation":"J."}]"#.utf8)
        let source = try CSLSource(name:"legacy.json",data:data)
        let before = source.items[0].fields
        let rule = #"<text variable="title-short"/><text variable="container-title-short" prefix="/"/>"#
        let result = try CSLTests().style(rule).format(items:source.items,citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == "[Brief/J.]")
        #expect(source.items[0].fields == before)
        #expect(source.items[0]["title-short"] == nil)
        #expect(source.items[0]["container-title-short"] == nil)
        #expect(try JSONDecoder().decode([CSLItem].self,from:JSONEncoder().encode(source.items)) == source.items)
    }
    @Test func directAndMacroSortsSelectTheRequestedTitleForm() throws {
        let items = try [item(["title":.string("Zebra"),"shortTitle":.string("Alpha")],id:"z"),item(["title":.string("Apple"),"title-short":.string("Zulu")],id:"a")]
        for variable in ["title","title-short"] {
            let style = try CSLEmptySortKeyTests().style(variable)
            let result = try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })])
            let expected = variable == "title" ? "Apple, Zebra" : "Zebra, Apple"
            #expect(result.citations[0].plainText() == expected)
            #expect(result.bibliography.map { $0.body.plainText() }.joined(separator:", ") == expected)
        }
        let shortMacro = #"<text variable="title" form="short"/>"#
        let style = try CSLEmptySortKeyTests().style("title",macro:shortMacro)
        #expect(try style.format(items:items,citations:[.init(items:items.map { .init(id:$0.id) })]).citations[0].plainText() == "Zebra, Apple")
    }
    @Test func sharedPreparationReachesCitationsBibliographiesAndAllBackends() throws {
        let rule = #"<text variable="container-title" form="short" strip-periods="true"/>"#
        let style = try CSLTests().style(rule,bibliography:rule)
        let item = try item(["container-title":.string("Journal of Markup"),"journalAbbreviation":.string("J. Markup")])
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.components(separatedBy:"J Markup").count >= 3)
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("J Markup"))
    }
}
