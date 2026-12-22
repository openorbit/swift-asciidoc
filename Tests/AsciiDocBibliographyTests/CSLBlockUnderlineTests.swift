// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Structured CSL bibliography underline inheritance")
struct CSLBlockUnderlineTests {
    func style(_ body: String, layout: String = "", extra: String = "", aligned: Bool = true) throws -> CSLStyle {
        let alignment = aligned ? "second-field-align=\"margin\"" : ""
        return try CSLStyle(xml:"<style xmlns=\"http://purl.org/net/xbiblio/csl\" version=\"1.0\" class=\"in-text\">\(extra)<citation><layout><text value=\"cite\"/></layout></citation><bibliography \(alignment)><layout \(layout)>\(body)</layout></bibliography></style>")
    }
    func entry(_ style: CSLStyle) throws -> CSLFormattedEntry {
        try style.format(items:[CSLInputMarkupTests().item("Body")],citations:[.init(items:[.init(id:"a")])],linkCitations:false).bibliography[0]
    }
    func underlined(_ nodes: [AdocInline]) throws -> String {
        try SemanticFlow.runs(nodes,style:.regular).filter { $0.underline == true }.map(\.text).joined()
    }
    @Test func layoutDecorationIncludesMarginLabelsAndTheirAffixes() throws {
        let result = try entry(style(#"<text value="1"/><text variable="title"/><text value="Note" display="block"/>"#,layout:#"text-decoration="underline" prefix="[" suffix="]""#))
        let first = try #require(result.parts.first)
        #expect(try underlined(first.label) == "[1")
        #expect(try underlined(result.parts.flatMap(\.body)) == "BodyNote]")
    }
    @Test func groupAndMacroScopesRetainUnderlineAcrossDisplayedParts() throws {
        let displayed = #"<text value="A" display="block"/><text value="B" display="indent"/>"#
        let macro = "<macro name=\"parts\">\(displayed)</macro>"
        for body in ["<group text-decoration=\"underline\">\(displayed)</group>",#"<text macro="parts" text-decoration="underline"/>"#] {
            let result = try entry(style(body,extra:macro,aligned:false))
            #expect(result.parts.count == 2)
            #expect(try underlined(result.parts.flatMap(\.body)) == "AB")
        }
    }
    @Test func childResetsEndOnlyTheirOwnScopeAndCanReenableDecoration() throws {
        let body = #"<group text-decoration="underline"><text value="A" display="block"/><group text-decoration="none"><text value="B" display="block"/><text value="C" display="block" text-decoration="underline"/></group><text value="D" display="block"/></group>"#
        let result = try entry(style(body,aligned:false))
        #expect(result.parts.map { $0.body.plainText() } == ["A","B","C","D"])
        #expect(try underlined(result.parts.flatMap(\.body)) == "ACD")
        let resetLabel = try entry(style(#"<text value="1" text-decoration="none"/><text value="Body"/>"#,layout:#"text-decoration="underline""#))
        #expect(try underlined(resetLabel.parts.flatMap(\.label)).isEmpty)
        #expect(try underlined(resetLabel.parts.flatMap(\.body)) == "Body")
    }
    @Test func inheritedDecorationReachesEveryPublicationBackendWithoutSourceChanges() throws {
        let source = try CSLInputMarkupTests().item("Body"), original = source.fields
        let body = #"<text value="1"/><text variable="title"/><group text-decoration="underline"><text value="Block" display="block"/><text value="Note" display="block"/></group>"#
        let document = try CSLBlockLayoutTests().document([source],style:style(body,layout:#"text-decoration="underline""#))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            let expected = backend == .html5 ? #"<span style="text-decoration:underline;">1</span>"# : backend == .docbook5 ? #"<emphasis role="underline">1</emphasis>"# : #"\uline{1}"#
            #expect(output.contains(expected))
        }
        let native = try NativePDFRenderer().render(document)
        let page = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        #expect(page.lines.first { $0.marker != nil }?.marker?.runs?.first?.underline == true)
        #expect(page.lines.contains { $0.runs.contains { $0.text.contains("Body") && $0.underline == true } })
        #expect(source.fields == original)
    }
}
