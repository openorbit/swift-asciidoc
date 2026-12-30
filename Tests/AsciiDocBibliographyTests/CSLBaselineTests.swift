// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL baseline alignment resets")
struct CSLBaselineTests {
    func rule(_ script: String = "sup") -> String {
        "<group vertical-align=\"\(script)\"><text value=\"before\"/><text variable=\"title\" vertical-align=\"baseline\"/><text value=\"after\"/></group>"
    }
    func result(_ rule: String) throws -> CSLResult {
        try CSLTests().style(rule,bibliography:rule).format(items:[CSLInputMarkupTests().item("normal")],citations:[.init(items:[.init(id:"a")])],linkCitations:false)
    }
    func html(_ nodes: [AdocInline]) -> String { HtmlInlineRenderer().render(nodes,context:.init()) }
    @Test(arguments:[("sup","sup"),("sub","sub")])
    func baselineEndsAndThenRestoresTheSurroundingScript(_ example: (String,String)) throws {
        let result = try result(rule(example.0)), tag = example.1
        #expect(html(result.citations[0]) == "[<\(tag)>before</\(tag)>normal<\(tag)>after</\(tag)>]")
        #expect(html(result.bibliography[0].body) == "<\(tag)>before</\(tag)>normal<\(tag)>after</\(tag)>")
        let runs = try SemanticFlow.runs(result.bibliography[0].body,style:.regular)
        let normal = try #require(runs.first { $0.text == "normal" })
        #expect(normal.script == nil)
        #expect(normal.fontSize(10) == 10)
        #expect(normal.baseline(20,size:10) == 20)
        #expect(runs.first?.script == (example.0 == "sup" ? .superscript : .subscript))
        #expect(runs.last?.script == runs.first?.script)
    }
    @Test func baselineRetainsFontsLinksAndNestedExplicitScripts() throws {
        let rule = #"<group vertical-align="sup" font-style="italic"><text value="A"/><group vertical-align="baseline" font-weight="bold"><text variable="title"/><text value="2" vertical-align="sub"/></group><text value="Z"/></group>"#
        let nodes = try result(rule).bibliography[0].body
        let runs = try SemanticFlow.runs(nodes,style:.regular)
        let normal = try #require(runs.first { $0.text == "normal" })
        #expect(normal.style == .boldItalic)
        #expect(normal.script == nil)
        #expect(runs.first { $0.text == "2" }?.script == .subscript)
        #expect(runs.first { $0.text == "Z" }?.script == .superscript)
        let linked: [AdocInline] = [.superscript([.link(target:"https://example.com",text:[.text("A",span:nil),.styled([.text("B",span:nil)],style:.init(verticalAlignment:.baseline),span:nil),.text("C",span:nil)],span:nil)],span:nil)]
        let rendered = html(linked)
        #expect(rendered.components(separatedBy:"href=\"https://example.com\"").count == 4)
        #expect(try SemanticFlow.runs(linked,style:.regular).allSatisfy { $0.link != nil })
        #expect(try SemanticFlow.runs(linked,style:.regular).first { $0.text == "B" }?.script == nil)
    }
    @Test func baselineOutsideScriptsIsPlainAndPreservesEmptyLinkFallbacks() throws {
        let nodes: [AdocInline] = [.link(target:"https://example.com",text:[],span:nil),.styled([.text("plain",span:nil)],style:.init(verticalAlignment:.baseline),span:nil)]
        #expect(html(nodes) == "<a href=\"https://example.com\"></a>plain")
        #expect(try SemanticFlow.runs(nodes,style:.regular).first?.text == "https://example.com")
        #expect(try result(#"<text variable="title" vertical-align="baseline"/>"#).bibliography[0].body == [.text("normal",span:nil)])
    }
    @Test func alignmentMetadataRoundTripsAndOldStyleJSONRemainsCompatible() throws {
        let change = AdocInlineStyle(italic:.toggle,verticalAlignment:.baseline)
        let nodes: [AdocInline] = [.styled([.text("normal",span:nil)],style:change,span:nil)]
        let data = try JSONEncoder().encode(nodes.toASGInlines())
        let decoded = try JSONDecoder().decode(ASGInlines.self,from:data)
        guard case .span(let span) = decoded[0] else { Issue.record("Expected styled span"); return }
        #expect(span.style == change)
        #expect(try JSONDecoder().decode(AdocInlineStyle.self,from:Data(#"{"italic":"on"}"#.utf8)).verticalAlignment == nil)
        #expect(AdocInlineAlignment.resolved(AdocInlineAlignment.resolved(nodes)) == AdocInlineAlignment.resolved(nodes))
    }
    @Test func scriptOnlyTreesStayIdenticalAndUnsupportedNestedScriptsStayExplicit() throws {
        let nested: [AdocInline] = [.superscript([.superscript([.text("nested",span:nil)],span:nil)],span:nil)]
        #expect(AdocInlineAlignment.resolved(nested) == nested)
        #expect(throws:NativePDFError.self) { try SemanticFlow.runs(nested,style:.regular) }
        let mixed = nested + [.styled([.text("normal",span:nil)],style:.init(verticalAlignment:.baseline),span:nil)]
        #expect(throws:NativePDFError.self) { try SemanticFlow.runs(mixed,style:.regular) }
    }
    @Test func baselineAcrossMacroAndDisplayScopesReachesAllBackendsAndNativeGeometry() throws {
        let source = try CSLInputMarkupTests().item("normal"), original = source.fields
        let rule = self.rule()
        let style = try CSLTests().style(#"<text macro="content"/>"#,bibliography:#"<group display="block"><text macro="content"/></group>"#,extra:"<macro name=\"content\">\(rule)</macro>")
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            let expected = backend == .html5 ? "<sup>before</sup>normal<sup>after</sup>" : backend == .docbook5 ? "<superscript>before</superscript>normal<superscript>after</superscript>" : #"\textsuperscript{before}normal\textsuperscript{after}"#
            #expect(rendered.contains(expected))
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        let line = try #require(layout.lines.first { $0.runs.contains { $0.text == "normal" } })
        let normal = try #require(line.runs.first { $0.text == "normal" })
        #expect(normal.fontSize(line.size) == line.size)
        #expect(normal.baseline(line.baseline,size:line.size) == line.baseline)
        #expect(source.fields == original)
    }
    @Test(arguments:[AdocInlineStyle.VerticalAlignment.superscript,.subscript])
    func explicitSemanticScriptValuesCanContainBaselineResets(_ alignment: AdocInlineStyle.VerticalAlignment) throws {
        let nodes: [AdocInline] = [.styled([.text("A",span:nil),.styled([.text("B",span:nil)],style:.init(verticalAlignment:.baseline),span:nil),.text("C",span:nil)],style:.init(verticalAlignment:alignment),span:nil)]
        let tag = alignment == .superscript ? "sup" : "sub"
        #expect(html(nodes) == "<\(tag)>A</\(tag)>B<\(tag)>C</\(tag)>")
        #expect(try SemanticFlow.runs(nodes,style:.regular).first { $0.text == "B" }?.script == nil)
    }
    @Test func outerWordCaseDistinguishesBaselineTextFromScriptText() throws {
        let xml = #"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><citation><layout text-case="capitalize-all"><group vertical-align="sup"><text value="before "/><text value="normal words" vertical-align="baseline"/><text value=" after"/></group></layout></citation></style>"#
        let result = try CSLStyle(xml:xml).format(items:[CSLInputMarkupTests().item("unused")],citations:[.init(items:[.init(id:"a")])])
        #expect(result.citations[0].plainText() == "before Normal Words after")
    }
    @Test func baselineOnlyLabelsRemainPlainForNativeBibliographies() throws {
        let rule = #"<text variable="citation-number" vertical-align="baseline"/><text variable="title"/>"#
        let style = try CSLTests().style(#"<text variable="title"/>"#,bibliography:rule,bibOptions:#"second-field-align="flush""#)
        let source = try CSLInputMarkupTests().item("normal")
        let result = try style.format(items:[source],citations:[.init(items:[.init(id:"a")])])
        #expect(result.bibliography[0].label == [.text("1",span:nil)])
        let document = try CSLBlockLayoutTests().document([source],style:style)
        _ = try NativePDFRenderer().render(document)
    }
}
