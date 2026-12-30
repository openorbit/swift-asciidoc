// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL bibliography shared word-case scopes")
struct CSLBlockWordCaseTests {
    let wrappers = CSLBlockWrapperTests()
    @Test func titleCaseUsesFirstAndLastWordsAcrossBlockBoundaries() throws {
        let body = #"<group text-case="title"><text variable="title" display="block"/><text variable="publisher" display="block"/><text variable="abstract" display="block"/></group>"#
        let result = try wrappers.entry(body,extra:["title":.string("the study of"),"publisher":.string("the art"),"abstract":.string("and")])
        #expect(result.parts.map { $0.body.plainText() } == ["The Study of","the Art","And"])
        #expect(result.body.plainText() == "The Study of\nthe Art\nAnd")
    }
    @Test func sentenceCaseUsesTheWholeScopeToDetectUppercaseInput() throws {
        let body = "<group text-case=\"sentence\">\(wrappers.fields)</group>"
        #expect(try wrappers.entry(body,extra:["title":.string("ALPHA"),"publisher":.string("PRESS")]).parts.map { $0.body.plainText() } == ["Alpha","press"])
        #expect(try wrappers.entry(body,extra:["title":.string("ALPHA"),"publisher":.string("mixed Press")]).parts.map { $0.body.plainText() } == ["ALPHA","mixed Press"])
    }
    @Test func marginLabelsShareTheFirstWordScopeWithBodyFields() throws {
        let body = #"<group text-case="capitalize-first"><text variable="abstract" display="block"/><text variable="publisher" display="left-margin"/><text variable="title" display="right-inline"/></group>"#
        let result = try wrappers.entry(body,extra:["title":.string("study"),"publisher":.string("label")])
        #expect(result.parts.count == 1)
        #expect(result.parts[0].label.plainText() == "Label")
        #expect(result.parts[0].body.plainText() == "study")
        let protected = try wrappers.entry(body,extra:["title":.string("study"),"publisher":.string("<span class='nocase'>iPad</span>")])
        #expect(protected.parts[0].label.plainText() == "iPad")
        #expect(protected.parts[0].body.plainText() == "study")
    }
    @Test func layoutAffixesParticipateInWordDecisionsButWrapperAffixesDoNot() throws {
        let source = try wrappers.record(["title":.string("the study"),"publisher":.string("of art")])
        let body = "<group text-case=\"title\" prefix=\"pre \" suffix=\" post\">\(wrappers.fields)</group>"
        let wrapper = try wrappers.helper.format([source],style:wrappers.blocks.style(body)).bibliography[0]
        #expect(wrapper.parts.map { $0.body.plainText() } == ["pre The Study","of Art post"])
        let layout = try wrappers.helper.format([source],style:wrappers.blocks.style(wrappers.fields,layout:#"text-case="title" prefix="pre " suffix=" post" font-style="italic""#)).bibliography[0]
        #expect(layout.parts.map { $0.body.plainText() } == ["Pre the Study","of Art Post"])
        #expect(HtmlInlineRenderer().render(layout.parts[0].body,context:.init()).contains("<em>Pre the Study</em>"))
    }
    @Test func strippingAndExpansionKeepProtectionThroughOuterCaseScopes() throws {
        let body = #"<group text-case="uppercase"><group text-case="capitalize-first" strip-periods="true"><text variable="publisher" display="left-margin"/><text variable="title" display="right-inline"/></group><text variable="abstract" display="block"/></group>"#
        let result = try wrappers.entry(body,extra:["publisher":.string("ß. <span class='nocase'>i.Pad</span>"),"title":.string("a <span class='nocase'>eBay</span> study"),"abstract":.string("summary")])
        #expect(result.parts[0].label.plainText() == "SS iPad")
        #expect(result.parts[0].body.plainText() == "A eBay STUDY")
        #expect(result.parts[1].body.plainText() == "SUMMARY")
    }
    @Test func adjacentInlineRegionsFormOneWordWithoutLeakingTemporaryWrappers() throws {
        let regions: [CSLCaseRegion] = [.init(nodes:[.text("re",span:nil)]),.init(nodes:[.emphasis([.text("\u{301}sumé",span:nil)],span:nil)])]
        let output = CSLDisplayCase.apply(regions,form:.capitalizeAll,stripPeriods:false,locale:Locale(identifier:"en"))
        #expect(output.map { $0.nodes.plainText() }.joined() == "Re\u{301}sumé")
        #expect(HtmlInlineRenderer().render(output.flatMap(\.nodes),context:.init()) == "Re<em>\u{301}sumé</em>")
        let body = #"<group text-case="capitalize-all"><text value="Heading" display="block"/><text value="re"/><text variable="title" display="right-inline"/></group>"#
        #expect(try wrappers.entry(body,extra:["title":.string("search")]).parts.map { $0.body.plainText() } == ["Heading","Research"])
    }
    @Test func itemLanguageAndEmptyConditionalBranchesUseExistingRules() throws {
        let body = #"<choose><if variable="publisher" text-case="title"><text variable="title" display="block"/><text variable="publisher" display="block"/></if><else><text variable="abstract" display="block"/></else></choose>"#
        let result = try wrappers.entry(body,extra:["title":.string("étude de"),"publisher":.string("la science"),"language":.string("fr")])
        #expect(result.parts.map { $0.body.plainText() } == ["étude de","la science"])
        #expect(try wrappers.entry(body).parts.isEmpty)
    }
    @Test func deepWordCaseMacrosRetainTheSharedScope() throws {
        var macros = "<macro name=\"m0\">\(wrappers.fields)</macro>"
        for n in 1...31 { macros += "<macro name=\"m\(n)\"><text macro=\"m\(n-1)\"/></macro>" }
        let result = try wrappers.entry(#"<text macro="m31" text-case="capitalize-first"/>"#,extra:["title":.string("alpha"),"publisher":.string("press")],macros:macros)
        #expect(result.parts.map { $0.body.plainText() } == ["Alpha","press"])
    }
    @Test func wordCasedPartsReachEveryBackendAndLeaveSourceUntouched() throws {
        let source = try wrappers.record(["title":.string("the study of"),"publisher":.string("the art")]), original = source.fields
        let body = "<group text-case=\"title\">\(wrappers.fields)</group>"
        let document = try wrappers.blocks.document([source],style:wrappers.blocks.style(body))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("The Study of"))
            #expect(output.contains("the Art"))
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        #expect(layout.bibliographyEntries[0].paragraphs.count == 2)
        #expect(source.fields == original)
    }
}
