// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL bibliography display quote scopes")
struct CSLBlockQuoteTests {
    let wrappers = CSLBlockWrapperTests()
    @Test func macroQuotesSpanBlocksAndKeepAffixesOutside() throws {
        let macros = "<macro name=\"fields\">\(wrappers.fields)</macro>"
        let result = try wrappers.entry(#"<text macro="fields" quotes="true" prefix="[" suffix=".]" font-style="italic"/>"#,extra:["publisher":.string("Press")],macros:macros)
        #expect(result.parts.map { $0.body.plainText() } == ["[“Alpha","Press.”]"])
        let html = result.parts.map { HtmlInlineRenderer().render($0.body,context:.init()) }
        #expect(html == ["[“<em>Alpha</em>","<em>Press.</em>”]"])
    }
    @Test func nestedContainersAlternateQuoteLevelsAndKeepClosingChains() throws {
        let body = #"<group quotes="true" suffix="."><group quotes="true"><text variable="title" display="block" quotes="true"/><text variable="publisher" display="block" quotes="true"/></group></group>"#
        let result = try wrappers.entry(body,extra:["publisher":.string("Press")])
        #expect(result.parts.map { $0.body.plainText() } == ["“‘“Alpha”","“Press.”’”"])
    }
    @Test func rawQuotePairsUseTheEnclosingDisplayDepth() throws {
        let body = "<group quotes=\"true\">\(wrappers.fields)</group>"
        let result = try wrappers.entry(body,extra:["title":.string("a \"study\""),"publisher":.string("Press")])
        #expect(result.parts.map { $0.body.plainText() } == ["“a ‘study’","Press”"])
    }
    @Test func marginRowsOpenAtTheLabelAndCloseAfterTheBody() throws {
        let body = #"<group quotes="true" suffix="."><text variable="abstract" display="block"/><text variable="publisher" display="left-margin"/><text variable="title" display="right-inline"/></group>"#
        let result = try wrappers.entry(body,extra:["publisher":.string("Label")])
        #expect(result.parts[0].label.plainText() == "“Label")
        #expect(result.parts[0].body.plainText() == "Alpha.”")
        #expect(!result.parts[0].fullWidth)
        let labelOnly = try wrappers.entry(body,extra:["publisher":.string("Label"),"title":.string("")])
        #expect(labelOnly.parts[0].body.plainText() == "“Label.”")
        #expect(labelOnly.parts[0].fullWidth)
    }
    @Test func quotedLabelMetadataSurvivesPromotionAndLayoutPunctuation() throws {
        let body = #"<text variable="abstract" display="block"/><text variable="publisher" display="left-margin" quotes="true"/><text variable="title" display="right-inline"/>"#
        let style = try wrappers.blocks.style(body,layout:#"strip-periods="true" suffix=".""#)
        let result = try wrappers.helper.format([wrappers.record(["title":.string("..."),"publisher":.string("Label")])],style:style).bibliography[0]
        #expect(result.parts[0].body.plainText() == "“Label”")
        #expect(result.parts[0].fullWidth)
        let promoted = try wrappers.helper.format([wrappers.record(["title":.string(""),"publisher":.string("Label")])],style:wrappers.blocks.style(body,layout:#"suffix=".""#)).bibliography[0]
        #expect(promoted.parts[0].body.plainText() == "“Label.”")
    }
    @Test func layoutQuotesEncloseAffixesAndRestoreDepthForLaterEntries() throws {
        let style = try wrappers.blocks.style(wrappers.fields,layout:#"quotes="true" prefix="[" suffix=".]" font-style="italic""#)
        let result = try wrappers.helper.format([wrappers.helper.item("a",title:"Alpha",extra:["publisher":.string("Press")]),wrappers.helper.item("b",title:"Beta",extra:["publisher":.string("House")])],style:style)
        #expect(result.bibliography.map { $0.parts.map { $0.body.plainText() } } == [["“[Alpha","Press.]”"],["“[Beta","House.]”"]])
        #expect(result.citations[0].plainText() == "AlphaBeta")
        #expect(HtmlInlineRenderer().render(result.bibliography[0].parts[0].body,context:.init()) == "“<em>[Alpha</em>")
    }
    @Test func suppressedAndUnselectedContainersDoNotLeaveQuotes() throws {
        let body = #"<choose quotes="true"><if variable="abstract"><group quotes="true"><text variable="abstract" display="block"/></group></if></choose><group quotes="true"><text value="DESCRIPTIVE" display="block"/><text variable="publisher" display="block"/></group><text variable="title" display="block" quotes="true"/>"#
        #expect(try wrappers.entry(body).parts.map { $0.body.plainText() } == ["“Alpha”"])
        let disabled = "<group quotes=\"false\">\(wrappers.fields)</group>"
        #expect(try wrappers.entry(disabled).body.plainText() == "Alpha")
    }
    @Test func punctuationUsesLocaleQuoteTermsAndOutsidePolicy() throws {
        let locale = #"<locale><style-options punctuation-in-quote="false"/><terms><term name="open-quote">«</term><term name="close-quote">»</term><term name="open-inner-quote">‹</term><term name="close-inner-quote">›</term></terms></locale>"#
        let body = "<group quotes=\"true\" suffix=\".\">\(wrappers.fields)</group>"
        let result = try wrappers.entry(body,extra:["publisher":.string("Press")],macros:locale)
        #expect(result.parts.map { $0.body.plainText() } == ["«Alpha","Press»."])
    }
    @Test func quotesAndWordCasePreserveProtectedTextAndGeometry() throws {
        let body = #"<group quotes="true" text-case="title" strip-periods="true"><text variable="publisher" display="left-margin"/><text variable="title" display="right-inline"/><text variable="abstract" display="block"/></group>"#
        let result = try wrappers.entry(body,extra:["publisher":.string("the"),"title":.string("study of <span class='nocase'>i.Pad</span>"),"abstract":.string("and")])
        #expect(result.parts[0].label.plainText() == "“The")
        #expect(result.parts[0].body.plainText() == "Study of iPad")
        #expect(result.parts[1].body.plainText() == "And”")
    }
    @Test func deepQuoteMacrosStayBoundedWithoutRecursiveRendering() throws {
        var macros = "<macro name=\"m0\">\(wrappers.fields)</macro>"
        for n in 1...31 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\" quotes=\"true\"/></macro>" }
        let result = try wrappers.entry(#"<text macro="m31" quotes="true"/>"#,extra:["publisher":.string("Press")],macros:macros)
        #expect(result.parts[0].body.plainText().filter { "“‘".contains($0) }.count == 32)
        #expect(result.parts[1].body.plainText().filter { "”’".contains($0) }.count == 32)
    }
    @Test func quotedPartsReachEveryBackendAndLeaveSourceUntouched() throws {
        let source = try wrappers.record(["publisher":.string("Press")]), original = source.fields
        let body = "<group quotes=\"true\">\(wrappers.fields)</group>"
        let document = try wrappers.blocks.document([source],style:wrappers.blocks.style(body))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("“Alpha"))
            #expect(output.contains("Press”"))
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        #expect(layout.bibliographyEntries[0].paragraphs.count == 2)
        #expect(source.fields == original)
    }
}
