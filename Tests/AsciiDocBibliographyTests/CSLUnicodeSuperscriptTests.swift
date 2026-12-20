// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL Unicode superscript display")
struct CSLUnicodeSuperscriptTests {
    func result(_ title: String, rule: String = #"<text variable="title"/>"#) throws -> CSLResult {
        try CSLTests().style(rule,bibliography:rule).format(items:[CSLInputMarkupTests().item(title)],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    func html(_ nodes: [AdocInline]) -> String { HtmlInlineRenderer().render(nodes,context:.init()) }
    @Test(arguments:[("x² + y³","x<sup>2</sup> + y<sup>3</sup>"),("1ʳᵉ","1<sup>r</sup><sup>e</sup>"),("™ ℠","<sup>TM</sup> <sup>SM</sup>"),("ª º","<sup>a</sup> <sup>o</sup>"),("ˠ","<sup>ɣ</sup>"),("\u{1e030}","<sup>а</sup>")])
    func pinnedSuperscriptFormsBecomeSemanticScripts(_ example: (String,String)) throws {
        let result = try result(example.0)
        #expect(html(result.citations[0]) == "["+example.1+"]")
        #expect(html(result.bibliography[0].body) == example.1)
    }
    @Test func combiningMarksStayRaisedAndOtherCompatibilityCharactersStayLiteral() throws {
        #expect(try html(result("ᵉ\u{0301} normal é ﬀ ₂ Ａ").bibliography[0].body) == "<sup>e\u{0301}</sup> normal é ﬀ ₂ Ａ")
    }
    @Test func numberAffixesAndFrenchOrdinalTermsShareTheProjection() throws {
        let source = try CSLEmptySortKeyTests().item("a",["edition":.number(1)])
        let style = try CSLFrenchLocaleTests().style(#"<number variable="edition" form="ordinal"/>"#)
        let result = try style.format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(html(result.citations[0]) == "1<sup>r</sup><sup>e</sup>")
        let affixed = try CSLTests().style(#"<number variable="edition" prefix="ª" suffix="º"/>"#).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(html(affixed.citations[0]) == "[<sup>a</sup>1<sup>o</sup>]")
    }
    @Test func fontsProtectionAndLinkTargetsSurviveWithoutSourceMutation() throws {
        let source = try CSLInputMarkupTests().item("<i>x²</i>"), original = source.fields
        let formatted = try CSLTests().style(#"<text variable="title"/>"#).format(items:[source],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
        #expect(html(formatted.citations[0]) == "[<em>x<sup>2</sup></em>]")
        #expect(try html(result("<span class='nocase'>x²</span>",rule:#"<text variable="title" text-case="uppercase"/>"#).citations[0]) == "[x<sup>2</sup>]")
        let target = "https://example.com/²"
        let linked: [AdocInline] = [.link(target:target,text:[.text("x²",span:nil)],span:nil)]
        let projected = CSLUnicodeSuperscripts.publication(linked)
        guard case .link(let actual,let body,_) = projected[0] else { Issue.record("Expected link"); return }
        #expect(actual == target)
        #expect(html(body) == "x<sup>2</sup>")
        #expect(source.fields == original)
        #expect(CSLUnicodeSuperscripts.publication(projected) == projected)
    }
    @Test func explicitScriptsCodeMathAndOpaquePayloadsRetainTheirText() throws {
        let explicit: [AdocInline] = [.superscript([.text("²",span:nil)],span:nil),.subscript([.text("³",span:nil)],span:nil),.mono([.text("x²",span:nil)],span:nil),.math(kind:.latex,body:"x²",display:false,span:nil),.passthrough("ª",span:nil)]
        #expect(CSLUnicodeSuperscripts.publication(explicit) == explicit)
        let rule = #"<group vertical-align="sup"><text value="²"/><text value="³" vertical-align="baseline"/></group>"#
        let nodes = try result("unused",rule:rule).bibliography[0].body
        #expect(html(nodes) == "<sup>²</sup><sup>3</sup>")
        #expect(try SemanticFlow.runs(nodes,style:.regular).allSatisfy { $0.script == .superscript })
    }
    @Test func entityDecodingHappensOnceAndLiteralTagsAreNotReparsed() throws {
        #expect(try html(result("&#xB2;").bibliography[0].body) == "<sup>2</sup>")
        #expect(try html(result("&amp;#xB2;").bibliography[0].body) == "&amp;#xB2;")
        #expect(try html(result("&lt;sup&gt;²&lt;/sup&gt;").bibliography[0].body) == "&lt;sup&gt;<sup>2</sup>&lt;/sup&gt;")
    }
    @Test func bibliographyPartsProjectBodiesAndKeepPlainColumnLabels() throws {
        let source = try CSLInputMarkupTests().item("Title²")
        let rule = #"<text value="ª" display="left-margin"/><text variable="title" display="right-inline"/><text value="annotation" display="block"/>"#
        let style = try CSLTests().style(#"<text variable="title"/>"#,bibliography:rule)
        let result = try style.format(items:[source],citations:[.init(items:[.init(id:"a")])])
        let part = try #require(result.bibliography[0].parts.first)
        #expect(part.label == [.text("ª",span:nil)])
        #expect(html(part.body) == "Title<sup>2</sup>")
        let legacy = try CSLTests().style(#"<text variable="title"/>"#,bibliography:#"<text value="ª"/><text variable="title"/>"#,bibOptions:#"second-field-align="flush""#)
        let legacyResult = try legacy.format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(legacyResult.bibliography[0].label == [.text("ª",span:nil)])
        let document = try CSLBlockLayoutTests().document([source],style:style)
        _ = try NativePDFRenderer().render(document)
    }
    @Test func FrenchOrdinalsReachAllBackendsAndUseRealNativeScriptGeometry() throws {
        let source = try CSLEmptySortKeyTests().item("a",["edition":.number(1),"title":.string("Title")]), original = source.fields
        let style = try CSLFrenchLocaleTests().style(#"<number variable="edition" form="ordinal"/><text variable="title" prefix=" "/>"#)
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            let expected = backend == .html5 ? "1<sup>r</sup><sup>e</sup>" : backend == .docbook5 ? "1<superscript>r</superscript><superscript>e</superscript>" : #"1\textsuperscript{r}\textsuperscript{e}"#
            #expect(rendered.contains(expected))
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        let line = try #require(layout.lines.first { $0.runs.contains { $0.script == .superscript } })
        let scripts = line.runs.filter { $0.script == .superscript }
        #expect(scripts.map(\.text).joined() == "re")
        let run = try #require(scripts.first)
        #expect(run.fontSize(line.size) < line.size)
        #expect(run.baseline(line.baseline,size:line.size) < line.baseline)
        #expect(source.fields == original)
    }
}
