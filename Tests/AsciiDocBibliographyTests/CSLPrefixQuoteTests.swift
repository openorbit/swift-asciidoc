// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL quote typography in citation prefixes")
struct CSLPrefixQuoteTests {
    func style(locale: String = "", note: Bool = true) throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(note ? "note" : "in-text")\">\(locale)<citation><layout delimiter=\"; \"><text term=\"ibid\" font-style=\"italic\"/></layout></citation><bibliography><layout><text variable=\"title\"/></layout></bibliography></style>")
    }
    func output(_ prefix: String, locale: String = "", note: Bool = true, linked: Bool = false) throws -> [AdocInline] {
        try style(locale:locale,note:note).format(items:CSLCitationHistoryTests().items(),citations:[.init(items:[.init(id:"a",prefix:prefix)],noteIndex:1)],linkCitations:linked).citations[0]
    }
    @Test(arguments:[
        ("He said \"Please work.\" ","He said “Please work.” Ibid."),
        ("Say 'yes', then ","Say “yes”, then ibid."),
        ("He said \"a 'small' thing\". ","He said “a ‘small’ thing”. Ibid."),
        ("He said «yes». ","He said «yes». Ibid."),
        ("He said ‘yes’. ","He said ‘yes’. Ibid."),
        ("He said “a 'small' thing”. ","He said “a ‘small’ thing”. Ibid."),
        ("He said ‘a \"small\" thing’. ","He said ‘a “small” thing’. Ibid."),
        ("O'Brien's 5\" by 7\" panel. ","O'Brien's 5\" by 7\" panel. Ibid."),
        ("The dogs' 'study' ","The dogs' “study” ibid."),
        ("A \"broken quote. ","A \"broken quote. Ibid."),
        ("'tis a 'study' ","'tis a “study” ibid.")
    ])
    func balancedPairsAndLiteralExceptions(_ example: (String,String)) throws {
        #expect(try output(example.0).plainText() == example.1)
    }
    @Test func localeTermsAndLiteralPunctuationAreIndependentOfPunctuationInQuote() throws {
        for inside in [true,false] {
            let locale = "<locale><style-options punctuation-in-quote=\"\(inside)\"/><terms><term name=\"open-quote\">«</term><term name=\"close-quote\">»</term><term name=\"open-inner-quote\">‹</term><term name=\"close-inner-quote\">›</term></terms></locale>"
            #expect(try output("He said \"a 'small' thing\". ",locale:locale).plainText() == "He said «a ‹small› thing». Ibid.")
            #expect(try output("Say 'yes', then ",locale:locale).plainText() == "Say «yes», then ibid.")
        }
    }
    @Test func quotesAreLocalizedInBothClassesWithoutChangingInTextCapitalization() throws {
        #expect(try output("He said \"yes.\" ",note:false).plainText() == "He said “yes.” ibid.")
        #expect(try output("He said \"yes.\" ",note:true).plainText() == "He said “yes.” Ibid.")
    }
    @Test func quotedPrefixKeepsTheReplacementBoundaryAndResolvesTheFullStopExample() throws {
        let s = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"note\"><citation><layout delimiter=\"; \"><choose><if position=\"subsequent\"><text term=\"ibid\"/></if><else><text variable=\"title\"/></else></choose></layout></citation></style>")
        let result = try s.format(items:CSLCitationHistoryTests().items(),citations:[.init(items:[.init(id:"a"),.init(id:"a",prefix:". He said \"Please work.\" ")],noteIndex:1)])
        #expect(result.citations[0].plainText() == "Zebra. He said “Please work.” Ibid.")
    }
    @Test func linksFormattingAndInputDataArePreserved() throws {
        let raw = "He said \"yes.\" "
        let citation = CSLCitation(items:[.init(id:"a",prefix:raw,suffix:" He said \"suffix\"")],noteIndex:1)
        let result = try style().format(items:CSLCitationHistoryTests().items(),citations:[citation])
        #expect(citation.items[0].prefix == raw)
        #expect(result.citations[0].plainText() == "He said “yes.” Ibid. He said \"suffix\"")
        guard case .xref(let target,let children,_) = result.citations[0].first else { Issue.record("Missing link"); return }
        #expect(target.raw == "a")
        #expect(children.contains { if case .emphasis(let nodes,_) = $0 { return nodes.plainText() == "Ibid." }; return false })
    }
    @Test func unquotedCatalogFieldsRetainTheirOwnLiteralQuotes() throws {
        let s = try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\"><citation><layout><text variable=\"title\"/></layout></citation></style>")
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("A 'literal' title")])
        let result = try s.format(items:[item],citations:[.init(items:[.init(id:"a",prefix:"Say 'prefix', then ")])])
        #expect(result.citations[0].plainText() == "Say “prefix”, then A 'literal' title")
        #expect(item["title"] == .string("A 'literal' title"))
    }
    @Test func prefixQuotesAndLiteralMarkupReachAllBackends() throws {
        let nodes = try output("<literal> says \"yes.\" & ",linked:false)
        var document = AdocParser().parse(text:"placeholder")
        guard case .paragraph(var paragraph) = document.blocks[0] else { Issue.record("Missing paragraph"); return }
        paragraph.text = .init(inlines:nodes); document.blocks = [.paragraph(paragraph)]
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("&lt;literal&gt; says “yes.” &amp; "))
        }
        let layout = try #require(JSONSerialization.jsonObject(with:NativePDFRenderer().render(document).layoutJSON) as? [String:Any])
        let lines = try #require(layout["lines"] as? [[String:Any]])
        let text = lines.filter { $0["kind"] as? String == "paragraph" }.map { line in
            (line["runs"] as? [[String:Any]] ?? []).compactMap { ($0["sourceText"] ?? $0["text"]) as? String }.joined()
        }.joined(separator:"\n")
        #expect(text == "<literal> says “yes.” & ibid.")
    }
}
