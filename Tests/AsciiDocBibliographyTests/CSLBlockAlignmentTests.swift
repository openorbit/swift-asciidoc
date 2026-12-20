// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL aligned bibliography display rows")
struct CSLBlockAlignmentTests {
    let wrappers = CSLBlockWrapperTests()
    let number = #"<text variable="citation-number"/>"#
    let title = #"<text variable="title" display="block"/>"#
    let annotation = #"<text variable="abstract" display="indent"/>"#
    func style(_ body: String, extra: String = "", layout: String = "", macros: String = "") throws -> CSLStyle {
        try wrappers.blocks.style(body,options:"second-field-align=\"flush\" \(extra)",layout:layout,macros:macros)
    }
    @Test func firstInlineFieldAlignsTheDisplayedBodyBeforeAnnotations() throws {
        let source = try wrappers.record(["abstract":.string("Summary")])
        let result = try wrappers.helper.format([source],style:style(number+title+annotation)).bibliography[0]
        #expect(result.parts.map(\.display) == [.row,.indent])
        #expect(result.parts[0].label.plainText() == "1")
        #expect(result.parts.map { $0.body.plainText() } == ["Alpha","Summary"])
    }
    @Test func flowBodiesAlignWithoutIndentingLaterIndependentBlocks() throws {
        let body = number + #"<text variable="title"/><text variable="publisher" display="block"/>"# + annotation
        let result = try wrappers.helper.format([wrappers.record(["publisher":.string("Heading"),"abstract":.string("Summary")])],style:style(body)).bibliography[0]
        #expect(result.parts.map(\.display) == [.row,.block,.indent])
        #expect(result.parts[0].label.plainText() == "1")
        #expect(result.parts.map { $0.body.plainText() } == ["Alpha","Heading","Summary"])
    }
    @Test func missingLabelsKeepTheirBodyInTheSharedRowGutter() throws {
        let body = #"<text variable="publisher"/>"# + title + annotation
        let records = try [wrappers.helper.item("a",title:"Alpha",extra:["publisher":.string("Long label")]),wrappers.helper.item("b",title:"Beta")]
        let result = try wrappers.helper.format(records,style:style(body))
        #expect(result.bibliography.map { $0.parts[0].display } == [.row,.row])
        #expect(result.bibliography[1].parts[0].label.isEmpty)
        let output = try NativePDFRenderer().render(wrappers.blocks.document(records,style:style(body)))
        let layout = try JSONDecoder().decode(PageLayout.self,from:output.layoutJSON)
        let a = try #require(layout.lines.first { $0.logicalText == "Alpha" })
        let b = try #require(layout.lines.first { $0.logicalText == "Beta" })
        #expect(abs(a.x-b.x) < 0.01)
        // If every first field is absent, HTML must not reserve an empty gap.
        let emptyDocument = try wrappers.blocks.document([records[1]],style:style(body))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let html = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:.html5)).render(document:emptyDocument)
        #expect(html.contains("column-gap:0"))
    }
    @Test func repeatedAuthorLabelsAreEvaluatedOnceAndMayDisappear() throws {
        let body = #"<names variable="author"><name form="short"/></names>"# + title + annotation
        let result = try wrappers.helper.format(wrappers.blocks.records(),style:style(body,extra:#"subsequent-author-substitute="""#))
        #expect(result.bibliography.map { $0.parts[0].label.plainText() } == ["Gray","","Chen"])
        #expect(result.bibliography.map { $0.parts[0].display } == [.row,.row,.row])
        #expect(result.bibliography.map { $0.parts[0].body.plainText() } == ["Alpha","Beta","Gamma"])
    }
    @Test func labelSubstitutionConsumptionSurvivesItsMarginProjection() throws {
        let label = #"<names variable="author"><substitute><text variable="publisher"/></substitute></names>"#
        let body = label + #"<group display="block" delimiter=" | "><text variable="publisher"/><text variable="title"/></group>"# + annotation
        let source = try wrappers.record(["author":.array([]),"publisher":.string("Press")]), original = source.fields
        let result = try wrappers.helper.format([source],style:style(body)).bibliography[0]
        #expect(result.parts[0].label.plainText() == "Press")
        #expect(result.parts[0].body.plainText() == "Alpha")
        #expect(source.fields == original)
    }
    @Test func layoutScopesIncludeTheAlignedLabelAndAnnotation() throws {
        let result = try wrappers.helper.format([wrappers.record(["abstract":.string("Summary")])],style:style(number+title+annotation,layout:#"prefix="[" suffix=".]" quotes="true" text-case="uppercase""#)).bibliography[0]
        #expect(result.parts[0].label.plainText() == "“[1")
        #expect(result.parts[0].body.plainText() == "ALPHA")
        #expect(result.parts[1].body.plainText() == "SUMMARY.]”")
        #expect(result.parts[1].indented)
    }
    @Test func ambiguousDisplayLabelsFailEvenOnUnselectedBranches() throws {
        #expect(throws: CSLError.self) { try style(title+annotation) }
        let body = number + #"<choose><if variable="abstract"><text variable="publisher" display="left-margin"/></if><else><text variable="title" display="block"/></else></choose>"#
        #expect(throws: CSLError.self) { try style(body) }
        let macros = "<macro name=\"label\">\(title)</macro>"
        #expect(throws: CSLError.self) { try style(#"<text macro="label"/>"#+annotation,macros:macros) }
    }
    @Test func missingBodiesLeaveAStandaloneLabelBeforeTheAnnotation() throws {
        let source = try wrappers.record(["title":.string(""),"abstract":.string("Summary")])
        let result = try wrappers.helper.format([source],style:style(number+title+annotation)).bibliography[0]
        #expect(result.parts.map(\.display) == [.block,.indent])
        #expect(result.parts.map { $0.body.plainText() } == ["1","Summary"])
    }
    @Test func alignedRowsReachAllBackendsAndKeepAnnotationGeometry() throws {
        let source = try wrappers.record(["abstract":.string("Summary")])
        let document = try wrappers.blocks.document([source],style:style(number+title+annotation))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Alpha"))
            #expect(output.contains("Summary"))
            #expect(output.contains("csl--61"))
        }
        let output = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:output.layoutJSON)
        let body = try #require(layout.lines.first { $0.logicalText == "Alpha" })
        let note = try #require(layout.lines.first { $0.logicalText == "Summary" })
        #expect(body.marker?.text == "1")
        #expect(note.marker == nil)
        #expect(body.x != note.x)
    }
}
