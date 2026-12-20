// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL implicit bibliography flow")
struct CSLBlockFlowTests {
    let wrappers = CSLBlockWrapperTests()
    let annotation = #"<text variable="abstract" display="indent"/>"#
    @Test func implicitGroupsRemainFlowBeforeAnAnnotation() throws {
        let body = #"<group delimiter=", "><text variable="title"/><text variable="publisher"/></group>"# + annotation
        let result = try wrappers.entry(body,extra:["publisher":.string("Press"),"abstract":.string("Summary")])
        #expect(result.parts.map(\.display) == [.flow,.indent])
        #expect(result.parts.map { $0.body.plainText() } == ["Alpha, Press","Summary"])
        #expect(result.parts[0].fullWidth)
        #expect(!result.parts[0].indented)
    }
    @Test func explicitAndImplicitRegionsKeepTheirKindsAndOrder() throws {
        let body = #"<text value="Before"/><text variable="title" display="block"/>"# + annotation + #"<text value="After"/>"#
        let result = try wrappers.entry(body,extra:["abstract":.string("Summary")])
        #expect(result.parts.map(\.display) == [.flow,.block,.indent,.flow])
        #expect(result.body.plainText() == "Before\nAlpha\nSummary\nAfter")
    }
    @Test func missingExplicitFieldsDoNotReclassifyVisibleFlow() throws {
        let body = #"<text variable="title"/><text variable="publisher" display="right-inline"/>"# + annotation
        let result = try wrappers.entry(body,extra:["abstract":.string("Summary")])
        #expect(result.parts.map(\.display) == [.flow,.indent])
        let labeled = #"<text variable="publisher" display="left-margin"/><text variable="title" display="right-inline"/>"# + annotation
        #expect(try wrappers.entry(labeled,extra:["publisher":.string("Label"),"abstract":.string("Summary")]).parts.map(\.display) == [.row,.indent])
    }
    @Test func conditionalMacrosRetainTheSelectedDisplayProvenance() throws {
        let macros = #"<macro name="title"><choose><if variable="publisher"><text variable="title" display="block"/></if><else><text variable="title"/></else></choose></macro>"#
        let body = #"<text macro="title"/>"# + annotation
        #expect(try wrappers.entry(body,extra:["abstract":.string("Summary")],macros:macros).parts.map(\.display) == [.flow,.indent])
        #expect(try wrappers.entry(body,extra:["publisher":.string("Press"),"abstract":.string("Summary")],macros:macros).parts.map(\.display) == [.block,.indent])
    }
    @Test func quoteAndWordCaseScopesPreserveFlowProvenance() throws {
        let body = #"<group quotes="true" text-case="title"><text variable="title"/>"# + annotation + "</group>"
        let result = try wrappers.entry(body,extra:["title":.string("the study of"),"abstract":.string("the art")])
        #expect(result.parts.map(\.display) == [.flow,.indent])
        #expect(result.parts.map { $0.body.plainText() } == ["“The Study of","the Art”"])
    }
    @Test func publicationBackendsKeepFlowTextAnchorsAndGeometry() throws {
        let body = #"<text variable="title"/>"# + annotation
        let source = try wrappers.record(["abstract":.string("Summary")]), original = source.fields
        let document = try wrappers.blocks.document([source],style:wrappers.blocks.style(body))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Alpha"))
            #expect(output.contains("Summary"))
            #expect(output.contains("csl--61"))
            if backend == .html5 {
                #expect(output.contains("class=\"csl-entry-body\""))
                #expect(!output.contains("class=\"csl-block\""))
                #expect(output.contains("class=\"csl-indent\""))
            } else if backend == .docbook5 {
                #expect(!output.contains("role=\"csl-block\""))
                #expect(output.contains("role=\"csl-indent\""))
            }
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        let flow = try #require(layout.lines.first { $0.logicalText == "Alpha" })
        let indented = try #require(layout.lines.first { $0.logicalText == "Summary" })
        #expect(abs(indented.x-flow.x-2 * NativePDFStyle()[.bibliography as NativePDFTextRole].size) < 0.01)
        #expect(source.fields == original)
    }
    @Test func legacyGeometryAccessorsRemainCompatibleWithDisplayKinds() {
        let text: [AdocInline] = [.text("Text",span:nil)]
        #expect(AdocBibliographyPart(body:text).display == .row)
        #expect(AdocBibliographyPart(body:text,fullWidth:true).display == .block)
        #expect(AdocBibliographyPart(body:text,indented:true).display == .indent)
        var flow = AdocBibliographyPart(body:text,display:.flow)
        #expect(flow.fullWidth)
        flow.fullWidth = true
        #expect(flow.display == .flow)
        flow.indented = true
        #expect(flow.display == .indent)
        flow.indented = false
        #expect(flow.display == .block)
        flow.fullWidth = false
        #expect(flow.display == .row)
    }
}
