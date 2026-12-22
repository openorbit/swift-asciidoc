// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL light font weights")
struct CSLLightWeightTests {
    func nodes(_ rule: String) throws -> [AdocInline] {
        try CSLTests().style(rule,bibliography:rule).format(items:[CSLInputMarkupTests().item("word")],citations:[.init(items:[.init(id:"a")])],linkCitations:false).bibliography[0].body
    }
    @Test func lightHasDistinctBackendOutputAndNativeFaces() throws {
        let value = try nodes(#"<text variable="title" font-weight="light"/>"#)
        #expect(HtmlInlineRenderer().render(value,context:.init()) == #"<span style="font-weight:300;">word</span>"#)
        #expect(DocBookInlineRenderer().render(value,context:.init()) == #"<emphasis role="light">word</emphasis>"#)
        #expect(LatexInlineRenderer().render(value,context:.init()) == #"{\normalfont \fontseries{l}\selectfont word}"#)
        #expect(try SemanticFlow.runs(value,style:.regular).first?.style == .light)
        let italic = try nodes(#"<text variable="title" font-weight="light" font-style="italic"/>"#)
        #expect(try SemanticFlow.runs(italic,style:.regular).first?.style == .lightItalic)
    }
    @Test func normalAndBoldOverrideLightThenRestoreTheOuterWeight() throws {
        let value = try nodes(#"<group font-weight="light"><text value="A"/><text value="B" font-weight="normal"/><text value="C" font-weight="bold"/><text value="D"/></group>"#)
        #expect(try SemanticFlow.runs(value,style:.regular).map(\.style) == [.light,.regular,.bold,.light])
        #expect(HtmlInlineRenderer().render(value,context:.init()).contains(#"<span style="font-weight:normal;">B</span><strong>C</strong>"#))
    }
    @Test func slantCapsScriptsAndUnderlineRemainIndependent() throws {
        let value = try nodes(#"<text variable="title" font-weight="light" font-style="oblique" font-variant="small-caps" text-decoration="underline" vertical-align="sub"/>"#)
        let run = try #require(SemanticFlow.runs(value,style:.regular).first)
        #expect(run.style == .light && run.oblique == true)
        #expect(run.smallCaps == true && run.underline == true && run.script == .subscript)
        let fonts = try FontCatalog()
        #expect(fonts.width(run,size:12) > 0)
    }
    @Test func weightMetadataSurvivesASGAndNormalizationWithoutChangingOldJSON() throws {
        let style = AdocInlineStyle(underline:.on,weight:.light,slant:.oblique,verticalAlignment:.baseline)
        let value: [AdocInline] = [.styled([.text("word",span:nil)],style:style,span:nil)]
        let decoded = try JSONDecoder().decode(ASGInlines.self,from:JSONEncoder().encode(value.toASGInlines()))
        guard case .span(let span) = decoded[0] else { Issue.record("Expected styled ASG span"); return }
        #expect(span.style == style)
        #expect(try SemanticFlow.runs(value,style:.regular).first?.style == .light)
        let old = try JSONDecoder().decode(AdocInlineStyle.self,from:Data(#"{"bold":"on"}"#.utf8))
        #expect(old.weight == nil && old.resolved(over:.init()).bold)
    }
    @Test(arguments:[false,true])
    func structuredLabelsUseTheMatchingFaceInEveryPublicationBackend(_ italic: Bool) throws {
        let label = "<text value=\"Label\" font-weight=\"light\" \(italic ? "font-style=\"italic\"" : "")/>"
        let style = try CSLRichLabelTests().style(label,structured:true)
        let source = try CSLRichLabelTests().record(), original = source.fields
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains(backend == .html5 ? "font-weight:300;" : backend == .docbook5 ? "role=\"light\"" : #"\fontseries{l}"#))
        }
        let result = try NativePDFRenderer().render(document)
        let page = try JSONDecoder().decode(PageLayout.self,from:result.layoutJSON)
        let line = try #require(page.lines.first { $0.marker != nil }), marker = try #require(line.marker)
        #expect(marker.runs?.first?.style == (italic ? .lightItalic : .light))
        #expect(String(decoding:result.data,as:UTF8.self).contains(italic ? "NotoSerif-LightItalic" : "NotoSerif-Light"))
        let fonts = try FontCatalog()
        #expect(abs(marker.width-fonts.width(try #require(marker.runs),size:line.size)) < 0.001)
        #expect(source.fields == original)
    }
    @Test(arguments:[false,true])
    func customFontSetsReportMissingLightFacesBeforeMeasurement(_ italic: Bool) throws {
        var fonts = try NativePDFFontSet.bundled()
        if italic { fonts.lightItalic = nil } else { fonts.light = nil }
        let label = "<text value=\"Label\" font-weight=\"light\" \(italic ? "font-style=\"italic\"" : "")/>"
        #expect(throws:NativePDFError.self) { try CSLRichLabelTests().render([CSLRichLabelTests().record()],style:CSLRichLabelTests().style(label),options:.init(fonts:fonts)) }
    }
    @Test func invalidWeightsAndUnsupportedMonospaceCombinationsStillFail() throws {
        #expect(throws:CSLError.self) { try CSLTests().style(#"<text value="x" font-weight="heavy"/>"#) }
        let value: [AdocInline] = [.styled([.mono([.text("code",span:nil)],span:nil)],style:.init(weight:.light),span:nil)]
        #expect(throws:NativePDFError.self) { try SemanticFlow.runs(value,style:.regular) }
    }
}
