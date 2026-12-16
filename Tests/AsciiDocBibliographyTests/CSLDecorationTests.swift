// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
import AsciiDocNativePDF
@testable import AsciiDocBibliography

@Suite("CSL reversible font decorations")
struct CSLDecorationTests {
    func nodes(_ title: String, attributes: String = "", extra: String = "", rule: String? = nil) throws -> [AdocInline] {
        let item = try CSLInputMarkupTests().item(title)
        return try CSLTests().style(rule ?? "<text variable=\"title\" \(attributes)/>",extra:extra).format(items:[item],citations:[.init(items:[.init(id:"a")])],linkCitations:false).citations[0]
    }
    func html(_ nodes: [AdocInline]) -> String { HtmlInlineRenderer().render(nodes,context:.init()) }
    @Test func italicAndBoldReverseIndependentlyAndRestoreAtEveryBoundary() throws {
        #expect(try html(nodes("One <i>Two <i>Three</i> Four</i> Five",attributes:"font-style=\"italic\"")) == "[<em>One <span style=\"font-style:normal;\">Two <em>Three</em> Four</span> Five</em>]")
        #expect(try html(nodes("One <b>Two</b> <i>Three</i>",attributes:"font-style=\"italic\" font-weight=\"bold\"")) == "[<strong><em>One <span style=\"font-weight:normal;\">Two</span> <span style=\"font-style:normal;\">Three</span></em></strong>]")
    }
    @Test func outerMacroDecorationControlsInputToggles() throws {
        let extra = "<macro name=\"title\"><text variable=\"title\"/></macro>"
        #expect(try html(nodes("a <i>word</i>",extra:extra,rule:"<group font-style=\"italic\"><text macro=\"title\"/></group>")) == "[<em>a <span style=\"font-style:normal;\">word</span></em>]")
    }
    @Test(arguments:["<sc>iPad</sc>","<span style=\"font-variant: small-caps;\">iPad</span>"])
    func smallCapsMarkupIsProtectedAndCanReverse(_ title: String) throws {
        #expect(try html(nodes("a \(title) study",attributes:"text-case=\"uppercase\"")) == "[A <span style=\"font-variant:small-caps;\">iPad</span> STUDY]")
        #expect(try html(nodes(title,attributes:"font-variant=\"small-caps\"")) == "[<span style=\"font-variant:small-caps;\"><span style=\"font-variant:normal;\">iPad</span></span>]")
    }
    @Test func explicitNormalAndNodecorResetOnlyTheirOwnScope() throws {
        let rule = "<group font-style=\"italic\" font-weight=\"bold\" font-variant=\"small-caps\"><text value=\"before \"/><text variable=\"title\" font-style=\"normal\" font-weight=\"normal\" font-variant=\"normal\"/><text value=\" after\"/></group>"
        let result = try nodes("plain",rule:rule)
        #expect(html(result).contains("font-style:normal;"))
        #expect(html(result).contains("font-weight:normal;"))
        #expect(html(result).contains("font-variant:normal;"))
        #expect(try html(nodes("<span class='nodecor'>plain</span>",attributes:"font-style=\"italic\" font-weight=\"bold\" font-variant=\"small-caps\"")).contains("font-style:normal;"))
    }
    @Test func styledSpansPreservePlainTextAndASGMetadata() throws {
        let value: AdocInline = .styled([.text("a & b",span:nil)],style:.init(italic:.toggle,smallCaps:.on),span:nil)
        #expect([value].plainText() == "a & b")
        let encoded = try JSONEncoder().encode([value].toASGInlines())
        let decoded = try JSONDecoder().decode(ASGInlines.self,from:encoded)
        guard case .span(let span) = decoded[0] else { Issue.record("Expected styled ASG span"); return }
        #expect(span.variant == .styled)
        #expect(span.style == .init(italic:.toggle,smallCaps:.on))
    }
    @Test func allBackendsCarryCombinedEmphasisSmallCapsAndResets() throws {
        let rule = "<text variable=\"title\" font-style=\"italic\" font-weight=\"bold\" font-variant=\"small-caps\"/>"
        let style = try CSLTests().style(rule,bibliography:rule)
        let item = try CSLInputMarkupTests().item("a <i>roman</i> <b>light</b> <sc>normal case</sc> end")
        let processor = try BibliographyProcessor(catalog:.init(sources:[.init(name:"data",items:[item])]),contexts:[.init(style:style)])
        let document = try processor.process(AdocParser().parse(text:"See cite:[a].\n\nbibliography::[]"))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5] {
            let rendered = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(rendered.contains(backend == .html5 ? "font-variant:small-caps;" : "role=\"smallcaps\""))
            #expect(rendered.contains(backend == .html5 ? "font-style:normal;" : "role=\"normal\""))
        }
        let pdf = try NativePDFRenderer().render(document)
        let layout = String(decoding:pdf.layoutJSON,as:UTF8.self)
        #expect(layout.contains("boldItalic"))
        #expect(layout.contains("smallCaps"))
        #expect(layout.contains("normal case"))
    }
}
