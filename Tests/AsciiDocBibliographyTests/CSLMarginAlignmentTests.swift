// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("CSL margin alignment")
struct CSLMarginAlignmentTests {
    let wrappers = CSLBlockWrapperTests()
    let label = #"<text variable="citation-number"/>"#
    func style(_ body: String, extra: String = "") throws -> CSLStyle {
        try wrappers.blocks.style(body,options:"second-field-align=\"margin\" \(extra)")
    }
    @Test func plainAndStructuredLayoutsRetainMarginAlignment() throws {
        for body in [label + #"<text variable="title"/>"#,label + #"<text variable="title" display="block"/><text variable="abstract" display="indent"/>"#] {
            let style = try style(body)
            #expect(style.alignment == .margin)
            let source = try wrappers.record(["abstract":.string("Summary")]), original = source.fields
            let result = try wrappers.helper.format([source],style:style)
            #expect(result.bibliography[0].parts.isEmpty ? result.bibliography[0].label.plainText() == "1" : result.bibliography[0].parts[0].label.plainText() == "1")
            let document = try wrappers.blocks.document([source],style:style)
            let output = try NativePDFRenderer().render(document)
            let layout = try JSONDecoder().decode(PageLayout.self,from:output.layoutJSON)
            let line = try #require(layout.lines.first { $0.logicalText == "Alpha" })
            let marker = try #require(line.marker)
            #expect(abs(line.indent) < 0.01)
            #expect(marker.x+marker.width < line.x)
            #expect(source.fields == original)
        }
    }
    @Test func longBodiesKeepTheNormalLeftEdgeAcrossPages() throws {
        let source = try wrappers.record(["title":.string((0..<180).map { "word\($0)" }.joined(separator:" "))])
        let document = try wrappers.blocks.document([source],style:style(label + #"<text variable="title"/>"#,extra:#"hanging-indent="true""#))
        let geometry = NativePDFPageGeometry(width:320,height:260,left:30,right:30,top:30,bottom:30)
        let output = try NativePDFRenderer(options:.init(pageGeometry:geometry)).render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:output.layoutJSON)
        let entry = try #require(layout.bibliographyEntries.first)
        let lines = entry.lineIndices.map { layout.lines[$0] }
        #expect(Set(lines.map(\.page)).count > 1)
        #expect(lines.allSatisfy { abs($0.x-30) < 0.01 })
        #expect(lines.filter { $0.marker != nil }.count == 1)
        #expect(lines.map(\.logicalText).joined(separator:" ").replacingOccurrences(of:"\u{00AD}",with:"").contains("word179"))
    }
    @Test func indentedAnnotationsKeepTheirInsetBesideMarginRows() throws {
        let body = label + #"<text variable="title" display="block"/><text variable="abstract" display="indent"/>"#
        let document = try wrappers.blocks.document([wrappers.record(["abstract":.string("Summary")])],style:style(body))
        let output = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:output.layoutJSON)
        let row = try #require(layout.lines.first { $0.logicalText == "Alpha" })
        let note = try #require(layout.lines.first { $0.logicalText == "Summary" })
        #expect(abs(note.x-row.x-2 * NativePDFStyle()[.bibliography as NativePDFTextRole].size) < 0.01)
        #expect(note.marker == nil)
    }
    @Test func missingLabelsDoNotMoveTheirBody() throws {
        let body = #"<text variable="publisher"/><text variable="title" display="block"/>"#
        let document = try wrappers.blocks.document([wrappers.record()],style:style(body))
        let output = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:output.layoutJSON)
        let line = try #require(layout.lines.first { $0.logicalText == "Alpha" })
        #expect(abs(line.indent) < 0.01)
        #expect(line.marker == nil)
    }
    @Test func textBackendsKeepTheMarginInstructionAndAnchors() throws {
        for body in [label + #"<text variable="title"/>"#,label + #"<text variable="title" display="block"/><text variable="abstract" display="indent"/>"#] {
            let document = try wrappers.blocks.document([wrappers.record(["abstract":.string("Summary")])],style:style(body))
            let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            for backend in [Backend.html5,.docbook5,.latex] {
                let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
                #expect(output.contains("Alpha"))
                #expect(output.contains("csl--61"))
                if backend == .html5 { #expect(output.contains("right:calc(100% + .75em)")) }
                else if backend == .docbook5 { #expect(output.contains("role=\"csl-margin\"")); #expect(output.contains("role=\"csl-body\"")) }
                else { #expect(output.contains("\\makebox[0pt][r]")); #expect(output.contains("\\setlength{\\leftmargin}{0pt}")) }
            }
        }
    }
    @Test func alignmentMetadataHasCompatibleDefaults() {
        #expect(AdocBibliographyPresentation(label:[],citation:[]).alignment == nil)
        #expect(AdocBibliographyPresentation(label:[],citation:[],alignment:.flush).alignment == .flush)
    }
    @Test func plainLayoutsApplyTheirScopesToTheMarginLabelToo() throws {
        let body = #"<text variable="publisher"/><text variable="title"/>"#
        let style = try wrappers.blocks.style(body,options:#"second-field-align="margin""#,layout:#"quotes="true" prefix="[" suffix=".]" text-case="uppercase""#)
        let result = try wrappers.helper.format([wrappers.record(["publisher":.string("ref")])],style:style).bibliography[0]
        #expect(result.parts[0].display == .row)
        #expect(result.parts[0].label.plainText() == "“[REF")
        #expect(result.parts[0].body.plainText() == "ALPHA.]”")
    }
}
