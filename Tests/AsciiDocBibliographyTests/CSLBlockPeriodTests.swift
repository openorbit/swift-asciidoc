// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL bibliography display period scopes")
struct CSLBlockPeriodTests {
    let wrappers = CSLBlockWrapperTests()
    @Test func macroStrippingPreservesOwnAffixesAndChildMarkup() throws {
        let macros = "<macro name=\"fields\">\(wrappers.fields)</macro>"
        let body = #"<text macro="fields" strip-periods="true" font-style="italic" prefix="pre." suffix=".post"/>"#
        let result = try wrappers.entry(body,extra:["title":.string("A.B."),"publisher":.string("Co. Ltd.")],macros:macros)
        #expect(result.parts.map { $0.body.plainText() } == ["pre.AB","Co Ltd.post"])
        let html = result.parts.map { HtmlInlineRenderer().render($0.body,context:.init()) }
        #expect(html[0] == "pre.<em>AB</em>")
        #expect(html[1] == "<em>Co Ltd</em>.post")
    }
    @Test func ancestorStrippingIncludesChildAffixesAndDelimiters() throws {
        let body = #"<group strip-periods="true" prefix="outer." suffix=".end" delimiter=". "><group prefix="inner." suffix=".end"><text variable="title" display="block"/><text variable="publisher" display="block"/></group><text variable="abstract" display="block"/></group>"#
        let result = try wrappers.entry(body,extra:["title":.string("A.B."),"publisher":.string("Co."),"abstract":.string("Summary.")])
        #expect(result.parts.map { $0.body.plainText() } == ["outer.innerAB","Coend ","Summary.end"])
    }
    @Test func rowLabelsAndBodiesKeepTheirGeometry() throws {
        let body = #"<group strip-periods="true"><text value="Heading." display="block"/><text variable="publisher" display="left-margin"/><text variable="title" display="right-inline"/></group>"#
        let result = try wrappers.entry(body,extra:["title":.string("A.B."),"publisher":.string("P.")])
        #expect(result.parts.count == 2)
        #expect(result.parts[0].body.plainText() == "Heading")
        #expect(result.parts[1].label.plainText() == "P")
        #expect(result.parts[1].body.plainText() == "AB")
        #expect(!result.parts[1].fullWidth)
        let noLabel = try wrappers.entry(body,extra:["publisher":.string("...")])
        #expect(noLabel.parts[1].label.isEmpty)
        #expect(noLabel.parts[1].fullWidth)
    }
    @Test func selectedConditionalScopesStripOnlyTheirOwnOutput() throws {
        let body = #"<choose><if variable="publisher" strip-periods="true" prefix="pre."><text variable="title" display="block"/><text variable="publisher" display="block"/></if><else><text variable="title" display="block"/></else></choose>"#
        #expect(try wrappers.entry(body,extra:["title":.string("A.B."),"publisher":.string("Co.")]).parts.map { $0.body.plainText() } == ["pre.AB","Co"])
        #expect(try wrappers.entry(body,extra:["title":.string("A.B.")]).body.plainText() == "A.B.")
        let unchanged = #"<group strip-periods="false"><text variable="title" display="block"/></group>"#
        #expect(try wrappers.entry(unchanged,extra:["title":.string("A.B.")]).body.plainText() == "A.B.")
    }
    @Test func strippedFieldsDoNotLeaveEmptyBlocksOrOrphanAffixes() throws {
        let body = #"<group strip-periods="true" prefix="[" suffix="]"><text variable="publisher" display="block"/><text variable="title" display="block"/><text variable="abstract" display="block"/></group>"#
        let result = try wrappers.entry(body,extra:["publisher":.string("..."),"abstract":.string("...")])
        #expect(result.parts.map { $0.body.plainText() } == ["[Alpha]"])
        let empty = #"<group strip-periods="true" prefix="[" suffix="]"><text variable="publisher" display="block"/></group><text variable="title" display="block"/>"#
        #expect(try wrappers.entry(empty,extra:["publisher":.string("...")]).body.plainText() == "Alpha")
    }
    @Test func layoutAffixesAreInsideThePeriodScopeAndLabelsAreIncluded() throws {
        let body = #"<text value="Heading." display="block"/><text variable="publisher" display="left-margin"/><text variable="title" display="right-inline"/>"#
        let style = try wrappers.blocks.style(body,layout:#"strip-periods="true" prefix="pre." suffix=".post""#)
        let result = try wrappers.helper.format([wrappers.record(["title":.string("A.B."),"publisher":.string("P.")])],style:style).bibliography[0]
        #expect(result.parts.map { $0.body.plainText() } == ["preHeading","ABpost"])
        #expect(result.parts[1].label.plainText() == "P")
        let noLabel = try wrappers.helper.format([wrappers.record(["publisher":.string("...")])],style:style).bibliography[0]
        #expect(noLabel.parts[1].fullWidth)
        #expect(noLabel.parts[1].label.isEmpty)
        let bare = try wrappers.blocks.style(body,layout:#"strip-periods="true""#)
        let labelOnly = try wrappers.helper.format([wrappers.record(["title":.string("..."),"publisher":.string("P.")])],style:bare).bibliography[0]
        #expect(labelOnly.parts.map { $0.body.plainText() } == ["Heading","P"])
        #expect(labelOnly.parts.map(\.fullWidth) == [true,true])
        let empty = try wrappers.blocks.style(#"<text variable="publisher" display="block"/>"#,layout:#"strip-periods="true""#)
        #expect(try wrappers.helper.format([wrappers.record(["publisher":.string("...")])],style:empty).bibliography[0].parts.isEmpty)
    }
    @Test func layoutPrefixPrecedesTheLabelWhenAHeadingIsMissing() throws {
        let body = #"<text variable="abstract" display="block"/><text variable="publisher" display="left-margin"/><text variable="title" display="right-inline"/>"#
        let style = try wrappers.blocks.style(body,layout:#"strip-periods="true" prefix="pre." suffix=".post" font-style="italic""#)
        let result = try wrappers.helper.format([wrappers.record(["title":.string("A.B."),"publisher":.string("P.")])],style:style).bibliography[0]
        #expect(result.parts[0].label.plainText() == "preP")
        #expect(result.parts[0].body.plainText() == "ABpost")
        #expect(HtmlInlineRenderer().render(result.parts[0].label,context:.init()) == "<em>preP</em>")
    }
    @Test func richInputAndIdentifierTextUseTheExistingDecorationRules() throws {
        let body = #"<text macro="fields" strip-periods="true"/>"#
        let macros = #"<macro name="fields"><text variable="title" display="block"/><text variable="URL" display="block"/></macro>"#
        let url = "https://example.org/a.b"
        let source = try wrappers.record(["title":.string("<i>A.B.</i> <span class=\"nocase\">I.B.M.</span>"),"URL":.string(url)])
        let result = try wrappers.helper.format([source],style:wrappers.blocks.style(body,macros:macros)).bibliography[0]
        #expect(result.parts[0].body.plainText() == "AB IBM")
        #expect(HtmlInlineRenderer().render(result.parts[0].body,context:.init()).contains("<em>AB</em>"))
        #expect(result.parts[1].body.plainText() == "https://exampleorg/ab")
        #expect(source["URL"] == .string(url))
    }
    @Test func strippedPartsReachEveryBackendWithoutChangingSourceFields() throws {
        let source = try wrappers.record(["title":.string("A.B."),"publisher":.string("Co. Ltd.")]), original = source.fields
        let body = "<group strip-periods=\"true\">\(wrappers.fields)</group>"
        let document = try wrappers.blocks.document([source],style:wrappers.blocks.style(body))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("AB"))
            #expect(output.contains("Co Ltd"))
            #expect(!output.contains("Co. Ltd."))
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        #expect(layout.bibliographyEntries[0].paragraphs.count == 2)
        #expect(source.fields == original)
    }
}
