// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL oblique font styling")
struct CSLObliqueTests {
    func nodes(_ rule: String, title: String = "word") throws -> [AdocInline] {
        try CSLTests().style(rule,bibliography:rule).format(items:[CSLInputMarkupTests().item(title)],citations:[.init(items:[.init(id:"a")])],linkCitations:false).bibliography[0].body
    }
    @Test func obliqueUsesDistinctSemanticAndBackendStyles() throws {
        let value = try nodes(#"<text variable="title" font-style="oblique"/>"#)
        #expect(HtmlInlineRenderer().render(value,context:.init()) == #"<span style="font-style:oblique;">word</span>"#)
        #expect(DocBookInlineRenderer().render(value,context:.init()) == #"<emphasis role="oblique">word</emphasis>"#)
        #expect(LatexInlineRenderer().render(value,context:.init()) == #"{\normalfont \slshape word}"#)
        let run = try #require(SemanticFlow.runs(value,style:.regular).first)
        #expect(run.oblique == true && run.style == .regular)
    }
    @Test func normalAndItalicOverrideObliqueAndOuterStylingResumes() throws {
        let rule = #"<group font-style="oblique"><text value="A"/><text value="B" font-style="normal"/><text value="C" font-style="italic"/><text value="D"/></group>"#
        let value = try nodes(rule), runs = try SemanticFlow.runs(value,style:.regular)
        #expect(runs.map(\.oblique) == [true,nil,nil,true])
        #expect(runs.map(\.style) == [.regular,.regular,.italic,.regular])
        #expect(HtmlInlineRenderer().render(value,context:.init()).contains(#"<span style="font-style:normal;">B</span><em>C</em>"#))
        let inline = try nodes(#"<text variable="title" font-style="oblique"/>"#,title:"A <i>B <i>C</i></i> D")
        let inner = try SemanticFlow.runs(inline,style:.regular)
        #expect(inner.first { $0.text.contains("B") }?.style == .italic)
        #expect(inner.first { $0.text == "C" }?.style == .regular)
        #expect(inner.last?.oblique == true)
    }
    @Test func boldSmallCapsScriptsAndUnderlineRemainIndependent() throws {
        let value = try nodes(#"<text variable="title" font-style="oblique" font-weight="bold" font-variant="small-caps" text-decoration="underline" vertical-align="sup"/>"#)
        let run = try #require(SemanticFlow.runs(value,style:.regular).first)
        #expect(run.style == .bold && run.oblique == true)
        #expect(run.smallCaps == true && run.underline == true && run.script == .superscript)
        var plain = run; plain.oblique = nil
        let fonts = try FontCatalog()
        #expect(fonts.width(run,size:12) == fonts.width(plain,size:12))
        #expect(run.baseline(20,size:12) == plain.baseline(20,size:12))
    }
    @Test func slantMetadataSurvivesNormalizationAndOldJSONRemainsCompatible() throws {
        let style = AdocInlineStyle(underline:.on,slant:.oblique,verticalAlignment:.baseline)
        let value: [AdocInline] = [.styled([.text("word",span:nil)],style:style,span:nil)]
        let decoded = try JSONDecoder().decode(ASGInlines.self,from:JSONEncoder().encode(value.toASGInlines()))
        guard case .span(let span) = decoded[0] else { Issue.record("Expected styled ASG span"); return }
        #expect(span.style == style)
        #expect(try SemanticFlow.runs(value,style:.regular).first?.oblique == true)
        #expect(try JSONDecoder().decode(AdocInlineStyle.self,from:Data(#"{"italic":"on"}"#.utf8)).slant == nil)
        #expect(try JSONDecoder().decode(StyledRun.self,from:Data(#"{"text":"old","style":"regular"}"#.utf8)).oblique == nil)
    }
    @Test func hyphenatedFragmentsRetainSlantAndLogicalText() throws {
        let fonts = try FontCatalog()
        let provider = try NativePDFHyphenator(language:"test",patterns:"",exceptions:["re-pre-sen-ta-tion"],leftMinimum:1,rightMinimum:1)
        let width = fonts[.regular].pdf.width(of:"re-",size:12)+0.01
        let lines = try LineBreaker(fonts:fonts).detailed([.init(text:"representation",style:.regular,oblique:true)],size:12,width:width,hyphenator:provider)
        #expect(lines.contains { $0.hyphenated })
        #expect(lines.flatMap(\.runs).allSatisfy { $0.oblique == true })
        #expect(lines.flatMap(\.runs).map(\.logicalText).joined() == "representation")
        #expect(LineBreaker.merged([.init(text:"A",style:.regular,oblique:true)],[.init(text:"B",style:.regular)]).count == 2)
    }
    @Test func linkAnnotationsCoverSyntheticOverhangWithoutDoubleCountingSharedEdges() throws {
        let content: [AdocInline] = [.styled([.text("A",span:nil),.styled([.text("B",span:nil)],style:.init(slant:.normal),span:nil),.text("C",span:nil)],style:.init(slant:.oblique),span:nil)]
        let (page,_) = try CSLLabelLinkTests().layout([.link(target:"https://example.com",text:content,span:nil)])
        let line = try #require(page.lines.first { $0.marker != nil })
        let marker = try #require(line.marker)
        let link = try #require(page.links.first { $0.target.kind == .uri })
        #expect(page.links.filter { $0.target.kind == .uri }.count == 1)
        #expect(link.text == "ABC")
        #expect(link.x < marker.x && link.x+link.width > marker.x+marker.width)
        let fonts = try FontCatalog(), run = try #require(marker.runs?.first)
        let overhang = fonts.linkOverhang(run,size:line.size)
        #expect(abs(link.x-marker.x+overhang.left) < 0.001)
        #expect(abs(link.width-marker.width-overhang.left-overhang.right) < 0.001)
    }
    @Test func structuredLabelsAndMacrosReachAllBackendsAndNativePainting() throws {
        let source = try CSLInputMarkupTests().item("Body"), original = source.fields
        let xml = #"<style xmlns="http://purl.org/net/xbiblio/csl" version="1.0" class="in-text"><macro name="parts"><text value="Note" display="block"/></macro><citation><layout><text value="cite"/></layout></citation><bibliography second-field-align="margin"><layout font-style="oblique"><text value="1"/><text variable="title"/><text macro="parts"/></layout></bibliography></style>"#
        let document = try CSLBlockLayoutTests().document([source],style:CSLStyle(xml:xml))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains(backend == .html5 ? "font-style:oblique;" : backend == .docbook5 ? "role=\"oblique\"" : #"\slshape"#))
        }
        let pdf = try NativePDFRenderer().render(document)
        let page = try JSONDecoder().decode(PageLayout.self,from:pdf.layoutJSON)
        #expect(page.lines.first { $0.marker != nil }?.marker?.runs?.first?.oblique == true)
        #expect(page.lines.contains { $0.runs.contains { $0.text.contains("Body") && $0.oblique == true } })
        #expect(source.fields == original)
    }
    @Test func invalidStylesAndUnsupportedMonospaceCombinationsStillFail() throws {
        #expect(throws:CSLError.self) { try CSLTests().style(#"<text value="x" font-style="sideways"/>"#) }
        for value: [AdocInline] in [
            [.styled([.mono([.text("code",span:nil)],span:nil)],style:.init(slant:.oblique),span:nil)],
            [.mono([.styled([.text("code",span:nil)],style:.init(slant:.oblique),span:nil)],span:nil)]
        ] { #expect(throws:NativePDFError.self) { try SemanticFlow.runs(value,style:.regular) } }
    }
}
