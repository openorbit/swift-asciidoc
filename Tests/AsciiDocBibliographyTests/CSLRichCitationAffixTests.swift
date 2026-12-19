// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL rich citation-item affixes")
struct CSLRichCitationAffixTests {
    let helper = CSLSuffixQuoteTests()
    func html(_ prefix: String = "", suffix: String = "", rule: String = #"<text variable="title"/>"#, inside: Bool = false) throws -> String {
        HtmlInlineRenderer().render(try helper.output(suffix,inside:inside,prefix:prefix,rule:rule,linked:false),context:.init())
    }
    @Test func prefixAndSuffixUseTheSharedSemanticMarkupDialect() throws {
        #expect(try html("<i>See</i> ",suffix:" <b>also</b> <sup>2</sup><sub>x</sub>") == "<em>See</em> Title <strong>also</strong> <sup>2</sup><sub>x</sub>")
        #expect(try html("<sc>See</sc> ") == "<span style=\"font-variant:small-caps;\">See</span> Title")
        #expect(try html("<span style=\"font-variant:small-caps;\">See</span> ") == "<span style=\"font-variant:small-caps;\">See</span> Title")
    }
    @Test func quotesPairAcrossFontBoundariesAndKeepTheirOwnFonts() throws {
        #expect(try html("<b>\"Say</b> <i>yes\"</i>, ",suffix:" 'a <i>small</i> thing'.") == "<strong>“Say</strong> <em>yes”</em>, Title “a <em>small</em> thing”.")
        #expect(try html("<i>‘a \"small\" thing’</i>, ") == "<em>‘a “small” thing’</em>, Title")
        let unpaired = try html("<i>\"open </i>",suffix:" <b>close\"</b>")
        #expect(unpaired == "<em>&quot;open </em>Title <strong>close&quot;</strong>")
    }
    @Test func suffixPunctuationKeepsExplicitFontsWhenMovedIntoStyleQuotes() throws {
        let quoted = #"<text variable="title" quotes="true"/>"#
        #expect(try html(suffix:"<b>.</b> <i>Next</i>",rule:quoted,inside:true) == "“Title<strong>.</strong>” <em>Next</em>")
        #expect(try html(suffix:"<b>.</b> <i>Next</i>",rule:quoted) == "“Title”<strong>.</strong> <em>Next</em>")
        #expect(try html(suffix:"<b>..</b> <i>Next</i>",rule:#"<text variable="title" suffix="."/>"#) == "Title. <em>Next</em>")
    }
    @Test func layoutCaseRulesRespectAffixProtectionAndToggleFonts() throws {
        let style = try CSLStyle(xml:#"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation><layout font-style="italic" text-case="uppercase"><text variable="title"/></layout></citation></style>"#)
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("Title")])
        let citation = CSLCitation(items:[.init(id:"a",prefix:#"<span class="nocase">See</span> <i>also</i> "#,suffix:#" <span class="nodecor">after</span> <sup>x</sup>"#)])
        let result = try style.format(items:[item],citations:[citation],linkCitations:false)
        #expect(result.citations[0].plainText() == "See ALSO TITLE AFTER x")
        let output = HtmlInlineRenderer().render(result.citations[0],context:.init())
        #expect(output.contains("font-style:normal;"))
        #expect(output.contains("<sup>x</sup>"))
    }
    @Test func markupIsBoundedUnknownTagsStayLiteralAndEntitiesDecodeOnce() throws {
        #expect(try html("&lt;i&gt;literal&lt;/i&gt; &amp;amp; ") == "&lt;i&gt;literal&lt;/i&gt; &amp;amp; Title")
        #expect(try html("<unknown>literal</unknown> ") == "&lt;unknown&gt;literal&lt;/unknown&gt; Title")
        #expect(try html("<i>broken ") == "&lt;i&gt;broken Title")
        let nested = String(repeating:"<b>",count:65)+"text"+String(repeating:"</b>",count:65)+" "
        #expect(try html(nested).contains("&lt;b&gt;"))
    }
    @Test func visiblePrefixControlsDelimitersAndNoteTermCapitalization() throws {
        let style = try helper.style(rule:#"<text term="ibid"/>"#)
        let items = try [CSLItem(fields:["id":.string("a"),"type":.string("book")]),CSLItem(fields:["id":.string("b"),"type":.string("book")])]
        let citation = CSLCitation(items:[.init(id:"a",prefix:"<i>This was said.</i> "),.init(id:"b",prefix:"<b>,</b> also ")])
        let result = try style.format(items:items,citations:[citation],linkCitations:false)
        #expect(result.citations[0].plainText() == "This was said. Ibid., also ibid.")
        let empty = try style.format(items:items,citations:[.init(items:[.init(id:"a",prefix:"<i></i>")])],linkCitations:false)
        #expect(empty.citations[0].plainText() == "Ibid.")
    }
    @Test func linksAndSourceStringsRemainIntactAndReachEveryBackend() throws {
        let prefix = "<i>See</i> ", suffix = " <b>also</b>"
        let citation = CSLCitation(items:[.init(id:"a",prefix:prefix,suffix:suffix)])
        let item = try CSLItem(fields:["id":.string("a"),"type":.string("book"),"title":.string("Title")])
        let result = try helper.style(rule:#"<text variable="title"/>"#).format(items:[item],citations:[citation])
        guard case .xref(let target,let children,_) = result.citations[0].first else { Issue.record("Missing citation link"); return }
        #expect(target.raw == "a")
        #expect(HtmlInlineRenderer().render(children,context:.init()) == "<em>See</em> Title <strong>also</strong>")
        #expect(citation.items[0].prefix == prefix && citation.items[0].suffix == suffix)
        let nodes = try helper.output(suffix,prefix:prefix,rule:#"<text variable="title"/>"#,linked:false)
        var document = AdocParser().parse(text:"placeholder")
        guard case .paragraph(var paragraph) = document.blocks[0] else { Issue.record("Missing paragraph"); return }
        paragraph.text = .init(inlines:nodes); document.blocks = [.paragraph(paragraph)]
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(!rendered.contains("&lt;i&gt;See"))
            #expect(rendered.contains("See"))
        }
        #expect(String(decoding:try NativePDFRenderer().render(document).layoutJSON,as:UTF8.self).contains("Title"))
    }
}
