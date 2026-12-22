// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL quote typography in citation suffixes")
struct CSLSuffixQuoteTests {
    func style(inside: Bool = false, note: Bool = true, locale: String = "", rule: String = #"<text variable="title" quotes="true" font-style="italic"/>"#) throws -> CSLStyle {
        try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"\(note ? "note" : "in-text")\"><locale><style-options punctuation-in-quote=\"\(inside)\"/></locale>\(locale)<citation><layout delimiter=\"; \">\(rule)</layout></citation><bibliography><layout><text variable=\"title\"/></layout></bibliography></style>")
    }
    func output(_ suffix: String, inside: Bool = false, note: Bool = true, locale: String = "", prefix: String = "", rule: String = #"<text variable="title" quotes="true" font-style="italic"/>"#, linked: Bool = true) throws -> [AdocInline] {
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("Title")])
        return try style(inside:inside,note:note,locale:locale,rule:rule).format(items:[item],citations:[.init(items:[.init(id:"a",prefix:prefix,suffix:suffix)])],linkCitations:linked).citations[0]
    }
    @Test(arguments:[
        (" And \"so it goes\""," And “so it goes”"),
        (" Say 'yes', then"," Say “yes”, then"),
        (" He said \"a 'small' thing\"."," He said “a ‘small’ thing”."),
        (" He said «yes»."," He said «yes»."),
        (" He said ‘a \"small\" thing’."," He said ‘a “small” thing’."),
        (" O'Brien's 5\" by 7\" panel."," O'Brien's 5\" by 7\" panel."),
        (" A \"broken quote."," A \"broken quote."),
        (" The dogs' 'study'"," The dogs' “study”")
    ])
    func balancedSuffixPairsAndLiteralExceptions(_ example: (String,String)) throws {
        for note in [true,false] { #expect(try output(example.0,note:note).plainText() == "“Title”"+example.1) }
    }
    @Test(arguments:[false,true])
    func leadingPeriodRespectsThePrecedingTitleWithoutMovingSuffixPunctuation(_ inside: Bool) throws {
        #expect(try output(". And \"so it goes\"",inside:inside).plainText() == (inside ? "“Title.” And “so it goes”" : "“Title”. And “so it goes”"))
        #expect(try output(" Say 'yes', then",inside:inside).plainText() == "“Title” Say “yes”, then")
    }
    @Test func localeTermsAndSeparateAffixScopesArePreserved() throws {
        let locale = #"<locale><terms><term name="open-quote">«</term><term name="close-quote">»</term><term name="open-inner-quote">‹</term><term name="close-inner-quote">›</term></terms></locale>"#
        #expect(try output(" He said \"a 'small' thing\".",locale:locale).plainText() == "«Title» He said «a ‹small› thing».")
        #expect(try output(" and \"suffix\"",prefix:"Say 'prefix', ").plainText() == "Say “prefix”, “Title” and “suffix”")
        #expect(try output(" close\"",prefix:"\"open ",rule:#"<text variable="title"/>"#).plainText() == "\"open Title close\"")
    }
    @Test func sourceAffixesLinksAndTitleFormattingStayIntact() throws {
        let suffix = " <literal> says \"yes\" &  more"
        let citation = CSLCitation(items:[.init(id:"a",suffix:suffix)])
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("Title")])
        let result = try style().format(items:[item],citations:[citation])
        #expect(citation.items[0].suffix == suffix)
        #expect(item["title"] == .string("Title"))
        guard case .xref(let target,let children,_) = result.citations[0].first else { Issue.record("Missing citation link"); return }
        #expect(target.raw == "a")
        #expect(children.contains { if case .emphasis(let xs,_) = $0 { return xs.plainText() == "Title" }; return false })
        #expect(HtmlInlineRenderer().render(result.citations[0],context:.init()).contains("&lt;literal&gt; says “yes” &amp;  more"))
    }
    @Test func styleSuffixesKeepTheirExistingLiteralTreatment() throws {
        let rule = #"<text variable="title" suffix=" &quot;style&quot;"/>"#
        #expect(try output(" 'item'",rule:rule).plainText() == "Title \"style\" “item”")
    }
    @Test func localizedSuffixQuotesReachEveryPublicationBackend() throws {
        let nodes = try output(" <literal> says \"yes\" & more",linked:false)
        var document = AdocParser().parse(text:"placeholder")
        guard case .paragraph(var paragraph) = document.blocks[0] else { Issue.record("Missing paragraph"); return }
        paragraph.text = .init(inlines:nodes); document.blocks = [.paragraph(paragraph)]
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("&lt;literal&gt; says “yes” &amp; more"))
        }
        let json = String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self)
        #expect(json.contains("<literal> says “yes” & more"))
    }
}
