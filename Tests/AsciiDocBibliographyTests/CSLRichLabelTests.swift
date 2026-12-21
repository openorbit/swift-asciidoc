// Copyright (c) 2026 Mattias Holm
// SPDX-License-Identifier: Apache-2.0
import Foundation
import Testing
import AsciiDocCore
import AsciiDocRender
@testable import AsciiDocBibliography
@testable import AsciiDocNativePDF

@Suite("Native formatted CSL bibliography labels")
struct CSLRichLabelTests {
    func style(_ label: String, alignment: String = "flush", structured: Bool = false) throws -> CSLStyle {
        try CSLTests().style(#"<text variable="citation-number"/>"#,bibliography:label + #"<text variable="title"/>"# + (structured ? #"<text value="Annotation" display="block"/>"# : ""),bibOptions:"second-field-align=\"\(alignment)\"")
    }
    func record(_ id: String = "a", label: String = "1", title: String = "Body") throws -> CSLItem {
        try CSLItem(fields:["id":.string(id),"type":.string("book"),"title":.string(title),"citation-label":.string(label)])
    }
    func render(_ records: [CSLItem], style: CSLStyle, options: NativePDFOptions = .init()) throws -> NativePDFResult {
        try NativePDFRenderer(options:options).render(CSLBlockLayoutTests().document(records,style:style))
    }
    func markerLine(_ layout: PageLayout) throws -> PositionedLine {
        try #require(layout.lines.first { $0.kind == .bibliography && $0.marker != nil })
    }
    @Test(arguments:["flush","margin"])
    func labelFontsAreMeasuredAndPaintedInTheirOwnFaces(_ alignment: String) throws {
        let rule = #"<text value="ab" font-weight="bold" font-style="italic" font-variant="small-caps"/>"#
        let output = try render([record()],style:style(rule,alignment:alignment))
        let layout = try JSONDecoder().decode(PageLayout.self,from:output.layoutJSON)
        let line = try markerLine(layout), marker = try #require(line.marker), runs = try #require(marker.runs)
        #expect(runs.contains { $0.style == .boldItalic && $0.smallCaps == true })
        let fonts = try FontCatalog()
        #expect(abs(marker.width-fonts.width(runs,size:line.size)) < 0.001)
        #expect(abs(marker.x+marker.width+NativePDFStyle().bibliographyLabelGap-line.x) < 0.001)
        #expect(String(decoding:output.data,as:UTF8.self).contains("BoldItalic"))
        if alignment == "margin" { #expect(abs(line.indent) < 0.001) }
    }
    @Test func UnicodeAndExplicitScriptLabelsRetainTheirGeometryAndBaselineResets() throws {
        let unicode = try render([record()],style:style(#"<text value="ª"/>"#))
        let unicodeLayout = try JSONDecoder().decode(PageLayout.self,from:unicode.layoutJSON)
        let unicodeLine = try markerLine(unicodeLayout), marker = try #require(unicodeLine.marker)
        #expect(marker.text == "a")
        #expect(marker.runs?.first?.script == .superscript)
        let label = #"<group vertical-align="sup"><text value="A"/><group vertical-align="baseline"><text value="B"/><text value="C" vertical-align="sub"/></group></group>"#
        let result = try render([record()],style:style(label))
        let layout = try JSONDecoder().decode(PageLayout.self,from:result.layoutJSON)
        let line = try markerLine(layout), runs = try #require(line.marker?.runs)
        #expect(runs.first { $0.text == "B" }?.script == nil)
        #expect(runs.first { $0.text == "A" }?.script == .superscript)
        #expect(runs.first { $0.text == "C" }?.script == .subscript)
        let fonts = try FontCatalog()
        for run in runs where run.script != nil {
            let size = run.fontSize(line.size), baseline = run.baseline(line.baseline,size:line.size)
            #expect(baseline-fonts[run.style].pdf.ascent(forSize:size) >= line.top-0.001)
            #expect(baseline+fonts[run.style].pdf.descent(forSize:size) <= line.top+line.leading+0.001)
        }
    }
    @Test func sharedGuttersAndMarkersSurvivePaginationWithoutRepeating() throws {
        let long = (0..<150).map { "word\($0)" }.joined(separator:" ")
        let records = try [record("a",label:"<b>Wide</b>",title:long),record("b",label:"<i>i</i>",title:long)]
        let geometry = NativePDFPageGeometry(width:320,height:260,left:30,right:30,top:30,bottom:30)
        let output = try render(records,style:style(#"<text variable="citation-label"/>"#),options:.init(pageGeometry:geometry))
        let layout = try JSONDecoder().decode(PageLayout.self,from:output.layoutJSON)
        let lines = layout.lines.filter { $0.kind == .bibliography }
        #expect(Set(lines.map(\.page)).count > 1)
        #expect(lines.filter { $0.marker != nil }.count == 2)
        let x = try #require(lines.first?.x)
        #expect(lines.allSatisfy { abs($0.x-x) < 0.001 })
        #expect(layout.bibliographyEntries.map(\.label) == ["Wide","i"])
    }
    @Test func structuredRowsAndPublicationBackendsPreserveStyledLabelText() throws {
        let source = try record(), original = source.fields
        let style = try style(#"<text value="ª" font-weight="bold"/>"#,structured:true)
        let document = try CSLBlockLayoutTests().document([source],style:style)
        let root = URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for backend in [Backend.html5,.docbook5,.latex] {
            let output = try DocumentRenderer(engine:StencilTemplateEngine(templateRoot:root.appendingPathComponent("Templates").path),config:.init(backend:backend)).render(document:document)
            let expected = backend == .html5 ? "<strong><sup>a</sup></strong>" : backend == .docbook5 ? #"<emphasis role="strong"><superscript>a</superscript></emphasis>"# : #"\textbf{\textsuperscript{a}}"#
            #expect(output.contains(expected))
        }
        let native = try NativePDFRenderer().render(document)
        let layout = try JSONDecoder().decode(PageLayout.self,from:native.layoutJSON)
        #expect(try markerLine(layout).marker?.runs?.first?.style == .bold)
        #expect(source.fields == original)
    }
    @Test func plainMarkersAndOldLayoutJSONKeepTheirCompatibleRepresentation() throws {
        let output = try render([record()],style:style(#"<text variable="citation-number"/>"#))
        let layout = try JSONDecoder().decode(PageLayout.self,from:output.layoutJSON)
        #expect(try markerLine(layout).marker?.runs == nil)
        let old = try JSONDecoder().decode(PositionedMarker.self,from:Data(#"{"text":"1.","x":5,"width":10}"#.utf8))
        #expect(old.runs == nil)
        #expect(old.text == "1.")
    }
    func rawDocument(_ label: [AdocInline]) throws -> AdocDocument {
        var document = AdocParser().parse(text:"[bibliography]\n* [[[a]]] Body.\n")
        let index = try #require(document.blocks.firstIndex { if case .list = $0 { true } else { false } })
        guard case .list(var list) = document.blocks[index] else { throw CSLError("Expected bibliography list") }
        list.items[0].bibliography = .init(label:label,citation:[])
        document.blocks[index] = .list(list)
        return document
    }
    @Test func unsupportedLabelContentAndControlsFailWithoutLosingTheirMeaning() throws {
        let labels: [[AdocInline]] = [
            [.link(target:"javascript:alert(1)",text:[.text("link",span:nil)],span:nil)],
            [.math(kind:.latex,body:"x",display:false,span:nil)],
            [.footnote(content:[.text("note",span:nil)],ref:nil,id:nil,span:nil)],
            [.text("two\nlines",span:nil)], [.text("a\tb",span:nil)]
        ]
        for label in labels {
            #expect(throws:NativePDFError.self) { try NativePDFRenderer().render(rawDocument(label)) }
        }
    }
    @Test func missingCombinedFontIsValidatedForLabelOnlyEmphasis() throws {
        var fonts = try NativePDFFontSet.bundled()
        fonts.boldItalic = nil
        let style = try style(#"<text value="Label" font-weight="bold" font-style="italic"/>"#)
        #expect(throws:NativePDFError.self) { try render([record()],style:style,options:.init(fonts:fonts)) }
    }
}
