// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL indented bibliography displays")
struct CSLBlockIndentTests {
    let wrappers = CSLBlockWrapperTests()
    let indent = #"<text variable="abstract" display="indent"/>"#
    @Test func indentedOnlyLayoutsRetainTheirOwnParts() throws {
        let result = try wrappers.entry(indent,extra:["abstract":.string("Summary")])
        #expect(result.parts.count == 1)
        #expect(result.parts[0].indented)
        #expect(result.parts[0].fullWidth)
        #expect(result.parts[0].label.isEmpty)
        #expect(result.body.plainText() == "Summary")
    }
    @Test func headingsRowsAndIndentedBlocksStayInSourceOrder() throws {
        let body = wrappers.blocks.heading + wrappers.blocks.row + indent
        let result = try wrappers.entry(body,extra:["abstract":.string("Summary")])
        #expect(result.parts.map { $0.body.plainText() } == ["Gray","Alpha","Summary"])
        #expect(result.parts.map(\.indented) == [false,false,true])
        #expect(result.parts[1].label.plainText() == "2000")
        #expect(try wrappers.entry(body).parts.count == 2)
    }
    @Test func conditionalMacrosKeepIndentationAndFormattingScopes() throws {
        let macros = "<macro name=\"annotation\">\(indent)</macro>"
        let body = #"<choose><if variable="abstract"><text macro="annotation" quotes="true" text-case="title" prefix="[" suffix="]"/></if><else><text variable="title" display="indent"/></else></choose>"#
        let result = try wrappers.entry(body,extra:["abstract":.string("the study of art")],macros:macros)
        #expect(result.parts[0].indented)
        #expect(result.body.plainText() == "[“The Study of Art”]")
        #expect(try wrappers.entry(body,macros:macros).body.plainText() == "Alpha")
    }
    @Test func indentationSeparatesWordScopesWithoutAddingText() throws {
        let body = #"<group text-case="title"><text variable="title" display="block"/><text variable="abstract" display="indent"/></group>"#
        let result = try wrappers.entry(body,extra:["title":.string("the study of"),"abstract":.string("the art")])
        #expect(result.parts.map { $0.body.plainText() } == ["The Study of","the Art"])
        #expect(result.parts[1].indented)
    }
    @Test func nestedDisplayGeometryStillFailsOnUnselectedBranches() throws {
        let body = #"<choose><if type="book"><text variable="title" display="indent"/></if><else><group display="indent"><text variable="abstract" display="block"/></group></else></choose>"#
        #expect(throws: CSLError.self) { try wrappers.blocks.style(body) }
    }
    @Test func allTextBackendsPreserveTheIndentAndEntryAnchor() throws {
        let source = try wrappers.record(["abstract":.string("Summary")]), original = source.fields
        let document = try wrappers.blocks.document([source],style:wrappers.blocks.style(indent))
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            #expect(output.contains("Summary"))
            #expect(output.contains("csl--61"))
            switch backend {
            case .html5:
                #expect(output.contains("class=\"csl-indent\""))
                #expect(output.contains("margin-left:2em"))
            case .docbook5: #expect(output.contains("role=\"csl-indent\""))
            case .latex: #expect(output.contains("\\leftskip=2em\\relax"))
            default: break
            }
        }
        #expect(source.fields == original)
    }
    @Test func nativeIndentIgnoresTheSharedGutterAndHangingIndent() throws {
        let body = #"<text variable="title" display="block"/><text variable="publisher" display="left-margin"/><text value="Row" display="right-inline"/><text variable="abstract" display="indent"/>"#
        let style = try wrappers.blocks.style(body,options:#"hanging-indent="true""#)
        let source = try wrappers.record(["publisher":.string("A very wide margin label"),"abstract":.string("Summary")])
        let output = try NativePDFRenderer().render(wrappers.blocks.document([source],style:style))
        let layout = try JSONDecoder().decode(PageLayout.self,from:output.layoutJSON)
        let heading = try #require(layout.lines.first { $0.logicalText == "Alpha" })
        let row = try #require(layout.lines.first { $0.logicalText == "Row" })
        let annotation = try #require(layout.lines.first { $0.logicalText == "Summary" })
        #expect(abs(annotation.x-heading.x-2 * NativePDFStyle()[.bibliography as NativePDFTextRole].size) < 0.01)
        #expect(row.x > annotation.x)
        #expect(annotation.marker == nil)
    }
    @Test func longIndentedParagraphsKeepTheirInsetAcrossPages() throws {
        let long = (0..<180).map { "word\($0)" }.joined(separator:" ")
        let source = try wrappers.record(["abstract":.string(long)])
        let geometry = NativePDFPageGeometry(width:320,height:260,left:30,right:30,top:30,bottom:30)
        let output = try NativePDFRenderer(options:.init(pageGeometry:geometry)).render(wrappers.blocks.document([source],style:wrappers.blocks.style(indent)))
        let layout = try JSONDecoder().decode(PageLayout.self,from:output.layoutJSON)
        let entry = try #require(layout.bibliographyEntries.first)
        let lines = entry.lineIndices.map { layout.lines[$0] }
        #expect(Set(lines.map(\.page)).count > 1)
        let inset = 2 * NativePDFStyle()[.bibliography as NativePDFTextRole].size
        #expect(lines.allSatisfy { abs($0.x-(30+inset)) < 0.01 })
        #expect(lines.map(\.logicalText).joined(separator:" ").replacingOccurrences(of:"\u{00AD}",with:"").contains("word179"))
    }
}
