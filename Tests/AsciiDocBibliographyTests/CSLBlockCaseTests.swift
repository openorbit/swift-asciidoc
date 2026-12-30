// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL bibliography display case scopes")
struct CSLBlockCaseTests {
    let wrappers = CSLBlockWrapperTests()
    @Test(arguments:[("uppercase",["pre.ALPHA","PRESS.post"]),("lowercase",["pre.alpha","press.post"])])
    func macroCasingKeepsOwnAffixesOutsideItsScope(_ example: (String,[String])) throws {
        let macros = "<macro name=\"fields\">\(wrappers.fields)</macro>"
        let body = "<text macro=\"fields\" text-case=\"\(example.0)\" font-style=\"italic\" prefix=\"pre.\" suffix=\".post\"/>"
        let result = try wrappers.entry(body,extra:["publisher":.string("Press")],macros:macros)
        #expect(result.parts.map { $0.body.plainText() } == example.1)
        #expect(HtmlInlineRenderer().render(result.parts[0].body,context:.init()).contains("<em>"))
    }
    @Test func outerScopesTransformChildAffixesAndKeepProtectedBodyText() throws {
        let body = #"<group text-case="lowercase"><group text-case="uppercase" strip-periods="true" prefix="PRE. "><text variable="title" display="block"/><text variable="publisher" display="block"/></group></group>"#
        let result = try wrappers.entry(body,extra:["title":.string("ßeta <span class='nocase'>i.Pad</span> <b>RÉSUMÉ</b>"),"publisher":.string("Press")])
        #expect(result.parts.map { $0.body.plainText() } == ["pre. sseta iPad résumé","press"])
        #expect(HtmlInlineRenderer().render(result.parts[0].body,context:.init()).contains("<strong>résumé</strong>"))
    }
    @Test func marginProtectionSurvivesStrippingExpansionAndNestedAffixes() throws {
        let body = #"<group text-case="lowercase"><group text-case="uppercase" strip-periods="true" prefix="[" suffix="]"><text variable="abstract" display="block"/><text variable="publisher" display="left-margin"/><text variable="title" display="right-inline"/></group></group>"#
        let style = try wrappers.blocks.style(body,layout:#"text-case="uppercase""#)
        let source = try wrappers.record(["publisher":.string("ß. <span class='nocase'>i.Pad</span>"),"title":.string("a <span class='nocase'>eBay</span> study")])
        let result = try wrappers.helper.format([source],style:style).bibliography[0]
        #expect(result.parts[0].label.plainText() == "[SS iPad")
        #expect(result.parts[0].body.plainText() == "A eBay STUDY]")
        #expect(!result.parts[0].fullWidth)
    }
    @Test func joinedMarginLabelsRetainTheirOwnProtectionOffsets() throws {
        let body = #"<text variable="title" display="block"/><text variable="publisher" display="left-margin"/><text variable="abstract" display="left-margin"/><text value="Body" display="right-inline"/>"#
        let style = try wrappers.blocks.style(body,layout:#"text-case="uppercase""#)
        let result = try wrappers.helper.format([wrappers.record(["publisher":.string("<span class='nocase'>iPad</span>"),"abstract":.string("ß <span class='nocase'>eBay</span>")])],style:style).bibliography[0]
        #expect(result.parts[1].label.plainText() == "iPadSS eBay")
        #expect(result.parts[1].body.plainText() == "BODY")
    }
    @Test func layoutAffixesAreCasedBeforeAMissingHeadingAndStandaloneLabel() throws {
        let body = #"<text variable="abstract" display="block"/><text variable="publisher" display="left-margin" prefix=" "/><text variable="title" display="right-inline"/>"#
        let style = try wrappers.blocks.style(body,layout:#"text-case="uppercase" prefix="pre " suffix=" post" font-style="italic""#)
        let result = try wrappers.helper.format([wrappers.record(["publisher":.string("<span class='nocase'>iPad</span>"),"title":.string("study")])],style:style).bibliography[0]
        #expect(result.parts[0].label.plainText() == "PRE iPad")
        #expect(result.parts[0].body.plainText() == "STUDY POST")
        let labelOnly = try wrappers.helper.format([wrappers.record(["publisher":.string("<span class='nocase'>iPad</span>"),"title":.string("")])],style:style).bibliography[0]
        #expect(labelOnly.parts[0].fullWidth)
        #expect(labelOnly.parts[0].body.plainText() == "PRE iPad POST")
    }
    @Test(arguments:[("uppercase","istanbul ızmir","İSTANBUL IZMİR"),("lowercase","İSTANBUL IZMİR","istanbul ızmir")])
    func itemLanguageControlsCaseConversion(_ example: (String,String,String)) throws {
        let body = "<group text-case=\"\(example.0)\"><text variable=\"title\" display=\"block\"/></group>"
        #expect(try wrappers.entry(body,extra:["language":.string("tr"),"title":.string(example.1)]).body.plainText() == example.2)
    }
    @Test func conditionalCasingDoesNotAffectOtherBranchesOrCitations() throws {
        let body = #"<choose><if variable="publisher" text-case="uppercase"><text variable="title" display="block"/></if><else><text variable="title" display="block"/></else></choose>"#
        let source = try wrappers.record(["publisher":.string("Press")])
        let result = try wrappers.helper.format([source],style:wrappers.blocks.style(body))
        #expect(result.bibliography[0].body.plainText() == "ALPHA")
        #expect(result.citations[0].plainText() == "Alpha")
        #expect(try wrappers.entry(body).body.plainText() == "Alpha")
    }
    @Test(arguments:[("title",["Alpha","The"]),("sentence",["Alpha","the"]),("capitalize-first",["Alpha","the"]),("capitalize-all",["Alpha","The"])])
    func wordBasedWrapperAndLayoutCasingShareTheirWordScope(_ example: (String,[String])) throws {
        let body = "<text macro=\"fields\" text-case=\"\(example.0)\"/>"
        let macros = "<macro name=\"fields\">\(wrappers.fields)</macro>"
        let source = try wrappers.record(["title":.string("alpha"),"publisher":.string("the")])
        let macroStyle = try wrappers.blocks.style(body,macros:macros)
        let layoutStyle = try wrappers.blocks.style(wrappers.fields,layout:"text-case=\"\(example.0)\"")
        for style in [macroStyle,layoutStyle] {
            #expect(try wrappers.helper.format([source],style:style).bibliography[0].parts.map { $0.body.plainText() } == example.1)
        }
    }
    @Test func caseConvertedPartsReachEveryBackendAndLeaveSourceUntouched() throws {
        let source = try wrappers.record(["title":.string("a <span class='nocase'>iPad</span> study"),"publisher":.string("Press")]), original = source.fields
        let body = "<group text-case=\"uppercase\">\(wrappers.fields)</group>"
        let document = try wrappers.blocks.document([source],style:wrappers.blocks.style(body))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("A iPad STUDY"))
            #expect(output.contains("PRESS"))
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        #expect(layout.bibliographyEntries[0].paragraphs.count == 2)
        #expect(source.fields == original)
    }
}
