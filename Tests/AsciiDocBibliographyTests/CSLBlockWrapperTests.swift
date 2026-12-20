// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL bibliography wrapper scopes")
struct CSLBlockWrapperTests {
    let helper = CSLYearSuffixTests()
    let blocks = CSLBlockLayoutTests()
    let fields = #"<text variable="title" display="block"/><text variable="publisher" display="block"/>"#
    func record(_ extra: [String:CSLValue] = [:]) throws -> CSLItem { try helper.item("a",title:"Alpha",extra:extra) }
    func entry(_ body: String, extra: [String:CSLValue] = [:], macros: String = "") throws -> CSLFormattedEntry {
        try helper.format([record(extra)],style:blocks.style(body,macros:macros)).bibliography[0]
    }
    @Test func transparentAndStyledGroupsPreserveDistinctFieldsAndAffixScope() throws {
        let plain = try entry("<group>\(fields)</group>",extra:["publisher":.string("Press")])
        #expect(plain.parts.map { $0.body.plainText() } == ["Alpha","Press"])
        let nested = "<group prefix=\"[\" suffix=\"]\" font-style=\"italic\"><group prefix=\"{\" suffix=\"}\" font-weight=\"bold\">\(fields)</group></group>"
        let value = try entry(nested,extra:["publisher":.string("Press")])
        #expect(value.parts.map { $0.body.plainText() } == ["[{Alpha","Press}]"])
        let html = value.parts.map { HtmlInlineRenderer().render($0.body,context:.init()) }.joined()
        #expect(html.contains("<em>"))
        #expect(html.contains("<strong>Alpha</strong>"))
        #expect(!html.hasPrefix("<em>"))
    }
    @Test func emptyVariableGroupsSuppressLiteralBlocksAndTheirAffixes() throws {
        let body = #"<group prefix="[" suffix="]"><text value="DESCRIPTIVE" display="block"/><text variable="abstract" display="block"/></group><text variable="title" display="block"/>"#
        #expect(try entry(body).parts.map { $0.body.plainText() } == ["Alpha"])
        #expect(try entry(body,extra:["abstract":.string("Summary")]).parts.map { $0.body.plainText() } == ["[DESCRIPTIVE","Summary]","Alpha"])
    }
    @Test func populatedLiteralChildGroupsActivateTheirParent() throws {
        let body = #"<group prefix="[" suffix="]"><group><text value="Literal" display="block"/></group><text variable="abstract" display="block"/></group>"#
        #expect(try entry(body).parts.map { $0.body.plainText() } == ["[Literal]"])
    }
    @Test func parentDelimitersSeparateChildContainersOnlyOnce() throws {
        let body = #"<group delimiter="; "><group delimiter=", "><text variable="title" display="block"/><text variable="publisher" display="block"/></group><text variable="abstract" display="block"/></group>"#
        let result = try entry(body,extra:["publisher":.string("Press"),"abstract":.string("Summary")])
        #expect(result.parts.map { $0.body.plainText() } == ["Alpha, ","Press; ","Summary"])
    }
    @Test func macroFormattingAndDeepGroupsKeepTheirOwnScopes() throws {
        var macros = "<macro name=\"m0\">\(fields)</macro>"
        for n in 1...31 { macros += "<macro name=\"m\(n)\"><group><text macro=\"m\(n-1)\"/></group></macro>" }
        let body = #"<text macro="m31" font-style="italic" prefix="(" suffix=")"/>"#
        let value = try entry(body,extra:["publisher":.string("Press")],macros:macros)
        #expect(value.parts.map { $0.body.plainText() } == ["(Alpha","Press)"])
        #expect(HtmlInlineRenderer().render(value.parts[0].body,context:.init()).contains("<em>Alpha</em>"))
    }
    @Test func wrapperAffixesIncludeMarginLabelsAndPreserveRows() throws {
        let body = "<group prefix=\"[\" suffix=\"]\">\(blocks.heading)\(blocks.row)</group>"
        let result = try helper.format(blocks.records(),style:blocks.style(body))
        #expect(result.bibliography[0].parts.map { $0.body.plainText() } == ["[Gray","Alpha]"])
        #expect(result.bibliography[1].parts[0].label.plainText() == "[2001")
        #expect(result.bibliography[1].parts[0].body.plainText() == "Beta]")
    }
    @Test func wrapperFontsReachMarginLabelsWithoutAddingEmptyBodySpans() throws {
        let body = "<group font-style=\"italic\">\(blocks.heading)\(blocks.row)</group>"
        let value = try entry(body)
        #expect(value.parts.count == 2)
        #expect(HtmlInlineRenderer().render(value.parts[1].label,context:.init()).contains("<em>2000</em>"))
        #expect(value.parts[1].body.plainText() == "Alpha")
    }
    @Test func wrappersReachEveryBackendAndKeepSourceValues() throws {
        let source = try record(["publisher":.string("Press")]), original = source.fields
        let body = "<group prefix=\"[\" suffix=\"]\" font-style=\"italic\">\(fields)</group>"
        let style = try blocks.style(body)
        let document = try blocks.document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Alpha"))
            #expect(output.contains("Press"))
            #expect(output.contains("csl--61"))
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        #expect(layout.bibliographyEntries[0].paragraphs.count == 2)
        #expect(source.fields == original)
    }
    @Test func suffixesFollowTheLastVisibleFieldAndItsQuoteMetadata() throws {
        let body = #"<group prefix="[" suffix=".]"><text variable="title" display="block" quotes="true"/><text variable="abstract" display="block"/></group>"#
        #expect(try entry(body).parts.map { $0.body.plainText() } == ["[“Alpha.”]"])
    }

    @Test func rowOnlyWrappersPreserveLabelAffixesAndFormatting() throws {
        let body = blocks.heading + "<group prefix=\"[\" suffix=\"]\" font-style=\"italic\">\(blocks.row)</group>"
        let value = try entry(body)
        #expect(value.parts.count == 2)
        #expect(value.parts[1].label.plainText() == "[2000")
        #expect(value.parts[1].body.plainText() == "Alpha]")
        #expect(HtmlInlineRenderer().render(value.parts[1].label,context:.init()).contains("<em>2000</em>"))
    }

}
