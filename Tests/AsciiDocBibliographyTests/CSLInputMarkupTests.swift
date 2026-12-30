// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL rich input markup")
struct CSLInputMarkupTests {
    func item(_ title: String, id: String = "a") throws -> CSLItem {
        try .init(fields:["id":.string(id),"type":.string("book"),"title":.string(title)])
    }
    func output(_ title: String, rule: String = "<text variable=\"title\"/>", extra: String = "") throws -> [AdocInline] {
        try CSLTests().style(rule,extra:extra).format(items:[item(title)],citations:[.init(items:[.init(id:"a")])],linkCitations:false).citations[0]
    }
    @Test func nestedMarkupBecomesSemanticInlines() throws {
        let result = try output("A <i>study of <b>Swift</b></i> and H<sub>2</sub>O with x<sup>2</sup>")
        #expect(result.plainText() == "[A study of Swift and H2O with x2]")
        #expect(result.contains { if case .styled(let xs,let style,_) = $0, style.italic == .toggle { return xs.contains { if case .styled(_,let inner,_) = $0 { return inner.bold == .toggle }; return false } }; return false })
        #expect(result.contains { if case .subscript = $0 { return true }; return false })
        #expect(result.contains { if case .superscript = $0 { return true }; return false })
    }
    @Test(arguments:[("title","This IS a Pen That Is a smith Pencil"),("uppercase","THIS IS A PEN THAT IS A smith PENCIL"),("lowercase","this is a pen that is a smith pencil")])
    func nocaseResistsCaseRules(_ example: (String,String)) throws {
        #expect(try output("This IS a pen that is a <span class=\"nocase\"><i>smith</i></span> pencil",rule:"<text variable=\"title\" text-case=\"\(example.0)\"/>").plainText() == "[\(example.1)]")
    }
    @Test func protectionSurvivesMacrosAffixesStrippingAndUnicodeExpansion() throws {
        let macro = "<macro name=\"title\"><text variable=\"title\" strip-periods=\"true\" prefix=\"pre. \"/></macro>"
        let rule = "<group text-case=\"lowercase\"><group text-case=\"uppercase\"><text macro=\"title\"/></group></group>"
        #expect(try output("ßeta <span class='nocase'>i.Pad</span> <b>RÉSUMÉ</b>",rule:rule,extra:macro).plainText() == "[pre. sseta iPad résumé]")
        let titleThenUpper = "<group text-case=\"uppercase\"><text variable=\"title\" text-case=\"title\"/></group>"
        #expect(try output("ßeta <span class='nocase'>iPad</span> science",rule:titleThenUpper).plainText() == "[SSETA iPad SCIENCE]")
    }
    @Test func protectionSurvivesQuotesPunctuationAndJoins() throws {
        let rule = "<group text-case=\"uppercase\"><text variable=\"title\" quotes=\"true\" suffix=\".\"/><text value=\" extra\"/></group>"
        #expect(try output("<span class='nocase'>iPad</span>",rule:rule).plainText() == "[“iPad.” EXTRA]")
        let join = "<group text-case=\"uppercase\"><text value=\"see.\"/><text variable=\"title\"/></group>"
        #expect(try output("<span class='nocase'>.iPad</span>",rule:join).plainText() == "[SEE.iPad]")
    }
    @Test func superscriptsAndSubscriptsAreImplicitlyCaseProtected() throws {
        let rule = "<text variable=\"title\" text-case=\"uppercase\"/>"
        #expect(try output("a <sup>mRNA</sup> and <sub>iPad</sub> study",rule:rule).plainText() == "[A mRNA AND iPad STUDY]")
    }
    @Test func entitiesDecodeOnceAfterMarkupRecognition() throws {
        #expect(try output("A &amp; B &lt;i&gt;literal&lt;/i&gt; &#x03B2; &#233; &nbsp; &unknown; &amp;lt;").plainText() == "[A & B <i>literal</i> β é \u{00a0} &unknown; &lt;]")
        #expect(try output("&#0; &#1; &#xD800; &#xFFFE; &#x110000;").plainText() == "[&#0; &#1; &#xD800; &#xFFFE; &#x110000;]")
    }
    @Test(arguments:["<i>unclosed","<b>bad</i>","<i onclick='x'>literal</i>","<script>alert(1)</script>","<span class='other'>raw</span>"])
    func unsupportedOrMalformedMarkupStaysLiteral(_ value: String) throws {
        #expect(try output(value).plainText() == "[\(value)]")
    }
    @Test func nestedUnknownSpansDoNotCloseNocaseEarly() throws {
        #expect(try output("<span class='nocase'>iPad <span class='other'>x</span> name</span> end",rule:"<text variable=\"title\" text-case=\"uppercase\"/>").plainText() == "[iPad <span class='other'>x</span> name END]")
        let deep = String(repeating:"<i>",count:65)+"a"+String(repeating:"</i>",count:65)
        #expect(try output(deep).plainText() == "[\(deep)]")
    }
    @Test func emptyMarkupDoesNotResurrectSuppressedGroupsAndStyleLiteralsStayLiteral() throws {
        #expect(try output("<span class='nocase'></span>",rule:"<group><text value=\"Title: \"/><text variable=\"title\"/></group>").plainText().isEmpty)
        #expect(try output("ignored",rule:"<text value=\"&lt;i&gt;literal&lt;/i&gt;\"/>").plainText() == "[<i>literal</i>]")
    }
    @Test func directAndMacroSortKeysExcludeRecognizedMarkup() throws {
        for key in ["variable=\"title\"","macro=\"title\""] {
            let style = try CSLStyle(xml:"""
            <style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><macro name="title"><text variable="title"/></macro><citation><sort><key \(key)/></sort><layout delimiter=", "><text variable="title"/></layout></citation></style>
            """)
            let result = try style.format(items:[item("<i>Zulu</i>",id:"a"),item("Alpha",id:"b")],citations:[.init(items:[.init(id:"a"),.init(id:"b")])])
            #expect(result.citations[0].plainText() == "Alpha, Zulu")
        }
    }
    @Test func semanticMarkupReachesEveryBackendWithoutRawPassthrough() throws {
        let style = try CSLTests().style("<text variable=\"title\" text-case=\"title\"/>",bibliography:"<text variable=\"title\" text-case=\"title\"/>")
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item("a <i>study</i> of <span class='nocase'>iPad</span> and x<sup>2</sup>")])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains("iPad"))
            #expect(rendered.contains(backend == .html5 ? "<em>Study</em>" : "<emphasis role=\"italic\">Study</emphasis>"))
            #expect(!rendered.contains("nocase"))
        }
        let pdf = try NativePDFRenderer().render(document)
        #expect(String(decoding:pdf.layoutJSON,as:UTF8.self).contains("iPad"))
    }
}
